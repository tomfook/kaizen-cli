#!/bin/bash
# Tests for the wording of /kaizen-suggest-next that a reader cannot check from
# the output: what the re-proposal guard may rest on, the section that shows
# what was held back, the optional issue source, what a run without a
# conversation starts from, and the section that names what was not read.
# Usage: bash tests/test_suggest_next.sh
#
# The command is read by a model, and a rule that is dropped from it fails
# silently: a candidate that was held back looks the same as one that was never
# considered, and an item nobody picked looks the same as one that was rejected.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

CMD="$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-suggest-next.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"

# The records a "rejected or deferred" verdict may rest on. The same words are
# in Step 1 (where the sources are listed) and in Step 2.5 (where the verdict
# is made), so the two cannot name different sets.
RECORDS='持続的な記録（`docs/PROJECT_SUMMARY.md § Design Decisions`・`docs/decisions/`・`docs/LEARNINGS.md`・`docs/NEXT_STEPS.md`・課題トラッカーの issue）'
HELD_BACK='### あえて提案しないもの（判断の記録）'

# --- Helpers ---
# The awk programs that cut a part out of a text read it to the end: one that
# exits early kills the printf that feeds it now and then (SIGPIPE), and pipefail
# with set -e then ends the whole file.

# section <heading> — the body of one section of the command (fence-aware)
section() { bash "$EXTRACT" "$CMD" "$1"; }

# subtree <heading> — the section with its subsections (Step 2.5 keeps its
# table and its rules under a subheading)
subtree() { bash "$EXTRACT" --subtree "$CMD" "$1"; }

# template — the output template of Step 4 (the first fenced block of the step)
template() {
  section 'Step 4: 提案を出力' \
    | awk '$0 == "```markdown" && !seen { seen = 1; inside = 1; next } inside && $0 == "```" { inside = 0 } inside { print }'
}

# after_template — what Step 4 says after the template is closed
after_template() {
  section 'Step 4: 提案を出力' \
    | awk '$0 == "```markdown" && !seen { seen = 1; inside = 1; next } inside && $0 == "```" { inside = 0; past = 1; next } past { print }'
}

# line_of <text> <fixed string> — the first line number the string is on, or 0
line_of() { assert_one_line "$2" >&2 || { echo 0; return 0; }; printf '%s\n' "$1" | grep -nF -- "$2" | head -n 1 | sed 's/:.*//' | grep . || echo 0; }

has_in() { assert_output_contains "$1" "$2" "${3:-should contain '$2'}"; }
hasnt_in() { assert_output_not_contains "$1" "$2" "${3:-should not contain '$2'}"; }

# is <got> <want> <what> — the two strings are the same
is() {
  [ "$1" = "$2" ] && return 0
  echo "  FAIL: $3: got '$1', want '$2'"
  return 1
}

