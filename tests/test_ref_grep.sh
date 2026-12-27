#!/bin/bash
# Tests for framework/bin/kaizen-ref-grep.py, and for the step of
# /kaizen-update-docs that runs it.
# Usage: bash tests/test_ref_grep.sh
#
# Runs in isolated temp git repositories — does not affect the real environment.
# Each direction is made to fire once on purpose, next to lines that must not
# fire (a longer heading that contains the old one, a code fence, a word that
# only looks like the symbol). The truth is what the fixture plants.
# python3 is an optional dependency of the framework: without it the tests are
# skipped (the callers of the script skip the check in the same way).

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

REF_GREP="$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py"
UPDATE_DOCS="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs/SKILL.md"
REF_CHECK="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs/REF_CHECK.md"
COMMITTING="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-committing-project/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"

if ! command -v python3 >/dev/null 2>&1; then
  echo "=== kaizen-ref-grep.py tests ==="
  echo "(skipped: python3 not available)"
  print_results
  exit 0
fi

# --- Helpers ---

# run_rg <args...> — sets RG_OUT (stdout), RG_ERR (stderr), RG_RC
run_rg() {
  RG_RC=0
  RG_OUT=$(python3 "$REF_GREP" "$@" 2>"$TEST_HOME/rg.stderr") || RG_RC=$?
  RG_ERR=$(cat "$TEST_HOME/rg.stderr")
}

