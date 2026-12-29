#!/bin/bash
# Tests for the questions of the init skill (Step 3): the language of a registry
# is known before it is chosen, and what the project's documents already say is
# proposed as the answers (Step 7 writes it).
# Usage: bash tests/test_kaizen_init_materials.sh
#
# What Claude reads, proposes, or asks is not run: for that, only the wording is
# held. The places that Step 7 names are looked up in the templates, and a file
# filled in that way is registered in a throwaway registry.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

INIT_SKILL="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-init-project/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
REGISTRY="$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh"
TEMPLATES="$KAIZEN_CLI_DIR/framework/templates"

section() { bash "$EXTRACT" "$INIT_SKILL" "$1"; }

test_language_before_the_choice() {
  local test_name="init skill: the language is shown with each registry, and .lang is read in one place"
  setup_test_env "$test_name"
  local ok=0 q
  assert_output_contains "$(section '1. 環境検証')" '`registry:` の行' "Step 1 names the lines" || ok=1
  q="$(section '3. ユーザーへの質問')"
  assert_output_contains "$q" '**レジストリを最初に決める**' "the registry comes first" || ok=1
  assert_output_contains "$q" '選択肢には、`registry:` の行の言語を並べて示し' "the choices have the language" || ok=1
  assert_output_contains "$q" '選ぶ前に伝える' "before the choice" || ok=1
  assert_output_contains "$q" '`lang=unknown` のレジストリが選ばれたら、括弧の理由をユーザーに示して終了する' "unknown is not en" || ok=1
  assert_output_contains "$q" '**このスキルから `.lang` を書き換えない**' "it holds for other projects too" || ok=1
  assert_output_not_contains "$(cat "$INIT_SKILL")" '`$REGISTRY_DIR/.lang` から言語を読み取る' "one reader" || ok=1
  assert_output_not_contains "$(cat "$INIT_SKILL")" '`knowledge/.lang`（無ければ' "one reader, for a restore too" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_language_in_the_quickstart() {
  local test_name="quickstart: both languages say how the language of a registry is changed"
  setup_test_env "$test_name"
  local ok=0
  assert_file_contains "$KAIZEN_CLI_DIR/docs/QUICKSTART.md" '(./CUSTOMIZATION.md#template-language)' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/CUSTOMIZATION.md" '### Template Language' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/QUICKSTART.ja.md" '(./CUSTOMIZATION.ja.md#テンプレート言語)' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/CUSTOMIZATION.ja.md" '### テンプレート言語' || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_wording_of_the_proposals() {
  local test_name="init skill: what the documents say is proposed, never guessed, and written as approved"
  setup_test_env "$test_name"
  local ok=0 q
  q="$(section '3. ユーザーへの質問')"
  assert_output_contains "$q" 'プロジェクト直下の `README` と `CLAUDE.md`、`docs/` 直下の文書' "what is read" || ok=1
  assert_output_contains "$q" '| プロジェクト名 | PROJECT_SUMMARY.md, LEARNINGS.md | 必須 | 資料からの案。無ければ「—」（質問する） |' "the table agrees" || ok=1
  assert_output_contains "$q" '| 任意 | 資料からの案。無ければ、質問せずに空けておく |' "no new questions" || ok=1
  assert_output_contains "$q" '**読み取れない項目を、推測で埋めない**' "no guesses" || ok=1
  assert_output_contains "$q" '承認のあとには訳さない' "what is approved is what is written" || ok=1
  assert_output_contains "$q" '読んだ資料を 1 行で添える（無かった回は「読んだ資料: なし」）' "a skipped reading can be seen" || ok=1
  assert_output_contains "$q" '**答えを得るまで、何も書き込まない**。承認された案も' "nothing is written before the answer" || ok=1
  assert_output_contains "$q" '資料が無ければ、案は作らず、必須の項目だけを質問する' "no documents: as before" || ok=1
  assert_output_contains "$q" '任意の項目は、質問の一覧に載せず、空けておく' "an optional item is not asked" || ok=1
  assert_output_contains "$q" 'プロジェクト名は訳さず、資料の表記のまま示す' "a name is not translated" || ok=1
  assert_output_contains "$(section '10. 完了確認')" '空けてある項目' "the report names what is blank" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

# The places of the table in Step 7 are those of the templates, and keywords
# written in its form reach the registry's table.
test_places_in_the_templates() {
  local test_name="step 7: the places it names are in both templates, and the keywords reach the table"
  local ok=0 lang s t over stack
  s="$(section '7. docs/PROJECT_SUMMARY.md の生成')"
  assert_output_contains "$s" '（`["語", "語"]` の形。1 語ずつ引用符で囲む）' "the form of the keywords" || ok=1
  assert_output_contains "$s" '資料からの案と両方ある項目は、引き継ぐ行の値を使う' "the row wins" || ok=1
  for lang in en ja; do
    setup_test_env "$test_name ($lang)"
    t="$TEMPLATES/$lang/docs/PROJECT_SUMMARY.md.template"
    if [ "$lang" = en ]; then over='Overview'; stack='Tech Stack'; else over='概要'; stack='技術スタック'; fi
    assert_output_contains "$s" "\`## $over\`" "named ($lang)" || ok=1
    assert_output_contains "$s" "\`## $stack\`" "named ($lang)" || ok=1
    grep -qE '^(\(|（)' <<<"$(bash "$EXTRACT" "$t" "$over")" || { echo "  FAIL: no guidance text under $over"; ok=1; }
    grep -qE '^- (\(|（)' <<<"$(bash "$EXTRACT" "$t" "$stack")" || { echo "  FAIL: no guidance item under $stack"; ok=1; }
    if [ "$(grep -cF 'keywords: []' "$t")" != 1 ]; then echo "  FAIL: keywords: [] ($lang)"; ok=1; fi

    mkdir -p "$TEST_KNOWLEDGE_DIR/default/projects" "$TEST_HOME/demo/docs"
    echo "$lang" > "$TEST_KNOWLEDGE_DIR/default/.lang"
    sed -e 's/{{PROJECT_ID}}/demo/' -e 's/{{PROJECT_NAME}}/Demo/' -e 's/{{DATE}}/2026-06-01/g' \
      -e 's/keywords: \[\]/keywords: ["C#", "a, b", "日本語"]/' "$t" > "$TEST_HOME/demo/docs/PROJECT_SUMMARY.md"
    bash "$REGISTRY" register "$TEST_KNOWLEDGE_DIR/default" "$TEST_HOME/demo" --expect-id demo >/dev/null 2>&1 || ok=1
    bash "$REGISTRY" sync-index "$TEST_KNOWLEDGE_DIR/default" >/dev/null 2>&1 || ok=1
    assert_file_contains "$TEST_KNOWLEDGE_DIR/default/projects/INDEX.md" '| demo | Demo | planning | C#, a, b, 日本語 | 2026-06-01 |' || ok=1
    teardown_test_env
  done
  record_result "$test_name" "$ok"
}

echo "=== init skill: the questions ==="
echo ""

test_language_before_the_choice
test_language_in_the_quickstart
test_wording_of_the_proposals
test_places_in_the_templates

print_results
