#!/bin/bash
# Tests for framework/bin/kaizen-learnings-inventory.sh
# Usage: bash tests/test_learnings_inventory.sh
#
# Runs in isolated temp directories — does not affect the real environment.
# The fixtures reproduce what a search for the label gets wrong without an
# error: the example in the entry format, a sentence that mentions the word,
# the record that says a candidate was handled; and what a date-based diff gets
# wrong: a baseline that is gone, a change that was never committed.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

INVENTORY="$KAIZEN_CLI_DIR/framework/bin/kaizen-learnings-inventory.sh"
TEMPLATES="$KAIZEN_CLI_DIR/framework/templates"

# --- Helpers ---

# run_inv <args...> — sets INV_OUT (stdout + stderr), INV_RC
run_inv() {
  INV_RC=0
  INV_OUT=$(bash "$INVENTORY" "$@" 2>&1) || INV_RC=$?
}

has() { assert_output_contains "$INV_OUT" "$1" "${2:-output should contain '$1'}"; }
hasnt() { assert_output_not_contains "$INV_OUT" "$1" "${2:-output should not contain '$1'}"; }
rc_is() {
  if [ "$INV_RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: exit code $INV_RC (want $1)"
  printf '%s\n' "$INV_OUT" | sed 's/^/    | /'
  return 1
}

# make_knowledge <dir> — a git repository with three knowledge files and a mirror
make_knowledge() {
  local k="$1"
  mkdir -p "$k/meta" "$k/aws" "$k/projects/learnings"
  echo "getting started" > "$k/meta/GETTING_STARTED.md"
  echo "guidelines" > "$k/meta/DOCUMENTATION_GUIDELINES.md"
  echo "s3" > "$k/aws/s3.md"
  echo "lambda" > "$k/aws/lambda.md"
  echo "index" > "$k/meta/INDEX.md"
  echo "mirror" > "$k/projects/learnings/demo.md"
  git -C "$k" init -q
  git -C "$k" add -A
  git -C "$k" commit -q -m "init"
}

head_of() { git -C "$1" rev-parse --short HEAD; }

# --- Test 1: no lessons file ---
test_no_file() {
  local test_name="inventory: no lessons file is not an error and not a zero"
  setup_test_env "$test_name"
  local ok=0

  run_inv --file "$TEST_HOME/docs/LEARNINGS.md" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "status=no-file" || ok=1
  hasnt "candidates=" "a missing file must not be reported as zero candidates" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: the templates carry examples, not markers ---
test_templates_are_clean() {
  local test_name="inventory: the en / ja templates hold no candidate and no entry"
  setup_test_env "$test_name"
  local ok=0 lang

  for lang in en ja; do
    run_inv --file "$TEMPLATES/$lang/docs/LEARNINGS.md.template" --knowledge "$TEST_HOME/none"
    rc_is 0 || ok=1
    has "entries=0" "$lang: the entry format and the marker table are not entries" || ok=1
    has "candidates=0 (open 0, deferred 0)" "$lang: the examples must not be read as candidates" || ok=1
    has "inventories=0 (limit 3)" || ok=1
    hasnt "warning:" || ok=1
    has "status=ok" || ok=1
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: what is a candidate and what is not ---
test_candidates() {
  local test_name="inventory: candidates are read by label, outside code fences, with their state"
  setup_test_env "$test_name"
  local ok=0 doc="$TEST_HOME/LEARNINGS.md"

  cat > "$doc" <<'EOF'
# Demo - Lessons

Text that mentions a Promotion candidate and 昇格候補 in a sentence.

## 棚卸しの記録

- **昇格候補**: memory deploy-notes — 他のプロジェクトでも同じ手順を踏む
- 候補 2 件は下のエントリにある（- **昇格候補**: と書く）

## Entry Format

```markdown
### [Short title] (YYYY-MM-DD)

- **Lesson**: What to do differently next time
- **Promotion candidate**: One line on why
- **昇格候補**: 理由
```

## Lessons

### S3 listing (2026-05-10)

- **Lesson**: paginate
- **Promotion candidate**: every project that lists a prefix hits this

### Token refresh (2026-06-01)

- **教訓**: 期限の前に更新する
* **昇格候補**： 認証を使う全プロジェクトに当てはまる（先送り: 同じ失敗がもう一度起きたら）

### Retry budget (2026-06-02)

- **Lesson**: cap retries
- **promotion candidate**: generic (Deferred until: a second project needs retries)

### Promoted one (2026-06-03)

- **Lesson**: done
- **Promoted**: → knowledge/aws/s3.md § Listing

### Deferred without a condition (2026-06-04)

- **Lesson**: x
- **昇格候補**: 汎用（先送り）

### Empty one (2026-06-05)

- **Lesson**: y
- **Promotion candidate**:

### Deferral with an empty condition (2026-06-06)

- **Lesson**: z
- **昇格候補**: 汎用（先送り: ）
EOF

  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 1 || ok=1
  has "entries=7 (real 6, struck 0, promoted 1)" "the heading inside the fence is not an entry" || ok=1
  has "candidates=7 (open 5, deferred 2)" || ok=1
  has "candidate: L7 [open] (§ 棚卸しの記録): - **昇格候補**: memory deploy-notes" \
    "a candidate without an entry is reported with its section" || ok=1
  has "[open] (§ S3 listing (2026-05-10)): - **Promotion candidate**: every project" || ok=1
  has "[deferred] (§ Token refresh (2026-06-01)): * **昇格候補**：" \
    "a full-width colon and a * bullet are accepted" || ok=1
  has "[deferred] (§ Retry budget (2026-06-02))" "the label is matched without regard to ASCII case" || ok=1
  has "[open] (§ Deferred without a condition (2026-06-04))" || ok=1
  has "a deferral without a condition is read as open" || ok=1
  has "[open] (§ Empty one (2026-06-05))" || ok=1
  has "[open] (§ Deferral with an empty condition (2026-06-06))" \
    "a colon with nothing after it is not a condition" || ok=1
  has "a candidate without a reason" || ok=1
  hasnt "(§ Entry Format)" "lines inside a code fence are examples" || ok=1
  hasnt "(§ Promoted one" "a promoted entry is not a candidate" || ok=1
  hasnt "候補 2 件は下の" "a line that only mentions the label is not a candidate" || ok=1
  has "note=an open candidate is not finished" || ok=1
  has "status=attention" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: only deferred candidates: nothing to decide ---
test_deferred_only() {
  local test_name="inventory: deferred candidates alone do not ask for a decision; one open candidate does"
  setup_test_env "$test_name"
  local ok=0 doc="$TEST_HOME/LEARNINGS.md"

  # CRLF line ends, with an example in a fence before the entry: a fence that
  # is not closed because of the CR would swallow everything after it.
  printf '%s\r\n' '# T' '' '```markdown' '- **Promotion candidate**: an example' '```' '' \
    '### One (2026-01-01)' '' \
    '- **Lesson**: x' \
    '- **Promotion candidate**: generic (deferred until: it happens in a second project)' > "$doc"

  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "entries=1" "CRLF line ends are tolerated" || ok=1
  has "candidates=1 (open 0, deferred 1)" "the fence closes on a CRLF line" || ok=1
  has "[deferred] (§ One (2026-01-01)): - **Promotion candidate**: generic" \
    "the heading is reported without the CR" || ok=1
  hasnt "note=an open candidate" || ok=1
  hasnt "warning:" || ok=1
  has "status=ok" || ok=1

  # One open candidate in the expected form: no warning, and still a decision to make.
  printf '%s\n' '# T' '' '### Two (2026-01-02)' '' '- **Lesson**: x' \
    '- **Promotion candidate**: every project that calls the API hits this' > "$doc"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 1 || ok=1
  has "candidates=1 (open 1, deferred 0)" || ok=1
  hasnt "warning:" "a candidate in the expected form raises no warning" || ok=1
  has "status=attention" "an open candidate alone still asks for a decision" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: inventory lines ---
test_inventory_lines() {
  local test_name="inventory: the newest line gives the baseline; the form of the lines is checked"
  setup_test_env "$test_name"
  local ok=0 doc="$TEST_HOME/LEARNINGS.md" long

  cat > "$doc" <<'EOF'
# T

## Inventory Log

- **Inventory**: 2026-11-20 — graduated 0
- **Inventory**: 2026-11-27 (knowledge@abc1234) — scope: full. graduated 1 / candidates 0 / deferred 0. See 2026-01-01 for the older rule
- **棚卸し**: 2026-11-12 — 卒業 2

```markdown
- **Inventory**: 2026-12-31 (knowledge@fffffff) — an example
```
EOF

  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "inventories=3 (limit 3)" "a date in the text of a line is not a generation" || ok=1
  has "last_inventory=2026-11-27" "the newest date wins, wherever the line is" || ok=1
  has "baseline=knowledge@abc1234" || ok=1
  hasnt "fffffff" "an example inside a fence is not an inventory line" || ok=1
  hasnt "warning:" || ok=1
  has "status=ok" || ok=1

  # A fourth day, a second line for a day, a line without a date, an older line that kept its detail.
  long="$(printf 'x%.0s' $(seq 1 260))"
  cat >> "$doc" <<EOF
- **Inventory**: 2026-11-05 (knowledge@1111111) — $long
- **Inventory**: 2026-11-20 — again
- **Inventory**: soon
EOF
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 1 || ok=1
  has "inventories=4 (limit 3)" || ok=1
  has "warning: 4 inventory lines (limit 3)" || ok=1
  has "a second inventory line for 2026-11-20" || ok=1
  has "an inventory line without a date" || ok=1
  has "an older inventory line still carries its detail" || ok=1
  has "baseline=knowledge@abc1234" "the baseline still comes from the newest line" || ok=1
  has "status=attention" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6: when the scope is full ---
test_scope_full() {
  local test_name="inventory: the scope is full whenever the baseline cannot be trusted"
  setup_test_env "$test_name"
  local ok=0 doc="$TEST_HOME/LEARNINGS.md" k="$TEST_HOME/k" plain="$TEST_HOME/plain" h

  make_knowledge "$k"
  h="$(head_of "$k")"
  mkdir -p "$plain/meta"; echo x > "$plain/meta/a.md"

  printf '%s\n' '# T' '' '### One (2026-01-01)' '' '- **Lesson**: x' > "$doc"

  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  has "scope=full" || ok=1
  has "scope_reason=the knowledge directory was not found" || ok=1
  has "knowledge_head=none" || ok=1
  hasnt "(knowledge@" "no commit can be recorded without a repository" || ok=1

  run_inv --file "$doc" --knowledge "$plain"
  has "scope=full" || ok=1
  has "scope_reason=the knowledge directory is not a git repository" || ok=1
  has "knowledge_head=none" || ok=1

  run_inv --file "$doc" --knowledge "$k"
  rc_is 0 || ok=1
  has "scope=full" || ok=1
  has "scope_reason=no inventory line yet" || ok=1
  has "knowledge_head=knowledge@$h" || ok=1
  has "(knowledge@$h)" "the line to write names the current commit" || ok=1
  if ! grep -q "^record=[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9] (knowledge@$h)\$" <<<"$INV_OUT"; then
    echo "  FAIL: record= should be 'YYYY-MM-DD (knowledge@$h)'"; ok=1
  fi

  printf '%s\n' '' '- **Inventory**: 2026-11-20 — graduated 0' >> "$doc"
  run_inv --file "$doc" --knowledge "$k"
  has "scope=full" || ok=1
  has "scope_reason=the last inventory line (2026-11-20) names no knowledge@<commit>" || ok=1

  printf '%s\n' '- **Inventory**: 2026-11-21 (knowledge@0123abc) — graduated 0' >> "$doc"
  run_inv --file "$doc" --knowledge "$k"
  rc_is 0 || ok=1
  has "scope=full" || ok=1
  has "(knowledge@0123abc) is not in the knowledge repository" || ok=1
  hasnt "changed:" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 7: when the scope is narrowed ---
test_scope_narrowed() {
  local test_name="inventory: the scope is narrowed to what changed since the recorded commit"
  setup_test_env "$test_name"
  local ok=0 doc="$TEST_HOME/LEARNINGS.md" k="$TEST_HOME/k" h

  make_knowledge "$k"
  h="$(head_of "$k")"
  printf '%s\n' '# T' '' "- **Inventory**: 2026-11-20 (knowledge@$h) — graduated 0" '' \
    '### One (2026-01-01)' '' '- **Lesson**: x' > "$doc"

  # Nothing changed.
  run_inv --file "$doc" --knowledge "$k"
  rc_is 0 || ok=1
  has "scope=narrowed" || ok=1
  has "changed=0 of 5 file(s) since knowledge@$h" "projects/ is not part of the population" || ok=1
  has "knowledge/ has not changed since the last inventory" || ok=1
  hasnt "changed: " || ok=1

  # A mirror changes: still nothing.
  echo "more" >> "$k/projects/learnings/demo.md"
  git -C "$k" add -A; git -C "$k" commit -q -m "sync"
  run_inv --file "$doc" --knowledge "$k"
  has "changed=0 of 5 file(s)" "a change under projects/ is a mirror, not knowledge" || ok=1

  # One committed change and one that was never committed.
  echo "more" >> "$k/aws/s3.md"
  git -C "$k" add -A; git -C "$k" commit -q -m "s3"
  echo "wip" >> "$k/meta/INDEX.md"
  run_inv --file "$doc" --knowledge "$k"
  rc_is 0 || ok=1
  has "scope=narrowed" || ok=1
  has "changed=2 of 5 file(s) since knowledge@$h" || ok=1
  has "changed: aws/s3.md" || ok=1
  has "changed: meta/INDEX.md" "an uncommitted change counts" || ok=1
  has "knowledge_head=knowledge@$(head_of "$k")" || ok=1

  # A new file that is not tracked yet: 3 of 6 — half, so narrowing is off.
  echo "new" > "$k/aws/sqs.md"
  run_inv --file "$doc" --knowledge "$k"
  rc_is 0 || ok=1
  has "scope=full" || ok=1
  has "changed=3 of 6 file(s) since knowledge@$h" "an untracked file counts on both sides" || ok=1
  has "narrowing would leave out little" || ok=1
  hasnt "changed: " "the list is not printed when it does not narrow anything" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 8: the knowledge directory is a registry inside a repository, reached through a link ---
test_scope_registry_subdir() {
  local test_name="inventory: a registry subdirectory behind a symlink is diffed on its own"
  setup_test_env "$test_name"
  local ok=0 doc="$TEST_HOME/proj/docs/LEARNINGS.md" repo="$TEST_HOME/repo" h

  mkdir -p "$repo/default/meta" "$repo/default/projects/details" "$repo/other/meta" "$TEST_HOME/proj/docs"
  echo a > "$repo/default/meta/a.md"; echo b > "$repo/default/meta/b.md"; echo c > "$repo/default/meta/c.md"
  echo d > "$repo/default/projects/details/demo.md"
  echo o > "$repo/other/meta/o.md"
  git -C "$repo" init -q; git -C "$repo" add -A; git -C "$repo" commit -q -m init
  h="$(head_of "$repo")"
  ln -s "$repo/default" "$TEST_HOME/proj/knowledge"

  printf '%s\n' '# T' '' "- **棚卸し**: 2026-11-20 (knowledge@$h) — 卒業 0" > "$doc"
  echo more >> "$repo/default/meta/a.md"
  echo more >> "$repo/other/meta/o.md"
  git -C "$repo" add -A; git -C "$repo" commit -q -m change

  INV_RC=0
  INV_OUT=$(cd "$TEST_HOME/proj" && bash "$INVENTORY" 2>&1) || INV_RC=$?
  rc_is 0 || ok=1
  has "file=docs/LEARNINGS.md" "the defaults are docs/LEARNINGS.md and ./knowledge" || ok=1
  has "scope=narrowed" || ok=1
  has "changed=1 of 3 file(s) since knowledge@$h" "another registry in the same repository is not counted" || ok=1
  has "changed: meta/a.md" "paths are relative to the knowledge directory" || ok=1
  hasnt "other/meta/o.md" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9: usage and unreadable input ---
test_usage_and_errors() {
  local test_name="inventory: usage errors and an unreadable file are not results"
  setup_test_env "$test_name"
  local ok=0

  run_inv --file
  rc_is 2 || ok=1
  run_inv extra
  rc_is 2 || ok=1
  has "unexpected argument: extra" || ok=1
  run_inv --help
  rc_is 0 || ok=1
  has "Usage:" || ok=1

  mkdir -p "$TEST_HOME/dir.md"
  run_inv --file "$TEST_HOME/dir.md"
  rc_is 3 || ok=1
  has "status=error" || ok=1
  hasnt "candidates=" "an unreadable file must not be reported as zero candidates" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- A place that cannot be read is not an empty one ---
test_out_of_sight() {
  local test_name="inventory: a file that cannot be seen is not a file that is not there"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" mode file
  mkdir -p "$p/docs/deep"
  printf '# Learnings\n\n### One\n' > "$p/docs/LEARNINGS.md"

  chmod 000 "$p/docs"
  if [ -r "$p/docs" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
    chmod 755 "$p/docs"
  else
    cd "$p"
    for mode in 000 444; do
      chmod "$mode" docs
      # As the skills call it (relative), as a script calls it, and with a
      # directory in between that cannot be seen either.
      for file in "" "$p/docs/LEARNINGS.md" docs/deep/LEARNINGS.md ./docs/LEARNINGS.md; do
        if [ -n "$file" ]; then run_inv --file "$file"; else run_inv; fi
        rc_is 3 || ok=1
        has "status=error" "mode $mode, ${file:-the default file}" || ok=1
        has "docs cannot be entered" "mode $mode, ${file:-the default file}: the directory is named" || ok=1
        hasnt "no-file" "mode $mode, ${file:-the default file}" || ok=1
        hasnt "there is no lessons file" "mode $mode, ${file:-the default file}" || ok=1
      done
    done
    # Entering is enough to open a file by its name.
    chmod 311 docs
    run_inv
    rc_is 0 "mode 311" || ok=1
    has "entries=1" "mode 311" || ok=1
    chmod 755 docs
    cd "$KAIZEN_CLI_DIR"
  fi

  # Nothing hides it: it is not there.
  cd "$p"
  for file in docs/deep/LEARNINGS.md no/such/dir/LEARNINGS.md LEARNINGS.md docs/LEARNINGS.md/x "$p/no/LEARNINGS.md"; do
    run_inv --file "$file"
    rc_is 0 || ok=1
    has "status=no-file" "$file" || ok=1
  done
  # A link whose target is gone is there, and cannot be read.
  ln -s gone.md docs/deep/LEARNINGS.md
  run_inv --file docs/deep/LEARNINGS.md
  rc_is 3 || ok=1
  has "error=cannot read docs/deep/LEARNINGS.md" || ok=1
  cd "$KAIZEN_CLI_DIR"

  teardown_test_env
  record_result "$test_name" "$ok"
}

# git lists the untracked files of the directories it can read, and exits 0.
test_scope_unlisted() {
  local test_name="inventory: a knowledge directory that cannot be listed in full does not narrow the scope"
  setup_test_env "$test_name"
  local ok=0 k="$TEST_HOME/knowledge" f="$TEST_HOME/LEARNINGS.md" mode d
  make_knowledge "$k"
  mkdir -p "$k/web/deep"
  echo "new" > "$k/web/deep/NEW.md"
  printf '# Learnings\n\n- **Inventory**: 2026-11-01 (knowledge@%s) — none\n' "$(head_of "$k")" > "$f"
  run_inv --file "$f" --knowledge "$k"
  has "scope=narrowed" || ok=1
  has "changed: web/deep/NEW.md" || ok=1

  chmod 000 "$k/web/deep"
  if [ -r "$k/web/deep" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
  else
    for mode in 000 311; do
      chmod "$mode" "$k/web/deep"
      run_inv --file "$f" --knowledge "$k"
      rc_is 1 || ok=1
      has "scope=full" "mode $mode" || ok=1
      has "scope_reason=a directory of the knowledge repository could not be read" "mode $mode" || ok=1
      has "warning: " "mode $mode" || ok=1
      has "web/deep" "mode $mode: the directory is named" || ok=1
      hasnt "changed=" "mode $mode: the list is not complete" || ok=1
    done
    # Listable but not enterable: git may still name the file. Either is right,
    # a narrowed scope without it is not.
    chmod 444 "$k/web/deep"
    run_inv --file "$f" --knowledge "$k"
    case "$INV_OUT" in
      *scope=narrowed*) has "changed: web/deep/NEW.md" "mode 444" || ok=1 ;;
      *) has "scope=full" "mode 444" || ok=1 ;;
    esac
  fi
  chmod 755 "$k/web/deep"

  # The mirrors and git's own files are not part of the comparison.
  mkdir -p "$k/projects/locked"
  chmod 000 "$k/projects/locked"
  run_inv --file "$f" --knowledge "$k"
  chmod 755 "$k/projects/locked"
  rc_is 0 || ok=1
  has "scope=narrowed" "projects/ is left out" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- A fence that is never closed hides the rest of the file ---
test_unclosed_fence() {
  local test_name="inventory: a code fence that is never closed is a warning, not a silent zero"
  setup_test_env "$test_name"
  local ok=0 f="$TEST_HOME/docs/LEARNINGS.md"
  mkdir -p "$TEST_HOME/docs"

  # The fence opened on line 7 has no closing line: the entry and the candidate
  # after it are not read, and the output says where the reading stopped.
  {
    echo "# Lessons"
    echo
    echo "### Before the fence (2026-06-01)"
    echo
    echo "- **Lesson**: x"
    echo
    echo '```markdown'
    echo "### Example"
    echo
    echo "### After the fence (2026-06-02)"
    echo
    echo "- **Promotion candidate**: it belongs in knowledge/"
  } > "$f"
  run_inv --file "$f" --knowledge "$TEST_HOME/none"
  rc_is 1 || ok=1
  has "entries=1 " "only the entry before the fence is counted" || ok=1
  has "candidates=0 (open 0, deferred 0)" || ok=1
  has "warning: L7: a code fence opened here is never closed" || ok=1
  has "status=attention" || ok=1

  # Closed: by a longer fence, with another kind of fence inside. No warning.
  {
    echo "# Lessons"
    echo
    echo '```markdown'
    echo '~~~'
    echo "### Example"
    echo '````'
    echo
    echo "### After the fence (2026-06-02)"
    echo
    echo "- **Lesson**: x"
  } > "$f"
  run_inv --file "$f" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "entries=1 " || ok=1
  hasnt "warning:" || ok=1
  has "status=ok" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 10: the lines the documents show are the lines the script reads ---

# documented_markers <file> — every marker line a document shows: list items
# (the examples inside code fences are written that way) and inline code spans
# that start with a list marker (the rows of the marker table).
documented_markers() {
  {
    grep -E '^[[:space:]]*- \*\*' "$1" || true
    grep -oE '`- \*\*[^`]*`' "$1" | sed 's/^`//; s/`$//' || true
  } | sed 's/YYYY-MM-DD/2026-11-27/; s/<commit>/abc1234/'
}

# expect_markers <label> <file> <candidates line> <inventories line>
expect_markers() {
  local label="$1" src="$2" want_c="$3" want_i="$4" doc="$TEST_HOME/shown.md" rc=0
  { echo "# shown"; echo; documented_markers "$src"; } > "$doc"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  has "$want_c" "$label: $want_c" || rc=1
  has "$want_i" "$label: $want_i" || rc=1
  hasnt "warning:" "$label: a documented marker line is not in the form the script reads" || rc=1
  if [ "$rc" -ne 0 ]; then printf '%s\n' "$INV_OUT" | sed 's/^/    | /'; fi
  return "$rc"
}

test_documented_markers() {
  local test_name="inventory: the marker lines shown in the templates and guidelines are read as documented"
  setup_test_env "$test_name"
  local ok=0 lang

  for lang in en ja; do
    # The entry format (one open candidate) and the marker table (one open, one deferred, one inventory line).
    expect_markers "$lang LEARNINGS template" "$TEMPLATES/$lang/docs/LEARNINGS.md.template" \
      "candidates=3 (open 2, deferred 1)" "inventories=1 (limit 3)" || ok=1
    # The two syntax blocks of the guidelines.
    expect_markers "$lang guidelines" "$TEMPLATES/$lang/knowledge/meta/DOCUMENTATION_GUIDELINES.md" \
      "candidates=2 (open 1, deferred 1)" "inventories=1 (limit 3)" || ok=1
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 11: real entries and the bloat trigger ---
# What a count of `### ` lines gets wrong: the example in the entry format is
# one more, and an entry that is struck through or promoted is still counted.
test_real_entries_and_bloat() {
  local test_name="inventory: real entries leave out struck and promoted entries, and the trigger is read from them"
  setup_test_env "$test_name"
  local ok=0 doc="$TEST_HOME/LEARNINGS.md" i

  cat > "$doc" <<'EOF'
# Demo - プロジェクト固有の教訓

## 記入フォーマット

```markdown
### [短いタイトル] (YYYY-MM-DD)

- **教訓**: 次回どうすべきか
- **昇格先**: → knowledge/path.md § セクション名
```

## 教訓一覧

### ~~Moved away (2026-01-01)~~

- 別ファイルへ移した

### Promoted ja (2026-01-02)

- **教訓**: x
- **昇格先**: → knowledge/aws/s3.md § Listing

### Promoted en (2026-01-03)

- **Lesson**: x
* **promoted**： → knowledge/aws/s3.md § Listing

### ~~Struck and promoted (2026-01-04)~~

- **昇格先**: → knowledge/aws/s3.md § Listing

### Label with no target (2026-01-05)

- **教訓**: y
- **昇格先**:

### Only mentions the label (2026-01-06)

- この教訓の 昇格先 はまだ決めていない（- **昇格先**: と書く）
- 昇格先: knowledge/aws/s3.md

### Marker under a deeper heading (2026-01-07)

#### 詳細

- **昇格先**: → knowledge/aws/lambda.md § Timeouts

### Real one (2026-01-08)

- **教訓**: z

## 別の節

- **昇格先**: → knowledge/aws/s3.md § Listing
EOF

  # The line count is taken with another tool than the script uses.
  local n
  n="$(wc -l < "$doc" | tr -d ' \t')"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "lines=$n" || ok=1
  has "entries=8 (real 3, struck 2, promoted 3)" \
    "struck: 2 (one of them also promoted, counted once); promoted: ja, en, and the one under a deeper heading" || ok=1
  has "bloat=no (lines $n of 300, real entries 3 of 15)" || ok=1
  hasnt "warning:" || ok=1
  has "status=ok" || ok=1

  # CRLF line ends: the same counts.
  awk '{ printf "%s\r\n", $0 }' "$doc" > "$TEST_HOME/crlf.md"
  run_inv --file "$TEST_HOME/crlf.md" --knowledge "$TEST_HOME/none"
  has "entries=8 (real 3, struck 2, promoted 3)" "CRLF line ends are tolerated" || ok=1

  # 15 real entries is not over 15; 16 is. Promoted entries do not count toward it.
  {
    echo "# T"; echo
    for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
      echo "### Lesson $i (2026-02-01)"; echo; echo "- **Lesson**: n"; echo
    done
    for i in 1 2 3; do
      echo "### Done $i (2026-02-02)"; echo; echo "- **Promoted**: → knowledge/a.md § B"; echo
    done
  } > "$doc"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "entries=18 (real 15, struck 0, promoted 3)" || ok=1
  has "bloat=no (lines 74 of 300, real entries 15 of 15)" || ok=1
  printf '%s\n' "### One more (2026-02-03)" "" "- **Lesson**: n" >> "$doc"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 "the trigger asks for a closer look; it is not a defect of the markers" || ok=1
  has "bloat=yes (lines 77 of 300, real entries 16 of 15)" || ok=1
  has "status=ok" || ok=1

  # 300 lines is not over 300; 301 is.
  { echo "### Long one (2026-03-01)"; awk 'BEGIN { for (i = 2; i <= 300; i++) print "text " i }'; } > "$doc"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  has "bloat=no (lines 300 of 300, real entries 1 of 15)" || ok=1
  echo "one more line" >> "$doc"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  has "bloat=yes (lines 301 of 300, real entries 1 of 15)" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 12: entries written since the last commit ---
test_new_entries() {
  local test_name="inventory: the headings that are not in the last commit are listed, and unknown is not zero"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" doc

  mkdir -p "$p/docs"
  doc="$p/docs/LEARNINGS.md"
  cat > "$doc" <<'EOF'
# Demo - Lessons

## Entry Format

```markdown
### [Short title] (YYYY-MM-DD)
```

## Lessons

### Alpha (2026-05-01)

- **Lesson**: a

### Beta (2026-05-02)

- **Lesson**: b
EOF

  # Not a git repository: cannot be listed, and that is not "no new entry".
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "new_entries=unknown (the lessons file is not in a git repository" || ok=1
  hasnt "new_entry:" || ok=1
  hasnt "new_entries=0" "unknown must not be printed as zero" || ok=1

  # A repository where the file was never committed: every entry is new.
  git -C "$p" init -q
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  has "new_entries=2 (the file has never been committed" "no commit at all" || ok=1
  has "new_entry: L11 (§ Alpha (2026-05-01))" || ok=1
  has "new_entry: L15 (§ Beta (2026-05-02))" || ok=1
  echo "readme" > "$p/README.md"
  git -C "$p" add README.md
  git -C "$p" commit -q -m "init"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  has "new_entries=2 (the file has never been committed" "commits exist, the file is untracked" || ok=1
  hasnt "(§ [Short title]" "the example in the fence is not an entry" || ok=1

  # Committed: nothing is new.
  git -C "$p" add docs/LEARNINGS.md
  git -C "$p" commit -q -m "lessons"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 || ok=1
  has "new_entries=0 (headings that are not in the last commit; a lower bound)" || ok=1
  hasnt "new_entry:" || ok=1

  # A changed body is not a new entry; a new heading is; a second copy of a
  # heading is; a heading added inside a fence is not.
  cat > "$doc" <<'EOF'
# Demo - Lessons

## Entry Format

```markdown
### [Short title] (YYYY-MM-DD)
### Another example (2026-01-01)
```

## Lessons

### Alpha (2026-05-01)

- **Lesson**: a

### Beta (2026-05-02)

- **Lesson**: b, with more detail

### Gamma (2026-05-03)

- **Lesson**: c

### Alpha (2026-05-01)

- **Lesson**: the same heading again
EOF
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  rc_is 0 "new entries are information for the duplicate check, not a defect" || ok=1
  has "new_entries=2 (headings that are not in the last commit; a lower bound)" || ok=1
  has "new_entry: L20 (§ Gamma (2026-05-03))" || ok=1
  has "new_entry: L24 (§ Alpha (2026-05-01))" "the second copy of a heading is new" || ok=1
  hasnt "new_entry: L12" "the first copy was already committed" || ok=1
  hasnt "(§ Beta" || ok=1
  hasnt "(§ Another example" || ok=1
  has "status=ok" || ok=1

  # The default --file, called from inside the project.
  INV_RC=0
  INV_OUT=$(cd "$p" && bash "$INVENTORY" --knowledge "$TEST_HOME/none" 2>&1) || INV_RC=$?
  has "new_entries=2 (headings that are not in the last commit" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 16: an entry with a promoted line can still hold a lesson that was never promoted ---
# A lesson added later to an entry with a promoted line is covered by that line
# for every reader: the entry counts as promoted, a candidate line beside it
# does not change that, and the addition is not a new entry. The command
# therefore compares lesson by lesson before it proposes a removal, inside the
# narrowed scope or not, and moves what is missing to an entry of its own.
test_partly_promoted_entry() {
  local test_name="inventory: a promoted line covers the whole entry, so the command compares each lesson before a removal"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj" doc step2 step3 lang g
  local cmd="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs/SKILL.md"
  local extract="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
  doc="$p/docs/LEARNINGS.md"
  mkdir -p "$p/docs"

  # What the script says about such an entry.
  printf '%s\n' '# Demo' '' '## Lessons' '' '### Alpha (2026-12-14)' '' '- **Lesson**: first' \
    '- **Promoted**: → knowledge/aws/s3.md § Listing' > "$doc"
  git -C "$p" init -q
  git -C "$p" add -A
  git -C "$p" commit -q -m "lessons"
  printf '%s\n' '- **Second case (2026-12-23)**: another lesson' \
    '- **Promotion candidate**: the second case is general' >> "$doc"
  run_inv --file "$doc" --knowledge "$TEST_HOME/none"
  has "entries=1 (real 0, struck 0, promoted 1)" "a candidate line does not make the entry real again" || ok=1
  has "candidates=1 (open 1, deferred 0)" || ok=1
  has "new_entries=0 (" "a lesson added to the body is not a new entry" || ok=1

  # What the command does about it.
  step2="$(bash "$extract" "$cmd" 'Step 2: 作業履歴から更新候補を抽出')"
  step3="$(bash "$extract" "$cmd" 'Step 3: 更新提案を一括表示')"
  assert_output_contains "$step2" "**消す前の照合**（\`scope=narrowed\` の範囲の外のエントリにも掛かる）" || ok=1
  assert_output_contains "$step2" "エントリの中の教訓の**全部**が、上のどれかに当てはまるときだけである" || ok=1
  assert_output_contains "$step2" "の行があることは、照合の代わりにならない" || ok=1
  assert_output_contains "$step2" "消す提案にするエントリは、この範囲の外でも照合する" || ok=1
  assert_output_contains "$step2" "見出しの日付か、本文に足した教訓の日付が \`last_inventory=\` 以降のエントリ" || ok=1
  assert_output_contains "$step2" "教訓が 2 つ以上あるエントリは、教訓ごとに判定する" || ok=1
  assert_output_contains "$step2" "**昇格先の行があるエントリ**（範囲に入ったものと、消す提案にするもの）" || ok=1
  assert_output_contains "$step2" "| 載っていない教訓がある | \`分ける\`: 載っていない教訓を、要約せずに別のエントリへ移す提案にする" || ok=1
  assert_output_contains "$step2" "| 1 つも載っていない | 昇格候補。" || ok=1
  assert_output_contains "$step2" "昇格先の行と昇格候補の行を 1 つのエントリに並べない" || ok=1
  assert_output_contains "$step2" "全部が入っているときだけ。一部なら、上の \`分ける\`" \
    "the promoted line is not written while a lesson is missing" || ok=1
  assert_output_contains "$step2" "行がある既存のエントリには足さず、新しいエントリにする" || ok=1
  assert_output_contains "$step2" "既存のエントリの本文に足した教訓は出ないので、会話履歴から足す" || ok=1

  # The evidence shows the two counts, and an entry to remove has its own row.
  assert_output_contains "$step2" "消す提案にするエントリは、範囲の外でも 1 行ずつ書く" || ok=1
  assert_output_contains "$step2" "数が合わないエントリは、エントリごとは消さない" || ok=1
  assert_output_contains "$step3" "[教訓 N 件のうち M 件（消す提案と、昇格先の行があるエントリ）]" || ok=1
  assert_output_contains "$step3" "残す（昇格済み） / 卒業 / 陳腐化 / 内在化 / 昇格候補 / 分ける" || ok=1

  # The guidelines and the design principles, in both languages.
  for lang in en ja; do
    g="$TEMPLATES/$lang/knowledge/meta/DOCUMENTATION_GUIDELINES.md"
    case "$lang" in
      en) assert_file_contains "$g" "**The line stands for the whole entry**" || ok=1 ;;
      ja) assert_file_contains "$g" "**行が表すのはエントリの全体**" || ok=1 ;;
    esac
  done
  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.md" \
    "**An entry is what gets removed; a lesson is what gets checked.**" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.ja.md" \
    "**消すのはエントリ、確かめるのは教訓。**" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run ---
test_no_file
test_templates_are_clean
test_candidates
test_deferred_only
test_inventory_lines
test_scope_full
test_scope_narrowed
test_scope_registry_subdir
test_usage_and_errors
test_out_of_sight
test_scope_unlisted
test_unclosed_fence
test_documented_markers
test_real_entries_and_bloat
test_new_entries
test_partly_promoted_entry

print_results
