#!/bin/bash
# Tests for tests/run_all.sh: what it reports when the files run at the same time.
# Usage: bash tests/test_run_all.sh
#
# A copy of the runner is put beside small test files made here. A run in which
# a file failed, or left no exit code, must never be reported as a pass.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

# make_file <name> <body> — a test file beside the copy of the runner
make_file() {
  [ -f "$TEST_HOME/t/run_all.sh" ] || { mkdir -p "$TEST_HOME/t"; cp "$SCRIPT_DIR/run_all.sh" "$TEST_HOME/t/"; }
  printf '%s\n' "$2" > "$TEST_HOME/t/$1"
}

test_totals_and_order() {
  local test_name="run_all: totals are added up and the output keeps the order of the names"
  setup_test_env "$test_name"
  local ok=0 jobs out code order

  # The first file ends last: the order must not be the order of ending.
  make_file test_a.sh 'sleep 1; echo "=== Results: 2 passed, 0 failed ==="'
  make_file test_b.sh 'echo "=== Results: 3 passed, 0 failed ==="'
  for jobs in 1 3; do
    code=0
    out=$(KAIZEN_TEST_JOBS=$jobs bash "$TEST_HOME/t/run_all.sh" 2>&1) || code=$?
    [ "$code" -eq 0 ] || { echo "  FAIL: jobs=$jobs: exit code $code"; ok=1; }
    assert_output_contains "$out" "=== Total: 5 passed, 0 failed ===" || ok=1
    order=$(sed -n 's/^Running: //p' <<<"$out" | tr '\n' ' ')
    [ "$order" = "test_a.sh test_b.sh " ] || { echo "  FAIL: jobs=$jobs: order: $order"; ok=1; }
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_files_run_at_the_same_time() {
  local test_name="run_all: the files run at the same time"
  setup_test_env "$test_name"
  local ok=0 out code=0

  # Each file waits until the other one has started: one at a time, the first one fails.
  local wait_for='touch "$0.up"; for i in 1 2 3 4 5 6 7 8 9 10; do [ -f "$OTHER.up" ] && exit 0; sleep 1; done; exit 1'
  make_file test_a.sh "OTHER=\"\${0%_a.sh}_b.sh\"; $wait_for"
  make_file test_b.sh "OTHER=\"\${0%_b.sh}_a.sh\"; $wait_for"
  out=$(KAIZEN_TEST_JOBS=2 bash "$TEST_HOME/t/run_all.sh" 2>&1) || code=$?
  [ "$code" -eq 0 ] || { echo "  FAIL: exit code $code"; ok=1; }
  assert_output_not_contains "$out" "Failed files:" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_a_failure_is_not_lost() {
  local test_name="run_all: a failed or killed file fails the run and is named"
  setup_test_env "$test_name"
  local ok=0 out code=0

  make_file test_a.sh 'echo "=== Results: 1 passed, 1 failed ==="; exit 1'
  make_file test_b.sh 'echo "=== Results: 4 passed, 0 failed ==="'
  # No Results line, no exit code: the file takes its parent shell down with it.
  make_file test_c.sh 'kill -9 $PPID; exit 0'
  out=$(KAIZEN_TEST_JOBS=2 bash "$TEST_HOME/t/run_all.sh" 2>&1) || code=$?
  [ "$code" -eq 1 ] || { echo "  FAIL: exit code $code, expected 1"; ok=1; }
  assert_output_contains "$out" "- test_a.sh (exit code: 1)" || ok=1
  assert_output_contains "$out" "- test_c.sh (exit code: not recorded)" || ok=1
  assert_output_not_contains "$out" "- test_b.sh" || ok=1

  code=0
  out=$(KAIZEN_TEST_JOBS=0 bash "$TEST_HOME/t/run_all.sh" 2>&1) || code=$?
  [ "$code" -eq 2 ] || { echo "  FAIL: KAIZEN_TEST_JOBS=0: exit code $code, expected 2"; ok=1; }

  teardown_test_env
  record_result "$test_name" "$ok"
}

echo "=== run_all.sh tests ==="
echo ""

test_totals_and_order
test_files_run_at_the_same_time
test_a_failure_is_not_lost

print_results
