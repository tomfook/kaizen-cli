#!/bin/bash
# Tests for what an approval of /kaizen-update-docs covers, for the commit step
# that follows the registry sync, and for the completion checklist.
# Usage: bash tests/test_update_docs_flow.sh
#
# Most of what is fixed here is wording: the command is read by a model, and a
# rule that is dropped from it fails silently. Seven tests run the scripts the
# wording relies on, in isolated temp directories: the order "sync, then
# commit" (the commit checklist asks the registry whether what is committed
# has been mirrored), the search for an old word before anything is edited,
# which commit the inventory line has to name when the knowledge repository
# moves during a run, the search that stands in for the reference check in
# a project that is not a git repository, the diff that decides which
# entries a narrowed inventory judges again, the inventory line that a second
# run on the same day rewrites, and the comparison before a sync into a
# knowledge directory that is not a git repository.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

UPDATE_DOCS_DIR="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs"
UPDATE_DOCS="$UPDATE_DOCS_DIR/SKILL.md"
REF_CHECK="$UPDATE_DOCS_DIR/REF_CHECK.md"
CASES="$UPDATE_DOCS_DIR/CASES.md"
COMMITTING="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-committing-project/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
REGISTRY="$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh"
KC="$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh"
REF_GREP="$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py"
INVENTORY="$KAIZEN_CLI_DIR/framework/bin/kaizen-learnings-inventory.sh"
SEARCH="$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh"
CHECK_REFS="$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py"

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# --- Helpers ---
# The awk programs that cut a part out of a text read it to the end: one that
# exits early kills the printf that feeds it now and then (SIGPIPE), and pipefail
# with set -e then ends the whole file.

# section <heading> [file] — the body of one section of the command (fence-aware);
# a section that is read on a condition lives in $REF_CHECK or $CASES
section() { bash "$EXTRACT" "${2:-$UPDATE_DOCS}" "$1"; }

# template — the proposal template of Step 3 (the first fenced block of the step)
template() {
  section 'Step 3: 更新提案を一括表示' \
    | awk '$0 == "```markdown" && !seen { seen = 1; inside = 1; next } inside && $0 == "```" { inside = 0 } inside { print }'
}

# after_template — what Step 3 says after the template is closed
after_template() {
  section 'Step 3: 更新提案を一括表示' \
    | awk '$0 == "```markdown" && !seen { seen = 1; inside = 1; next } inside && $0 == "```" { inside = 0; past = 1; next } past { print }'
}

# line_of <text> <fixed string> — the number of the first line that contains it (empty when none)
line_of() { printf '%s\n' "$1" | grep -nF -- "$2" | head -1 | cut -d: -f1; }

# in_order <text> <first> <second> [message]
in_order() {
  local a b
  assert_one_line "$2" && assert_one_line "$3" || return 1
  a="$(line_of "$1" "$2")"
  b="$(line_of "$1" "$3")"
  if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; then return 0; fi
  echo "  FAIL: ${4:-'$2' should come before '$3'} (lines: '${a:-none}', '${b:-none}')"
  return 1
}

# run_in <cwd> <command...> — sets OUT (stdout + stderr) and RC
run_in() {
  local dir="$1"
  shift
  RC=0
  OUT=$(cd "$dir" && "$@" 2>&1) || RC=$?
}