# --- Test 1: the output shows what was held back ---
test_held_back_section() {
  local test_name="output: the template has the section for what was held back, and it is never left out"
  local ok=0 t rest
  t="$(template)"
  rest="$(after_template)"

  has_in "$t" "$HELD_BACK" "the template should have the section" || ok=1
  has_in "$t" '- [対象]: [抑止した規律] / 解除条件: [何が満たされたら提案するか]' \
    "the template should show the form of one line" || ok=1

  # A condition on a count shows the command that counted it, in both
  # directions: under the action when it is judged ripe, and in the section
  # for what was held back when it is judged not met.
  has_in "$t" '   → 走査: [実行したコマンド] = [結果]（docs の記載 k 件）' \
    "the template should carry the count line under an action" || ok=1
  has_in "$t" '未成立 — [実行したコマンド] = [結果]（docs の記載 k 件） / 解除条件: [条件の成立]' \
    "the template should carry the form of a condition that is not met" || ok=1

  # After the two tracks, before the checks.
  local spec held cons
  spec="$(line_of "$t" '### 投機的アイデア')"
  held="$(line_of "$t" "$HELD_BACK")"
  cons="$(line_of "$t" '### 整合性の確認')"
  if [ "$spec" -eq 0 ] || [ "$held" -le "$spec" ] || [ "$cons" -le "$held" ]; then
    echo "  FAIL: the section should come after the two tracks and before the checks (lines: $spec, $held, $cons)"
    ok=1
  fi

  # What goes there, and that an empty section is written, not dropped.
  has_in "$rest" "欄は省かない" || ok=1
  has_in "$rest" "該当が無ければ「なし」と書く" || ok=1
  has_in "$rest" "実地検証待ちの領域への上積みを避けて、抑止した候補" || ok=1
  has_in "$rest" "「理由のある棄却」として外した候補" || ok=1
  has_in "$rest" "先送り・保留のうち、見直すきっかけがまだ成立していない候補（「棄却」と書かず、「先送り」「保留」と書く。" \
    "an item that is put off is shown as put off, not as rejected" || ok=1
  has_in "$rest" "条件がまだ成立していない項目" || ok=1

  # The two rules that hold a candidate back send it to the section.
  has_in "$(section 'A. 発展的なアクション（codify-track）')" "抑止した候補は、Step 4 の「あえて提案しないもの」に載せる" || ok=1
  has_in "$(subtree 'Step 2.5: 既存規約との整合性チェック（必須）')" "Step 4 の「あえて提案しないもの」に、記録の場所を添えて載せる" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 2: the guard rests on records, and Step 1 and Step 2.5 name the same ones ---
test_guard_sources() {
  local test_name="guard: Step 1 and Step 2.5 name the same records, and the conversation is not one of them"
  local ok=0 s1 s25 row para
  s1="$(section 'Step 1: コンテキスト収集')"
  s25="$(subtree 'Step 2.5: 既存規約との整合性チェック（必須）')"

  has_in "$s1" "$RECORDS" "Step 1 should name the records" || ok=1
  has_in "$s25" "$RECORDS" "Step 2.5 should name the same records" || ok=1

  # The paragraph of Step 1 and the row of Step 2.5 do not rest on the conversation.
  para="$(printf '%s\n' "$s1" | grep -F '**再提案ガードの根拠ソース**' || true)"
  row="$(printf '%s\n' "$s25" | grep -F '| **理由のある棄却**' || true)"
  has_in "$para" "実在するものだけ" || ok=1
  has_in "$para" "会話履歴は根拠にしない" || ok=1
  has_in "$para" "選ばれなかっただけの項目は、棄却されていない" || ok=1
  if [ -z "$row" ]; then
    echo "  FAIL: Step 2.5 should keep the row for an item rejected with a reason"; ok=1
  fi
  hasnt_in "$row" "会話履歴" "the row should not name the conversation as a record" || ok=1

  # Before the verdict is written: the record is looked up, an item nobody
  # picked is not a rejection, and a new fact is compared in the unit of the
  # condition it is meant to overturn.
  has_in "$s25" "**記録の実在を確かめる**" || ok=1
  has_in "$s25" "引けなかった項目は、棄却済みではない" || ok=1
  has_in "$s25" "**選ばれなかった項目は、棄却ではない**" || ok=1
  has_in "$s25" "**「覆す新事実」は、元の条件と同じ単位で比べる**" || ok=1
  has_in "$s25" "元の基準値が 1 回の観測から作られているなら" || ok=1

  # The speculation track still names the same three files as the places it
  # never writes to (an issue is not written by this command at all).
  has_in "$(section 'B. 投機的アイデア（speculation-track）')" \
    '持続的記録（`docs/NEXT_STEPS.md` / `docs/PROJECT_SUMMARY.md § Design Decisions` / `docs/decisions/` / `docs/LEARNINGS.md`）' || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 2a: the summary of the decisions is not the record of them ---
# A line may be cut from the summary at any time, so a rejection can be on
# record without being listed there. What the search finds is tested in
# tests/test_decision_records.sh.
test_decision_originals() {
  local test_name="guard: a rejection that is not in the summary is looked for in the originals"
  local ok=0 s1 s25 other
  s1="$(section 'Step 1: コンテキスト収集')"
  s25="$(subtree 'Step 2.5: 既存規約との整合性チェック（必須）')"
  other="$(printf '%s\n' "$s1" | grep -F '他プロジェクトの `Design Decisions` は' || true)"

  has_in "$s1" '| `docs/decisions/` | 番号（`D12`）を付けた決定の原本' || ok=1
  has_in "$s1" "決めたこと・採らなかったことの要約。載っていない決定がある" || ok=1
  has_in "$s25" "**要約だけで「記録が無い」と判定しない**" || ok=1
  has_in "$s25" '原本は `docs/decisions/` にあり、手順 2 の検索（`--also docs`）に入っている' || ok=1
  has_in "$s25" '--also docs --also .claude/skills -- <keyword>' "the search covers docs/" || ok=1

  # A decision that was changed is not in force, and an alternative that was
  # dropped with a reason is a rejection.
  has_in "$s25" "**当たった原本は、ファイルの先頭から最後まで読む**" || ok=1
  has_in "$s25" "いまの決定ではない。D15 を読む" || ok=1
  has_in "$s25" "「比べた案」に、やめた理由と一緒に書かれた案も、理由のある棄却である" || ok=1

  # The originals of another project are not in the registry.
  has_in "$other" "ここに無いことを「決めていない」と読まない" || ok=1
  has_in "$other" '番号は、`<project-id> D12` と書く' || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 2b: a record is not enough for a rejection; the reason in it decides ---
# An item that was put off and one that was turned down with a reason used to
# share a row, so a one-time "not now" held as firmly as a decision.
test_deferral_is_not_rejection() {
  local test_name="guard: an item put off is not a rejection, and one rejected with a reason is still not proposed again"
  local ok=0 s1 s25 rejected deferred para a
  s1="$(section 'Step 1: コンテキスト収集')"
  s25="$(subtree 'Step 2.5: 既存規約との整合性チェック（必須）')"
  a="$(section 'A. 発展的なアクション（codify-track）')"
  rejected="$(printf '%s\n' "$s25" | grep -F '| **理由のある棄却**' || true)"
  deferred="$(printf '%s\n' "$s25" | grep -F '| **先送り・保留・理由の無い見送り**' || true)"

  # Rejected with a reason: as before.
  has_in "$rejected" "採らない理由が書かれている） | 再提案しない。" || ok=1
  has_in "$rejected" "覆す新事実がある場合のみ、元の棄却理由に言及した上で提示" || ok=1
  hasnt_in "$rejected" "先送り" "the row for a rejection should not take in what was put off" || ok=1

  # Put off: never called rejected, held back while its condition is open, and
  # free to come back once the condition has occurred or when none was written.
  has_in "$deferred" "| 棄却とは書かない。" || ok=1
  has_in "$deferred" "見直すきっかけが書かれていて、まだ成立していなければ" || ok=1
  has_in "$deferred" "きっかけ（解除条件）を添えて載せる" || ok=1
  has_in "$deferred" "きっかけが成立したか、書かれていなければ、提案に載せてよい" || ok=1
  hasnt_in "$deferred" "再提案しない" "an item put off should not be barred like a rejection" || ok=1
  hasnt_in "$(cat "$CMD")" "棄却・先送り済み" "the two should not be named as one verdict anywhere" || ok=1

  # How the two are told apart.
  has_in "$s25" "**採らない理由を、記録の中で読む**: 「実施しない」「見送り」という語があるだけでは、棄却にしない。" || ok=1
  has_in "$s25" '`docs/NEXT_STEPS.md` の `## Deferred` の項目と、見直すきっかけを書いた記録（「〜したら再評価」）は、先送りである' || ok=1
  has_in "$s25" "**見送りの回数や古さで、棄却に上げない**" || ok=1
  has_in "$s25" "ユーザーが理由を添えて決め、それが記録されたときである（書くのは \`/kaizen-update-docs\`）" || ok=1
  para="$(printf '%s\n' "$s1" | grep -F '**再提案ガードの根拠ソース**' || true)"
  has_in "$para" "採らない理由の無い記録は、先送り・保留として扱う" "Step 1 should say it as Step 2.5 does" || ok=1

  # A closed issue gives its reason in the body or the comments.
  has_in "$s1" '`gh issue view <番号> --json body,comments`' || ok=1
  has_in "$s1" "どちらにも書かれていなければ、理由の無い見送りである" || ok=1

  # What keeps the same items from filling every run.
  has_in "$s25" "今セッションの作業と結びつかない項目を、きっかけが書かれていないことだけを理由に載せない" || ok=1
  has_in "$s25" "きっかけが「未定」と書かれた項目は、書かれていない項目と同じに扱う。" || ok=1
  has_in "$s25" "また見送るなら、見直すきっかけか採らない理由を \`/kaizen-update-docs\` で記録するよう書き添える" || ok=1
  has_in "$a" "今セッションと結びつく理由を必ず添える" "the selection rule the guard relies on" || ok=1
  has_in "$a" "に当たった項目（記録の場所は問わない）のうち" \
    "the selection rule should let in an item put off in any of the records" || ok=1
  has_in "$a" "見直すきっかけが書かれていない項目は、「新たに関連」に当たるかで決める。" || ok=1
  has_in "$(template)" '   → 前回の見送り: [記録のファイル § 節 / issue 番号]（見直すきっかけ: [成立した / 書かれていない — また見送るなら' || ok=1

  # A decision of another project does not travel without its reason and scope.
  has_in "$s1" "書かれた範囲の外へ広げず、理由の無い判断は根拠に引かない。" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 3: issues are an optional source, and "could not read" is not "none" ---
test_issue_source() {
  local test_name="issues: an optional source, skipped with a note, never read as zero"
  local ok=0 s1 row nolimit
  s1="$(section 'Step 1: コンテキスト収集')"

  row="$(printf '%s\n' "$s1" | grep -F '| 課題トラッカーの issue' || true)"
  has_in "$row" "| 任意 |" "the issue row should be optional" || ok=1
  has_in "$s1" "gh issue list --state open" || ok=1
  has_in "$s1" "その旨を 1 行で注記して先へ進む" || ok=1
  has_in "$s1" "読めなかったことを「issue は 0 件」と読まない" || ok=1
  has_in "$s1" '**一覧の件数が `--limit` の値（付けなければ 30）と同じなら、切れている**' "a list as long as its limit is a cut list" || ok=1
  # Not reporting a total is not enough: a list that was cut is asked again.
  has_in "$s1" '件数は、同じコマンドに `--json number --jq length` を足して数える' || ok=1
  has_in "$s1" "件数が上限より少なくなるまで引き直す。" || ok=1
  has_in "$s1" "切れた一覧のまま「候補に関わるものは無い」と判断しない（open も、閉じた issue も）。" || ok=1
  # Every example that lists issues has a limit of its own (the default is 30).
  nolimit="$(grep -F 'gh issue list' "$CMD" | grep -vF -- '--limit' | grep -vF '| 課題トラッカーの issue' || true)"
  if [ -n "$nolimit" ]; then
    echo "  FAIL: an issue list without --limit: $nolimit"
    ok=1
  fi
  has_in "$(cat "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.md")" "is asked again with a higher one" || ok=1
  has_in "$(cat "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.ja.md")" "上限を上げて引き直す" || ok=1
  has_in "$s1" "同じ内容を新しい提案として作り直さず" || ok=1
  record_result "$test_name" "$ok"
}

# --- Test 3b: closed issues come with the reason they were closed, in one call ---
# Filtering by the reason answered zero without an error when the value was
# misspelled, and reading the reason one issue at a time was skipped. The call
# lists every closed issue with its reason instead. gh is replaced by a script
# that prints what it was given: what is checked is how the shell puts the
# query together, and that nothing is searched without a repository name.
test_closed_issues() {
  local test_name="closed issues: one call lists the reasons, the query is put together as written, and no name means no search"
  local ok=0 s1 cmd out row
  setup_test_env "$test_name"
  s1="$(section 'Step 1: コンテキスト収集')"

  cmd="$(printf '%s\n' "$s1" | awk '/^  R=\$\(gh repo view/ { inside = 1 } inside && /^  ```/ { inside = 0 } inside { print }')"
  if [ -z "$cmd" ]; then
    echo "  FAIL: the call for closed issues is not in Step 1"; ok=1
  fi
  has_in "$cmd" '\(.number) \(.state_reason) \(.title)' "each row should carry the reason" || ok=1
  has_in "$cmd" 'total=\(.total_count) rows=\(.items|length) incomplete=\(.incomplete_results)' || ok=1
  hasnt_in "$cmd" "reason:" "the call should not filter by the reason" || ok=1
  hasnt_in "$(cat "$CMD")" "gh issue list --state closed" "the older search should be gone" || ok=1

  mkdir -p "$TEST_HOME/fake"
  cat > "$TEST_HOME/fake/gh" <<'EOF'
#!/bin/bash
if [ "$1" = repo ]; then
  [ -z "${NO_REPO:-}" ] || exit 1
  echo "owner/name"
  exit 0
fi
for arg in "$@"; do printf '[%s]\n' "$arg"; done
EOF
  chmod +x "$TEST_HOME/fake/gh"
  cmd="${cmd//<語>/a \$HOME word}"
  out="$(PATH="$TEST_HOME/fake:$PATH" bash -c "$cmd")"
  has_in "$out" '[q=repo:owner/name is:issue is:closed a $HOME word]' "the query is one argument, and the word is not expanded" || ok=1
  has_in "$out" '[per_page=100]' || ok=1
  has_in "$out" '[GET]' "fields without a method would make it a POST" || ok=1
  out="$(NO_REPO=1 PATH="$TEST_HOME/fake:$PATH" bash -c "$cmd" || true)"
  is "$out" "" "no repository name, no search" || ok=1

  has_in "$s1" "語は 1 つずつ渡す" "two words in one search are an AND" || ok=1
  # A closed issue is a rejection only when it was closed as not planned.
  row="$(printf '%s\n' "$s1" | grep -F '| `not_planned` |' || true)"
  has_in "$row" "棄却の記録になりうるのは、これだけである" || ok=1
  row="$(printf '%s\n' "$s1" | grep -F '| `completed` |' || true)"
  has_in "$row" "実施済みであり、棄却ではない" || ok=1
  row="$(printf '%s\n' "$s1" | grep -F '| `duplicate` |' || true)"
  has_in "$row" "重複先の issue で読む" || ok=1
  has_in "$s1" '理由で絞り込む検索（`reason:`）に代えない' || ok=1
  # A list that was cut, and a search that did not run, are not "none".
  has_in "$s1" '**`rows=` が `total=` より少なければ、切れている**（1 回に出るのは 100 件まで）' || ok=1
  has_in "$s1" '`total=` の行が出なければ、検索できていない（0 件ではない）' || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: what a proposal may state ---
test_proposal_wording() {
  local test_name="wording: no cost or risk stated as fact, past status looked up, counts carry their command"
  local ok=0 a
  a="$(section 'A. 発展的なアクション（codify-track）')"

  has_in "$a" "**提案文の規律**" || ok=1
  has_in "$a" "コスト・リスクの断定を書かない" || ok=1
  has_in "$a" "「未検証」と明示する" || ok=1
  has_in "$a" "裏取りを提案の前提にはしない" || ok=1
  has_in "$a" "**「現状 X していない」を利点に挙げない**" || ok=1
  has_in "$a" "引いていなければ「未確認」と添える" || ok=1
  has_in "$a" '`<実行したコマンド> = <結果>`' || ok=1
  has_in "$a" "機が熟したと書くときも、未成立と書くときも" || ok=1
  has_in "$a" "数えずに書いた「未成立」が、最も誤りやすい" || ok=1
  has_in "$a" "同じ日に数えていれば、そのコマンドと結果の引用でよい" || ok=1

  # The lookup is the one search of the project (tests/test_search_knowledge.sh
  # keeps a grep recipe out of this command).
  has_in "$a" "Step 2.5 の検索" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 5: a run without a conversation says what it took as the work ---
test_no_conversation() {
  local test_name="no conversation: the work is taken from commits, NEXT_STEPS or issues, named, and the selection rule holds"
  local ok=0 s1 s2 a row commits next issues
  s1="$(section 'Step 1: コンテキスト収集')"
  s2="$(section 'Step 2: 作業内容の深い理解')"
  a="$(section 'A. 発展的なアクション（codify-track）')"

  row="$(printf '%s\n' "$s1" | grep -F '| **当該セッションの会話履歴**' || true)"
  has_in "$row" "Step 2 の「会話履歴が無い回」" "the required source should say what stands in for it" || ok=1
  has_in "$s2" "**会話履歴が無い回**" || ok=1

  # The order: what was changed last, then what is planned.
  commits="$(line_of "$s2" '1. **まだコミットしていない変更と、直近のコミット**')"
  next="$(line_of "$s2" '2. **`docs/NEXT_STEPS.md` の `## Open items`**')"
  issues="$(line_of "$s2" '3. **open の issue**')"
  if [ "$commits" -eq 0 ] || [ "$next" -le "$commits" ] || [ "$issues" -le "$next" ]; then
    echo "  FAIL: the sources should be in the order commits, NEXT_STEPS, issues (lines: $commits, $next, $issues)"
    ok=1
  fi

  has_in "$s2" "**何から決めたかを、出力の「今回の作業」に書く**" || ok=1
  has_in "$(template)" "**今回の作業**: [作業内容の要約]（会話履歴なし — [何から決めたか:" || ok=1

  # The rule that keeps the same items from filling every run is not loosened.
  has_in "$s2" "選定ルール（Step 3.1 A）は緩めない" || ok=1
  has_in "$s2" "issue に載っていることは、選ぶ理由にならない" || ok=1
  has_in "$a" "（会話履歴が無い回は、Step 2 で決めた「今回の作業」）" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 6: one condition for reading another project in full ---
test_other_projects() {
  local test_name="other projects: the list is read every run, a summary on one condition that is written once"
  local ok=0 s1 row n
  s1="$(section 'Step 1: コンテキスト収集')"

  row="$(printf '%s\n' "$s1" | grep -F '| `knowledge/projects/INDEX.md` |' || true)"
  has_in "$row" "毎回読む" || ok=1
  row="$(printf '%s\n' "$s1" | grep -F '| `knowledge/projects/details/*.md` |' || true)"
  has_in "$row" "下の「他プロジェクト参照の手順」" "the table should point at the condition, not state one" || ok=1
  hasnt_in "$row" "任意" || ok=1

  n="$(grep -cF -- '他プロジェクトに触れるとき' "$CMD" || true)"
  is "$n" "1" "the condition should be written once" || ok=1
  has_in "$(section 'A. 発展的なアクション（codify-track）')" \
    '`details/` を読む条件は、Step 1 の「他プロジェクト参照の手順」' || ok=1
  has_in "$s1" "候補に関係するプロジェクトのものだけを、最後まで読む" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 7: the output names what was not read ---
test_reading_range() {
  local test_name="reading range: the output names the sections and projects left unread, and has a place for the notes"
  local ok=0 t rest s25 formal range n
  t="$(template)"
  rest="$(after_template)"
  s25="$(subtree 'Step 2.5: 既存規約との整合性チェック（必須）')"

  formal="$(line_of "$t" '### 形式的な作業')"
  range="$(line_of "$t" '### 読んだ範囲')"
  if [ "$formal" -eq 0 ] || [ "$range" -le "$formal" ]; then
    echo "  FAIL: the reading range should be the last section of the output (lines: $formal, $range)"
    ok=1
  fi
  has_in "$t" '当たった節 [N] 件（`[R]` の件数）のうち [M] 件を最後まで読んだ / 読まなかった節: [ファイル § 節（理由） / なし]' || ok=1
  has_in "$t" "- 他プロジェクト: 最後まで読んだ: [ID / なし] / 一部だけ読んだ: [ID（理由） / なし] / 読まなかった: [ID（理由） / なし]" || ok=1
  has_in "$t" "- 注記: [読めなかった情報源、実行できなかった確認 / なし]" || ok=1
  has_in "$rest" "**「読んだ範囲」に書くこと**（欄は省かない。3 行とも、該当が無ければ「なし」と書く" || ok=1

  # What counts as read, and the line the search prints for it.
  has_in "$s25" '3. `[R]` に並んだ節を最後まで読み' || ok=1
  has_in "$s25" "ヒット行だけを見た節、\`head\`・\`grep\` を通した節は数えない" || ok=1
  has_in "$(cat "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh")" '[R] sections with a hit: ' \
    "the search should still print the line the command points at" || ok=1

  # Every step that leaves a note says where the note goes.
  n="$(grep -F '1 行で注記し' "$CMD" | grep -vcE 'Step 4 の「読んだ範囲」の注記|同じ場所' || true)"
  is "$n" "0" "a note without a place" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 7b: a search with too many hits is asked again, and not blindly ---
# Leaving most of 37 sections unread because there were 37 was within the
# wording. Narrower words alone are no cure: on a rule known to be written they
# took the list from 80 sections to 4 and lost every section that states it, so
# the headings of the first list are looked through before the words are changed.
test_too_many_hits() {
  local test_name="too many hits: searched again with narrower words, after the headings of the first list"
  local ok=0 s25 rest look change zero
  s25="$(subtree 'Step 2.5: 既存規約との整合性チェック（必須）')"
  rest="$(after_template)"

  has_in "$s25" "**件数が多くて読み切れないときは、候補に固有の語に替えて引き直す**" || ok=1
  has_in "$s25" "「件数が多い」だけでは、読まなかった理由にならない" || ok=1

  # The order is the point: headings first, then the words.
  look="$(line_of "$s25" '1. 替える前に、最初の一覧の見出しを最後まで見て、候補に触れる節を読む')"
  change="$(line_of "$s25" '2. 広い語（`[K]` のファイル数が多い語）だけを替え、ほかの語は残して検索し、当たった節を読む')"
  zero="$(line_of "$s25" '3. 引き直しが 0 件や数件でも、それだけで「既存規約なし」としない')"
  if [ "$look" -eq 0 ] || [ "$change" -le "$look" ] || [ "$zero" -le "$change" ]; then
    echo "  FAIL: the headings should come before the change of words, and the reading of the result last (lines: $look, $change, $zero)"
    ok=1
  fi

  # A list that was cut has headings nobody saw. The script still says so in
  # these words, and has the option that prints the rest.
  has_in "$s25" '`more section(s)` と出ていたら、`--max-sections` を上げて出し直す' || ok=1
  has_in "$(cat "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh")" 'more section(s) (narrow the keywords, or raise --max-sections)' || ok=1

  # Both searches are in the output.
  has_in "$rest" "語を替えて引き直した回は、元の検索と引き直しを 1 行ずつ書く" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 8: the guard covers every candidate of the first track, and only that one ---
test_guard_scope() {
  local test_name="guard: every candidate of the first track, no search for the second, and a rejection says what would overturn it"
  local ok=0 s25 row
  s25="$(subtree 'Step 2.5: 既存規約との整合性チェック（必須）')"

  has_in "$s25" "**発展的なアクション（codify-track、Step 3.1 A）の候補すべて**" || ok=1
  hasnt_in "$s25" "新規ルール / 規約 / 運用パターンを提案する候補が出た場合" "the narrower scope should be gone" || ok=1
  has_in "$s25" "検索を免除する（棄却の記録とも照合しない）" || ok=1
  has_in "$s25" "ユーザーが昇格させた時点で、必ず本チェックに乗せる" || ok=1

  row="$(printf '%s\n' "$s25" | grep -F '| **理由のある棄却**' || true)"
  has_in "$row" "解除条件は「覆す新事実（元の理由: <記録にある理由>）」" || ok=1
  has_in "$(template)" "解除条件: 覆す新事実（元の理由: [記録にある理由]）" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 9: commits that were not pushed ---
# The command reads one line of git. What that line looks like is reproduced
# here, with the command as it is written in the step.
test_unpushed_commits() {
  local test_name="unpushed commits: shown, never pushed, and git prints the line as the table says"
  local ok=0 s33 cmd w out
  setup_test_env "$test_name"
  s33="$(section '3.3 形式的チェック（最低限）')"

  has_in "$s33" "**案内だけで、push しない**" || ok=1
  has_in "$(template)" '- [ ] push: [ブランチ] に未 push のコミットが [N] 件' || ok=1
  has_in "$(template)" "両方とも無ければ「なし」" || ok=1

  cmd="$(printf '%s\n' "$s33" | grep -E '^git status ' || true)"
  is "$cmd" "git status --porcelain -b" "the step should have one command" || ok=1

  w="$TEST_HOME/work"
  git init -q --bare "$TEST_HOME/remote.git"
  git init -q "$w"
  git -C "$w" config user.name test
  git -C "$w" config user.email test@example.invalid
  git -C "$w" config commit.gpgsign false
  git -C "$w" checkout -q -b topic
  git -C "$w" commit -q --allow-empty -m one

  # no upstream: `## <branch>` alone
  out="$(cd "$w" && $cmd | head -n 1)"
  is "$out" "## topic" "no upstream" || ok=1
  has_in "$s33" '| `...` が無い（`## <ブランチ>` だけ、`## HEAD (no branch)`） | 追跡先が無い。' || ok=1

  # level with the upstream: none of the marks
  git -C "$w" remote add origin "$TEST_HOME/remote.git"
  git -C "$w" push -q -u origin topic 2>/dev/null
  out="$(cd "$w" && $cmd | head -n 1)"
  is "$out" "## topic...origin/topic" "level with the upstream" || ok=1

  # two commits ahead, and an uncommitted file from the second line on
  git -C "$w" commit -q --allow-empty -m two
  git -C "$w" commit -q --allow-empty -m three
  : > "$w/new.txt"
  out="$(cd "$w" && $cmd)"
  is "$out" "## topic...origin/topic [ahead 2]
?? new.txt" "two commits ahead" || ok=1
  has_in "$s33" '| `[ahead N]` がある | 未 push のコミットが N 件' || ok=1

  # the branch is gone from the remote
  git -C "$w" push -q origin :topic 2>/dev/null
  git -C "$w" fetch -q --prune origin
  out="$(cd "$w" && $cmd | head -n 1)"
  is "$out" "## topic...origin/topic [gone]" "the upstream is gone" || ok=1
  has_in "$s33" '| `[gone]` がある | 追跡先のブランチが、リモートから消えている。' || ok=1

  # a detached HEAD
  git -C "$w" checkout -q --detach
  out="$(cd "$w" && $cmd | head -n 1)"
  is "$out" "## HEAD (no branch)" "a detached HEAD" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run ---

echo "=== kaizen-suggest-next.md tests ==="
echo ""

test_held_back_section
test_guard_sources
test_decision_originals
test_deferral_is_not_rejection
test_issue_source
test_closed_issues
test_proposal_wording
test_no_conversation
test_other_projects
test_reading_range
test_too_many_hits
test_guard_scope
test_unpushed_commits

print_results
