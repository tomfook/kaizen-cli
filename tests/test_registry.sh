#!/bin/bash
# Tests for framework/bin/kaizen-registry.sh
# Usage: bash tests/test_registry.sh
#
# Runs in isolated temp directories — does not affect the real environment.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

REGISTRY="$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh"

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# --- Helpers ---

# run_reg <args...> — sets REG_OUT (stdout + stderr) and REG_RC
run_reg() {
  REG_RC=0
  REG_OUT=$(bash "$REGISTRY" "$@" 2>&1) || REG_RC=$?
}

assert_rc() {
  local expected="$1"
  if [ "$REG_RC" -ne "$expected" ]; then
    echo "  FAIL: exit code should be $expected, got $REG_RC"
    echo "$REG_OUT" | sed 's/^/    | /'
    return 1
  fi
}

has() { assert_output_contains "$REG_OUT" "$1" "${2:-output should contain '$1'}"; }
hasnt() { assert_output_not_contains "$REG_OUT" "$1" "${2:-output should not contain '$1'}"; }

assert_eq() {
  if [ "$1" != "$2" ]; then
    echo "  FAIL: ${3:-values differ}"
    echo "    expected: $2"
    echo "    actual:   $1"
    return 1
  fi
}

# rows <INDEX.md> — the data rows of the table (header and separator left out)
rows() { grep '^|' "$1" | sed '1,2d'; }

# A registry as setup.sh installs it.
make_registry() {
  local dir="$1" lang="${2:-en}"
  mkdir -p "$dir/projects" "$dir/meta"
  echo "$lang" > "$dir/.lang"
  cp "$KAIZEN_CLI_DIR/framework/templates/$lang/knowledge/projects/INDEX.md.template" "$dir/projects/INDEX.md"
}

# write_summary <file> <id> <name> <status> <created> <updated>
write_summary() {
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<EOF
---
project:
  id: "$2"
  name: "$3"
  status: $4          # planning | developing | released | completed | on-hold
  keywords: [alpha, beta]
  created: "$5"
  updated: "$6"
---

# $3

## Overview
EOF
}

setup_registry() {
  setup_test_env "$1"
  R="$TEST_KNOWLEDGE_DIR/default"
  P="$TEST_HOME/demo"
  make_registry "$R"
  write_summary "$P/docs/PROJECT_SUMMARY.md" demo "Demo Project" developing 2026-03-01 2026-03-02
}

# --- Test 1: register copies the two files and leaves INDEX.md alone ---

