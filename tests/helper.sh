#!/bin/bash
# Shared test helpers for kaizen-cli tests
#
# Usage: source "$(cd "$(dirname "$0")" && pwd)/helper.sh"
#
# Provides:
#   - setup_test_env / teardown_test_env
#   - assert_file_exists / assert_file_not_exists
#   - assert_file_contains (fixed string) / assert_file_matches (regex)
#   - assert_output_contains / assert_output_not_contains
#   - assert_one_line (for a helper of a test file that runs grep on a pattern itself)
#   - record_result / print_results
#   - SCRIPT_DIR, KAIZEN_CLI_DIR, PASS, FAIL, ERRORS

set -euo pipefail

# Guard: this file must be sourced, not executed directly.
# Exit 0 so that "bash tests/test_*.sh" glob expansion skips it gracefully.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  exit 0
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[1]}")" && pwd)"
KAIZEN_CLI_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PASS=0
FAIL=0
ERRORS=""

# --- Setup / Teardown ---

setup_test_env() {
  local test_name="$1"
  TEST_HOME="$(mktemp -d)"
  TEST_KNOWLEDGE_DIR="$TEST_HOME/kaizen-knowledge"
  TEST_BASHRC="$TEST_HOME/.bashrc"
  touch "$TEST_BASHRC"
  # Clear inherited KAIZEN_KNOWLEDGE_DIR so tests never pick up the developer's
  # real environment. Tests that need it pass it explicitly on the command line.
  unset KAIZEN_KNOWLEDGE_DIR
  export GIT_AUTHOR_NAME="kaizen-test"
  export GIT_AUTHOR_EMAIL="test@kaizen-cli"
  export GIT_COMMITTER_NAME="kaizen-test"
  export GIT_COMMITTER_EMAIL="test@kaizen-cli"
  echo "--- [$test_name] ---"
}

teardown_test_env() {
  rm -rf "$TEST_HOME"
}

# --- Assertions ---

# _assert_where — "(test_x.sh:214)": where the failed assertion stands in the test
# (the call inside a test_* function or at the top level, not the line of a
# one-line wrapper such as has()). The same assertion often appears several
# times in one test, and the message alone does not say which one failed.
_assert_where() {
  local i=1
  while [ "$i" -lt "${#FUNCNAME[@]}" ]; do
    case "${FUNCNAME[$((i + 1))]:-main}" in
      test_*|main|source)
        local src="${BASH_SOURCE[$((i + 1))]:-$0}"
        echo "(${src##*/}:${BASH_LINENO[$i]})"
        return 0 ;;
    esac
    i=$((i + 1))
  done
}

# _assert_dump <output> — print the output a failed assertion looked at, once
# per output. A failure that happens once in many runs cannot be asked again.
_assert_dump() {
  if [ -n "${_ASSERT_DUMPED+x}" ] && [ "$1" = "$_ASSERT_DUMPED" ]; then return 0; fi
  _ASSERT_DUMPED="$1"
  sed 's/^/    | /' <<<"$1"
}

# assert_one_line <pattern> — refuse a pattern with a newline in it. grep reads
# such a pattern as one pattern per line and matches when any one of them does:
# a recipe of three lines, checked as one string, passes with two of them broken.
# An assertion that hands a pattern to grep calls this first.
assert_one_line() {
  case "$1" in
    *$'\n'*)
      echo "  FAIL: the pattern has a newline in it, and grep matches when any one of its lines does — pass one line at a time: '${1%%$'\n'*}' … $(_assert_where)"
      return 1 ;;
  esac
}

assert_file_exists() {
  local file="$1"
  local msg="${2:-File should exist: $file}"
  if [ -f "$file" ]; then
    return 0
  else
    echo "  FAIL: $msg $(_assert_where)"
    return 1
  fi
}

# assert_file_contains <file> <fixed string> [message]
# Fixed-string match: the strings checked are mostly Markdown and paths, where
# `*`, `.`, `[` are literal. Read as a regular expression, `**bold**` matches
# text without the emphasis, and the assertion passes when it should not.
assert_file_contains() {
  local file="$1"
  local pattern="$2"
  local msg="${3:-File $file should contain '$pattern'}"
  assert_one_line "$pattern" || return 1
  if grep -qF -- "$pattern" "$file" 2>/dev/null; then
    return 0
  else
    echo "  FAIL: $msg $(_assert_where)"
    return 1
  fi
}

# assert_file_matches <file> <basic regular expression> [message]
# For the cases that need an anchor or a wildcard (e.g. "^name:").
assert_file_matches() {
  local file="$1"
  local pattern="$2"
  local msg="${3:-File $file should match '$pattern'}"
  assert_one_line "$pattern" || return 1
  if grep -q -- "$pattern" "$file" 2>/dev/null; then
    return 0
  else
    echo "  FAIL: $msg $(_assert_where)"
    return 1
  fi
}

assert_file_not_exists() {
  local file="$1"
  local msg="${2:-File should not exist: $file}"
  if [ ! -f "$file" ]; then
    return 0
  else
    echo "  FAIL: $msg $(_assert_where)"
    return 1
  fi
}

assert_output_contains() {
  local output="$1"
  local pattern="$2"
  local msg="${3:-Output should contain '$pattern'}"
  assert_one_line "$pattern" || return 1
  if grep -qF -- "$pattern" <<<"$output"; then
    return 0
  else
    echo "  FAIL: $msg $(_assert_where)"
    _assert_dump "$output"
    return 1
  fi
}

assert_output_not_contains() {
  local output="$1"
  local pattern="$2"
  local msg="${3:-Output should not contain '$pattern'}"
  assert_one_line "$pattern" || return 1
  if grep -qF -- "$pattern" <<<"$output"; then
    echo "  FAIL: $msg $(_assert_where)"
    _assert_dump "$output"
    return 1
  else
    return 0
  fi
}

# --- Result tracking ---

record_result() {
  local test_name="$1"
  local exit_code="$2"
  if [ "$exit_code" -eq 0 ]; then
    PASS=$((PASS + 1))
    echo "  PASS"
  else
    FAIL=$((FAIL + 1))
    ERRORS="$ERRORS\n  - $test_name"
  fi
}

print_results() {
  echo ""
  echo "=== Results: $PASS passed, $FAIL failed ==="
  if [ "$FAIL" -gt 0 ]; then
    echo -e "Failed tests:$ERRORS"
    exit 1
  fi
}
