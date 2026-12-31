#!/bin/bash
# Tests for framework/bin/kaizen-search-knowledge.sh
# Usage: bash tests/test_search_knowledge.sh
#
# Runs in isolated temp directories — does not affect the real environment.
# The script finds the framework next to itself, so each test runs a copy of it
# inside a fixture checkout (framework/bin + framework/.claude) and a fixture
# knowledge directory reached through a project's knowledge/ symlink.
#
# The fixtures reproduce the ways a search answers "0" for something that is
# there: a symlinked knowledge directory, a rule that lives in a skill, a regex
# metacharacter in the term, a failing grep, and an area that does not exist.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

BIN="$KAIZEN_CLI_DIR/framework/bin"
FW="$KAIZEN_CLI_DIR/framework/.claude"

# --- Helpers ---

# run_sk <args...> — runs the fixture copy from $SK_CWD (default: the project).
# Sets SK_OUT (stdout), SK_RC; stderr goes to $SK_ERR.
run_sk() {
  SK_ERR="$TEST_HOME/stderr"
  SK_RC=0
  SK_OUT=$(cd "${SK_CWD:-$PROJ}" && bash "$SEARCH" "$@" 2>"$SK_ERR") || SK_RC=$?
}

# expect_rc <want> [label]
expect_rc() {
  if [ "$SK_RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: ${2:-exit code} should be $1, got $SK_RC"
  echo "    stdout=$(printf '%s' "$SK_OUT" | tr '\n' '|')"
  echo "    stderr=$(tr '\n' '|' < "$SK_ERR")"
  return 1
}

# count_lines <fixed string> — lines of SK_OUT that contain it
count_lines() {
  printf '%s\n' "$SK_OUT" | grep -cF -- "$1" || true
}

# rep <string> <n> — the string n times (no seq: not everywhere)
rep() {
  local s="" i=0
  while [ "$i" -lt "$2" ]; do s="$s$1"; i=$((i + 1)); done
  printf '%s' "$s"
}

# --- Fixtures ---

# make_fixture — a checkout ($CLI), a knowledge store ($STORE, registry
# "default" = $KDIR), and a project ($PROJ) whose knowledge/ links to it.
make_fixture() {
  CLI="$TEST_HOME/cli"
  STORE="$TEST_HOME/store"
  KDIR="$STORE/default"
  PROJ="$TEST_HOME/proj"
  SEARCH="$CLI/framework/bin/kaizen-search-knowledge.sh"
  SK_CWD=""

  mkdir -p "$CLI/framework/bin" \
           "$CLI/framework/.claude/skills/kaizen-demo" \
           "$CLI/framework/.claude/commands" \
           "$CLI/framework/.claude/agents"
  cp "$BIN/kaizen-search-knowledge.sh" "$BIN/kaizen-extract-section.sh" "$BIN/kaizen-git-state.sh" "$CLI/framework/bin/"
  printf '## Rule\nfoo in skill\n' > "$CLI/framework/.claude/skills/kaizen-demo/SKILL.md"
  printf 'no match here\n' > "$CLI/framework/.claude/commands/kaizen-x.md"
  printf '## Agent\nS3 Connector\n' > "$CLI/framework/.claude/agents/kaizen-a.md"

  mkdir -p "$KDIR/aws/projects" "$KDIR/meta" "$KDIR/tools" "$KDIR/projects/learnings"
  cat > "$KDIR/aws/A.md" <<'EOF'
intro foo-pre
# Top
## Alpha
foo bar
```
# not heading
foo in fence
```
## Beta
baz foo
EOF
  cat > "$KDIR/meta/NOTE.md" <<'EOF'
## One
qux
### Two
foo twice foo
a.b literal
**bold** word
braces {} here
axb bait
EOF
  cat > "$KDIR/meta/OTHER.md" <<'EOF'
## Only
axb here
bold word
## 日本語 節
日本語の見出し語を含む行
EOF
  printf '## Win\r\nfoo crlf\r\n' > "$KDIR/meta/CRLF.md"
  printf '# comment\necho foo\n' > "$KDIR/tools/c.sh"
  printf '\000\001binary foo\n' > "$KDIR/blob.bin"
  # projects/ at the top is the registry mirror (excluded); a directory of the
  # same name further down is ordinary knowledge (scanned).
  printf '## L\nfoo mirror\n' > "$KDIR/projects/learnings/p1.md"
  printf '## Nested\nfoo nested\n' > "$KDIR/aws/projects/KEEP.md"

  mkdir -p "$PROJ/docs" "$PROJ/.claude/skills/own"
  ln -s "$KDIR" "$PROJ/knowledge"
  ln -s "$CLI/framework/.claude/skills/kaizen-demo" "$PROJ/.claude/skills/kaizen-demo"
  printf '## Decided\nfoo decided\n' > "$PROJ/docs/NOTES.md"
  printf '## Own\nfoo own\n' > "$PROJ/.claude/skills/own/SKILL.md"
}

# --- Test 1: areas, [K], [H] ---

test_basic() {
  local test_name="search: knowledge through the symlink and the framework, with sections"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  run_sk foo
  expect_rc 0 || ok=1
  assert_output_contains "$SK_OUT" "[kaizen-search-knowledge]" || ok=1
  assert_output_contains "$SK_OUT" "[/kaizen-search-knowledge]" || ok=1
  assert_output_contains "$SK_OUT" "status=ok" || ok=1

  # The knowledge area is the real directory behind the project's symlink.
  local real
  real="$(cd "$KDIR" && pwd -P)"
  assert_output_contains "$SK_OUT" "area: knowledge/ -> $real (7 files, projects/ excluded)" || ok=1
  real="$(cd "$CLI/framework/.claude" && pwd -P)"
  assert_output_contains "$SK_OUT" "area: framework/ -> $real (3 files in skills, commands, agents)" || ok=1

  assert_output_contains "$SK_OUT" '[K] "foo": 6 file(s)' || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/aws/A.md" || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/meta/NOTE.md" || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/tools/c.sh" \
    "files that are not Markdown are searched too" || ok=1
  assert_output_contains "$SK_OUT" "  .claude/skills/kaizen-demo/SKILL.md" \
    "a rule written in a skill must be found" || ok=1
  assert_output_not_contains "$SK_OUT" "blob.bin" "binary files are left out" || ok=1

  # The whole list, in a fixed order: knowledge first, sorted inside each area.
  local k_block want
  k_block="$(printf '%s\n' "$SK_OUT" | sed -n '/^\[K\] "foo"/,/^\[H\]/p' | sed '$d')"
  want='[K] "foo": 6 file(s)
  knowledge/aws/A.md
  knowledge/aws/projects/KEEP.md
  knowledge/meta/CRLF.md
  knowledge/meta/NOTE.md
  knowledge/tools/c.sh
  .claude/skills/kaizen-demo/SKILL.md'
  if [ "$k_block" != "$want" ]; then
    echo "  FAIL: the [K] list differs from the expected one:"
    printf '%s\n' "$k_block" | sed 's/^/    | /'
    ok=1
  fi

  assert_output_contains "$SK_OUT" "[H] knowledge/aws/A.md (4 line(s))" || ok=1
  assert_output_contains "$SK_OUT" "  L1 (before the first heading): intro foo-pre" || ok=1
  assert_output_contains "$SK_OUT" "  L4 (§ Alpha): foo bar" || ok=1
  assert_output_contains "$SK_OUT" "  L7 (§ Alpha): foo in fence" \
    "a # line inside a code fence is not a heading" || ok=1
  assert_output_contains "$SK_OUT" "  L10 (§ Beta): baz foo" || ok=1
  assert_output_contains "$SK_OUT" "  L4 (§ Two): foo twice foo" || ok=1
  assert_output_contains "$SK_OUT" "  L2: echo foo" \
    "a # comment in a script is not a heading" || ok=1
  assert_output_contains "$SK_OUT" "  L2 (§ Win): foo crlf" || ok=1
  if grep -q "$(printf '\r')" <<<"$SK_OUT"; then
    echo "  FAIL: a carriage return of a CRLF file reached the output"
    ok=1
  fi

  # A hit on the heading line itself belongs to that heading.
  run_sk Alpha
  assert_output_contains "$SK_OUT" "  L3 (§ Alpha): ## Alpha" || ok=1

  # --knowledge names the directory explicitly; the result is the same.
  SK_CWD="$TEST_HOME"
  run_sk --knowledge "$KDIR" foo
  expect_rc 0 "--knowledge" || ok=1
  assert_output_contains "$SK_OUT" '[K] "foo": 6 file(s)' || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: projects/ ---

test_projects_excluded() {
  local test_name="search: projects/ at the top of the knowledge directory is not scanned"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  run_sk foo mirror
  expect_rc 0 || ok=1
  assert_output_not_contains "$SK_OUT" "p1.md" "the registry mirror must not be a hit" || ok=1
  assert_output_contains "$SK_OUT" '[K] "mirror": 0 file(s)' || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/aws/projects/KEEP.md" \
    "only projects/ at the top is the mirror" || ok=1
  assert_output_contains "$SK_OUT" "  L2 (§ Nested): foo nested" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: fixed strings ---

test_fixed_string() {
  local test_name="search: keywords are fixed strings"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  run_sk a.b
  assert_output_contains "$SK_OUT" '[K] "a.b": 1 file(s)' "a.b must not match axb" || ok=1
  assert_output_contains "$SK_OUT" "[H] knowledge/meta/NOTE.md (1 line(s))" \
    "the lines are matched as fixed strings too (axb is in the same file)" || ok=1
  assert_output_not_contains "$SK_OUT" "OTHER.md" || ok=1

  run_sk '**bold**'
  assert_output_contains "$SK_OUT" '[K] "**bold**": 1 file(s)' || ok=1
  assert_output_contains "$SK_OUT" "  L6 (§ Two): **bold** word" || ok=1

  run_sk '{}'
  expect_rc 0 "{} as a keyword" || ok=1
  assert_output_contains "$SK_OUT" '[K] "{}": 1 file(s)' || ok=1

  run_sk -- --dash-keyword
  expect_rc 0 "a keyword after --" || ok=1
  assert_output_contains "$SK_OUT" '[K] "--dash-keyword": 0 file(s)' || ok=1

  run_sk 見出し語
  assert_output_contains "$SK_OUT" '[K] "見出し語": 1 file(s)' || ok=1
  assert_output_contains "$SK_OUT" "  L5 (§ 日本語 節): 日本語の見出し語を含む行" || ok=1

  # Case: exact by default, ASCII-insensitive with -i.
  run_sk "s3 connector"
  assert_output_contains "$SK_OUT" '[K] "s3 connector": 0 file(s)' || ok=1
  run_sk -i "s3 connector"
  assert_output_contains "$SK_OUT" '[K] "s3 connector": 1 file(s)' || ok=1
  assert_output_contains "$SK_OUT" "  L2 (§ Agent): S3 Connector" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: several keywords, no hit ---

test_keywords_and_zero() {
  local test_name="search: each keyword is reported; 0 files is exit 0 and says what it is not"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  run_sk foo qux zzz-none
  expect_rc 0 "a keyword without a hit" || ok=1
  assert_output_contains "$SK_OUT" '[K] "foo": 6 file(s)' || ok=1
  assert_output_contains "$SK_OUT" '[K] "qux": 1 file(s)' || ok=1
  assert_output_contains "$SK_OUT" '[K] "zzz-none": 0 file(s) — not proof of absence' || ok=1
  assert_output_contains "$SK_OUT" "status=ok" || ok=1

  # A file hit by two keywords gets one [H] entry, with the lines of both.
  if [ "$(count_lines "[H] knowledge/meta/NOTE.md")" != 1 ]; then
    echo "  FAIL: NOTE.md should have exactly one [H] entry"
    ok=1
  fi
  assert_output_contains "$SK_OUT" "[H] knowledge/meta/NOTE.md (2 line(s))" || ok=1
  assert_output_contains "$SK_OUT" "  L2 (§ One): qux" || ok=1

  # Nothing found at all: still a result, still exit 0.
  run_sk zzz-none
  expect_rc 0 "no hit at all" || ok=1
  assert_output_contains "$SK_OUT" "status=ok" || ok=1
  assert_output_not_contains "$SK_OUT" "[H]" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: limits are announced ---

test_limits() {
  local test_name="search: --max-files and --max-lines say what they left out"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  run_sk --max-files 1 foo
  assert_output_contains "$SK_OUT" "[H] (the first 1 of 6 files" || ok=1
  assert_output_contains "$SK_OUT" '[K] "foo": 6 file(s)' "[K] is never cut" || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/tools/c.sh" "[K] is never cut" || ok=1
  if [ "$(count_lines " line(s))")" != 1 ]; then
    echo "  FAIL: --max-files 1 should print one [H] entry, got $(count_lines " line(s))")"
    ok=1
  fi

  run_sk --max-lines 2 foo
  assert_output_contains "$SK_OUT" "[H] knowledge/aws/A.md (4 line(s))" || ok=1
  assert_output_contains "$SK_OUT" "  ... 2 more line(s) (raise --max-lines)" || ok=1
  assert_output_not_contains "$SK_OUT" "L10 (§ Beta)" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5b: [R] the sections to read, and a count that no limit cuts ---

# r_block — the lines under [R], without the two leading blanks.
r_block() {
  printf '%s\n' "$SK_OUT" | awk '/^\[R\] / { on = 1; next } /^\[/ || /^warning:/ || /^status=/ { on = 0 } on { sub(/^  /, ""); print }'
}

test_sections() {
  local test_name="search: [R] lists each section with a hit once, and its count is never cut"
  setup_test_env "$test_name"
  local ok=0 want got head="[R] sections with a hit: 8 in 6 file(s)"
  make_fixture

  # Two lines of Alpha hit and give one section; a line in a fence is in it too.
  run_sk foo
  assert_output_contains "$SK_OUT" "$head" || ok=1
  want="$(cat <<'EOF'
knowledge/aws/A.md (before the first heading) (L1-1)
knowledge/aws/A.md § Alpha (L3-8)
knowledge/aws/A.md § Beta (L9-10)
knowledge/aws/projects/KEEP.md § Nested (L1-2)
knowledge/meta/CRLF.md § Win (L1-2)
knowledge/meta/NOTE.md § Two (L3-8)
knowledge/tools/c.sh (not split into sections: the whole file) (L1-2)
.claude/skills/kaizen-demo/SKILL.md § Rule (L1-2)
EOF
)"
  got="$(r_block)"
  if [ "$got" != "$want" ]; then
    echo "  FAIL: the sections under [R] differ"
    printf 'want:\n%s\ngot:\n%s\n' "$want" "$got" | sed 's/^/    | /'
    ok=1
  fi

  # What is cut from [H] is still counted and named here.
  run_sk --max-files 1 --max-lines 1 foo
  assert_output_contains "$SK_OUT" "$head" "--max-files and --max-lines do not change the count" || ok=1
  [ "$(r_block)" = "$want" ] || { echo "  FAIL: --max-files / --max-lines changed the list under [R]"; ok=1; }

  # The list has its own limit; the count stays, and the rest is announced.
  run_sk --max-sections 2 foo
  assert_output_contains "$SK_OUT" "$head" || ok=1
  assert_output_contains "$SK_OUT" "  ... 6 more section(s) (narrow the keywords, or raise --max-sections)" || ok=1
  assert_output_not_contains "$SK_OUT" "§ Beta (L9-10)" || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/aws/A.md § Alpha (L3-8)" "exactly two are named" || ok=1
  run_sk --max-sections 8 foo
  assert_output_not_contains "$SK_OUT" "more section(s)" "nothing is left out at the exact number" || ok=1
  run_sk --max-sections 0 foo
  expect_rc 0 || ok=1
  assert_output_contains "$SK_OUT" "  ... 8 more section(s)" || ok=1

  run_sk --max-sections two foo
  expect_rc 3 "--max-sections takes a number" || ok=1
  assert_output_contains "$SK_OUT" "error=--max-sections takes a number: two" || ok=1

  # A section that two keywords hit is one section.
  run_sk foo "bar" "baz"
  assert_output_contains "$SK_OUT" "$head" || ok=1

  # Sections of the same title are two sections; Markdown without a heading is one.
  printf '## Same\nzeta-one\n## Same\nzeta-one\n' > "$KDIR/meta/SAME.md"
  printf 'zeta-one\nlast line without a newline' > "$KDIR/meta/PLAIN.md"
  run_sk zeta-one
  want="$(printf '%s\n' 'knowledge/meta/PLAIN.md (no headings: the whole file) (L1-2)' \
    'knowledge/meta/SAME.md § Same (L1-2)' 'knowledge/meta/SAME.md § Same (L3-4)')"
  [ "$(r_block)" = "$want" ] || { echo "  FAIL: same titles / no heading: $(r_block | tr '\n' '|')"; ok=1; }

  # Headings that could not be read: the file still counts, as a whole, and the
  # run says so.
  rm "$CLI/framework/bin/kaizen-extract-section.sh"
  run_sk zeta-one
  expect_rc 1 || ok=1
  assert_output_contains "$SK_OUT" "[R] sections with a hit: 2 in 2 file(s)" || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/meta/SAME.md (not split into sections: the whole file) (L1-4)" || ok=1
  assert_output_contains "$SK_OUT" "warning: section headings are not shown" || ok=1

  # No hit: the line is there, with a zero.
  run_sk no-such-word-anywhere
  assert_output_contains "$SK_OUT" "[R] sections with a hit: 0" || ok=1
  [ -z "$(r_block)" ] || { echo "  FAIL: no section should be listed without a hit"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: long lines ---

test_clip() {
  local test_name="search: a long line is clipped on a character boundary"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  # The cut is at 240 bytes. The ASCII prefix shifts where it lands inside a
  # 3-byte, 4-byte, or 2-byte character, so every offset is exercised.
  local ja emoji latin
  ja="$(rep あ 200)"
  emoji="$(rep 😀 100)"
  latin="$(rep é 200)"
  {
    printf '## Long\n'
    printf 'clipkey%s\n' "$ja"
    printf 'clipkey1%s\n' "$ja"
    printf 'clipkey12%s\n' "$ja"
    printf 'clipkey%s\n' "$emoji"
    printf 'clipkey1%s\n' "$emoji"
    printf 'clipkey12%s\n' "$emoji"
    printf 'clipkey123%s\n' "$emoji"
    printf 'clipkey%s\n' "$latin"
    printf 'clipkey12%s\n' "$latin"
    printf 'clipkey short\n'
  } > "$KDIR/meta/LONG.md"

  run_sk --max-lines 20 clipkey
  expect_rc 0 || ok=1

  local ln ch line body rest bytes
  for ln in 2 3 4 5 6 7 8 9 10; do
    case "$ln" in
      2|3|4) ch="あ" ;;
      5|6|7|8) ch="😀" ;;
      *) ch="é" ;;
    esac
    line="$(printf '%s\n' "$SK_OUT" | grep -F "  L$ln (§ Long): " || true)"
    body="${line#*): }"
    if [ -z "$line" ] || [ "${body%…}" = "$body" ]; then
      echo "  FAIL: L$ln should be printed and end with the ellipsis: $line"
      ok=1
      continue
    fi
    body="${body%…}"
    bytes=$(printf '%s' "$body" | wc -c | tr -d ' ')
    if [ "$bytes" -gt 240 ] || [ "$bytes" -lt 236 ]; then
      echo "  FAIL: L$ln should keep 236-240 bytes, got $bytes"
      ok=1
    fi
    # What is left after the prefix must be whole characters only.
    rest="${body#clipkey}"
    rest="${rest#1}"; rest="${rest#2}"; rest="${rest#3}"
    rest="${rest//$ch/}"
    if [ -n "$rest" ]; then
      echo "  FAIL: L$ln was cut inside a character ($(printf '%s' "$rest" | wc -c | tr -d ' ') stray byte(s))"
      ok=1
    fi
  done
  assert_output_contains "$SK_OUT" "  L11 (§ Long): clipkey short" || ok=1
  assert_output_not_contains "$SK_OUT" "clipkey short…" "a short line is not clipped" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: [S] ---

test_uncommitted() {
  local test_name="search: [S] lists uncommitted knowledge, and a directory without git is not an error"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  # Not a git repository: the search is complete, [S] says why it is empty.
  run_sk foo
  expect_rc 0 "knowledge directory without git" || ok=1
  assert_output_contains "$SK_OUT" "[S] not checked: the knowledge directory is not a git repository" || ok=1
  assert_output_contains "$SK_OUT" "status=ok" || ok=1

  # The repository is the store; the knowledge directory is one registry in it.
  mkdir -p "$STORE/other"
  printf 'x\n' > "$STORE/other/X.md"
  git -C "$STORE" init -q
  git -C "$STORE" add -A
  git -C "$STORE" commit -q -m "base"

  run_sk foo
  expect_rc 0 "clean repository" || ok=1
  assert_output_contains "$SK_OUT" "[S] uncommitted changes in the knowledge repository: none" || ok=1

  printf 'edited\n' >> "$KDIR/meta/NOTE.md"
  printf 'new\n' > "$KDIR/aws/NEW.md"
  printf '新規\n' > "$KDIR/aws/日本語.md"
  mkdir -p "$KDIR/newdir"
  printf 'in a new directory\n' > "$KDIR/newdir/N.md"
  printf 'mirror edit\n' >> "$KDIR/projects/learnings/p1.md"
  printf 'other registry\n' >> "$STORE/other/X.md"

  run_sk foo
  expect_rc 0 "uncommitted changes are information, not a failure" || ok=1
  assert_output_contains "$SK_OUT" "[S] uncommitted changes in the knowledge repository: 4 " || ok=1
  assert_output_contains "$SK_OUT" "  ?? newdir/N.md" "a new directory is listed file by file" || ok=1
  assert_output_contains "$SK_OUT" "   M meta/NOTE.md" || ok=1
  assert_output_contains "$SK_OUT" "  ?? aws/NEW.md" || ok=1
  assert_output_contains "$SK_OUT" "  ?? aws/日本語.md" "non-ASCII paths are printed as they are" || ok=1
  local s_part
  s_part="$(printf '%s\n' "$SK_OUT" | sed -n '/^\[S\]/,$p')"
  assert_output_not_contains "$s_part" "p1.md" "projects/ is left out of [S]" || ok=1
  assert_output_not_contains "$s_part" "X.md" "another registry is left out of [S]" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: --also ---

test_also() {
  local test_name="search: --also adds a directory and does not follow links inside it"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  run_sk --also docs --also ./.claude/skills/ foo
  expect_rc 0 || ok=1
  assert_output_contains "$SK_OUT" "area: docs/ -> " || ok=1
  assert_output_contains "$SK_OUT" "area: .claude/skills/ -> " || ok=1
  assert_output_contains "$SK_OUT" '[K] "foo": 8 file(s)' || ok=1
  assert_output_contains "$SK_OUT" "  docs/NOTES.md" || ok=1
  assert_output_contains "$SK_OUT" "  L2 (§ Decided): foo decided" || ok=1
  assert_output_contains "$SK_OUT" "  .claude/skills/own/SKILL.md" \
    "the project's own skill is found" || ok=1
  # The linked framework skill is one file: listed once, by the path of the link.
  if [ "$(printf '%s\n' "$SK_OUT" | grep -cE '^  .*skills/kaizen-demo/SKILL.md$')" != 1 ]; then
    echo "  FAIL: the linked skill should be listed once under [K]"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8a: what a recursive grep leaves out, and what is said about it ---
# The criteria, the deletion guide, the verifier and the templates all give this
# as the reason to call the script. They used to say it of `grep -r <word>
# knowledge/`, a form that follows the link in GNU grep: a reader who tried it
# got hits, and had no reason left to believe the rule.

test_links_met_on_the_way() {
  local test_name="search: a recursive grep skips the links it meets, without an error; the script does not"
  setup_test_env "$test_name"
  local ok=0 out err rc f
  make_fixture
  err="$TEST_HOME/grep.err"

  # From the project root, nothing of knowledge/ comes back, and nothing says so.
  rc=0
  out="$(cd "$PROJ" && grep -rl foo . 2>"$err" </dev/null)" || rc=$?
  assert_output_contains "$out" "docs/NOTES.md" "the search itself works" || ok=1
  assert_output_not_contains "$out" "knowledge/" "grep -r . does not enter the knowledge link" || ok=1
  assert_output_not_contains "$out" "kaizen-demo" "nor the link of a skill" || ok=1
  if [ "$rc" -ne 0 ] || [ -s "$err" ]; then
    echo "  FAIL: grep -r . was expected to say nothing about the links (rc=$rc, stderr: $(tr '\n' '|' < "$err"))"
    ok=1
  fi
  out="$(cd "$PROJ" && grep -rl foo .claude/skills/ 2>&1 </dev/null)" || true
  assert_output_contains "$out" "skills/own/SKILL.md" || ok=1
  assert_output_not_contains "$out" "kaizen-demo" "grep -r .claude/skills/ misses the linked skill" || ok=1

  # The script, asked the same thing, finds both.
  run_sk --also docs --also .claude/skills foo
  expect_rc 0 || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/aws/A.md" || ok=1
  assert_output_contains "$SK_OUT" "  .claude/skills/kaizen-demo/SKILL.md" || ok=1

  # The mirrors of other projects are left out, until they are asked for.
  assert_output_not_contains "$SK_OUT" "learnings/p1.md" || ok=1
  run_sk --also docs --also .claude/skills --also knowledge/projects foo
  expect_rc 0 || ok=1
  assert_output_contains "$SK_OUT" "  knowledge/projects/learnings/p1.md" || ok=1

  # The search before a deletion takes the whole project: with docs/ and the
  # skills alone, a reference in CLAUDE.md is not found, and nothing says so.
  printf 'See knowledge/aws/GONE.md\n' > "$PROJ/CLAUDE.md"
  printf '## D\nknowledge/aws/GONE.md\n' > "$PROJ/docs/REF.md"
  run_sk --also docs --also .claude/skills GONE.md
  expect_rc 0 || ok=1
  assert_output_not_contains "$SK_OUT" "CLAUDE.md" "docs/ and the skills do not cover CLAUDE.md" || ok=1
  run_sk --also . GONE.md
  expect_rc 0 || ok=1
  assert_output_contains "$SK_OUT" "  ./CLAUDE.md" || ok=1
  assert_output_contains "$SK_OUT" "  ./docs/REF.md" || ok=1
  assert_file_contains "$FW/skills/kaizen-editing-knowledge/DELETION_MOVE.md" \
    "kaizen-search-knowledge.sh\" --also . -- '<語>'" || ok=1

  # A link inside knowledge/ is where the script stops too, and it does not say
  # so in its output: the criteria have to.
  mkdir -p "$TEST_HOME/outside"
  printf '## Out\nfoo outside\n' > "$TEST_HOME/outside/OUT.md"
  ln -s "$TEST_HOME/outside" "$KDIR/linked"
  run_sk foo
  expect_rc 0 || ok=1
  assert_output_not_contains "$SK_OUT" "OUT.md" || ok=1

  # Whether the link itself is followed when it is the argument is not asserted:
  # it differs (GNU grep follows it, the grep of macOS skips it by default).
  # The line shows in the log of CI what the grep of that system did.
  out="$(cd "$PROJ" && grep -rl foo knowledge 2>&1 </dev/null)" || true
  case "$out" in
    *A.md*) echo "  note: here, 'grep -r <word> knowledge' follows the link" ;;
    *)      echo "  note: here, 'grep -r <word> knowledge' skips the link" ;;
  esac

  # What the texts say is what was reproduced above.
  local row1 t
  row1="$(grep -F '| 1 | **symlink の取りこぼし**' "$FW/skills/kaizen-reflect-learning/CRITERIA.md" || true)"
  assert_output_contains "$row1" '走査の途中で出会った symlink を、エラーを出さずに飛ばす' || ok=1
  assert_output_contains "$row1" '`grep -r ... .` では、`knowledge/` の中が 1 件も返らない' || ok=1
  assert_output_contains "$row1" '（`grep -r ... knowledge`）で辿るかは、grep の実装で違う' || ok=1
  assert_output_contains "$row1" '`knowledge/` の中に置いた symlink の先は、スクリプトも走査しない' || ok=1
  f="$FW/skills/kaizen-editing-knowledge/DELETION_MOVE.md"
  assert_file_contains "$f" '走査の途中で出会った symlink を**エラーを出さずに**飛ばす' || ok=1
  assert_file_contains "$f" '`--also knowledge/projects` を足す' || ok=1
  assert_file_contains "$FW/agents/kaizen-learning-verifier.md" '`grep -r ... .` が `knowledge/` の symlink を飛ばし' || ok=1
  t="$KAIZEN_CLI_DIR/framework/templates"
  assert_file_contains "$t/ja/knowledge/meta/GETTING_STARTED.md" '`.` を渡すと `knowledge/` の中が抜ける' || ok=1
  assert_file_contains "$t/en/knowledge/meta/GETTING_STARTED.md" 'a search of `.` leaves out everything in `knowledge/`' || ok=1
  for f in "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md"; do
    assert_file_contains "$f" 'kaizen-search-knowledge.sh" --also . "FILENAME.md"' || ok=1
    assert_file_contains "$f" '`.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md`' || ok=1
  done
  # The old example is nowhere: the form that does find something.
  out="$(cd "$KAIZEN_CLI_DIR/framework" && grep -rnE 'grep -r (\.\.\. )?knowledge/' . || true)"
  if [ -n "$out" ]; then
    echo "  FAIL: 'grep -r knowledge/' is still given as the form that finds nothing:"
    printf '%s\n' "$out" | cut -c1-200 | sed 's/^/    /'
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8b: every printed path opens ---

# check_paths_open <where> — each section of [R] is handed, as printed, to
# kaizen-extract-section.sh in the directory of the search, and must contain foo.
check_paths_open() {
  local line file heading n=0 bad=0 text
  while IFS= read -r line; do
    case "$line" in *" § "*) ;; *) continue ;; esac
    n=$((n + 1))
    file="${line%% § *}"
    heading="${line#* § }"
    heading="${heading% (L*}"
    text="$(cd "${SK_CWD:-$PROJ}" && bash "$CLI/framework/bin/kaizen-extract-section.sh" "$file" "$heading" 2>&1)" || bad=1
    case "$text" in *foo*) ;; *) bad=1; echo "  FAIL: $1: does not open as printed: $line" ;; esac
  done <<<"$(r_block)"
  [ "$n" -gt 0 ] || { echo "  FAIL: $1: no section to open"; bad=1; }
  return "$bad"
}