has() { assert_output_contains "$RG_OUT" "$1" "${2:-output should contain '$1'}"; }
hasnt() { assert_output_not_contains "$RG_OUT" "$1" "${2:-output should not contain '$1'}"; }
rc_is() {
  if [ "$RG_RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: exit code $RG_RC (want $1)"
  printf '%s\n' "$RG_OUT" "$RG_ERR" | sed 's/^/    | /'
  return 1
}

# The hit lines of one direction ("d1: …"), without the lines of the others.
dir_lines() { printf '%s\n' "$RG_OUT" | grep "^$1: " || true; }
in_dir() { assert_output_contains "$(dir_lines "$1")" "$2" "${3:-$1 should list '$2'}"; }
not_in_dir() { assert_output_not_contains "$(dir_lines "$1")" "$2" "${3:-$1 should not list '$2'}"; }

# swap_line <file> <exact old line> <new line> — fails unless exactly one line matched
swap_line() {
  awk -v old="$2" -v new="$3" '$0 == old { print new; n++; next } { print } END { if (n != 1) exit 1 }' "$1" > "$1.tmp" \
    && mv "$1.tmp" "$1"
}

# drop_line <file> <exact line> — fails unless exactly one line matched
drop_line() {
  awk -v old="$2" '$0 == old { n++; next } { print } END { if (n != 1) exit 1 }' "$1" > "$1.tmp" && mv "$1.tmp" "$1"
}

# make_repo — a committed project in $P, a memory directory in $M, a knowledge directory in $K
make_repo() {
  P="$TEST_HOME/proj"
  M="$TEST_HOME/memory"
  K="$TEST_HOME/know"
  rm -rf "$P" "$M" "$K"
  mkdir -p "$P/docs" "$P/scripts" "$P/sub" "$M" "$K/aws"
  cat > "$P/CLAUDE.md" <<'EOF'
# Project

## Notes

See `docs/GUIDE.md § Setup` for the setup.

Codename: base-only-word.
EOF
  cat > "$P/README.md" <<'EOF'
# Demo

[Old](docs/GUIDE.md#old-name) and [setup](docs/GUIDE.md#setup).

This is pending.

```bash
bash scripts/run.sh
```

[other](docs/NOTES.md#old-name) and [self](#old-name).
EOF
  cat > "$P/docs/GUIDE.md" <<'EOF'
# Guide

## Setup

Install it.

## Old name

Body of the section. As [the top](#old-name) says.

## Old name details

More.

## Repeated

one

## Repeated

two

- **Paging**: results come in pages
- **Limits**: 100 per call
EOF
  cat > "$P/docs/NOTES.md" <<'EOF'
# Notes

- The steps are in `docs/GUIDE.md § Old name`.
- Read Old name before you start.
- Old name details has the rest.
- Paging is slow.
- See `docs/GUIDE.md § Paging`.
- Broken from before: `docs/GUIDE.md § Nowhere`.
- History is in docs/OLD.md and [old](./OLD.md).
- Run `scripts/run.sh` first.
- myrun.sh is something else.
- Sub readme: sub/README.md.
- The root README.md stays.
- A is at ./A.md, later docs/sub/A.md.
- Only the new path: docs/sub/A.md.
- Call `old_helper` first.
- old_helper as a bare word in prose.
- Or write old_helper(3) directly.
- `old_helper_v2` is different.
- `cleanup` removes the file.
- The layer is layer-zeta18 today.
- old line ## kept as it was

```text
Old name in an example
y = old_helper(1)
```
EOF
  cat > "$P/docs/LEARNINGS.md" <<'EOF'
# Demo - Lessons

## Lessons

### Paginate the listing (2026-05-10)

- **Situation**: listing a large prefix
- **Lesson**: paginate, or the listing is cut at 1000 keys

### Other lesson

- **Lesson**: as with Paginate the listing (2026-05-10), check the count.
- **Note**: Other lesson is its own title.

### ~~Closed long ago~~

- **Lesson**: done.

### Third lesson

- **Lesson**: nothing to do with the others.
- **Detail**: a second line.
EOF
  cat > "$P/docs/PROJECT_SUMMARY.md" <<'EOF'
# Summary

Details: `docs/LEARNINGS.md § Paginate the listing (2026-05-10)`.

See Other lesson too.

And Third lesson. Closed long ago was closed.
EOF
  cat > "$P/docs/PLAN.md" <<'EOF'
# Plan

- The storage choice is 検討中.
- Format: TBD
- The migration is On hold.
- 待ち時間のデータを使う。
- Spending is tracked.

```text
pending in a fence
```
EOF
  cat > "$P/docs/REFS.md" <<'EOF'
# Refs

- In range: scripts/tool.py:3
- Beyond: scripts/tool.py:999
- No such file: nothing_here.py:5
- A host: http://example.com:8080
- By name: tool.py#L2
- Removed later: scripts/run.sh:4

```text
at scripts/tool.py:998 in a log
```
EOF
  printf '# Old doc\n\nThe history of the project.\nSecond line.\n' > "$P/docs/OLD.md"
  printf '# A\n\nThe document called A.\nSecond line.\n' > "$P/docs/A.md"
  printf '# Sub\n\nA readme in a subdirectory.\n' > "$P/sub/README.md"
  cat > "$P/scripts/tool.py" <<'EOF'
def old_helper(x):
    return x


def moved(y):
    return y


def f(z):
    return z


class Keeper:
    pass
EOF
  cat > "$P/scripts/run.sh" <<'EOF'
#!/bin/bash
cleanup() {
  rm -f "$1"
}
cleanup x
EOF
  printf '%s\n' '---' 'name: note' '---' '' "The guide's Old name section explains it." \
    'The layer was layer-zeta18 when this was written.' 'A word only the memory has: memory-only-word.' > "$M/note.md"
  printf '# S3\n\n## Prefix listing semantics\n\nPaginate. The layer is layer-zeta18. only-in-know.\n' > "$K/aws/s3.md"
  git -C "$P" init -q
  git -C "$P" add -A
  git -C "$P" commit -q -m base
}

# --- Test 1: nothing changed ---
test_clean() {
  local test_name="ref-grep: nothing differs from HEAD — clean, and the directions that need input say so"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  run_rg --project "$P"
  rc_is 0 || ok=1
  has "[kaizen-ref-grep]" || ok=1
  has "base=HEAD" || ok=1
  has "changed=0 file(s) (markdown 0, other 0)" || ok=1
  has "note=nothing differs from HEAD." "a zero may mean the edits are already committed" || ok=1
  has "pass --base <the commit the session started from>" || ok=1
  has "memory=not-given" || ok=1
  has "gone=0 (headings 0, labels 0, files 0, symbols 0)" || ok=1
  has "d1=none (nothing was removed or renamed)" || ok=1
  has "d4=not-run (no changed file under docs/ and no changed CLAUDE.md)" || ok=1
  has "d5=not-run (no --term." || ok=1
  has "d6=not-run (no --pending." || ok=1
  has "d7=not-run (" || ok=1
  has "fired=none" || ok=1
  has "status=clean" || ok=1
  hasnt "next=" "nothing fired, so there is nothing to classify" || ok=1
  [ -z "$RG_ERR" ] || { echo "  FAIL: stderr should be empty: $RG_ERR"; ok=1; }

  # The same edit, once uncommitted and once committed: only --base sees the second.
  swap_line "$P/docs/GUIDE.md" "## Old name" "## New name" || ok=1
  git -C "$P" commit -q -am "rename a heading"
  run_rg --project "$P"
  has "changed=0 file(s)" || ok=1
  run_rg --project "$P" --base HEAD~1
  rc_is 1 || ok=1
  has "base=HEAD~1" || ok=1
  has 'gone: heading "Old name" (docs/GUIDE.md)' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: d1, a heading is gone ---
test_d1_heading() {
  local test_name="ref-grep d1: a renamed heading — text mentions, link anchors, the same file, memory; not a longer heading, not a fence"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  swap_line "$P/docs/GUIDE.md" "## Old name" "## New name" || ok=1
  run_rg --project "$P" --memory "$M"
  rc_is 1 || ok=1
  has "changed=1 file(s) (markdown 1, other 0)" || ok=1
  has "changed: M docs/GUIDE.md" || ok=1
  has "memory=1 file(s)" || ok=1
  has "gone=1 (headings 1, labels 0, files 0, symbols 0)" || ok=1
  has 'gone: heading "Old name" (docs/GUIDE.md)' || ok=1
  in_dir d1 'docs/NOTES.md:3: [heading "Old name"] - The steps are in `docs/GUIDE.md § Old name`.' || ok=1
  in_dir d1 'docs/NOTES.md:4: [heading "Old name"] - Read Old name before you start.' || ok=1
  in_dir d1 'README.md:3: [heading "Old name"]' "a link anchor to the heading is a reference to it" || ok=1
  in_dir d1 'docs/GUIDE.md:9: [heading "Old name"]' "a mention in the file itself is listed" || ok=1
  in_dir d1 'memory/note.md:5: [heading "Old name"]' "the memory directory is searched" || ok=1
  not_in_dir d1 "Old name details has the rest" \
    "a line that names a longer heading of the file is not a mention of the shorter one" || ok=1
  not_in_dir d1 "docs/GUIDE.md:11:" "heading lines of the file itself are not hits" || ok=1
  not_in_dir d1 "Old name in an example" "a code fence is not searched for a heading" || ok=1
  not_in_dir d1 "README.md:11:" "an anchor into another file, or into the file itself, is not this heading" || ok=1
  has "d1=5 hit(s)" || ok=1
  has "fired=d1" || ok=1
  has "next=classify each hit before editing anything (how: .claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方)" || ok=1
  has "status=hits" || ok=1

  # Without --memory nothing is derived, and the memory file is not searched.
  run_rg --project "$P"
  has "memory=not-given" || ok=1
  not_in_dir d1 "memory/" || ok=1
  has "d1=4 hit(s)" || ok=1

  # An edit that removes nothing.
  make_repo
  echo "One more paragraph." >> "$P/docs/GUIDE.md"
  run_rg --project "$P"
  has "gone=0 (" || ok=1
  has "d1=none (nothing was removed or renamed)" || ok=1

  # One of two headings with the same text is removed: one is gone, nobody mentions it.
  make_repo
  printf '%s\n' '# Guide' '' '## Setup' '' 'Install it.' '' '## Old name' '' 'Body.' '' '## Old name details' '' \
    'More.' '' '## Repeated' '' 'one' '' '- **Paging**: results come in pages' '- **Limits**: 100 per call' \
    > "$P/docs/GUIDE.md"
  run_rg --project "$P"
  has 'gone: heading "Repeated" (docs/GUIDE.md)' || ok=1
  has "gone=1 (headings 1, " || ok=1
  has "d1=none (no line mentions what is gone)" "gone, but not mentioned: a different zero than nothing gone" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: d1, a list label is gone ---
test_d1_label() {
  local test_name="ref-grep d1: a list label that is gone is searched only as a § reference"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  drop_line "$P/docs/GUIDE.md" "- **Paging**: results come in pages" || ok=1
  run_rg --project "$P"
  rc_is 1 || ok=1
  has 'gone: label "Paging" (docs/GUIDE.md; searched as § Paging only)' || ok=1
  has "gone=1 (headings 0, labels 1, files 0, symbols 0)" || ok=1
  in_dir d1 'docs/NOTES.md:7: [label "Paging"] - See `docs/GUIDE.md § Paging`.' || ok=1
  not_in_dir d1 "Paging is slow" "a label is a common word: plain text is not a reference to it" || ok=1
  has "d1=1 hit(s)" || ok=1

  # A label that another list item of the file still carries is not gone.
  make_repo
  drop_line "$P/docs/LEARNINGS.md" "- **Lesson**: nothing to do with the others." || ok=1
  run_rg --project "$P"
  hasnt 'gone: label "Lesson"' "§ Lesson still resolves while one item carries the label" || ok=1
  has "gone=0 (" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: d1, a file is gone ---
test_d1_file() {
  local test_name="ref-grep d1: deleted and renamed files — by name, by path when the name is not unique, in code fences too"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  # Rename detection is asked for by the script, not left to the git configuration.
  git -C "$P" config diff.renames false
  git -C "$P" mv docs/OLD.md docs/NEW.md
  git -C "$P" rm -q scripts/run.sh sub/README.md
  mkdir -p "$P/docs/sub"
  git -C "$P" mv docs/A.md docs/sub/A.md
  run_rg --project "$P"
  rc_is 1 || ok=1
  has "changed: R docs/NEW.md (was docs/OLD.md)" || ok=1
  has "changed: D scripts/run.sh" || ok=1
  has "gone: file docs/OLD.md (now docs/NEW.md)" || ok=1
  has "gone: file scripts/run.sh" || ok=1
  has "gone: file sub/README.md; searched by path: another file is named README.md" || ok=1
  has "gone: file docs/A.md (now docs/sub/A.md)" || ok=1
  # The function that scripts/run.sh defined went with the file.
  has "gone: symbol cleanup" || ok=1
  has "gone=5 (headings 0, labels 0, files 4, symbols 1)" || ok=1
  in_dir d1 "docs/NOTES.md:9: [file docs/OLD.md] - History is in docs/OLD.md and [old](./OLD.md)." || ok=1
  in_dir d1 'docs/NOTES.md:10: [file scripts/run.sh] - Run `scripts/run.sh` first.' || ok=1
  in_dir d1 "README.md:8: [file scripts/run.sh] bash scripts/run.sh" \
    "a command in a code fence names the file as well" || ok=1
  not_in_dir d1 "myrun.sh is something else" "a longer file name is another file" || ok=1
  in_dir d1 "docs/NOTES.md:12: [file sub/README.md] - Sub readme: sub/README.md." || ok=1
  not_in_dir d1 "The root README.md stays" "the name alone belongs to the file that is still there" || ok=1
  in_dir d1 "docs/NOTES.md:14: [file docs/A.md] - A is at ./A.md, later docs/sub/A.md." \
    "a moved file: the old relative link is a hit" || ok=1
  not_in_dir d1 "Only the new path: docs/sub/A.md." "the new path is not a mention of the old file" || ok=1
  # docs/REFS.md names scripts/run.sh as well (with a line number).
  in_dir d1 "docs/REFS.md:8: [file scripts/run.sh]" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: d1, a function is gone ---
test_d1_symbol() {
  local test_name="ref-grep d1: a renamed function — in code spans, fences, or before a parenthesis; a moved one is not gone"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  cat > "$P/scripts/tool.py" <<'EOF'
def new_helper(x):
    return x


class Keeper:
    pass
EOF
  printf 'def moved(y):\n    return y\n' > "$P/scripts/other.py"
  git -C "$P" add scripts/other.py
  cat > "$P/scripts/run.sh" <<'EOF'
#!/bin/bash
tidy() {
  rm -f "$1"
}
tidy x
EOF
  run_rg --project "$P"
  rc_is 1 || ok=1
  has "changed=3 file(s) (markdown 0, other 3)" || ok=1
  has "gone: symbol old_helper" || ok=1
  has "gone: symbol cleanup" || ok=1
  has "gone: symbol f (not searched: shorter than 3 characters)" || ok=1
  hasnt "gone: symbol moved" "a definition that reappears in the diff has moved, not gone" || ok=1
  hasnt "gone: symbol new_helper" || ok=1
  hasnt "gone: symbol Keeper" || ok=1
  has "gone=3 (headings 0, labels 0, files 0, symbols 3)" || ok=1
  in_dir d1 'docs/NOTES.md:16: [symbol old_helper] - Call `old_helper` first.' || ok=1
  in_dir d1 "docs/NOTES.md:18: [symbol old_helper] - Or write old_helper(3) directly." || ok=1
  in_dir d1 "docs/NOTES.md:26: [symbol old_helper] y = old_helper(1)" "a code fence is searched for a symbol" || ok=1
  in_dir d1 'docs/NOTES.md:20: [symbol cleanup] - `cleanup` removes the file.' || ok=1
  not_in_dir d1 "old_helper as a bare word in prose" "a bare word in prose is not taken for the symbol" || ok=1
  not_in_dir d1 "old_helper_v2" "a longer identifier is another symbol" || ok=1
  has "d1=4 hit(s)" || ok=1
  # The docs that point into the changed file by line number belong to d7.
  in_dir d7 "docs/REFS.md:3: [scripts/tool.py:3] the target changed in this run" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6: d2, the content went and the heading stayed ---
test_d2() {
  local test_name="ref-grep d2: a section replaced by a pointer line, a heading struck through — who still points at them"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  drop_line "$P/docs/LEARNINGS.md" "- **Situation**: listing a large prefix" || ok=1
  swap_line "$P/docs/LEARNINGS.md" "- **Lesson**: paginate, or the listing is cut at 1000 keys" \
    "- **昇格先**: → knowledge/aws/s3.md § Prefix listing semantics" || ok=1
  # Control: a pointer line is added to a section that loses nothing.
  echo "- **昇格先**: → knowledge/aws/s3.md § Prefix listing semantics" >> "$P/docs/LEARNINGS.md"
  run_rg --project "$P" --knowledge "$K"
  rc_is 1 || ok=1
  in_dir d2 'docs/PROJECT_SUMMARY.md:3: [emptied "Paginate the listing (2026-05-10)"]' || ok=1
  in_dir d2 'docs/LEARNINGS.md:11: [emptied "Paginate the listing (2026-05-10)"]' \
    "another entry of the same file that points at the emptied one is listed" || ok=1
  not_in_dir d2 "docs/LEARNINGS.md:7:" "the lines of the section itself are not hits" || ok=1
  not_in_dir d2 'emptied "Third lesson"' "a section that only gained a pointer still has its text" || ok=1
  has "d2=2 hit(s)" || ok=1
  hasnt 'gone: heading' "the heading is still there: this is not d1" || ok=1
  has "d4=none (no MISS / NUM / OK~ on the lines this change added)" "the pointer resolves in the knowledge directory" || ok=1
  has "fired=d2" || ok=1

  # A heading struck through; and a section that only lost a line.
  make_repo
  swap_line "$P/docs/LEARNINGS.md" "### Other lesson" "### ~~Other lesson~~" || ok=1
  drop_line "$P/docs/LEARNINGS.md" "- **Detail**: a second line." || ok=1
  run_rg --project "$P" --knowledge "$K"
  rc_is 1 || ok=1
  in_dir d2 'docs/PROJECT_SUMMARY.md:5: [struck "Other lesson"] See Other lesson too.' || ok=1
  not_in_dir d2 "Third lesson" "lines removed without a pointer: the text was edited, not replaced" || ok=1
  not_in_dir d2 "Other lesson is its own title" "the lines of the section itself are not hits" || ok=1
  not_in_dir d2 "Closed long ago" "a heading that was struck before this change is not news" || ok=1
  has "d2=1 hit(s)" || ok=1
  hasnt 'gone: heading "Other lesson"' "a struck heading still resolves, so it is not gone" || ok=1
  hasnt 'gone: heading "~~Other lesson~~"' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 7: d3, a heading was swallowed ---
test_d3() {
  local test_name="ref-grep d3: a heading joined to the line before it — not a code span, not a fence, not an old line"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  swap_line "$P/docs/GUIDE.md" "Install it." "Install it.## Old name" || ok=1
  drop_line "$P/docs/GUIDE.md" "## Old name" || ok=1
  cat >> "$P/docs/GUIDE.md" <<'EOF'

Use `## Title` for a section.

```text
x ## y
```

## Added
EOF
  echo "One more line." >> "$P/docs/NOTES.md"
  run_rg --project "$P"
  rc_is 1 || ok=1
  in_dir d3 "docs/GUIDE.md:5: [heading marker inside a line] Install it.## Old name" || ok=1
  has "d3=1 hit(s)" || ok=1
  hasnt "d3_headings:" "one heading went and one was added: the count did not go down" || ok=1
  not_in_dir d3 'Use `## Title`' "a marker inside a code span is an example" || ok=1
  not_in_dir d3 "x ## y" "a marker inside a code fence is an example" || ok=1
  not_in_dir d3 "old line ## kept as it was" "a line that was already there was not swallowed by this change" || ok=1
  # The swallowed heading is gone as a heading, and its text is still in the file.
  has 'gone: heading "Old name" (docs/GUIDE.md)' || ok=1
  in_dir d1 "docs/GUIDE.md:5: [heading \"Old name\"] Install it.## Old name" || ok=1

  # Fewer headings than before is reported next to d3.
  make_repo
  swap_line "$P/docs/GUIDE.md" "Install it." "Install it.## Old name" || ok=1
  drop_line "$P/docs/GUIDE.md" "## Old name" || ok=1
  run_rg --project "$P"
  has "d3_headings: docs/GUIDE.md 6 -> 5 (# headings outside code fences)" || ok=1

  # An ordinary edit.
  make_repo
  echo "Plain text, C# and issue #12." >> "$P/docs/GUIDE.md"
  run_rg --project "$P"
  has "d3=none (no added line carries a heading marker in its middle)" || ok=1
  hasnt "d3_headings:" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 8: d4 and d7, the references of the edited docs ---
test_d4_d7_refs() {
  local test_name="ref-grep d4/d7: a broken reference written now is d4, one that was already there is d7"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  cat >> "$P/docs/NOTES.md" <<'EOF'
- New broken: `docs/GUIDE.md § Also nowhere`.
- New fine: `docs/GUIDE.md § Setup`.
EOF
  printf '# Fresh\n\nPoints at `docs/GUIDE.md § Not there either`.\n' > "$P/docs/FRESH.md"
  mkdir -p "$P/output"
  printf '# Report\n\nGenerated: `docs/GUIDE.md § Generated nowhere`.\n' > "$P/output/REPORT.md"
  run_rg --project "$P"
  rc_is 1 || ok=1
  has "changed: M docs/NOTES.md" || ok=1
  hasnt "changed: A output/REPORT.md" "an untracked file outside docs/ is not one of the project docs" || ok=1
  not_in_dir d4 "output/REPORT.md" "its references are not judged" || ok=1
  has "untracked: output/REPORT.md" "it is listed as a file that may be this session's" || ok=1
  has "changed=2 file(s) (markdown 2, other 0)" || ok=1
  has "changed: A docs/FRESH.md" "an untracked file under docs/ counts as new" || ok=1
  in_dir d4 'MISS docs/NOTES.md:28  `docs/GUIDE.md § Also nowhere`' || ok=1
  in_dir d4 'MISS docs/FRESH.md:3  `docs/GUIDE.md § Not there either`' || ok=1
  not_in_dir d4 "§ Nowhere" "a reference that was already broken is not what this change wrote" || ok=1
  in_dir d7 'MISS docs/NOTES.md:8  `docs/GUIDE.md § Nowhere`' || ok=1
  not_in_dir d7 "Also nowhere" || ok=1
  has "d4=2 hit(s)" || ok=1
  has "d7=1 hit(s)" || ok=1
  has "refs_total=total: scanned 2 file(s) / references OK 3 / OK~ 0 / MISS 3" \
    "the totals of kaizen-check-refs.py are carried over" || ok=1
  has "fired=d4,d7" || ok=1

  # Only a file outside docs/ changed: the reference check has nothing to run on.
  make_repo
  echo "More." >> "$P/README.md"
  run_rg --project "$P"
  rc_is 0 || ok=1
  has "changed: M README.md" || ok=1
  has "d4=not-run (no changed file under docs/ and no changed CLAUDE.md)" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9: d5, a corrected claim ---
test_d5_term() {
  local test_name="ref-grep d5: --term — the project, the memory, knowledge/ through the search script; a new word is not an old claim"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  echo "The layer is layer-zeta19." >> "$P/CLAUDE.md"
  run_rg --project "$P" --memory "$M" --knowledge "$K" --term layer-zeta18 --term layer-zeta19
  rc_is 1 || ok=1
  in_dir d5 'docs/NOTES.md:21: [term "layer-zeta18"] - The layer is layer-zeta18 today.' || ok=1
  in_dir d5 'memory/note.md:6: [term "layer-zeta18"]' || ok=1
  in_dir d5 'CLAUDE.md:8: [term "layer-zeta19"]' || ok=1
  has "d5=3 hit(s)" || ok=1
  has "d5_knowledge=1 file(s) in the [kaizen-search-knowledge] block below" || ok=1
  has '[K] "layer-zeta18": 1 file(s)' "the block of the search script is printed unchanged" || ok=1
  has '[K] "layer-zeta19": 0 file(s)' || ok=1
  has 'warning: --term "layer-zeta19" is not in HEAD — this change wrote it.' || ok=1
  hasnt 'warning: --term "layer-zeta18"' "a word that the base already had is a word of the old claim" || ok=1
  # The search block comes after the block of this script.
  printf '%s\n' "$RG_OUT" | awk '/^status=/ && !s { s = NR } /^\[kaizen-search-knowledge\]/ { if (!k) k = NR; n++ } END { exit !(s && k && s < k && n == 1) }' \
    || { echo "  FAIL: the search block should be printed once, after the status line"; ok=1; }

  run_rg --project "$P" --term base-only-word
  in_dir d5 '[term "base-only-word"] Codename: base-only-word.' || ok=1
  hasnt 'warning: --term "base-only-word"' \
    "every hit is in a changed file, but the base had the word: it is not new" || ok=1

  # A word the project never had, but a memory file has: a hit outside the changed files means it was there before.
  echo "memory-only-word comes back." >> "$P/CLAUDE.md"
  run_rg --project "$P" --memory "$M" --term memory-only-word
  in_dir d5 'memory/note.md:7: [term "memory-only-word"]' || ok=1
  hasnt 'warning: --term "memory-only-word"' \
    "a hit in a file this change did not touch: the word is not new" || ok=1

  # No knowledge directory: not searched is not zero.
  run_rg --project "$P" --term layer-zeta18
  has "d5_knowledge=not-searched (no knowledge directory)" || ok=1
  hasnt "[kaizen-search-knowledge]" || ok=1
  in_dir d5 "docs/NOTES.md:21:" || ok=1

  # Only knowledge/ still carries the word.
  run_rg --project "$P" --knowledge "$K" --term only-in-know
  rc_is 1 || ok=1
  has "d5=none in the project (knowledge/ has hits)" || ok=1
  has "fired=d5" || ok=1

  # Nowhere at all: a zero, with the reminder that it proves nothing.
  make_repo
  run_rg --project "$P" --knowledge "$K" --term no-such-word-zz
  rc_is 0 || ok=1
  has "d5=none (no line carries the word — a zero is not proof" || ok=1
  has "d5_knowledge=0 file(s) in the [kaizen-search-knowledge] block below" || ok=1

  # Without --knowledge: the registry the project is linked to comes before $KAIZEN_KNOWLEDGE_DIR,
  # which is the parent of every registry.
  export KAIZEN_KNOWLEDGE_DIR="$K"
  run_rg --project "$P" --term only-in-know
  has "d5_knowledge=1 file(s) in the [kaizen-search-knowledge] block below" \
    "with no knowledge/ in the project, the environment variable is the fallback" || ok=1
  mkdir -p "$P/knowledge/meta"
  printf '# Linked\n\nlinked-registry-word\n' > "$P/knowledge/meta/NOTE.md"
  run_rg --project "$P" --term only-in-know --term linked-registry-word
  has '[K] "only-in-know": 0 file(s)' "the other registries are not searched" || ok=1
  has '[K] "linked-registry-word": 1 file(s)' || ok=1
  unset KAIZEN_KNOWLEDGE_DIR
  rm -rf "$P/knowledge"
  run_rg --project "$P" --knowledge "$K" --term no-such-word-zz
  hasnt 'warning: --term "no-such-word-zz"' "a word that is nowhere was not written by this change either" || ok=1
  has "status=clean" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 10: d6, waiting-state words ---
test_d6_pending() {
  local test_name="ref-grep d6: --pending lists the waiting-state lines of the project docs, and only when asked"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  run_rg --project "$P"
  has "d6=not-run (no --pending." || ok=1
  hasnt "d6: " || ok=1

  run_rg --project "$P" --pending
  rc_is 1 || ok=1
  in_dir d6 "docs/PLAN.md:3: [waiting-state word] - The storage choice is 検討中." || ok=1
  in_dir d6 "docs/PLAN.md:4: [waiting-state word] - Format: TBD" || ok=1
  in_dir d6 "docs/PLAN.md:5: [waiting-state word] - The migration is On hold." "the words are matched without regard to case" || ok=1
  not_in_dir d6 "待ち時間" "a waiting time is not a waiting state" || ok=1
  not_in_dir d6 "Spending" "a word that only contains the letters is not the word" || ok=1
  not_in_dir d6 "pending in a fence" || ok=1
  not_in_dir d6 "README.md" "README.md is not one of the project docs" || ok=1
  has "d6=3 hit(s)" || ok=1
  has "fired=d6" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 11: d7, line-number references ---
test_d7_line_refs() {
  local test_name="ref-grep d7: line-number references — beyond the end, a changed target, a removed file; a port is not a line"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  # The doc with the references was edited; the files it points into were not.
  echo "- One more line." >> "$P/docs/REFS.md"
  run_rg --project "$P"
  rc_is 1 || ok=1
  in_dir d7 "docs/REFS.md:4: [scripts/tool.py:999] beyond the end of scripts/tool.py (14 lines)" || ok=1
  not_in_dir d7 "[scripts/tool.py:3]" "a line that exists is not a hit while the target is untouched" || ok=1
  not_in_dir d7 "example.com" "a host and a port are not a file and a line" || ok=1
  not_in_dir d7 "nothing_here.py" "a file that is not in the project is not judged" || ok=1
  not_in_dir d7 "tool.py:998" "a line number inside a code fence is a log or an example" || ok=1
  has "d7_line_refs=3 checked and in range, 1 not judged (no such file in the project)" || ok=1
  has "d7=1 hit(s)" || ok=1

  # The targets changed; the doc was not edited.
  make_repo
  echo "# a comment" >> "$P/scripts/tool.py"
  git -C "$P" rm -q scripts/run.sh
  run_rg --project "$P"
  rc_is 1 || ok=1
  in_dir d7 "docs/REFS.md:3: [scripts/tool.py:3] the target changed in this run, so the line may have moved" || ok=1
  in_dir d7 "docs/REFS.md:7: [tool.py:2] the target changed in this run" "a file name alone resolves when it is unique" || ok=1
  in_dir d7 "docs/REFS.md:8: [scripts/run.sh:4] the file was removed or renamed by this change" || ok=1
  not_in_dir d7 "tool.py:998" || ok=1
  has "d7=4 hit(s)" || ok=1

  # Only one target changed: the references into the other file are not this run's to report.
  make_repo
  echo "# a comment" >> "$P/scripts/run.sh"
  run_rg --project "$P"
  rc_is 1 || ok=1
  in_dir d7 "docs/REFS.md:8: [scripts/run.sh:4] the target changed in this run" || ok=1
  not_in_dir d7 "tool.py" "a doc that was not edited is asked only about the files that changed" || ok=1
  has "d7=1 hit(s)" || ok=1
  hasnt "d7_line_refs=" "nothing was checked for range, so no count of it is printed" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 12: where nothing can be judged ---
test_not_judged() {
  local test_name="ref-grep: not a git work tree, an unknown --base, no commit yet — none of them looks like 'nothing found'"
  setup_test_env "$test_name"
  local ok=0 d="$TEST_HOME/plain"
  mkdir -p "$d/docs"
  printf '# Notes\n\nSee `docs/GUIDE.md § Nowhere`.\n' > "$d/docs/NOTES.md"

  run_rg --project "$d"
  rc_is 3 || ok=1
  has "[kaizen-ref-grep]" || ok=1
  has "reason=not a git work tree" || ok=1
  has "status=skipped" || ok=1
  # The note names a command, not a search "by hand" (the command is run in tests/test_update_docs_flow.sh).
  has "kaizen-search-knowledge.sh --also . <word>" || ok=1
  hasnt "by hand" "the substitute is a script that exists" || ok=1
  hasnt "d1=" "no direction is reported when none was run" || ok=1
  hasnt "status=clean" || ok=1

  # No commit yet: every file is new, and the references are still checked.
  git -C "$d" init -q
  run_rg --project "$d"
  rc_is 1 || ok=1
  has "base=(no commit yet — every file counts as new)" || ok=1
  has "changed: A docs/NOTES.md" || ok=1
  in_dir d4 'MISS docs/NOTES.md:3  `docs/GUIDE.md § Nowhere`' || ok=1
  hasnt "note=nothing differs from HEAD" || ok=1

  # No commit and no file: there is no HEAD to differ from, so the note about HEAD is not printed.
  mkdir -p "$TEST_HOME/empty"
  git -C "$TEST_HOME/empty" init -q
  run_rg --project "$TEST_HOME/empty"
  rc_is 0 || ok=1
  has "changed=0 file(s) (markdown 0, other 0)" || ok=1
  hasnt "note=nothing differs from HEAD" || ok=1
  has "status=clean" || ok=1

  run_rg --project "$d" --base HEAD~3
  rc_is 3 || ok=1
  [ -z "$RG_OUT" ] || { echo "  FAIL: stdout should be empty when --base cannot be resolved"; ok=1; }
  assert_output_contains "$RG_ERR" "--base HEAD~3 cannot be resolved: the repository has no commit yet" || ok=1

  make_repo
  run_rg --project "$P" --base no-such-ref
  rc_is 3 || ok=1
  [ -z "$RG_OUT" ] || { echo "  FAIL: stdout should be empty when --base cannot be resolved"; ok=1; }
  assert_output_contains "$RG_ERR" "--base no-such-ref cannot be resolved: no such commit" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 13: usage ---
test_usage() {
  local test_name="ref-grep: bad arguments go to stderr with exit code 3, and print no block"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  run_rg
  rc_is 3 || ok=1
  [ -z "$RG_OUT" ] || { echo "  FAIL: stdout should be empty on a usage error"; ok=1; }
  assert_output_contains "$RG_ERR" "Error: --project <root> is required" || ok=1
  assert_output_contains "$RG_ERR" "Usage: kaizen-ref-grep.py --project <root>" || ok=1

  run_rg --project "$TEST_HOME/nowhere"
  rc_is 3 || ok=1
  assert_output_contains "$RG_ERR" "project directory does not exist" || ok=1

  run_rg --project "$P" --bogus
  rc_is 3 || ok=1
  assert_output_contains "$RG_ERR" "unknown argument: --bogus" || ok=1

  run_rg --project "$P" --max 0
  rc_is 3 || ok=1
  assert_output_contains "$RG_ERR" "--max needs an integer of 1 or more: 0" || ok=1
  run_rg --project "$P" --max many
  rc_is 3 || ok=1
  [ -z "$RG_OUT" ] || { echo "  FAIL: stdout should be empty on a usage error"; ok=1; }

  run_rg --project "$P" --term
  rc_is 3 || ok=1
  assert_output_contains "$RG_ERR" "--term needs a value" || ok=1
  run_rg --project "$P" --term " "
  rc_is 3 || ok=1
  assert_output_contains "$RG_ERR" "--term needs a non-empty word" || ok=1

  run_rg --project "$P" --knowledge "$TEST_HOME/no-knowledge-here"
  rc_is 3 || ok=1
  [ -z "$RG_OUT" ] || { echo "  FAIL: stdout should be empty on a usage error"; ok=1; }
  assert_output_contains "$RG_ERR" "knowledge directory does not exist: $TEST_HOME/no-knowledge-here" || ok=1

  run_rg --help
  rc_is 0 || ok=1
  has "Usage:" || ok=1
  has "Exit codes:" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 14: incomplete ---
test_incomplete() {
  local test_name="ref-grep: a file that cannot be read, a memory directory that is not there — incomplete, hits kept"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  # A changed doc that is no longer text: it is not read as "every heading is gone".
  printf '# Guide\n\n\377\376 not utf-8\n' > "$P/docs/GUIDE.md"
  swap_line "$P/docs/LEARNINGS.md" "### Other lesson" "### Another lesson" || ok=1
  run_rg --project "$P"
  rc_is 2 || ok=1
  has "unread: docs/GUIDE.md (UnicodeDecodeError)" || ok=1
  hasnt 'gone: heading "Setup"' "an unreadable file did not lose its headings" || ok=1
  has 'gone: heading "Other lesson" (docs/LEARNINGS.md)' "what could be judged is still judged" || ok=1
  in_dir d1 "docs/PROJECT_SUMMARY.md:5: [heading \"Other lesson\"]" || ok=1
  has "fired=d1" || ok=1
  has "incomplete=1 file(s) could not be read" || ok=1
  has "status=incomplete" || ok=1
  hasnt "status=hits" || ok=1

  make_repo
  run_rg --project "$P" --memory "$TEST_HOME/no-memory-here"
  rc_is 2 || ok=1
  has "memory=no-dir ($TEST_HOME/no-memory-here)" || ok=1
  has "incomplete=the memory directory does not exist" || ok=1
  has "status=incomplete" || ok=1

  # A memory directory, or one below it, that cannot be listed: not "0 files".
  mkdir -p "$M/sub"
  chmod 000 "$M/sub"
  if [ -r "$M/sub" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
  else
    run_rg --project "$P" --memory "$M"
    rc_is 2 || ok=1
    has "memory=1 file(s)" || ok=1
    has "unread: memory/sub (the directory could not be listed: PermissionError)" || ok=1
    chmod 000 "$M"
    run_rg --project "$P" --memory "$M"
    chmod 755 "$M"
    rc_is 2 || ok=1
    has "memory=not-counted (the directory could not be listed" || ok=1
    has "status=incomplete" || ok=1
  fi
  chmod 755 "$M/sub"
  rmdir "$M/sub"

  # The reference check could not finish (a referenced file is not text): d4 is "not judged", not "none".
  make_repo
  printf '# Bad\n\n\377\376 not utf-8\n' > "$P/docs/BAD.md"
  git -C "$P" add docs/BAD.md
  git -C "$P" commit -q -m "a file that is not text"
  echo '- See `docs/BAD.md § Bad`.' >> "$P/docs/PLAN.md"
  run_rg --project "$P"
  rc_is 2 || ok=1
  has "d4=not-judged (kaizen-check-refs.py ended with exit code 2" || ok=1
  has "not_judged=d4,d7" || ok=1
  hasnt "d4=none" "a check that did not finish found nothing because it did not look" || ok=1
  has "status=incomplete" || ok=1

  # The checker is not next to the script: no direction runs, and it does not look like a clean run.
  make_repo
  mkdir -p "$TEST_HOME/alone"
  cp "$REF_GREP" "$KAIZEN_CLI_DIR/framework/bin/kaizen-git-state.sh" "$TEST_HOME/alone/"
  swap_line "$P/docs/GUIDE.md" "## Old name" "## New name" || ok=1
  RG_RC=0
  RG_OUT=$(python3 "$TEST_HOME/alone/kaizen-ref-grep.py" --project "$P" 2>/dev/null) || RG_RC=$?
  rc_is 2 || ok=1
  has "error=cannot load kaizen-check-refs.py" || ok=1
  has "status=incomplete" || ok=1
  hasnt "d1=" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 15: --exclude and --max ---
test_exclude_and_max() {
  local test_name="ref-grep: --exclude leaves past logs out, --max folds a long list and says how many are left"
  setup_test_env "$test_name"
  local ok=0
  make_repo
  mkdir -p "$P/docs/archive"
  printf '# Log\n\n- 2026-01-05: wrote Old name.\n' > "$P/docs/archive/LOG.md"
  printf '# Changes\n\n- Old name was added.\n' > "$P/CHANGELOG.md"
  git -C "$P" add -A
  git -C "$P" commit -q -m logs
  swap_line "$P/docs/GUIDE.md" "## Old name" "## New name" || ok=1

  run_rg --project "$P"
  in_dir d1 "docs/archive/LOG.md:3:" || ok=1
  in_dir d1 "CHANGELOG.md:3:" || ok=1
  has "d1=6 hit(s)" || ok=1

  run_rg --project "$P" --exclude archive --exclude CHANGELOG.md
  has "excluded=archive, CHANGELOG.md" || ok=1
  not_in_dir d1 "docs/archive/LOG.md" || ok=1
  not_in_dir d1 "CHANGELOG.md" || ok=1
  has "d1=4 hit(s)" || ok=1

  run_rg --project "$P" --max 1
  has "d1=6 hit(s)" "the count is the whole list, not what --max shows" || ok=1
  has "d1_more=5 (raise --max to list them)" || ok=1
  [ "$(dir_lines d1 | wc -l | tr -d ' ')" = "1" ] || { echo "  FAIL: --max 1 should list one d1 line"; ok=1; }

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 16: a project below the top of the repository, and a file name that git would quote ---
test_paths() {
  local test_name="ref-grep: a project inside a larger repository sees only its own changes; a non-ASCII file name is not lost"
  setup_test_env "$test_name"
  local ok=0 top="$TEST_HOME/mono"
  mkdir -p "$top/app/docs" "$top/other/docs"
  printf '# Guide\n\n## Old name\n\nText.\n' > "$top/app/docs/GUIDE.md"
  printf '# Notes\n\nRead Old name.\n' > "$top/app/docs/メモ.md"
  printf '# Other\n\n## Elsewhere\n\nRead Old name.\n' > "$top/other/docs/OTHER.md"
  echo 'echo 1' > "$top/app/run.sh"
  git -C "$top" init -q
  git -C "$top" add -A
  git -C "$top" commit -q -m base
  swap_line "$top/app/docs/GUIDE.md" "## Old name" "## New name" || ok=1
  swap_line "$top/other/docs/OTHER.md" "## Elsewhere" "## Moved" || ok=1
  echo "追記。" >> "$top/app/docs/メモ.md"
  echo 'echo 2' >> "$top/app/run.sh"

  run_rg --project "$top/app"
  rc_is 1 || ok=1
  has "changed=3 file(s) (markdown 2, other 1)" || ok=1
  has "rewritten: docs/GUIDE.md § New name (line 3, -1 +1, " || ok=1
  has "other_changed: run.sh (-0 +1)" "the counts are found under the path inside the project" || ok=1
  has "changed: M docs/GUIDE.md" || ok=1
  has "changed: M docs/メモ.md" "a path that git quotes by default is read as it is" || ok=1
  hasnt "OTHER.md" "the rest of the repository is not this project" || ok=1
  hasnt 'heading "Elsewhere"' || ok=1
  in_dir d1 'docs/メモ.md:3: [heading "Old name"] Read Old name.' || ok=1
  has "d1=1 hit(s)" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 17: one extractor, one search, nothing written ---
test_borrows_not_copies() {
  local test_name="ref-grep: headings and fences come from kaizen-check-refs.py, knowledge/ from the search script; nothing is written"
  setup_test_env "$test_name"
  local ok=0 code
  make_repo
  code="$(grep -v '^ *#' "$REF_GREP")"

  assert_output_contains "$code" "cr.iter_lines(text)" "code fences are decided by the shared function" || ok=1
  assert_output_contains "$code" "cr.HEADING.match(line)" || ok=1
  assert_output_contains "$code" "cr.LIST_BULLET.match(line)" || ok=1
  assert_output_contains "$code" "cr.ARROW_REF.search(" "a pointer line is what the checker calls one" || ok=1
  assert_output_contains "$code" "SEARCH = HERE / 'kaizen-search-knowledge.sh'" || ok=1
  assert_output_not_contains "$code" "昇格先" \
    "the markers of docs/LEARNINGS.md have one reader, and it is not this script" || ok=1
  assert_output_not_contains "$code" "昇格候補" || ok=1
  assert_output_not_contains "$code" "Promoted" || ok=1
  assert_output_not_contains "$code" "'^(#{1,6})" "no second heading pattern" || ok=1

  # A run leaves nothing behind: no bytecode next to the scripts, nothing in the project.
  swap_line "$P/docs/GUIDE.md" "## Old name" "## New name" || ok=1
  run_rg --project "$P" --knowledge "$K" --term layer-zeta18
  rc_is 1 || ok=1
  [ ! -e "$KAIZEN_CLI_DIR/framework/bin/__pycache__" ] \
    || { echo "  FAIL: the run left a __pycache__ in framework/bin"; ok=1; }
  [ "$(git -C "$P" status --porcelain | wc -l | tr -d ' ')" = "1" ] \
    || { echo "  FAIL: the run changed the project: $(git -C "$P" status --porcelain)"; ok=1; }

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 18: the command reads the lines the script prints ---
test_command_names_real_lines() {
  local test_name="update-docs: every output line the reading rules name is printed by the script"
  setup_test_env "$test_name"
  local ok=0 all key rules
  make_repo

  # One run in which every direction has something to say, and the runs that end early.
  swap_line "$P/docs/GUIDE.md" "Install it." "Install it.## Old name" || ok=1
  drop_line "$P/docs/GUIDE.md" "## Old name" || ok=1
  swap_line "$P/docs/LEARNINGS.md" "### Other lesson" "### ~~Other lesson~~" || ok=1
  echo '- New broken: `docs/GUIDE.md § Also nowhere`.' >> "$P/docs/NOTES.md"
  echo "The layer is layer-zeta19." >> "$P/CLAUDE.md"
  run_rg --project "$P" --knowledge "$K" --term layer-zeta19 --pending
  all="$RG_OUT"
  for key in d1 d2 d3 d4 d5 d6 d7; do
    assert_output_contains "$all" "$key=" "the run should report direction $key" || ok=1
    assert_output_contains "$(printf '%s\n' "$all" | grep "^$key: " || true)" "$key: " \
      "direction $key should have a hit line in this run" || ok=1
  done
  run_rg --project "$P"
  all="$all"$'\n'"$RG_OUT"
  run_rg --project "$TEST_HOME"
  all="$all"$'\n'"$RG_OUT"
  printf '# Guide\n\n\377\376 not utf-8\n' > "$P/docs/GUIDE.md"
  run_rg --project "$P"
  all="$all"$'\n'"$RG_OUT"
  git -C "$P" checkout -q -- . && git -C "$P" commit -q --allow-empty -m again
  run_rg --project "$P"
  all="$all"$'\n'"$RG_OUT"

  rules="$(bash "$EXTRACT" "$REF_CHECK" '参照チェックの読み方')" || ok=1
  for key in "d1" "d2" "d3" "d4" "d5" "d6" "d7" "gone:" "d3_headings:" "refs_total=" "warning:" \
             "not-run" "not-judged"; do
    assert_output_contains "$rules" "\`$key\`" "the reading rules should name '$key' in backticks" || ok=1
  done
  for key in d1 d2 d3 d4 d5 d6 d7; do
    assert_output_contains "$rules" "| \`$key\` | " "the table of the reading rules should have a row for $key" || ok=1
  done
  for key in "gone:" "d3_headings:" "refs_total=" "warning:" "=not-run (" "fired=" "unread:" \
             "status=skipped" "status=incomplete" "changed=0" "[kaizen-ref-grep]" "[kaizen-search-knowledge]"; do
    assert_output_contains "$all" "$key" "the script should print '$key'" || ok=1
  done
  for key in "fired=" "unread:" "status=skipped" "status=incomplete" "changed=0" "[kaizen-ref-grep]"; do
    assert_file_contains "$UPDATE_DOCS" "\`$key" "update-docs should name '$key' in backticks" || ok=1
  done

  # The section the script sends its reader to exists under that name.
  assert_output_contains "$all" \
    "next=classify each hit before editing anything (how: .claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方)" || ok=1
  assert_file_contains "$REF_CHECK" "## 参照チェックの読み方" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 19: the step and the way to the rules ---
test_command_step() {
  local test_name="update-docs: the reference check is a step after the edits, and the commit checklist leads to the same rules"
  setup_test_env "$test_name"
  local ok=0 step4 rules item

  step4="$(bash "$EXTRACT" "$UPDATE_DOCS" 'Step 4: 承認後に更新実行')" || ok=1
  assert_output_contains "$step4" "**参照の確認（必須）**" || ok=1
  assert_output_contains "$step4" \
    'python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project . --memory ' || ok=1
  for item in '`--term <旧い記述の語>`' '`--pending`' '`--base <セッションを始めたときのコミット>`'; do
    assert_output_contains "$step4" "$item" "Step 4 should say when to pass $item" || ok=1
  done
  assert_output_contains "$step4" "今回書いた語を渡すと" "a new word is not a word of the old statement" || ok=1
  assert_output_contains "$step4" "その場で組まない" "no grep assembled on the spot" || ok=1
  assert_output_contains "$step4" "同じコマンドをもう一度実行する" || ok=1
  assert_file_contains "$REF_CHECK" "（「該当なし」と書かない）" "a check that could not run is not a clean result" || ok=1
  assert_output_contains "$step4" "参照チェック: fired=<方向 / none> — 張り替え N 件 / 据え置き N 件 / 確認待ち N 件" \
    "the final report carries one line for the check" || ok=1
  # The fixes are edits: the check comes before the last measurement.
  printf '%s\n' "$step4" | awk '/^\*\*参照の確認（必須）\*\*/ { a = NR } /^\*\*最後に、Step 1 の計測をもう一度実行する\*\*/ { b = NR } END { exit !(a && b && a < b) }' \
    || { echo "  FAIL: the reference check should come before the last measurement of Step 4"; ok=1; }

  rules="$(bash "$EXTRACT" "$REF_CHECK" '参照チェックの読み方')" || ok=1
  assert_output_contains "$rules" "**張り替えるか、据え置くか**" || ok=1
  assert_output_contains "$rules" "**いまの場所を案内する行は、張り替える**" || ok=1
  assert_output_contains "$rules" "**過去の記録は、据え置く**" || ok=1
  assert_output_contains "$rules" "ファイル単位の一括置換を使わない" || ok=1
  assert_output_contains "$rules" "**MISS の読み方**" || ok=1
  for item in "1. **道具が読めない書き方**" "2. **記述の誤り**" "3. **正しい不在の記録**"; do
    assert_output_contains "$rules" "$item" "the three readings of a MISS should include '$item'" || ok=1
  done
  assert_output_contains "$rules" "直すのは 2 つ目だけ" || ok=1
  assert_output_contains "$rules" "番号を直さず、関数名か見出し名での参照に書き換える" || ok=1
  assert_output_contains "$rules" "**提案に無かった箇所がヒットしたとき**" || ok=1
  # The re-read of a rewritten section is a step of Step 4; the rules keep a pointer to it.
  assert_output_contains "$rules" "**節を書き換えたら、節全体を読み返す**" || ok=1
  assert_output_contains "$rules" "Step 4 の「節を書き換えたら、節全体を読み返す（必須）」" || ok=1
  assert_output_contains "$step4" 'kaizen-extract-section.sh" <file> ' || ok=1

  # The rows that are not hits are named where the hits are explained, so that nobody classifies them.
  assert_output_contains "$rules" "\`rewritten:\`・\`other_changed:\`・\`untracked:\` は、方向ではなく、読む先の一覧である" || ok=1

  # The commit checklist runs the same script and points at the same section.
  assert_file_contains "$COMMITTING" 'python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project .' || ok=1
  assert_file_contains "$COMMITTING" '`.claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方`' || ok=1
  # A commit asked for directly does not go through Step 4: the checklist carries the re-read itself.
  item="$(bash "$EXTRACT" "$COMMITTING" 'コミット前チェックリスト')" || ok=1
  assert_output_contains "$item" "**\`rewritten:\` と \`other_changed:\` の行を読む**（ヒットではないので、\`fired=none\` の回にも出る）" || ok=1
  # The line is written by a commit that rewrote no section, too: the reader of the checklist does not open Step 4 (#143).
  assert_output_contains "$item" "**書き換えた節が 0 件の回も書く**" || ok=1
  assert_output_contains "$item" "\`.claude/skills/kaizen-update-docs/SKILL.md § Step 4: 承認後に更新実行\` の「節を書き換えたら、節全体を読み返す（必須）」" || ok=1
  assert_output_contains "$item" "コミットの報告に、そこにある \`読み返した節:\` の 1 行を書く" || ok=1
  assert_file_contains "$COMMITTING" "走査するのは Markdown だけである" \
    "the manual grep stays for what the script does not search" || ok=1

  # Both languages of the guidelines template name the script.
  for item in en ja; do
    assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/$item/knowledge/meta/DOCUMENTATION_GUIDELINES.md" \
      'python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project .' || ok=1
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 20: the sections this change rewrote ---
# The report of /kaizen-update-docs names the sections that were read back. The
# list used to come from memory: a report said "none left out" while two
# rewritten sections had only been seen in the diff. The script counts them, and
# the report is held against that count. Each case below plants one edit.
make_sections_repo() {
  P="$TEST_HOME/sec"
  rm -rf "$P"
  mkdir -p "$P/docs" "$P/lib" "$P/tests"
  printf '%s\n' '---' 'status: a' '---' '' '# S' '' 'Intro.' '' '## One' '' 'a1' 'a2' '' '## Two' '' 'b1' 'b2' '' \
    '## Three' '' 'c1' '' '```text' '# not a heading' '```' '' 'c2 日本語' '' '## Same' '' 'd1' '' '## Same' '' 'd2' > "$P/docs/S.md"
  printf '%s\n' '# Lib' '' '## Use' '' 'u1' 'u2' > "$P/lib/README.md"
  printf '%s\n' 'echo 1' 'echo 2' > "$P/tests/t.sh"
  printf '%s\n' 'echo gone' > "$P/tests/gone.sh"
  printf '%s\n' '*.log' > "$P/.gitignore"
  git -C "$P" init -q
  git -C "$P" add -A
  git -C "$P" commit -q -m base
}

# rewritten_is <label> <expected rows, newline separated, without the numbers> — compares the whole list
rewritten_is() {
  local got
  got="$(printf '%s\n' "$RG_OUT" | sed -n 's/^rewritten: \(.*\) (line .*$/\1/p')"
  if [ "$got" = "$2" ]; then return 0; fi
  echo "  FAIL: $1 — rewritten sections:"
  printf '%s\n' "$got" | sed 's/^/    got  | /'
  printf '%s\n' "$2" | sed 's/^/    want | /'
  return 1
}

test_rewritten() {
  local test_name="ref-grep rewritten: the sections that lost or replaced a line, each with its size — not the ones that only gained lines"
  setup_test_env "$test_name"
  local ok=0 n i
  make_sections_repo

  run_rg --project "$P"
  has "rewritten=0 section(s)" || ok=1
  has "other_changed=0 file(s)" || ok=1

  # One line replaced. The row is not a hit: the run stays clean.
  swap_line "$P/docs/S.md" "a1" "A1" || ok=1
  run_rg --project "$P"
  rc_is 0 || ok=1
  rewritten_is "a replaced line" "docs/S.md § One" || ok=1
  n="$(bash "$EXTRACT" "$P/docs/S.md" One 2>/dev/null | wc -c | tr -d ' ')"
  has "rewritten=1 section(s), $n B (0 more section(s) only gained lines)" "the size is what the extraction prints" || ok=1
  has "rewritten: docs/S.md § One (line 9, -1 +1, $n B)" || ok=1
  has "fired=none" "a rewritten section is work to do, not a finding" || ok=1
  has "status=clean" || ok=1

  # Committed: only --base sees it.
  git -C "$P" commit -q -am edit
  run_rg --project "$P"
  has "rewritten=0 section(s)" || ok=1
  run_rg --project "$P" --base HEAD~1
  rewritten_is "a committed edit with --base" "docs/S.md § One" || ok=1

  # The last line of a section is deleted: the section above the gap, not the one below it.
  make_sections_repo
  drop_line "$P/docs/S.md" "a2" || ok=1
  run_rg --project "$P"
  rewritten_is "the last line of a section deleted" "docs/S.md § One" || ok=1
  has "(line 9, -1 +0, " || ok=1

  # The first line of a section is deleted.
  make_sections_repo
  drop_line "$P/docs/S.md" "b1" || ok=1
  run_rg --project "$P"
  rewritten_is "the first line of a section deleted" "docs/S.md § Two" || ok=1

  # Sections without a blank line between them: both deletions leave the same gap in the new file.
  for i in x2 y1; do
    make_sections_repo
    printf '%s\n' '## X' 'x1' 'x2' '## Y' 'y1' 'y2' > "$P/docs/T.md"
    git -C "$P" add -A && git -C "$P" commit -q -m tight
    drop_line "$P/docs/T.md" "$i" || ok=1
    run_rg --project "$P"
    n="docs/T.md § X"
    [ "$i" = x2 ] || n="docs/T.md § Y"
    rewritten_is "no blank line between the sections, $i deleted" "$n" || ok=1
  done

  # A line is deleted, and a section is added right after the line that stayed: the new one lost nothing.
  make_sections_repo
  printf '%s\n' '## X' 'x1' 'x2' '## Y' 'y1' 'y2' > "$P/docs/T.md"
  git -C "$P" add -A && git -C "$P" commit -q -m tight
  printf '%s\n' '## X' 'x2' '## New' 'n1' '## Y' 'y1' 'y2' > "$P/docs/T.md"
  run_rg --project "$P"
  rewritten_is "a deletion and a new section side by side" "docs/T.md § X" || ok=1
  has "(1 more section(s) only gained lines)" || ok=1

  # A heading is deleted and its text stays: the text belongs to the section above now.
  make_sections_repo
  drop_line "$P/docs/S.md" "## Two" || ok=1
  run_rg --project "$P"
  rewritten_is "a heading deleted, its text left" "docs/S.md § One" || ok=1

  # A heading is renamed.
  make_sections_repo
  swap_line "$P/docs/S.md" "## Two" "## Second" || ok=1
  run_rg --project "$P"
  rewritten_is "a heading renamed" "docs/S.md § Second" || ok=1

  # A whole section is deleted: nothing of it is left to read.
  make_sections_repo
  awk '/^## Two$/ { skip = 1 } /^## Three$/ { skip = 0 } !skip' "$P/docs/S.md" > "$P/x" && mv "$P/x" "$P/docs/S.md"
  run_rg --project "$P"
  has "rewritten=0 section(s), 0 B (0 more section(s) only gained lines)" || ok=1
  has 'gone: heading "Two"' "the deletion itself is direction 1's" || ok=1

  # The tail of one section and the head of the next are replaced in one hunk: both.
  make_sections_repo
  awk '$0 == "a2" { print "A2"; next } $0 == "## Two" { print "## Zwei"; next } $0 == "b1" { print "B1"; next } { print }' \
    "$P/docs/S.md" > "$P/x" && mv "$P/x" "$P/docs/S.md"
  run_rg --project "$P"
  rewritten_is "two neighbours" "docs/S.md § One"$'\n'"docs/S.md § Zwei" || ok=1

  # The last line of a section makes room for a new section: the section that lost the line is
  # listed; the new one is in the diff whole.
  make_sections_repo
  awk '$0 == "a2" { print "## New"; print ""; print "n1"; next } { print }' "$P/docs/S.md" > "$P/x" && mv "$P/x" "$P/docs/S.md"
  run_rg --project "$P"
  rewritten_is "a line replaced by a new section" "docs/S.md § One" || ok=1
  has "(1 more section(s) only gained lines)" || ok=1

  # Lines added, a section added, a blank line removed: no section to read back.
  make_sections_repo
  awk '$0 == "c1" { print; print "c1b"; next } $0 == "## Three" { print "## New"; print ""; print "n1"; print "" } { print }' \
    "$P/docs/S.md" > "$P/x" && mv "$P/x" "$P/docs/S.md"
  awk 'NR == 10 { next } { print }' "$P/docs/S.md" > "$P/x" && mv "$P/x" "$P/docs/S.md"
  run_rg --project "$P"
  has "rewritten=0 section(s), 0 B (2 more section(s) only gained lines)" || ok=1

  # Before the first heading, inside a code fence, and under a heading the file uses twice.
  make_sections_repo
  swap_line "$P/docs/S.md" "status: a" "status: b" || ok=1
  swap_line "$P/docs/S.md" "# not a heading" "# still not a heading" || ok=1
  swap_line "$P/docs/S.md" "d2" "D2" || ok=1
  run_rg --project "$P"
  rewritten_is "preamble, fence, repeated heading" \
    "docs/S.md (before the first heading)"$'\n'"docs/S.md § Three"$'\n'"docs/S.md § Same" || ok=1
  has "(line 33, -1 +1, 4 B; 2 headings with this text: Read the file)" \
    "the extraction refuses a heading that is not unique" || ok=1
  has "(before the first heading) (line 1, -1 +1, " || ok=1

  # Any tracked Markdown file, not only docs/ — and a file that was renamed and edited.
  make_sections_repo
  swap_line "$P/lib/README.md" "u1" "U1" || ok=1
  git -C "$P" mv docs/S.md docs/T.md
  swap_line "$P/docs/T.md" "c1" "C1" || ok=1
  run_rg --project "$P"
  rewritten_is "outside docs/, and a renamed file" "docs/T.md § Three"$'\n'"lib/README.md § Use" || ok=1
  run_rg --project "$P" --exclude lib
  rewritten_is "--exclude" "docs/T.md § Three" || ok=1

  # A knowledge directory reached through the symlink of a project.
  make_sections_repo
  ln -s "$P" "$TEST_HOME/link"
  swap_line "$P/lib/README.md" "u2" "U2" || ok=1
  run_rg --project "$TEST_HOME/link"
  rewritten_is "through a symlink" "lib/README.md § Use" || ok=1

  # A git setting that joins hunks does not widen the list.
  make_sections_repo
  git -C "$P" config diff.interHunkContext 50
  swap_line "$P/docs/S.md" "a1" "A1" || ok=1
  swap_line "$P/docs/S.md" "c1" "C1" || ok=1
  run_rg --project "$P"
  rewritten_is "diff.interHunkContext" "docs/S.md § One"$'\n'"docs/S.md § Three" || ok=1
  has "§ One (line 9, -1 +1, " "the counts are this section's" || ok=1

  # A file whose diff is switched off in .gitattributes is not "nothing rewritten".
  make_sections_repo
  echo '*.md -diff' > "$P/.gitattributes"
  swap_line "$P/docs/S.md" "a1" "A1" || ok=1
  run_rg --project "$P"
  rewritten_is "-diff in .gitattributes" "docs/S.md § One" || ok=1

  # Every row is something to read: --max does not cut the list.
  make_sections_repo
  : > "$P/docs/L.md"
  for i in 1 2 3 4 5 6; do printf '## H%s\n\nold%s\n\n' "$i" "$i" >> "$P/docs/L.md"; done
  git -C "$P" add -A && git -C "$P" commit -q -m long
  sed 's/^old/new/' "$P/docs/L.md" > "$P/x" && mv "$P/x" "$P/docs/L.md"
  run_rg --project "$P" --max 2
  has "rewritten=6 section(s)" || ok=1
  rewritten_is "--max 2" "$(for i in 1 2 3 4 5 6; do echo "docs/L.md § H$i"; done)" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 21: the changed files that have no section to read back, and the untracked ones ---
# One word replaced everywhere: the script makes the replacement again in the old
# text. What it takes off the list has no other change; everything else stays on it.
test_replaced() {
  local test_name="ref-grep --replaced: sections changed by the replacement alone are counted, the others stay listed"
  setup_test_env "$test_name"
  local ok=0
  make_sections_repo
  printf '%s\n' '# T' '' '## A' '' 'old one' '' '## B' '' 'old two' 'old three' '' '## C' '' 'old four, and more' '' \
    '## D' '' 'old five' '' '## E' '' 'e1' 'e2' '' '## old F' '' 'f1' > "$P/docs/T.md"
  printf '%s\n' '# V' '' 'old six' > "$P/docs/V.md"
  git -C "$P" add -A && git -C "$P" commit -q -m words
  sed 's/old/new/g' "$P/docs/T.md" > "$P/x" && mv "$P/x" "$P/docs/T.md"
  sed 's/old/new/g' "$P/docs/V.md" > "$P/x" && mv "$P/x" "$P/docs/V.md"

  # Without the option every section is listed.
  run_rg --project "$P"
  has "rewritten=6 section(s)" || ok=1
  hasnt "uniform=" || ok=1

  # The replacement and nothing else: the count stays, no row is left.
  run_rg --project "$P" --replaced old new
  has "rewritten=6 section(s)" "the count still holds them" || ok=1
  rewritten_is "nothing but the replacement" "" || ok=1
  has 'replaced: "old" -> "new" (7 in the old text, 0 in the new)' || ok=1
  has "uniform=6 section(s)" || ok=1
  has "uniform: docs/T.md (5 section(s))" || ok=1
  has "uniform: docs/V.md (1 section(s))" || ok=1

  # One occurrence put back (B), one more word changed on a replaced line (C), a
  # line deleted (E): listed. A line that was only added (D) is in the diff.
  swap_line "$P/docs/T.md" "new three" "old three" || ok=1
  swap_line "$P/docs/T.md" "new four, and more" "new four, and less" || ok=1
  drop_line "$P/docs/T.md" "e2" || ok=1
  awk '{ print } $0 == "new five" { print "added" }' "$P/docs/T.md" > "$P/x" && mv "$P/x" "$P/docs/T.md"
  run_rg --project "$P" --replaced old new
  rewritten_is "what the replacement does not explain" "docs/T.md § B"$'\n'"docs/T.md § C"$'\n'"docs/T.md § E" || ok=1
  has "rewritten=7 section(s)" || ok=1
  has "uniform=4 section(s)" || ok=1
  has "1 in the new)" "the occurrence that was left is counted" || ok=1

  # A fixed string, not a pattern; a word that was never there takes nothing off the list.
  run_rg --project "$P" --replaced 'o.d' new
  has "uniform=0 section(s)" || ok=1
  has 'warning: "o.d" is not in the old text of a changed *.md file' || ok=1
  has "rewritten: docs/V.md" || ok=1

  # Two replacements, in the order given.
  make_sections_repo
  swap_line "$P/docs/S.md" "a1" "z1" || ok=1
  swap_line "$P/docs/S.md" "b1" "y1" || ok=1
  run_rg --project "$P" --replaced a1 z1
  rewritten_is "the second word was not named" "docs/S.md § Two" || ok=1
  run_rg --project "$P" --replaced a1 z1 --replaced b1 y1
  has "uniform=2 section(s)" || ok=1

  # Arguments.
  run_rg --project "$P" --replaced a1
  rc_is 3 || ok=1
  assert_output_contains "$RG_ERR" "--replaced needs two values: <old> <new>" || ok=1
  run_rg --project "$P" --replaced a1 a1
  rc_is 3 || ok=1
  run_rg --project "$P" --replaced ' ' x
  rc_is 3 || ok=1
  assert_output_contains "$RG_ERR" "--replaced needs a non-empty <old> that differs from <new>" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_other_changed() {
  local test_name="ref-grep other_changed / untracked: code and new files are listed for reading; what git does not track is counted apart"
  setup_test_env "$test_name"
  local ok=0 rows i
  make_sections_repo

  swap_line "$P/tests/t.sh" "echo 1" "echo one" || ok=1
  echo 'echo 3' >> "$P/tests/t.sh"
  rm "$P/tests/gone.sh"
  printf 'echo new\n' > "$P/tests/new.sh"
  printf 'x\n' > "$P/skip.log"
  printf '# N\n\ntext\n' > "$P/docs/N.md"
  printf '# Added\n\ntext\n' > "$P/lib/ADDED.md"
  git -C "$P" add lib/ADDED.md
  printf 'a\0b' > "$P/lib/b.bin"
  git -C "$P" add lib/b.bin
  swap_line "$P/docs/S.md" "a1" "A1" || ok=1
  run_rg --project "$P"
  rc_is 0 || ok=1
  rows="$(printf '%s\n' "$RG_OUT" | grep '^other_changed: ' || true)"
  has "other_changed=3 file(s)" || ok=1
  assert_output_contains "$rows" "other_changed: tests/t.sh (-1 +2)" || ok=1
  assert_output_contains "$rows" "other_changed: lib/ADDED.md (new, -0 +3)" || ok=1
  assert_output_contains "$rows" "other_changed: lib/b.bin (new, binary)" || ok=1
  assert_output_not_contains "$rows" "tests/new.sh" || ok=1
  assert_output_not_contains "$rows" "docs/N.md" || ok=1
  has "untracked=2 file(s) (git diff does not show them: Read the ones this session wrote)" || ok=1
  has "untracked: tests/new.sh" || ok=1
  has "untracked: docs/N.md" || ok=1
  assert_output_not_contains "$rows" "gone.sh" "nothing is left to read of a deleted file" || ok=1
  hasnt "skip.log" "an ignored file is not part of the change" || ok=1
  assert_output_not_contains "$rows" "docs/S.md" "a file with rewritten sections is in the other list" || ok=1

  # What git tracks is never folded; a directory full of untracked files is, with the number left out.
  make_sections_repo
  swap_line "$P/tests/t.sh" "echo 1" "echo one" || ok=1
  for i in 1 2 3 4; do echo "$i" > "$P/lib/data$i.csv"; done
  echo 'echo more' >> "$P/tests/gone.sh"
  run_rg --project "$P" --max 1
  has "other_changed=2 file(s)" "files that were lying around do not enter the count the report is held against" || ok=1
  has "other_changed: tests/gone.sh (-0 +1)" || ok=1
  has "other_changed: tests/t.sh (-1 +1)" || ok=1
  has "untracked=4 file(s)" || ok=1
  has "untracked_more=3 (raise --max to list them)" || ok=1
  [ "$(printf '%s\n' "$RG_OUT" | grep -c '^untracked: ')" = "1" ] || { echo "  FAIL: --max 1 should list one untracked file"; ok=1; }

  # A project as /kaizen-init-project leaves it: links to knowledge/ and to the distributed files.
  make_sections_repo
  mkdir -p "$P/.claude/commands" "$TEST_HOME/elsewhere"
  ln -s "$TEST_HOME/elsewhere" "$P/knowledge"
  ln -s "$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-suggest-next.md" "$P/.claude/commands/kaizen-suggest-next.md"
  ln -s "$UPDATE_DOCS" "$P/docs/LINK.md"
  run_rg --project "$P"
  has "other_changed=0 file(s)" || ok=1
  has "untracked=0 file(s)" "a symlink is not a file this session wrote" || ok=1

  # A renamed file keeps its counts, under the new name.
  make_sections_repo
  seq 1 20 > "$P/tests/long.sh"
  git -C "$P" add -A && git -C "$P" commit -q -m long
  git -C "$P" mv tests/long.sh tests/renamed.sh
  echo 21 >> "$P/tests/renamed.sh"
  run_rg --project "$P"
  has "other_changed=1 file(s)" || ok=1
  has "other_changed: tests/renamed.sh (-0 +1)" || ok=1

  # No commit yet: every file is new.
  rm -rf "$P/.git"
  git -C "$P" init -q
  git -C "$P" add docs tests
  run_rg --project "$P"
  has "rewritten=0 section(s)" || ok=1
  has "other_changed: docs/S.md (new)" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run ---
test_clean
test_d1_heading
test_d1_label
test_d1_file
test_d1_symbol
test_d2
test_d3
test_d4_d7_refs
test_d5_term
test_d6_pending
test_d7_line_refs
test_not_judged
test_usage
test_incomplete
test_exclude_and_max
test_paths
test_borrows_not_copies
test_command_names_real_lines
test_command_step
test_rewritten
test_replaced
test_other_changed

print_results
