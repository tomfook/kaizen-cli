#!/bin/bash
# Tests for the way /kaizen-update-docs splits a file under docs/ that has grown
# too large, and shortens the long items of docs/NEXT_STEPS.md in place.
# Usage: bash tests/test_docs_split.sh
#
# The two sections of CASES.md give the commands. They are copied from the text
# and run here in a throwaway project: a command that is changed there and does
# not do what the text says any more fails here. What the inventory prints for
# large files is tested in test_docs_inventory.sh.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

BIN="$KAIZEN_CLI_DIR/framework/bin"
SKILL_DIR="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs"
SKILL="$SKILL_DIR/SKILL.md"
CASES="$SKILL_DIR/CASES.md"
CASES_REF='.claude/skills/kaizen-update-docs/CASES.md'
SPLIT='docs/ の大きいファイルを分ける'
SHORTEN='長い項目をその場で縮める'

# --- Helpers ---

section() { bash "$BIN/kaizen-extract-section.sh" "$1" "$2"; }

# fenced <heading> <language> <n> — the body of the n-th fenced block of that language
fenced() {
  section "$CASES" "$1" | awk -v open="\`\`\`$2" -v want="$3" '
    { sub(/^ +/, "") }
    $0 == open { n++; inside = 1; next }
    $0 == "```" { inside = 0; next }
    inside && n == want { print }'
}

has_in() { assert_output_contains "$1" "$2" "${3:-should contain '$2'}"; }
hasnt_in() { assert_output_not_contains "$1" "$2" "${3:-should not contain '$2'}"; }

inventory() { bash "$BIN/kaizen-docs-inventory.sh" --project "$P" 2>&1 || true; }

# in_project <command text> — runs it in the project; sets OUT, RC
in_project() { RC=0; OUT="$(cd "$P" && bash -c "$1" 2>&1)" || RC=$?; }

# lost <summary file> <dir> — the command of the section that prints the lines that are gone
lost() {
  local cmd
  cmd="$(fenced "$SPLIT" bash 1 | sed "s|<一時ディレクトリ>|$TEST_HOME|; s|docs/<ディレクトリ>|docs/$2|; s|docs/PROJECT_SUMMARY.md|docs/$1|")"
  in_project "$cmd"
}

# make_project — a docs/NEXT_STEPS.md with a long item on four lines; sets P
make_project() {
  P="$TEST_HOME/proj"
  mkdir -p "$P/docs"
  printf '%s\n' '# Next Steps' '' '## Open items' '' '- **N11. 短い項目**: a' '- **N12. 長い [項目]**（2026-12-01, #1）: `x` *y* \n $HOME' \
    '  続き' '' '- 観測（2026-12-02, #2, Opus 5.6）: b' '- **N13. 次の項目**: c' '' '## Deferred' > "$P/docs/NEXT_STEPS.md"
  git -C "$P" init -q
  git -C "$P" config user.email t@example.com
  git -C "$P" config user.name t
  git -C "$P" add docs
  git -C "$P" commit -qm "one"
}

