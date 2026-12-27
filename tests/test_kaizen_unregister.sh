#!/bin/bash
# Tests for framework/bin/kaizen-unregister.sh
# Usage: bash tests/test_kaizen_unregister.sh
#
# Runs in isolated temp directories — does not affect the real environment.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

KAIZEN_UNREGISTER="$KAIZEN_CLI_DIR/framework/bin/kaizen-unregister.sh"

# --- Helper: create a test registry with sample data ---

create_test_registry() {
  local reg_dir="$1"
  mkdir -p "$reg_dir/projects/details"
  mkdir -p "$reg_dir/projects/learnings"
  cat > "$reg_dir/projects/INDEX.md" << 'HEREDOC'
# Project Registry

| ID | Project Name | Status | Keywords | Updated |
|----|--------------|--------|----------|---------|
| proj-a | Project A | developing | kw1 | 2026-01-01 |
| proj-b | Project B | planning | kw2 | 2026-02-01 |
HEREDOC
  echo "# Project A summary" > "$reg_dir/projects/details/proj-a.md"
  echo "# Project B summary" > "$reg_dir/projects/details/proj-b.md"
  echo "# Project A learnings" > "$reg_dir/projects/learnings/proj-a.md"
  echo "# Project B learnings" > "$reg_dir/projects/learnings/proj-b.md"
}

# --- Test 1: list normal case ---

