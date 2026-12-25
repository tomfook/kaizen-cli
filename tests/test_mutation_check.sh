#!/bin/bash
# Tests for tests/mutation_check.py: what counts as "detected".
# Usage: bash tests/test_mutation_check.sh
#
# A copy of the tool is put into a small repository made here, whose one script
# is checked by one test file.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

if ! command -v python3 >/dev/null 2>&1; then
  echo "=== mutation_check.py tests ==="
  echo "(skipped: python3 not available)"
  print_results
  exit 0
fi

# make_repo — $REPO: x.sh prints two lines; its test checks only the first one.
make_repo() {
  REPO="$TEST_HOME/repo"
  mkdir -p "$REPO/tests"
  cp "$SCRIPT_DIR/mutation_check.py" "$SCRIPT_DIR/helper.sh" "$REPO/tests/"
  printf 'echo first\necho second\n' > "$REPO/x.sh"
  cat > "$REPO/tests/test_x.sh" <<'EOT'
source "$(cd "$(dirname "$0")" && pwd)/helper.sh"
out="$(bash "$KAIZEN_CLI_DIR/x.sh")"
code=0; assert_output_contains "$out" first || code=1
record_result "the first line" "$code"
[ ! -f "$KAIZEN_CLI_DIR/stop" ] || exit 1
record_result "always" 0
print_results
EOT
  git -C "$REPO" init -q
  git -C "$REPO" add -A
  git -C "$REPO" commit -q -m init
}

