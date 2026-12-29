#!/bin/bash
# Tests for framework/bin/kaizen-init.sh
# Usage: bash tests/test_kaizen_init.sh
#
# Runs in isolated temp directories — does not affect the real environment.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

KAIZEN_INIT="$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh"

# --- Test 1: verify normal case ---

test_verify_ok() {
  local test_name="verify: normal case (status=ok with registries)"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default"
  local output
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify) || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "registries=default" \
    "registries should list 'default'" || ok=1
  assert_output_contains "$output" "[kaizen-verify]" \
    "Output should have opening tag" || ok=1
  assert_output_contains "$output" "[/kaizen-verify]" \
    "Output should have closing tag" || ok=1
  assert_output_contains "$output" "kaizen_cli_dir=" \
    "Output should include kaizen_cli_dir" || ok=1
  assert_output_contains "$output" "template_dir=" \
    "Output should include template_dir" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: verify KAIZEN_KNOWLEDGE_DIR unset ---

test_verify_knowledge_dir_unset() {
  local test_name="verify: KAIZEN_KNOWLEDGE_DIR not set"
  setup_test_env "$test_name"
  local ok=0

  local output exit_code=0
  output=$(unset KAIZEN_KNOWLEDGE_DIR; bash "$KAIZEN_INIT" verify 2>&1) || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "status=error" \
    "status should be error" || ok=1
  assert_output_contains "$output" "KAIZEN_KNOWLEDGE_DIR is not set" \
    "error message should mention unset var" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: verify KAIZEN_KNOWLEDGE_DIR directory missing ---

test_verify_knowledge_dir_missing() {
  local test_name="verify: KAIZEN_KNOWLEDGE_DIR directory does not exist"
  setup_test_env "$test_name"
  local ok=0

  local output exit_code=0
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR/nonexistent" bash "$KAIZEN_INIT" verify 2>&1) || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "status=error" \
    "status should be error" || ok=1
  assert_output_contains "$output" "directory does not exist" \
    "error should mention directory does not exist" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: verify with 0 registries ---

test_verify_no_registries() {
  local test_name="verify: 0 registries (empty knowledge dir)"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify) || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok even with 0 registries" || ok=1
  assert_output_contains "$output" "registries=" \
    "registries key should exist" || ok=1
  # Ensure registries value is empty (no names after =)
  if grep -q 'registries=.' <<<"$output"; then
    echo "  FAIL: registries should be empty, got: $(echo "$output" | grep 'registries=')"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: verify with multiple registries ---

test_verify_multiple_registries() {
  local test_name="verify: multiple registries"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default" "$TEST_KNOWLEDGE_DIR/work"
  local output
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify) || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  # Check both registries are listed (order may vary)
  local reg_line
  reg_line=$(echo "$output" | grep '^registries=')
  if ! grep -q "default" <<<"$reg_line"; then
    echo "  FAIL: registries should include 'default'"
    ok=1
  fi
  if ! grep -q "work" <<<"$reg_line"; then
    echo "  FAIL: registries should include 'work'"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: root directory does not leak into registries (Issue #26 regression) ---

test_verify_no_root_dir_leak() {
  local test_name="verify: root directory not in registries (Issue #26)"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default"
  # Place a regular file in knowledge dir (should not appear as registry)
  touch "$TEST_KNOWLEDGE_DIR/somefile.txt"

  local output
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify) || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  # registries should only contain 'default', not the knowledge dir itself or files
  local reg_line
  reg_line=$(echo "$output" | grep '^registries=')
  if [ "$reg_line" != "registries=default" ]; then
    echo "  FAIL: registries should be exactly 'default', got: $reg_line"
    ok=1
  fi
  # Ensure knowledge dir basename does not appear in registries
  local kdir_basename
  kdir_basename=$(basename "$TEST_KNOWLEDGE_DIR")
  assert_output_not_contains "$reg_line" "$kdir_basename" \
    "Root knowledge dir name should not appear in registries" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: invalid subcommand ---

test_invalid_subcommand() {
  local test_name="invalid subcommand exits with code 2"
  setup_test_env "$test_name"
  local ok=0

  local exit_code=0
  bash "$KAIZEN_INIT" foobar 2>/dev/null || exit_code=$?

  if [ "$exit_code" -ne 2 ]; then
    echo "  FAIL: exit code should be 2, got $exit_code"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: list-registries with argument ---

test_list_registries_with_arg() {
  local test_name="list-registries: argument specifies directory"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default" "$TEST_KNOWLEDGE_DIR/work"
  local output
  output=$(bash "$KAIZEN_INIT" list-registries "$TEST_KNOWLEDGE_DIR") || ok=1

  local line_count
  line_count=$(echo "$output" | wc -l)
  if [ "$line_count" -ne 2 ]; then
    echo "  FAIL: expected 2 lines, got $line_count"
    ok=1
  fi
  if ! grep -qx "default" <<<"$output"; then
    echo "  FAIL: output should contain line 'default'"
    ok=1
  fi
  if ! grep -qx "work" <<<"$output"; then
    echo "  FAIL: output should contain line 'work'"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: list-registries env var fallback ---

test_list_registries_env_fallback() {
  local test_name="list-registries: env var fallback when no argument"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default"
  local output
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" list-registries) || ok=1

  if ! grep -qx "default" <<<"$output"; then
    echo "  FAIL: output should contain line 'default'"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10: list-registries with 0 registries ---

test_list_registries_empty() {
  local test_name="list-registries: 0 registries returns empty output"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR"
  local output exit_code=0
  output=$(bash "$KAIZEN_INIT" list-registries "$TEST_KNOWLEDGE_DIR") || exit_code=$?

  if [ "$exit_code" -ne 0 ]; then
    echo "  FAIL: exit code should be 0, got $exit_code"
    ok=1
  fi
  if [ -n "$output" ]; then
    echo "  FAIL: output should be empty, got: $output"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11: list-registries directory does not exist ---

test_list_registries_dir_missing() {
  local test_name="list-registries: nonexistent directory returns error"
  setup_test_env "$test_name"
  local ok=0

  local output exit_code=0
  output=$(bash "$KAIZEN_INIT" list-registries "$TEST_KNOWLEDGE_DIR/nonexistent" 2>&1) || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "Directory does not exist" \
    "error should mention directory does not exist" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 12: list-registries excludes files (Issue #26 parity) ---

test_list_registries_no_files() {
  local test_name="list-registries: files are not listed (Issue #26 parity)"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default"
  touch "$TEST_KNOWLEDGE_DIR/somefile.txt"
  local output
  output=$(bash "$KAIZEN_INIT" list-registries "$TEST_KNOWLEDGE_DIR") || ok=1

  if [ "$output" != "default" ]; then
    echo "  FAIL: output should be exactly 'default', got: $output"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 13: list-registries no arg and no env var ---

test_list_registries_no_arg_no_env() {
  local test_name="list-registries: no argument and no env var returns error"
  setup_test_env "$test_name"
  local ok=0

  local exit_code=0
  (unset KAIZEN_KNOWLEDGE_DIR; bash "$KAIZEN_INIT" list-registries) 2>/dev/null || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 14: validate-registry-name valid names ---

test_validate_registry_name_valid() {
  local test_name="validate-registry-name: valid names accepted"
  setup_test_env "$test_name"
  local ok=0

  for name in "default" "work" "client-x" "a" "123" "a1-b2"; do
    local exit_code=0
    bash "$KAIZEN_INIT" validate-registry-name "$name" 2>/dev/null || exit_code=$?
    if [ "$exit_code" -ne 0 ]; then
      echo "  FAIL: '$name' should be valid, got exit code $exit_code"
      ok=1
    fi
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 15: validate-registry-name invalid names ---

test_validate_registry_name_invalid() {
  local test_name="validate-registry-name: invalid names rejected"
  setup_test_env "$test_name"
  local ok=0

  for name in "-leading" "UPPER" "has space" "under_score" ".dot" "日本語"; do
    local exit_code=0
    bash "$KAIZEN_INIT" validate-registry-name "$name" 2>/dev/null || exit_code=$?
    if [ "$exit_code" -ne 1 ]; then
      echo "  FAIL: '$name' should be invalid (exit 1), got exit code $exit_code"
      ok=1
    fi
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 16: validate-registry-name no argument ---

test_validate_registry_name_no_arg() {
  local test_name="validate-registry-name: no argument returns exit 2"
  setup_test_env "$test_name"
  local ok=0

  local exit_code=0
  bash "$KAIZEN_INIT" validate-registry-name 2>/dev/null || exit_code=$?
  if [ "$exit_code" -ne 2 ]; then
    echo "  FAIL: exit code should be 2, got $exit_code"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 17: validate-registry-name stderr message ---

test_validate_registry_name_error_message() {
  local test_name="validate-registry-name: error message on invalid name"
  setup_test_env "$test_name"
  local ok=0

  local output
  output=$(bash "$KAIZEN_INIT" validate-registry-name "INVALID" 2>&1) || true
  assert_output_contains "$output" "Registry name must match" \
    "stderr should contain validation rule" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 18: validate-project-id valid IDs ---

test_validate_project_id_valid() {
  local test_name="validate-project-id: valid IDs accepted"
  setup_test_env "$test_name"
  local ok=0

  for id in "my-app" "client-x" "kaizen-cli" "a1-b2" "123"; do
    local exit_code=0
    bash "$KAIZEN_INIT" validate-project-id "$id" 2>/dev/null || exit_code=$?
    if [ "$exit_code" -ne 0 ]; then
      echo "  FAIL: '$id' should be valid, got exit code $exit_code"
      ok=1
    fi
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 19: validate-project-id invalid IDs ---

test_validate_project_id_invalid() {
  local test_name="validate-project-id: invalid IDs rejected"
  setup_test_env "$test_name"
  local ok=0

  for id in "-leading" "UPPER" "has space" "under_score" ".dot" "日本語"; do
    local exit_code=0
    bash "$KAIZEN_INIT" validate-project-id "$id" 2>/dev/null || exit_code=$?
    if [ "$exit_code" -ne 1 ]; then
      echo "  FAIL: '$id' should be invalid (exit 1), got exit code $exit_code"
      ok=1
    fi
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 20: validate-project-id generic IDs ---
# Note: 'work' is a valid *registry* name (Test 14) but a generic *project* ID.
# The two validators intentionally diverge.

test_validate_project_id_generic() {
  local test_name="validate-project-id: generic IDs return exit 3"
  setup_test_env "$test_name"
  local ok=0

  for id in "tmp" "work" "project" "test" "new" "app" "dev" "sandbox"; do
    local exit_code=0
    bash "$KAIZEN_INIT" validate-project-id "$id" 2>/dev/null || exit_code=$?
    if [ "$exit_code" -ne 3 ]; then
      echo "  FAIL: '$id' should be generic (exit 3), got exit code $exit_code"
      ok=1
    fi
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 21: validate-project-id no argument ---

test_validate_project_id_no_arg() {
  local test_name="validate-project-id: no argument returns exit 2"
  setup_test_env "$test_name"
  local ok=0

  local exit_code=0
  bash "$KAIZEN_INIT" validate-project-id 2>/dev/null || exit_code=$?
  if [ "$exit_code" -ne 2 ]; then
    echo "  FAIL: exit code should be 2, got $exit_code"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 22: validate-project-id stderr message ---

test_validate_project_id_error_message() {
  local test_name="validate-project-id: warning message on generic ID"
  setup_test_env "$test_name"
  local ok=0

  local output
  output=$(bash "$KAIZEN_INIT" validate-project-id "tmp" 2>&1) || true
  assert_output_contains "$output" "too generic" \
    "stderr should explain the ID is too generic" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 23: verify knowledge_git=no when not a git repo ---

test_verify_knowledge_git_no() {
  local test_name="verify: knowledge_git=no when not a git repo"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default"
  local output
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify) || ok=1

  assert_output_contains "$output" "knowledge_git=no" \
    "knowledge_git should be no for non-git directory" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 24: verify knowledge_git=yes when git initialized ---

test_verify_knowledge_git_yes() {
  local test_name="verify: knowledge_git=yes when git initialized"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/default"
  git -C "$TEST_KNOWLEDGE_DIR" init -q
  local output
  output=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify) || ok=1

  assert_output_contains "$output" "knowledge_git=yes" \
    "knowledge_git should be yes for git-initialized directory" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 25: verify tells whether the current directory is already initialized ---

# Both knowledge/ and docs/PROJECT_SUMMARY.md have to be there. The init skill
# stops after a link sync on "yes", so a wrong "yes" leaves a project half set up.
test_verify_initialized() {
  local test_name="verify: initialized=yes only with knowledge/ and docs/PROJECT_SUMMARY.md"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/project" output

  mkdir -p "$TEST_KNOWLEDGE_DIR/default" "$p"
  # expect_initialized <yes|no> <situation>
  expect_initialized() {
    output=$(cd "$p" && KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify) || ok=1
    assert_output_contains "$output" "initialized=$1" "$2: initialized should be $1" || ok=1
  }

  expect_initialized no "empty directory"

  mkdir "$p/docs"
  : > "$p/docs/PROJECT_SUMMARY.md"
  expect_initialized no "docs/ only (a fresh clone)"

  ln -s "$TEST_KNOWLEDGE_DIR/gone" "$p/knowledge"
  expect_initialized no "dangling knowledge link"

  rm "$p/knowledge"
  ln -s "$TEST_KNOWLEDGE_DIR/default" "$p/knowledge"
  expect_initialized yes "both present"

  rm "$p/docs/PROJECT_SUMMARY.md"
  expect_initialized no "knowledge/ only"

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 26: a place that cannot be read is not an empty one ---

test_out_of_sight() {
  local test_name="verify / list-registries: a directory that cannot be read is an error, not 'none'"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" mode out rc
  mkdir -p "$TEST_KNOWLEDGE_DIR/default" "$TEST_HOME/elsewhere" "$p/docs"
  echo "# S" > "$p/docs/PROJECT_SUMMARY.md"
  ln -s "$TEST_HOME/elsewhere" "$p/knowledge"
  cd "$p"
  chmod 000 "$TEST_KNOWLEDGE_DIR"
  if [ -r "$TEST_KNOWLEDGE_DIR" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
  else
    for mode in 000 444 311; do
      chmod "$mode" "$TEST_KNOWLEDGE_DIR"
      rc=0; out=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify 2>&1) || rc=$?
      [ "$rc" -eq 1 ] || { echo "  FAIL: verify, $mode: exit code $rc, expected 1"; ok=1; }
      assert_output_contains "$out" "status=error" "verify, $mode" || ok=1
      assert_output_contains "$out" "error=KAIZEN_KNOWLEDGE_DIR cannot be read: $TEST_KNOWLEDGE_DIR" "verify, $mode" || ok=1
      assert_output_not_contains "$out" "registries=" "verify, $mode: not an empty list" || ok=1
      rc=0; out=$(bash "$KAIZEN_INIT" list-registries "$TEST_KNOWLEDGE_DIR" 2>&1) || rc=$?
      [ "$rc" -eq 1 ] || { echo "  FAIL: list-registries, $mode: exit code $rc, expected 1"; ok=1; }
      assert_output_contains "$out" "Error: Directory cannot be read: $TEST_KNOWLEDGE_DIR" "$mode" || ok=1
    done
    chmod 755 "$TEST_KNOWLEDGE_DIR"

    for mode in 000 444; do
      chmod "$mode" docs
      rc=0; out=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify 2>&1) || rc=$?
      chmod 755 docs
      [ "$rc" -eq 1 ] || { echo "  FAIL: verify, docs/ $mode: exit code $rc, expected 1"; ok=1; }
      assert_output_contains "$out" "error=docs/ cannot be read" "verify, docs/ $mode" || ok=1
      assert_output_not_contains "$out" "initialized=" "docs/ $mode: that was not judged" || ok=1
    done
  fi
  chmod 755 "$TEST_KNOWLEDGE_DIR"
  out=$(KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" bash "$KAIZEN_INIT" verify 2>&1) || ok=1
  assert_output_contains "$out" "registries=default" "readable again" || ok=1
  assert_output_contains "$out" "initialized=yes" "readable again" || ok=1
  cd "$KAIZEN_CLI_DIR"

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 27: the language of each registry ---

test_verify_registry_lang() {
  local test_name="verify: the language of each registry, and why it is not what .lang says"
  setup_test_env "$test_name"
  local ok=0 out k="$TEST_KNOWLEDGE_DIR"
  mkdir -p "$k/a-en" "$k/b-ja" "$k/c-none" "$k/d-other" "$k/e-empty" "$k/f-crlf" "$k/g-path"
  echo en > "$k/a-en/.lang"
  echo ja > "$k/b-ja/.lang"
  echo fr > "$k/d-other/.lang"
  : > "$k/e-empty/.lang"
  printf 'ja\r\n' > "$k/f-crlf/.lang"
  echo ../templates/ja > "$k/g-path/.lang"
  out=$(KAIZEN_KNOWLEDGE_DIR="$k" bash "$KAIZEN_INIT" verify) || ok=1
  local got want
  got="$(grep '^registry: ' <<<"$out" || true)"
  want="registry: a-en lang=en
registry: b-ja lang=ja
registry: c-none lang=en (no .lang)
registry: d-other lang=en (no templates for the language in .lang: 'fr')
registry: e-empty lang=en (no templates for the language in .lang: '')
registry: f-crlf lang=ja
registry: g-path lang=en (no templates for the language in .lang: '../templates/ja')"
  if [ "$got" != "$want" ]; then echo "  FAIL: unexpected lines:"; echo "$got"; ok=1; fi

  # Not read is not `en`, and the other registries are still listed.
  chmod 000 "$k/b-ja/.lang" "$k/a-en"
  if [ -r "$k/b-ja/.lang" ]; then
    echo "  (skipped: cannot create an unreadable file here, e.g. running as root)"
  else
    out=$(KAIZEN_KNOWLEDGE_DIR="$k" bash "$KAIZEN_INIT" verify) || ok=1
    assert_output_contains "$out" "registry: a-en lang=unknown (.lang cannot be read" "a closed registry" || ok=1
    assert_output_contains "$out" "registry: b-ja lang=unknown (.lang cannot be read" "a closed file" || ok=1
    assert_output_contains "$out" "registry: f-crlf lang=ja" "the others" || ok=1
  fi
  chmod 755 "$k/a-en"; chmod 644 "$k/b-ja/.lang"

  # No registry: no line.
  mkdir -p "$TEST_HOME/none"
  out=$(KAIZEN_KNOWLEDGE_DIR="$TEST_HOME/none" bash "$KAIZEN_INIT" verify) || ok=1
  assert_output_contains "$out" "status=ok" || ok=1
  assert_output_not_contains "$out" "registry: " "no registry, no line" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run all tests ---

echo "=== kaizen-init.sh tests ==="
echo ""

test_verify_ok
test_verify_knowledge_dir_unset
test_verify_knowledge_dir_missing
test_verify_no_registries
test_verify_multiple_registries
test_verify_no_root_dir_leak
test_invalid_subcommand
test_list_registries_with_arg
test_list_registries_env_fallback
test_list_registries_empty
test_list_registries_dir_missing
test_list_registries_no_files
test_list_registries_no_arg_no_env
test_validate_registry_name_valid
test_validate_registry_name_invalid
test_validate_registry_name_no_arg
test_validate_registry_name_error_message
test_validate_project_id_valid
test_validate_project_id_invalid
test_validate_project_id_generic
test_validate_project_id_no_arg
test_validate_project_id_error_message
test_verify_knowledge_git_no
test_verify_knowledge_git_yes
test_verify_initialized
test_out_of_sight
test_verify_registry_lang

print_results
