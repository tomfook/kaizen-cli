#!/bin/bash
# Run all test files and aggregate results
# Usage: bash tests/run_all.sh
#        KAIZEN_TEST_JOBS=1 bash tests/run_all.sh   (one file at a time)
#
# The files run at the same time (as many as there are CPUs, at most 4): each
# works in its own temporary directory. The output is printed after all of them
# have ended, in the order of the file names.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TOTAL_PASS=0
TOTAL_FAIL=0
FAILED_FILES=""

JOBS="${KAIZEN_TEST_JOBS:-}"
if [ -z "$JOBS" ]; then
  JOBS="$(getconf _NPROCESSORS_ONLN 2>/dev/null)" || JOBS=1
  case "$JOBS" in ''|*[!0-9]*|0) JOBS=1 ;; esac
  [ "$JOBS" -le 4 ] || JOBS=4
fi
case "$JOBS" in
  *[!0-9]*|0) echo "error: KAIZEN_TEST_JOBS must be a positive number: $JOBS" >&2; exit 2 ;;
esac

OUT_DIR="$(mktemp -d)" || exit 2
trap 'rm -rf "$OUT_DIR"' EXIT

# The exit code goes to a file, so a test file that was never started, or was
# killed together with its shell, is told apart from one that passed.
for test_file in "$SCRIPT_DIR"/test_*.sh; do
  basename "$test_file"
done | xargs -n 1 -P "$JOBS" bash -c '
  code=0
  bash "$1/$3" > "$2/$3.out" 2>&1 || code=$?
  echo "$code" > "$2/$3.code"
' run_one "$SCRIPT_DIR" "$OUT_DIR"

for test_file in "$SCRIPT_DIR"/test_*.sh; do
  name="$(basename "$test_file")"
  echo ""
  echo "========================================"
  echo "Running: $name"
  echo "========================================"

  output=""
  [ ! -f "$OUT_DIR/$name.out" ] || output=$(cat "$OUT_DIR/$name.out")
  echo "$output"
  exit_code="not recorded"
  [ ! -s "$OUT_DIR/$name.code" ] || exit_code=$(cat "$OUT_DIR/$name.code")

  # Parse the Results line from output (POSIX-compatible, no grep -P)
  results_line=$(echo "$output" | sed -n 's/.*=== Results: \([0-9]* passed, [0-9]* failed\).*/\1/p' | tail -1)
  if [ -n "$results_line" ]; then
    pass=$(echo "$results_line" | sed 's/ .*//')
    fail=$(echo "$results_line" | sed 's/.*, //; s/ .*//')
    TOTAL_PASS=$((TOTAL_PASS + pass))
    TOTAL_FAIL=$((TOTAL_FAIL + fail))
  fi

  if [ "$exit_code" != "0" ]; then
    FAILED_FILES="$FAILED_FILES\n  - $name (exit code: $exit_code)"
  fi
done

echo ""
echo "========================================"
echo "=== Total: $TOTAL_PASS passed, $TOTAL_FAIL failed ==="
echo "========================================"

if [ -n "$FAILED_FILES" ]; then
  echo -e "Failed files:$FAILED_FILES"
  exit 1
fi