test_register_copies() {
  local test_name="register: mirrors the summary and the learnings, never touches INDEX.md"
  setup_registry "$test_name"
  local ok=0
  local index_before
  index_before="$(cat "$R/projects/INDEX.md")"

  # No LEARNINGS.md yet: the line says so.
  run_reg register "$R" "$P"
  assert_rc 0 || ok=1
  has "project_id=demo" || ok=1
  has "details=created" || ok=1
  has "learnings=not-synced" || ok=1
  has "learnings_reason=no docs/LEARNINGS.md" || ok=1
  has "status=ok" || ok=1
  cmp -s "$P/docs/PROJECT_SUMMARY.md" "$R/projects/details/demo.md" || { echo "  FAIL: details mirror differs from the source"; ok=1; }
  assert_file_not_exists "$R/projects/learnings/demo.md" || ok=1

  # A LEARNINGS.md without an entry is not mirrored.
  printf '# Learnings\n\n(none yet)\n' > "$P/docs/LEARNINGS.md"
  run_reg register "$R" "$P"
  assert_rc 0 || ok=1
  has "details=unchanged" || ok=1
  has "learnings=not-synced" || ok=1
  has "no entry yet" || ok=1
  assert_file_not_exists "$R/projects/learnings/demo.md" || ok=1

  # With an entry it is.
  printf '# Learnings\n\n### First lesson\n\n- **Lesson**: x\n' > "$P/docs/LEARNINGS.md"
  run_reg register "$R" "$P"
  assert_rc 0 || ok=1
  has "learnings=created" || ok=1
  cmp -s "$P/docs/LEARNINGS.md" "$R/projects/learnings/demo.md" || { echo "  FAIL: learnings mirror differs from the source"; ok=1; }

  # Idempotent, then follows an edit.
  run_reg register "$R" "$P"
  has "details=unchanged" || ok=1
  has "learnings=unchanged" || ok=1
  echo "more" >> "$P/docs/PROJECT_SUMMARY.md"
  run_reg register "$R" "$P"
  has "details=updated" || ok=1
  has "learnings=unchanged" || ok=1

  # Once mirrored, the mirror follows the source even when the entries are gone.
  printf '# Learnings\n\n(all promoted)\n' > "$P/docs/LEARNINGS.md"
  run_reg register "$R" "$P"
  has "learnings=updated" || ok=1
  cmp -s "$P/docs/LEARNINGS.md" "$R/projects/learnings/demo.md" || { echo "  FAIL: the mirror keeps entries the source dropped"; ok=1; }

  # The source disappeared: the mirror is kept, and it is said.
  rm "$P/docs/LEARNINGS.md"
  run_reg register "$R" "$P"
  assert_rc 0 || ok=1
  has "learnings=kept" || ok=1
  has "warning: learnings/demo.md exists but docs/LEARNINGS.md does not" || ok=1
  assert_file_exists "$R/projects/learnings/demo.md" || ok=1

  assert_eq "$(cat "$R/projects/INDEX.md")" "$index_before" "register does not write INDEX.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: register through the project's knowledge link, from the project root ---

test_register_through_link() {
  local test_name="register: knowledge/ link as the registry, current directory as the project"
  setup_registry "$test_name"
  local ok=0

  ln -s "$R" "$P/knowledge"
  REG_RC=0
  REG_OUT=$(cd "$P" && bash "$REGISTRY" register knowledge 2>&1) || REG_RC=$?
  assert_rc 0 || ok=1
  has "details=created" || ok=1
  assert_file_exists "$R/projects/details/demo.md" || ok=1

  REG_RC=0
  REG_OUT=$(cd "$P" && bash "$REGISTRY" sync-index knowledge 2>&1) || REG_RC=$?
  assert_rc 0 || ok=1
  has "added=1" || ok=1
  assert_eq "$(rows "$R/projects/INDEX.md")" "| demo | Demo Project | developing | alpha, beta | 2026-03-02 |" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: register stops before writing ---

test_register_guards() {
  local test_name="register: id from the frontmatter, --expect-id, registry: false, missing source"
  setup_registry "$test_name"
  local ok=0

  # --expect-id: the id is the frontmatter's; a different expectation stops everything.
  run_reg register "$R" "$P" --expect-id other-name
  assert_rc 1 || ok=1
  has "id mismatch: docs/PROJECT_SUMMARY.md says 'demo', expected 'other-name'" || ok=1
  assert_file_not_exists "$R/projects/details/demo.md" || ok=1
  assert_file_not_exists "$R/projects/details/other-name.md" "no mirror under the expected name either" || ok=1
  run_reg register "$R" "$P" --expect-id demo
  assert_rc 0 || ok=1

  # registry: false — nothing is copied; existing mirrors are pointed out.
  local Q="$TEST_HOME/private"
  write_summary "$Q/docs/PROJECT_SUMMARY.md" private "Private" planning 2026-01-01 2026-01-01
  sed 's/^  status: planning.*/&\
  registry: false/' "$Q/docs/PROJECT_SUMMARY.md" > "$Q/docs/tmp" && mv "$Q/docs/tmp" "$Q/docs/PROJECT_SUMMARY.md"
  run_reg register "$R" "$Q"
  assert_rc 0 || ok=1
  has "status=skipped" || ok=1
  has "reason=registry: false" || ok=1
  hasnt "warning:" || ok=1
  assert_file_not_exists "$R/projects/details/private.md" || ok=1
  echo "# old mirror" > "$R/projects/details/private.md"
  run_reg register "$R" "$Q"
  has "warning: mirrors of 'private' exist" || ok=1
  assert_file_contains "$R/projects/details/private.md" "# old mirror" "the existing mirror is not overwritten" || ok=1
  rm "$R/projects/details/private.md"

  # No frontmatter, no id, an id that is not a file name.
  local B="$TEST_HOME/bad"
  mkdir -p "$B/docs"
  echo "# Just a document" > "$B/docs/PROJECT_SUMMARY.md"
  run_reg register "$R" "$B"
  assert_rc 1 || ok=1
  has "has no frontmatter with a \`project:\` mapping" || ok=1
  printf -- '---\nproject:\n  name: "No Id"\n---\n' > "$B/docs/PROJECT_SUMMARY.md"
  run_reg register "$R" "$B"
  assert_rc 1 || ok=1
  has "project.id is empty" || ok=1
  printf -- '---\nproject:\n  id: "../escape"\n---\n' > "$B/docs/PROJECT_SUMMARY.md"
  run_reg register "$R" "$B"
  assert_rc 1 || ok=1
  has "cannot be used as a file name" || ok=1
  assert_file_not_exists "$R/projects/escape.md" || ok=1
  assert_eq "$(ls "$R/projects/details")" "demo.md" "no failed attempt left a file" || ok=1

  # The project file is gone but its mirror exists (found by the directory name).
  rm "$P/docs/PROJECT_SUMMARY.md"
  run_reg register "$R" "$P"
  assert_rc 1 || ok=1
  has "source_lost=projects/details/demo.md" || ok=1
  has "restore it from the mirror" || ok=1
  assert_file_exists "$R/projects/details/demo.md" "the mirror is not removed" || ok=1

  # Another details file with the same id is reported at register time.
  write_summary "$P/docs/PROJECT_SUMMARY.md" demo "Demo Project" developing 2026-03-01 2026-03-02
  cp "$P/docs/PROJECT_SUMMARY.md" "$R/projects/details/demo-old-name.md"
  run_reg register "$R" "$P"
  assert_rc 0 || ok=1
  has "warning: details/demo-old-name.md also declares id 'demo'" || ok=1

  # Usage
  run_reg register
  assert_rc 2 || ok=1
  run_reg register "$R" "$P" extra
  assert_rc 2 || ok=1
  run_reg register "$TEST_HOME/no-such-registry" "$P"
  assert_rc 1 || ok=1
  has "registry directory does not exist" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: sync-index adds, updates, removes, and sorts ---

test_sync_index_lifecycle() {
  local test_name="sync-index: add, update, remove, order by created, idempotent, text around the table kept"
  setup_registry "$test_name"
  local ok=0
  local D="$R/projects/details"
  mkdir -p "$D"
  echo "" >> "$R/projects/INDEX.md"
  echo "Trailing note that is not part of the table." >> "$R/projects/INDEX.md"
  local head_before
  head_before="$(sed -n '1,/^| ID /p' "$R/projects/INDEX.md")"

  write_summary "$D/zeta.md" zeta "Zeta" planning 2026-01-05 2026-04-01
  write_summary "$D/alpha.md" alpha "Alpha" released 2026-02-01 2026-04-02
  write_summary "$D/beta.md" beta "Beta" developing 2026-02-01 2026-04-03
  write_summary "$D/nodate-b.md" nodate-b "No Date B" planning "" 2026-04-04
  write_summary "$D/nodate-a.md" nodate-a "No Date A" planning "" 2026-04-05

  run_reg sync-index "$R"
  assert_rc 0 || ok=1
  has "index=updated" || ok=1
  has "projects=5" || ok=1
  has "added=5" || ok=1
  has "updated=0" || ok=1
  has "removed=0" || ok=1
  has "added_ids=zeta,alpha,beta,nodate-a,nodate-b" || ok=1
  # created ascending, then id; no created date goes last, by id
  assert_eq "$(rows "$R/projects/INDEX.md")" "| zeta | Zeta | planning | alpha, beta | 2026-04-01 |
| alpha | Alpha | released | alpha, beta | 2026-04-02 |
| beta | Beta | developing | alpha, beta | 2026-04-03 |
| nodate-a | No Date A | planning | alpha, beta | 2026-04-05 |
| nodate-b | No Date B | planning | alpha, beta | 2026-04-04 |" "rows and their order" || ok=1
  assert_eq "$(sed -n '1,/^| ID /p' "$R/projects/INDEX.md")" "$head_before" "text before the table is kept" || ok=1
  assert_eq "$(tail -n 1 "$R/projects/INDEX.md")" "Trailing note that is not part of the table." "text after the table is kept" || ok=1

  # Idempotent: byte-identical, and reported as unchanged
  cp "$R/projects/INDEX.md" "$TEST_HOME/index.first"
  run_reg sync-index "$R"
  assert_rc 0 || ok=1
  has "index=unchanged" || ok=1
  has "added=0" || ok=1
  cmp -s "$TEST_HOME/index.first" "$R/projects/INDEX.md" || { echo "  FAIL: second run changed INDEX.md"; ok=1; }

  # Update one, opt one out
  write_summary "$D/alpha.md" alpha "Alpha Renamed" completed 2026-02-01 2026-05-01
  sed 's/^  status: developing.*/&\
  registry: false/' "$D/beta.md" > "$D/beta.tmp" && mv "$D/beta.tmp" "$D/beta.md"
  run_reg sync-index "$R"
  assert_rc 0 || ok=1
  has "index=updated" || ok=1
  has "projects=4" || ok=1
  has "added=0" || ok=1
  has "updated=1" || ok=1
  has "removed=1" || ok=1
  has "updated_ids=alpha" || ok=1
  has "removed_ids=beta" || ok=1
  assert_eq "$(rows "$R/projects/INDEX.md" | sed -n '2p')" "| alpha | Alpha Renamed | completed | alpha, beta | 2026-05-01 |" || ok=1
  if grep -q '^| beta ' "$R/projects/INDEX.md"; then
    echo "  FAIL: registry: false must leave the table"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: the frontmatter forms the reader accepts ---

test_frontmatter_forms() {
  local test_name="sync-index: frontmatter forms (lists, quotes, comments, BOM, CRLF, defaults, pipes)"
  setup_registry "$test_name"
  local ok=0
  local D="$R/projects/details"
  mkdir -p "$D"

  cat > "$D/block.md" <<'EOF'
---
project:
  id: block
  name: 'It''s a "block" list'   # single quotes, doubled quote inside
  status: released # comment right after the value
  keywords:
    - one
    - "two, with a comma"
    - three   # comment
  created: 2026-01-01
  updated: 2026-01-02
other:
  id: not-this-one
---
EOF
  cat > "$D/flow.md" <<'EOF'
---
title: something before project
project:
    id: "flow"
    name: "A | B"
    keywords: [ one, "two, with a comma", 'three' ]   # flow list
    created: "2026-01-03"
    updated: "2026-01-04"
---
EOF
  cat > "$D/multi.md" <<'EOF'
---
project:
  id: multi
  keywords: [one,
    two,
    three]
  created: "2026-01-05"
---
EOF
  # BOM + CRLF, same-indent block list, empty keywords
  printf '\357\273\277---\r\nproject:\r\n  id: "crlf"\r\n  name: "With CRLF"\r\n  keywords:\r\n  - x\r\n  - y\r\n  created: "2026-01-06"\r\n  updated: "2026-01-07"\r\n---\r\n# T\r\n' > "$D/crlf.md"
  printf -- '---\nproject:\n  name: "Named After The File"\n  keywords: []              # Search keywords\n  created: "2026-01-08"\n---\n' > "$D/by-name.md"

  run_reg sync-index "$R"
  assert_rc 0 || ok=1
  hasnt "warning:" "all five files are usable" || ok=1
  assert_eq "$(rows "$R/projects/INDEX.md")" '| block | It'"'"'s a "block" list | released | one, two, with a comma, three | 2026-01-02 |
| flow | A \| B | planning | one, two, with a comma, three | 2026-01-04 |
| multi | multi | planning | one, two, three |  |
| crlf | With CRLF | planning | x, y | 2026-01-07 |
| by-name | Named After The File | planning |  |  |' "rows built from each frontmatter form" || ok=1

  # The table still reads back after a pipe was escaped: nothing changes on the next run
  run_reg sync-index "$R"
  has "index=unchanged" || ok=1
  has "updated=0" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: a registry that was maintained by hand loses nothing ---

test_migration_keeps_rows() {
  local test_name="sync-index: rows without a usable details file are carried over; --drop removes them"
  setup_registry "$test_name"
  local ok=0
  local D="$R/projects/details"
  mkdir -p "$D"
  cat > "$R/projects/INDEX.md" <<'EOF'
# Project Registry

Edited by hand for a year.

## Projects

| ID | Project Name | Status | Keywords | Updated |
|----|--------------|--------|----------|---------|
| legacy | Legacy Project | developing | R, tidyverse | 2026-02-17 |
| in-sync | In Sync | released | alpha, beta | 2026-04-02 |
| plain | Plain Details | planning | kw | 2026-01-01 |
| stale-row | Old Name | planning | old | 2026-01-01 |
| legacy | Legacy Project (pasted twice) | planning | dup | 2026-01-02 |
EOF
  write_summary "$D/in-sync.md" in-sync "In Sync" released 2026-02-01 2026-04-02
  write_summary "$D/stale-row.md" stale-row "New Name" developing 2026-03-01 2026-04-09
  echo "# Plain Details (written before frontmatter existed)" > "$D/plain.md"
  printf -- '---\ntitle: no project mapping\n---\n' > "$D/unmapped.md"

  run_reg sync-index "$R"
  assert_rc 0 || ok=1
  has "projects=4" || ok=1
  has "added=0" || ok=1
  has "updated=1" || ok=1
  has "removed=0" || ok=1
  has "kept_without_details=2" || ok=1
  has "kept: legacy (no details/legacy.md; row carried over as is" || ok=1
  has "kept: plain (details/plain.md has no usable frontmatter; row carried over as is" || ok=1
  has "warning: second row for id 'legacy' was dropped: | legacy | Legacy Project (pasted twice) | planning | dup | 2026-01-02 |" || ok=1
  has "warning: details/plain.md: no frontmatter — not used for the table" || ok=1
  has "warning: details/unmapped.md: no \`project:\` mapping in the frontmatter — not used for the table" || ok=1
  assert_eq "$(rows "$R/projects/INDEX.md")" "| in-sync | In Sync | released | alpha, beta | 2026-04-02 |
| stale-row | New Name | developing | alpha, beta | 2026-04-09 |
| legacy | Legacy Project | developing | R, tidyverse | 2026-02-17 |
| plain | Plain Details | planning | kw | 2026-01-01 |" "carried rows are byte-identical and come after the generated ones" || ok=1
  assert_file_contains "$R/projects/INDEX.md" "Edited by hand for a year." "the preamble is kept" || ok=1

  # --drop removes a carried row, and only that one
  run_reg sync-index "$R" --drop legacy
  assert_rc 0 || ok=1
  has "removed=1" || ok=1
  has "removed_ids=legacy" || ok=1
  has "kept_without_details=1" || ok=1
  if grep -q '^| legacy ' "$R/projects/INDEX.md"; then echo "  FAIL: --drop should remove the row"; ok=1; fi
  assert_file_matches "$R/projects/INDEX.md" "^| plain " "the other carried row stays" || ok=1

  # --drop cannot remove a project whose details file is still there
  run_reg sync-index "$R" --drop in-sync
  assert_rc 0 || ok=1
  has "warning: --drop in-sync ignored: details/in-sync.md still declares that id" || ok=1
  assert_file_matches "$R/projects/INDEX.md" "^| in-sync " || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: what nobody would notice otherwise ---

test_sync_index_warnings() {
  local test_name="sync-index: duplicate id, file name that differs from the id, orphan learnings, uncommitted mirrors"
  setup_registry "$test_name"
  local ok=0
  local D="$R/projects/details"
  mkdir -p "$D" "$R/projects/learnings"

  write_summary "$D/app.md" app "App" developing 2026-01-01 2026-02-01
  write_summary "$D/app-copy.md" app "App (older copy)" planning 2026-01-01 2026-01-15
  # Sorted before the right file, so "first one wins" would pick the copy
  write_summary "$D/aaa-wrong-name.md" tool "Tool Under Another Name" planning 2026-01-02 2026-02-02
  write_summary "$D/tool.md" tool "Tool" released 2026-01-02 2026-02-03
  write_summary "$D/misnamed.md" lonely "Lonely" planning 2026-01-03 2026-02-04
  echo "### lesson" > "$R/projects/learnings/app.md"
  echo "### lesson" > "$R/projects/learnings/ghost.md"

  run_reg sync-index "$R"
  assert_rc 0 || ok=1
  has "projects=3" || ok=1
  has "warning: duplicate id 'app': using details/app.md, ignoring details/app-copy.md" || ok=1
  has "warning: duplicate id 'tool': using details/tool.md, ignoring details/aaa-wrong-name.md" || ok=1
  has "warning: details/misnamed.md declares id 'lonely' — the file name differs from the id" || ok=1
  has "warning: learnings/ghost.md has no details/ghost.md" || ok=1
  hasnt "learnings/app.md has no" || ok=1
  assert_eq "$(rows "$R/projects/INDEX.md")" "| app | App | developing | alpha, beta | 2026-02-01 |
| tool | Tool | released | alpha, beta | 2026-02-03 |
| lonely | Lonely | planning | alpha, beta | 2026-02-04 |" "the file named after the id wins" || ok=1
  hasnt "uncommitted_details" "no git repository, no such line" || ok=1

  # In a git repository, mirrors that are not committed are pointed out
  git -C "$TEST_KNOWLEDGE_DIR" init -q
  git -C "$TEST_KNOWLEDGE_DIR" config commit.gpgsign false
  git -C "$TEST_KNOWLEDGE_DIR" add -A
  git -C "$TEST_KNOWLEDGE_DIR" commit -q -m init
  run_reg sync-index "$R"
  hasnt "uncommitted_details" "everything is committed" || ok=1
  echo "edited by another session" >> "$D/tool.md"
  write_summary "$D/fresh.md" fresh "Fresh" planning 2026-01-09 2026-02-09
  run_reg sync-index "$R"
  assert_rc 0 || ok=1
  has "uncommitted_details=2" || ok=1
  has "uncommitted:  M projects/details/tool.md" "paths are relative to the registry" || ok=1
  has "uncommitted: ?? projects/details/fresh.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: --dry-run, a missing INDEX.md, and tables that cannot be rebuilt ---

test_sync_index_dry_run_and_errors() {
  local test_name="sync-index: --dry-run writes nothing, missing INDEX is created, unreadable tables are refused"
  setup_registry "$test_name"
  local ok=0
  local D="$R/projects/details"
  mkdir -p "$D"
  write_summary "$D/demo.md" demo "Demo" planning 2026-01-01 2026-01-02
  cp "$R/projects/INDEX.md" "$TEST_HOME/index.before"

  run_reg sync-index "$R" --dry-run
  assert_rc 0 || ok=1
  has "index=would-be-updated" || ok=1
  has "added=1" || ok=1
  cmp -s "$TEST_HOME/index.before" "$R/projects/INDEX.md" || { echo "  FAIL: --dry-run changed INDEX.md"; ok=1; }
  assert_eq "$(ls "$R/projects" | LC_ALL=C sort)" "$(printf 'INDEX.md\ndetails')" "--dry-run leaves no temporary file" || ok=1

  # Missing INDEX.md: created from the template of the registry's language
  local J="$TEST_KNOWLEDGE_DIR/ja-reg"
  mkdir -p "$J/projects/details"
  echo "ja" > "$J/.lang"
  write_summary "$J/projects/details/demo.md" demo "デモ" planning 2026-01-01 2026-01-02
  run_reg sync-index "$J" --dry-run
  assert_rc 0 || ok=1
  has "index=would-be-created" || ok=1
  assert_file_not_exists "$J/projects/INDEX.md" || ok=1
  run_reg sync-index "$J"
  assert_rc 0 || ok=1
  has "index=created" || ok=1
  assert_file_contains "$J/projects/INDEX.md" "# プロジェクトレジストリ" "the Japanese template is used" || ok=1
  assert_eq "$(rows "$J/projects/INDEX.md")" "| demo | デモ | planning | alpha, beta | 2026-01-02 |" || ok=1

  # No table header: refused, file unchanged
  printf '# Registry\n\nThe table was deleted by accident.\n' > "$R/projects/INDEX.md"
  cp "$R/projects/INDEX.md" "$TEST_HOME/index.broken"
  run_reg sync-index "$R"
  assert_rc 1 || ok=1
  has "status=error" || ok=1
  has "error=table header not found" || ok=1
  cmp -s "$TEST_HOME/index.broken" "$R/projects/INDEX.md" || { echo "  FAIL: a refused run changed INDEX.md"; ok=1; }

  # A table with other columns: refused, file unchanged
  printf '| ID | Name | Owner |\n|----|------|-------|\n| demo | Demo | me |\n' > "$R/projects/INDEX.md"
  cp "$R/projects/INDEX.md" "$TEST_HOME/index.broken"
  run_reg sync-index "$R"
  assert_rc 1 || ok=1
  has "has 3 columns; expected 5" || ok=1
  cmp -s "$TEST_HOME/index.broken" "$R/projects/INDEX.md" || { echo "  FAIL: a refused run changed INDEX.md"; ok=1; }

  # Usage
  run_reg sync-index
  assert_rc 2 || ok=1
  run_reg sync-index "$R" --unknown
  assert_rc 2 || ok=1
  run_reg
  assert_rc 2 || ok=1
  run_reg sync-index "$TEST_HOME/no-such-registry"
  assert_rc 1 || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: status ---

test_status() {
  local test_name="status: clean, stale, missing, outdated INDEX, uncommitted, opted out, cannot determine"
  setup_registry "$test_name"
  local ok=0
  printf '# Learnings\n\n### First lesson\n' > "$P/docs/LEARNINGS.md"

  # Not registered yet
  run_reg status "$R" "$P"
  assert_rc 1 || ok=1
  has "details=missing" || ok=1
  has "learnings=missing" || ok=1
  has "status=drift" || ok=1
  has "fix=kaizen-registry.sh sync" || ok=1
  hasnt "note=" "nothing can be lost when there is no mirror yet" || ok=1

  # Mirrored, but the table does not have the row yet
  run_reg register "$R" "$P"
  run_reg status "$R" "$P"
  assert_rc 1 || ok=1
  has "details=match" || ok=1
  has "learnings=match" || ok=1
  has "index=outdated" || ok=1

  run_reg sync-index "$R"
  run_reg status "$R" "$P"
  assert_rc 0 || ok=1
  has "index=current" || ok=1
  has "uncommitted=0" || ok=1
  has "status=clean" || ok=1
  hasnt "fix=" || ok=1

  # The project file was edited after the sync
  echo "edited later" >> "$P/docs/PROJECT_SUMMARY.md"
  cp "$R/projects/details/demo.md" "$TEST_HOME/mirror.before"
  run_reg status "$R" "$P"
  assert_rc 1 || ok=1
  has "details=stale" || ok=1
  has "learnings=match" || ok=1
  has "note=before syncing, diff the project file against its mirror" \
    "without git, nothing can tell whether the mirror has text of its own" || ok=1
  cmp -s "$TEST_HOME/mirror.before" "$R/projects/details/demo.md" || { echo "  FAIL: status must not write"; ok=1; }
  run_reg register "$R" "$P"

  # Synced but never committed
  git -C "$TEST_KNOWLEDGE_DIR" init -q
  git -C "$TEST_KNOWLEDGE_DIR" config commit.gpgsign false
  run_reg status "$R" "$P"
  assert_rc 1 || ok=1
  has "details=match" || ok=1
  has "uncommitted=3" || ok=1
  has "uncommitted: ?? projects/details/demo.md" || ok=1
  git -C "$TEST_KNOWLEDGE_DIR" add -A
  git -C "$TEST_KNOWLEDGE_DIR" commit -q -m sync
  run_reg status "$R" "$P"
  assert_rc 0 || ok=1
  has "status=clean" || ok=1

  # With git, a note appears only when a sync would erase something.
  echo "edited once more" >> "$P/docs/PROJECT_SUMMARY.md"
  run_reg status "$R" "$P"
  has "details=stale" || ok=1
  hasnt "note=" "the old text is committed: nothing to warn about" || ok=1
  echo "written into the mirror" >> "$R/projects/details/demo.md"
  run_reg status "$R" "$P"
  has "note=a mirror has uncommitted text" || ok=1
  git -C "$TEST_KNOWLEDGE_DIR" checkout -q -- .
  run_reg register "$R" "$P"
  git -C "$TEST_KNOWLEDGE_DIR" add -A
  git -C "$TEST_KNOWLEDGE_DIR" commit -q -m sync

  # LEARNINGS without an entry and without a mirror is not drift
  local Q="$TEST_HOME/quiet"
  write_summary "$Q/docs/PROJECT_SUMMARY.md" quiet "Quiet" planning 2026-01-01 2026-01-01
  printf '# Learnings\n' > "$Q/docs/LEARNINGS.md"
  run_reg register "$R" "$Q"
  run_reg sync-index "$R"
  git -C "$TEST_KNOWLEDGE_DIR" add -A
  git -C "$TEST_KNOWLEDGE_DIR" commit -q -m quiet
  run_reg status "$R" "$Q"
  assert_rc 0 || ok=1
  has "learnings=not-synced (no entry yet)" || ok=1

  # Opted out
  sed 's/^  status: planning.*/&\
  registry: false/' "$Q/docs/PROJECT_SUMMARY.md" > "$Q/docs/tmp" && mv "$Q/docs/tmp" "$Q/docs/PROJECT_SUMMARY.md"
  run_reg status "$R" "$Q"
  assert_rc 0 || ok=1
  has "registered=no (registry: false in the frontmatter)" || ok=1
  has "warning: mirrors of 'quiet' exist" || ok=1

  # Cannot determine
  rm "$P/docs/PROJECT_SUMMARY.md"
  run_reg status "$R" "$P"
  assert_rc 3 || ok=1
  has "source_lost=projects/details/demo.md" || ok=1
  mkdir -p "$TEST_HOME/empty"
  run_reg status "$R" "$TEST_HOME/empty"
  assert_rc 3 || ok=1
  has "error=docs/PROJECT_SUMMARY.md not found" || ok=1
  run_reg status
  assert_rc 2 || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10: the distributed templates give a usable registry ---

test_templates_round_trip() {
  local test_name="templates: a project made from the template registers and lists in en and ja"
  setup_test_env "$test_name"
  local ok=0

  local lang
  for lang in en ja; do
    local reg="$TEST_KNOWLEDGE_DIR/$lang" proj="$TEST_HOME/proj-$lang"
    make_registry "$reg" "$lang"
    mkdir -p "$proj/docs"
    sed -e 's/{{PROJECT_ID}}/tpl-'"$lang"'/' -e 's/{{PROJECT_NAME}}/Template Project/' \
        -e 's/{{PROJECT_PURPOSE}}/x/' -e 's/{{DATE}}/2026-06-01/g' \
        "$KAIZEN_CLI_DIR/framework/templates/$lang/docs/PROJECT_SUMMARY.md.template" > "$proj/docs/PROJECT_SUMMARY.md"
    run_reg register "$reg" "$proj"
    assert_rc 0 || ok=1
    has "project_id=tpl-$lang" || ok=1
    run_reg sync-index "$reg"
    assert_rc 0 || ok=1
    hasnt "warning:" || ok=1
    assert_eq "$(rows "$reg/projects/INDEX.md")" "| tpl-$lang | Template Project | planning |  | 2026-06-01 |" \
      "row from the $lang template (inline comments are not part of the values)" || ok=1
    run_reg status "$reg" "$proj"
    assert_rc 0 || ok=1

    # The lessons template has no entry: the `### ` line inside its code fence
    # is the example of the entry format, and is not counted.
    sed -e 's/{{PROJECT_NAME}}/Template Project/' \
        "$KAIZEN_CLI_DIR/framework/templates/$lang/docs/LEARNINGS.md.template" > "$proj/docs/LEARNINGS.md"
    run_reg register "$reg" "$proj"
    assert_rc 0 || ok=1
    has "learnings=not-synced" || ok=1
    has "no entry yet" || ok=1
    hasnt "warning:" || ok=1
    assert_file_not_exists "$reg/projects/learnings/tpl-$lang.md" || ok=1
    run_reg status "$reg" "$proj"
    has "learnings=not-synced (no entry yet)" || ok=1

    # One entry written after the fenced example is an entry.
    printf '\n### First lesson (2026-06-01)\n\n- **Lesson**: x\n' >> "$proj/docs/LEARNINGS.md"
    run_reg register "$reg" "$proj"
    assert_rc 0 || ok=1
    has "learnings=created" || ok=1
    cmp -s "$proj/docs/LEARNINGS.md" "$reg/projects/learnings/tpl-$lang.md" \
      || { echo "  FAIL: learnings mirror of the $lang template differs from the source"; ok=1; }
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_entry_count_not_counted() {
  local test_name="entries: an unclosed fence gives zero like the other reader, a count that could not be made is not zero"
  setup_registry "$test_name"
  local ok=0

  # A fence that is never closed hides everything after it: zero entries, like
  # the other reader of the file says.
  printf '# Learnings\n\n```markdown\n### Example\n' > "$P/docs/LEARNINGS.md"
  run_reg register "$R" "$P"
  assert_rc 0 || ok=1
  has "learnings=not-synced" || ok=1
  has "no entry yet" || ok=1
  # ... and why: the zero may be hiding lessons.
  local fence="warning: docs/LEARNINGS.md L3: a code fence opened here is never closed"
  has "$fence" || ok=1
  run_reg status "$R" "$P"
  has "learnings=not-synced (no entry yet)" || ok=1
  has "$fence" || ok=1
  # Another warning of the same reader is not about what is mirrored.
  printf '# Learnings\n\n- **Inventory**: no date\n' > "$P/docs/LEARNINGS.md"
  assert_output_contains "$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-learnings-inventory.sh" --file "$P/docs/LEARNINGS.md" --knowledge "$R")" \
    "warning: L3: an inventory line without a date" "the reader does warn" || ok=1
  run_reg status "$R" "$P"
  has "learnings=not-synced (no entry yet)" || ok=1
  hasnt "warning:" || ok=1
  printf '# Learnings\n\n```markdown\n### Example\n' > "$P/docs/LEARNINGS.md"

  # The counter is missing (a partial copy of framework/bin): the file is
  # mirrored and a warning says the entries were not counted.
  local bin="$TEST_HOME/cli/framework/bin"
  mkdir -p "$bin"
  cp "$REGISTRY" "$KAIZEN_CLI_DIR/framework/bin/kaizen-git-state.sh" "$bin/"
  REG_RC=0
  REG_OUT=$(bash "$bin/kaizen-registry.sh" register "$R" "$P" 2>&1) || REG_RC=$?
  assert_rc 0 || ok=1
  has "warning: the entries of docs/LEARNINGS.md were not counted" || ok=1
  hasnt "no entry yet" || ok=1
  has "learnings=created" || ok=1
  rm -f "$R/projects/learnings/demo.md"
  REG_RC=0
  REG_OUT=$(bash "$bin/kaizen-registry.sh" status "$R" "$P" 2>&1) || REG_RC=$?
  has "warning: the entries of docs/LEARNINGS.md were not counted" || ok=1
  hasnt "no entry yet" || ok=1
  has "learnings=missing" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- sync: what a commit request covers ---

# setup_sync <test name> — a registry in git with `demo` registered and
# committed, and the project in its own repository (knowledge/ link, committed)
setup_sync() {
  setup_registry "$1"
  K="$TEST_KNOWLEDGE_DIR"
  printf '# Learnings\n\n### First lesson\n' > "$P/docs/LEARNINGS.md"
  ln -s "$R" "$P/knowledge"
  bash "$REGISTRY" register "$R" "$P" >/dev/null
  bash "$REGISTRY" sync-index "$R" >/dev/null
  local d
  for d in "$K" "$P"; do
    git -C "$d" init -q
    git -C "$d" config commit.gpgsign false
  done
  git -C "$K" add -A
  git -C "$K" commit -q -m base
  git -C "$P" add docs
  git -C "$P" commit -q -m base
}

# snap — everything a sync could change in the knowledge repository
snap() {
  (cd "$K" && git rev-parse HEAD && git diff --cached --name-status && find . -path ./.git -prune -o -type f -print | sort | while IFS= read -r f; do cksum "$f"; done)
}

# last_block — the output after the last blank line before [kaizen-registry-sync]
last_block() { sed -n '/^\[kaizen-registry-sync\]$/,$p' <<<"$REG_OUT"; }

test_sync_done() {
  local test_name="sync: copies, rebuilds the table, and commits the three files of the project, and nothing of another session"
  setup_sync "$test_name"
  local ok=0

  # What another session left: an edited file, a staged file, its own mirror.
  echo "draft" > "$R/meta/DRAFT.md"
  echo "staged" > "$R/meta/STAGED.md"
  git -C "$K" add default/meta/STAGED.md
  mkdir -p "$R/projects/learnings"
  echo "# other" > "$R/projects/learnings/other.md"

  echo "a decision" >> "$P/docs/PROJECT_SUMMARY.md"
  sed 's/Demo Project/Renamed Project/' "$P/docs/PROJECT_SUMMARY.md" > "$P/docs/tmp" && mv "$P/docs/tmp" "$P/docs/PROJECT_SUMMARY.md"
  printf '\n### Second lesson\n' >> "$P/docs/LEARNINGS.md"

  # From the project root, through the link, as the skill gives it.
  REG_RC=0
  REG_OUT=$(cd "$P" && bash "$REGISTRY" sync knowledge 2>&1) || REG_RC=$?
  assert_rc 0 || ok=1
  assert_eq "$(last_block | sed 's/^commit=[0-9a-f][0-9a-f]*$/commit=HASH/')" "[kaizen-registry-sync]
project_id=demo
details=updated
learnings=updated
index=updated
commit=HASH
status=synced
[/kaizen-registry-sync]" "the last block is the result" || ok=1
  assert_eq "$(git -C "$K" log -1 --format=%s)" "kaizen sync: update project registry for demo" || ok=1
  assert_eq "$(last_block | sed -n 's/^commit=//p')" "$(git -C "$K" rev-parse --short HEAD)" "the hash is the commit's" || ok=1
  assert_eq "$(git -C "$K" show --name-only --format= HEAD)" "default/projects/INDEX.md
default/projects/details/demo.md
default/projects/learnings/demo.md" "the commit holds the three files only" || ok=1
  assert_eq "$(git -C "$K" status --short --untracked-files=all)" "A  default/meta/STAGED.md
?? default/meta/DRAFT.md
?? default/projects/learnings/other.md" "the work of another session is as it was" || ok=1
  cmp -s "$P/docs/PROJECT_SUMMARY.md" "$R/projects/details/demo.md" || { echo "  FAIL: details mirror differs"; ok=1; }
  cmp -s "$P/docs/LEARNINGS.md" "$R/projects/learnings/demo.md" || { echo "  FAIL: learnings mirror differs"; ok=1; }
  assert_file_contains "$R/projects/INDEX.md" "Renamed Project" || ok=1
  run_reg status "$R" "$P"
  has "status=clean" || ok=1

  # The second run changes nothing and makes no commit.
  local before
  before="$(snap)"
  run_reg sync "$R" "$P"
  assert_rc 0 || ok=1
  has "commit=nothing" || ok=1
  assert_output_contains "$(last_block)" "status=unchanged" || ok=1
  assert_eq "$(snap)" "$before" "a run without changes leaves everything as it was" || ok=1

  # A copy that was made but never committed is committed.
  echo "later" >> "$P/docs/LEARNINGS.md"
  run_reg register "$R" "$P"
  run_reg sync "$R" "$P"
  assert_rc 0 || ok=1
  has "learnings=unchanged" || ok=1
  assert_output_contains "$(last_block)" "status=synced" || ok=1
  run_reg status "$R" "$P"
  has "status=clean" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# A merge brings in docs/ that this registry has not seen: only a look after the
# merge finds it, also when the merge was a fast-forward and made no commit.
test_status_after_merge() {
  local test_name="status: after a merge that brought in docs/ the copies are stale, fast-forward included, and sync brings them up"
  setup_sync "$test_name"
  local ok=0 how
  for how in --ff-only --no-ff; do
    git -C "$P" checkout -q -b "side$how"
    printf '\n### Lesson %s\n' "$how" >> "$P/docs/LEARNINGS.md"
    git -C "$P" commit -q -m side -- docs/LEARNINGS.md
    git -C "$P" checkout -q -
    run_reg status "$R" "$P"
    assert_rc 0 || ok=1
    git -C "$P" merge -q --no-edit "$how" "side$how"
    run_reg status "$R" "$P"
    assert_rc 1 || ok=1
    has "learnings=stale" "$how: the merge made the copy stale" || ok=1
    run_reg sync "$R" "$P"
    assert_rc 0 || ok=1
    run_reg status "$R" "$P"
    has "status=clean" || ok=1
  done
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_sync_asks_for_a_new_id() {
  local test_name="sync: an id the registry does not have stops it before anything is written; --new-mirror adds it"
  setup_sync "$test_name"
  local ok=0 before

  sed 's/id: "demo"/id: "renamed"/' "$P/docs/PROJECT_SUMMARY.md" > "$P/docs/tmp" && mv "$P/docs/tmp" "$P/docs/PROJECT_SUMMARY.md"
  before="$(snap)"
  run_reg sync "$R" "$P"
  assert_rc 4 || ok=1
  has "confirm: the registry has no details/renamed.md" || ok=1
  has "sync --new-mirror" || ok=1
  assert_output_contains "$(last_block)" "status=needs-confirmation" || ok=1
  assert_eq "$(snap)" "$before" "nothing is written before the answer" || ok=1
  # The option for the other reason does not answer this one.
  run_reg sync "$R" "$P" --overwrite-mirror
  assert_rc 4 || ok=1
  assert_eq "$(snap)" "$before" || ok=1

  run_reg sync "$R" "$P" --new-mirror
  assert_rc 0 || ok=1
  has "details=created" || ok=1
  assert_output_contains "$(last_block)" "status=synced" || ok=1
  assert_file_exists "$R/projects/details/renamed.md" || ok=1
  assert_file_exists "$R/projects/details/demo.md" "the mirror under the old id is not removed by a sync" || ok=1

  # register alone still creates a mirror: /kaizen-init-project registers with it.
  local Q="$TEST_HOME/fresh"
  write_summary "$Q/docs/PROJECT_SUMMARY.md" fresh "Fresh" planning 2026-04-01 2026-04-01
  run_reg register "$R" "$Q" --existing-only
  assert_rc 4 || ok=1
  assert_file_not_exists "$R/projects/details/fresh.md" || ok=1
  run_reg register "$R" "$Q"
  assert_rc 0 || ok=1
  has "details=created" || ok=1

  # The first lesson of a registered project is no new id.
  run_reg sync-index "$R"
  printf '# Learnings\n\n### First\n' > "$Q/docs/LEARNINGS.md"
  run_reg sync "$R" "$Q"
  assert_rc 0 || ok=1
  has "learnings=created" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_sync_keeps_text_of_the_mirror() {
  local test_name="sync, register: text that only a mirror has is not erased without --overwrite-mirror, whatever git calls the file"
  setup_sync "$test_name"
  local ok=0 before how
  local L="$R/projects/learnings/demo.md" D="$R/projects/details/demo.md"

  # Both project files are edited, so a guard that looks at one file after
  # writing the other leaves a trace.
  echo "new in docs" >> "$P/docs/PROJECT_SUMMARY.md"
  echo "new in docs" >> "$P/docs/LEARNINGS.md"
  for how in modified staged untracked ignored details; do
    git -C "$K" reset -q --hard
    case "$how" in
      modified) echo "ONLY HERE" >> "$L" ;;
      staged) echo "ONLY HERE" >> "$L"; git -C "$K" add "$L" ;;
      untracked)
        git -C "$K" rm -q --cached default/projects/learnings/demo.md
        git -C "$K" commit -q -m "untrack"
        echo "ONLY HERE" >> "$L" ;;
      ignored)
        echo "learnings/" > "$K/.git/info/exclude"
        echo "ONLY HERE" >> "$L" ;;
      details)
        : > "$K/.git/info/exclude"
        git -C "$K" add default/projects/learnings/demo.md
        git -C "$K" commit -q -m "track again"
        echo "ONLY HERE" >> "$D" ;;
    esac
    before="$(snap)"
    run_reg sync "$R" "$P"
    assert_rc 4 || { echo "  ($how)"; ok=1; }
    if [ "$how" = details ]; then
      has "confirm: projects/details/demo.md has uncommitted text" || ok=1
      hasnt "confirm: projects/learnings" || ok=1
    else
      has "confirm: projects/learnings/demo.md has uncommitted text" || ok=1
      hasnt "confirm: projects/details" || ok=1
    fi
    assert_output_contains "$(last_block)" "status=needs-confirmation" || ok=1
    run_reg register "$R" "$P"
    assert_rc 4 || { echo "  ($how, register)"; ok=1; }
    run_reg status "$R" "$P"
    has "note=a mirror has uncommitted text" "$how: status says it before the sync does" || ok=1
    run_reg sync "$R" "$P" --new-mirror
    assert_rc 4 || { echo "  ($how, --new-mirror)"; ok=1; }
    assert_eq "$(snap)" "$before" "$how: nothing is written before the answer" || ok=1
  done

  # The same text was staged in the project once and never committed: git still
  # has the object, but no history brings the text back.
  git -C "$K" reset -q --hard
  echo "ONLY STAGED" >> "$L"
  cp "$P/docs/LEARNINGS.md" "$TEST_HOME/learnings.bak"
  cp "$L" "$P/docs/LEARNINGS.md"
  git -C "$P" add docs/LEARNINGS.md
  git -C "$P" reset -q
  cp "$TEST_HOME/learnings.bak" "$P/docs/LEARNINGS.md"
  git -C "$P" cat-file -e "$(git hash-object --no-filters "$L")" \
    || { echo "  FAIL: the fixture should leave the object in the project's repository"; ok=1; }
  before="$(snap)"
  run_reg sync "$R" "$P"
  assert_rc 4 || ok=1
  has "confirm: projects/learnings/demo.md has uncommitted text" || ok=1
  assert_eq "$(snap)" "$before" "staged only: nothing is written before the answer" || ok=1

  # After the answer.
  run_reg sync "$R" "$P" --overwrite-mirror
  assert_rc 0 || ok=1
  assert_output_contains "$(last_block)" "status=synced" || ok=1
  cmp -s "$P/docs/PROJECT_SUMMARY.md" "$D" || { echo "  FAIL: --overwrite-mirror should copy"; ok=1; }

  # Text that was written into a mirror and committed: overwritten, and still in the history.
  echo "COMMITTED THERE" >> "$L"
  git -C "$K" commit -q -m "by hand" -- default/projects/learnings/demo.md
  run_reg sync "$R" "$P"
  assert_rc 0 || ok=1
  has "learnings=updated" || ok=1
  assert_output_contains "$(git -C "$K" show HEAD~1:default/projects/learnings/demo.md)" "COMMITTED THERE" || ok=1

  # A copy whose commit failed earlier is the project's own text, once the
  # project has committed it: no question.
  echo "third" >> "$P/docs/LEARNINGS.md"
  run_reg register "$R" "$P"
  git -C "$P" commit -q -m "third" -- docs/LEARNINGS.md
  echo "fourth" >> "$P/docs/LEARNINGS.md"
  run_reg sync "$R" "$P"
  assert_rc 0 || ok=1
  assert_output_contains "$(last_block)" "status=synced" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_sync_failures() {
  local test_name="sync: not committed is not synced; a broken table, a missing source, an opted-out project, and no git are told apart"
  setup_sync "$test_name"
  local ok=0 before

  # The commit fails (a hook): the files are written, and the result says so.
  echo "edit" >> "$P/docs/LEARNINGS.md"
  mkdir -p "$K/.git/hooks"
  printf '#!/bin/sh\nexit 1\n' > "$K/.git/hooks/pre-commit"
  chmod +x "$K/.git/hooks/pre-commit"
  run_reg sync "$R" "$P"
  assert_rc 3 || ok=1
  assert_output_contains "$(last_block)" "status=not-committed" || ok=1
  assert_output_not_contains "$(last_block)" "commit=" || ok=1
  has "[kaizen-knowledge-commit]" "the block of the commit is shown" || ok=1
  rm "$K/.git/hooks/pre-commit"
  run_reg sync "$R" "$P"
  assert_rc 0 || ok=1
  assert_output_contains "$(last_block)" "status=synced" || ok=1
  has "unpushed=not counted (no upstream" "the commits not pushed yet are part of what sync shows" || ok=1

  # The table cannot be rebuilt: found before the copies are made.
  cp "$R/projects/INDEX.md" "$TEST_HOME/index.bak"
  echo "# no table" > "$R/projects/INDEX.md"
  echo "edit 2" >> "$P/docs/LEARNINGS.md"
  before="$(snap)"
  run_reg sync "$R" "$P"
  assert_rc 1 || ok=1
  has "error=table header not found" || ok=1
  assert_output_contains "$(last_block)" "nothing was written" || ok=1
  assert_output_contains "$(last_block)" "status=error" || ok=1
  assert_eq "$(snap)" "$before" || ok=1
  cp "$TEST_HOME/index.bak" "$R/projects/INDEX.md"

  # Opted out.
  cp "$P/docs/PROJECT_SUMMARY.md" "$TEST_HOME/summary.bak"
  sed 's/^  status: .*/&\
  registry: false/' "$TEST_HOME/summary.bak" > "$P/docs/PROJECT_SUMMARY.md"
  before="$(snap)"
  run_reg sync "$R" "$P"
  assert_rc 0 || ok=1
  assert_output_contains "$(last_block)" "reason=registry: false in the frontmatter" || ok=1
  assert_output_contains "$(last_block)" "status=skipped" || ok=1
  assert_eq "$(snap)" "$before" || ok=1

  # No source.
  rm "$P/docs/PROJECT_SUMMARY.md"
  run_reg sync "$R" "$P"
  assert_rc 1 || ok=1
  has "source_lost=projects/details/demo.md" || ok=1
  assert_output_contains "$(last_block)" "status=error" || ok=1
  assert_eq "$(snap)" "$before" || ok=1
  cp "$TEST_HOME/summary.bak" "$P/docs/PROJECT_SUMMARY.md"

  # Usage.
  run_reg sync
  assert_rc 2 || ok=1
  run_reg sync "$R" "$P" --yes
  assert_rc 2 || ok=1
  run_reg sync "$TEST_HOME/no-such-registry" "$P"
  assert_rc 1 || ok=1
  has "registry directory does not exist" || ok=1

  # A knowledge directory without git: copied, and the result does not claim a commit.
  rm -rf "$K/.git"
  run_reg sync "$R" "$P"
  assert_rc 0 || ok=1
  has "learnings=updated" || ok=1
  assert_output_contains "$(last_block)" "commit=skipped (not a git repository)" || ok=1
  assert_output_contains "$(last_block)" "status=synced" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- lookup: what the registry holds under an id, before a project takes it ---

test_lookup() {
  local test_name="lookup: a row without a mirror comes back as frontmatter that gives the same cells"
  setup_registry "$test_name"
  local ok=0
  cat > "$R/projects/INDEX.md" <<'EOF'
# Project Registry

| ID | Project Name | Status | Keywords | Updated |
|----|--------------|--------|----------|---------|
| demo | A "quoted" a\|b C:\new | in progress | R, R Markdown, C#, a: b, 'q', [x] | 2026-02-17 |
| demo-2 | Prefix | released | other | 2026-02-18 |
| empty | | | | 2026-02-19 |
| short | Only a name |
| twice | First | planning | one | 2026-02-20 |
| twice | Second | planning | two | 2026-02-21 |
| mirrored | Mirrored | planning | m | 2026-02-22 |
EOF
  mkdir -p "$R/projects/details"
  write_summary "$R/projects/details/mirrored.md" mirrored Mirrored planning 2026-01-01 2026-02-22
  cp -R "$R" "$TEST_HOME/before"

  run_reg lookup "$R" demo
  assert_rc 0 || ok=1
  has "project_id=demo" || ok=1
  has "details=none" || ok=1
  has "row=exists" || ok=1
  has 'row_text: | demo | A "quoted" a\|b C:\new | in progress |' || ok=1
  has 'frontmatter:   name: "A \"quoted\" a|b C:\\new"' || ok=1
  has 'frontmatter:   status: "in progress"' || ok=1
  has "frontmatter:   keywords: [\"R\", \"R Markdown\", \"C#\", \"a: b\", \"'q'\", \"[x]\"]" || ok=1
  hasnt "warning:" || ok=1
  hasnt "Prefix" "the row of another id" || ok=1

  # The round trip: those lines in a details file give the cells back.
  local lines
  lines="$(sed -n 's/^frontmatter: //p' <<<"$REG_OUT")"
  printf -- '---\nproject:\n  id: "demo"\n%s\n  updated: "2026-02-17"\n---\n' "$lines" > "$TEST_HOME/demo.md"
  cp -R "$R" "$TEST_HOME/trip"
  cp "$TEST_HOME/demo.md" "$TEST_HOME/trip/projects/details/demo.md"
  run_reg sync-index "$TEST_HOME/trip"
  assert_rc 0 || ok=1
  assert_eq "$(grep '^| demo ' "$TEST_HOME/trip/projects/INDEX.md")" "$(grep '^| demo ' "$R/projects/INDEX.md")" \
    "the row made from the frontmatter lines" || ok=1

  # No value to carry over: no frontmatter line.
  run_reg lookup "$R" empty
  assert_rc 0 || ok=1
  has "row=exists" || ok=1
  hasnt "frontmatter:" || ok=1
  hasnt "warning:" || ok=1

  # A row with missing cells says so.
  run_reg lookup "$R" short
  assert_rc 0 || ok=1
  has 'frontmatter:   name: "Only a name"' || ok=1
  hasnt "frontmatter:   status" || ok=1
  has "warning: the row has 2 cells, expected 5" || ok=1

  # Two rows: the first is read, as sync-index does, and the other is shown.
  run_reg lookup "$R" twice
  assert_rc 0 || ok=1
  has 'frontmatter:   name: "First"' || ok=1
  has "warning: another row for id 'twice', which the next sync-index drops: | twice | Second |" || ok=1

  # A mirror: the row is not the question.
  run_reg lookup "$R" mirrored
  assert_rc 0 || ok=1
  has "details=exists" || ok=1
  hasnt "row=" || ok=1

  run_reg lookup "$R" nobody
  assert_rc 0 || ok=1
  has "details=none" || ok=1
  has "row=none" || ok=1
  hasnt "warning:" "the duplicates of another id are not reported" || ok=1

  diff -r "$TEST_HOME/before" "$R" || { echo "  FAIL: lookup wrote to the registry"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_lookup_not_judged() {
  local test_name="lookup: a table that cannot be read is an error, not 'no row'"
  setup_registry "$test_name"
  local ok=0
  printf '# Registry\n\nThe table was deleted by accident.\n' > "$R/projects/INDEX.md"
  run_reg lookup "$R" demo
  assert_rc 3 || ok=1
  has "row=unknown" || ok=1
  has "error=table header not found" || ok=1
  has "status=error" || ok=1
  hasnt "row=none" || ok=1

  # No INDEX.md: sync-index makes one from the template, so no row can be lost.
  rm "$R/projects/INDEX.md"
  run_reg lookup "$R" demo
  assert_rc 0 || ok=1
  has "row=none" || ok=1
  assert_file_not_exists "$R/projects/INDEX.md" || ok=1

  run_reg lookup "$TEST_HOME/no-such-registry" demo
  assert_rc 3 || ok=1
  has "error=registry directory does not exist" || ok=1
  run_reg lookup "$R" "../demo"
  assert_rc 3 || ok=1
  has "cannot be used as a file name" || ok=1
  run_reg lookup "$R"
  assert_rc 2 || ok=1
  run_reg lookup "$R" ""
  assert_rc 2 || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- A place that cannot be read is not an empty one ---

test_registry_out_of_sight() {
  local test_name="registry: a directory that cannot be read is an error, not 'no mirror'"
  setup_sync "$test_name"
  local ok=0 d mode before what
  # A second project, and something for every command to do.
  write_summary "$R/projects/details/other.md" other "Other" planning 2026-01-01 2026-01-02
  bash "$REGISTRY" sync-index "$R" >/dev/null
  git -C "$K" add -A
  git -C "$K" commit -q -m other
  echo "more" >> "$P/docs/PROJECT_SUMMARY.md"
  before="$(snap)"

  chmod 000 "$R/projects/details"
  if [ -r "$R/projects/details" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
    chmod 755 "$R/projects/details"
    record_result "$test_name" "$ok"
    teardown_test_env
    return 0
  fi
  chmod 755 "$R/projects/details"

  for d in projects/details projects/learnings projects; do
    for mode in 000 444 311; do
      what="$d $mode"
      chmod "$mode" "$R/$d"

      run_reg status "$R" "$P"
      assert_rc 3 || { echo "    ($what)"; ok=1; }
      has "error=$d cannot be read" "$what: status names the place" || ok=1
      has "status=error" "$what" || ok=1
      hasnt "=missing" "$what: status" || ok=1
      hasnt "fix=" "$what: a sync is not the remedy" || ok=1
      hasnt "source_lost" "$what: the project file is there" || ok=1

      run_reg sync-index "$R"
      assert_rc 1 || { echo "    ($what)"; ok=1; }
      has "error=$d cannot be read" "$what: sync-index names the place" || ok=1
      hasnt "kept" "$what: no row is reported as one without a mirror" || ok=1
      hasnt "index=" "$what: sync-index" || ok=1

      run_reg register "$R" "$P"
      assert_rc 1 || { echo "    ($what)"; ok=1; }
      has "error=$d cannot be read" "$what: register names the place" || ok=1
      hasnt "details=" "$what: register" || ok=1

      run_reg sync "$R" "$P"
      assert_rc 1 || { echo "    ($what)"; ok=1; }
      has "error=$d cannot be read" "$what: sync shows the reason" || ok=1
      assert_output_contains "$(last_block)" "status=error" "$what: sync" || ok=1
      hasnt "confirm:" "$what: the user has nothing to decide" || ok=1
      hasnt "never registered" "$what" || ok=1

      run_reg lookup "$R" demo
      assert_rc 3 || { echo "    ($what)"; ok=1; }
      has "error=$d cannot be read" "$what: lookup names the place" || ok=1
      hasnt "=none" "$what: lookup" || ok=1

      chmod 755 "$R/$d"
    done
  done
  assert_eq "$(snap)" "$before" "nothing was written" || ok=1

  # The registry itself, and the table.
  for mode in 000 444; do
    chmod "$mode" "$R"
    run_reg lookup "$R" demo
    assert_rc 3 || ok=1
    has "error=registry directory cannot be read" "$mode: the registry is there" || ok=1
    hasnt "source_lost" "$mode: lookup knows no project" || ok=1
    for what in status register sync; do
      run_reg "$what" "$R" "$P"
      has "error=registry directory cannot be read" "$mode $what" || ok=1
      hasnt "source_lost" "$mode $what: the project file is there" || ok=1
      run_reg "$what" "$R" "$TEST_HOME"
      has "source_lost=unknown" "$mode $what: a project without its file" || ok=1
    done
    chmod 755 "$R"
  done
  chmod 000 "$R/projects/INDEX.md"
  for what in "status $R $P" "sync-index $R" "lookup $R nobody"; do
    # shellcheck disable=SC2086
    run_reg $what
    has "error=projects/INDEX.md cannot be read" "$what" || ok=1
    has "status=error" "$what" || ok=1
  done
  chmod 644 "$R/projects/INDEX.md"

  run_reg sync "$R" "$P"
  assert_rc 0 "readable again" || ok=1
  assert_output_contains "$(last_block)" "status=synced" "readable again" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_project_out_of_sight() {
  local test_name="registry: docs/ that cannot be read does not mean the project file is lost"
  setup_sync "$test_name"
  local ok=0 mode sub before
  before="$(snap)"
  chmod 000 "$P/docs"
  if [ -r "$P/docs" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
    chmod 755 "$P/docs"
    record_result "$test_name" "$ok"
    teardown_test_env
    return 0
  fi

  for mode in 000 444; do
    chmod "$mode" "$P/docs"
    for sub in status register sync; do
      run_reg "$sub" "$R" "$P"
      if [ "$sub" = status ]; then assert_rc 3 || ok=1; else assert_rc 1 || ok=1; fi
      has "source_lost=unknown" "$mode $sub" || ok=1
      hasnt "source_lost=projects" "$mode $sub: nobody is told to restore it" || ok=1
      has "error=docs cannot be read" "$mode $sub" || ok=1
      hasnt "not found" "$mode $sub" || ok=1
    done
  done
  chmod 755 "$P/docs"

  # The mirror cannot be seen, and the project file is really gone: whether the
  # mirror is the last copy is not known.
  mv "$P/docs/PROJECT_SUMMARY.md" "$TEST_HOME/summary.md"
  chmod 000 "$R/projects/details"
  run_reg status "$R" "$P"
  chmod 755 "$R/projects/details"
  assert_rc 3 || ok=1
  has "source_lost=unknown" "an unreadable details/" || ok=1
  run_reg status "$R" "$P"
  has "source_lost=projects/details/demo.md" "readable: the mirror is named" || ok=1
  hasnt "unknown" || ok=1
  mv "$TEST_HOME/summary.md" "$P/docs/PROJECT_SUMMARY.md"

  # A single file.
  chmod 000 "$P/docs/PROJECT_SUMMARY.md"
  for sub in status register; do
    run_reg "$sub" "$R" "$P"
    has "error=docs/PROJECT_SUMMARY.md cannot be read" "$sub" || ok=1
    hasnt "frontmatter" "$sub: nobody is told to add one" || ok=1
    hasnt "source_lost" "$sub: the file is there" || ok=1
  done
  chmod 644 "$P/docs/PROJECT_SUMMARY.md"
  chmod 000 "$P/docs/LEARNINGS.md"
  echo "more" >> "$P/docs/PROJECT_SUMMARY.md"
  for sub in status register; do
    run_reg "$sub" "$R" "$P"
    has "error=docs/LEARNINGS.md cannot be read" "$sub" || ok=1
    hasnt "details=" "$sub: stopped before the first copy" || ok=1
  done
  chmod 644 "$P/docs/LEARNINGS.md"
  for sub in details learnings; do
    chmod 000 "$R/projects/$sub/demo.md"
    run_reg status "$R" "$P"
    assert_rc 3 || ok=1
    has "error=projects/$sub/demo.md cannot be read" "status" || ok=1
    hasnt "=stale" "status: $sub" || ok=1
    run_reg register "$R" "$P"
    assert_rc 1 || ok=1
    has "error=projects/$sub/demo.md cannot be read" "register" || ok=1
    chmod 644 "$R/projects/$sub/demo.md"
  done
  assert_eq "$(snap)" "$before" "nothing was written" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# One unreadable mirror of another project does not stop everybody else.
test_details_file_unreadable() {
  local test_name="registry: a details file that cannot be read is not one without frontmatter"
  setup_registry "$test_name"
  local ok=0 D="$R/projects/details" awk_bin
  mkdir -p "$D"
  write_summary "$D/demo.md" demo "Demo" planning 2026-01-01 2026-01-02
  write_summary "$D/shy.md" shy "Shy" planning 2026-01-03 2026-01-04
  bash "$REGISTRY" sync-index "$R" >/dev/null
  chmod 000 "$D/shy.md"
  if [ -r "$D/shy.md" ]; then
    echo "  (skipped: cannot create an unreadable file here, e.g. running as root)"
  else
    run_reg sync-index "$R"
    assert_rc 0 || ok=1
    has "index=unchanged" "the row is carried over" || ok=1
    has "warning: details/shy.md: could not be read" || ok=1
    has "kept: shy (details/shy.md could not be read; row carried over as is — make the file readable, then run sync-index again)" || ok=1
    hasnt "frontmatter" || ok=1
    hasnt "unregister" "it is registered" || ok=1
  fi
  chmod 644 "$D/shy.md"

  # A row that has no details file at all still gets the old advice.
  rm "$D/shy.md"
  run_reg sync-index "$R"
  has "kept: shy (no details/shy.md; row carried over as is — register the project, or unregister it to remove the row)" || ok=1

  # The reader fails on a file that is readable.
  awk_bin="$(type -P awk)"
  mkdir -p "$TEST_HOME/shim"
  cat > "$TEST_HOME/shim/awk" <<EOF
#!/bin/bash
case "\${*: -1}" in *PROJECT_SUMMARY.md) exit 2 ;; esac
exec "$awk_bin" "\$@"
EOF
  chmod +x "$TEST_HOME/shim/awk"
  REG_RC=0
  REG_OUT=$(PATH="$TEST_HOME/shim:$PATH" bash "$REGISTRY" status "$R" "$P" 2>&1) || REG_RC=$?
  assert_rc 3 || ok=1
  has "error=docs/PROJECT_SUMMARY.md could not be read" "status" || ok=1
  REG_RC=0
  REG_OUT=$(PATH="$TEST_HOME/shim:$PATH" bash "$REGISTRY" register "$R" "$P" 2>&1) || REG_RC=$?
  assert_rc 1 || ok=1
  has "error=docs/PROJECT_SUMMARY.md could not be read" "register" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run all tests ---

echo "=== kaizen-registry.sh tests ==="
echo ""

test_register_copies
test_register_through_link
test_register_guards
test_sync_index_lifecycle
test_frontmatter_forms
test_migration_keeps_rows
test_sync_index_warnings
test_sync_index_dry_run_and_errors
test_status
test_templates_round_trip
test_entry_count_not_counted
test_sync_done
test_status_after_merge
test_sync_asks_for_a_new_id
test_sync_keeps_text_of_the_mirror
test_sync_failures
test_lookup
test_lookup_not_judged
test_registry_out_of_sight
test_project_out_of_sight
test_details_file_unreadable

print_results