# --- Test 1: shortening an item in place ---
test_shorten_item() {
  local test_name="docs split: a shortened item stays one numbered item, and its full text is read from the commit it names"
  setup_test_env "$test_name"
  local ok=0 line sha check full
  make_project
  echo x > "$P/other" && git -C "$P" add other && git -C "$P" commit -qm "another file"

  # Is the text of now in the commit? Both answers, with the commands of the section.
  in_project "$(fenced "$SHORTEN" bash 1 | sed -n 1p)"
  sha="$OUT"
  [ "$(git -C "$P" log -1 --format=%s "$sha")" = "one" ] || { echo "  FAIL: the commit should be the last one of the file: $sha"; ok=1; }
  check="$(fenced "$SHORTEN" bash 1 | sed -n 2p | sed "s/<1 行目が返したコミット>/$sha/")"
  in_project "set -o pipefail; $check"
  if [ "$RC" -ne 0 ] || [ -n "$OUT" ]; then echo "  FAIL: the committed text should compare equal: $OUT"; ok=1; fi
  cp "$P/docs/NEXT_STEPS.md" "$TEST_HOME/before.md"
  echo '- **N14. 未コミット**: d' >> "$P/docs/NEXT_STEPS.md"
  in_project "$check"
  [ "$RC" -ne 0 ] || { echo "  FAIL: a change that is not committed should show"; ok=1; }

  # The summary in the form of the section is read as the same item, with nothing to fold.
  line="$(fenced "$SHORTEN" markdown 1 | sed "s/<コミット>/$sha/")"
  has_in "$line" "全文: \`git show $sha:./docs/NEXT_STEPS.md\`" || ok=1
  awk -v line="$line" 'NR == 6 { print line } NR < 6 || NR > 9' "$TEST_HOME/before.md" > "$P/docs/NEXT_STEPS.md"
  git -C "$P" commit -qm "shorten" -- docs/NEXT_STEPS.md
  OUT="$(inventory)"
  has_in "$OUT" "next_steps_ids=3 numbered, 0 without a number, 0 used twice; next N14 " || ok=1
  has_in "$OUT" "next_steps=0 unfolded observation(s)" || ok=1

  # The full text, after the item was shortened; N12 only, not N112 or a mention of it.
  full="$(fenced "$SHORTEN" bash 2 | sed "s/<コミット>/$sha/")"
  in_project "$full"
  [ "$OUT" = "$(sed -n 6p "$TEST_HOME/before.md")" ] || { echo "  FAIL: the item should come back as it was: $OUT"; ok=1; }

  # Not tracked by git: no commit is named, so there is nothing to point at.
  git -C "$P" rm -q --cached docs/NEXT_STEPS.md && git -C "$P" commit -qm "untrack"
  mv "$P/docs/NEXT_STEPS.md" "$P/docs/NEW.md"
  in_project "$(fenced "$SHORTEN" bash 1 | sed -n 1p | sed 's/NEXT_STEPS/NEW/')"
  [ -z "$OUT" ] || { echo "  FAIL: an untracked file should name no commit: $OUT"; ok=1; }

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: the check for lost lines ---
test_lost_lines() {
  local test_name="docs split: a line that was moved is found, a line that was dropped is printed, one of two equal lines as well"
  setup_test_env "$test_name"
  local ok=0
  P="$TEST_HOME/proj"
  mkdir -p "$P/docs/figures"
  printf '%s\n' '# S' '' '- 図 1 だけの判断 [x] *い*' '- same' '- same' '- 全体の判断' '- 落とす行' '' > "$TEST_HOME/before.md"
  printf '%s\n' '# S' '' '- same' '- 全体の判断' > "$P/docs/PROJECT_SUMMARY.md"
  printf '%s\n' '# 図 1' '' '- 図 1 だけの判断 [x] *い*' > "$P/docs/figures/fig1.md"
  lost PROJECT_SUMMARY.md figures
  has_in "$OUT" "- 落とす行" || ok=1
  has_in "$OUT" "- same" "one of two equal lines is gone" || ok=1
  hasnt_in "$OUT" "図 1 だけ" || ok=1
  hasnt_in "$OUT" "全体の判断" || ok=1

  # Without the copy nothing was compared, and that is not silent.
  rm "$TEST_HOME/before.md"
  lost PROJECT_SUMMARY.md figures
  has_in "$OUT" "No such file" || ok=1

  # The script the section sends a whole section to works into a subdirectory.
  if command -v python3 >/dev/null 2>&1; then
    printf '%s\n' '# S' '' '## A' '' 'a' '' '## 図 2' '' 'b' > "$P/docs/PROJECT_SUMMARY.md"
    in_project "python3 '$BIN/kaizen-split-section.py' --src docs/PROJECT_SUMMARY.md --dst docs/figures/fig2.md --title '図 2' --heading '図 2' --apply"
    has_in "$OUT" "status=applied" || ok=1
    assert_file_contains "$P/docs/PROJECT_SUMMARY.md" "(./figures/fig2.md#" "the pointer goes into the subdirectory" || ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- What a summary that has become a log is turned back into ---
test_summary_text() {
  local test_name="docs split: the current state is rewritten, not added to, and a decision leaves the summary only when it has an original"
  setup_test_env "$test_name"
  local ok=0 s step2 step3 step4 name='PROJECT_SUMMARY を要約に戻す' t="$KAIZEN_CLI_DIR/framework/templates"
  s="$(section "$CASES" "$name")"
  step2="$(section "$SKILL" 'Step 2: 作業履歴から更新候補を抽出')"
  step3="$(section "$SKILL" 'Step 3: 更新提案を一括表示')"
  step4="$(section "$SKILL" 'Step 4: 承認後に更新実行')"

  has_in "$(section "$SKILL" '分冊と読む条件')" "| \`summary_long:\` か \`summary_decisions:\` の行がある | \`$CASES_REF § $name\` |" || ok=1
  has_in "$step2" "**現在の状態は、足さずに書き換える**: 日付つきの経過を書かない" "the rule stands without the supporting file" || ok=1
  has_in "$step3" "- **PROJECT_SUMMARY の要約**: [" || ok=1
  has_in "$step4" "- 要約を直した回は、\`summary_long:\` と \`summary_decisions:\` の行" || ok=1

  has_in "$s" "見直しのきっかけであって上限ではない" || ok=1
  has_in "$s" "| 経過ではない（仕様、制約、結果の説明など） | 残す。" || ok=1
  has_in "$s" "行を逐語で \`docs/\` のサブディレクトリに移す" || ok=1
  has_in "$s" "\`git show HEAD:./docs/PROJECT_SUMMARY.md | cmp - docs/PROJECT_SUMMARY.md\` が何も出さない" || ok=1
  has_in "$s" "**経過に紛れたものを拾う**" || ok=1
  has_in "$s" "経過を複数の行や箇条書きに分けるだけにしない" "that only silences the script" || ok=1
  has_in "$s" "置き場として \`docs/PROJECT_SUMMARY.md\` を案内していれば" || ok=1
  has_in "$s" "件数を合わせるために削らない" || ok=1
  has_in "$s" "**削る前に、原本（\`docs/decisions/D<番号>.md\`）があることを確かめる**" || ok=1
  has_in "$s" "番号の無い行は、原本が無いまま削らない（\`$CASES_REF § 決定の原本と要約\` の 7 と 8 で扱う）。そこで原本を作った行は、ほかの行と同じに扱う" || ok=1

  assert_file_contains "$t/ja/docs/PROJECT_SUMMARY.md.template" "現在の状態は、足さずに書き換えます" || ok=1
  assert_file_contains "$t/en/docs/PROJECT_SUMMARY.md.template" "Current state: rewrite it, do not add to it." || ok=1
  assert_file_contains "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "の現在の状態**: 足さずに書き換える" || ok=1
  assert_file_contains "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "**: rewrite it, do not add to it." || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: what the text says ---
test_text() {
  local test_name="docs split: the text says when to split, where to, and that size is no reason to delete"
  setup_test_env "$test_name"
  local ok=0 split shorten step1 step2 step3 step4 table d="$KAIZEN_CLI_DIR/docs" t="$KAIZEN_CLI_DIR/framework/templates" l
  local suggest="$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-suggest-next.md"
  split="$(section "$CASES" "$SPLIT")"
  shorten="$(section "$CASES" "$SHORTEN")"
  table="$(section "$SKILL" '分冊と読む条件')"
  step1="$(section "$SKILL" 'Step 1: 現状把握')"
  step2="$(section "$SKILL" 'Step 2: 作業履歴から更新候補を抽出')"
  step3="$(section "$SKILL" 'Step 3: 更新提案を一括表示')"
  step4="$(section "$SKILL" 'Step 4: 承認後に更新実行')"

  has_in "$table" "| \`doc_large:\` の行がある | \`$CASES_REF § $SPLIT\` |" || ok=1
  has_in "$table" "| \`next_steps_long:\` の行がある。要約に \`全文: git show …\` とある項目に着手する・閉じる | \`$CASES_REF § $SHORTEN\` |" || ok=1
  has_in "$step2" "サイズだけを理由に、書いてあることを消さない" || ok=1
  has_in "$step2" "| **縮める** | Step 1 の出力の \`next_steps_long:\` の行の項目" || ok=1
  has_in "$step2" "\`docs/NEXT_STEPS.md\` は、分けずに縮める" || ok=1
  has_in "$step3" "- **\`docs/\` の大きさ**: [\`doc_large:\` の行を転記し、ファイルごとに、分ける（移す先、移すもの） / 縮める（項目の番号、全文のあるコミット） / 残す（理由） / なし]" || ok=1
  has_in "$step4" "- \`docs/\` のファイルを分けた・縮めた回は、\`doc_large:\` の行" || ok=1

  has_in "$split" "分ける先は、\`docs/\` の**サブディレクトリ**にする" "a second file directly under docs/ is read every time too" || ok=1
  has_in "$split" "**残すと決めたファイルは、理由を証跡に書く**" || ok=1
  has_in "$split" "**逐語で移す。打ち直さない**" || ok=1
  has_in "$split" "番号の無い決定は、番号を付けずに逐語で移す" || ok=1
  has_in "$(section "$CASES" '決定の原本と要約')" "全文が残るので、番号を付けない" "the two sections agree" || ok=1
  has_in "$split" "**以後の書き先を、\`CLAUDE.md\` に 1 行書く**" || ok=1
  has_in "$split" "移した記述は、ほかのプロジェクトから見えなくなる" || ok=1

  has_in "$split" "| \`docs/NEXT_STEPS.md\` | 分けない" "all items stay in one file" || ok=1
  has_in "$shorten" "\`next_steps_fold:\` にも出ている項目は、畳まずに縮める" || ok=1
  has_in "$(section "$CASES" '観測を畳む')" "\`next_steps_long:\` にも出ている項目は、畳まずに縮める" || ok=1
  has_in "$shorten" "縮めない（消した文を戻せない）" || ok=1
  has_in "$shorten" "記憶からではなく、項目の全文を読んで書く。番号、件名、チェックボックス、置き場" || ok=1
  has_in "$shorten" "残すもの: まだ決めていないこと、残っている案、見直すきっかけ、入れた手当てと閉じる条件、続けて問題の無かった回数" || ok=1
  has_in "$shorten" "要約だけで決めない" || ok=1
  # What a summary dropped is seen only beside the old text.
  has_in "$shorten" "- **書いたあとで、旧い文と読み比べる**: \`git diff -U0 -- docs/NEXT_STEPS.md\` の" || ok=1
  has_in "$shorten" "見た件数を、最後の報告に書く（\`縮めた項目: N 件、旧い文と読み比べた N 件" || ok=1
  has_in "$(cat "$d/DESIGN_PRINCIPLES.md")" "The old text and the summary are then read side by side" || ok=1
  has_in "$(cat "$d/DESIGN_PRINCIPLES.ja.md")" "旧い文と要約を読み比べる" || ok=1
  has_in "$shorten" "違いが出たら、まだコミットしていない変更がある。先にコミットするか、次の回に縮める" || ok=1
  has_in "$shorten" "| grep -F -- '**N12. '" "the asterisks are characters, not a pattern" || ok=1
  has_in "$shorten" "件数が減っていないことを見る" || ok=1

  # The marks in the text are the ones of the script.
  for l in 'DOC_CONSIDER_BYTES=61440' 'DOC_MUST_BYTES=102400' 'ITEM_LONG=1000'; do
    assert_file_contains "$BIN/kaizen-docs-inventory.sh" "$l" || ok=1
  done
  has_in "$step1" "\`consider\` は 61,440 バイト（60KB）超、\`over\` は 102,400 バイト（100KB）超" || ok=1
  has_in "$step1" "1,000 バイト以上の項目" || ok=1

  # A summary line is not enough to judge an item on.
  assert_file_contains "$suggest" "とある項目は要約なので、候補にする・見送ると書く前に、全文を読む" || ok=1

  assert_file_contains "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "長い項目を、同じ場所で 1 行の要約に縮め" || ok=1
  assert_file_contains "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "its long items are shortened in place" || ok=1
  assert_file_contains "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "**サイズ**: \`docs/\` の直下のファイルは" || ok=1
  assert_file_contains "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "**Size**: \`/kaizen-update-docs\` reads the files directly under \`docs/\` in full" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "**毎回読むファイルには大きさの目安を置き、" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "**A file that is read on every run has a size mark," || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "- **\`docs/\` のファイルが大きくなったら**: " || ok=1
  assert_file_contains "$d/QUICKSTART.md" "- **When a file under \`docs/\` grows large**: " || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run ---
echo "=== docs split tests ==="
echo ""
test_shorten_item
test_lost_lines
test_summary_text
test_text

print_results