test_list_ok() {
  local test_name="list: normal case returns project IDs"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(bash "$KAIZEN_UNREGISTER" list "$TEST_KNOWLEDGE_DIR") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "[kaizen-unregister-list]" \
    "Output should have opening tag" || ok=1
  assert_output_contains "$output" "[/kaizen-unregister-list]" \
    "Output should have closing tag" || ok=1
  assert_output_contains "$output" "proj-a" \
    "projects should contain proj-a" || ok=1
  assert_output_contains "$output" "proj-b" \
    "projects should contain proj-b" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: list with header-only INDEX ---

test_list_empty() {
  local test_name="list: header-only INDEX returns empty projects"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/projects"
  cat > "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" << 'HEREDOC'
# Project Registry

| ID | Project Name | Status | Keywords | Updated |
|----|--------------|--------|----------|---------|
HEREDOC

  local output
  output=$(bash "$KAIZEN_UNREGISTER" list "$TEST_KNOWLEDGE_DIR") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "projects=" \
    "projects key should exist" || ok=1
  # Ensure projects value is empty
  if grep -q 'projects=.' <<<"$output"; then
    echo "  FAIL: projects should be empty, got: $(echo "$output" | grep 'projects=')"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: list with missing INDEX.md ---

test_list_no_index() {
  local test_name="list: missing INDEX.md returns error"
  setup_test_env "$test_name"
  local ok=0

  mkdir -p "$TEST_KNOWLEDGE_DIR/projects"
  local output exit_code=0
  output=$(bash "$KAIZEN_UNREGISTER" list "$TEST_KNOWLEDGE_DIR" 2>&1) || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "status=error" \
    "status should be error" || ok=1
  assert_output_contains "$output" "INDEX.md not found" \
    "error should mention INDEX.md not found" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: list with nonexistent directory ---

test_list_dir_missing() {
  local test_name="list: nonexistent directory returns error"
  setup_test_env "$test_name"
  local ok=0

  local output exit_code=0
  output=$(bash "$KAIZEN_UNREGISTER" list "$TEST_KNOWLEDGE_DIR/nonexistent" 2>&1) || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "status=error" \
    "status should be error" || ok=1
  assert_output_contains "$output" "does not exist" \
    "error should mention directory does not exist" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: show normal case ---

test_show_ok() {
  local test_name="show: normal case returns row, details_file=exists, learnings_file=exists"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(bash "$KAIZEN_UNREGISTER" show "$TEST_KNOWLEDGE_DIR" "proj-a") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "[kaizen-unregister-show]" \
    "Output should have opening tag" || ok=1
  assert_output_contains "$output" "index_row=" \
    "Output should include index_row" || ok=1
  assert_output_contains "$output" "proj-a" \
    "index_row should contain proj-a" || ok=1
  assert_output_contains "$output" "details_file=exists" \
    "details_file should be exists" || ok=1
  assert_output_contains "$output" "learnings_file=exists" \
    "learnings_file should be exists" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: show with no details file ---

test_show_no_details() {
  local test_name="show: no details file returns details_file=missing"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  rm "$TEST_KNOWLEDGE_DIR/projects/details/proj-a.md"
  local output
  output=$(bash "$KAIZEN_UNREGISTER" show "$TEST_KNOWLEDGE_DIR" "proj-a") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "details_file=missing" \
    "details_file should be missing" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6b: show with no learnings file ---

test_show_no_learnings() {
  local test_name="show: no learnings file returns learnings_file=missing"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  rm "$TEST_KNOWLEDGE_DIR/projects/learnings/proj-a.md"
  local output
  output=$(bash "$KAIZEN_UNREGISTER" show "$TEST_KNOWLEDGE_DIR" "proj-a") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "learnings_file=missing" \
    "learnings_file should be missing" || ok=1
  assert_output_contains "$output" "details_file=exists" \
    "details_file should still be exists" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: show with non-existent project ---

test_show_not_found() {
  local test_name="show: non-existent project returns error"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  local output exit_code=0
  output=$(bash "$KAIZEN_UNREGISTER" show "$TEST_KNOWLEDGE_DIR" "no-such-project" 2>&1) || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "status=error" \
    "status should be error" || ok=1
  assert_output_contains "$output" "is not registered" \
    "error should mention not registered" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: show without project-id argument ---

test_show_no_id() {
  local test_name="show: no project-id argument returns exit 2"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  local exit_code=0
  bash "$KAIZEN_UNREGISTER" show "$TEST_KNOWLEDGE_DIR" 2>/dev/null || exit_code=$?

  if [ "$exit_code" -ne 2 ]; then
    echo "  FAIL: exit code should be 2, got $exit_code"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: execute normal case ---

test_execute_ok() {
  local test_name="execute: removes INDEX row, details file, and learnings file"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "proj-a") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "index_removed=yes" \
    "index_removed should be yes" || ok=1
  assert_output_contains "$output" "details_removed=yes" \
    "details_removed should be yes" || ok=1
  assert_output_contains "$output" "learnings_removed=yes" \
    "learnings_removed should be yes" || ok=1

  # Verify INDEX.md no longer contains proj-a
  if grep -q "proj-a" "$TEST_KNOWLEDGE_DIR/projects/INDEX.md"; then
    echo "  FAIL: INDEX.md should not contain proj-a after execute"
    ok=1
  fi

  # Verify details file is deleted
  assert_file_not_exists "$TEST_KNOWLEDGE_DIR/projects/details/proj-a.md" \
    "details/proj-a.md should be deleted" || ok=1

  # Verify learnings file is deleted
  assert_file_not_exists "$TEST_KNOWLEDGE_DIR/projects/learnings/proj-a.md" \
    "learnings/proj-a.md should be deleted" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10: execute with no details file ---

test_execute_no_details() {
  local test_name="execute: no details file returns details_removed=no"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  rm "$TEST_KNOWLEDGE_DIR/projects/details/proj-a.md"
  local output
  output=$(bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "proj-a") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "details_removed=no" \
    "details_removed should be no" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10b: execute with no learnings file ---

test_execute_no_learnings() {
  local test_name="execute: no learnings file returns learnings_removed=no"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  rm "$TEST_KNOWLEDGE_DIR/projects/learnings/proj-a.md"
  local output
  output=$(bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "proj-a") || ok=1

  assert_output_contains "$output" "status=ok" \
    "status should be ok" || ok=1
  assert_output_contains "$output" "learnings_removed=no" \
    "learnings_removed should be no" || ok=1
  assert_output_contains "$output" "details_removed=yes" \
    "details_removed should still be yes" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11: execute with non-existent project ---

test_execute_not_found() {
  local test_name="execute: non-existent project returns error"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  local output exit_code=0
  output=$(bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "no-such-project" 2>&1) || exit_code=$?

  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "status=error" \
    "status should be error" || ok=1
  assert_output_contains "$output" "is not registered" \
    "error should mention not registered" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 12: execute preserves other rows ---

test_execute_preserves_others() {
  local test_name="execute: preserves other project rows"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "proj-a" >/dev/null || ok=1

  # proj-b should still be in INDEX.md
  assert_file_contains "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" "proj-b" \
    "INDEX.md should still contain proj-b" || ok=1

  # proj-b details file should still exist
  assert_file_exists "$TEST_KNOWLEDGE_DIR/projects/details/proj-b.md" \
    "details/proj-b.md should still exist" || ok=1

  # proj-b learnings file should still exist
  assert_file_exists "$TEST_KNOWLEDGE_DIR/projects/learnings/proj-b.md" \
    "learnings/proj-b.md should still exist" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 13: execute preserves header and separator ---

test_execute_preserves_header() {
  local test_name="execute: preserves header and separator rows"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "proj-a" >/dev/null || ok=1

  assert_file_contains "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" "| ID " \
    "INDEX.md should still contain header row" || ok=1
  assert_file_contains "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" "|--" \
    "INDEX.md should still contain separator row" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 14: invalid subcommand ---

test_invalid_subcommand() {
  local test_name="invalid subcommand exits with code 2"
  setup_test_env "$test_name"
  local ok=0

  local exit_code=0
  bash "$KAIZEN_UNREGISTER" foobar 2>/dev/null || exit_code=$?

  if [ "$exit_code" -ne 2 ]; then
    echo "  FAIL: exit code should be 2, got $exit_code"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 15: no subcommand ---

test_no_subcommand() {
  local test_name="no subcommand exits with code 2"
  setup_test_env "$test_name"
  local ok=0

  local exit_code=0
  bash "$KAIZEN_UNREGISTER" 2>/dev/null || exit_code=$?

  if [ "$exit_code" -ne 2 ]; then
    echo "  FAIL: exit code should be 2, got $exit_code"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Helper: a registry whose details files carry frontmatter (what register writes) ---

write_details() {
  # write_details <file> <id> <name> <created> <updated>
  mkdir -p "$(dirname "$1")"
  cat > "$1" <<EOF
---
project:
  id: "$2"
  name: "$3"
  status: developing
  keywords: [kw]
  created: "$4"
  updated: "$5"
---

# $3
EOF
}

# --- Test 16: execute regenerates the table from the remaining details ---

test_execute_regenerates_index() {
  local test_name="execute: INDEX.md is regenerated from the remaining details files"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  # proj-b's details file is newer than its hand-written row; proj-c has no row yet.
  write_details "$TEST_KNOWLEDGE_DIR/projects/details/proj-b.md" proj-b "Project B Renamed" 2026-02-01 2026-03-03
  write_details "$TEST_KNOWLEDGE_DIR/projects/details/proj-c.md" proj-c "Project C" 2026-01-15 2026-03-04
  echo "Text after the table." >> "$TEST_KNOWLEDGE_DIR/projects/INDEX.md"

  local output
  output=$(bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "proj-a") || ok=1
  assert_output_contains "$output" "status=ok" || ok=1
  assert_output_contains "$output" "index_removed=yes" || ok=1

  local table expected
  table="$(grep '^|' "$TEST_KNOWLEDGE_DIR/projects/INDEX.md")"
  expected="| ID | Project Name | Status | Keywords | Updated |
|----|--------------|--------|----------|---------|
| proj-c | Project C | developing | kw | 2026-03-04 |
| proj-b | Project B Renamed | developing | kw | 2026-03-03 |"
  if [ "$table" != "$expected" ]; then
    echo "  FAIL: the table should be rebuilt from details/ (ordered by created), without proj-a"
    echo "$table" | sed 's/^/    | /'
    ok=1
  fi
  assert_file_contains "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" "Text after the table." \
    "text after the table is kept" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 17: a mirror without a row can be shown and removed ---

test_mirror_without_row() {
  local test_name="show/execute: a project that has mirrors but no INDEX row"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  echo "# Left behind" > "$TEST_KNOWLEDGE_DIR/projects/details/orphan.md"
  echo "### lesson" > "$TEST_KNOWLEDGE_DIR/projects/learnings/orphan.md"

  local output
  output=$(bash "$KAIZEN_UNREGISTER" show "$TEST_KNOWLEDGE_DIR" "orphan") || ok=1
  assert_output_contains "$output" "status=ok" || ok=1
  assert_output_contains "$output" "details_file=exists" || ok=1

  output=$(bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "orphan") || ok=1
  assert_output_contains "$output" "status=ok" || ok=1
  assert_output_contains "$output" "index_removed=no" "there was no row to remove" || ok=1
  assert_output_contains "$output" "details_removed=yes" || ok=1
  assert_output_contains "$output" "learnings_removed=yes" || ok=1
  assert_file_not_exists "$TEST_KNOWLEDGE_DIR/projects/details/orphan.md" || ok=1
  assert_file_contains "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" "proj-a" "the other rows stay" || ok=1
  assert_file_contains "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" "proj-b" "the other rows stay" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 18: nothing is removed when the table cannot be rebuilt ---

test_execute_unreadable_table() {
  local test_name="execute: a table that cannot be rebuilt is an error before anything is removed"
  setup_test_env "$test_name"
  local ok=0

  create_test_registry "$TEST_KNOWLEDGE_DIR"
  # The header row is gone; the data rows are still there.
  grep -v '^| ID ' "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" > "$TEST_KNOWLEDGE_DIR/projects/INDEX.tmp"
  mv "$TEST_KNOWLEDGE_DIR/projects/INDEX.tmp" "$TEST_KNOWLEDGE_DIR/projects/INDEX.md"
  cp "$TEST_KNOWLEDGE_DIR/projects/INDEX.md" "$TEST_HOME/index.before"

  local output exit_code=0
  output=$(bash "$KAIZEN_UNREGISTER" execute "$TEST_KNOWLEDGE_DIR" "proj-a" 2>&1) || exit_code=$?
  if [ "$exit_code" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $exit_code"
    ok=1
  fi
  assert_output_contains "$output" "status=error" || ok=1
  assert_output_contains "$output" "table header not found" || ok=1
  assert_output_contains "$output" "nothing was removed" || ok=1
  assert_file_exists "$TEST_KNOWLEDGE_DIR/projects/details/proj-a.md" "the details mirror is still there" || ok=1
  assert_file_exists "$TEST_KNOWLEDGE_DIR/projects/learnings/proj-a.md" "the learnings mirror is still there" || ok=1
  if ! cmp -s "$TEST_HOME/index.before" "$TEST_KNOWLEDGE_DIR/projects/INDEX.md"; then
    echo "  FAIL: INDEX.md should be unchanged"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 19: a place that cannot be read is not an empty one ---

test_out_of_sight() {
  local test_name="list/show/execute: a registry that cannot be read is an error, and nothing is removed"
  setup_test_env "$test_name"
  local ok=0 K="$TEST_KNOWLEDGE_DIR" d mode sub output rc before

  create_test_registry "$K"
  before="$(cd "$K" && find . -type f -print | sort | while IFS= read -r f; do cksum "$f"; done)"
  chmod 000 "$K/projects/details"
  if [ -r "$K/projects/details" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
    chmod 755 "$K/projects/details"
    record_result "$test_name" "$ok"
    teardown_test_env
    return 0
  fi
  chmod 755 "$K/projects/details"

  for d in /projects/details /projects/learnings /projects ""; do
    for mode in 000 444 311; do
      for sub in show execute; do
        # proj-a has a row; nobody has neither a row nor a mirror.
        for id in proj-a nobody; do
          chmod "$mode" "${K}${d}"
          rc=0; output=$(bash "$KAIZEN_UNREGISTER" "$sub" "$K" "$id" 2>&1) || rc=$?
          chmod 755 "${K}${d}"
          [ "$rc" -eq 1 ] || { echo "  FAIL: $sub $id, $d $mode: exit code $rc, expected 1"; ok=1; }
          assert_output_contains "$output" "[kaizen-unregister-$sub]" "$sub, $d $mode" || ok=1
          assert_output_contains "$output" "status=error" "$sub, $d $mode" || ok=1
          assert_output_contains "$output" "cannot be read" "$sub, $d $mode" || ok=1
          assert_output_not_contains "$output" "=missing" "$sub, $d $mode" || ok=1
          assert_output_not_contains "$output" "is not registered" "$sub $id, $d $mode: that was not judged" || ok=1
          assert_output_not_contains "$output" "not found" "$sub, $d $mode" || ok=1
          [ "$sub" = show ] || assert_output_contains "$output" "nothing was removed" "$d $mode" || ok=1
        done
      done
    done
  done

  # The list comes from the table alone.
  for d in /projects/INDEX.md /projects ""; do
    chmod 000 "${K}${d}"
    rc=0; output=$(bash "$KAIZEN_UNREGISTER" list "$K" 2>&1) || rc=$?
    if [ "$d" = /projects/INDEX.md ]; then chmod 644 "${K}${d}"; else chmod 755 "${K}${d}"; fi
    [ "$rc" -eq 1 ] || { echo "  FAIL: list, $d: exit code $rc, expected 1"; ok=1; }
    assert_output_contains "$output" "cannot be read" "list, $d" || ok=1
    assert_output_not_contains "$output" "projects=" "list, $d: not an empty registry" || ok=1
    assert_output_not_contains "$output" "not found" "list, $d" || ok=1
  done
  chmod 000 "$K/projects/details"
  output=$(bash "$KAIZEN_UNREGISTER" list "$K" 2>&1) || ok=1
  chmod 755 "$K/projects/details"
  assert_output_contains "$output" "projects=proj-a,proj-b" "the mirrors are not needed for the list" || ok=1

  if [ "$before" != "$(cd "$K" && find . -type f -print | sort | while IFS= read -r f; do cksum "$f"; done)" ]; then
    echo "  FAIL: a file of the registry was changed or removed"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run all tests ---

echo "=== kaizen-unregister.sh tests ==="
echo ""

test_list_ok
test_list_empty
test_list_no_index
test_list_dir_missing
test_show_ok
test_show_no_details
test_show_no_learnings
test_show_not_found
test_show_no_id
test_execute_ok
test_execute_no_details
test_execute_no_learnings
test_execute_not_found
test_execute_preserves_others
test_execute_preserves_header
test_invalid_subcommand
test_no_subcommand
test_execute_regenerates_index
test_mirror_without_row
test_execute_unreadable_table
test_out_of_sight

print_results
