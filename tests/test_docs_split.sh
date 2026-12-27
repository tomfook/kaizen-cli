#!/bin/bash
# Tests for the way /kaizen-update-docs splits a file under docs/ that has grown
# too large, and moves the history of an item out of docs/NEXT_STEPS.md.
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
MOVE='項目の経緯を別ファイルに置く'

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

# command_of <pattern> — the first command in a code span of the section on moving an
# item. sed reads to the end: a reader that stops early (grep -m 1) ends the pipe
# with SIGPIPE, now and then.
command_of() { section "$CASES" "$MOVE" | tr '`' '\n' | grep -- "$1" | sed -n 1p; }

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

# move_item — the commands of the section, for the item on L6-L9
move_item() { in_project "$(fenced "$MOVE" bash 1 | sed 's/21,24p/6,9p/')"; }

# --- Test 1: moving an item, adding to it, and deleting it ---
test_move_item() {
  local test_name="docs split: the history of an item moves verbatim, is not overwritten, and can be read after the item is gone"
  setup_test_env "$test_name"
  local ok=0 line f cmd sha
  make_project
  f="$P/docs/next_steps/N12.md"
  cp "$P/docs/NEXT_STEPS.md" "$TEST_HOME/before.md"

  move_item
  [ "$RC" -eq 0 ] || { echo "  FAIL: the command of the section failed: $OUT"; ok=1; }
  [ "$(sed 1,2d "$f")" = "$(sed -n '6,9p' "$TEST_HOME/before.md")" ] || { echo "  FAIL: the text should be moved byte for byte"; ok=1; }
  [ "$(sed -n 1p "$f")" = "# N12" ] || { echo "  FAIL: the file should start with the number"; ok=1; }

  # The summary line in the form of the section is read as the same item.
  line="$(fenced "$MOVE" markdown 1)"
  has_in "$line" '経緯: `docs/next_steps/N12.md`' || ok=1
  awk -v line="$line" 'NR == 6 { print line } NR < 6 || NR > 9' "$TEST_HOME/before.md" > "$P/docs/NEXT_STEPS.md"
  OUT="$(inventory)"
  has_in "$OUT" "next_steps_ids=3 numbered, 0 without a number, 0 used twice; next N14 " || ok=1
  has_in "$OUT" "next_steps=0 unfolded observation(s)" "observations in the file of the item are not up for folding" || ok=1
  has_in "$OUT" "next_steps_files=1 file(s) in docs/next_steps/, 0 without an item" || ok=1
  hasnt_in "$OUT" "next_steps_file_no_item:" || ok=1

  # Nothing was lost, and the check sees it when something is.
  lost NEXT_STEPS.md next_steps
  if [ "$RC" -ne 0 ] || [ -n "$(printf '%s' "$OUT" | tr -d '\n')" ]; then echo "  FAIL: no line was lost, got: $OUT"; ok=1; fi
  sed '/続き/d' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
  lost NEXT_STEPS.md next_steps
  has_in "$OUT" "  続き" "a line that is in neither file is printed" || ok=1
  hasnt_in "$OUT" "N13" || ok=1

  # An observation that was added later survives a second run of the command.
  rm "$f" && cp "$P/docs/NEXT_STEPS.md" "$TEST_HOME/now.md" && cp "$TEST_HOME/before.md" "$P/docs/NEXT_STEPS.md"
  move_item
  cp "$TEST_HOME/now.md" "$P/docs/NEXT_STEPS.md"
  echo '- 観測（2026-12-03, #3, Opus 5.6）: c' >> "$f"
  move_item
  assert_file_contains "$f" "#3, Opus 5.6" || ok=1

  # Before the item is deleted: is everything committed?
  cmd="$(command_of '^git status --short docs/next_steps')"
  in_project "$cmd"
  [ -n "$OUT" ] || { echo "  FAIL: a file that is not committed should show"; ok=1; }
  git -C "$P" add docs && git -C "$P" commit -qm "move"
  in_project "$cmd"
  [ -z "$OUT" ] || { echo "  FAIL: a committed file should print nothing: $OUT"; ok=1; }

  # The item goes and its file stays: the inventory says so. Then both are gone,
  # and the history gives the full text back.
  sed '/N12\./d' "$TEST_HOME/now.md" > "$P/docs/NEXT_STEPS.md"
  OUT="$(inventory)"
  has_in "$OUT" "next_steps_file_no_item: docs/next_steps/N12.md" || ok=1
  git -C "$P" commit -qm "drop the item" -- docs/NEXT_STEPS.md
  cmd="$(command_of "^git log .*-S'N12.' -- docs/NEXT_STEPS.md")"
  in_project "$cmd"
  has_in "$(printf '%s\n' "$OUT" | sed -n 1p)" "drop the item" "the first line is the commit that deleted the item" || ok=1
  git -C "$P" rm -q docs/next_steps/N12.md && git -C "$P" commit -qm "drop the file"
  echo x > "$P/other" && git -C "$P" add other && git -C "$P" commit -qm "later"
  cmd="$(command_of '^git log .*-- docs/next_steps/N12.md')"
  in_project "$cmd"
  has_in "$(printf '%s\n' "$OUT" | sed -n 1p)" "drop the file" || ok=1
  sha="${OUT%% *}"
  cmd="$(command_of '^git show <1 行目のコミット>^:./docs/next_steps/N12.md')"
  in_project "${cmd/<1 行目のコミット>/$sha}"
  has_in "$OUT" "#3, Opus 5.6" || ok=1
  OUT="$(inventory)"
  has_in "$OUT" "; next N14 " "the number of a deleted item is not offered again" || ok=1
  hasnt_in "$OUT" "next_steps_file_no_item:" || ok=1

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

# --- Test 3: what the text says ---
test_text() {
  local test_name="docs split: the text says when to split, where to, and that size is no reason to delete"
  setup_test_env "$test_name"
  local ok=0 split move step1 step2 step3 step4 table d="$KAIZEN_CLI_DIR/docs" t="$KAIZEN_CLI_DIR/framework/templates" l
  local suggest="$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-suggest-next.md"
  split="$(section "$CASES" "$SPLIT")"
  move="$(section "$CASES" "$MOVE")"
  table="$(section "$SKILL" '分冊と読む条件')"
  step1="$(section "$SKILL" 'Step 1: 現状把握')"
  step2="$(section "$SKILL" 'Step 2: 作業履歴から更新候補を抽出')"
  step3="$(section "$SKILL" 'Step 3: 更新提案を一括表示')"
  step4="$(section "$SKILL" 'Step 4: 承認後に更新実行')"

  has_in "$table" "| \`doc_large:\` の行がある | \`$CASES_REF § $SPLIT\` |" || ok=1
  has_in "$table" "\`docs/next_steps/\` にファイルのある項目に、観測を足す・項目を閉じる・消す。" || ok=1
  has_in "$step1" "後者は、観測を足す・閉じる・着手する項目のファイルだけを読む" || ok=1
  has_in "$step2" "サイズだけを理由に、書いてあることを消さない" || ok=1
  has_in "$step2" "| **経緯を移す** | Step 1 の出力の \`next_steps_long:\` の行の項目" || ok=1
  has_in "$step2" "\`docs/next_steps/\` にファイルのある項目では、そのファイルの末尾に足す" || ok=1
  has_in "$step3" "- **\`docs/\` の大きさ**: [\`doc_large:\` の行を転記し、ファイルごとに、分ける（移す先、移すもの） / 残す（理由） / なし]" || ok=1
  has_in "$step4" "- \`docs/\` のファイルを分けた回は、\`doc_large:\` の行" || ok=1

  has_in "$split" "分ける先は、\`docs/\` の**サブディレクトリ**にする" "a second file directly under docs/ is read every time too" || ok=1
  has_in "$split" "**残すと決めたファイルは、理由を証跡に書く**" || ok=1
  has_in "$split" "**逐語で移す。打ち直さない**" || ok=1
  has_in "$split" "番号の無い決定は、番号を付けずに逐語で移す" || ok=1
  has_in "$(section "$CASES" '決定の原本と要約')" "全文が残るので、番号を付けない" "the two sections agree" || ok=1
  has_in "$split" "**以後の書き先を、\`CLAUDE.md\` に 1 行書く**" || ok=1
  has_in "$split" "移した記述は、ほかのプロジェクトから見えなくなる" || ok=1

  has_in "$move" "作り直さず（上書きすると、足した観測が消える）" || ok=1
  has_in "$move" "\`next_steps_fold:\` にも出ている項目は、畳まずに移す" || ok=1
  has_in "$(section "$CASES" '観測を畳む')" "\`next_steps_long:\` にも出ている項目は、畳まずに移す" || ok=1
  has_in "$move" "番号、件名、チェックボックスは変えない" || ok=1
  has_in "$move" "要約の行とファイルを、同じコミットで消す" || ok=1
  has_in "$move" "ほかの文書とコードから、\`docs/next_steps/\` のファイルを指さない" || ok=1
  has_in "$move" "続けた回数は、要約の行ではなく、ファイルの観測から数える" || ok=1

  # The marks in the text are the ones of the script.
  for l in 'DOC_CONSIDER_BYTES=61440' 'DOC_MUST_BYTES=102400' 'ITEM_LONG=1000'; do
    assert_file_contains "$BIN/kaizen-docs-inventory.sh" "$l" || ok=1
  done
  has_in "$step1" "\`consider\` は 61,440 バイト（60KB）超、\`over\` は 102,400 バイト（100KB）超" || ok=1
  has_in "$step1" "1,000 バイト以上の項目" || ok=1

  # A summary line is not enough to judge an item on.
  assert_file_contains "$suggest" "行に \`docs/next_steps/N12.md\` とある項目は要約なので、候補にする・見送ると書く前に、そのファイルを全文読む" || ok=1

  for l in ja en; do
    assert_file_contains "$t/$l/knowledge/meta/DOCUMENTATION_GUIDELINES.md" '`docs/next_steps/N<' || ok=1
  done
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
test_move_item
test_lost_lines
test_text

print_results