has() { assert_output_contains "$OUT" "$1" "${2:-output should contain '$1'}"; }
rc_is() {
  if [ "$RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: exit code $RC (want $1)"
  printf '%s\n' "$OUT" | sed 's/^/    | /'
  return 1
}

# --- Test 1: the proposal ends with the range of the approval ---
test_scope_in_template() {
  local test_name="Step 3: the template ends with the range of the approval, and the answers include one that leaves the commit out"
  setup_test_env "$test_name"
  local ok=0 tpl item
  tpl="$(template)"

  assert_output_contains "$tpl" "### この承認に含まれる実行範囲" || ok=1
  for item in \
    "- **更新（Step 4）**: 上の提案（別枠の項目を除く）と、作業中に出た残件の \`docs/NEXT_STEPS.md\` への起票" \
    "- **レジストリ同期（Step 5〜6）**: [あり — 自分のプロジェクトのミラーと INDEX を、\`knowledge/\` のリポジトリにコミットする / なし（理由: " \
    "- **プロジェクト内のコミット（Step 7）**: [あり — ファイル名を列挙、N コミット、コミット先: <ブランチ>（いまのブランチ / 切り替える / 新しく切る。根拠: <決まりの場所 / 履歴>） / なし（理由: git の管理外、変更なし）]" \
    "- **含まないもの**: push（どのリポジトリにも行わない）、選ばれなかった別枠の項目、上にも、選ばれた項目の「コミットに加わるファイル」にも無いファイルのコミット" \
    "- **省く Step**: [なし / Step N（理由）]"; do
    assert_output_contains "$tpl" "$item" "the range should have the line '$item'" || ok=1
  done
  assert_output_contains "$tpl" \
    "承認しますか？（はい / はい（コミットは見送り） / はい + 別枠の記号 / いいえ / ステップバイステップで確認）" || ok=1
  assert_output_not_contains "$tpl" "承認しますか？（はい / いいえ / ステップバイステップで確認）" \
    "the three-answer question should be gone" || ok=1

  # The range is the last thing before the question, after the evidence and the separate items.
  in_order "$tpl" "### 実施の証跡" "### 別枠の項目" || ok=1
  in_order "$tpl" "### 別枠の項目" "### この承認に含まれる実行範囲" || ok=1
  in_order "$tpl" "### この承認に含まれる実行範囲" "承認しますか？" || ok=1
  in_order "$tpl" "- **省く Step**" "承認しますか？" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: what a bare "yes" does not cover is listed apart ---
test_separate_items_in_template() {
  local test_name="Step 3: memory deletions and bulk rewrites are listed apart, each with where it goes when it is not chosen"
  setup_test_env "$test_name"
  local ok=0 tpl
  tpl="$(template)"

  assert_output_contains "$tpl" "### 別枠の項目（「はい」に含めない。無ければ「なし」と書く）" || ok=1
  assert_output_contains "$tpl" "| 記号 | 項目 | 別枠にした理由 | 選ぶとコミットに加わるファイル | 選ばれなかったときの行き先 |" || ok=1
  assert_output_contains "$tpl" "| A | memory の削除: [ファイル名] | 消すと戻せない | なし（git の管理外） | memory を残す |" || ok=1
  # A chosen item can add files to the commit: they are named before the answer (#143).
  assert_output_contains "$tpl" "| [ファイル名を列挙 / なし（下に列挙済み）] | \`docs/NEXT_STEPS.md\` に起票（既定）" || ok=1
  assert_output_contains "$tpl" \
    "| \`docs/NEXT_STEPS.md\` に起票（既定） / 記録せずに破棄 |" "filing is the default destination" || ok=1

  # The evidence carries the two checks that used to have no slot.
  assert_output_contains "$tpl" "- **旧い語の残り**: この提案で消える・書き換わる語（状態・名称・値）は [語 / なし]。" || ok=1
  assert_output_contains "$tpl" "承認を求める前に \`--term\` で探した結果: 上の提案に無いファイルのヒット [ファイル / なし]" || ok=1
  assert_output_contains "$tpl" \
    "- **完了時チェックリスト**: [項目ごとの結果 / 対象外（\`status\` を \`completed\` に変えない回）]" || ok=1

  # The inventory of the memory files points at the separate items.
  assert_output_contains "$(section 'Step 2: 作業履歴から更新候補を抽出')" \
    "memory の削除（削除漏れ・陳腐化・昇格後）は、Step 3 の別枠の項目に並べ、承認されたものだけを消す。" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: the rules of the range ---
test_scope_rules() {
  local test_name="Step 3: the rules say what a yes covers, and none of them lets a push in"
  setup_test_env "$test_name"
  local ok=0 rules item
  rules="$(after_template)"

  assert_output_contains "$rules" "**承認範囲のルール**: 承認が何を覆うかは、承認の前に書く。" || ok=1
  for item in \
    "- **覆うのは「この承認に含まれる実行範囲」に書いたものだけ**" \
    "- **コミットの依頼は、この承認の代わりにならない**" \
    "- **コミットするファイルは、名前で列挙する**" \
    "- **別枠の項目を選ぶと増えるファイルは、その項目の行に書く**" \
    "- **コミットを分けるなら、ここで決める**（Step 4 の編集を始める前）" \
    "- **memory の削除は「はい」に含めない**" \
    "- **件数の多い機械的な書き換えと、今回の作業から直接は出てこない更新は、別枠の項目にする**" \
    "- **提案の本文で触れた未処理の項目は、すべて提案か別枠の項目に載せる**" \
    "- **旧い語は、承認の前に探す**" \
    "- **方針を質問で先に決めた回も、Step 3 を省かない**"; do
    assert_output_contains "$rules" "$item" "the rules should include '$item'" || ok=1
  done

  # The branch is settled before the answer: the commit skill is loaded in Step 7 only (#187).
  assert_output_contains "$rules" \
    "- **コミット先のブランチも、ここで決める**: 提案を書く前に \`.claude/skills/kaizen-committing-project/COMMIT_CASES.md § ブランチ\` を読み、名前と根拠を範囲に書く。いまのブランチに続けてコミットする回も同じである（確かめずに、いまのブランチの名前を書かない）" || ok=1
  if ! bash "$EXTRACT" "$(dirname "$COMMITTING")/COMMIT_CASES.md" 'ブランチ' >/dev/null 2>&1; then
    echo "  FAIL: the section on the branch that Step 3 points at should exist"
    ok=1
  fi
  assert_output_contains "$rules" "push は、どの承認にも含めない（行わない）。" || ok=1
  assert_output_contains "$rules" "コミットを範囲に入れた回は、「はい（コミットは見送り）」の選択肢を必ず並べる" \
    "a commit is in the range only next to the answer that leaves it out" || ok=1
  assert_output_contains "$rules" "提案を書く前に \`git status --short\` で確かめる。列挙しなかった未コミットの変更は、コミットしない" || ok=1
  assert_output_contains "$rules" "記号を挙げた承認は、その列のファイルのコミットも覆う（「コミットは見送り」の回を除く）。どの列挙にも無いファイルを変更することになったら、コミットの前にユーザーに確認する。" || ok=1
  assert_output_contains "$rules" "同じファイルが 2 つの意図に現れたら、分けずに 1 コミットにし、メッセージに両方を書く" || ok=1
  assert_output_contains "$rules" "コミットが 1 件も無いリポジトリ（\`git log --oneline -1\` が何も返さない）でも、1 コミットにする" || ok=1
  assert_output_contains "$rules" "memory は git の管理外にあり、消すと戻せない。" || ok=1
  assert_output_contains "$rules" "docs に転記してから消す昇格も、消す部分は別枠である" || ok=1
  assert_output_contains "$rules" "既定は \`docs/NEXT_STEPS.md\` への起票で、破棄は、ユーザーがそう言ったときだけにする" || ok=1
  assert_output_contains "$rules" "「別件」「参考までに」「今回は含めない」と前置きした観察も同じである。" || ok=1
  assert_output_contains "$rules" "書き終えたら提案を 1 回読み返し、載っていない言及が無いかを確かめる" || ok=1
  assert_output_contains "$rules" \
    'python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project . --term <語>' || ok=1
  assert_output_contains "$rules" "提案に無いファイルのヒットは、提案に足す。" || ok=1
  assert_output_contains "$rules" "方針の合意と、実行範囲の承認は別である" || ok=1

  # Nothing in the command tells its reader to push.
  if grep -nF 'git push' "$UPDATE_DOCS_DIR"/*.md "$COMMITTING" >/dev/null 2>&1; then
    echo "  FAIL: neither the command nor the commit skill should carry a 'git push' line"
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3b: a commit request does not start the command, and does not stand in for its approval ---
test_commit_request() {
  local test_name="commit request: both files give it the same range, the sync of the registry and nothing else in knowledge/"
  setup_test_env "$test_name"
  local ok=0 rules range heading='コミットの依頼が覆う範囲'
  rules="$(after_template)"

  assert_output_contains "$rules" \
    "「コミットして」という依頼が含むのは、プロジェクト内のコミットと、レジストリの同期だけである（範囲の一覧は \`.claude/skills/kaizen-committing-project/SKILL.md § $heading\`）" || ok=1
  assert_output_contains "$rules" "依頼がそれだけの回は、このコマンドを始めず、\`kaizen-committing-project\` スキルでコミットする。" || ok=1
  assert_output_contains "$rules" "このコマンドを始めた回は、依頼にコミットが入っていても、Step 3 の提案を出して承認を待つ" || ok=1

  # The section the command points at exists, and says the same.
  range="$(bash "$EXTRACT" "$COMMITTING" "$heading" 2>&1)" || ok=1
  assert_output_contains "$range" "| プロジェクト内の変更のコミット | 含む |" || ok=1
  assert_output_contains "$range" "その \`knowledge/\` のリポジトリへのコミット） | 含む。" || ok=1
  assert_output_contains "$range" "（\`/kaizen-update-docs\`） | 含まない。コミットの依頼から、同コマンドを始めない |" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: a session that cannot ask ---
test_noninteractive() {
  local test_name="Step 3: a session that cannot ask writes the direct record only, and skips nothing but the wait"
  setup_test_env "$test_name"
  local ok=0 rules
  rules="$(after_template)"

  assert_output_contains "$rules" \
    "**ユーザーに確認できないセッション**（\`claude -p\`、スケジュール実行、ほかのエージェントからの起動）: 承認を待てない。" || ok=1
  assert_output_contains "$rules" "\`.claude/skills/kaizen-update-docs/CASES.md § ユーザーに確認できないセッション\` を読み、その表に従う。" || ok=1

  rules="$(section 'ユーザーに確認できないセッション' "$CASES")" || ok=1
  assert_output_contains "$rules" \
    "| 作業の直接の成果物（今回の作業内容の記録、完了マーク、作業で作ったファイルへのポインタ） | 承認を待たずに Step 4 で書く。Step 5〜6 も実行する |" || ok=1
  assert_output_contains "$rules" \
    "| それ以外（判断を \`docs/decisions/\`・Design Decisions・\`CLAUDE.md\` に書くこと、既存の記述の書き直し・削除、構成の変更、棚卸しによる削除、別枠の項目） | 実行しない。提案として最後の報告に残す |" || ok=1
  assert_output_contains "$rules" \
    "| プロジェクト内のコミット（Step 7） | 起動した指示がコミットを求めている回だけ行う。求めていなければ行わず、未コミットのファイルを報告に並べる |" || ok=1
  assert_output_contains "$rules" "省けるのは、承認を待つことだけである。" || ok=1
  assert_output_contains "$rules" \
    "Step 5 の同期が \`needs-confirmation\` で止まった回は、オプションを付けてやり直さない。同期していないことと \`confirm:\` の行を、最後の報告に残す。" || ok=1
  assert_output_contains "$rules" \
    "Step 1 の計測、重複チェック（セッション中に書いた教訓への遡及を含む）、Step 4 の節の読み返しと参照の確認は省かない。" || ok=1

  # In a session that can ask, a completion mark waits for the approval like everything else.
  assert_output_contains "$(section 'Step 2: 作業履歴から更新候補を抽出')" \
    "完了マークのように、作業の直接の成果物に見える更新も同じである（承認を待たずに書いてよいのは、Step 3 の「ユーザーに確認できないセッション」の場合だけ）。" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: Step 4 runs the range, and leftovers are filed before they are reported ---
test_step4_follows_range() {
  local test_name="Step 4: only the approved range runs, an item that was not chosen goes where the proposal said, leftovers are filed"
  setup_test_env "$test_name"
  local ok=0 step4
  step4="$(section 'Step 4: 承認後に更新実行')"

  assert_output_contains "$step4" \
    "実行するのは、Step 3 の「この承認に含まれる実行範囲」に書いて承認された範囲だけである。" || ok=1
  assert_output_contains "$step4" "別枠の項目は、記号を挙げて選ばれたものだけを実行する。" || ok=1
  assert_output_contains "$step4" \
    "選ばれなかった項目は、書いた行き先に従う（起票が行き先なら、\`docs/NEXT_STEPS.md\` の \`## Open items\` に足す）。" || ok=1
  assert_output_contains "$step4" "**残件を、報告だけに書かない**" || ok=1
  assert_output_contains "$step4" \
    "最後の報告に「残件」「今回の範囲外」「別件」「次回」として挙げる項目は、報告を書く前に \`docs/NEXT_STEPS.md\` に起票する" || ok=1
  assert_output_contains "$step4" "報告にだけ書いた残件は、会話が終わると消える。" || ok=1
  assert_output_contains "$step4" "Step 3 で承認の前に探した語は、ここでも渡す（編集のあとに残った行を見る）" || ok=1
  # Filing is an edit: it comes before the reference check and the last measurement.
  in_order "$step4" "**残件を、報告だけに書かない**" "**参照の確認（必須）**" || ok=1

  # The skeleton the filing falls back on is described where the command says it is.
  assert_output_contains "$(section 'Step 2: 作業履歴から更新候補を抽出')" "**NEXT_STEPS の棚卸し**" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5d: what was written before the command ran is approved as well (#175) ---
test_written_before() {
  local test_name="Step 2: a change to docs/ made before the command is listed as already written, and a decision record is searched for before it is approved"
  setup_test_env "$test_name"
  local ok=0 step2 step3 item d="$KAIZEN_CLI_DIR/docs"
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')" || ok=1
  step3="$(section 'Step 3: 更新提案を一括表示')" || ok=1

  for item in '**このコマンドより前に書いた変更も、提案に載せる**' \
              '`git status --short -- CLAUDE.md docs/` に出る変更のうち、今回の作業のものを、Step 3 の該当する節に、行頭に `[記述済み]` と付けて並べる' \
              '直すところがあれば、承認の前に編集せず、直す案を同じ行に書く。理由が記録と合わないなど、ユーザーに聞かないと直せない点は、聞くことを同じ行に書く' \
              '実装の前に案が選ばれていても、原本の文面（理由、範囲）は承認されていない。Step 3 の前に、`.claude/skills/kaizen-update-docs/CASES.md § 決定の原本と要約` の 1 の検索を通し' \
              '承認されなかった変更は、戻すか直すかをユーザーに聞く（自分で戻さない）'; do
    assert_output_contains "$step2" "$item" "written before: $item" || ok=1
  done
  assert_output_contains "$step3" '- [記述済み] [このコマンドより前に書いた変更の要約。' || ok=1
  assert_output_contains "$step3" '- **このコマンドより前に書いた変更**: [N ファイル（名前）。' "it shows in the evidence" || ok=1
  # The supporting file is opened for it, and says the same.
  assert_output_contains "$(section '分冊と読む条件')" 'このコマンドより前に書いた、まだコミットしていない原本がある。' || ok=1
  assert_output_contains "$(section '決定の原本と要約' "$CASES")" 'まだコミットしていない原本にも、いまこの検索を通す' || ok=1

  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "is in the proposal too, marked as already written" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "実装と一緒に書いた変更も、記述済みと印を付けて提案に載せる" || ok=1
  assert_file_contains "$d/QUICKSTART.md" 'marked `[記述済み]` (already written)' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" '`[記述済み]` と付いて並ぶ' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5c: the numbers of the items in NEXT_STEPS ---
test_next_steps_numbers() {
  local test_name="Step 2: an item gets the next free number, keeps it, and the files that start an item leave the number to this command"
  setup_test_env "$test_name"
  local ok=0 step2 step3 step4 number item lang
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')" || ok=1
  step3="$(section 'Step 3: 更新提案を一括表示')" || ok=1
  step4="$(section 'Step 4: 承認後に更新実行')" || ok=1
  number="$(bash "$EXTRACT" "$(dirname "$UPDATE_DOCS")/CASES.md" '番号の無い項目に番号を振る')" || ok=1

  for item in '項目は `- **N<番号>. <件名>**（' \
              '**新しい項目の番号は、`next_steps_ids=` の行の `next` から順に採る**: ファイルの中の最大を目で探さない' \
              '**一度付けた番号は変えない**: 詰め直さず、使い回さない。' \
              'ほかのプロジェクトの項目は `<project-id> N12` と書く。`CLAUDE.md`、`docs/` のほかのファイル、`knowledge/`、コードのコメントには書かない' \
              '**項目を消す回は、ほかの項目に残る `N12` も直す**' \
              '**`next_steps_twice:` が出たら**: 後から足した項目に、'; do
    assert_output_contains "$step2" "$item" "the rule of the numbers: $item" || ok=1
  done
  assert_output_contains "$step3" '- **NEXT_STEPS の番号**: `next_steps_ids=` の行を転記。' || ok=1
  assert_output_contains "$step4" '項目を足した・消した・番号を付けた回は、`next_steps_ids=` の行' || ok=1
  assert_output_contains "$step4" '報告には、起票した項目を番号（`N12`）と件名で挙げる' || ok=1

  # A file from before the numbers: all items at once are a separate choice.
  assert_output_contains "$(section '分冊と読む条件')" \
    '| `next_steps_no_id:` の行がある | `.claude/skills/kaizen-update-docs/CASES.md § 番号の無い項目に番号を振る` |' || ok=1
  assert_output_contains "$number" '全項目に付ける提案を、Step 3 の別枠の項目にする' || ok=1
  for item in '**変えるのは、項目の先頭だけ**: 件名と本文は変えない' \
              '| 太字の件名で始まる（`- **件名**…`） | 行番号のあとに `**件名**` が出る | `- **N12. 件名**…` |' \
              '| 太字の件名で始まらない（`- 本文…`） | 行番号だけが出る（本文の途中に太字があっても） | `- **N12.** 本文…` |' \
              '太字の件名で始まらない項目に、件名を作らない。本文の一部を太字で囲んで件名にすることもしない'; do
    assert_output_contains "$number" "$item" "numbering an item: $item" || ok=1
  done

  # The two that draft an item do not number it; the audit log points by title.
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-reflect-learning/SKILL.md" \
    '項目の番号 `N<番号>` も同コマンドが採るので、起票文には付けない' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-audit-knowledge.md" \
    '項目の番号 `N<番号>` は同コマンドが採るので、起票文にも監査ログにも書かない（件名で指す）' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-suggest-next.md" \
    '番号と件名で書く（`N12（<件名>）`）' || ok=1

  # The format in the templates is the one of the rule.
  assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/ja/docs/NEXT_STEPS.md.template" '- [ ] **N<番号>. [' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/en/docs/NEXT_STEPS.md.template" '- [ ] **N<number>. [' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5b: observations in NEXT_STEPS ---
# The format carries the model, a decision on a rule needs an observation of the
# model in use, and a fold loses nothing that is not in a commit.
test_next_steps_observations() {
  local test_name="Step 2: an observation names its model, a rule rests on the model in use, and a fold keeps what decides"
  setup_test_env "$test_name"
  local ok=0 step2 step3 step4 fold item
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')" || ok=1
  step3="$(section 'Step 3: 更新提案を一括表示')" || ok=1
  step4="$(section 'Step 4: 承認後に更新実行')" || ok=1
  fold="$(bash "$EXTRACT" "$(dirname "$UPDATE_DOCS")/CASES.md" '観測を畳む')" || ok=1

  assert_output_contains "$step2" '| **観測を足す** | 既にある項目について、' || ok=1
  assert_output_contains "$step2" '項目の末尾に `観測（<日付>, <#番号か作業>, <モデル>）: <起きたこと>` を足す提案（英語のファイルでは `Observed (<date>, <#number or work>, <model>): …`）' || ok=1
  assert_output_contains "$step2" '| **畳む** | Step 1 の出力の `next_steps_fold:` の行の項目 | `.claude/skills/kaizen-update-docs/CASES.md § 観測を畳む` を読み、' || ok=1
  assert_output_contains "$step2" '**書くのは、このセッションが知らされている、自分のモデルの名前**' || ok=1
  assert_output_contains "$step2" '途中で切り替えた回は、その出来事が起きたときのモデル。サブエージェントの振る舞いなら、そのエージェントのモデル。分からなければ `モデル不明`' || ok=1
  assert_output_contains "$step2" '（推測で埋めない）' || ok=1
  assert_output_contains "$step2" '**Claude の振る舞いを理由に規則・手順を足すのは、いま使っているモデルで、それが起きた観測があるときだけ**' || ok=1
  assert_output_contains "$step2" 'いまのモデルの観測が、どれも問題の無かった回なら、足さない。外すのも同じで、' "an observation that went well is no reason for a rule" || ok=1
  assert_output_contains "$step2" 'しか無い項目は、決めずに残し、もう一度観測してから決める。' || ok=1

  assert_output_contains "$step2" 'モデルに関わらない項目（' || ok=1

  assert_output_contains "$step3" '- **NEXT_STEPS の観測**: `next_steps=` の行を転記。' "whether it was done shows in the evidence" || ok=1
  assert_output_contains "$step3" '畳まない項目（理由）' || ok=1
  assert_output_contains "$step4" '観測を畳んだ回は、`next_steps=` の行（畳んだ項目が、`next_steps_fold:` に残っていないこと）' || ok=1

  # The reader learns of the list in Step 1, and of the section from the table.
  assert_output_contains "$(section 'Step 1: 現状把握')" '`docs/NEXT_STEPS.md` の畳んでいない観測と項目の番号、' || ok=1
  assert_output_contains "$(section '分冊と読む条件')" \
    '| `next_steps_fold:` の行がある | `.claude/skills/kaizen-update-docs/CASES.md § 観測を畳む` |' || ok=1

  # What is folded, and what stays.
  assert_output_contains "$fold" '畳んでいない観測が 5 件以上' || ok=1
  assert_output_contains "$fold" '件数を手で数えない' || ok=1
  # The three commands, each with the file named: without it the last commit of the
  # project is taken for the one that has the text, and a staged change is not seen.
  # One line at a time: a pattern of several lines matches when any of them does.
  for item in 'git diff HEAD --stat -- docs/NEXT_STEPS.md' 'git log -1 --format=%h -- docs/NEXT_STEPS.md' \
              'git show <2 つ目が返したコミット>:./docs/NEXT_STEPS.md'; do
    if ! printf '%s\n' "$fold" | grep -xF -- "$item" >/dev/null; then
      echo "  FAIL: the fold section should have the command line '$item'"; ok=1
    fi
  done
  in_order "$fold" '**1. 畳む前の全文が、コミットにあることを確かめる**' '**2. 項目の観測を、次の形に置き換える**' || ok=1
  assert_output_contains "$fold" 'まだコミットしていない変更がある。その変更が書いた観測は畳まない' || ok=1
  assert_output_contains "$fold" '**2 つ目が何も返さない（git が追跡していない。終了コードは 0）、git の管理外でエラーになる、のどちらかなら、畳まない**' || ok=1
  assert_output_contains "$fold" '作業ブランチを squash でマージするプロジェクトでは、既定のブランチにあるコミットを書く' || ok=1
  assert_output_contains "$fold" '観測の集計（<最初の日付>〜<最後の日付>, <N> 件: <モデル> <n> / <モデル> <n>。回ごとの記録は `git show <コミット>:./docs/NEXT_STEPS.md`）: ' || ok=1
  for item in '| 件数 | 直近の 1 件を含める。' '| モデル | 書かれていない古い観測は `モデル不明` に数える。' '| 割れた読み | ' \
              '| 再開のきっかけ、見ること、まだ起きていない場合、残っている案、入れた手当て | 観測の中に書かれていても、消さずに残す' \
              '| 直近の 1 件 | 最も新しい観測。本文を縮めない。' '| コミット | '; do
    assert_output_contains "$fold" "$item" "what a fold keeps: $item" || ok=1
  done
  assert_output_contains "$fold" '**項目の番号と件名、最初の経緯は変えない**' "the audit log points at an item by its title" || ok=1
  assert_output_contains "$fold" '前のコミットは消さずに、今回のコミットを並べる' || ok=1

  # The mark in the text is the one the script uses.
  assert_file_contains "$KAIZEN_CLI_DIR/framework/bin/kaizen-docs-inventory.sh" 'FOLD_FROM=5' || ok=1
  assert_output_contains "$(section 'Step 1: 現状把握')" '`next_steps_fold:` は、畳んでいない観測が 5 件以上ある項目' || ok=1

  # The two other places that lead to a decision about a rule, or start an item.
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-suggest-next.md" \
    '**Claude の振る舞いの観測は、いま使っているモデルのものを根拠にする**' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-suggest-next.md" \
    'または、いまのモデルでは起きていないなら、「あえて提案しないもの」に載せ、解除条件に「いまのモデルでもう一度起きる」と書く' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-reflect-learning/SKILL.md" \
    '①何が起きたか（日付とモデル、症状。' || ok=1

  # The format in the templates, and the explanation in both languages.
  local t="$KAIZEN_CLI_DIR/framework/templates" d="$KAIZEN_CLI_DIR/docs"
  assert_file_contains "$t/ja/docs/NEXT_STEPS.md.template" '観測（YYYY-MM-DD, #番号か作業, モデル）: ' || ok=1
  assert_file_contains "$t/en/docs/NEXT_STEPS.md.template" 'Observed (YYYY-MM-DD, #number or work, model): ' || ok=1
  assert_file_contains "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" '5 件たまったら `/kaizen-update-docs` が集計と直近の 1 件に畳む' || ok=1
  assert_file_contains "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" 'from five of them, `/kaizen-update-docs` folds them' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" '**観測にはモデルを書き、たまったら件数に畳む。**' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" '**An observation names its model, and a pile of them is folded into counts.**' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" '- **`docs/NEXT_STEPS.md` の観測**: ' || ok=1
  assert_file_contains "$d/QUICKSTART.md" '- **Observations in `docs/NEXT_STEPS.md`**: ' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5c: what the fold section says about git ---
test_fold_git_claims() {
  local test_name="CASES.md: what the fold section says about git holds in a throwaway repository"
  setup_test_env "$test_name"
  local ok=0 r="$TEST_HOME/repo" out rc first work
  mkdir -p "$r/sub/docs"
  git init -q "$r"
  git -C "$r" config user.email "test@example.com"
  git -C "$r" config user.name "Test"
  echo "first" > "$r/sub/docs/NEXT_STEPS.md"
  git -C "$r" add sub && git -C "$r" commit -q -m "first"
  git -C "$r" branch -M main
  first="$(git -C "$r" log -1 --format=%h)"
  echo "x" > "$r/other" && git -C "$r" add other && git -C "$r" commit -q -m "other file"

  # The last commit that changed the file, not the last commit.
  out="$(git -C "$r/sub" log -1 --format=%h -- docs/NEXT_STEPS.md)"
  [ "$out" = "$first" ] || { echo "  FAIL: git log -1 -- <file> returned '$out' (want $first)"; ok=1; }
  # In a subdirectory, only the path that starts with ./ is found.
  out="$(git -C "$r/sub" show "$first:./docs/NEXT_STEPS.md" 2>/dev/null)" || ok=1
  [ "$out" = "first" ] || { echo "  FAIL: ./ should reach the file, got '$out'"; ok=1; }
  if git -C "$r/sub" show "$first:docs/NEXT_STEPS.md" >/dev/null 2>&1; then
    echo "  FAIL: without ./ the path should not be found in a subdirectory"; ok=1
  fi
  # A change that is not committed shows; a clean file shows nothing.
  [ -z "$(git -C "$r/sub" diff HEAD --stat -- docs/NEXT_STEPS.md)" ] || { echo "  FAIL: a clean file should show nothing"; ok=1; }
  echo "second" >> "$r/sub/docs/NEXT_STEPS.md"
  git -C "$r" add sub
  [ -n "$(git -C "$r/sub" diff HEAD --stat -- docs/NEXT_STEPS.md)" ] || { echo "  FAIL: a staged change should show"; ok=1; }
  # A file git does not track: nothing, and exit code 0.
  echo "u" > "$r/sub/docs/UNTRACKED.md"
  rc=0; out="$(git -C "$r/sub" log -1 --format=%h -- docs/UNTRACKED.md 2>&1)" || rc=$?
  { [ "$rc" -eq 0 ] && [ -z "$out" ]; } || { echo "  FAIL: untracked: rc=$rc, '$out' (want 0 and nothing)"; ok=1; }
  # After a squash merge, the commit of the work branch is not in the default branch.
  git -C "$r" checkout -q -b work && git -C "$r" commit -q -m "work"
  work="$(git -C "$r" log -1 --format=%h)"
  git -C "$r" checkout -q main
  git -C "$r" merge -q --squash work >/dev/null 2>&1 && git -C "$r" commit -q -m "squashed"
  if git -C "$r" merge-base --is-ancestor "$work" main; then
    echo "  FAIL: a squash merge should not bring the commit itself"; ok=1
  fi
  # Outside git: an error, not an empty answer.
  mkdir -p "$TEST_HOME/plain/docs"
  rc=0; (cd "$TEST_HOME/plain" && GIT_CEILING_DIRECTORIES="$TEST_HOME" git log -1 --format=%h -- docs/NEXT_STEPS.md) >/dev/null 2>&1 || rc=$?
  [ "$rc" -ne 0 ] || { echo "  FAIL: outside git the command should fail"; ok=1; }

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6: the commit step ---
test_commit_step() {
  local test_name="Step 7: the commit comes after the sync, only when approved, through the commit skill, with the listed files, without a push"
  setup_test_env "$test_name"
  local ok=0 step7 step5 step6 list
  step7="$(section 'Step 7: プロジェクト内変更のコミット')" || ok=1
  step5="$(section 'Step 5: プロジェクトレジストリ同期')" || ok=1
  step6="$(section 'Step 6: knowledge/ の自動コミット')" || ok=1
  list="$(bash "$EXTRACT" --list "$UPDATE_DOCS")"

  in_order "$list" "### Step 4: 承認後に更新実行" "### Step 5: プロジェクトレジストリ同期" || ok=1
  in_order "$list" "### Step 5: プロジェクトレジストリ同期" "### Step 6: knowledge/ の自動コミット" || ok=1
  in_order "$list" "### Step 6: knowledge/ の自動コミット" "### Step 7: プロジェクト内変更のコミット" \
    "the commit should be the last step (the registry gate of the commit checklist needs the sync first)" || ok=1
  in_order "$list" "### Step 7: プロジェクト内変更のコミット" "## docs/ 推奨構成・CLAUDE.md 管理ルール" || ok=1

  assert_output_contains "$step7" "Step 3 の範囲に「プロジェクト内のコミット: あり」と書き、それが承認された回だけ行う。" || ok=1
  assert_output_contains "$step7" \
    "「コミットは見送り」が選ばれた回、git の管理外、変更が無い回は行わず、未コミットのまま残るファイルを最後の報告に並べる。" || ok=1
  assert_output_contains "$step7" "編集と git の操作を並行させない（書き終えていない内容がコミットに入る）。" || ok=1
  assert_output_contains "$step7" "順序は、更新 → レジストリ同期 → コミットである。" || ok=1
  assert_output_contains "$step7" "1. \`kaizen-committing-project\` スキルを発動する（Skill ツール）。" || ok=1
  assert_output_contains "$step7" "チェックリストを、覚えている内容で済ませない" || ok=1
  assert_output_contains "$step7" "スクリプトの \`stage\` に渡すのは、Step 3 に列挙したファイルと、選ばれた別枠の項目の「コミットに加わるファイル」だけである。" || ok=1
  assert_output_contains "$step7" "ほかの未コミットの変更が見えても、足さない（足すなら、ユーザーに確認する）" || ok=1
  assert_output_contains "$step7" "コミットの分け方は、Step 3 で決めたとおりにする。ここで分け直さない" || ok=1
  assert_output_contains "$step7" \
    "コミット先のブランチは、Step 3 で決めたとおりにする。\`stage\` の前に \`git branch --show-current\` で確かめ、違っていれば、切り替えるか、新しく切る。切り替えられなければ、コミットせずにユーザーに確認する" || ok=1
  assert_output_contains "$step7" \
    "「レジストリのずれ確認」が \`drift\` を返したら、Step 5 のあとで \`docs/\` を編集し直している。Step 5〜6 をやり直してから、コミットする" || ok=1
  assert_output_contains "$step7" "（Step 5 で、同期しないと決まった回は、\`drift\` のまま進む）" || ok=1
  assert_output_contains "$step7" "コミットの出力の \`remaining:\` の行に、列挙したファイルが残っていないことを確かめる" || ok=1
  assert_output_contains "$step7" "4. **push しない**（承認の範囲に無い）。" || ok=1
  assert_output_contains "$step7" \
    "最後の報告に書く: コミットのハッシュと件名（行わなかった回は、理由と、未コミットのファイル）、push していないこと、\`docs/NEXT_STEPS.md\` に起票した残件（番号と件名）。" || ok=1

  # The sync copies what is on disk at that moment; the step says what an edit after it means.
  assert_output_contains "$step5" "**前提**: Step 4 の編集をすべて終えている。同期は、実行した時点のファイルを写すだけである。" || ok=1
  assert_output_contains "$step5" \
    "同期のあとで \`docs/PROJECT_SUMMARY.md\` か \`docs/LEARNINGS.md\` を 1 文字でも編集したら、Step 5〜6 をやり直す" || ok=1
  assert_output_contains "$step5" "Step 5 と Step 6 をスキップする（Step 7 には進む）。" \
    "a project without knowledge/ still commits" || ok=1

  # The sync waits for the approval, and the approval does not reach past the point where the script stops.
  assert_output_contains "$step5" "Step 3 の範囲に「レジストリ同期: あり」と書き、それが承認された回だけ行う" || ok=1
  assert_output_contains "$step5" "承認の前に、下のコマンドを実行しない。" || ok=1
  assert_output_contains "$step5" "| \`needs-confirmation\`（終了コード \`4\`） | 何も書き込まれていない。Step 3 の承認は、この先を含まない。" || ok=1
  assert_output_contains "$step5" "その行についてユーザーが承認したあとにだけ付けて、やり直す。" || ok=1
  assert_output_contains "$step5" "同期しないと決まった回は、Step 6 をスキップして Step 7 に進む |" || ok=1
  assert_output_contains "$step6" "コミットのコマンドを、あらためて実行しない。" || ok=1

  # The names Step 7 uses for the items of the checklist are the names the skill uses.
  assert_file_contains "$COMMITTING" "- [ ] **レジストリのずれ確認**" || ok=1
  assert_file_contains "$COMMITTING" "- [ ] **参照陳腐化スキャン**" || ok=1
  assert_file_contains "$COMMITTING" "## コミット前チェックリスト" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 7: the command and the commit skill point at each other ---
test_two_way_link() {
  local test_name="links: the command names the commit skill, the skill names Step 7 and the range, and the section it points at exists"
  setup_test_env "$test_name"
  local ok=0 related ref heading

  related="$(section '関連コマンド')" || ok=1
  assert_output_contains "$related" \
    "| \`kaizen-committing-project\`（スキル） | Step 7 のコミットで発動する。チェックリストは、同スキルの「コミット前チェックリスト」 |" || ok=1
  assert_output_contains "$related" "| \`/kaizen-unregister-project\` | レジストリからの登録解除（プロジェクトを廃棄するとき） |" || ok=1

  assert_file_contains "$COMMITTING" "### \`/kaizen-update-docs\` の Step 7 から来たとき" || ok=1
  assert_file_contains "$COMMITTING" "ここで決め直さない。" || ok=1
  assert_file_contains "$COMMITTING" "- \`stage\` に渡すのは、Step 3 に列挙したファイルと、選ばれた別枠の項目の「コミットに加わるファイル」だけ。ほかの未コミットの変更が見えても、足さない" || ok=1
  assert_file_contains "$COMMITTING" "- コミットの分け方は、Step 3 で決めたとおりにする" || ok=1
  assert_file_contains "$COMMITTING" \
    "- コミット先のブランチも、Step 3 で決めたとおりにする（「条件つきの確認」の表のブランチの行は、Step 3 の範囲にブランチが書かれていない回だけ当たる）。\`stage\` の前に、いまのブランチが同じかを確かめる" || ok=1
  assert_file_contains "$COMMITTING" "- 「コミットは見送り」が選ばれた回は、コミットしない" || ok=1
  assert_file_contains "$COMMITTING" \
    "- [ ] **push しない**: コミットの依頼・承認は、push を含まない。push は、ユーザーが求めたときだけ行う" || ok=1
  assert_file_contains "$COMMITTING" \
    "同コマンドの Step 7 から来たときは、この項目は済んでいる（次の「レジストリのずれ確認」で確かめる）" || ok=1
  assert_file_contains "$COMMITTING" "（同コマンドの Step 7 から来たときは、Step 5〜6 をやり直す）" || ok=1
  assert_file_contains "$COMMITTING" \
    "承認の範囲にコミットがあれば、Step 7 がこのスキルを発動して、プロジェクト内の変更をコミットする |" || ok=1

  # The reference of the skill resolves: that heading is in the command, and the words it quotes are under it.
  ref='`.claude/skills/kaizen-update-docs/SKILL.md § Step 3: 更新提案を一括表示`'
  assert_file_contains "$COMMITTING" "$ref" || ok=1
  heading="Step 3: 更新提案を一括表示"
  assert_output_contains "$(bash "$EXTRACT" "$UPDATE_DOCS" "$heading" 2>&1)" "### この承認に含まれる実行範囲" \
    "the section the skill points at should carry the range" || ok=1
  assert_file_contains "$COMMITTING" "の「この承認に含まれる実行範囲」）" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 8: the completion checklist ---
test_completion_checklist() {
  local test_name="completion: the run that sets status to completed goes through a checklist, and its result is in the proposal"
  setup_test_env "$test_name"
  local ok=0 chk item lang

  chk="$(section 'プロジェクト完了時チェックリスト' "$CASES")" || ok=1
  assert_output_contains "$chk" "\`docs/PROJECT_SUMMARY.md\` の \`status\` を \`completed\` に変える回に実施する。" || ok=1
  assert_output_contains "$chk" "結果は Step 3 の提案に載せる（その場で編集しない）。" || ok=1
  for item in \
    "- [ ] **教訓の昇格**" \
    "- [ ] **先送り中の候補**" \
    "- [ ] **判断の共有**" \
    "- [ ] **一時ドキュメントの整理**" \
    "- [ ] **\`CLAUDE.md\` の整理**" \
    "- [ ] **レジストリ**"; do
    assert_output_contains "$chk" "$item" "the checklist should have the item '$item'" || ok=1
  done
  [ "$(printf '%s\n' "$chk" | grep -c '^- \[ \] ')" = "6" ] \
    || { echo "  FAIL: the checklist should have 6 items, has $(printf '%s\n' "$chk" | grep -c '^- \[ \] ')"; ok=1; }
  assert_output_contains "$chk" "（\`scope=narrowed\` の回も、この判定は絞らない）" || ok=1
  assert_output_contains "$chk" "\`[deferred]\` の候補は、今回、行き先を決める（処理か、取り下げ）。" || ok=1
  assert_output_contains "$chk" "\`docs/PROJECT_SUMMARY.md § Design Decisions\`" || ok=1
  assert_output_contains "$chk" "削除は別枠の項目にする。" || ok=1
  assert_output_contains "$chk" "完了しただけなら、登録は解除しない" || ok=1
  assert_output_contains "$chk" "\`/kaizen-unregister-project <project-id>\`" || ok=1

  # The step that changes the status sends its reader here.
  assert_output_contains "$(section 'Step 2: 作業履歴から更新候補を抽出')" \
    "**\`completed\` に変える回は、\`.claude/skills/kaizen-update-docs/CASES.md § プロジェクト完了時チェックリスト\` を読んで実施する**" || ok=1

  # `completed` is a status the templates know, and the command that removes a project exists.
  for lang in en ja; do
    assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/$lang/docs/PROJECT_SUMMARY.md.template" "| completed |" \
      "the $lang summary template should list 'completed' as a status" || ok=1
  done
  assert_file_exists "$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-unregister-project.md" || ok=1
  # What the checklist calls things is what Step 2 calls them.
  assert_output_contains "$(section 'Step 2: 作業履歴から更新候補を抽出')" "**昇格候補を書く**" || ok=1
  assert_output_contains "$(section 'Step 2: 作業履歴から更新候補を抽出')" "| エントリを持たないもの（auto memory など） |" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9: a second run, and numbers nobody measured ---
test_rerun_and_numbers() {
  local test_name="rules: an edit after a run is judged again, a step left out is written in the range, an unmeasured number is not offered"
  setup_test_env "$test_name"
  local ok=0 step2

  assert_file_contains "$UPDATE_DOCS" \
    "**同じセッションの 2 回目**: 一度通したあとで \`docs/\` や \`CLAUDE.md\` をもう一度編集したら、その編集はまだ判定されていない。もう一度実行する。" || ok=1
  assert_file_contains "$UPDATE_DOCS" \
    "一部の Step だけで済ませるなら、省く Step を Step 3 の「この承認に含まれる実行範囲」に書く（黙って省かない）。" || ok=1

  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')"
  assert_output_contains "$step2" "提案に書く数値は、測った値か、「予想」と明記した値のどちらかにする。" || ok=1
  assert_output_contains "$step2" \
    "選択肢と別枠の項目には、測っていない件数・サイズ・削減量・所要時間を書かない（「実測して報告する」と書く）" || ok=1
  # A duration is in no output of Step 1: it carries its source, or the label of an estimate, or is left out.
  assert_output_contains "$step2" "**所要時間も同じ規律で書く**: Step 1 のスクリプトの出力には無いので、値のすぐ後ろに出所を添える（提案と報告のほか、\`docs/\` に書くものも同じ）。" || ok=1
  assert_output_contains "$step2" "測った値には、測ったコマンドか、始まりと終わりの時刻をどこから取ったかを書く" || ok=1
  assert_output_contains "$step2" "測っていない値には「予想」と書く。どちらも書けない所要時間は、書かない" || ok=1
  # The one estimate the template keeps is labeled as one.
  assert_output_contains "$(template)" "**更新後の予想サイズ**: XXX行 / XXXバイト（予想。確定値は Step 4 の最後の実行で取る）" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 10: the documentation says it in both languages ---
test_docs_both_languages() {
  local test_name="docs: the design principles and the quickstart describe the range in English and Japanese"
  setup_test_env "$test_name"
  local ok=0 d="$KAIZEN_CLI_DIR/docs"

  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "**What an approval covers is written before it is asked for.**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "A push is in no approval." || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "The commit comes last, after the sync" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "**承認が何を覆うかは、承認を求める前に書く。**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "push は、どの承認にも含まれない。" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "コミットは同期のあと、最後に行う。" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "**A commit request covers the sync of the project's own registry copies.**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "**コミットの依頼は、自分のプロジェクトのレジストリのコピーの同期を含む。**" || ok=1
  assert_file_contains "$d/QUICKSTART.md" '- **What "commit this" covers**:' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "- **「コミットして」が覆う範囲**:" || ok=1
  assert_file_contains "$d/QUICKSTART.md" '- **What "yes" covers**:' || ok=1
  assert_file_contains "$d/QUICKSTART.md" "A push is never part of it." || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "- **「はい」が覆う範囲**:" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "push は含まれません。" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 11: the order the command gives is the order the registry gate accepts ---
test_flow_order() {
  local test_name="flow: the registry gate is drift before the sync, clean after it, still clean after the project commit, drift after a later edit"
  setup_test_env "$test_name"
  local ok=0 R P
  R="$TEST_KNOWLEDGE_DIR/default"
  P="$TEST_HOME/demo"
  mkdir -p "$R/projects" "$R/meta" "$P/docs"
  echo en > "$R/.lang"
  cp "$KAIZEN_CLI_DIR/framework/templates/en/knowledge/projects/INDEX.md.template" "$R/projects/INDEX.md"
  git -C "$TEST_KNOWLEDGE_DIR" init -q
  git -C "$TEST_KNOWLEDGE_DIR" config commit.gpgsign false
  git -C "$TEST_KNOWLEDGE_DIR" add -A
  git -C "$TEST_KNOWLEDGE_DIR" commit -q -m "registry"

  cat > "$P/docs/PROJECT_SUMMARY.md" <<'EOF'
---
project:
  id: "demo"
  name: "Demo Project"
  status: developing
  keywords: [alpha, beta]
  created: "2026-03-01"
  updated: "2026-03-02"
---

# Demo Project

## Overview
EOF
  printf '# Learnings\n\n### First lesson\n\n- **Symptom**: it failed\n' > "$P/docs/LEARNINGS.md"
  echo "knowledge" > "$P/.gitignore"
  ln -s "$R" "$P/knowledge"
  git -C "$P" init -q
  git -C "$P" config commit.gpgsign false
  git -C "$P" add .gitignore docs/PROJECT_SUMMARY.md docs/LEARNINGS.md
  git -C "$P" commit -q -m "scaffold"

  # The project as /kaizen-init-project leaves it: registered, and the mirror committed.
  run_in "$P" bash "$REGISTRY" register knowledge;   rc_is 0 || ok=1
  run_in "$P" bash "$REGISTRY" sync-index knowledge; rc_is 0 || ok=1
  run_in "$P" bash "$KC" -m "kaizen sync: update project registry for demo" -- \
    knowledge/projects/INDEX.md knowledge/projects/details/demo.md knowledge/projects/learnings/demo.md
  rc_is 0 || ok=1
  has "status=committed" || ok=1
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 0 || ok=1
  has "status=clean" || ok=1

  # Step 4: the edits. A commit made now (before the sync) would be stopped by the gate of the checklist.
  echo "A decision of this session." >> "$P/docs/PROJECT_SUMMARY.md"
  printf '\n### Second lesson\n\n- **Symptom**: it failed again\n' >> "$P/docs/LEARNINGS.md"
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 1 || ok=1
  has "status=drift" "before the sync, the gate reports drift" || ok=1
  has "details=stale" || ok=1
  has "learnings=stale" || ok=1

  # Step 5 and Step 6: the gate is clean while the project still has uncommitted changes.
  run_in "$P" bash "$REGISTRY" sync knowledge
  rc_is 0 || ok=1
  has "status=synced" || ok=1
  [ "$(git -C "$P" status --porcelain | wc -l | tr -d ' ')" = "2" ] \
    || { echo "  FAIL: the project should still have its 2 uncommitted files: $(git -C "$P" status --porcelain)"; ok=1; }
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 0 || ok=1
  has "status=clean" "after the sync and its commit, the gate is clean" || ok=1

  # Step 7: the project commit, with the files named. The gate does not move.
  git -C "$P" add docs/PROJECT_SUMMARY.md docs/LEARNINGS.md
  git -C "$P" commit -q -m "docs: record the session"
  [ -z "$(git -C "$P" status --porcelain)" ] \
    || { echo "  FAIL: the project should be clean after its commit: $(git -C "$P" status --porcelain)"; ok=1; }
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 0 || ok=1
  has "status=clean" || ok=1
  # Neither repository has a remote: nothing in the flow could have pushed.
  [ -z "$(git -C "$P" remote)" ] && [ -z "$(git -C "$TEST_KNOWLEDGE_DIR" remote)" ] \
    || { echo "  FAIL: the fixture should have no remote"; ok=1; }

  # An edit after the sync: the mirror is old, and only the gate says so.
  echo "One more line." >> "$P/docs/LEARNINGS.md"
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 1 || ok=1
  has "status=drift" || ok=1
  has "learnings=stale" || ok=1
  has "details=match" || ok=1
  # Step 5 and Step 6 again, as Step 7 says.
  run_in "$P" bash "$REGISTRY" sync knowledge
  rc_is 0 || ok=1
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 0 || ok=1
  has "status=clean" || ok=1

  # The same for the summary alone: one old mirror is enough for drift.
  echo "A late decision." >> "$P/docs/PROJECT_SUMMARY.md"
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 1 || ok=1
  has "status=drift" || ok=1
  has "details=stale" || ok=1
  has "learnings=match" || ok=1
  run_in "$P" bash "$REGISTRY" sync knowledge
  rc_is 0 || ok=1
  run_in "$P" bash "$REGISTRY" status knowledge
  rc_is 0 || ok=1
  has "status=clean" || ok=1

  # The commands above are the ones the command file gives.
  local f
  assert_file_contains "$COMMITTING" 'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" status knowledge' || ok=1
  for f in "$UPDATE_DOCS" "$COMMITTING"; do
    assert_file_contains "$f" 'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh" sync knowledge' || ok=1
  done
  for f in "$UPDATE_DOCS_DIR"/*.md "$COMMITTING"; do
    # The steps of sync, written out one by one, do not stop at an id the registry does not have.
    if grep -nE 'kaizen-registry\.sh"? (register|sync-index)|^ *bash .*kaizen-knowledge-commit\.sh' "$f"; then
      echo "  FAIL: ${f##*/} should sync with one command, not with the steps of it"
      ok=1
    fi
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 12: an old word can be searched for before anything is edited ---
test_term_before_edit() {
  local test_name="before the approval: with nothing edited yet, --term still lists the lines that carry the old word"
  setup_test_env "$test_name"
  local ok=0 P
  if ! command -v python3 >/dev/null 2>&1; then
    echo "  (skipped: python3 not available)"
    teardown_test_env
    record_result "$test_name" 0
    return
  fi
  P="$TEST_HOME/proj"
  mkdir -p "$P/docs"
  printf '# Project\n\nThe queue is called tray-omega51.\n' > "$P/CLAUDE.md"
  printf '# Guide\n\n## Setup\n\nStart tray-omega51 first.\n' > "$P/docs/GUIDE.md"
  printf '# Notes\n\nNothing here.\n' > "$P/docs/NOTES.md"
  git -C "$P" init -q
  git -C "$P" config commit.gpgsign false
  git -C "$P" add CLAUDE.md docs/GUIDE.md docs/NOTES.md
  git -C "$P" commit -q -m "docs"

  run_in "$TEST_HOME" python3 "$REF_GREP" --project "$P" --term tray-omega51
  rc_is 1 || ok=1
  has "changed=0 file(s)" "nothing has been edited yet" || ok=1
  has "d5=2 hit(s)" || ok=1
  has 'd5: CLAUDE.md:3: [term "tray-omega51"]' || ok=1
  has 'd5: docs/GUIDE.md:5: [term "tray-omega51"]' || ok=1
  has "fired=d5" || ok=1
  assert_output_not_contains "$OUT" "docs/NOTES.md" "a file without the word is not listed" || ok=1

  # A word that is nowhere: the direction ran and found nothing (not "not-run").
  run_in "$TEST_HOME" python3 "$REF_GREP" --project "$P" --term tray-nowhere51
  has "changed=0 file(s)" || ok=1
  assert_output_not_contains "$OUT" "d5=not-run" "with a term, direction 5 runs even when nothing changed" || ok=1
  assert_output_not_contains "$OUT" "d5: " || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 13: a rule that has to hold in every session is not deleted before it is read at start ---
# A memory is in force in the next session because the line of its index is read
# at the start. docs/ and knowledge/ are not: a rule moved only there, with the
# memory deleted as the old step said, stops being read, and nothing reports it.
test_memory_rule_stays_read() {
  local test_name="memory inventory: a rule for every session goes to CLAUDE.md before its memory is deleted"
  setup_test_env "$test_name"
  local ok=0 step2 tpl lang f
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')"
  tpl="$(template)"

  # The question comes before the destination is searched.
  assert_output_contains "$step2" "**先に、読まれ方を分ける**: その memory は、毎回の作業に効かせる規則・指示か、必要になったときに引く記録か。" || ok=1
  in_order "$step2" "**先に、読まれ方を分ける**" "配置先の候補ファイルを実際に読み、同内容が**既に存在するか確認**する:" \
    "how the memory is read is decided before the destination is searched" || ok=1
  assert_output_contains "$step2" \
    "セッションの開始時に読まれるのは、\`CLAUDE.md\` の本文と、memory の索引（\`MEMORY.md\`）である。" || ok=1
  assert_output_contains "$step2" \
    "\`docs/\` と \`knowledge/\` のファイルは、置いただけでは開始時に読まれない" || ok=1
  assert_output_contains "$step2" \
    "- **毎回の作業に効かせる規則・指示は、配置先に \`CLAUDE.md\` を含める**: 規則の本文を 1 行で書く" || ok=1
  assert_output_contains "$step2" "「詳細は〜を参照」だけの行は、規則を運ばない" \
    "the line carries the rule itself, not only a link" || ok=1

  # "Already written elsewhere" is not a leftover when the elsewhere is not read at start.
  assert_output_contains "$step2" \
    "存在するのが開始時に読まれない場所（\`docs/\`、\`knowledge/\`）だけなら、削除漏れではない" || ok=1

  # The deletion waits for the line, and is not offered without it.
  assert_output_contains "$step2" \
    "毎回の作業に効かせる規則・指示は、規則の本文が \`CLAUDE.md\` に載ってから削除する" || ok=1
  assert_output_contains "$step2" \
    "その 1 行を提案しない回は、判定を「維持」にして理由を書き、削除を提案しない" || ok=1
  assert_output_contains "$step2" "提案した 1 行が承認されなかった回は、削除が選ばれていても実行しない。" || ok=1
  assert_output_contains "$step2" "エラーは出ない" || ok=1

  # The proposal shows the judgment: an unrecorded step is skipped.
  assert_output_contains "$tpl" \
    "毎回の作業に効かせる規則・指示なら、\`CLAUDE.md\` に書く 1 行、または維持の理由" || ok=1

  # Cutting CLAUDE.md down later does not move the rule back out.
  assert_output_contains "$(section '切り出し時の記載形式' "$CASES")" \
    "毎回の作業に効かせる規則・指示の行は、切り出さない" || ok=1

  # The guidelines a project copies say the same, in both languages.
  f="$KAIZEN_CLI_DIR/framework/templates/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md"
  assert_file_contains "$f" "- 毎回の作業に効かせる規則・指示 → 上の配置先に加えて、CLAUDE.md に規則の本文を1行" || ok=1
  assert_file_contains "$f" "毎回の作業に効かせる規則・指示は、規則の本文が CLAUDE.md に載ってから削除する。" || ok=1
  assert_file_contains "$f" "毎回の作業に効かせる規則・指示の行は残す" || ok=1
  f="$KAIZEN_CLI_DIR/framework/templates/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md"
  assert_file_contains "$f" "- A rule or instruction that has to hold in every session → in addition to the destination above, one line in \`CLAUDE.md\` that states the rule itself" || ok=1
  assert_file_contains "$f" "delete its memory only after the rule itself is written in \`CLAUDE.md\`." || ok=1
  assert_file_contains "$f" "the lines that state a rule for every session stay" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 14: the re-read of a rewritten section is a step of Step 4 ---
# The rule used to sit only at the end of the section on reading the hits of the
# reference check. That section is opened when the script prints hits: in a run
# where the check cannot run, nothing leads there, and the re-read was skipped
# with nothing in the report to show it.
test_reread_in_step4() {
  local test_name="Step 4: a section that was partly rewritten is extracted and read back, and the final report says so"
  setup_test_env "$test_name"
  local ok=0 step4 rules k d="$KAIZEN_CLI_DIR/docs"
  step4="$(section 'Step 4: 承認後に更新実行')"
  rules="$(section '参照チェックの読み方' "$REF_CHECK")"

  # The step, with the command, in the body of Step 4 and before the reference check.
  assert_output_contains "$step4" "**節を書き換えたら、節全体を読み返す（必須）**" || ok=1
  assert_output_contains "$step4" \
    "bash \"\$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh\" <file> '<見出し名>'" || ok=1
  in_order "$step4" "**節を書き換えたら、節全体を読み返す（必須）**" "**参照の確認（必須）**" \
    "the re-read comes before the reference check" || ok=1
  # It does not hang on the reference check, and it covers what that check makes one fix.
  assert_output_contains "$step4" "参照の確認を実行できない回にも、この読み返しは行う" || ok=1
  assert_output_contains "$step4" "下の参照の確認でヒットを直した節も、同じように読み返す" || ok=1
  # A view by line range is not the re-read (the way the step was left twice).
  assert_output_contains "$step4" "行範囲の表示で代えない" || ok=1
  assert_output_contains "$step4" "空の出力を「節が空だった」と読まない" || ok=1

  # What to read comes from the script, not from the memory of whoever made the edit.
  assert_output_contains "$step4" "**対象は、記憶で挙げず、スクリプトの一覧から取る**" || ok=1
  assert_output_contains "$step4" "\`rewritten:\` の行の節を、すべて読む" || ok=1
  assert_output_contains "$step4" "\`other_changed:\` の行（Markdown でないファイルと、新しいファイル）は" || ok=1
  assert_output_contains "$step4" "読んだかどうかは、スクリプトには分からない" || ok=1
  assert_output_contains "$step4" "今回の作業で作ったものだけを選んで Read する（\`rewritten\` と \`other_changed\` の件数には入らない）" || ok=1
  # The heading is copied from the row, not chosen again, and the two rows that cannot be extracted have a way.
  assert_output_contains "$step4" "見出し名は、\`rewritten:\` の行の \`§\` のあとから、末尾の \`(line …)\` の手前までを、そのまま渡す" || ok=1
  assert_output_contains "$step4" "\`(before the first heading)\` の行" || ok=1
  assert_output_contains "$step4" "\`Read the file\` と出る" || ok=1
  # What counts as read: not a filtered view, not the diff, not the text of before the last edit.
  assert_output_contains "$step4" "**全文を読んだと数えるのは、節の最後までが、切れずに出た回だけである**" || ok=1
  assert_output_contains "$step4" "\`head\`・\`tail\`・\`grep\`・\`cut\` を通した出力" || ok=1
  assert_output_contains "$step4" "読んだあとでもう一度書き換えた節は、読み直す" || ok=1
  assert_output_contains "$step4" "出力が途中で切れる長い節は、ファイル全体を Read で最後まで読む" || ok=1
  assert_output_contains "$step4" "下で禁じる行範囲の表示には当たらない" "reading a long file on to its end is not a view by line range" || ok=1

  # The report line is always written, and holds what was read against the count of the script.
  assert_output_contains "$step4" \
    "最後の報告に 1 行で書く: \`読み返した節: rewritten <N> 件のうち、全文を読んだ <M> 件、項目だけを読んだ <K> 件（<ファイル § 見出し>、… / なし）、一律の置きかえ <U> 件（<旧> → <新>、<F> ファイル、全件の文脈を<見た時点> / なし） — 読み返さなかった節: <ファイル § 見出し（理由）、… / なし>。差分を読んだファイル: other_changed <N> 件のうち <M> 件 — 読まなかったファイル: <ファイル（理由）、… / なし>。今回作った未追跡のファイル: <Read したファイル、… / なし>\`" || ok=1
  assert_output_contains "$step4" "件数の差（\`rewritten\` は、\`<M>\`・\`<K>\`・\`<U>\` をすべて引く）は、読まなかったものとして挙げた数と一致する" || ok=1
  assert_output_contains "$step4" "\`rewritten\` の件数の代わりに \`一覧なし\` と書く" || ok=1
  # Every name the step and the checklist use is printed by the script.
  for k in "rewritten=" "rewritten: " "other_changed=" "other_changed: " "(before the first heading)" ": Read the file" "untracked=" "untracked: "; do
    assert_file_contains "$REF_GREP" "$k" "kaizen-ref-grep.py should print $k" || ok=1
  done
  assert_output_contains "$step4" "行の無い報告は、読み返さなかった回と見分けられない" || ok=1

  # The section on reading the hits keeps a pointer, not a second copy of the step.
  assert_output_contains "$rules" "**節を書き換えたら、節全体を読み返す**" || ok=1
  assert_output_contains "$rules" "Step 4 の「節を書き換えたら、節全体を読み返す（必須）」" || ok=1
  if grep -qF "kaizen-extract-section.sh\" <file> '<見出し名>'" <<<"$rules"; then
    echo "  FAIL: the command of the re-read should be written once, in Step 4"
    ok=1
  fi

  # A session that cannot ask does not skip it.
  assert_output_contains "$(section 'ユーザーに確認できないセッション' "$CASES")" \
    "Step 1 の計測、重複チェック（セッション中に書いた教訓への遡及を含む）、Step 4 の節の読み返しと参照の確認は省かない。" || ok=1

  # The documentation says it in both languages.
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "the final report holds what was read against that count" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "最後の報告には、一覧の件数のうち何件を全文で読んだかを書く。" || ok=1
  assert_file_contains "$d/QUICKSTART.md" '`読み返した節:` (sections read back)' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" '`読み返した節:` の行' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6b: an item that is watched after a fix has a way out ---
# Folding shortens an item and removes none. An item with a fix in it had no
# "done": the only rule for removing an open item was "completed in this
# session". What the count rests on is written, and what the text says about
# finding a closed item again is run in a throwaway repository.
test_close_watched_item() {
  local test_name="NEXT_STEPS: a fix is written with the condition that closes the item, and only occasions where the problem could occur are counted"
  setup_test_env "$test_name"
  local ok=0 step2 close repo out sha d="$KAIZEN_CLI_DIR/docs" t="$KAIZEN_CLI_DIR/framework/templates"
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')" || ok=1
  close="$(section '手当てを入れた項目を閉じる' "$CASES")" || ok=1

  assert_output_contains "$step2" '| **閉じる** | 手当てを入れ、効いたかを見ている項目のうち、閉じる条件に達したもの | `.claude/skills/kaizen-update-docs/CASES.md § 手当てを入れた項目を閉じる` を読み、' || ok=1
  assert_output_contains "$(section 'Step 3: 更新提案を一括表示')" '閉じる項目: [項目（続けて n 回 / 条件 N 回） / なし]' "the count shows in the evidence" || ok=1
  assert_output_contains "$close" '閉じる条件: <数える場面>で、続けて <N> 回問題なし' || ok=1
  assert_output_contains "$close" '**N は、5 を既定にする**' || ok=1
  assert_output_contains "$close" '**まれな問題では、N を増やす**' || ok=1
  assert_output_contains "$close" '**数えるのは、その問題が起こりえた回だけである**' || ok=1
  assert_output_contains "$close" '1 回でも起きたら、0 に戻す' || ok=1
  assert_output_contains "$close" 'いま使っているモデルの回だけを数える。モデルが替わったら、数え直す' || ok=1
  assert_output_contains "$close" '起きたかを確かめていない回は、問題の無かった回に数えない' || ok=1
  assert_output_contains "$close" '項目ごとは消さない。済んだ部分を消し、残りだけにする' || ok=1
  assert_output_contains "$close" '消した回は、節全体を読み返す' || ok=1
  in_order "$close" '**1. 手当てを入れたら、閉じる条件も書く**' '**3. 条件に達したら、削除を提案する**' || ok=1
  # A fold keeps the count: the order of the occasions cannot be read from totals.
  assert_output_contains "$(section '観測を畳む' "$CASES")" '手当てのあとに続けて問題の無かった回数も書く' || ok=1

  assert_file_contains "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" '閉じる条件（続けて何回問題が無ければ消すか）' || ok=1
  assert_file_contains "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" 'carries the condition that closes it' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" '手当てを入れるときに閉じる条件を書く' || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" 'a fix is written down with the condition that closes the item' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" '手当てを入れて様子を見る項目には、閉じる条件' || ok=1
  assert_file_contains "$d/QUICKSTART.md" 'An item that is watched after a fix carries the condition that closes it' || ok=1

  # The two commands of the text find a deleted item by its title.
  assert_output_contains "$close" "git log --format='%h %s' -S'<件名>' -- docs/NEXT_STEPS.md" || ok=1
  assert_output_contains "$close" 'git show <1 行目のコミット>^:./docs/NEXT_STEPS.md' || ok=1
  repo="$(mktemp -d)"
  git -C "$repo" init -q
  git -C "$repo" config user.email t@example.com
  git -C "$repo" config user.name t
  mkdir "$repo/docs"
  printf '%s\n' '- **Item [A]**: one' '- **B**: b' > "$repo/docs/NEXT_STEPS.md"
  git -C "$repo" add docs/NEXT_STEPS.md
  git -C "$repo" commit -qm add
  printf '%s\n' '- **Item [A]**: one two' '- **B**: b' > "$repo/docs/NEXT_STEPS.md"
  git -C "$repo" commit -qm grow -- docs/NEXT_STEPS.md
  printf '%s\n' '- **B**: b' > "$repo/docs/NEXT_STEPS.md"
  git -C "$repo" commit -qm close -- docs/NEXT_STEPS.md
  printf '%s\n' '- **B**: b2' > "$repo/docs/NEXT_STEPS.md"
  git -C "$repo" commit -qm later -- docs/NEXT_STEPS.md
  run_in "$repo" git log --format='%h %s' -S'Item [A]' -- docs/NEXT_STEPS.md
  sha="${OUT%% *}"
  [ "$(printf '%s\n' "$OUT" | sed -n '1s/^[^ ]* //p')" = "close" ] || { echo "  FAIL: the first line should be the commit that deleted the item: $OUT"; ok=1; }
  run_in "$repo" git show "$sha^:./docs/NEXT_STEPS.md"
  has '- **Item [A]**: one two' "the parent has the last text of the item" || ok=1
  run_in "$repo" git log --format='%h %s' -S'No such item' -- docs/NEXT_STEPS.md
  rc_is 0 || ok=1
  [ -z "$OUT" ] || { echo "  FAIL: a title that was never there should print nothing: $OUT"; ok=1; }
  rm -rf "$repo"

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 14c: one word replaced everywhere ---
# Two conditions, and neither stands in for the other: the script sees that
# nothing else changed, the reader saw that the word means the same everywhere.
# What the script counts is tested in test_ref_grep.sh.
test_reread_uniform() {
  local test_name="Step 4: one word replaced everywhere counts as read back only with both conditions, and the report counts it apart"
  setup_test_env "$test_name"
  local ok=0 step4 part rule repo d="$KAIZEN_CLI_DIR/docs"
  step4="$(section 'Step 4: 承認後に更新実行')"
  part="$(section '節全体を読まずに済ませる条件' "$CASES")"
  rule="$(printf '%s\n' "$part" | awk '/^- \*\*1 語の一律の置きかえは/ { on = 1; print; next } on && !/^  / { on = 0 } on { print }')"

  # The first condition can only be met before the edit: Step 4 and the table say when to read it.
  assert_output_contains "$step4" "一律の置きかえは、置きかえる前に読む（置きかえたあとでは満たせない条件がある）" || ok=1
  assert_output_contains "$(section '分冊と読む条件')" "1 語を、すべての箇所で一律に置きかえる（置きかえる前に読む）" || ok=1
  assert_output_contains "$rule" "次の 2 つを両方満たした節を、読み返したと数える" || ok=1
  assert_output_contains "$rule" "片方だけでは足りない" || ok=1
  assert_output_contains "$rule" "置きかえたあとの意味が正しいことは分からない" || ok=1
  assert_output_contains "$rule" "1. **置きかえる前に、全件の文脈を見た**: \`git grep -n -F -e '<旧>'\`" || ok=1
  assert_output_contains "$rule" "意味の違う箇所が 1 つでもあれば、一律ではない（その回には使わない）。見ずに置きかえた回にも使わない" || ok=1
  assert_output_contains "$rule" "2. **置きかえのほかに変更が無いことを、スクリプトが確かめた**" || ok=1
  assert_output_contains "$rule" "\`--replaced '<旧>' '<新>'\`" || ok=1
  assert_output_contains "$rule" "照合を \`sed\` と \`diff\` でその場で組まない" || ok=1
  assert_output_contains "$rule" "ステージしたものを見る確認の代わりにはならない" || ok=1
  assert_output_contains "$rule" "箇所ごとに言い換えた回、正規表現で置きかえた回には使わない" || ok=1
  assert_output_contains "$step4" "\`<U>\` は \`uniform=\` から写し、節の名前は並べない" || ok=1
  assert_file_contains "$REF_GREP" "uniform=%d section(s)" || ok=1

  # The command of the first condition: a fixed string, in tracked files only.
  repo="$(mktemp -d)"
  git -C "$repo" init -q
  printf 'a.b here\naxb there\n' > "$repo/A.md"
  git -C "$repo" add A.md
  printf 'a.b too\n' > "$repo/new.md"
  run_in "$repo" git grep -n -F -e 'a.b'
  [ "$OUT" = "A.md:1:a.b here" ] || { echo "  FAIL: git grep -F should print the one tracked line, got: $OUT"; ok=1; }
  rm -rf "$repo"

  # The two other skills point here and do not repeat the conditions.
  assert_file_contains "$COMMITTING" "\`.claude/skills/kaizen-update-docs/CASES.md § 節全体を読まずに済ませる条件\` の「1 語の一律の置きかえ」の条件を満たせば、\`--replaced '<旧>' '<新>'\` を足して" || ok=1
  assert_output_not_contains "$(cat "$COMMITTING")" "git grep -n -F" "the conditions are written once, in CASES.md" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-editing-knowledge/FILE_OPERATIONS.md" "同じ節の「1 語の一律の置きかえ」にある" || ok=1

  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "The other exception is one word replaced everywhere." || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "もう 1 つの例外は、1 語の一律の置きかえである。" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "\`--replaced '<old>' '<new>'\`" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "\`--replaced '<旧>' '<新>'\`" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 14b: a list with one item per line is read back by the item ---
# The whole list was asked for after every fix of one word in it. With a list of
# tens of kilobytes the rule was not followed, and the report had to say so each
# time. The exception rests on what git prints, so that is run here as well: the
# whole new line of a rewritten item, and a deleted, moved or renamed item as a
# "-" line with no "+" line of the same title in its hunk.
test_reread_by_item() {
  local test_name="Step 4: in a list with one item per line the rewritten items are read whole, and a deleted item asks for the whole section"
  setup_test_env "$test_name"
  local ok=0 step4 part rule repo d="$KAIZEN_CLI_DIR/docs" ops
  step4="$(section 'Step 4: 承認後に更新実行')"
  part="$(section '節全体を読まずに済ませる条件' "$CASES")"
  rule="$(printf '%s\n' "$part" | awk '/^- \*\*1 行 1 項目の一覧は/ { on = 1; print; next } on && !/^  / { on = 0 } on { print }')"
  ops="$(section 'Bash・スクリプトで書いたあとの Edit' "$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-editing-knowledge/FILE_OPERATIONS.md")"

  assert_output_contains "$rule" "**1 行 1 項目の一覧は、書き換えた項目の全体を読めば、読み返したと数える**" || ok=1
  # The conditions: what kind of list, what kind of edit, and what is left out.
  assert_output_contains "$rule" "互いに独立した記録を 1 行に 1 つずつ書いた箇条書きだけの節" || ok=1
  assert_output_contains "$rule" "どの書き換えも項目の中に収まった回" || ok=1
  assert_output_contains "$rule" "**項目を消した・移した・件名を変えた回は、節全体を読む**" || ok=1
  assert_output_contains "$rule" "同じハンクに同じ件名の \`+\` の行が無いもの" || ok=1
  assert_output_contains "$rule" "手順・規則の箇条書き（項目が互いを前提にしている）、表、下位の箇条書きや段落のある節には使わない" || ok=1
  assert_output_contains "$rule" "git の管理外の回にも使わない。迷ったら、節全体を読む" || ok=1
  # How it is read, and what it does not show.
  assert_output_contains "$rule" "\`git diff HEAD -U0 -- <file>\`" || ok=1
  assert_output_contains "$rule" "途中で切れた出力は数えない" || ok=1
  assert_output_contains "$rule" "旧い値を、Step 4 の「参照の確認」に \`--term\` で渡す" || ok=1
  assert_output_contains "$step4" "条件を 1 つでも満たさない節は、全体を読む" || ok=1
  # The general rule names its one exception, and the report counts it apart.
  assert_output_contains "$step4" "例外は、次の 2 つ（「1 行 1 項目の一覧」と「一律の置きかえ」）だけである" || ok=1
  assert_output_contains "$step4" "項目だけで済ませた節は、\`<M>\` に入れない" || ok=1
  # The editing skill points here and does not repeat the conditions.
  assert_output_contains "$ops" "CASES.md § 節全体を読まずに済ませる条件\` の「1 行 1 項目の一覧は、書き換えた項目の全体を読めば、読み返したと数える」" || ok=1
  assert_output_not_contains "$ops" "同じハンク" "the conditions are written once, in CASES.md" || ok=1

  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "One kind of section is read by the item" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "a list of steps or rules is never read by the item" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "項目の単位で読んでよい節が 1 種類だけある" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "手順や規則の箇条書きは、項目が互いを前提にしているので、項目の単位では読まない" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "(in a list with one item per line, the rewritten items;" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "（1 行 1 項目の一覧では、書き換えた項目を読み返し。" || ok=1

  # What git prints for each kind of edit.
  repo="$(mktemp -d)"
  git -C "$repo" init -q
  git -C "$repo" config user.email t@example.com
  git -C "$repo" config user.name t
  printf '## Open items\n\n- **A**: one. two old. three\n- **B**: see A\n- **C**: c\n- **D**: d\n' > "$repo/N.md"
  git -C "$repo" add N.md
  git -C "$repo" commit -qm base

  # item_diff <expected rows, without the headers> <what>
  item_diff() {
    local got
    got="$(git -C "$repo" diff HEAD -U0 -- N.md | sed -n '/^@@/,$p' | sed 's/^@@.*/@@/')"
    [ "$got" = "$1" ] && return 0
    echo "  FAIL: $2 — git diff HEAD -U0 prints:"
    printf '%s\n' "$got" | sed 's/^/    | /'
    return 1
  }

  printf '## Open items\n\n- **A**: one. two new. three\n- **B**: see A\n- **C**: c\n- **D**: d\n' > "$repo/N.md"
  git -C "$repo" add N.md   # staged: a plain "git diff" would print nothing
  item_diff $'@@\n-- **A**: one. two old. three\n+- **A**: one. two new. three' "a rewritten item, whole" || ok=1
  printf '## Open items\n\n- **A**: one. two old. three\n- **B**: see A\n- **D**: d\n' > "$repo/N.md"
  item_diff $'@@\n-- **C**: c' "a deleted item" || ok=1
  printf '## Open items\n\n- **A**: one. two old. three\n- **B**: b\n- **D**: d\n' > "$repo/N.md"
  item_diff $'@@\n-- **B**: see A\n-- **C**: c\n+- **B**: b' "a rewrite next to a deletion" || ok=1
  printf '## Open items\n\n- **B**: see A\n- **C**: c\n- **D**: d\n- **A**: one. two old. three\n' > "$repo/N.md"
  item_diff $'@@\n-- **A**: one. two old. three\n@@\n+- **A**: one. two old. three' "a moved item is in two hunks" || ok=1
  printf '## Open items\n\n- **A**: one. two old. three\n- **B**: see A\n- **C2**: c\n- **D**: d\n' > "$repo/N.md"
  item_diff $'@@\n-- **C**: c\n+- **C2**: c' "a renamed item has a + line, of another title" || ok=1
  rm -rf "$repo"

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 15: which record= goes onto the inventory line ---
# The inventory script runs more than once in a run of the command (Step 1, the
# run after the line is written, the last run of Step 4), and `record=` names
# the commit the knowledge repository is at when it runs. On 2026-12-13 another
# session committed to that repository between two runs, the two values
# differed, and the command did not say which one to copy. The commit on the
# line is where the next inventory starts to look for changes, so a commit that
# was never compared with the lessons must not be written there.
test_record_point() {
  local test_name="inventory line: the record= copied is the one of the output the judgement was made from, and a later run does not replace it"
  setup_test_env "$test_name"
  local ok=0 step2 step4 k doc r1 r2 h1 h2 h3 d="$KAIZEN_CLI_DIR/docs"
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')"
  step4="$(section 'Step 4: 承認後に更新実行')"

  # Step 2: one output, named by what was read from it. A second run of the
  # command on the same day is another matter: it rewrites the line of the day.
  assert_output_contains "$step2" "同じ日にコマンドをもう一度実行したら、その日の行を書き換える" || ok=1
  assert_output_contains "$step2" \
    "**写すのは、卒業の判定の範囲（\`scope=\`・\`changed:\`）を読んだ出力の \`record=\` である**" || ok=1
  assert_output_contains "$step2" \
    "ふつうは Step 1 の出力で、照合の前にこのブロックを取り直した回は、取り直した出力である" || ok=1
  assert_output_contains "$step2" \
    "1 回のコマンドの中で、あとにスクリプトを実行した回（行を書いたあとの確認、Step 4 の最後の計測）の \`record=\` が違っていても、行は書き換えない" || ok=1
  assert_output_contains "$step2" \
    "それを基準に書くと、そのコミットで入った変更は、次回の範囲から外れる" || ok=1
  # The sync of Step 6 moves the repository as well, and is no reason to rewrite the line.
  assert_output_contains "$step2" \
    "Step 6 のコミットでも knowledge のリポジトリは進むが、行は書き換えない" || ok=1
  # The line itself keeps its form (the reflect skill and the template point at it).
  assert_output_contains "$step2" '- **棚卸し**: <record= の値> — ' || ok=1

  # Step 4: the last run reports, and does not rewrite.
  assert_output_contains "$step4" \
    "この出力の \`record=\` で、行を書き換えない（写す値は、Step 2 の「棚卸しの記録を書く」で決まっている）" || ok=1
  assert_output_contains "$step4" \
    "この出力の \`baseline=\`（書いた行の値）と \`knowledge_head=\` を比べ、結果を添える" || ok=1
  # Both states are written, and each names the value on the line (a report
  # without the line cannot be told from a run that did not compare).
  assert_output_contains "$step4" "\`knowledge の基準: <baseline= の値> — 最後の計測でも同じ\`" || ok=1
  assert_output_contains "$step4" \
    "\`knowledge の基準: <baseline= の値> — 最後の計測では <knowledge_head= の値>\`" || ok=1
  assert_output_contains "$step4" "次回の棚卸しは、書いた値からの差分を見る" || ok=1

  # The design principles say which commit the line keeps, in both languages.
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" \
    "the line keeps the commit the comparison started from" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" \
    "行に残すのは、突き合わせを始めた時点のコミットである。" || ok=1

  # What the script prints, in a throwaway knowledge repository.
  k="$TEST_HOME/k"
  doc="$TEST_HOME/LEARNINGS.md"
  mkdir -p "$k/meta" "$k/aws" "$k/projects/learnings"
  echo a > "$k/meta/INDEX.md"
  echo b > "$k/meta/GUIDE.md"
  echo c > "$k/aws/s3.md"
  echo d > "$k/aws/lambda.md"
  echo e > "$k/aws/iam.md"
  echo mirror > "$k/projects/learnings/demo.md"
  git -C "$k" init -q
  git -C "$k" config commit.gpgsign false
  git -C "$k" add -A
  git -C "$k" commit -q -m "init"
  h1="$(git -C "$k" rev-parse --short HEAD)"
  printf '%s\n' '# T' '' '## Inventory Log' '' '### One (2026-01-01)' '' '- **Lesson**: x' > "$doc"

  # The run the judgement is made from.
  run_in "$TEST_HOME" bash "$INVENTORY" --file "$doc" --knowledge "$k"
  r1="$(printf '%s\n' "$OUT" | sed -n 's/^record=//p')"
  has "record=$r1" || ok=1
  has "(knowledge@$h1)" || ok=1

  # Another session commits a knowledge file before the line is written.
  echo "a lesson nobody compared yet" > "$k/aws/new.md"
  git -C "$k" add aws/new.md
  git -C "$k" commit -q -m "another session"
  h2="$(git -C "$k" rev-parse --short HEAD)"
  run_in "$TEST_HOME" bash "$INVENTORY" --file "$doc" --knowledge "$k"
  r2="$(printf '%s\n' "$OUT" | sed -n 's/^record=//p')"
  has "(knowledge@$h2)" || ok=1
  if [ -z "$r1" ] || [ "$r1" = "$r2" ]; then
    echo "  FAIL: the two runs should print different record= values ('$r1', '$r2')"
    ok=1
  fi

  # The first value on the line: the last run shows both commits, and the file
  # that came in between is in the scope of the next inventory.
  printf '%s\n' '# T' '' '## Inventory Log' '' "- **Inventory**: $r1 — full. graduated 0" '' \
    '### One (2026-01-01)' '' '- **Lesson**: x' > "$doc"
  run_in "$TEST_HOME" bash "$INVENTORY" --file "$doc" --knowledge "$k"
  has "baseline=knowledge@$h1" || ok=1
  has "knowledge_head=knowledge@$h2" || ok=1
  has "changed=1 of 6 file(s) since knowledge@$h1" || ok=1
  has "changed: aws/new.md" || ok=1

  # The later value on the line: the same file is in no scope any more.
  printf '%s\n' '# T' '' '## Inventory Log' '' "- **Inventory**: $r2 — full. graduated 0" '' \
    '### One (2026-01-01)' '' '- **Lesson**: x' > "$doc"
  run_in "$TEST_HOME" bash "$INVENTORY" --file "$doc" --knowledge "$k"
  has "baseline=knowledge@$h2" || ok=1
  has "changed=0 of 6 file(s) since knowledge@$h2" || ok=1
  assert_output_not_contains "$OUT" "changed: " "no file should be listed as changed" || ok=1

  # A commit of a mirror (what Step 6 makes) moves the repository and adds nothing to the scope.
  echo "more" >> "$k/projects/learnings/demo.md"
  git -C "$k" add projects/learnings/demo.md
  git -C "$k" commit -q -m "kaizen sync"
  h3="$(git -C "$k" rev-parse --short HEAD)"
  run_in "$TEST_HOME" bash "$INVENTORY" --file "$doc" --knowledge "$k"
  has "baseline=knowledge@$h2" || ok=1
  has "knowledge_head=knowledge@$h3" || ok=1
  has "changed=0 of 6 file(s) since knowledge@$h2" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 16: where the reference check cannot run, the substitute is written ---
# Outside a git work tree kaizen-ref-grep.py judges nothing (status=skipped).
# The command used to say only "report that it could not run", and, a few lines
# above, "do not assemble a grep on the spot": two runs in a project that was
# not a repository yet assembled one. The substitute is a script that is
# already there, and its options are the part that has to be right: `--also
# docs` does not read CLAUDE.md, one of the two things the command edits.
test_skipped_substitute() {
  local test_name="Step 4: where ref-grep cannot run, the names the edit removed are searched for with the search script, and the report says the check did not run"
  setup_test_env "$test_name"
  local ok=0 step4 sub rules n i P K d="$KAIZEN_CLI_DIR/docs"
  step4="$(section 'Step 4: 承認後に更新実行')"
  sub="$(section '実行できない回は、語で探す' "$REF_CHECK")" || ok=1
  rules="$(after_template)"

  # The step says when; which words and which command are in the section it leads to (the command is written once).
  assert_output_contains "$step4" "- **実行できない回は、語で探す**: git の管理外（\`status=skipped\`）と、\`python3\` が無い環境では、上のスクリプトは何も判定しない。" || ok=1
  assert_output_contains "$step4" "\`.claude/skills/kaizen-update-docs/REF_CHECK.md § 実行できない回は、語で探す\` を読み、そのコマンドで代える" || ok=1
  in_order "$step4" "**参照の確認（必須）**" "**実行できない回は、語で探す**" || ok=1
  in_order "$step4" "**実行できない回は、語で探す**" "**最後に、Step 1 の計測をもう一度実行する**" \
    "the substitute comes before the last measurement" || ok=1
  assert_output_contains "$sub" "\`python3\` が無い環境では、\`kaizen-ref-grep.py\` は何も判定しない。" || ok=1
  assert_output_contains "$sub" "今回の編集で消えた・書き換わった名前（改名した見出しの旧名、動かした・消したファイルの名前、訂正した語）" || ok=1
  assert_output_contains "$sub" \
    '  bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" --also . --also "<このセッションの memory ディレクトリ>" -- <語> [<語>...]' || ok=1
  assert_output_contains "$sub" "2 つ目の \`--also\` は Step 1 の \`--memory\` と同じパス" || ok=1
  assert_output_contains "$sub" "直したあとで、同じ検索をもう一度実行する。" || ok=1
  n="$(cat "$UPDATE_DOCS_DIR"/*.md | grep -cF 'kaizen-search-knowledge.sh" --also . ' || true)"
  [ "$n" = "1" ] || { echo "  FAIL: the substitute command should be written once in the command (found $n)"; ok=1; }
  # Why "." and not "docs", how a cut list shows, where the hits are read, and a project without knowledge/.
  assert_output_contains "$sub" "\`--also docs\` では、\`CLAUDE.md\` に残った語が出ない" || ok=1
  assert_output_contains "$sub" "\`the first N of M files\`" || ok=1
  assert_output_contains "$sub" "\`more line(s)\`" || ok=1
  assert_output_contains "$sub" "\`--max-files\`・\`--max-lines\` を上げてやり直す" || ok=1
  assert_output_contains "$sub" "上の「参照チェックの読み方」の「張り替えるか、据え置くか」で分ける" || ok=1
  assert_output_contains "$sub" "\`knowledge/\` の無いプロジェクトでは \`status=partial\`（終了コード 1）になる。" || ok=1
  assert_output_contains "$sub" "この検索は省かない" || ok=1
  assert_output_contains "$sub" "\`.claude/skills/kaizen-reflect-learning/CRITERIA.md § knowledge/ の検索方法\`" || ok=1
  # What the search does not replace, and the one direction another script still covers.
  assert_output_contains "$sub" "代わりになるのは、語の残りを探す部分だけである。" || ok=1
  assert_output_contains "$sub" 'python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" --project .' || ok=1
  assert_output_contains "$sub" "行の途中に吸収された見出しと、行番号での参照は、判定されていない" || ok=1
  # The report: a second form of the same line, which cannot be read as a clean result.
  assert_output_contains "$sub" \
    "\`参照チェック: 実行できず（<git の管理外 / python3 なし>） — 語で探した: <語、… / 語なし> → 張り替え N 件 / 据え置き N 件 / 確認待ち N 件。参照の実在: <MISS N 件 / 未確認>\`" || ok=1
  assert_output_contains "$sub" "（「該当なし」と書かない）" || ok=1
  assert_output_contains "$sub" "その場で組まない" || ok=1

  # Before the approval, the same command.
  assert_output_contains "$rules" "\`.claude/skills/kaizen-update-docs/REF_CHECK.md § 実行できない回は、語で探す\` のコマンドで探す" || ok=1
  # The commit checklist leads to the same command.
  assert_file_contains "$COMMITTING" \
    "\`.claude/skills/kaizen-update-docs/REF_CHECK.md § 実行できない回は、語で探す\`" || ok=1

  # The documentation says it in both languages.
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "Outside a git work tree there is no change to start from" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "git の管理外では、起点になる変更が無い。" || ok=1
  assert_file_contains "$d/QUICKSTART.md" 'kaizen-search-knowledge.sh --also .' || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" 'kaizen-search-knowledge.sh --also .' || ok=1

  # --- The scripts, in a project that is not a git repository ---
  P="$TEST_HOME/proj"
  K="$TEST_HOME/kn"
  mkdir -p "$P/docs" "$K/aws" "$K/projects/details"
  printf '# Project\n\nThe queue is called tray-omega51.\n' > "$P/CLAUDE.md"
  printf '# Guide\n\n## Setup\n\nStart tray-omega51 first. See `docs/NOTES.md § Nowhere` and `knowledge/aws/S3.md § Queues`.\n' > "$P/docs/GUIDE.md"
  printf '# Notes\n\n## Log\n\n' > "$P/docs/NOTES.md"
  for i in 1 2 3 4 5 6 7; do printf 'run %s used tray-omega51\n' "$i" >> "$P/docs/NOTES.md"; done
  printf 'QUEUE = "tray-omega51"\n' > "$P/app.py"
  printf '# S3\n\n## Queues\n\ntray-omega51 is a queue.\n' > "$K/aws/S3.md"
  printf '# Mirror\n\ntray-omega51 again.\n' > "$K/projects/details/proj.md"
  ln -s "$K" "$P/knowledge"
  mkdir -p "$TEST_HOME/memory"
  printf -- '---\nname: queue\n---\n\nAlways start tray-omega51 first.\n' > "$TEST_HOME/memory/queue.md"

  # The command of the step: the project's files (CLAUDE.md among them), knowledge/ and the memory files, in one run.
  run_in "$P" bash "$SEARCH" --also . --also "$TEST_HOME/memory" tray-omega51
  rc_is 0 || ok=1
  has "status=ok" || ok=1
  has '[K] "tray-omega51": 6 file(s)' || ok=1
  has "  $TEST_HOME/memory/queue.md" "a memory file that still carries the word is listed" || ok=1
  has "  ./CLAUDE.md" || ok=1
  has "  ./docs/GUIDE.md" || ok=1
  has "  ./docs/NOTES.md" || ok=1
  has "  ./app.py" "a file that is not Markdown is searched as well" || ok=1
  has "  knowledge/aws/S3.md" "knowledge/ is read through the link" || ok=1
  assert_output_not_contains "$OUT" "projects/details" "the mirrors are not searched, and the link is not walked a second time" || ok=1
  # The lines of a file are cut at five, and the output says so.
  has "[H] ./docs/NOTES.md (7 line(s))" || ok=1
  has "2 more line(s) (raise --max-lines)" || ok=1
  run_in "$P" bash "$SEARCH" --also . --max-lines 100 tray-omega51
  assert_output_not_contains "$OUT" "more line(s)" "with --max-lines raised, every line is printed" || ok=1
  has "  L11 (§ Log): run 7 used tray-omega51" || ok=1

  # The files are cut at ten, and the output says so; [K] still lists them all.
  for i in 1 2 3 4 5 6 7 8; do printf '# F\n\ntray-omega51\n' > "$P/docs/F$i.md"; done
  run_in "$P" bash "$SEARCH" --also . tray-omega51
  has '[K] "tray-omega51": 13 file(s)' || ok=1
  has "[H] (the first 10 of 13 files" || ok=1
  has "  ./docs/NOTES.md" "[K] lists a file whose lines were cut from [H]" || ok=1
  for i in 1 2 3 4 5 6 7 8; do rm -f "$P/docs/F$i.md"; done

  # What the issue first proposed: --also docs does not read CLAUDE.md.
  run_in "$P" bash "$SEARCH" --also docs tray-omega51
  rc_is 0 || ok=1
  has "  docs/GUIDE.md" || ok=1
  assert_output_not_contains "$OUT" "CLAUDE.md" "--also docs leaves CLAUDE.md out" || ok=1

  if command -v python3 >/dev/null 2>&1; then
    # The check itself: nothing judged, and the note names the same command (no "by hand").
    run_in "$P" python3 "$REF_GREP" --project . --term tray-omega51
    rc_is 3 || ok=1
    has "status=skipped" || ok=1
    has "kaizen-search-knowledge.sh --also . <word>" "the note names the command of the step" || ok=1
    has "kaizen-check-refs.py --project" || ok=1
    has ".claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方" "the note leads to the rules for reading a hit" || ok=1
    assert_output_not_contains "$OUT" "by hand" || ok=1
    has "--also <memory dir>" || ok=1
    # Whether the references resolve is judged without git, by the command as the step writes it.
    run_in "$P" python3 "$CHECK_REFS" --project .
    rc_is 1 || ok=1
    has 'MISS docs/GUIDE.md:5  `docs/NOTES.md § Nowhere`' || ok=1
    has "total: scanned 3 file(s) / references OK 1 / OK~ 0 / MISS 1" "a reference into knowledge/ resolves through the link" || ok=1
  else
    echo "  (the ref-grep and check-refs cases are skipped: python3 not available)"
  fi

  # A project without knowledge/: partial, and the project's files are still searched.
  rm "$P/knowledge"
  run_in "$P" bash "$SEARCH" --also . tray-omega51
  rc_is 1 || ok=1
  has "status=partial" || ok=1
  has "not-scanned: knowledge/" || ok=1
  has "  ./CLAUDE.md" || ok=1
  has "  ./docs/GUIDE.md" || ok=1
  if command -v python3 >/dev/null 2>&1; then
    # Without knowledge/ the reference check still runs; a reference into knowledge/ has no target.
    run_in "$P" python3 "$CHECK_REFS" --project .
    rc_is 1 || ok=1
    has 'MISS docs/GUIDE.md:5  `knowledge/aws/S3.md § Queues` (referenced file not found)' || ok=1
    has "total: scanned 3 file(s) / references OK 0 / OK~ 0 / MISS 2" || ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 17: what a second run may leave unread, and how a narrowed scope is decided ---
# Step 1 let a second run in the same session list the files it did not read
# again, and did not say when that is allowed: a run after the conversation had
# been compacted left half of the files unread and searched them for words
# instead. Step 2 narrowed the graduation check to "the entries the changed
# files could cover", which a file name cannot decide. Both now name what is
# looked at. The diff is the part git has to get right: it starts at the commit
# of the inventory line, it is empty for a file git does not track yet, and
# the heading it shows can be the one below the changed line.
test_reread_and_narrowed_scope() {
  local test_name="Step 1 and Step 2: a file is left unread only while its text is in the context, and a narrowed scope is decided from the diff of the changed files"
  setup_test_env "$test_name"
  local ok=0 step1 step2 how tpl store k P r1 base d="$KAIZEN_CLI_DIR/docs"
  step1="$(section 'Step 1: 現状把握')"
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')"
  how="$(section '関係しうるエントリの決め方' "$CASES")"
  tpl="$(template)"

  # Step 1: the two conditions, and what does not stand in for the read.
  assert_output_contains "$step1" \
    "- **同じセッションの 2 回目で読み直しを省けるのは、次の 2 つがどちらも成り立つファイルだけである**。" || ok=1
  assert_output_contains "$step1" "**全文を読んだあとで、そのファイルが変わっていない**" || ok=1
  assert_output_contains "$step1" "\`git status\` に出ないことでは決めない" || ok=1
  assert_output_contains "$step1" "**読んだ本文が、いまの文脈に原文のまま残っている**" || ok=1
  assert_output_contains "$step1" "圧縮があったかどうかではなく、本文がいまあるかどうかで決める" || ok=1
  assert_output_contains "$step1" "引用できないファイルは読み直す" || ok=1
  assert_output_contains "$step1" "語の検索を、読み直しの代わりにしない" || ok=1
  assert_output_contains "$step1" "迷ったら読み直す" || ok=1
  in_order "$step1" "同じセッションの 2 回目で読み直さなかったファイルも、ここに書く" \
    "**同じセッションの 2 回目で読み直しを省けるのは" || ok=1

  # Step 2: the row points at the rule, and the rule names the command, its
  # start, and how an empty diff and a heading are read.
  assert_output_contains "$step2" "決め方は、下の「関係しうるエントリの決め方」" || ok=1
  assert_output_contains "$step2" "**関係しうるエントリの決め方**" || ok=1
  # The core of the rule stays in the step; the way to read the diff is behind the condition.
  assert_output_contains "$step2" "ファイル名だけで決めない" || ok=1
  assert_output_contains "$how" \
    'git -C knowledge diff <baseline= の knowledge@ のあとのコミット> -- <changed: の行のパス>' || ok=1
  assert_output_contains "$how" "一覧を自分で取り直さない" || ok=1
  assert_output_contains "$how" "**差分が空のファイルは、「変わっていない」ではない**" || ok=1
  assert_output_contains "$how" "節は、変わった行より上にある直近の見出しである" || ok=1
  assert_output_contains "$how" \
    'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" --list knowledge/<changed: の行のパス>' || ok=1
  assert_output_contains "$how" "差分に語があっただけでは、卒業としない" || ok=1
  # The diff only decides the scope: with every entry compared it is not needed.
  assert_output_contains "$how" "**絞らずに全エントリを照合する回は、この節の差分を読まなくてよい**" || ok=1
  assert_output_contains "$how" "1 件でも外すなら、下のとおりに読んで決める" || ok=1
  assert_output_contains "$step2" "（絞らずに全エントリを照合する回は、差分を読まなくてよい）" || ok=1

  # Step 1: a record that only grows is told without reading its text.
  assert_output_contains "$step1" "   - **追記だけの経緯の記録も、ファイルで決める**: サブディレクトリにある、" || ok=1
  assert_output_contains "$step1" "今回の作業で、既存の行を消しても書き換えてもいない（\`git diff\` に \`-\` の行が無い）。どちらかが欠ける・確かめられないファイルと、前からある節に更新候補が関わるファイルは、全文を読む" || ok=1
  assert_output_contains "$step1" "足した節だけを読んだファイルは、「読まなかったもの」に、読んだ節を添えて挙げる" || ok=1
  in_order "$step2" "範囲を絞れるのは、卒業の判定が" "**関係しうるエントリの決め方**" || ok=1
  in_order "$step2" "**関係しうるエントリの決め方**" "**卒業の照合方法**" \
    "the scope is decided before the entries are compared" || ok=1
  # The evidence shows whether the diffs were read.
  assert_output_contains "$tpl" "差分を読んだのは、\`changed:\` の N 件のうち M 件" || ok=1

  # The design principles say both, in both languages.
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" \
    "only while its text is still in the conversation" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" \
    "読んだ本文がいまの会話に残っているファイルだけである" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" \
    "not from the file names, which do not say what changed" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" \
    "ファイル名は、中の何が変わったかを言わない" || ok=1

  # What git prints, in a throwaway knowledge repository that the project
  # reaches through a symlink (the registry is a subdirectory of the repository).
  store="$TEST_HOME/store"
  k="$store/reg"
  P="$TEST_HOME/proj"
  mkdir -p "$k/meta" "$k/aws" "$k/projects/learnings" "$P/docs"
  printf '%s\n' '# Guide' '' '## Alpha' '' 'one' 'two' 'three' 'four' 'five' 'six' '' \
    '## Beta' '' 'b1' 'b2' 'b3' 'b4' 'b5' 'b6' '' '## Gamma' '' 'g1' > "$k/meta/GUIDE.md"
  echo a > "$k/meta/INDEX.md"
  echo c > "$k/aws/s3.md"
  echo d > "$k/aws/lambda.md"
  echo e > "$k/aws/iam.md"
  echo f > "$k/aws/sqs.md"
  echo mirror > "$k/projects/learnings/demo.md"
  git -C "$store" init -q
  git -C "$store" config commit.gpgsign false
  git -C "$store" add -A
  git -C "$store" commit -q -m "init"
  ln -s "$k" "$P/knowledge"
  printf '%s\n' '# T' '' '## Inventory Log' '' '### One (2026-01-01)' '' '- **Lesson**: x' > "$P/docs/LEARNINGS.md"
  run_in "$P" bash "$INVENTORY"
  r1="$(printf '%s\n' "$OUT" | sed -n 's/^record=//p')"
  printf '%s\n' '# T' '' '## Inventory Log' '' "- **Inventory**: $r1 — full. graduated 0" '' \
    '### One (2026-01-01)' '' '- **Lesson**: x' > "$P/docs/LEARNINGS.md"

  # Since then: a committed edit, a committed new file, an uncommitted edit, a
  # file git does not track yet, and a mirror.
  printf '%s\n' '# Guide' '' '## Alpha' '' 'one' 'two' 'three' 'four' 'five' 'six' '' \
    '## Beta' '' 'b1' 'b2' 'b3' 'b4' 'b5' 'b6' 'b7 added line' '' '## Gamma' '' 'g1' > "$k/meta/GUIDE.md"
  git -C "$store" commit -q -am "edit beta"
  printf '%s\n' '# New' '' '## Fresh' 'text' > "$k/aws/new.md"
  git -C "$store" add reg/aws/new.md
  git -C "$store" commit -q -m "new file"
  echo 'g2 uncommitted' >> "$k/meta/GUIDE.md"
  printf '%s\n' '# U' '## Untracked section' 'u' > "$k/aws/untracked.md"
  echo more >> "$k/projects/learnings/demo.md"

  run_in "$P" bash "$INVENTORY"
  has "scope=narrowed" || ok=1
  has "changed: meta/GUIDE.md" || ok=1
  has "changed: aws/new.md" || ok=1
  has "changed: aws/untracked.md" || ok=1
  assert_output_not_contains "$OUT" "changed: projects/" "a mirror is not in the list" || ok=1
  base="$(printf '%s\n' "$OUT" | sed -n 's/^baseline=knowledge@//p')"
  [ -n "$base" ] || { echo "  FAIL: the inventory printed no baseline="; ok=1; }

  # The command of Step 2, with the path copied from the changed: line.
  run_in "$P" git -C knowledge diff "$base" -- meta/GUIDE.md
  rc_is 0 || ok=1
  has "+b7 added line" || ok=1
  has "+g2 uncommitted" "an uncommitted change is in the diff, as it is in the list" || ok=1
  # The changed line is in Beta; the hunk shows only the heading below it.
  has "@@ -17,7 +17,9 @@" || ok=1
  has " ## Gamma" || ok=1
  assert_output_not_contains "$OUT" "## Beta" "the heading of the changed section is not in the hunk" || ok=1
  run_in "$P" bash "$EXTRACT" --list knowledge/meta/GUIDE.md
  rc_is 0 || ok=1
  has "12: ## Beta" || ok=1
  has "22: ## Gamma" "line 20, the added line, is above this heading" || ok=1

  run_in "$P" git -C knowledge diff "$base" -- aws/new.md
  has "+## Fresh" "a new file that was committed is in the diff" || ok=1

  # A file git does not track yet: listed, and its diff is empty without an error.
  run_in "$P" git -C knowledge diff "$base" -- aws/untracked.md
  rc_is 0 || ok=1
  [ -z "$OUT" ] || { echo "  FAIL: the diff of an untracked file should be empty, got: $OUT"; ok=1; }
  # So is the diff of a path that was mistyped.
  run_in "$P" git -C knowledge diff "$base" -- aws/untrakced.md
  rc_is 0 || ok=1
  [ -z "$OUT" ] || { echo "  FAIL: the diff of a mistyped path should be empty, got: $OUT"; ok=1; }

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 18: the rules of CLAUDE.md have a way out ---
# A rule is added to CLAUDE.md one at a time and is never asked about again. The
# review starts at a mark on either axis; which of the three states applies has
# to follow from the text of the command alone, because a change to the
# guidelines template does not reach an existing knowledge directory.
test_claude_md_rules_review() {
  local test_name="CLAUDE.md review: shorten, remove and keep follow from the command, the rule itself stays, and a removal is not part of yes"
  setup_test_env "$test_name"
  local ok=0 step1 step2 review step3 tpl apart manage lang f mark
  step1="$(section 'Step 1: 現状把握')"
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')"
  step3="$(section 'Step 3: 更新提案を一括表示')"
  tpl="$(template)"

  # When it starts: either axis, at either level.
  assert_output_contains "$step1" '`consider`（200 行以上、または 12,000 バイト以上）と `over`（300 行超、または 18,000 バイト超）は、行数とバイトの重い方で決まり' || ok=1
  assert_output_contains "$step1" 'どちらの回も、Step 2 の「`CLAUDE.md` の見直し」を行い' || ok=1

  # The three states, each with its condition and its action.
  assert_output_contains "$step2" '**`CLAUDE.md` の見直し**（`claude_md=` が `consider` か `over` の回は必ず。`ok` の回は不要）: `.claude/skills/kaizen-update-docs/CASES.md § CLAUDE.md の見直し` を読んで行う' || ok=1
  review="$(section 'CLAUDE.md の見直し' "$CASES")" || ok=1
  assert_output_contains "$review" '（`claude_md=` が `consider` か `over` の回は必ず。`ok` の回は不要）' || ok=1
  assert_output_contains "$review" '| **縮める** | テスト・lint・スクリプトが、その規則への違反を検出している | 規則の本文（何をする・しないか、どこに効くか）と、詳細への参照だけを残す。' || ok=1
  assert_output_contains "$review" '| **外す** | 前提が無くなった（対象の機能・ファイルが無い、別の規則に含まれた） | 削除を、Step 3 の別枠の項目で提案する |' || ok=1
  assert_output_contains "$review" '| **残す** | 上のどちらでもない | 変えない |' || ok=1

  # "Detected" is a fact about the test, and what is not detected stays written.
  assert_output_contains "$review" '違反を 1 つ入れるとテストが落ちるかで決める' || ok=1
  assert_output_contains "$review" '「テストで強制」と書いてあることや、テストの名前では決めない' || ok=1
  assert_output_contains "$review" '**検出されない部分（「〜を書かない」のような禁止に多い）は、残す文に入れる**' || ok=1
  assert_output_contains "$review" '「詳細は〜を参照」だけの行は、規則を運ばない' || ok=1
  assert_output_contains "$review" '参照先に `docs/LEARNINGS.md` のエントリを使わない（棚卸しで消える）' || ok=1

  # A mark, not a limit.
  assert_output_contains "$review" '目安は、見直しのきっかけであって上限ではない。サイズだけを理由に、規則を外さない。新しい規則を書くのも見送らない。' || ok=1
  assert_output_contains "$review" '分からなければ全件を見る' "a later run narrows the review only from a known commit" || ok=1

  # The proposal: both numbers, the evidence, and the removal under a letter.
  assert_output_contains "$tpl" '**現在のサイズ**: XXX行 / XXXバイト、判定 [ok / consider by … / over by …]' || ok=1
  assert_output_contains "$tpl" '- **`CLAUDE.md` の見直し**: [規則 N 件: 縮める N / 外す N / 残す N。' || ok=1
  apart="$(awk '/^### 別枠の項目/ { on = 1; next } /^### / { on = 0 } on' <<<"$tpl")"
  assert_output_contains "$apart" '`CLAUDE.md` の規則を外す: [規則（無くなった前提）] | 外すと、次のセッションから効かなくなる | `CLAUDE.md` | 規則を残す |' || ok=1
  assert_output_contains "$step3" '**`CLAUDE.md` の規則を外すことも「はい」に含めない**' || ok=1

  # The marks are written out in the command, and are those of the script and
  # of the guidelines in both languages.
  manage="$(section 'docs/ 推奨構成・CLAUDE.md 管理ルール')"
  for mark in '200行未満' '12,000バイト未満' '300行' '18,000バイト'; do
    assert_output_contains "$manage" "$mark" || ok=1
  done
  f="$KAIZEN_CLI_DIR/framework/bin/kaizen-docs-inventory.sh"
  for mark in 'CLAUDE_CONSIDER=200' 'CLAUDE_MUST=300' 'CLAUDE_CONSIDER_BYTES=12000' 'CLAUDE_MUST_BYTES=18000'; do
    assert_file_contains "$f" "$mark" || ok=1
  done
  f="$KAIZEN_CLI_DIR/framework/templates/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md"
  assert_file_contains "$f" '| **200行未満 かつ 12,000バイト未満** |' || ok=1
  assert_file_contains "$f" '| **300行超 または 18,000バイト超** |' || ok=1
  f="$KAIZEN_CLI_DIR/framework/templates/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md"
  assert_file_contains "$f" '| **Under 200 lines and under 12,000 bytes** |' || ok=1
  assert_file_contains "$f" '| **Over 300 lines or over 18,000 bytes** |' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 19: a decision is recorded as a precedent only with its reason and its scope ---
# The templates carry the form, but a change to a template does not reach an
# existing project, so the rule has to follow from the command alone.
test_decision_sorting() {
  local test_name="decisions: one without a reason or a scope is not proposed for the design decisions or CLAUDE.md"
  setup_test_env "$test_name"
  local ok=0 step2 sorting tpl lang f d="$KAIZEN_CLI_DIR/docs"
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')"
  tpl="$(template)"
  sorting="$(section '判断の仕分け' "$CASES")"

  # The category row sends its reader to the sorting, which says what it covers.
  assert_output_contains "$step2" "| **意思決定の記録** | 設計判断、採用したアプローチとその理由（書き先は、下の「判断の仕分け」で決める） |" || ok=1
  assert_output_contains "$sorting" "事実・仕様・教訓には掛けない" || ok=1

  # The step carries the core of the rule, for a run that does not open the section.
  assert_output_contains "$step2" "\`.claude/skills/kaizen-update-docs/CASES.md § 判断の仕分け\` を読み、暫定（既定）か前例かを決める。理由か範囲を書けない判断には、番号を付けず、原本・Design Decisions・\`CLAUDE.md\` に書く提案にもしない" || ok=1

  # The two kinds: what is written, and where.
  assert_output_contains "$sorting" "| | 暫定の判断（既定） | 前例にしてよい判断 |" || ok=1
  assert_output_contains "$sorting" "| 条件 | 右の条件が 1 つでも欠ける | 理由と範囲を書けて、ユーザーが承認する |" || ok=1
  assert_output_contains "$sorting" "| 書くこと | 範囲、見直すきっかけ | 理由、範囲（どこに、いつまで効くか） |" || ok=1
  assert_output_contains "$sorting" \
    "| 置き場 | その場（コードのコメント、PR、issue）。先送りした作業は \`docs/NEXT_STEPS.md\` の \`## Deferred\` | 番号（\`D12\`）を付けて、原本を \`docs/decisions/D12.md\` に、要約を \`docs/PROJECT_SUMMARY.md § Design Decisions\` に。毎回の作業に効かせるものは \`CLAUDE.md\`。" || ok=1

  # The rule itself, and the ways around it that are closed.
  assert_output_contains "$sorting" \
    "- **理由か範囲を書けない判断には、番号を付けない。原本・Design Decisions・\`CLAUDE.md\` に書く提案にもしない**: 番号は権威に見える。その判断には、上の暫定の置き場を案内する。調査の記録と、作業の完了報告にも、番号を付けない。「暫定」と書き添えて置くこともしない" || ok=1
  assert_output_contains "$sorting" "- **前例にしてよい判断は、番号を付けて原本に書く**: 短くても、1 件 1 ファイルにする" || ok=1
  assert_output_contains "$sorting" "載っていないことは、決定が無いことを意味しない" || ok=1
  assert_output_contains "$sorting" "**何度も参照されたこと、以前からそうしていることは、前例にする理由にしない**" || ok=1
  assert_output_contains "$sorting" "**決めていないことを「〜しない」と書かない**" || ok=1
  assert_output_contains "$sorting" "前提が続く間だけ成り立つ判断は、その前提を範囲に書く" || ok=1

  # What the first trial run had to guess: how much a provisional decision asks
  # for, what to do without a condition, and which of the two places to use.
  assert_output_contains "$sorting" "別枠の項目にも、\`docs/NEXT_STEPS.md\` への起票にもしない。起票するのは、先送りした作業だけ" || ok=1
  assert_output_contains "$sorting" "**見直すきっかけが分からなければ、提案で聞く**: 推測で埋めない。決まらなければ「きっかけ: 未定」と書く" || ok=1
  assert_output_contains "$sorting" "置き場は、暫定の判断と同じである。" || ok=1
  assert_output_contains "$sorting" "前例のうち、毎回の作業に効かせるものは \`CLAUDE.md\` に、必要になったときに引くものは原本と Design Decisions に書く。" || ok=1
  assert_output_contains "$sorting" "理由がその行に収まれば、原本は無くてよい。収まらなければ原本に書き、行から \`D12\` で指す" || ok=1

  # It does not collide with the rules for CLAUDE.md and for auto memory.
  assert_output_contains "$sorting" "ユーザーが明示した常時の指示は、指示されたこと（と日付）を理由に書いてよい。範囲は指示されたとおりに書き、広げない" || ok=1
  assert_output_contains "$sorting" "\`CLAUDE.md\` に書く行には、規則の本文と範囲を入れる。" || ok=1
  assert_output_contains "$sorting" "**既にある記録は、一括で仕分けない。番号も、一括で付けない**" || ok=1
  assert_output_contains "$sorting" "理由が無ければ暫定とみなし、新しい判断の根拠に引かない。\`CLAUDE.md\` の規則は、理由が書かれていなくても従う" || ok=1
  assert_output_contains "$step2" "どこに効くかも書く。「詳細は〜を参照」だけの行は、規則を運ばない" || ok=1
  assert_output_contains "$step2" "範囲を決められない規則 — も維持である" || ok=1

  # The other places of the command that name the design decisions agree.
  assert_output_contains "$step2" "\`docs/decisions/\` の原本と、\`docs/PROJECT_SUMMARY.md § Design Decisions\` の要約（理由と範囲を書ける判断だけ。上の「判断の仕分け」）" || ok=1
  assert_output_contains "$(section '標準セクション構造' "$CASES")" "理由と範囲を書ける判断だけを置く（Step 2 の「判断の仕分け」）" || ok=1
  assert_output_contains "$(section 'プロジェクト完了時チェックリスト' "$CASES")" "参考になる判断（理由と範囲が書かれたもの）" || ok=1

  # The proposal shows it, and a session that cannot ask does not write one.
  assert_output_contains "$tpl" "- [セクション名]: [追加内容の要約。判断なら、理由と範囲も書く]" || ok=1
  assert_output_contains "$tpl" "- 原本 \`docs/decisions/D12.md\`: [決めたこと、理由、範囲、比べた案とやめた理由]" || ok=1
  assert_output_contains "$tpl" "  - 要約の行: [\`- **D12. …** — 理由: … / 範囲: …\` / 載せない（理由）]" || ok=1
  assert_output_contains "$tpl" "  - 置き換える決定: [D9（原本に「D12 で置き換え」の行を足し、要約から外す） / なし]" || ok=1
  assert_output_contains "$tpl" "- **判断の仕分け**: \`decisions=\` の行を転記。[前例 N 件（番号か、番号を付けずに \`CLAUDE.md\` に書く行、理由、範囲。同じ論点の決定を探した語と結果） / 暫定・保留 N 件（置き場、見直すきっかけ） / なし]" || ok=1
  assert_output_contains "$(section 'ユーザーに確認できないセッション' "$CASES")" "| それ以外（判断を \`docs/decisions/\`・Design Decisions・\`CLAUDE.md\` に書くこと、" || ok=1

  # New projects start with the form, in both languages.
  f="$KAIZEN_CLI_DIR/framework/templates/en/docs/PROJECT_SUMMARY.md.template"
  assert_file_contains "$f" "— Reason: [why] / Scope: [where it applies, and until when]" || ok=1
  assert_file_contains "$f" "Do not give it a number, and do not put it here, not even labeled as provisional" || ok=1
  f="$KAIZEN_CLI_DIR/framework/templates/ja/docs/PROJECT_SUMMARY.md.template"
  assert_file_contains "$f" "— 理由: [なぜ] / 範囲: [どこに、いつまで効くか]" || ok=1
  assert_file_contains "$f" "番号を付けず、「暫定」と書き添えても、ここには置きません" || ok=1

  # The documentation says it in both languages.
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "**A decision is provisional until its reason and its scope are written and the user has approved it.**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "**判断は、理由と範囲が書かれ、ユーザーが承認するまで、暫定である。**" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "- **Which decisions are recorded where**:" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "- **判断をどこに記録するか**:" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 20: a second inventory on the same day ---
# The line of the day is rewritten, not added. With the counts of the last run
# only, a lesson that graduated in the first run is on no line any more (its
# entry is gone from the file as well).
test_same_day_line() {
  local test_name="inventory line: a second run on the same day writes the total of the day, and adds up only what graduated"
  setup_test_env "$test_name"
  local ok=0 step2 how k doc h1 h2 day d="$KAIZEN_CLI_DIR/docs" t="$KAIZEN_CLI_DIR/framework/templates"
  step2="$(section 'Step 2: 作業履歴から更新候補を抽出')"
  how="$(section '同じ日にもう一度棚卸しをした' "$CASES")"

  assert_output_contains "$step2" "書き換えた行は、最後の回だけではなく、その日の合計を表す" || ok=1
  assert_output_contains "$step2" "（卒業は足し、候補と先送りは足さない）" || ok=1
  assert_output_contains "$how" "- **卒業**: 書き換える前の行の件数に、今回の件数を足す。" || ok=1
  assert_output_contains "$how" "回ごとの件数を \`卒業 3（1 + 2）\` の形で添え、今回が 0 件でも省かない（\`卒業 1（1 + 0）\`）" || ok=1
  assert_output_contains "$how" "「数値の規律」の「暗算で足さない」の例外はこの合計だけで、内訳があるので読む側が確かめられる" || ok=1
  assert_output_contains "$how" "前の回に数えたエントリは、本文が残っていても今回の件数に入れない" || ok=1
  # What is left over is counted by every run: adding it up counts it twice.
  assert_output_contains "$how" \
    "- **候補・先送り**: 足さない。棚卸しを終えた時点で残っている件数（スクリプトの \`candidates=\` の \`open\` と \`deferred\`）を書く。" || ok=1
  assert_output_contains "$how" \
    "- **範囲**: \`全件\` の回が 1 回でもあれば \`全件\`、無ければ \`絞り込み\`。\`knowledge@<commit>\` は、今回の \`record=\` の値にする" || ok=1
  assert_output_contains "$how" "前の回が書いた内訳の文は、残したまま今回の分を足す" || ok=1
  # An earlier verdict is taken over only under all four conditions.
  assert_output_contains "$step2" "前の回の判定を引き継げるエントリがある（\`.claude/skills/kaizen-update-docs/CASES.md § 同じ日にもう一度棚卸しをした\`）" || ok=1
  assert_output_contains "$how" "次の 4 つがすべて成り立つエントリだけは" || ok=1
  assert_output_contains "$how" "1 つでも欠けるか、迷ったら、照合し直す" || ok=1
  assert_output_contains "$how" "いまの文脈に原文のまま残っている" || ok=1
  assert_output_contains "$how" "- そのあと、エントリの本文が変わっていない" || ok=1
  assert_output_contains "$how" "- 判定のために読んだ節のファイルが、どれも \`changed:\` に出ていない" || ok=1
  assert_output_contains "$how" "- 今回、消す提案にするエントリではない" || ok=1
  assert_output_contains "$how" "今回照合したとは書かない" || ok=1
  # The line is a record of the end of the run.
  assert_output_contains "$step2" "- **コマンドを終えたあとで候補の状態が変わっても、行は書き換えない**" || ok=1

  # The templates and the design principles say the same, in both languages.
  assert_file_contains "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" \
    "卒業はその日の合計を \`卒業 3（1 + 2）\` の形で、候補と先送りは残っている件数を書く" || ok=1
  assert_file_contains "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" \
    "graduated is the total of the day, written as \`graduated 3 (1 + 2)\`; candidates and deferred are what is left" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" \
    "A second inventory on the same day rewrites the line, and the line then stands for the day" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" \
    "同じ日の 2 回目の棚卸しは行を書き換え、その行は 1 日分を表す。" || ok=1

  # The script reads the rewritten line, and prints the two counts the rule names.
  k="$TEST_HOME/k"
  doc="$TEST_HOME/LEARNINGS.md"
  mkdir -p "$k/aws"
  echo a > "$k/aws/s3.md"
  git -C "$k" init -q
  git -C "$k" config commit.gpgsign false
  git -C "$k" add aws/s3.md
  git -C "$k" commit -q -m "init"
  h1="$(git -C "$k" rev-parse --short HEAD)"
  echo b >> "$k/aws/s3.md"
  git -C "$k" add aws/s3.md
  git -C "$k" commit -q -m "between the two runs"
  h2="$(git -C "$k" rev-parse --short HEAD)"
  day="$(date +%Y-%m-%d)"
  printf '%s\n' '# T' '' '## 棚卸しの記録' '' \
    "- **棚卸し**: $day (knowledge@$h2) — 全件。卒業 3（1 + 2） / 候補 0 / 先送り 1" '' \
    '### One (2026-01-01)' '' '- **教訓**: x' '- **昇格候補**: y（先送り: 同じ失敗がもう一度起きたら）' > "$doc"
  run_in "$TEST_HOME" bash "$INVENTORY" --file "$doc" --knowledge "$k"
  rc_is 0 || ok=1
  has "inventories=1 " || ok=1
  has "last_inventory=$day" || ok=1
  has "baseline=knowledge@$h2" || ok=1
  has "candidates=1 (open 0, deferred 1)" || ok=1
  assert_output_not_contains "$OUT" "warning:" "the form with the counts of each run is no broken marker" || ok=1
  assert_output_not_contains "$OUT" "baseline=knowledge@$h1" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 21: a sync into a knowledge directory without git ---
# With git, the sync stops before it erases uncommitted text of the mirror.
# Without git it cannot tell, copies, and reports status=synced: the text is
# gone without a word. The command has to look before it syncs.
test_sync_without_git() {
  local test_name="registry sync: without git in knowledge/, what the copy would erase is looked for before the sync"
  setup_test_env "$test_name"
  local ok=0 step5 R="$TEST_KNOWLEDGE_DIR" P="$TEST_HOME/demo"
  step5="$(section 'Step 5: プロジェクトレジストリ同期')"

  assert_output_contains "$step5" "**同期で消える文を、同期の前に確かめる**" || ok=1
  assert_output_contains "$step5" "**止まらず上書きし、\`status=synced\` を返す**" || ok=1
  in_order "$step5" 'kaizen-registry.sh" status knowledge' 'kaizen-registry.sh" sync knowledge' \
    "the look at the mirrors comes before the sync" || ok=1
  assert_output_contains "$step5" "\`note=before syncing\` で始まる行が出たら" || ok=1
  assert_output_contains "$step5" "\`diff docs/PROJECT_SUMMARY.md knowledge/projects/details/<project_id= の値>.md\`" || ok=1
  assert_output_contains "$step5" "\`diff docs/LEARNINGS.md knowledge/projects/learnings/<project_id= の値>.md\`" || ok=1
  assert_output_contains "$step5" "あれば同期せずにユーザーに示し、残す文は \`docs/\` に移してから同期する（ユーザーに確認できないセッションでは同期せず、その行を最後の報告に残す）" || ok=1

  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.md" \
    "\`/kaizen-update-docs\` and the commit skill therefore run \`status\` first and compare the two files when it says so" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.ja.md" \
    "\`/kaizen-update-docs\` とコミット用スキルは、先に \`status\` を実行し、そう知らされた回は 2 つのファイルを比べる" || ok=1

  mkdir -p "$P/docs" "$R"
  printf '%s\n' '---' 'project:' '  id: demo' '  name: Demo' '  status: active' \
    '  created: 2026-01-01' '  updated: 2026-01-01' '---' '' '# Demo' > "$P/docs/PROJECT_SUMMARY.md"
  printf '%s\n' '# L' '' '### One' '' '- **Lesson**: x' > "$P/docs/LEARNINGS.md"
  ln -s "$R" "$P/knowledge"
  if git -C "$R" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    echo "  FAIL: the knowledge directory of the fixture should not be in a git repository"; ok=1
  fi
  run_in "$P" bash "$REGISTRY" sync --new-mirror knowledge; rc_is 0 || ok=1

  # Nothing to compare: no note, and the command goes on.
  run_in "$P" bash "$REGISTRY" status knowledge
  assert_output_not_contains "$OUT" "note=" || ok=1

  # Someone wrote into the mirror, and the project file was edited after that.
  echo "- **Note**: only in the mirror" >> "$R/projects/learnings/demo.md"
  echo "- **Note**: of this session" >> "$P/docs/LEARNINGS.md"
  run_in "$P" bash "$REGISTRY" status knowledge
  has "project_id=demo" || ok=1
  has "details=match" || ok=1
  has "learnings=stale" || ok=1
  grep -q '^note=before syncing' <<<"$OUT" \
    || { echo "  FAIL: status should print a line that starts with note=before syncing"; ok=1; }
  # The diff of the command shows the text on a `>` line.
  run_in "$P" diff docs/LEARNINGS.md knowledge/projects/learnings/demo.md
  has "> - **Note**: only in the mirror" || ok=1

  # Why the look is needed: the sync neither stops nor says anything.
  run_in "$P" bash "$REGISTRY" sync knowledge
  rc_is 0 || ok=1
  has "status=synced" || ok=1
  assert_output_not_contains "$OUT" "confirm:" || ok=1
  assert_output_not_contains "$(cat "$R/projects/learnings/demo.md")" "only in the mirror" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run ---
echo "=== /kaizen-update-docs: approval range, commit step, completion checklist ==="
test_scope_in_template
test_separate_items_in_template
test_scope_rules
test_commit_request
test_noninteractive
test_step4_follows_range
test_next_steps_observations
test_next_steps_numbers
test_written_before
test_close_watched_item
test_fold_git_claims
test_commit_step
test_two_way_link
test_completion_checklist
test_rerun_and_numbers
test_docs_both_languages
test_flow_order
test_term_before_edit
test_memory_rule_stays_read
test_reread_in_step4
test_reread_by_item
test_reread_uniform
test_record_point
test_skipped_substitute
test_reread_and_narrowed_scope
test_claude_md_rules_review
test_decision_sorting
test_same_day_line
test_sync_without_git
print_results
