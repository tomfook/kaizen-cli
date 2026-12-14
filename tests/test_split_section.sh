#!/bin/bash
# Tests for framework/bin/kaizen-split-section.py
# Usage: bash tests/test_split_section.sh
#
# Runs in isolated temp directories — does not affect the real environment.
# python3 is an optional dependency of the framework: without it the tests
# are skipped (the callers of the script give the manual steps instead).
#
# What a split by hand gets wrong without an error, and what is pinned here:
# text left behind or copied twice (the round trip), a `#` line in a code
# fence read as the end of a section, the old place left empty (the stub),
# INDEX rows still pointing at the parent, and a path written through the
# knowledge/ symlink not recognized as the same file.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

SPLIT="$KAIZEN_CLI_DIR/framework/bin/kaizen-split-section.py"
CHECK_REFS="$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py"
KAIZEN_CHECK="$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh"

if ! command -v python3 >/dev/null 2>&1; then
  echo "=== kaizen-split-section.py tests ==="
  echo "(skipped: python3 not available)"
  print_results
  exit 0
fi

# --- Helpers ---

# run_split <args...> — sets SP_OUT (stdout + stderr) and SP_RC
run_split() {
  SP_RC=0
  SP_OUT=$(python3 "$SPLIT" "$@" 2>&1) || SP_RC=$?
}

assert_rc() {
  if [ "$SP_RC" -ne "$1" ]; then
    echo "  FAIL: exit code should be $1, got $SP_RC${2:+ ($2)}"
    echo "$SP_OUT" | sed 's/^/    | /'
    return 1
  fi
}

has() { assert_output_contains "$SP_OUT" "$1" "${2:-output should contain '$1'}"; }
hasnt() { assert_output_not_contains "$SP_OUT" "$1" "${2:-output should not contain '$1'}"; }

# same_file <label> <file> <expected file>
same_file() {
  if cmp -s "$2" "$3"; then return 0; fi
  echo "  FAIL: $1"
  diff "$3" "$2" | sed 's/^/    | /' | head -30
  return 1
}

# tree_sum <dir> — one checksum over the names and bytes of a tree
tree_sum() {
  (cd "$1" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do echo "$f"; cksum < "$f"; done) | cksum
}