test_paths_open() {
  local test_name="search: a printed path opens as it is, also where the project has no link"
  setup_test_env "$test_name"
  local ok=0 real
  make_fixture
  printf '## Not linked\nfoo command\n' > "$CLI/framework/.claude/commands/kaizen-x.md"
  real="$(cd "$CLI" && pwd -P)"

  run_sk --also docs foo
  check_paths_open "a project" || ok=1
  assert_output_contains "$SK_OUT" "[H] .claude/skills/kaizen-demo/SKILL.md (1 line(s))" || ok=1
  assert_output_contains "$SK_OUT" "  $real/framework/.claude/commands/kaizen-x.md" \
    "no link in the project: the path in the checkout" || ok=1

  # The project's own file under the same name is not the file with the hit.
  rm "$PROJ/.claude/skills/kaizen-demo"
  mkdir "$PROJ/.claude/skills/kaizen-demo"
  printf '## Own copy\nfoo changed\n' > "$PROJ/.claude/skills/kaizen-demo/SKILL.md"
  run_sk --also .claude/skills foo
  check_paths_open "a project with its own copy" || ok=1
  assert_output_contains "$SK_OUT" "  $real/framework/.claude/skills/kaizen-demo/SKILL.md § Rule (L1-2)" || ok=1
  assert_output_contains "$SK_OUT" "  .claude/skills/kaizen-demo/SKILL.md § Own copy (L1-2)" || ok=1

  # In the checkout itself the path is short.
  SK_CWD="$CLI"
  run_sk foo
  check_paths_open "the checkout" || ok=1
  assert_output_contains "$SK_OUT" "  framework/.claude/commands/kaizen-x.md § Not linked (L1-2)" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: what was not scanned ---

test_partial() {
  local test_name="search: an area that cannot be scanned is named, and the exit code is 1"
  setup_test_env "$test_name"
  local ok=0
  make_fixture
  mkdir -p "$TEST_HOME/elsewhere"

  # No knowledge/ here: the framework is still searched, the gap is stated.
  SK_CWD="$TEST_HOME/elsewhere"
  run_sk foo
  expect_rc 1 "no knowledge/ in the current directory" || ok=1
  assert_output_contains "$SK_OUT" "not-scanned: knowledge/ (no knowledge/ in the current directory" || ok=1
  assert_output_contains "$SK_OUT" '[K] "foo": 1 file(s)' || ok=1
  assert_output_contains "$SK_OUT" "/cli/framework/.claude/skills/kaizen-demo/SKILL.md" || ok=1
  assert_output_contains "$SK_OUT" "[S] not checked: the knowledge directory was not scanned" || ok=1
  assert_output_contains "$SK_OUT" "status=partial" || ok=1

  run_sk --knowledge "$TEST_HOME/nope" foo
  expect_rc 1 "--knowledge that does not exist" || ok=1
  assert_output_contains "$SK_OUT" "not-scanned: knowledge/ (no such directory: $TEST_HOME/nope)" || ok=1

  SK_CWD=""
  run_sk --also nope foo
  expect_rc 1 "--also that does not exist" || ok=1
  assert_output_contains "$SK_OUT" "not-scanned: nope/ (no such directory)" || ok=1
  assert_output_contains "$SK_OUT" '[K] "foo": 6 file(s)' "the other areas are still searched" || ok=1
  assert_output_contains "$SK_OUT" "status=partial" || ok=1

  # A framework without one of its three directories.
  rm -rf "$CLI/framework/.claude/agents"
  run_sk foo
  expect_rc 1 "framework/agents missing" || ok=1
  assert_output_contains "$SK_OUT" "not-scanned: framework/agents " || ok=1
  assert_output_contains "$SK_OUT" "files in skills, commands)" || ok=1

  # Nothing at all to scan: a usage-level error, no [K] line.
  mkdir -p "$TEST_HOME/bare/bin"
  cp "$BIN/kaizen-search-knowledge.sh" "$TEST_HOME/bare/bin/"
  SEARCH="$TEST_HOME/bare/bin/kaizen-search-knowledge.sh"
  SK_CWD="$TEST_HOME/elsewhere"
  run_sk foo
  expect_rc 3 "nothing to scan" || ok=1
  assert_output_contains "$SK_OUT" "error=nothing to scan" || ok=1
  assert_output_contains "$SK_OUT" "status=error" || ok=1
  assert_output_not_contains "$SK_OUT" "[K]" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10: a file that cannot be read ---

test_unreadable_file() {
  local test_name="search: an unreadable file is a warning and status=partial"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  local f="$KDIR/meta/LOCKED.md"
  printf '## Locked\nfoo locked\n' > "$f"
  chmod 000 "$f"
  if [ -r "$f" ]; then
    echo "  (skipped: cannot create an unreadable file here, e.g. running as root)"
  else
    run_sk foo
    expect_rc 1 "unreadable file" || ok=1
    assert_output_contains "$SK_OUT" "warning: " || ok=1
    assert_output_contains "$SK_OUT" "LOCKED.md" "the warning names the file" || ok=1
    assert_output_contains "$SK_OUT" "status=partial" || ok=1
    assert_output_contains "$SK_OUT" '[K] "foo": 6 file(s)' "the readable files are still searched" || ok=1
  fi
  chmod 644 "$f"

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11: a grep that does not work ---

test_broken_grep() {
  local test_name="search: a failing grep is exit 2, not 0 files"
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  # Empty output and exit 1 — exactly what "no match" looks like.
  mkdir -p "$TEST_HOME/fakebin"
  printf '#!/bin/sh\nexit 1\n' > "$TEST_HOME/fakebin/grep"
  chmod +x "$TEST_HOME/fakebin/grep"

  SK_ERR="$TEST_HOME/stderr"
  SK_RC=0
  SK_OUT=$(cd "$PROJ" && PATH="$TEST_HOME/fakebin:$PATH" bash "$SEARCH" foo 2>"$SK_ERR") || SK_RC=$?
  expect_rc 2 "broken grep" || ok=1
  assert_output_contains "$SK_OUT" "error=find/grep did not find a known string" || ok=1
  assert_output_contains "$SK_OUT" "status=error" || ok=1
  assert_output_not_contains "$SK_OUT" "[K]" "no result line may be printed" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 12: usage errors ---

test_usage_errors() {
  local test_name="search: usage errors are exit 3 with error="
  setup_test_env "$test_name"
  local ok=0
  make_fixture

  run_sk
  expect_rc 3 "no keyword" || ok=1
  assert_output_contains "$SK_OUT" "error=no keyword given" || ok=1
  assert_file_contains "$SK_ERR" "Usage:" || ok=1

  run_sk ""
  expect_rc 3 "empty keyword" || ok=1
  assert_output_contains "$SK_OUT" "error=empty keyword" || ok=1

  run_sk "two
lines"
  expect_rc 3 "keyword with a newline" || ok=1
  assert_output_contains "$SK_OUT" "error=a keyword must be one line" || ok=1

  run_sk --bogus foo
  expect_rc 3 "unknown option" || ok=1
  assert_output_contains "$SK_OUT" "error=unknown option: --bogus" || ok=1

  run_sk --max-files x foo
  expect_rc 3 "--max-files x" || ok=1
  run_sk --max-lines "" foo
  expect_rc 3 "--max-lines ''" || ok=1
  run_sk foo --knowledge
  expect_rc 3 "--knowledge without a value" || ok=1
  assert_output_not_contains "$SK_OUT" "[K]" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 13: one search procedure for every caller ---

test_call_sites() {
  local test_name="search: every step that asks 'is it already written' calls the script"
  setup_test_env "$test_name"
  local ok=0 f

  # The four places named when the script was introduced, plus the two other
  # steps that ask the same question.
  for f in \
    "$FW/agents/kaizen-learning-reflector.md" \
    "$FW/agents/kaizen-learning-verifier.md" \
    "$FW/skills/kaizen-update-docs/SKILL.md" \
    "$FW/commands/kaizen-suggest-next.md" \
    "$FW/agents/kaizen-learning-auditor.md" \
    "$FW/skills/kaizen-editing-knowledge/SKILL.md"; do
    assert_file_contains "$f" 'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh"' \
      "${f#"$FW"/} should call kaizen-search-knowledge.sh" || ok=1
    # ... and points at the one place that says how to read a 0.
    assert_file_contains "$f" '`.claude/skills/kaizen-reflect-learning/CRITERIA.md § knowledge/ の検索方法`' \
      "${f#"$FW"/} should refer to the search section of CRITERIA.md" || ok=1
  done
  if ! bash "$BIN/kaizen-extract-section.sh" "$FW/skills/kaizen-reflect-learning/CRITERIA.md" \
       'knowledge/ の検索方法' > /dev/null 2>&1; then
    echo "  FAIL: CRITERIA.md has no section 'knowledge/ の検索方法' (the callers refer to it)"
    ok=1
  fi

  # Every form with a word to fill in has `--` before it: a word that starts
  # with `-` was read as an option again and again, and nothing was searched.
  local forms
  forms="$(grep -rnE 'kaizen-search-knowledge\.sh" .*<(keyword|kw|語|識別語|キーワード)>' "$FW" || true)"
  if [ "$(grep -c . <<<"$forms")" -lt 10 ]; then
    echo "  FAIL: expected at least 10 forms with a word to fill in, got:"; printf '%s\n' "$forms" | sed 's/^/    | /'
    ok=1
  fi
  forms="$(grep -vE "kaizen-search-knowledge\.sh\" [^\`]*-- '?<" <<<"$forms" || true)"
  if [ -n "$forms" ]; then
    echo "  FAIL: a form without -- before the word:"; printf '%s\n' "$forms" | cut -c1-200 | sed 's/^/    | /'
    ok=1
  fi

  # The criteria explain the command and what a 0 can mean besides absence.
  local criteria="$FW/skills/kaizen-reflect-learning/CRITERIA.md"
  assert_file_contains "$criteria" 'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh"' || ok=1
  assert_file_contains "$criteria" 'パスは `[H]`・`[R]` も同じ形で、プロジェクトルートからそのまま Read や `kaizen-extract-section.sh` に渡せる。配布物は `.claude/...` と出る' \
    "the criteria say that a printed path opens as it is" || ok=1
  local mode
  while IFS= read -r mode; do
    assert_file_contains "$criteria" "$mode" "CRITERIA.md should list the failure mode: $mode" || ok=1
  done <<'EOF'
**symlink の取りこぼし**
**走査範囲の不足**
**表記揺れ**
**実装形式を仮定した検索語**
**探索ファイルの絞りすぎ**
**Markdown の装飾が語の途中に入る**
**`head -N` による打ち切り**
**検索コマンド自体の失敗**
EOF

  # A cut [H] list has two answers, and which one depends on what the search
  # is for: a search that has to read every hit loses hits when its words are
  # narrowed. The row names both notes of the script and both options.
  local row7
  row7="$(grep -F '| 7 | **`head -N` による打ち切り**' "$criteria" || true)"
  assert_output_contains "$row7" '`the first N of M files`' || ok=1
  assert_output_contains "$row7" '`more line(s)`' || ok=1
  assert_output_contains "$row7" '（`more section(s)`。上げるのは `--max-sections`）' || ok=1
  assert_output_contains "$row7" "切れたときの対処は、検索の目的で分ける" || ok=1
  assert_output_contains "$row7" "記述が 1 つ見つかれば足りる検索は、語を絞って再実行する" || ok=1
  assert_output_contains "$row7" "ヒットした行をすべて読む検索" || ok=1
  assert_output_contains "$row7" '語を絞らず、`--max-files`・`--max-lines` を上げて再実行する' || ok=1
  # The notes the row quotes are the ones the script prints.
  assert_file_contains "$BIN/kaizen-search-knowledge.sh" 'narrow the keywords, or raise --max-files' || ok=1
  assert_file_contains "$BIN/kaizen-search-knowledge.sh" 'more line(s) (raise --max-lines)' || ok=1
  assert_file_contains "$BIN/kaizen-search-knowledge.sh" 'more section(s) (narrow the keywords, or raise --max-sections)' || ok=1
  # The criteria say what [R] is, and what it does not show.
  local row_r
  row_r="$(grep -F '| `[R]` |' "$criteria" || true)"
  assert_output_contains "$row_r" "「書かれていない」と言えるのは、読んだ節の範囲だけである" || ok=1
  assert_output_contains "$row_r" "一覧が出たことは、読んだことではない" || ok=1

  # No caller keeps its own recipe for the same search.
  local hits
  hits="$(grep -rnF -e '"$(readlink -f knowledge)/"' -e '"$(readlink -f knowledge)" --exclude-dir' "$FW" || true)"
  if [ -n "$hits" ]; then
    echo "  FAIL: a hand-written search of the knowledge directory remains:"
    printf '%s\n' "$hits" | sed 's/^/    /'
    ok=1
  fi
  hits="$(grep -nF 'grep -rln' "$FW/commands/kaizen-suggest-next.md" || true)"
  if [ -n "$hits" ]; then
    echo "  FAIL: kaizen-suggest-next.md still carries its own grep: $hits"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run all tests ---

echo "=== kaizen-search-knowledge.sh tests ==="
echo ""

test_basic
test_projects_excluded
test_fixed_string
test_keywords_and_zero
test_limits
test_sections
test_clip
test_uncommitted
test_also
test_links_met_on_the_way
test_paths_open
test_partial
test_unreadable_file
test_broken_grep
test_usage_errors
test_call_sites

print_results
