#!/bin/bash
# Tests for what the init skill does with things that are already there: a row
# of the registry table without a mirror (Step 3), and a CLAUDE.md that has the
# sections already (Step 2).
# Usage: bash tests/test_kaizen_init_collision.sh
#
# The commands are taken out of SKILL.md and run as they are written there, in a
# throwaway project. What Claude answers or asks is not run: for that, only the
# wording of the branch is held.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

INIT_SKILL="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-init-project/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
REGISTRY="$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh"
TEMPLATES="$KAIZEN_CLI_DIR/framework/templates"

section() { bash "$EXTRACT" "$INIT_SKILL" "$1"; }

# command_with <heading> <text> — the one line of that step's code blocks that has the text
command_with() {
  section "$1" | awk -v t="$2" '
    /^ *```/ { inside = !inside; next }
    inside && index($0, t) { sub(/^ +/, ""); print }'
}

ROW='| demo | R4DS "slides" a\|b | on hold for now | R, tidyverse, R Markdown, C# | 2026-02-17 |'

# A registry whose table was written by hand, and a project that has nothing yet.
setup_hand_written() {
  setup_test_env "$1"
  REG="$TEST_KNOWLEDGE_DIR/default"
  PROJ="$TEST_HOME/demo"
  mkdir -p "$REG/projects" "$PROJ/docs"
  # Right under the separator: a line after a blank one is not part of the table.
  { sed '/^|--/q' "$TEMPLATES/en/knowledge/projects/INDEX.md.template"; printf '%s\n' "$ROW"; } > "$REG/projects/INDEX.md"
  cp "$REG/projects/INDEX.md" "$TEST_HOME/index.before"
}

# run_lookup <id> — the command of Step 3, as it is written; sets OUT and RC
run_lookup() {
  local code
  code="$(command_with '3. ユーザーへの質問' 'kaizen-registry.sh')"
  RC=0
  OUT="$(cd "$PROJ" && KAIZEN_CLI_DIR="$KAIZEN_CLI_DIR" KAIZEN_KNOWLEDGE_DIR="$TEST_KNOWLEDGE_DIR" \
    REGISTRY_NAME=default PROJECT_ID="$1" bash -euc "$code" 2>&1)" || RC=$?
}

# Step 7: the file made from the template
make_summary() {
  sed -e 's/{{PROJECT_ID}}/demo/' -e 's/{{PROJECT_NAME}}/Typed Name/' -e 's/{{DATE}}/2026-06-01/g' \
    "$TEMPLATES/$1/docs/PROJECT_SUMMARY.md.template" > "$PROJ/docs/PROJECT_SUMMARY.md"
}

# Step 7, carrying the row over: each `frontmatter:` line replaces the line of its key
carry_over() {
  sed -n 's/^frontmatter: //p' <<<"$OUT" > "$TEST_HOME/lines"
  awk 'NR == FNR { k = $1; new[k] = $0; next }
       FNR == 1 { fences = 0 }
       /^---/ { fences++ }
       fences == 1 && ($1 in new) { print new[$1]; next }
       { print }' "$TEST_HOME/lines" "$PROJ/docs/PROJECT_SUMMARY.md" > "$TEST_HOME/summary"
  cp "$TEST_HOME/summary" "$PROJ/docs/PROJECT_SUMMARY.md"
}

# Step 9: register and rebuild the table; sets OUT
register_and_index() {
  OUT="$(bash "$REGISTRY" register "$REG" "$PROJ" --expect-id demo 2>&1; bash "$REGISTRY" sync-index "$REG" 2>&1)" || true
}

demo_row() { grep '^| demo ' "$REG/projects/INDEX.md" || true; }

test_row_is_shown_before_any_write() {
  local test_name="step 3: a row without a mirror is shown, and nothing is written"
  setup_hand_written "$test_name"
  local ok=0
  assert_output_contains "$(command_with '3. ユーザーへの質問' 'kaizen-registry.sh')" ' lookup ' "Step 3 has the command" || ok=1
  run_lookup demo
  if [ "$RC" -ne 0 ]; then echo "  FAIL: exit code $RC"; ok=1; fi
  assert_output_contains "$OUT" "details=none" || ok=1
  assert_output_contains "$OUT" "row=exists" || ok=1
  assert_output_contains "$OUT" "row_text: $ROW" "the row as it stands" || ok=1
  cmp -s "$TEST_HOME/index.before" "$REG/projects/INDEX.md" || { echo "  FAIL: the check changed INDEX.md"; ok=1; }
  if [ "$(ls "$REG/projects")" != "INDEX.md" ]; then echo "  FAIL: the check left files in projects/"; ok=1; fi

  # Neither a row nor a mirror: nothing that leads to a question.
  run_lookup another-id
  if [ "$RC" -ne 0 ]; then echo "  FAIL: exit code $RC"; ok=1; fi
  assert_output_contains "$OUT" "details=none" || ok=1
  assert_output_contains "$OUT" "row=none" || ok=1
  assert_output_not_contains "$OUT" "row_text:" || ok=1
  assert_output_not_contains "$OUT" "frontmatter:" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_carried_values_stay_in_the_table() {
  local test_name="steps 3, 7, 9: the values that are carried over are in the row after registering"
  local ok=0 lang
  for lang in en ja; do
    setup_hand_written "$test_name ($lang)"
    run_lookup demo
    make_summary "$lang"
    carry_over
    register_and_index
    assert_output_contains "$OUT" "details=created" || ok=1
    assert_output_contains "$OUT" "updated_ids=demo" || ok=1
    if [ "$(demo_row)" != "${ROW/2026-02-17/2026-06-01}" ]; then
      echo "  FAIL: name, status and keywords should be as they were ($lang)"
      echo "    before: $ROW"
      echo "    after:  $(demo_row)"
      ok=1
    fi
    teardown_test_env
  done
  record_result "$test_name" "$ok"
}

# Why the skill has to ask: what it says about the loss is true.
test_values_are_lost_without_a_word() {
  local test_name="step 3: without the question, the row is replaced and no output has the old values"
  setup_hand_written "$test_name"
  local ok=0
  make_summary en
  register_and_index
  if [ "$(demo_row)" != '| demo | Typed Name | planning |  | 2026-06-01 |' ]; then
    echo "  FAIL: unexpected row: $(demo_row)"; ok=1
  fi
  assert_output_contains "$OUT" "updated_ids=demo" || ok=1
  assert_output_not_contains "$OUT" "tidyverse" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_wording_of_the_row_branch() {
  local test_name="init skill: the row branch asks before it writes, and carries over through the frontmatter"
  setup_test_env "$test_name"
  local ok=0 q s7 s9
  q="$(section '3. ユーザーへの質問')"
  assert_output_contains "$q" '| `details=none` と `row=none` | 衝突なし。質問せずにチェック完了 |' "no row, no mirror: no question" || ok=1
  assert_output_contains "$q" '| `details=none` と `row=exists` | 下の「一覧に手書きの行だけがある」 |' "a row alone" || ok=1
  assert_output_contains "$q" '| `details=exists` | 下の「写しがある」 |' "a mirror" || ok=1
  assert_output_contains "$q" '| `status=error`（終了コード `3`） | `error` の内容をユーザーに表示して終了する' "an unreadable table is not 'no row'" || ok=1
  assert_output_contains "$q" '`row_text:` の行の値（名前・状態・キーワード・更新日）' "what is shown" || ok=1
  assert_output_contains "$q" '**答えを得るまで、何も書き込まない**' "nothing is written before the answer" || ok=1
  assert_output_contains "$q" '1. **引き継ぐ**（行がこのプロジェクトのものなら推奨）' "the first choice" || ok=1
  assert_output_contains "$q" '2. **引き継がない**' "the second choice" || ok=1
  assert_output_contains "$q" '3. **別の ID を入力** — 行が、同じ ID の別のプロジェクトのものである場合' "the third choice" || ok=1
  assert_output_contains "$q" '**`docs/PROJECT_SUMMARY.md` が既にある回**' "an existing summary has values of its own" || ok=1
  assert_output_contains "$q" '（名前・状態・キーワードが空の行） → 消えるものが無い。質問せずにチェック完了' "an empty row is no question" || ok=1
  assert_output_contains "$q" '3 つの値が行と同じなら、質問せずにチェック完了' "nothing differs: no question" || ok=1
  assert_output_not_contains "$q" 'test -f "$KAIZEN_KNOWLEDGE_DIR' "one check, not two" || ok=1

  s7="$(section '7. docs/PROJECT_SUMMARY.md の生成')"
  assert_output_contains "$s7" '**手書きの行を引き継ぐ場合**' "Step 7 takes the lines" || ok=1
  assert_output_contains "$s7" '行頭の `frontmatter: ` を除いた残りを、字下げと引用符ごと、そのまま写す' "how the lines are taken" || ok=1
  assert_output_contains "$s7" '一覧の行（`INDEX.md`）は、手で直さない' "the table is derived" || ok=1
  s9="$(section '9. プロジェクトレジストリへの登録')"
  assert_output_contains "$s9" '新しい ID で Step 3 の衝突チェックを行う' "an id that is changed later is checked too" || ok=1
  assert_output_contains "$s9" '`row_text:` の名前・状態・キーワードが残っていることを確かめる' "Step 9 looks at the result" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

# list_headings <dir> — the command of Step 2, as it is written; sets OUT and RC
list_headings() {
  local code
  code="$(command_with '2. 既存ファイルの確認' 'CLAUDE.md')"
  RC=0
  OUT="$(cd "$1" && KAIZEN_CLI_DIR="$KAIZEN_CLI_DIR" bash -euc "$code" 2>&1)" || RC=$?
}

test_sections_of_claude_md() {
  local test_name="step 2: the two sections are found in both languages, not in a code fence, and the file stays"
  setup_test_env "$test_name"
  local ok=0 lang s ref flow dir="$TEST_HOME/proj"
  mkdir -p "$dir"
  s="$(section '2. 既存ファイルの確認')"
  for lang in en ja; do
    # The headings of the table in Step 2 are those of the templates.
    if [ "$lang" = en ]; then
      ref='## Reference Documentation'; flow='### Kaizen-CLI Workflow'
    else
      ref='## リファレンスドキュメント'; flow='### Kaizen-CLI ワークフロー'
    fi
    assert_output_contains "$s" "\`$ref\`" "the table has the heading ($lang)" || ok=1
    assert_output_contains "$s" "\`$flow\`" "the table has the heading ($lang)" || ok=1
    cp "$TEMPLATES/$lang/CLAUDE.md.template" "$dir/CLAUDE.md"
    list_headings "$dir"
    if [ "$RC" -ne 0 ]; then echo "  FAIL: exit code $RC ($lang)"; ok=1; fi
    assert_output_contains "$OUT" ": $ref" "listed ($lang)" || ok=1
    assert_output_contains "$OUT" ": $flow" "listed ($lang)" || ok=1
    cmp -s "$TEMPLATES/$lang/CLAUDE.md.template" "$dir/CLAUDE.md" || { echo "  FAIL: the check changed CLAUDE.md"; ok=1; }
  done
  printf '# Mine\n\n```\n## Reference Documentation\n### Kaizen-CLI Workflow\n```\n' > "$dir/CLAUDE.md"
  list_headings "$dir"
  assert_output_contains "$OUT" ": # Mine" "the check ran" || ok=1
  assert_output_not_contains "$OUT" "Reference Documentation" "a heading in a fence is an example" || ok=1
  assert_output_not_contains "$OUT" "Kaizen-CLI Workflow" "a heading in a fence is an example" || ok=1

  assert_output_contains "$s" '**質問せずにスキップし、ファイルを変更しない**' "both there: no question" || ok=1
  assert_output_contains "$s" '**1 つでも欠けている**（一覧を取れなかった場合を含む） → ユーザーに以下の3択を提示' "one missing: the three choices" || ok=1
  assert_output_contains "$(section '6. CLAUDE.md の生成')" 'Step 2 でスキップになった回は、この Step を行わない' "Step 6 follows" || ok=1
  assert_output_contains "$(section '6. CLAUDE.md の生成')" 'リファレンスの節だけが欠けていれば、その中のワークフローの節を除く' "no section twice" || ok=1
  assert_output_contains "$(section '10. 完了確認')" '質問せずにスキップした回は、その理由も' "the report says so" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

echo "=== init skill: what is already there ==="
echo ""

test_row_is_shown_before_any_write
test_carried_values_stay_in_the_table
test_values_are_lost_without_a_word
test_wording_of_the_row_branch
test_sections_of_claude_md

print_results