# A knowledge directory: a parent with H2 sections separated by rules, a
# section with a fenced `#` line and a subheading, and a footer line.
setup_knowledge() {
  setup_test_env "$1"
  K="$TEST_HOME/kn"
  mkdir -p "$K/meta" "$K/shell"
  cat > "$K/meta/GUIDE.md" <<'EOF'
# Guide

intro

---

## Setup

setup text, see § Shell tips for more

---

## Shell tips

use `set -e`. See `GUIDE.md § Setup` and [setup](#setup).

### Quoting `$x`

```bash
# not a heading
## not a heading either
echo "$x"
```

See `GUIDE.md § Shell tips`.

---

## Other

other text

---

**Last updated**: 2026-01-01
EOF
  cat > "$K/meta/INDEX.md" <<'EOF'
# Index

| task | ref |
|------|-----|
| write a shell script (pipefail, `set -e`) | [GUIDE.md § Shell tips](./GUIDE.md) |
| quote a variable | [GUIDE.md § quote](./GUIDE.md#quoting-x) |
| set up | [GUIDE.md § Setup](./GUIDE.md#setup) |
| by code span | `GUIDE.md § Shell tips` and `meta/GUIDE.md § Quoting $x` |
| the whole file | [GUIDE.md](./GUIDE.md) |
| a label that is no heading | [GUIDE.md § nothing like it](./GUIDE.md) |

```markdown
| an example row | [GUIDE.md § Shell tips](./GUIDE.md) |
```
EOF
  printf '# Notes\n\n- `GUIDE.md § Shell tips`\n- [q](../meta/GUIDE.md#quoting-x)\n' > "$K/shell/NOTES.md"
}

# --- Test 1: the default is a dry run ---

test_dry_run_writes_nothing() {
  local test_name="split-section: without --apply nothing is written, and the plan is printed"
  setup_knowledge "$test_name"
  local ok=0 before

  before=$(tree_sum "$K")
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/SHELL.md" --title Shell \
    --heading 'Shell tips' --index "$K/meta/INDEX.md" --date 2026-12-14
  assert_rc 0 || ok=1
  [ "$(printf '%s\n' "$SP_OUT" | sed -n 2p)" = "status=dry-run" ] || { echo "  FAIL: second line should be status=dry-run"; ok=1; }
  has 'moved: "Shell tips" L13-25 (13 lines, H2 -> H2)' || ok=1
  has "verify=round trip ok (plan)" || ok=1
  has "note=dry run: nothing was written. Add --apply to write." || ok=1
  hasnt "written:" || ok=1
  [ "$(tree_sum "$K")" = "$before" ] || { echo "  FAIL: a dry run changed the tree"; ok=1; }
  assert_file_not_exists "$K/meta/SHELL.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: the text moves verbatim; a stub stays; the footer stays last ---

test_apply_verbatim_with_stub() {
  local test_name="split-section --apply: verbatim move, fenced # lines stay inside, heading stub in place"
  setup_knowledge "$test_name"
  local ok=0

  cp "$K/meta/GUIDE.md" "$TEST_HOME/orig.md"
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/SHELL.md" --title Shell \
    --heading 'Shell tips' --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "status=applied" || ok=1
  has "written: $K/meta/SHELL.md, $K/meta/GUIDE.md" || ok=1
  has "verify=round trip ok (files read back)" || ok=1

  # The new file: title, blank line, then lines 13-25 of the original, byte for byte.
  { printf '# Shell\n\n'; sed -n '13,25p' "$TEST_HOME/orig.md"; } > "$TEST_HOME/want_dst.md"
  same_file "the new file is the title plus the moved lines" "$K/meta/SHELL.md" "$TEST_HOME/want_dst.md" || ok=1

  # The parent: everything else, with the heading and one pointer line.
  {
    sed -n '1,13p' "$TEST_HOME/orig.md"
    printf '\n→ [SHELL.md § Shell tips](./SHELL.md#shell-tips) (2026-12-14)\n'
    sed -n '26,$p' "$TEST_HOME/orig.md"
  } > "$TEST_HOME/want_src.md"
  same_file "the parent keeps every other line and gets the stub" "$K/meta/GUIDE.md" "$TEST_HOME/want_src.md" || ok=1
  [ "$(tail -1 "$K/meta/GUIDE.md")" = "**Last updated**: 2026-01-01" ] || { echo "  FAIL: the footer line is no longer last"; ok=1; }

  # A second run on the stub is refused.
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/SHELL2.md" --title Shell2 --heading 'Shell tips' --apply
  assert_rc 3 || ok=1
  has "section is already a heading stub" || ok=1
  assert_file_not_exists "$K/meta/SHELL2.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: several headings, level shift, order of the parent ---

test_levels_and_order() {
  local test_name="split-section: several headings keep the parent's order; the shallowest becomes H2, nothing else changes"
  setup_test_env "$test_name"
  local ok=0 d="$TEST_HOME/kn"
  mkdir -p "$d"
  cat > "$d/BIG.md" <<'EOF'
# Big

## Group

### First

first text

#### Detail of first

detail

### Second

second text

### Third

third text
EOF
  cp "$d/BIG.md" "$TEST_HOME/orig.md"
  # Given in reverse order: the new file follows the parent, not the command line.
  run_split --src "$d/BIG.md" --dst "$d/PART.md" --title Part --heading 'Third' --heading 'First' --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has 'moved: "First" L5-11 (7 lines, H3 -> H2)' || ok=1
  has 'moved: "Third" L17-19 (3 lines, H3 -> H2)' || ok=1
  cat > "$TEST_HOME/want_dst.md" <<'EOF'
# Part

## First

first text

### Detail of first

detail

## Third

third text
EOF
  same_file "H3 -> H2, H4 -> H3, one blank line between the blocks" "$d/PART.md" "$TEST_HOME/want_dst.md" || ok=1
  cat > "$TEST_HOME/want_src.md" <<'EOF'
# Big

## Group

### First

→ [PART.md § First](./PART.md#first) (2026-12-14)

### Second

second text

### Third

→ [PART.md § Third](./PART.md#third) (2026-12-14)
EOF
  same_file "the parent keeps its levels" "$d/BIG.md" "$TEST_HOME/want_src.md" || ok=1

  # An independent reading of "verbatim": every line of the original that is
  # not blank is in exactly one of the two files (headings compared without #).
  # Patterns carry their opening parenthesis: inside $( ), bash 3.2 (macOS)
  # reads a bare `pattern)` as the end of the substitution.
  local missing
  missing=$(grep -v '^[[:space:]]*$' "$TEST_HOME/orig.md" | sed 's/^#* //' | while IFS= read -r line; do
    n=$(cat "$d/BIG.md" "$d/PART.md" | sed 's/^#* //' | grep -cxF -- "$line" || true)
    case "$line" in
      (First|Third) [ "$n" -eq 2 ] || echo "$line=$n" ;;   # heading: stub + new file
      (*) [ "$n" -eq 1 ] || echo "$line=$n" ;;
    esac
  done)
  [ -z "$missing" ] || { echo "  FAIL: lines lost or doubled: $missing"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: --stub-section collects the stubs at the end ---

test_stub_section() {
  local test_name="split-section --stub-section: stubs under one H2 before the footer; a second split adds to it"
  setup_knowledge "$test_name"
  local ok=0

  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/SHELL.md" --title Shell \
    --heading 'Shell tips' --stub-section 'Moved sections' --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has 'stubs: under "## Moved sections" at the end of the parent (created)' || ok=1
  cat > "$TEST_HOME/want_src.md" <<'EOF'
# Guide

intro

---

## Setup

setup text, see § Shell tips for more

---

## Other

other text

---

## Moved sections

### Shell tips

→ [SHELL.md § Shell tips](./SHELL.md#shell-tips) (2026-12-14)

---

**Last updated**: 2026-01-01
EOF
  same_file "the block is gone, its stub stands under the H2 before the footer" "$K/meta/GUIDE.md" "$TEST_HOME/want_src.md" || ok=1

  # The new file is titled like its section: the section's anchor is the second one.
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/SETUP.md" --title 'Setup' \
    --heading 'Setup' --stub-section 'Moved sections' --index "$K/meta/INDEX.md" --date 2026-12-15 --apply
  assert_rc 0 || ok=1
  has 'stubs: under "## Moved sections" at the end of the parent (added to)' || ok=1
  [ "$(grep -c '^## Moved sections$' "$K/meta/GUIDE.md")" -eq 1 ] || { echo "  FAIL: the H2 was created twice"; ok=1; }
  assert_file_contains "$K/meta/GUIDE.md" "→ [SETUP.md § Setup](./SETUP.md#setup-1) (2026-12-15)" || ok=1
  assert_file_contains "$K/meta/INDEX.md" "| set up | [SETUP.md § Setup](./SETUP.md#setup-1) |" "the INDEX row gets the same anchor" || ok=1
  has "  Setup  #setup-1" || ok=1
  [ "$(tail -1 "$K/meta/GUIDE.md")" = "**Last updated**: 2026-01-01" ] || { echo "  FAIL: the footer line is no longer last"; ok=1; }

  # Both stubs are stubs for the reference checker (one pointer line each).
  local out
  out=$(python3 "$CHECK_REFS" --corpus "$K" 2>&1)
  assert_output_contains "$out" '`GUIDE.md § Shell tips` (stub: → [SHELL.md § Shell tips]' "a reference to the collected stub is listed" || ok=1

  # The named H2 must be the last one: otherwise the stubs land in another section.
  printf '\n## After\n\ntext\n' >> "$K/meta/SHELL.md"
  printf '# P\n\n## Moved sections\n\n## Tail\n\n### Deep\n\nbody\n' > "$K/meta/P.md"
  run_split --src "$K/meta/P.md" --dst "$K/meta/Q.md" --title Q --heading 'Deep' --stub-section 'Moved sections' --apply
  assert_rc 3 || ok=1
  has 'is not the last H2' || ok=1
  assert_file_not_exists "$K/meta/Q.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: --index repoints what points at a moved heading, and only that ---

test_index_repoint() {
  local test_name="split-section --index: rows that point at a moved heading are repointed; labels, other cells and fences stay"
  setup_knowledge "$test_name"
  local ok=0

  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/SHELL.md" --title Shell \
    --heading 'Shell tips' --index "$K/meta/INDEX.md" --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "index: $K/meta/INDEX.md rows=3 (segments 4)" || ok=1
  has '  unmatched L10: [GUIDE.md § nothing like it](./GUIDE.md)' || ok=1
  cat > "$TEST_HOME/want_index.md" <<'EOF'
# Index

| task | ref |
|------|-----|
| write a shell script (pipefail, `set -e`) | [SHELL.md § Shell tips](./SHELL.md) |
| quote a variable | [SHELL.md § quote](./SHELL.md#quoting-x) |
| set up | [GUIDE.md § Setup](./GUIDE.md#setup) |
| by code span | `SHELL.md § Shell tips` and `meta/SHELL.md § Quoting $x` |
| the whole file | [GUIDE.md](./GUIDE.md) |
| a label that is no heading | [GUIDE.md § nothing like it](./GUIDE.md) |

```markdown
| an example row | [GUIDE.md § Shell tips](./GUIDE.md) |
```
EOF
  same_file "only the path and the anchor of the rows that moved changed" "$K/meta/INDEX.md" "$TEST_HOME/want_index.md" || ok=1

  # What the checker says afterwards: the INDEX is clean; a file that was not
  # given still lands on the stub and is listed (it would never be a MISS).
  local out
  out=$(python3 "$CHECK_REFS" --corpus "$K" 2>&1)
  assert_output_not_contains "$out" "meta/INDEX.md" "no row of the INDEX is broken or lands on the stub" || ok=1
  assert_output_contains "$out" '- shell/NOTES.md: `GUIDE.md § Shell tips` (stub: →' "a file not given as --index is listed" || ok=1
  # A subheading gets no stub: the split says so, and the checker reports the
  # reference as broken (it is not silent).
  has 'unstubbed=1 (subheadings get no stub' || ok=1
  has '  "Quoting `$x`"' || ok=1
  assert_output_contains "$out" '- shell/NOTES.md: `../meta/GUIDE.md#quoting-x` (no matching heading)' || ok=1
  out=$(KAIZEN_KNOWLEDGE_DIR="$K" bash "$KAIZEN_CHECK" --links-only 2>&1) || true
  assert_output_contains "$out" "Resolved to a heading stub" "the mechanical check carries the list" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: a path through a symlink is the same file ---

test_symlinked_knowledge() {
  local test_name="split-section: --src through a symlinked directory and --index by its real path are the same tree"
  setup_knowledge "$test_name"
  local ok=0 P="$TEST_HOME/project"

  mkdir -p "$P"
  ln -s "$K" "$P/knowledge"
  run_split --src "$P/knowledge/meta/GUIDE.md" --dst "$P/knowledge/meta/SHELL.md" --title Shell \
    --heading 'Shell tips' --index "$K/meta/INDEX.md" --index "$P/knowledge/shell/NOTES.md" --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "index: $K/meta/INDEX.md rows=3 (segments 4)" "rows are found although the two paths are written differently" || ok=1
  has "index: $P/knowledge/shell/NOTES.md rows=2 (segments 2)" || ok=1
  assert_file_contains "$K/shell/NOTES.md" '- `SHELL.md § Shell tips`' "a reference by file name alone keeps that form" || ok=1
  assert_file_contains "$K/shell/NOTES.md" '- [q](../meta/SHELL.md#quoting-x)' "a relative link stays relative to its own file" || ok=1
  [ -L "$P/knowledge" ] || { echo "  FAIL: the symlink was replaced"; ok=1; }
  assert_file_exists "$K/meta/SHELL.md" || ok=1
  local out
  # Nothing is broken, and no file that was given lands on the stub. What is
  # left is the line inside the moved text that names the parent for itself:
  # the split lists it as crossing and does not rewrite moved text.
  out=$(python3 "$CHECK_REFS" --corpus "$K" 2>&1)
  [ "$(printf '%s\n' "$out" | head -1)" = "none" ] || { echo "  FAIL: nothing should be broken"; echo "$out" | sed 's/^/    | /'; ok=1; }
  assert_output_not_contains "$out" "INDEX.md" || ok=1
  assert_output_not_contains "$out" "NOTES.md" || ok=1
  assert_output_contains "$out" '- meta/SHELL.md: `GUIDE.md § Shell tips` (stub: →' || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: references that change direction are listed, not rewritten ---

test_crossing_warnings() {
  local test_name="split-section: crossing references are warnings (self-reference, bare §, #anchor, relative link in another directory)"
  setup_knowledge "$test_name"
  local ok=0

  # put a relative link into the section that moves
  python3 - "$K/meta/GUIDE.md" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace('See `GUIDE.md § Shell tips`.\n', 'See `GUIDE.md § Shell tips`.\n\nA [link](./INDEX.md) inside.\n')
open(p, 'w', encoding='utf-8').write(s)
PY
  run_split --src "$K/meta/GUIDE.md" --dst "$K/shell/SHELL.md" --title Shell --heading 'Shell tips' --date 2026-12-14
  assert_rc 0 "warnings do not change the exit code" || ok=1
  has "crossing=4" || ok=1
  has 'new file L5: "Setup" stayed in the parent — write the parent'"'"'s path: (#setup)' || ok=1
  has 'new file L15: names the parent for a section that moved with it — point it at this file: `GUIDE.md § Shell tips`' || ok=1
  has 'new file L17: relative link is now resolved from another directory: [link](./INDEX.md)' || ok=1
  has 'parent L9: "Shell tips" moved — write the new file'"'"'s path: § Shell tips for more' || ok=1
  has "dst=$K/shell/SHELL.md" || ok=1
  # the stub of a file in another directory points there
  run_split --src "$K/meta/GUIDE.md" --dst "$K/shell/SHELL.md" --title Shell --heading 'Shell tips' --date 2026-12-14 --apply
  assert_file_contains "$K/meta/GUIDE.md" "→ [../shell/SHELL.md § Shell tips](../shell/SHELL.md#shell-tips) (2026-12-14)" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: bad input is exit 3 and writes nothing ---

test_bad_input() {
  local test_name="split-section: bad arguments and input are exit 3; nothing is written"
  setup_knowledge "$test_name"
  local ok=0 before
  printf '# Dup\n\n## Same\n\na\n\n## Same\n\nb\n\n## Outer\n\ntext\n\n### Inner\n\ntext\n' > "$K/meta/DUP.md"
  printf '# Case\n\n## Notes\n\na\n\n## notes!\n\nb\n' > "$K/meta/CASE.md"
  before=$(tree_sum "$K")

  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/X.md" --title X --heading 'No such heading' --apply
  assert_rc 3 || ok=1; has "error=heading not found in --src: No such heading" || ok=1
  [ "$(printf '%s\n' "$SP_OUT" | sed -n 2p)" = "status=error" ] || { echo "  FAIL: second line should be status=error"; ok=1; }
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/X.md" --title X --heading 'Shell' --apply
  assert_rc 3 "a heading is matched as a whole, not by prefix" || ok=1
  run_split --src "$K/meta/DUP.md" --dst "$K/meta/X.md" --title X --heading 'Same' --apply
  assert_rc 3 || ok=1; has "heading matches 2 lines (L3, L7)" || ok=1
  run_split --src "$K/meta/DUP.md" --dst "$K/meta/X.md" --title X --heading 'Outer' --heading 'Inner' --apply
  assert_rc 3 || ok=1; has "sections overlap" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/INDEX.md" --title X --heading 'Setup' --apply
  assert_rc 3 || ok=1; has "--dst already exists" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/nodir/X.md" --title X --heading 'Setup' --apply
  assert_rc 3 || ok=1; has "the directory of --dst does not exist" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/my notes.md" --title X --heading 'Setup' --apply
  assert_rc 3 || ok=1; has "--dst needs a name the reference checker can read" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/shell/GUIDE.md" --title X --heading 'Setup' --apply
  assert_rc 3 || ok=1; has "--dst has the name of --src" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/X.md" --title X --heading 'Guide' --apply
  assert_rc 3 || ok=1; has "an H1 block is the whole file" || ok=1
  run_split --src "$K/meta/CASE.md" --dst "$K/meta/X.md" --title X --heading 'Notes' --heading 'notes!' --apply
  assert_rc 3 || ok=1; has 'two of the headings given normalize to the same text' || ok=1
  run_split --src "$K/meta/NOPE.md" --dst "$K/meta/X.md" --title X --heading 'Setup' --apply
  assert_rc 3 || ok=1; has "--src does not exist" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/X.md" --title X --heading 'Setup' --index "$K/meta/GUIDE.md" --apply
  assert_rc 3 || ok=1; has "--index cannot be the parent or the new file" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/X.md" --title X --heading 'Setup' --date 14-12-2026 --apply
  assert_rc 3 || ok=1; has "--date is not YYYY-MM-DD" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/X.md" --heading 'Setup' --apply
  assert_rc 3 "a missing required option is exit 3, not argparse's 2" || ok=1
  run_split --src "$K/meta/GUIDE.md" --dst "$K/meta/X.md" --title X --heading 'Setup' --bogus
  assert_rc 3 || ok=1

  [ "$(tree_sum "$K")" = "$before" ] || { echo "  FAIL: a refused run changed the tree"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: the round trip catches what a hand split gets wrong ---

test_round_trip_catches_damage() {
  local test_name="split-section: the round trip fails when a line is lost, doubled or changed in either file"
  setup_knowledge "$test_name"
  local ok=0 out rc=0

  cat > "$TEST_HOME/probe.py" <<'PY'
import importlib.util, os, sys
sys.dont_write_bytecode = True   # no __pycache__ in framework/bin
spec = importlib.util.spec_from_file_location('split', sys.argv[1])
sp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sp)
sp.CR = sp.load_check_refs()
src, dst = os.path.realpath(sys.argv[2]), os.path.realpath(sys.argv[3])
original = open(src, encoding='utf-8', newline='').read()

def refused(plan, s, d):
    try:
        sp.verify(plan, s, d, 'test')
    except sp.Refuse:
        return True
    return False

for stub_section in (None, 'Moved sections'):
    lines = original.split('\n')
    plan = sp.Plan(original, sp.find_blocks(lines, ['Shell tips', 'Setup']), 'T', src, dst, stub_section, '2026-12-14')
    s, d = plan.src_text(), plan.dst_text()
    mode = 'stub-section' if stub_section else 'in-place'
    print(mode, 'intact', 'refused' if refused(plan, s, d) else 'ok')
    damage = {
        'new file: a line lost': (s, d.replace('use `set -e`.', '', 1).replace('\n\n\n', '\n\n', 1)),
        'new file: a line doubled': (s, d.replace('setup text', 'setup text\nsetup text', 1)),
        'new file: one character changed': (s, d.replace('echo "$x"', 'echo "$y"', 1)),
        'new file: a fenced # line read as a heading and shifted': (s, d.replace('# not a heading', '## not a heading', 1)),
        'parent: a line lost': (s.replace('other text\n', '', 1), d),
        'parent: moved text left behind': (s.replace('intro\n', 'intro\nuse `set -e`.\n', 1), d),
        'parent: one character changed': (s.replace('intro', 'Intro', 1), d),
    }
    for what, (s2, d2) in damage.items():
        assert (s2, d2) != (s, d), what
        print(mode, what, 'refused' if refused(plan, s2, d2) else 'NOT REFUSED')
PY
  out=$(python3 "$TEST_HOME/probe.py" "$SPLIT" "$K/meta/GUIDE.md" "$K/meta/SHELL.md" 2>&1) || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: the probe did not run (rc=$rc)"; ok=1; }
  assert_output_contains "$out" "in-place intact ok" || ok=1
  assert_output_contains "$out" "stub-section intact ok" || ok=1
  assert_output_not_contains "$out" "NOT REFUSED" "every kind of damage is caught" || ok=1
  [ "$(grep -c ' refused$' <<<"$out")" -eq 14 ] || { echo "  FAIL: 7 kinds of damage in 2 modes should be refused"; echo "$out" | sed 's/^/    | /'; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10: bytes are kept — CRLF, no final newline ---

test_bytes_kept() {
  local test_name="split-section: CRLF line ends and a missing final newline survive in both files"
  setup_test_env "$test_name"
  local ok=0 d="$TEST_HOME/kn"
  mkdir -p "$d"

  printf '# Win\r\n\r\n## Keep\r\n\r\nkept\r\n\r\n## Move\r\n\r\nmoved one\r\nmoved two\r\n' > "$d/WIN.md"
  run_split --src "$d/WIN.md" --dst "$d/PART.md" --title Part --heading 'Move' --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  printf '# Part\r\n\r\n## Move\r\n\r\nmoved one\r\nmoved two\r\n' > "$TEST_HOME/want_dst"
  same_file "the new file is CRLF throughout" "$d/PART.md" "$TEST_HOME/want_dst" || ok=1
  printf '# Win\r\n\r\n## Keep\r\n\r\nkept\r\n\r\n## Move\r\n\r\n→ [PART.md § Move](./PART.md#move) (2026-12-14)\r\n' > "$TEST_HOME/want_src"
  same_file "the stub is written with the parent's line ends" "$d/WIN.md" "$TEST_HOME/want_src" || ok=1

  # No final newline: the last line of the parent is the last line of the
  # moved section. The stub line takes its place and ends the file the same way.
  printf '# NoEol\n\n## Keep\n\nkept\n\n## Move\n\nlast line without a newline' > "$d/NOEOL.md"
  cp "$d/NOEOL.md" "$d/NOEOL2.md"
  run_split --src "$d/NOEOL.md" --dst "$d/PART2.md" --title Part2 --heading 'Move' --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "verify=round trip ok (files read back)" || ok=1
  printf '# NoEol\n\n## Keep\n\nkept\n\n## Move\n\n→ [PART2.md § Move](./PART2.md#move) (2026-12-14)' > "$TEST_HOME/want_src"
  same_file "no final newline is added to the parent" "$d/NOEOL.md" "$TEST_HOME/want_src" || ok=1
  printf '# Part2\n\n## Move\n\nlast line without a newline\n' > "$TEST_HOME/want_dst"
  same_file "the new file ends with a newline" "$d/PART2.md" "$TEST_HOME/want_dst" || ok=1
  run_split --src "$d/NOEOL2.md" --dst "$d/PART3.md" --title Part3 --heading 'Move' --stub-section Moved --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "verify=round trip ok (files read back)" "the round trip holds with the stubs at the end as well" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11: the distributed templates, once installed ---

test_distributed_templates() {
  local test_name="split-section: a section of the distributed guidelines splits cleanly, INDEX included (en, ja)"
  setup_test_env "$test_name"
  local ok=0 lang heading out

  for lang in en ja; do
    local d="$TEST_HOME/$lang/meta"
    mkdir -p "$d"
    cp "$KAIZEN_CLI_DIR/framework/templates/$lang/knowledge/meta/"*.md "$d/"
    cp "$KAIZEN_CLI_DIR/framework/templates/$lang/knowledge/meta/INDEX.md.template" "$d/INDEX.md"
    case "$lang" in
      en) heading="INDEX.md Design Guidelines" ;;
      ja) heading="INDEX.md 設計ガイドライン" ;;
    esac
    run_split --src "$d/DOCUMENTATION_GUIDELINES.md" --dst "$d/INDEX_DESIGN.md" --title "INDEX design" \
      --heading "$heading" --index "$d/INDEX.md" --date 2026-12-14 --apply
    assert_rc 0 "$lang" || ok=1
    has "index: $d/INDEX.md rows=1 (segments 1)" "$lang: the row of the template INDEX is found" || ok=1
    assert_file_contains "$d/INDEX.md" "](./INDEX_DESIGN.md#" "$lang: the row points at the new file" || ok=1
    out=$(python3 "$CHECK_REFS" --corpus "$TEST_HOME/$lang" 2>&1)
    [ "$out" = "none" ] || { echo "  FAIL: $lang: the checker should print none after the split"; echo "$out" | sed 's/^/    | /'; ok=1; }
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 12: the split can be committed; the gate reads the new file as added lines ---

test_commit_after_split() {
  local test_name="split-section: the commit gate blocks an unfixed (#anchor) crossing of the new file and passes once it is fixed"
  setup_test_env "$test_name"
  local ok=0 KN="$TEST_HOME/kn" P="$TEST_HOME/proj" out rc
  local KC="$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

  mkdir -p "$KN/default/meta" "$P"
  cat > "$KN/default/meta/GUIDE.md" <<'EOF'
# Guide

intro

---

## Setup

setup text

---

## Shell tips

use set -e. See [setup](#setup).

### Quoting

quote it

---

## Other

other text
EOF
  printf '# Index\n\n| shell | [GUIDE.md § Shell tips](./GUIDE.md#shell-tips) |\n' > "$KN/default/meta/INDEX.md"
  git -C "$KN" -c init.defaultBranch=main init -q
  git -C "$KN" add -A
  git -C "$KN" commit -q -m init
  ln -s "$KN/default" "$P/knowledge"

  # The new file is titled like its section: stub and INDEX row get the -1 anchor.
  SP_RC=0
  SP_OUT=$(cd "$P" && python3 "$SPLIT" --src knowledge/meta/GUIDE.md --dst knowledge/meta/SHELL.md --title 'Shell tips' \
    --heading 'Shell tips' --index knowledge/meta/INDEX.md --date 2026-12-14 --apply 2>&1) || SP_RC=$?
  assert_rc 0 || ok=1
  has 'new file L5: "Setup" stayed in the parent' "the split names the crossing" || ok=1
  assert_file_contains "$KN/default/meta/INDEX.md" "[SHELL.md § Shell tips](./SHELL.md#shell-tips-1)" || ok=1

  # Committed as it is: every line of the new file is an added line, so the
  # link into a heading that stayed behind is judged — and stops the commit.
  rc=0
  out=$(cd "$P" && bash "$KC" -m "docs(meta): split GUIDE.md -> SHELL.md" -- \
    knowledge/meta/GUIDE.md knowledge/meta/SHELL.md knowledge/meta/INDEX.md 2>&1) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: the commit should be blocked (rc=$rc)"; echo "$out" | sed 's/^/    | /'; ok=1; }
  assert_output_contains "$out" "status=blocked" || ok=1
  assert_output_contains "$out" 'MISS meta/SHELL.md:5  `#setup` (no matching heading)' "the crossing is the one MISS" || ok=1
  assert_output_contains "$out" "MISS 1" "the stub and the INDEX row with the -1 anchor resolve" || ok=1

  # The crossing fixed as the split said: the parent's path in front.
  python3 - "$KN/default/meta/SHELL.md" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace('[setup](#setup)', '[setup](./GUIDE.md#setup)', 1)
open(p, 'w', encoding='utf-8').write(s)
PY
  rc=0
  out=$(cd "$P" && bash "$KC" -m "docs(meta): split GUIDE.md -> SHELL.md" -- \
    knowledge/meta/GUIDE.md knowledge/meta/SHELL.md knowledge/meta/INDEX.md 2>&1) || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: the commit should pass after the fix (rc=$rc)"; echo "$out" | sed 's/^/    | /'; ok=1; }
  assert_output_contains "$out" "status=committed" || ok=1
  assert_output_contains "$out" "gate=passed" || ok=1
  [ -z "$(git -C "$KN" status --short)" ] || { echo "  FAIL: something is left uncommitted"; git -C "$KN" status --short; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 13: the tests leave no bytecode cache beside the scripts ---

test_no_pycache_left() {
  local test_name="split-section: no __pycache__ is left in framework/bin (the scripts load kaizen-check-refs.py as a module)"
  echo "--- [$test_name] ---"
  local ok=0
  if [ -d "$KAIZEN_CLI_DIR/framework/bin/__pycache__" ]; then
    echo "  FAIL: framework/bin/__pycache__ exists"
    ls "$KAIZEN_CLI_DIR/framework/bin/__pycache__" | sed 's/^/    | /'
    ok=1
  fi
  record_result "$test_name" "$ok"
}

# --- Run all tests ---

echo "=== kaizen-split-section.py tests ==="
echo ""

test_dry_run_writes_nothing
test_apply_verbatim_with_stub
test_levels_and_order
test_stub_section
test_index_repoint
test_symlinked_knowledge
test_crossing_warnings
test_bad_input
test_round_trip_catches_damage
test_bytes_kept
test_distributed_templates
test_commit_after_split
test_no_pycache_left

print_results