# run_mc <list> [test file...] — sets MC_OUT, MC_RC
run_mc() {
  printf '%s\n' "$1" > "$TEST_HOME/list"
  shift
  [ $# -gt 0 ] || set -- tests/test_x.sh
  MC_RC=0
  MC_OUT="$(python3 "$REPO/tests/mutation_check.py" "$TEST_HOME/list" "$@" 2>&1)" || MC_RC=$?
}

expect_rc() {
  [ "$MC_RC" -eq "$1" ] || { echo "  FAIL: $2: exit code $MC_RC, expected $1"; printf '%s\n' "$MC_OUT" | sed 's/^/    | /'; return 1; }
}
has() { assert_output_contains "$MC_OUT" "$@"; }
hasnt() { assert_output_not_contains "$MC_OUT" "$@"; }

test_verdicts() {
  local test_name="mutation: detected, missed, and the repository stays as it was"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  run_mc '[("one", "x.sh", "echo first", "echo 1st"), ("two", "x.sh", "echo second", "echo 2nd")]'
  expect_rc 1 "one is missed" || ok=1
  has "control: 2 passed, 0 failed" || ok=1
  has "detected     one — 1 of 2 failed: the first line" || ok=1
  has "MISSED       two — x.sh" || ok=1
  has "=== Mutations: 1 of 2 detected ===" || ok=1
  [ -z "$(git -C "$REPO" status --porcelain)" ] || { echo "  FAIL: the repository was changed"; ok=1; }

  run_mc '[("one", "x.sh", "echo first", "echo 1st")]'
  expect_rc 0 "all detected" || ok=1

  # What is tested is the working tree: a change and a new file that are not committed.
  printf 'echo first\necho third\n' > "$REPO/x.sh"
  printf 'new\n' > "$REPO/new.md"
  run_mc '[("three", "x.sh", "third", "3rd"), ("new", "new.md", "new", "old")]'
  expect_rc 1 "not committed yet" || ok=1
  has "MISSED       three" || ok=1
  has "MISSED       new" || ok=1

  # An empty old text adds a file, also in a folder that is not there yet.
  run_mc '[("stop", "stop", "", "x"), ("deep", "a/b/c.md", "", "x")]'
  expect_rc 1 "new files" || ok=1
  has "NOT JUDGED   stop" "the new file is in the copy" || ok=1
  has "MISSED       deep — a/b/c.md" || ok=1
  if [ -e "$REPO/stop" ] || [ -e "$REPO/a" ]; then echo "  FAIL: a new file was written to the repository"; ok=1; fi

  # A file deleted but not committed; a second test file, which sees the second line.
  rm "$REPO/new.md"
  printf 'x\n' > "$REPO/gone.md"
  git -C "$REPO" add gone.md
  rm "$REPO/gone.md"
  sed 's/" first /" third /; s/the first line/the third line/' "$REPO/tests/test_x.sh" > "$REPO/tests/test_y.sh"
  run_mc '[("three", "x.sh", "third", "3rd")]' tests/test_x.sh tests/test_y.sh
  expect_rc 0 "two test files" || ok=1
  has "control: 4 passed, 0 failed" || ok=1
  has "detected     three — 1 of 4 failed: the third line" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_broken_run_is_not_detected() {
  local test_name="mutation: a run that broke is not counted as detected"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  # Fewer tests ran, with a Results line that says one failed; no Results line
  # at all; a Results line without a failure and an exit code that is not 0.
  run_mc '[("fewer", "tests/test_x.sh", "record_result \"always\" 0\n", "FAIL=1; PASS=0\n"),
           ("cut off", "tests/test_x.sh", "print_results", "exit 1"),
           ("exit code", "tests/test_x.sh", "print_results", "print_results; exit 1")]'
  expect_rc 1 "not judged" || ok=1
  has "NOT JUDGED   fewer — tests/test_x.sh: 1 tests ran, 2 in the control" || ok=1
  has "NOT JUDGED   cut off — tests/test_x.sh: 0 Results lines, exit code 1" || ok=1
  has "NOT JUDGED   exit code — tests/test_x.sh: exit code 1 with 0 failed" || ok=1
  has "=== Mutations: 0 of 3 detected ===" || ok=1

  # An endless loop ends, and does not count either.
  sed 's/^TIMEOUT = 300 /TIMEOUT = 5 /' "$REPO/tests/mutation_check.py" > "$TEST_HOME/short.py"
  cp "$TEST_HOME/short.py" "$REPO/tests/mutation_check.py"
  run_mc '[("endless", "x.sh", "echo first", "while :; do sleep 1; done")]'
  expect_rc 1 "endless" || ok=1
  has "NOT JUDGED   endless — tests/test_x.sh: no end after 5 seconds" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_control() {
  local test_name="mutation: when the control fails, nothing is reported as detected"
  setup_test_env "$test_name"
  local ok=0
  make_repo

  printf 'echo zero\n' > "$REPO/x.sh"
  run_mc '[("one", "x.sh", "zero", "nil")]'
  expect_rc 2 "failing test" || ok=1
  has "error: the control (nothing broken) does not pass tests/test_x.sh: 1 passed, 1 failed: the first line" || ok=1
  hasnt "detected" || ok=1

  # The developer's own KAIZEN_* settings do not reach the tests.
  printf 'echo "first${KAIZEN_PROBE:+ set}"\n' > "$REPO/x.sh"
  sed 's/\[ ! -f .*/[ -z "${KAIZEN_PROBE:-}" ] || exit 1/' "$REPO/tests/test_x.sh" > "$REPO/tests/test_env.sh"
  export KAIZEN_PROBE=1
  run_mc '[("one", "x.sh", "first", "1st")]' tests/test_env.sh
  unset KAIZEN_PROBE
  expect_rc 0 "KAIZEN_ variables" || ok=1

  # Not a single test ran: every mutation would look like "all passed".
  printf 'echo "=== Results: 0 passed, 0 failed ==="\n' > "$REPO/tests/test_none.sh"
  run_mc '[("one", "x.sh", "first", "1st")]' tests/test_none.sh
  expect_rc 2 "no test ran" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_wrong_input() {
  local test_name="mutation: a wrong list or path stops the run before a test starts"
  setup_test_env "$test_name"
  local ok=0
  make_repo
  ln -s "$TEST_HOME/outside.txt" "$REPO/link.txt"
  printf 'text\n' > "$TEST_HOME/outside.txt"

  local good='("one", "x.sh", "echo first", "echo 1st")'
  run_mc "[$good, (\"gone\", \"x.sh\", \"no such text\", \"\")]"
  expect_rc 2 "old text not there" || ok=1
  has 'error: gone: the old text is 0 times in x.sh, not once' || ok=1
  hasnt "control:" || ok=1
  run_mc '[("both", "x.sh", "echo", "print")]'
  expect_rc 2 "old text twice" || ok=1
  has "both: the old text is 2 times in x.sh" || ok=1
  run_mc '[("empty", "x.sh", "", "a")]'
  expect_rc 2 "empty old text, and the file is there" || ok=1
  has "empty: an empty old text adds a file, and there is already something at x.sh" || ok=1
  run_mc '[("nothing", "new.sh", "", "")]'
  expect_rc 2 "a new file without text" || ok=1
  run_mc '[("out", "../new.sh", "", "a")]'
  expect_rc 2 "a new file outside" || ok=1
  has "out: outside the repository: ../new.sh" || ok=1
  run_mc '[("same", "x.sh", "echo first", "echo first")]'
  expect_rc 2 "nothing changes" || ok=1
  run_mc '[("path", "y.sh", "a", "b")]'
  expect_rc 2 "no such file" || ok=1
  # A link that leads out of the copy would write to the real file.
  run_mc '[("link", "link.txt", "text", "changed")]'
  expect_rc 2 "a link out of the copy" || ok=1
  [ "$(cat "$TEST_HOME/outside.txt")" = text ] || { echo "  FAIL: a file outside the copy was written"; ok=1; }

  # The path of the test written twice once made 10 of 10 look detected.
  run_mc "[$good]" tests/tests/test_x.sh
  expect_rc 2 "no such test file" || ok=1
  has "error: no such test file" || ok=1
  run_mc '[]'
  expect_rc 2 "an empty list" || ok=1
  run_mc '[("three", "x.sh", "a")]'
  expect_rc 2 "three fields" || ok=1
  run_mc '[print("ran")]'
  expect_rc 2 "code in the list" || ok=1
  has "error: the list is not a Python list of literals" || ok=1
  export KAIZEN_TEST_JOBS=0
  run_mc "[$good]"
  unset KAIZEN_TEST_JOBS
  expect_rc 2 "KAIZEN_TEST_JOBS=0" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

echo "=== mutation_check.py tests ==="
echo ""

test_verdicts
test_broken_run_is_not_detected
test_control
test_wrong_input

print_results
