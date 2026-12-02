#!/bin/bash
# Tests for tests/helper.sh: what a failed assertion prints.
# Usage: bash tests/test_helper.sh
#
# A failed assertion names the line of the test it stands on and shows the output
# it looked at. The same assertion often appears several times in one test, and
# a failure that happens once in many runs cannot be asked again.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

# A script that sources the helper, fails on known lines, and is run apart —
# its FAIL lines must not count as failures of this file.
write_probe() {
  cat > "$1" <<EOF
#!/bin/bash
source "$KAIZEN_CLI_DIR/tests/helper.sh"
OUT="alpha
beta"
has() { assert_output_contains "\$OUT" "\$1" "\${2:-output should contain '\$1'}"; }
hasnt() { assert_output_not_contains "\$OUT" "\$1"; }
test_scene() {
  has "alpha" || true
  has "gamma" || true
  has "gamma" || true
  hasnt "beta" || true
  assert_output_contains "\$OUT" "delta" || true
}
test_scene
assert_file_contains "\$0" "no such text in this file, split on purpose: ga""mma-delta" || true
OUT="other"
has "gamma" "with a message" || true
EOF
}

test_failed_assertion_names_its_line() {
  local test_name="helper: a failed assertion names the line it stands on"
  setup_test_env "$test_name"
  local ok=0 probe="$TEST_HOME/probe.sh" out

  write_probe "$probe"
  out=$(bash "$probe" 2>&1) || true

  # Lines of the probe (read from a run, not counted by hand): has "gamma" on 9 and 10,
  # hasnt on 11, the direct call on 12, the top-level call on 15, the last has on 17.
  assert_output_contains "$out" "FAIL: output should contain 'gamma' (probe.sh:9)" || ok=1
  assert_output_contains "$out" "FAIL: output should contain 'gamma' (probe.sh:10)" || ok=1
  assert_output_contains "$out" "FAIL: Output should not contain 'beta' (probe.sh:11)" || ok=1
  assert_output_contains "$out" "FAIL: Output should contain 'delta' (probe.sh:12)" || ok=1
  assert_output_contains "$out" "(probe.sh:15)" "an assertion at the top level names its line too" || ok=1
  assert_output_contains "$out" "FAIL: with a message (probe.sh:17)" || ok=1
  assert_output_not_contains "$out" "probe.sh:8)" "an assertion that passed prints nothing" || ok=1
  assert_output_not_contains "$out" "probe.sh:5)" "the line of the one-line wrapper is not the place" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

test_failed_assertion_shows_the_output_once() {
  local test_name="helper: a failed assertion shows the output it looked at, once per output"
  setup_test_env "$test_name"
  local ok=0 probe="$TEST_HOME/probe.sh" out n

  write_probe "$probe"
  out=$(bash "$probe" 2>&1) || true

  n=$(grep -cxF "    | alpha" <<<"$out" || true)
  if [ "$n" -ne 1 ]; then
    echo "  FAIL: the first output should be shown once for its four failures, got $n"
    ok=1
  fi
  assert_output_contains "$out" "    | beta" || ok=1
  n=$(grep -cxF "    | other" <<<"$out" || true)
  if [ "$n" -ne 1 ]; then
    echo "  FAIL: a new output should be shown again, got $n"
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

echo "=== helper.sh tests ==="
echo ""

test_failed_assertion_names_its_line
test_failed_assertion_shows_the_output_once

print_results
