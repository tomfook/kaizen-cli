#!/bin/bash
# Structural tests for /kaizen-update-docs as a skill directory
# (skills/kaizen-update-docs/{SKILL.md,REF_CHECK.md,CASES.md}).
# Usage: bash tests/test_update_docs_structure.sh
#
# SKILL.md is read on every run; REF_CHECK.md and CASES.md hold the sections
# that are read on a condition. Nothing fails at runtime when the two drift
# apart: a section without a row in the table of SKILL.md is never read, and a
# row that names a missing section sends its reader nowhere. What each section
# says is fixed in tests/test_update_docs_flow.sh and tests/test_ref_grep.sh.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

DIST="$KAIZEN_CLI_DIR/framework/.claude"
SKILL_DIR="$DIST/skills/kaizen-update-docs"
SKILL="$SKILL_DIR/SKILL.md"
SKILL_PATH=".claude/skills/kaizen-update-docs"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
KAIZEN_INIT="$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh"
CHECK_REFS="$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py"

# --- Helpers ---

# supporting_files <skill dir> — the names of the files beside SKILL.md, one per line
supporting_files() {
  local f
  for f in "$1"/*.md; do
    [ "$(basename "$f")" = "SKILL.md" ] || basename "$f"
  done
}

# table_targets <skill dir> — "<file> § <heading>" of each row of the table of reading conditions
table_targets() {
  bash "$EXTRACT" "$1/SKILL.md" '分冊と読む条件' \
    | sed -n 's/^| [^|][^|]* | `\.claude\/skills\/kaizen-update-docs\/\([A-Z_]*\.md § .*\)` |$/\1/p'
}

# section_targets <skill dir> — "<file> § <heading>" of each H2 of the supporting files
section_targets() {
  local name
  supporting_files "$1" | while IFS= read -r name; do
    bash "$EXTRACT" --list "$1/$name" | sed -n "s/^.*[[:space:]]## \(.*\)\$/$name § \1/p"
  done
}

# compare_table <skill dir> — what is in the table only (<) and in the files only (>); nothing when they agree
compare_table() {
  local rows sections
  rows="$(table_targets "$1" | sort)"
  sections="$(section_targets "$1" | sort)"
  if [ "$rows" != "$sections" ]; then
    diff <(printf '%s\n' "$rows") <(printf '%s\n' "$sections") | grep '^[<>]'
  fi
  return 0
}

# drop_line <file> <fixed string> — the file without the one line that contains the string
drop_line() {
  if [ "$(grep -cF -- "$2" "$1")" != "1" ]; then
    echo "  FAIL: fixture: '$2' should be on one line of $(basename "$1")"
    return 1
  fi
  grep -vF -- "$2" "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# --- Test 1: layout ---
test_layout() {
  local test_name="update-docs: a skill directory, no command of the same name, started by the user"
  setup_test_env "$test_name"
  local ok=0 names

  assert_file_exists "$SKILL" || ok=1
  # A command and a skill of the same name would both register /kaizen-update-docs.
  assert_file_not_exists "$DIST/commands/kaizen-update-docs.md" || ok=1
  names="$(supporting_files "$SKILL_DIR" | tr '\n' ' ')"
  [ "$names" = "CASES.md REF_CHECK.md " ] || { echo "  FAIL: supporting files: '$names' (want CASES.md and REF_CHECK.md)"; ok=1; }
  # A commit request must not start it (the range of that request is in the commit skill).
  assert_file_contains "$SKILL" "Run it when the user asks for it (/kaizen-update-docs)." || ok=1
  assert_output_contains "$(sed -n '1,/^# /p' "$SKILL" | tr -s '\n ' ' ')" "Do not start it on your own initiative." || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: every conditional section has a row, and every row a section ---
test_table_and_sections_agree() {
  local test_name="update-docs: each section of the supporting files has a reading condition in SKILL.md, and each condition a section"
  setup_test_env "$test_name"
  local ok=0 diff_out n target copy="$TEST_HOME/copy"

  diff_out="$(compare_table "$SKILL_DIR")"
  if [ -n "$diff_out" ]; then
    echo "  FAIL: the table and the sections differ (<: a row without a section, >: a section nobody is told to read)"
    printf '%s\n' "$diff_out" | sed 's/^/    | /'
    ok=1
  fi
  # "They agree" must not be reached by reading nothing on both sides.
  n="$(table_targets "$SKILL_DIR" | wc -l | tr -d ' ')"
  [ "$n" -ge 8 ] || { echo "  FAIL: $n rows read from the table (want at least 8)"; ok=1; }

  # The table is above the steps: a condition that is met in Step 1 is known by then.
  # In bytes: without it this failed on macOS only (CI, 2026-12-25). Inferred, not
  # reproduced: `==` in that awk follows the collation, where Japanese headings tie.
  if ! LC_ALL=C awk '$0 == "## 分冊と読む条件" { a = NR } $0 == "## 実行手順" { b = NR } END { exit !(a && b && a < b) }' "$SKILL"; then
    echo "  FAIL: the table of reading conditions should come before the steps"
    ok=1
  fi

  # Each section is named once more, in the step where its condition is met.
  while IFS= read -r target; do
    if [ "$(grep -cF -- "\`$SKILL_PATH/$target\`" "$SKILL")" -lt 2 ]; then
      echo "  FAIL: '$target' is in the table only; the step where its condition is met should name it too"
      ok=1
    fi
  done < <(table_targets "$SKILL_DIR")

  # The comparison sees a loss on either side.
  mkdir -p "$copy"
  cp "$SKILL_DIR"/*.md "$copy/"
  drop_line "$copy/SKILL.md" "| \`$SKILL_PATH/CASES.md § 切り出し時の記載形式\` |" || ok=1
  assert_output_contains "$(compare_table "$copy")" "> CASES.md § 切り出し時の記載形式" "a section without a row is seen" || ok=1
  cp "$SKILL_DIR"/*.md "$copy/"
  drop_line "$copy/REF_CHECK.md" "## 参照チェックの読み方" || ok=1
  assert_output_contains "$(compare_table "$copy")" "< REF_CHECK.md § 参照チェックの読み方" "a row without a section is seen" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: what every run needs stays in SKILL.md ---
# A step that is moved behind a condition is skipped in the runs that do not
# meet it, and nothing reports it.
test_every_run_steps_stay() {
  local test_name="update-docs: the steps of every run are in SKILL.md, not behind a condition"
  setup_test_env "$test_name"
  local ok=0 item f
  for item in \
    '**教訓の棚卸し**' \
    '**auto memoryの棚卸し**' \
    '**実施の証跡を Step 3 に書く（必須）**' \
    '**承認範囲のルール**' \
    '**節を書き換えたら、節全体を読み返す（必須）**' \
    '**参照の確認（必須）**' \
    '- このファイルを更新する回は、`updated` の日付も更新する。'; do
    assert_file_contains "$SKILL" "$item" || ok=1
    # The bold label starts the step; a supporting file may mention it, but not carry it.
    for f in REF_CHECK.md CASES.md; do
      if grep -qF -- "$item" "$SKILL_DIR/$f"; then
        echo "  FAIL: '$item' should not be in $f"
        ok=1
      fi
    done
  done

  # The whole file is loaded on every run. The limit is the "over" mark that the
  # command itself uses for a file of docs/ (105,802 bytes before the last split).
  local bytes
  bytes="$(wc -c < "$SKILL" | tr -d ' ')"
  if [ "$bytes" -gt 102400 ]; then
    echo "  FAIL: SKILL.md has $bytes bytes (limit 102400): move what only some runs need to CASES.md"
    ok=1
  fi

  # After a compaction, Claude Code may put back only the beginning of a long
  # skill (seen with a 200K context window: this file was cut inside Step 2, and
  # invoking the skill again brought back all of it). The line that says so has
  # to stand before the part that can be missing.
  local cut_line='**会話の圧縮をはさんだら**: ' at first
  at="$(grep -nF -- "$cut_line" "$SKILL" | head -1 | cut -d: -f1 || true)"
  first="$(grep -n '^## ' "$SKILL" | head -1 | cut -d: -f1)"
  if [ -z "$at" ] || [ "$at" -ge "$first" ]; then
    echo "  FAIL: the line on compaction should stand above the first section (line: '${at:-none}', first section: $first)"
    ok=1
  fi
  assert_file_contains "$SKILL" "切れていたら、続ける前にこのスキルを発動し直し、途中だった Step から続ける" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: the references into the directory resolve, and none is left to the old file ---
test_references() {
  local test_name="update-docs: references into the skill directory resolve, and nothing distributed points at the old command file"
  setup_test_env "$test_name"
  local ok=0 ref file heading n=0 old=".claude/commands/kaizen-""update-docs.md" docs="$KAIZEN_CLI_DIR/docs"

  while IFS= read -r ref; do
    [ -n "$ref" ] || continue
    n=$((n + 1))
    file="${ref%% § *}"
    heading="${ref#* § }"
    if ! bash "$EXTRACT" "$KAIZEN_CLI_DIR/framework/$file" "$heading" >/dev/null 2>&1; then
      echo "  FAIL: '$ref' is referred to, and there is no such section"
      ok=1
    fi
  done < <(cat "$DIST"/skills/*/*.md "$DIST"/commands/*.md "$DIST"/agents/*.md "$KAIZEN_CLI_DIR/CLAUDE.md" "$KAIZEN_CLI_DIR"/.claude/rules/*.md \
             | tr '`' '\n' | grep -E '^\.claude/skills/kaizen-update-docs/[A-Z_]+\.md § ' | sort -u)
  [ "$n" -ge 9 ] || { echo "  FAIL: $n references found (want at least 9)"; ok=1; }

  if grep -rnF -- "$old" "$KAIZEN_CLI_DIR/framework" "$KAIZEN_CLI_DIR/tests" "$KAIZEN_CLI_DIR/CLAUDE.md"; then
    echo "  FAIL: the lines above point at the old command file"
    ok=1
  fi

  # The two scripts and skills that send a reader here name the file he has to open.
  assert_file_contains "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" "$SKILL_PATH/REF_CHECK.md § 参照チェックの読み方" || ok=1

  # In a project the paths are read through the link: the references hold there as well.
  if command -v python3 >/dev/null 2>&1; then
    mkdir -p "$TEST_HOME/project/docs"
    bash "$KAIZEN_INIT" sync-links "$TEST_HOME/project" >/dev/null 2>&1 || { echo "  FAIL: sync-links failed"; ok=1; }
    table_targets "$SKILL_DIR" | sed "s|^\(.*\)\$|- \`$SKILL_PATH/\1\`|" > "$TEST_HOME/project/docs/NOTES.md"
    n="$(wc -l < "$TEST_HOME/project/docs/NOTES.md" | tr -d ' ')"
    ref="$(python3 "$CHECK_REFS" --project "$TEST_HOME/project" 2>&1)" || ok=1
    assert_output_contains "$ref" "references OK $n / OK~ 0 / MISS 0" || ok=1
  fi

  # Both languages tell an existing project what to do.
  for file in "$docs/QUICKSTART.md" "$docs/QUICKSTART.ja.md"; do
    assert_output_contains "$(grep -F '`sync-links`' "$file" | grep -F '`/kaizen-reflect-learning`')" '`/kaizen-update-docs`' \
      "$(basename "$file") should name /kaizen-update-docs in the note on commands that are not found after an update" || ok=1
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: a project linked before the move is repaired by sync-links ---
test_migration_from_command() {
  local test_name="update-docs: sync-links replaces the old command link with the skill directory"
  setup_test_env "$test_name"
  local ok=0 out rc=0 name="kaizen-update-docs" project="$TEST_HOME/project"

  mkdir -p "$project/.claude/commands"
  ln -s "$DIST/commands/$name.md" "$project/.claude/commands/$name.md"

  out=$(bash "$KAIZEN_INIT" check-links "$project" 2>&1) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: check-links should report drift (exit 1), got $rc"; ok=1; }
  assert_output_contains "$out" "dangling: commands/$name.md" || ok=1
  assert_output_contains "$out" "missing: skills/$name" || ok=1

  rc=0
  out=$(bash "$KAIZEN_INIT" sync-links "$project" 2>&1) || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: sync-links should succeed, got $rc"; ok=1; }
  assert_output_contains "$out" "removed: commands/$name.md" || ok=1
  assert_output_contains "$out" "linked: skills/$name" || ok=1
  if [ -e "$project/.claude/commands/$name.md" ] || [ -L "$project/.claude/commands/$name.md" ]; then
    echo "  FAIL: the old command link should be gone"
    ok=1
  fi
  # The supporting files are reached through the one link.
  assert_file_contains "$project/$SKILL_PATH/REF_CHECK.md" "## 参照チェックの読み方" || ok=1
  assert_file_exists "$project/$SKILL_PATH/CASES.md" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run ---
echo "=== kaizen-update-docs structure tests ==="
echo ""
test_layout
test_table_and_sections_agree
test_every_run_steps_stay
test_references
test_migration_from_command

print_results
