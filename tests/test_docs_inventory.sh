#!/bin/bash
# Tests for framework/bin/kaizen-docs-inventory.sh, and for the evidence that
# /kaizen-update-docs has to show.
# Usage: bash tests/test_docs_inventory.sh
#
# Runs in isolated temp directories — does not affect the real environment.
# The fixtures reproduce what a count by eye gets wrong without an error: a file
# that has no final newline, a memory file the index does not point to, a memory
# directory that is not there (which is not "zero memories"), and a file that
# cannot be read (which makes every total a lower bound).

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

DOCS_INV="$KAIZEN_CLI_DIR/framework/bin/kaizen-docs-inventory.sh"
UPDATE_DOCS="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs/SKILL.md"

HAVE_PYTHON=0
if command -v python3 >/dev/null 2>&1; then HAVE_PYTHON=1; fi

# --- Helpers ---

# run_doc <args...> — sets DOC_OUT (stdout + stderr), DOC_RC
run_doc() {
  DOC_RC=0
  DOC_OUT=$(bash "$DOCS_INV" "$@" 2>&1) || DOC_RC=$?
}

has() { assert_output_contains "$DOC_OUT" "$1" "${2:-output should contain '$1'}"; }
hasnt() { assert_output_not_contains "$DOC_OUT" "$1" "${2:-output should not contain '$1'}"; }
rc_is() {
  if [ "$DOC_RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: exit code $DOC_RC (want $1)"
  printf '%s\n' "$DOC_OUT" | sed 's/^/    | /'
  return 1
}

# lines_file <path> <n> — a file of exactly n lines
lines_file() {
  awk -v n="$2" 'BEGIN { for (i = 1; i <= n; i++) print "line " i }' > "$1"
}

# make_project <dir> — CLAUDE.md (10 lines), three docs, a subdirectory, a picture
make_project() {
  local p="$1"
  mkdir -p "$p/docs/plans/old"
  lines_file "$p/CLAUDE.md" 10
  cat > "$p/docs/GUIDE.md" <<'EOF'
# Guide

## Real heading

Text.
EOF
  printf 'one\ntwo\nthree without a newline' > "$p/docs/NOTES.md"
  lines_file "$p/docs/PROJECT_SUMMARY.md" 7
  lines_file "$p/docs/plans/PLAN.md" 4
  lines_file "$p/docs/plans/old/PLAN_2025.md" 6
  echo "not markdown" > "$p/docs/plans/data.csv"
  echo "png" > "$p/docs/diagram.png"
}

# --- Test 1: what there is to read ---
test_reading_totals() {
  local test_name="docs inventory: every .md under docs/ is listed, and the total is the sum"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj"
  make_project "$p"

  run_doc --project "$p"
  rc_is 0 || ok=1
  has "[kaizen-docs-inventory]" || ok=1
  has "claude_md=10 line(s), " || ok=1
  has "; ok (190 line(s) below 200, " || ok=1
  has "doc: 5 line(s), " || ok=1
  has " byte(s) docs/GUIDE.md" || ok=1
  has "doc: 3 line(s), 31 byte(s) docs/NOTES.md" "a last line without a newline is a line" || ok=1
  has "doc: 7 line(s), " || ok=1
  has "docs=3 file(s), 15 line(s) directly under docs/" || ok=1
  has "docs_subdir: docs/plans/ 2 file(s), 10 line(s)" "a subdirectory is summed, nested files included" || ok=1
  hasnt "docs_subdir: docs/plans/old/" "only the directories directly under docs/ get a row" || ok=1
  hasnt "data.csv" || ok=1
  has "docs_other=1 file(s) directly under docs/ that are not .md" || ok=1
  has "read_all=4 file(s), 25 line(s) (CLAUDE.md and the .md files directly under docs/)" || ok=1
  has "status=ok" || ok=1
  # The learnings block follows, and a project without a lessons file is not an error.
  has "[kaizen-learnings-inventory]" || ok=1
  has "file=docs/LEARNINGS.md" "the learnings block is the one a direct call prints" || ok=1
  has "status=no-file" || ok=1

  # The default project is the current directory.
  local first="$DOC_OUT"
  DOC_RC=0
  DOC_OUT=$(cd "$p" && bash "$DOCS_INV" 2>&1) || DOC_RC=$?
  rc_is 0 || ok=1
  if [ "$DOC_OUT" != "$first" ]; then
    echo "  FAIL: --project <dir> and a call from inside <dir> should print the same block"
    ok=1
  fi

  # No CLAUDE.md and no docs/: said, not counted as zero lines of something.
  mkdir -p "$TEST_HOME/empty"
  run_doc --project "$TEST_HOME/empty"
  rc_is 0 || ok=1
  has "claude_md=absent" || ok=1
  has "docs=absent" || ok=1
  has "read_all=0 file(s), 0 line(s)" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: the CLAUDE.md marks ---

# bytes_file <path> <bytes> — one line of exactly <bytes> bytes, newline included
bytes_file() {
  awk -v n="$2" 'BEGIN { for (i = 1; i < n; i++) printf "x"; print "" }' > "$1"
}

test_claude_md_marks() {
  local test_name="docs inventory: CLAUDE.md is read against its line marks and its byte marks, and the heavier axis is named"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj"
  mkdir -p "$p"

  # Lines alone (the fixture lines are short).
  lines_file "$p/CLAUDE.md" 199
  run_doc --project "$p"
  rc_is 0 || ok=1
  has "claude_md=199 line(s), " || ok=1
  has "; ok (1 line(s) below 200, " || ok=1

  lines_file "$p/CLAUDE.md" 200
  run_doc --project "$p"
  rc_is 0 "200 lines is a suggestion, not a defect" || ok=1
  has "; consider by lines (200 line(s) or more, 100 line(s) left before 300 " || ok=1
  has "status=ok" || ok=1

  lines_file "$p/CLAUDE.md" 300
  run_doc --project "$p"
  rc_is 0 || ok=1
  has "; consider by lines (200 line(s) or more, 0 line(s) left before 300 " || ok=1

  lines_file "$p/CLAUDE.md" 301
  run_doc --project "$p"
  rc_is 1 || ok=1
  has "; over by lines (1 line(s) past 300 " || ok=1
  has "status=attention" || ok=1

  # Bytes alone: one line, so the line count is far inside its marks. This is
  # the file a line count passes at any size.
  bytes_file "$p/CLAUDE.md" 11999
  run_doc --project "$p"
  rc_is 0 || ok=1
  has "claude_md=1 line(s), 11999 byte(s); ok (199 line(s) below 200, 1 byte(s) below 12000)" || ok=1

  bytes_file "$p/CLAUDE.md" 12000
  run_doc --project "$p"
  rc_is 0 "12000 bytes is a suggestion, not a defect" || ok=1
  has "claude_md=1 line(s), 12000 byte(s); consider by bytes (12000 byte(s) or more, 6000 byte(s) left before 18000 " || ok=1
  hasnt "; ok (" "a file past a byte mark is not ok" || ok=1
  has "status=ok" || ok=1

  bytes_file "$p/CLAUDE.md" 18000
  run_doc --project "$p"
  rc_is 0 || ok=1
  has "; consider by bytes (12000 byte(s) or more, 0 byte(s) left before 18000 " || ok=1

  bytes_file "$p/CLAUDE.md" 18001
  run_doc --project "$p"
  rc_is 1 || ok=1
  has "claude_md=1 line(s), 18001 byte(s); over by bytes (1 byte(s) past 18000 " || ok=1
  has "status=attention" || ok=1

  # Both axes: the heavier one decides, and only the axes at that level are named.
  bytes_file "$TEST_HOME/long" 12000; lines_file "$TEST_HOME/short" 199
  cat "$TEST_HOME/long" "$TEST_HOME/short" > "$p/CLAUDE.md"
  run_doc --project "$p"
  has "; consider by lines and bytes (200 line(s) or more, 100 line(s) left before 300; 12000 byte(s) or more, " || ok=1
  bytes_file "$TEST_HOME/long" 18001; lines_file "$TEST_HOME/short" 199
  cat "$TEST_HOME/long" "$TEST_HOME/short" > "$p/CLAUDE.md"
  run_doc --project "$p"
  rc_is 1 "lines at 'consider' do not soften bytes at 'over'" || ok=1
  has "claude_md=200 line(s), " || ok=1
  has "; over by bytes (" || ok=1
  bytes_file "$TEST_HOME/long" 18001; lines_file "$TEST_HOME/short" 300
  cat "$TEST_HOME/long" "$TEST_HOME/short" > "$p/CLAUDE.md"
  run_doc --project "$p"
  rc_is 1 || ok=1
  has "; over by lines and bytes (1 line(s) past 300; " || ok=1

  # The size could not be taken: not judged, never ok.
  local shim="$TEST_HOME/shim"
  mkdir -p "$shim"
  printf '#!/bin/sh\nexit 1\n' > "$shim/wc"
  chmod +x "$shim/wc"
  lines_file "$p/CLAUDE.md" 10
  DOC_RC=0
  DOC_OUT=$(PATH="$shim:$PATH" bash "$DOCS_INV" --project "$p" 2>&1) || DOC_RC=$?
  rc_is 3 || ok=1
  has "unread: CLAUDE.md" || ok=1
  hasnt "claude_md=" "a size that could not be taken has no verdict" || ok=1
  has "status=incomplete" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: the memory directory against its index ---
test_memory_index() {
  local test_name="docs inventory: MEMORY.md and the memory files are compared in both directions"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" m="$TEST_HOME/outside/memory"
  make_project "$p"
  mkdir -p "$m"

  cat > "$m/a.md" <<'EOF'
---
name: alpha
description: first
---

See [[beta-note]], [[b]] and [[nowhere]].
EOF
  cat > "$m/b.md" <<'EOF'
---
name: "beta-note"
description: second
---

Body.
EOF
  cat > "$m/c.md" <<'EOF'
---
description: no name here
---

Back to [[alpha]].
EOF
  cat > "$m/MEMORY.md" <<'EOF'
- [Alpha](a.md) — first
- [Beta](./b.md) — second, and [Gone](gone.md) — removed long ago
- [Elsewhere](https://example.com/z.md) — not a memory file
EOF

  run_doc --project "$p" --memory "$m"
  rc_is 1 || ok=1
  has "memory=3 file(s)" "MEMORY.md is the index, not a memory" || ok=1
  has "memory_dir=" || ok=1
  has "memory: 6 line(s) a.md" || ok=1
  hasnt "line(s) MEMORY.md" || ok=1
  has "memory_index=present" || ok=1
  has "memory_unindexed=1" || ok=1
  has "memory_unindexed: c.md" || ok=1
  hasnt "memory_unindexed: b.md" "./b.md in the index is b.md" || ok=1
  has "memory_missing=1" || ok=1
  has "memory_missing: gone.md" || ok=1
  hasnt "memory_missing: https" "a URL is not a memory file" || ok=1
  # Links answer to the name in the frontmatter and to the file name.
  has "memory_links=4 (unresolved 1)" || ok=1
  has "memory_unresolved: [[nowhere]] in a.md" || ok=1
  hasnt "memory_unresolved: [[beta-note]]" "a quoted name: is a name" || ok=1
  hasnt "memory_unresolved: [[b]]" "the file name answers too" || ok=1
  has "note=MEMORY.md and the memory files disagree" || ok=1
  has "status=attention" || ok=1

  # Index and files agree; an unresolved link alone is information.
  cat > "$m/MEMORY.md" <<'EOF'
- [Alpha](a.md) — first
- [Beta](b.md) — second
- [Gamma](c.md) — third
EOF
  run_doc --project "$p" --memory "$m"
  rc_is 0 "a link to a memory that is not written yet is allowed" || ok=1
  has "memory_unindexed=0" || ok=1
  has "memory_missing=0" || ok=1
  has "memory_links=4 (unresolved 1)" || ok=1
  has "status=ok" || ok=1

  # A relative --memory is relative to the caller, not to the project.
  DOC_RC=0
  DOC_OUT=$(cd "$TEST_HOME/outside" && bash "$DOCS_INV" --project "$p" --memory memory 2>&1) || DOC_RC=$?
  rc_is 0 || ok=1
  has "memory=3 file(s)" || ok=1

  # Every file is indexed, and the index still points to one that is gone.
  echo "- [Gone](gone.md) — removed long ago" >> "$m/MEMORY.md"
  run_doc --project "$p" --memory "$m"
  rc_is 1 "a pointer to a missing file alone needs a decision" || ok=1
  has "memory_unindexed=0" || ok=1
  has "memory_missing=1" || ok=1

  # Files and no index: nothing points to them.
  rm "$m/MEMORY.md"
  run_doc --project "$p" --memory "$m"
  rc_is 1 || ok=1
  has "memory_index=absent" || ok=1
  has "memory_unindexed=3" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: no memory is not zero memories ---
test_memory_absent() {
  local test_name="docs inventory: not given, not found, and empty are three different answers"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj"
  make_project "$p"

  run_doc --project "$p"
  rc_is 0 || ok=1
  has "memory=not-given" || ok=1
  has "note=no memory directory was passed" || ok=1
  hasnt "memory=0" "nothing was counted, so no count is printed" || ok=1
  hasnt "memory_unindexed=" || ok=1

  run_doc --project "$p" --memory "$TEST_HOME/nowhere/memory"
  rc_is 1 "a path that is not there is a path to check" || ok=1
  has "memory=no-dir ($TEST_HOME/nowhere/memory)" || ok=1
  has "note=the memory directory does not exist" || ok=1
  hasnt "memory=0" || ok=1
  hasnt "memory_unindexed=" || ok=1
  has "status=attention" || ok=1

  mkdir -p "$TEST_HOME/memory"
  run_doc --project "$p" --memory "$TEST_HOME/memory"
  rc_is 0 || ok=1
  has "memory=0 file(s)" || ok=1
  has "memory_index=absent" || ok=1
  has "memory_unindexed=0" || ok=1
  has "memory_links=0 (unresolved 0)" || ok=1
  has "memory_refs=skipped (no memory file)" || ok=1
  has "status=ok" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: references in the memory files ---
test_memory_refs() {
  local test_name="docs inventory: a memory that points to a heading that is gone is reported"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" m="$TEST_HOME/memory"
  make_project "$p"
  mkdir -p "$m"
  echo "- [Note](note.md) — a pointer" > "$m/MEMORY.md"

  if [ "$HAVE_PYTHON" -eq 1 ]; then
    printf '%s\n' '---' 'name: note' '---' '' 'Details are in `docs/GUIDE.md § Real heading`.' > "$m/note.md"
    run_doc --project "$p" --memory "$m"
    rc_is 0 || ok=1
    has "memory_refs=scanned 2 file(s) / references OK 1 " || ok=1
    has " MISS 0 " || ok=1
    hasnt "memory_ref: MISS" || ok=1

    printf '%s\n' '---' 'name: note' '---' '' 'Details are in `docs/GUIDE.md § Heading that was renamed`.' > "$m/note.md"
    run_doc --project "$p" --memory "$m"
    rc_is 1 || ok=1
    has " MISS 1 " || ok=1
    has "memory_ref: MISS " || ok=1
    has "Heading that was renamed" || ok=1
    has "status=attention" || ok=1
  else
    echo "  (the reference cases are skipped: python3 not available)"
  fi

  # Without python3 the check is skipped and says so; the rest is still measured.
  local shim="$TEST_HOME/shim" c bash_bin
  mkdir -p "$shim"
  for c in bash dirname basename awk wc tr find sort grep sed tail head cat git date; do
    ln -s "$(command -v "$c")" "$shim/$c"
  done
  bash_bin="$(command -v bash)"
  DOC_RC=0
  DOC_OUT=$(PATH="$shim" "$bash_bin" "$DOCS_INV" --project "$p" --memory "$m" 2>&1) || DOC_RC=$?
  rc_is 0 || ok=1
  has "memory=1 file(s)" || ok=1
  has "memory_refs=skipped (python3 not found" || ok=1
  hasnt "memory_ref: MISS" || ok=1
  has "status=ok" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6: a file that cannot be read ---
test_incomplete() {
  local test_name="docs inventory: an unreadable file makes the totals a lower bound, and the exit code says so"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" m="$TEST_HOME/memory"
  make_project "$p"
  # A link that points nowhere: unreadable for every user, root included.
  ln -s "$TEST_HOME/gone.md" "$p/docs/BROKEN.md"

  run_doc --project "$p"
  rc_is 3 || ok=1
  has "unread: docs/BROKEN.md" || ok=1
  has "docs=3 file(s), 15 line(s) directly under docs/" "the readable files are still counted" || ok=1
  has "the numbers above are a lower bound" || ok=1
  has "status=incomplete" || ok=1
  hasnt "status=ok" "the docs block must not report ok" || ok=1

  rm "$p/docs/BROKEN.md"
  ln -s "$TEST_HOME/gone.md" "$p/docs/plans/BROKEN.md"
  run_doc --project "$p"
  rc_is 0 "find lists regular files; a dangling link in a subdirectory is not one" || ok=1
  rm "$p/docs/plans/BROKEN.md"

  rm "$p/CLAUDE.md" && mkdir "$p/CLAUDE.md"
  run_doc --project "$p"
  rc_is 3 || ok=1
  has "unread: CLAUDE.md" || ok=1
  hasnt "claude_md=" "an unreadable CLAUDE.md is not absent and has no line count" || ok=1
  has "read_all=3 file(s), 15 line(s)" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6b: a directory that cannot be listed ---
test_unlisted() {
  local test_name="docs inventory: a directory that cannot be listed is not an empty one"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" m="$TEST_HOME/memory" shim="$TEST_HOME/shim" how mode
  make_project "$p"
  mkdir -p "$m" "$shim"
  printf '# Note\n' > "$m/note.md"
  echo "- [Note](note.md) — a note" > "$m/MEMORY.md"
  echo "- **x**: open" > "$p/docs/NEXT_STEPS.md"

  chmod 000 "$p/docs/plans/old"
  if [ -r "$p/docs/plans/old" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
    chmod 755 "$p/docs/plans/old"
  else
    run_doc --project "$p"
    chmod 755 "$p/docs/plans/old"
    rc_is 3 || ok=1
    has "docs_subdir: docs/plans/ 1 file(s), 4 line(s)" "what was listed is still counted" || ok=1
    assert_output_contains "$(grep '^unread: docs/plans/ ' <<<"$DOC_OUT")" "docs/plans/old" "the directory is named" || ok=1
    has "status=incomplete" || ok=1

    # docs/ itself: not listable, or its files cannot be opened.
    for mode in 000 444 311; do
      chmod "$mode" "$p/docs"
      run_doc --project "$p"
      chmod 755 "$p/docs"
      rc_is 3 || ok=1
      has "docs=not-counted (docs/ could not be listed)" "mode $mode" || ok=1
      hasnt "docs=0 file(s)" "mode $mode" || ok=1
      hasnt "next_steps=no-file" "mode $mode: a file that may be there is not absent" || ok=1
      has "status=incomplete" || ok=1
    done
    for mode in 000 444 311; do
      chmod "$mode" "$m"
      run_doc --project "$p" --memory "$m"
      chmod 755 "$m"
      rc_is 3 || ok=1
      has "memory=not-counted (the directory could not be listed)" "mode $mode" || ok=1
      hasnt "memory=0" "mode $mode" || ok=1
      hasnt "memory_unindexed=" "mode $mode: nothing below it was compared" || ok=1
      has "status=incomplete" || ok=1
    done
  fi

  # A find that fails, with a message, without one, and after a part of the list.
  for how in silent message partial; do
    case "$how" in
      silent)  printf '#!/bin/sh\nexit 1\n' > "$shim/find" ;;
      message) printf '#!/bin/sh\necho "find: cannot start" >&2\nexit 127\n' > "$shim/find" ;;
      partial) printf '#!/bin/sh\n"%s" "$@"\nexit 1\n' "$(type -P find)" > "$shim/find" ;;
    esac
    chmod +x "$shim/find"
    DOC_RC=0
    DOC_OUT=$(PATH="$shim:$PATH" bash "$DOCS_INV" --project "$p" 2>&1) || DOC_RC=$?
    rc_is 3 || ok=1
    has "unread: docs/plans/ (" "$how" || ok=1
    has "status=incomplete" "$how" || ok=1
    [ "$how" != message ] || has "find: cannot start" || ok=1
    [ "$how" != partial ] || has "docs_subdir: docs/plans/ 2 file(s), 10 line(s)" || ok=1
  done

  run_doc --project "$p" --memory "$m"
  rc_is 0 "everything readable again" || ok=1
  hasnt "unread:" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 7: usage and a project that is not there ---
test_usage_and_errors() {
  local test_name="docs inventory: usage errors and a missing project are not results"
  setup_test_env "$test_name"
  local ok=0

  run_doc --project
  rc_is 2 || ok=1
  run_doc --memory
  rc_is 2 || ok=1
  run_doc --memory ""
  rc_is 2 "an empty --memory is a mistake of the caller, not a missing directory" || ok=1
  run_doc --knowledge
  rc_is 2 || ok=1
  run_doc extra
  rc_is 2 || ok=1
  has "unexpected argument: extra" || ok=1
  run_doc --help
  rc_is 0 || ok=1
  has "Usage:" || ok=1

  run_doc --project "$TEST_HOME/nowhere"
  rc_is 3 || ok=1
  has "error=the project directory was not found" || ok=1
  has "status=error" || ok=1
  hasnt "docs=" "a missing project must not be reported as a project without docs" || ok=1
  hasnt "[kaizen-learnings-inventory]" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 8: the exit code is the higher of the two blocks ---
test_exit_code_of_both_blocks() {
  local test_name="docs inventory: the learnings block is printed unchanged and decides the exit code too"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" k="$TEST_HOME/shared/knowledge"
  make_project "$p"
  mkdir -p "$k/meta"
  echo "guide" > "$k/meta/GUIDE.md"
  git -C "$k" init -q
  git -C "$k" add -A
  git -C "$k" commit -q -m "init"
  local head
  head="$(git -C "$k" rev-parse --short HEAD)"

  cat > "$p/docs/LEARNINGS.md" <<'EOF'
# Demo - Lessons

## Lessons

### Paginate (2026-05-10)

- **Lesson**: paginate
- **Promotion candidate**: every project that lists a prefix hits this
EOF

  # An open candidate: the docs block is ok, the call is not.
  run_doc --project "$p" --knowledge "$k"
  rc_is 1 || ok=1
  has "docs=4 file(s), " || ok=1
  has "status=ok" "the docs block has nothing to decide" || ok=1
  has "candidates=1 (open 1, deferred 0)" || ok=1
  has "status=attention" || ok=1
  has "knowledge_head=knowledge@$head" "--knowledge reaches the learnings block" || ok=1
  # The block is what a direct call prints.
  local direct
  direct="$(cd "$p" && bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-learnings-inventory.sh" --knowledge "$k" 2>&1)" || true
  if ! grep -qF -- "$(printf '%s\n' "$direct" | sed -n 's/^record=/record=/p')" <<<"$DOC_OUT"; then
    echo "  FAIL: the record= line of the learnings block should be the one a direct call prints"
    ok=1
  fi
  local tail_block
  tail_block="$(printf '%s\n' "$DOC_OUT" | sed -n '/^\[kaizen-learnings-inventory\]$/,$p')"
  if [ "$tail_block" != "$direct" ]; then
    echo "  FAIL: the learnings block should be printed unchanged"
    printf '%s\n' "$tail_block" | sed 's/^/    got  | /'
    printf '%s\n' "$direct" | sed 's/^/    want | /'
    ok=1
  fi

  # A relative --knowledge is relative to the caller.
  DOC_RC=0
  DOC_OUT=$(cd "$TEST_HOME/shared" && bash "$DOCS_INV" --project "$p" --knowledge knowledge 2>&1) || DOC_RC=$?
  has "knowledge_head=knowledge@$head" || ok=1

  # The default is <project>/knowledge.
  ln -s "$k" "$p/knowledge"
  run_doc --project "$p"
  has "knowledge_head=knowledge@$head" || ok=1

  # A lessons file that cannot be read: the call cannot determine.
  rm "$p/docs/LEARNINGS.md"
  mkdir "$p/docs/LEARNINGS.md"
  run_doc --project "$p"
  rc_is 3 || ok=1
  has "status=error" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9: one measurement per thing ---
test_next_steps_observations() {
  local test_name="docs inventory: the unfolded observations of docs/NEXT_STEPS.md are counted per item, and listed from five"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" f
  make_project "$p"
  f="$p/docs/NEXT_STEPS.md"

  run_doc --project "$p"
  has "next_steps=no-file" "no file is said, not counted as zero" || ok=1

  # The templates carry the format of an observation, not an observation.
  local lang
  for lang in ja en; do
    cp "$KAIZEN_CLI_DIR/framework/templates/$lang/docs/NEXT_STEPS.md.template" "$f"
    run_doc --project "$p"
    has "next_steps=0 unfolded observation(s), 0 item(s) with 5 or more" "the $lang template has no observation" || ok=1
  done

  {
    echo '# Next Steps'; echo; echo '## Open items'; echo
    # Five on one line, one of them the latest of an earlier fold; the aggregate is not one.
    echo '- **one line**（2026-12-01）: text 観測の集計（2026-12-01〜2026-12-02, 9 件: M 9。`git show abc:./docs/NEXT_STEPS.md`）: a 割れた読み: b 直近（2026-12-02, #1, M）: a 観測（2026-12-03, #2, M）: b 観測（2026-12-04、c）: c 観測（2026-12-05, #4, M）: d 観測(2026-12-06, #5, M): e'
    # Four: below the mark.
    echo '- **four**: 観測（2026-12-01, #1, M）: a 観測（2026-12-02, #2, M）: b 観測（2026-12-03, #3, M）: c 観測（2026-12-04, #4, M）: d'
    # Five as bullets of their own, nested and in the first column.
    echo '- **bullets**: text'
    echo '  - 観測（2026-12-01, #1, M）: a'
    echo '  - **観測**（2026-12-02, #2, M）: b'
    echo '- 観測（2026-12-03, #3, M）: c'
    echo '- **観測**（2026-12-04, #4, M）: d'
    echo '* 直近（2026-12-05, #5, M）: e'
    echo; echo '## Deferred'; echo
    echo '- **English** — Observations folded (2026-12-01 to 2026-12-02, 9: M 9): x Latest (2026-12-02, #1, M): a Observed (2026-12-03, #2, M): b'
    echo '  Observed (2026-12-04, #3, M): c Observed (2026-12-05, #4, M): d Observed (2026-12-06, #5, M): e Observed (2026-12-07, #6, M): f'
    # A new item does not inherit the count of the one above, nor a heading the one before it.
    echo '- no title 観測（2026-12-01, #1, M）: a'
    echo; echo '### Heading item'; echo
    echo '観測（2026-12-01, #1, M）: a 観測（2026-12-02, #1, M）: a 観測（2026-12-03, #1, M）: a 観測（2026-12-04, #1, M）: a 観測（2026-12-05, #1, M）: a'
  } > "$f"
  run_doc --project "$p"
  rc_is 0 "a list to fold is work to propose, not a defect" || ok=1
  has "next_steps=26 unfolded observation(s), 4 item(s) with 5 or more" || ok=1
  has "next_steps_fold: L5 5 observation(s) **one line**" || ok=1
  has "next_steps_fold: L7 5 observation(s) **bullets**" || ok=1
  has "next_steps_fold: L16 6 observation(s) **English**" || ok=1
  # An item without a bold title is listed by its line, without the title of another item.
  if ! printf '%s\n' "$DOC_OUT" | grep -x 'next_steps_fold: L20 5 observation(s)' >/dev/null; then
    echo "  FAIL: the item without a title should be listed by its line only"; ok=1
  fi
  hasnt "4 observation(s)" "four are not listed" || ok=1
  if [ "$(printf '%s\n' "$DOC_OUT" | grep -c '^next_steps_fold: ')" != 4 ]; then
    echo "  FAIL: exactly four items should be listed"; ok=1
  fi

  # Unreadable is not zero.
  rm "$f" && ln -s "$TEST_HOME/gone.md" "$f"
  run_doc --project "$p"
  rc_is 3 || ok=1
  has "next_steps=not-counted" || ok=1
  hasnt "next_steps=0" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9b: the numbers of the items ---
test_next_steps_ids() {
  local test_name="docs inventory: the items of docs/NEXT_STEPS.md have numbers, and a number that was deleted is not offered again"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" f lang bin item
  make_project "$p"
  f="$p/docs/NEXT_STEPS.md"

  run_doc --project "$p"
  has "next_steps_ids=0 numbered, 0 without a number, 0 used twice; next N1 (the file only: not in a git repository" || ok=1

  # The format in a template is not an item.
  for lang in ja en; do
    cp "$KAIZEN_CLI_DIR/framework/templates/$lang/docs/NEXT_STEPS.md.template" "$f"
    run_doc --project "$p"
    has "next_steps_ids=0 numbered, 0 without a number, 0 used twice; next N1 " "the $lang template has no item" || ok=1
  done

  cat > "$f" <<'EOF'
# Next Steps

- a note above the sections

## Open items

- **N2. plain**: text, see N40.
- [ ] **N3. checkbox**: text
- [x] N4. no bold
- ~~**N5. struck**~~
- **観測を足さなかった**: a title that starts like an observation
- 観測（2026-12-01, #1, M）: an observation of the item above
  - nested
- **N1.5 is a version**: no number

### N7. a heading item

- a bullet inside it

### Untitled

- no number, no title

```
- **N90. in a fence**
```

<!-- - **N91. in a comment of one line** -->
<!-- comment
- **N92. in a comment**
-->

## Deferred

- **N6. later**: text
EOF
  run_doc --project "$p"
  rc_is 0 "an item without a number is work to propose, not a defect" || ok=1
  has "next_steps_ids=6 numbered, 3 without a number, 0 used twice; next N8 (the file only: not in a git repository" || ok=1
  has "next_steps_no_id: L11 **観測を足さなかった**" || ok=1
  has "next_steps_no_id: L14 **N1.5 is a version**" || ok=1
  if ! printf '%s\n' "$DOC_OUT" | grep -x 'next_steps_no_id: L22' >/dev/null; then
    echo "  FAIL: an item without a title should be listed by its line only"; ok=1
  fi

  # The title is what the item starts with; bold text further on is not one. The
  # command puts the number into the title, or in front of the text without one.
  printf '%s\n' '## Open items' '' '- **a title**: x' '- [ ] **in a box**: x' '- ~~**struck**~~' \
    '- text with **bold** in it' '- [ ] text in a box, **bold**' '* a star, **bold**' > "$f"
  run_doc --project "$p"
  for item in 'L3 **a title**' 'L4 **in a box**' 'L5 **struck**' 'L6' 'L7' 'L8'; do
    if ! printf '%s\n' "$DOC_OUT" | grep -Fx "next_steps_no_id: $item" >/dev/null; then
      echo "  FAIL: expected the line: next_steps_no_id: $item"; ok=1
    fi
  done
  printf '%s\n' '## Open items' '' '- **N1. a title**: x' '- **N2.** text with **bold** in it' \
    '- [ ] **N3.** text in a box' '* **N4.** a star' > "$f"
  run_doc --project "$p"
  has "next_steps_ids=4 numbered, 0 without a number, 0 used twice; next N5 " || ok=1

  # The highest item is committed, deleted, and the deletion is committed too.
  git -C "$p" init -q
  git -C "$p" config user.email t@example.com
  git -C "$p" config user.name t
  git -C "$p" config color.ui always
  printf '%s\n' '## Open items' '' '- **N1. a**: x' '- **N9. z**: x' > "$f"
  git -C "$p" add docs && git -C "$p" commit -qm one
  printf '%s\n' '## Open items' '' '- **N1. a**: x' > "$f"
  git -C "$p" commit -qam two
  run_doc --project "$p"
  has "next_steps_ids=1 numbered, 0 without a number, 0 used twice; next N10 (the file and its git history)" || ok=1

  # A number taken on another branch, which is not merged yet.
  git -C "$p" checkout -qb other
  printf '%s\n' '## Open items' '' '- **N1. a**: x' '- **N12. b**: x' > "$f"
  git -C "$p" commit -qam three
  git -C "$p" checkout -q -
  run_doc --project "$p"
  has "; next N13 (the file and its git history)" "all branches are read" || ok=1

  # The file was deleted when it became empty: the numbers go on.
  rm "$f"
  run_doc --project "$p"
  has "next_steps=no-file" || ok=1
  has "next_steps_ids=0 numbered, 0 without a number, 0 used twice; next N13 (the file and its git history)" || ok=1

  # One number, two items.
  printf '%s\n' '## Open items' '' '- **N20. a**: x' '- **N21. b**: x' '' '## Deferred' '' '- **N20. c**: x' > "$f"
  run_doc --project "$p"
  rc_is 1 "a number used twice needs a decision" || ok=1
  has "next_steps_ids=3 numbered, 0 without a number, 1 used twice; next N22 " || ok=1
  has "next_steps_twice: N20 L3 L8" || ok=1

  # A history that is cut off is not a history without the number.
  git clone -q --depth 1 "file://$p" "$TEST_HOME/shallow"
  run_doc --project "$TEST_HOME/shallow"
  has "; next N2 (the file and a shallow git history" || ok=1

  # A .git that git does not open is not "not a repository".
  mkdir -p "$TEST_HOME/broken/docs" "$TEST_HOME/broken/.git"
  printf '%s\n' '## Open items' '' '- **N3. a**: x' > "$TEST_HOME/broken/docs/NEXT_STEPS.md"
  run_doc --project "$TEST_HOME/broken"
  has "; next N4 (the file only: git cannot read the repository" || ok=1
  has "note=the git history of docs/NEXT_STEPS.md was not read" || ok=1

  # Unreadable is not zero.
  rm "$f" && ln -s "$TEST_HOME/gone.md" "$f"
  run_doc --project "$p"
  has "next_steps_ids=not-counted" || ok=1
  hasnt "next_steps_ids=0" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9c: the originals of the decisions, and their summary ---
test_decisions() {
  local test_name="docs inventory: a decision gets the next free number, and the summary is compared with the originals"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" d s lang
  make_project "$p"
  d="$p/docs/decisions"
  s="$p/docs/PROJECT_SUMMARY.md"

  # Nothing yet: the directory is not needed to get a number, and is not made.
  run_doc --project "$p"
  rc_is 0 || ok=1
  has "decisions=0 original(s), 0 in the summary; next D1 (the files only: not in a git repository" || ok=1
  hasnt "decisions_other=" || ok=1
  if [ -e "$d" ]; then echo "  FAIL: the script is read-only"; ok=1; fi

  # The format in a template is not a decision.
  for lang in ja en; do
    cp "$KAIZEN_CLI_DIR/framework/templates/$lang/docs/PROJECT_SUMMARY.md.template" "$s"
    run_doc --project "$p"
    has "decisions=0 original(s), 0 in the summary; next D1 " "the $lang template has no decision" || ok=1
  done

  # A line may be cut from the summary (D2); a line without an original (D7) is
  # reported, and its number is not offered again.
  mkdir -p "$d"
  printf '# D1. a\n\n- **理由**: D3 で置き換えた案もある\n- D3 で置き換える案は、やめた\n' > "$d/D1.md"
  printf '# D2. b\n' > "$d/D2.md"
  printf '%s\n' '# S' '' '## Design Decisions' '' '- **D1. a** — 理由: x / 範囲: y' '- **D7. g** — 理由: x / 範囲: y' \
    '- **no number** — 理由: D9. x' '' '```' '- **D90. in a fence**' '```' '' '<!--' '- **D91. in a comment**' '-->' > "$s"
  run_doc --project "$p"
  rc_is 1 "a number without an original needs a decision" || ok=1
  has "decisions=2 original(s), 2 in the summary; next D8 (the files only" || ok=1
  has "decision_no_original: D7 docs/PROJECT_SUMMARY.md L6" || ok=1
  hasnt "decision_no_original: D1 " || ok=1
  hasnt "decision_replaced:" "a sentence about a replacement is not the line that says so" || ok=1
  hasnt "D2 " "an original that is not in the summary is not a defect" || ok=1

  # Replaced, in both languages; one is still in the summary, one is not.
  printf '%s\n' '- **D1. a** — x' '- **D3. c** — x' > "$s"
  printf '# D1. a\n\n> **D3 で置き換え**（2027-01-05）\n\n- **理由**: x\n' > "$d/D1.md"
  printf '# D2. b\n\n> **Replaced by D3** (2027-01-05)\n' > "$d/D2.md"
  printf '# D3. c\n' > "$d/D3.md"
  run_doc --project "$p"
  rc_is 1 || ok=1
  has "decision_replaced: D1 docs/PROJECT_SUMMARY.md L1 (replaced by D3)" || ok=1
  hasnt "decision_replaced: D2" || ok=1
  printf '%s\n' '- **D2. b** — x' '- **D3. c** — x' > "$s"
  run_doc --project "$p"
  has "decision_replaced: D2 docs/PROJECT_SUMMARY.md L1 (replaced by D3)" "the English line is read as well" || ok=1
  printf '%s\n' '- **D3. c** — x' > "$s"
  run_doc --project "$p"
  rc_is 0 "the summary has the new decision only" || ok=1
  has "decisions=3 original(s), 1 in the summary; next D4 " || ok=1

  # The old number leads nowhere: the original that replaced it is missing.
  rm "$d/D3.md"; : > "$s"
  run_doc --project "$p"
  rc_is 1 || ok=1
  has "decision_no_original: D3 docs/decisions/D1.md L3" || ok=1
  has "; next D4 " "a number that is named is taken" || ok=1

  # Other files are counted apart; the number of a file with a title is taken.
  # D10 comes after D9 as a number, not as a name.
  printf '# D3. c\n' > "$d/D3.md"
  printf 'x\n' > "$d/README.md"
  printf 'x\n' > "$d/0001-use-x.md"
  printf 'x\n' > "$d/D9-title.md"
  printf 'x\n' > "$d/D10.md"
  run_doc --project "$p"
  has "decisions=4 original(s), 0 in the summary; next D11 " || ok=1
  has "decisions_other=3 file(s) directly under docs/decisions/ that are not D<number>.md" || ok=1

  # Decisions that are kept in one file: known by the whole name, and said
  # without a judgment, whatever is in docs/decisions/.
  hasnt "decisions_file:" "docs/decisions/ is not such a file" || ok=1
  printf 'x\n' > "$p/docs/decision-making.md"
  printf 'x\n' > "$d/decisions.md"
  run_doc --project "$p"
  hasnt "decisions_file:" "a guide, or a file in a subdirectory, is not one" || ok=1
  rm "$d/decisions.md" "$p/docs/decision-making.md"
  for lang in decisions.md DECISION_LOG.md 決定記録.md; do
    printf 'abc\n' > "$p/docs/$lang"
    run_doc --project "$p"
    rc_is 0 "a file to look at is not a finding by itself" || ok=1
    has "decisions_file: docs/$lang 4 byte(s) (by its name: decisions kept in one file)" || ok=1
    has "decisions=4 original(s), 0 in the summary; next D11 " "it is not counted as an original" || ok=1
    rm "$p/docs/$lang"
  done

  # A number that is taken on a branch which is not merged yet.
  rm "$d/README.md" "$d/0001-use-x.md" "$d/D9-title.md" "$d/D10.md"
  git -C "$p" init -q
  git -C "$p" config user.email t@example.com
  git -C "$p" config user.name t
  git -C "$p" add docs && git -C "$p" commit -qm one
  git -C "$p" checkout -qb other
  printf '# D4. d\n' > "$d/D4.md"
  git -C "$p" add docs && git -C "$p" commit -qm two
  git -C "$p" checkout -q -
  run_doc --project "$p"
  has "decisions=3 original(s), 0 in the summary; next D5 (the files and their git history)" || ok=1

  # A .git that git does not open is said, for the decisions too.
  mkdir -p "$TEST_HOME/broken/docs/decisions" "$TEST_HOME/broken/.git"
  printf '# D3. a\n' > "$TEST_HOME/broken/docs/decisions/D3.md"
  run_doc --project "$TEST_HOME/broken"
  has "; next D4 (the files only: git cannot read the repository" || ok=1
  has "note=the git history of docs/decisions/ was not read" || ok=1

  # Unreadable is not zero.
  ln -s "$TEST_HOME/gone.md" "$d/D5.md"
  run_doc --project "$p"
  rc_is 3 || ok=1
  has "unread: docs/decisions/D5.md" || ok=1
  rm "$d/D5.md" "$s" && ln -s "$TEST_HOME/gone.md" "$s"
  run_doc --project "$p"
  rc_is 3 || ok=1
  has "decisions=3 original(s), summary not read; next D5 " || ok=1
  if [ "$(id -u)" -ne 0 ]; then
    chmod 000 "$d"
    run_doc --project "$p"
    chmod 755 "$d"
    rc_is 3 || ok=1
    has "decisions=not-counted (docs/decisions/ could not be listed)" || ok=1
    hasnt "decisions=0" || ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# sized_file <path> <n> — a file of exactly n bytes, in lines
sized_file() {
  awk -v n="$2" 'BEGIN { while (n > 80) { printf "%079d\n", 0; n -= 80 } while (n-- > 1) printf "x"; print "" }' > "$1"
}

# --- Test 9d: files that are too large, and the items that hold the size ---
test_doc_size() {
  local test_name="docs inventory: a file directly under docs/ is held against the marks of knowledge/, and a large docs/NEXT_STEPS.md names its long items"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" k="$TEST_HOME/knowledge" n row pad f
  make_project "$p"
  f="$p/docs/PROJECT_SUMMARY.md"

  run_doc --project "$p"
  rc_is 0 || ok=1
  hasnt "doc_large:" "small files are not named" || ok=1

  # The same sizes, on both sides of both marks, as the check of knowledge/ reads them.
  mkdir -p "$k/topic"
  for n in 61440 61441 102400 102401; do
    sized_file "$f" "$n"
    cp "$f" "$k/topic/BIG.md"
    [ "$(wc -c < "$f" | tr -d ' ')" = "$n" ] || { echo "  FAIL: fixture: the file should have $n bytes"; ok=1; }
    row="$(KAIZEN_KNOWLEDGE_DIR="$k" bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh" 2>/dev/null | grep -F '| topic/BIG.md |')"
    [ -n "$row" ] || { echo "  FAIL: the check of knowledge/ should list the file"; ok=1; }
    run_doc --project "$p"
    case "$n" in
      61440)
        rc_is 0 || ok=1
        hasnt "doc_large:" "at the mark is not over it" || ok=1
        assert_output_not_contains "$row" ">60KB" || ok=1 ;;
      61441)
        rc_is 0 "a file to consider is not a finding by itself, as with CLAUDE.md" || ok=1
        has "doc_large: consider docs/PROJECT_SUMMARY.md 61441 byte(s) (over 61440, 40959 byte(s) left before 102400)" || ok=1
        assert_output_contains "$row" ">60KB" || ok=1 ;;
      102400)
        has "doc_large: consider docs/PROJECT_SUMMARY.md 102400 byte(s)" || ok=1
        assert_output_not_contains "$row" ">100KB" || ok=1 ;;
      102401)
        rc_is 1 "a file over the limit needs a decision" || ok=1
        has "doc_large: over docs/PROJECT_SUMMARY.md 102401 byte(s) (1 byte(s) past 102400)" || ok=1
        assert_output_contains "$row" ">100KB" || ok=1 ;;
    esac
  done

  # In a subdirectory it is not read every time, so it is not judged.
  mv "$f" "$p/docs/plans/BIG.md"
  run_doc --project "$p"
  rc_is 0 || ok=1
  hasnt "doc_large:" || ok=1

  # Items: one bullet with a nested line and an observation, one without a title,
  # one below the mark, one in a heading, and a paragraph that is in no item.
  pad="$(awk 'BEGIN { for (i = 0; i < 993; i++) printf "x" }')"
  f="$p/docs/NEXT_STEPS.md"
  {
    printf '%s\n' '# N' '' '## Open items' '' "- [ ] **N1. long**: $pad" '  nested' '' '- 観測（2026-12-01, a）: b' '' \
      "- N2. $pad" '- **N3. short**: a' '### N4. heading' '' '- a' "- $pad" '' '## Deferred' '' "- **N5. moved**: $pad" ''
  } > "$f"
  cp "$f" "$TEST_HOME/items.md"
  run_doc --project "$p"
  hasnt "next_steps_long:" "the items of a small file are not listed" || ok=1
  rc_is 0 || ok=1

  sized_file "$TEST_HOME/fill" 61440
  cat "$TEST_HOME/items.md" "$TEST_HOME/fill" > "$f"
  run_doc --project "$p"
  has "doc_large: consider docs/NEXT_STEPS.md " || ok=1
  has "next_steps_long: L5-L8 $(sed -n '5,8p' "$f" | wc -c | tr -d ' ') byte(s) **N1. long**" "the lines are the ones to copy" || ok=1
  has "next_steps_long: L10 $(sed -n '10p' "$f" | wc -c | tr -d ' ') byte(s) N2" || ok=1
  hasnt "**N3. short**" "a short item is not listed" || ok=1
  has "next_steps_long: L12-L15 " "an item in a heading runs to the next heading" || ok=1
  has "next_steps_long: L19 $(sed -n '19p' "$f" | wc -c | tr -d ' ') byte(s) **N5. moved**" \
    "the paragraph below is not in the item" || ok=1

  # Without docs/NEXT_STEPS.md there is nothing to measure, and no error.
  rm "$f"
  run_doc --project "$p"
  hasnt "next_steps_long:" || ok=1
  hasnt "No such file" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9e: a summary that is not one any more ---
test_summary_lines() {
  local test_name="docs inventory: a long line of docs/PROJECT_SUMMARY.md and a long list of decisions are named, and the frontmatter is not"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" f x1999 i lang
  make_project "$p"
  f="$p/docs/PROJECT_SUMMARY.md"
  x1999="$(awk 'BEGIN { for (i = 0; i < 1999; i++) printf "x" }')"

  # 2000 bytes with the newline is listed, 1999 is not. The mark is in bytes:
  # 700 characters of three bytes each are over it.
  {
    printf '%s\n' '---' 'project:' "  keywords: [$x1999]" '---' '# P' '' '## Overview' '' "$x1999" "${x1999%x}" '' '## メモ' ''
    awk 'BEGIN { for (i = 0; i < 700; i++) printf "経"; print "" }'
    printf '%s\n' '<!--' "$x1999" '-->' '```' "$x1999" '```'
  } > "$f"
  run_doc --project "$p"
  rc_is 0 "a mark to consider is not a finding by itself" || ok=1
  has "summary_long: L9 2000 byte(s) ## Overview" || ok=1
  has "summary_long: L14 2101 byte(s) ## メモ" || ok=1
  [ "$(grep -c '^summary_long:' <<<"$DOC_OUT")" -eq 2 ] || { echo "  FAIL: exactly two lines should be named"; ok=1; }

  # A frontmatter that is never closed is text, not a reason to say nothing.
  printf '%s\n' '---' "$x1999" > "$f"
  run_doc --project "$p"
  has "summary_long: L2 2000 byte(s)" || ok=1

  # The same line elsewhere is not a summary.
  mv "$f" "$p/docs/GUIDE.md"
  run_doc --project "$p"
  hasnt "summary_long:" || ok=1
  hasnt "No such file" || ok=1

  # 15 numbered decisions are not over the mark, 16 are; a line without a number
  # has no original and is not counted.
  mkdir -p "$p/docs/decisions"
  printf '%s\n' '## Design Decisions' '- **no number** — x' > "$f"
  for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
    echo "- **D$i. a** — x" >> "$f"; echo "# D$i. a" > "$p/docs/decisions/D$i.md"
  done
  run_doc --project "$p"
  has "15 in the summary" || ok=1
  hasnt "summary_decisions:" || ok=1
  echo '- **D16. a** — x' >> "$f"; echo '# D16. a' > "$p/docs/decisions/D16.md"
  run_doc --project "$p"
  rc_is 0 || ok=1
  has "summary_decisions: 16 line(s) in docs/PROJECT_SUMMARY.md (over 15)" || ok=1

  # A new project starts with nothing to name.
  for lang in en ja; do
    cp "$KAIZEN_CLI_DIR/framework/templates/$lang/docs/PROJECT_SUMMARY.md.template" "$f"
    run_doc --project "$p"
    hasnt "summary_" "the $lang template has nothing to shorten" || ok=1
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_no_second_count() {
  local test_name="docs inventory: it does not search knowledge/, read the registry, or count entries itself"
  setup_test_env "$test_name"
  local ok=0 code
  code="$(grep -v '^[[:space:]]*#' "$DOCS_INV")"

  assert_output_not_contains "$code" "kaizen-search-knowledge" \
    "the knowledge search has its own script" || ok=1
  assert_output_not_contains "$code" "kaizen-registry" \
    "the registry status has its own script" || ok=1
  assert_output_not_contains "$code" "###" \
    "entries of LEARNINGS.md are counted by kaizen-learnings-inventory.sh only" || ok=1
  assert_output_contains "$code" 'bash "$LEARNINGS_INV"' || ok=1
  assert_output_contains "$code" 'python3 "$CHECK_REFS"' \
    "references are extracted by kaizen-check-refs.py, not by a second extractor" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 10: the command reads the lines the script prints ---
test_command_names_real_lines() {
  local test_name="update-docs: every output line the command tells the reader to use is printed by the script"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" m="$TEST_HOME/memory" key all
  make_project "$p"
  mkdir -p "$m"
  printf '%s\n' '---' 'name: note' '---' '' 'See [[later]].' > "$m/note.md"
  echo "- [Gone](gone.md) — removed" > "$m/MEMORY.md"
  git -C "$p" init -q
  cat > "$p/docs/LEARNINGS.md" <<'EOF'
# Demo - Lessons

### Paginate (2026-05-10)

- **Lesson**: paginate
EOF

  echo "- **x**: 観測（2026-12-01, a）: 観測（2026-12-02, a）: 観測（2026-12-03, a）: 観測（2026-12-04, a）: 観測（2026-12-05, a）: b" \
    > "$p/docs/NEXT_STEPS.md"
  printf '%s\n' '## Open items' '- **N1. a**' '- **N1. b**' '- **c**' >> "$p/docs/NEXT_STEPS.md"
  printf '%s\n' "- **N2. d** $(awk 'BEGIN { for (i = 0; i < 61440; i++) printf "x" }')" >> "$p/docs/NEXT_STEPS.md"
  mkdir -p "$p/docs/decisions"
  printf '# D1. a\n\n> **D2 で置き換え**（2026-12-01）\n' > "$p/docs/decisions/D1.md"
  echo x > "$p/docs/decisions/README.md"
  echo x > "$p/docs/decisions.md"
  echo '- **D1. a** — x' >> "$p/docs/PROJECT_SUMMARY.md"
  awk 'BEGIN { for (i = 2; i < 18; i++) print "- **D" i ". a** — x"; for (i = 0; i < 2000; i++) printf "x"; print "" }' \
    >> "$p/docs/PROJECT_SUMMARY.md"

  run_doc --project "$p" --memory "$m"
  all="$DOC_OUT"
  run_doc --project "$p"
  all="$all"$'\n'"$DOC_OUT"
  run_doc --project "$p" --memory "$TEST_HOME/nowhere"
  all="$all"$'\n'"$DOC_OUT"

  for key in "claude_md=" "doc:" "docs=" "docs_subdir:" "read_all=" \
             "memory=" "memory:" "memory_unindexed:" "memory_missing:" "memory_unresolved:" "memory_refs=" \
             "memory=not-given" "memory=no-dir" "next_steps=" "next_steps_fold:" \
             "next_steps_ids=" "next_steps_no_id:" "next_steps_twice:" \
             "doc_large:" "docs_scan=" "next_steps_long:" "summary_long:" "summary_decisions:" \
             "decisions=" "decisions_other=" "decisions_file:" "decision_no_original:" "decision_replaced:" \
             "entries=" "bloat=" "new_entries=" "new_entry:" "scope=" "record=" "status="; do
    assert_output_contains "$all" "$key" "the scripts should print a line with '$key'" || ok=1
    assert_file_contains "$UPDATE_DOCS" "\`$key" "update-docs should name the line '$key' in backticks" || ok=1
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 11: the evidence is part of the proposal ---
test_command_evidence() {
  local test_name="update-docs: the measurement comes first, and the proposal carries the evidence"
  setup_test_env "$test_name"
  local ok=0 step1 step2 step3 dup item

  step1="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$UPDATE_DOCS" 'Step 1: 現状把握')" || ok=1
  assert_output_contains "$step1" 'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-docs-inventory.sh" --memory ' \
    "Step 1 should start with the one measurement call" || ok=1
  assert_output_contains "$step1" "手で数えない" || ok=1
  assert_output_contains "$step1" "0 件ではない" "not-given and no-dir must not be read as zero" || ok=1
  # The reading scope: what read_all= counts is read in full, a subdirectory
  # only when the work touched it. One definition - the old sentence asked for
  # every file under docs/ while the next paragraph allowed an unread
  # subdirectory.
  assert_output_contains "$step1" '2. **docs/** の直下の `.md` を、すべて全文で読む（`doc:` の行のファイル。1 と 2 を合わせた量が `read_all=` である）' \
    "Step 1 reads CLAUDE.md and the files directly under docs/ in full" || ok=1
  assert_output_contains "$step1" "今回の作業が触れていないファイルも読む" \
    "the full read does not shrink to the files the work touched" || ok=1
  assert_output_contains "$step1" '3. **docs/** のサブディレクトリ（`docs_subdir:` の行）は、今回の作業が触れたものを読む' \
    "a subdirectory is read when the work touched it" || ok=1
  assert_output_contains "$step1" "触れたとは、その中のファイルを今回の作業で編集した、または更新候補がその中のファイルの内容に関わる、のどちらかである" \
    "'touched' is defined, not left to the reader" || ok=1
  assert_output_contains "$step1" "Step 2 で更新候補が出てから関わると分かったディレクトリは、その時点で読む" \
    "a subdirectory that turns out to matter in Step 2 is read then" || ok=1
  assert_output_contains "$step1" '`git diff` だけで決めない' \
    "an ignored subdirectory never shows in git diff" || ok=1
  assert_output_contains "$step1" '`docs/decisions/` だけは、ディレクトリではなくファイルで決める: 更新候補に関わる決定の原本だけを読む' \
    "one decision does not pull in every original" || ok=1
  assert_output_contains "$step1" '| `doc:` / `docs=` / `read_all=` | 下の 1〜2 で全文を読む範囲と、その量。Step 3 の「読んだ範囲」の分母 |' \
    "the table says what read_all= is the denominator of" || ok=1
  assert_output_not_contains "$step1" "ディレクトリの全ファイルを読み込み" \
    "the sentence that asked for every file under docs/ is gone" || ok=1
  assert_output_contains "$step1" '| `docs_subdir:` | 下の 3 で、読むかどうかを決めるディレクトリ（`read_all=` には入っていない） |' \
    "the table says a subdirectory is outside read_all=" || ok=1
  # An unread file directly under docs/ carries its reason; an unread
  # subdirectory is only named.
  assert_output_contains "$step1" "全文を読んだファイルだけを数える。冒頭だけ・見出しだけを読んだファイルは、読まなかったものとして名前を挙げる" \
    "a file read in part is not counted as read" || ok=1
  assert_output_contains "$step1" "直下のファイルを全文で読まなかったら、名前に理由を添える" || ok=1
  assert_output_contains "$step1" "理由の無い「読まなかった」は未実施である" || ok=1
  assert_output_contains "$step1" "同じセッションの 2 回目で読み直さなかったファイルも、ここに書く" || ok=1
  assert_output_contains "$step1" '`docs_subdir:` のうち読まなかったディレクトリは、名前だけを挙げる' || ok=1
  assert_output_contains "$step1" "一部のファイルだけを読んだディレクトリも、読まなかったものとして挙げ、読んだファイルの名前を添える" \
    "a subdirectory read in part is not counted as read" || ok=1

  # The same definition in the documentation, in both languages.
  local d="$KAIZEN_CLI_DIR/docs"
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" 'What is read in full is `CLAUDE.md` and the files directly under `docs/`, including the ones the work did not touch' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" 'A subdirectory of `docs/` is read only when the work touched it, and one that was not read is named in the evidence.' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" '全文で読むのは `CLAUDE.md` と `docs/` 直下のファイルで、今回の作業が触れていないファイルも読む。' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" '`docs/` のサブディレクトリは、作業が触れたものだけを読み、読まなかったものは証跡に名前が出る。' || ok=1
  assert_file_contains "$d/QUICKSTART.md" 'What is read in full is `CLAUDE.md` and the files directly under `docs/`; a subdirectory is read only when the work touched it.' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" '全文で読まれるのは `CLAUDE.md` と `docs/` 直下のファイルで、サブディレクトリは、作業が触れたものだけが読まれます。' || ok=1

  step3="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$UPDATE_DOCS" 'Step 3: 更新提案を一括表示')" || ok=1
  assert_output_contains "$step3" "### 実施の証跡（結果が「該当なし」でも、全項目を書く）" || ok=1
  for item in "- **読んだ範囲**: " "- **教訓の棚卸し**: " "- **0 件だった語**: " "- **肥大化**: " \
              "- **セッション中に書いた教訓（遡及）**: " "- **auto memory**: " "- **棚卸しの記録**: "; do
    assert_output_contains "$step3" "$item" "the proposal format should carry the evidence item '$item'" || ok=1
  done
  assert_output_contains "$step3" "| エントリ | 検索した語 | 結果 | 判定 |" \
    "the inventory evidence is a table with one row per entry" || ok=1
  assert_output_contains "$step3" "試さなかった語: [語（未確認） / なし]" || ok=1
  assert_output_contains "$step3" "新規教訓の重複チェックで出た語と、卒業の照合で出た語の両方を書く" \
    "the zero-hit item covers both searches" || ok=1
  assert_output_contains "$step3" '読まなかったもの: [直下のファイル名（理由）、`docs_subdir:` のディレクトリ / なし]' \
    "the proposal names what was not read, with the reason for a file under docs/" || ok=1
  assert_output_contains "$step3" '全文を読んだサブディレクトリ: [ディレクトリ（`docs_subdir:` の N ファイル / M 行） / なし]' \
    "a subdirectory that was read is counted apart from read_all=" || ok=1
  assert_output_contains "$step3" "本文を読んだのは M 件" || ok=1

  # Both searches say what to do with a keyword that found nothing: the
  # duplicate check of a new lesson and the graduation check of an old one.
  step2="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$UPDATE_DOCS" 'Step 2: 作業履歴から更新候補を抽出')" || ok=1
  # What only a new lesson needs is in CASES.md; the command and how to read its
  # output stay in Step 2, where the graduation check uses them on most runs.
  dup="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$(dirname "$UPDATE_DOCS")/CASES.md" '新規教訓の重複チェック')" || ok=1
  assert_output_contains "$dup" "Step 2 の「卒業の照合方法」の 2 にある" "the section says where the command is" || ok=1
  assert_output_contains "$step2" "2. その語を、次のコマンドに渡す（新規教訓の重複チェックも、同じコマンド、同じ読み方で行う）" || ok=1
  assert_output_contains "$step2" '**新規教訓の重複チェック（必須。`knowledge/` の無いプロジェクトでは省く）**: 「教訓を `docs/LEARNINGS.md` に追加する」候補が出た場合、追加前に必ず `.claude/skills/kaizen-update-docs/CASES.md § 新規教訓の重複チェック` を読み' || ok=1
  assert_file_contains "$UPDATE_DOCS" '| 教訓を `docs/LEARNINGS.md` に足す候補が出た。`new_entry:` の行があるか、このセッションで書いた教訓がほかにある | ' \
    "a lesson written before the command reaches the section too" || ok=1
  assert_output_contains "$dup" "0 件だった語は、表記を変えた語でもう一度試し、結果を Step 3 の「0 件だった語」に書く。試さなかった語は、そこに「未確認」と書く（0 件のまま「重複なし」と判定しない）" \
    "the duplicate check of a new lesson records an untried keyword" || ok=1
  assert_output_contains "$step2" "4. 0 件だった語は、表記を変えた語でもう一度試す。試さなかった語は「未確認」として Step 3 に書く" \
    "the graduation check records an untried keyword" || ok=1

  # A search that was read in part shows it: the count comes from [R] of the
  # search script, and the sections left unread are named, with the verdict.
  assert_output_contains "$step3" "- **新規教訓の重複チェック**（今回足す教訓と、遡及の対象）: " || ok=1
  assert_output_contains "$step3" "| 教訓 | 検索した語 | ヒットした節 | 読んだ節 | 読まなかった節 | 判定 |" || ok=1
  assert_output_contains "$step3" 'N 件（`[R]` から転記）' || ok=1
  assert_output_contains "$step3" "完全重複 / 部分重複 / 重複なし / 重複なし（未読 N 節）" || ok=1
  assert_output_contains "$step3" "ヒットした節 N 件のうち、読んだ M 件" "the graduation table carries the same count" || ok=1
  assert_output_contains "$step3" "残す / 残す（未読 N 節）" || ok=1
  assert_output_contains "$dup" '**`[R]` に並んだ節を読んでから、重複かどうかを判定する**' || ok=1
  assert_output_contains "$dup" "「載っていない」は、読んだ節の範囲でしか言えない" || ok=1
  assert_output_contains "$step2" "節の最後までが、切れずに出たものだけである" || ok=1
  assert_output_contains "$dup" '判定を `重複なし（未読 N 節）` と書く' || ok=1
  # Two gaps a trial run had to guess at: an entry already written, and the body until reflect has run.
  assert_output_contains "$dup" '| **完全重複** | docs/ への追加を取りやめる（このコマンドより前に書いたエントリなら、エントリを削除する提案にする）。' || ok=1
  assert_output_contains "$dup" '補強が済むまでは、`knowledge/` に無い教訓の本文もエントリに残し（先に削ると、どこにも残らない）、昇格候補のマーカーを付ける' || ok=1
  assert_output_contains "$dup" "ヒットがあるのに 1 節も読んでいない教訓は、判定していないので、この形でも書けない" || ok=1
  # Narrower words can lose the very section that already says it, so the
  # headings of the first list come first (tests/test_suggest_next.sh has the
  # same order for /kaizen-suggest-next).
  assert_output_contains "$step2" '`more section(s)` が出た回（一覧が途中で切れている）と、件数が多くて読み切れない回は、先に、最初の一覧の見出しを最後まで見て、教訓に触れる節を読む（切れていたら、`--max-sections` を上げて出し直す）。そのあとで、広い語だけを教訓に固有の語に替えて再実行し、当たった節を読む。' || ok=1
  assert_output_contains "$step2" "絞る前の語と件数、その一覧から読んだ節も添える" || ok=1
  assert_output_contains "$step2" "ヒットした節を 1 つも読んでいないエントリは、判定していないエントリである" || ok=1
  assert_output_contains "$step2" '3. `[R]` に並んだ節を読み、エントリの内容がそこに載っているかを判定する' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" 'echo "[R] sections with a hit: $nsections in' \
    "the line the evidence is copied from exists" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" 'made checkable against a count, not proved' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" '証明させるのではなく、件数と突き合わせられる形にする' || ok=1
  assert_file_contains "$d/QUICKSTART.md" '重複なし（未読 N 節）' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" '重複なし（未読 N 節）' || ok=1

  # The rules behind the evidence.
  assert_file_contains "$UPDATE_DOCS" "**実施の証跡を Step 3 に書く（必須）**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**書けない項目は未実施なので、Step 3 に進まず Step 2 に戻る。**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "「同じ日に実施済み」「索引を見て変更なし」「前回は 0 件だった」は、棚卸しの実施の代わりにならない" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**卒業の照合方法**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**照合していないエントリを「卒業 0 件」に数えない**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "ヒットしただけでは卒業としない" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**本コマンドより前に書いた教訓にも、遡って行う**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**N 件すべての本文を読む**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**数値の規律**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**見つけた課題は、承認より前に編集しない**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**最後に、Step 1 の計測をもう一度実行する**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "行数と実質エントリ数を手で数えない" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run ---
test_reading_totals
test_claude_md_marks
test_memory_index
test_memory_absent
test_memory_refs
test_incomplete
test_unlisted
test_usage_and_errors
test_exit_code_of_both_blocks
test_next_steps_observations
test_next_steps_ids
test_decisions
test_doc_size
test_summary_lines
test_no_second_count
test_command_names_real_lines
test_command_evidence

print_results
