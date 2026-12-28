#!/bin/bash
# Tests for the flow of /kaizen-audit-knowledge: what the main agent checks
# before it shows a report, where a proposal that is not carried out goes,
# how the mechanical check reaches the auditor, where a new entry of the audit
# log goes, and how a correction reaches the project it is meant for.
# Usage: bash tests/test_audit_flow.sh
#
# What is fixed here is wording: the command is read by a model, and a rule
# that is dropped from it fails silently.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

AUDIT="$KAIZEN_CLI_DIR/framework/.claude/commands/kaizen-audit-knowledge.md"
K_AUDITOR="$KAIZEN_CLI_DIR/framework/.claude/agents/kaizen-knowledge-auditor.md"
L_AUDITOR="$KAIZEN_CLI_DIR/framework/.claude/agents/kaizen-learning-auditor.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
TEMPLATES="$KAIZEN_CLI_DIR/framework/templates"

# section <heading> — the body of one section of the command (fence-aware)
section() { bash "$EXTRACT" "$AUDIT" "$1"; }

# line_of <text> <fixed string> — the number of the first line that contains it
line_of() { printf '%s\n' "$1" | grep -nF -- "$2" | head -1 | cut -d: -f1; }

in_order() {
  local a b
  assert_one_line "$2" && assert_one_line "$3" || return 1
  a="$(line_of "$1" "$2")"
  b="$(line_of "$1" "$3")"
  if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; then return 0; fi
  echo "  FAIL: ${4:-'$2' should come before '$3'} (lines: '${a:-none}', '${b:-none}')"
  return 1
}

# --- Test 1: the check result reaches the auditor as a file, not as pasted text ---

test_check_result_is_passed_by_path() {
  local test_name="audit: the mechanical check is saved to a file and the auditor gets the path"
  echo "--- [$test_name] ---"
  local ok=0 s

  s="$(section 'Step 1.5: 機械チェックの実行')"
  assert_output_contains "$s" 'kaizen-check-knowledge.sh" > "$OUT"' "the output goes to a file" || ok=1
  assert_output_contains "$s" "貼り付けない" "the reason against pasting is stated" || ok=1
  s="$(section 'Step 2: kaizen-knowledge-auditor 呼び出し')"
  assert_output_contains "$s" "絶対パス" "the prompt carries the path" || ok=1
  assert_output_contains "$s" "ほかのレジストリの行は対象外" "the prompt says how the rows map to the target" || ok=1
  assert_output_not_contains "$s" "ブロックとして添付" "the prompt no longer pastes the block" || ok=1
  assert_file_contains "$K_AUDITOR" "ファイルのパスが書かれている場合は、最初にそのファイルを Read する" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 2: single-file mode ---

test_single_file_mode() {
  local test_name="audit: one file as the target starts the knowledge auditor alone"
  echo "--- [$test_name] ---"
  local ok=0 s

  s="$(cat "$AUDIT")"
  assert_output_contains "$s" "単一ファイル集中精査" "the mode is named in the usage" || ok=1
  s="$(section 'Step 2.5: kaizen-learning-auditor 呼び出し')"
  assert_output_contains "$s" "単一ファイル集中精査の回はスキップ" "the cross-project review is not started" || ok=1
  assert_file_contains "$K_AUDITOR" "**ファイル指定あり**" || ok=1
  # Approval and the log are not skipped in this mode.
  assert_output_contains "$(cat "$AUDIT")" "ユーザー承認（Step 4）と AUDIT_HISTORY への記録（Step 6）は、通常どおり行う" \
    "approval and the log stay" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 3: items that wait for an audit are picked up at the start ---

test_items_waiting_for_the_audit() {
  local test_name="audit: deferred items that name the audit are listed and sorted"
  echo "--- [$test_name] ---"
  local ok=0 s

  s="$(section 'Step 1.6: 監査を待っている項目の洗い出し')"
  assert_output_contains "$s" 'docs/NEXT_STEPS.md' "the source is named" || ok=1
  assert_output_contains "$s" "今回処理" "each item is sorted (handled)" || ok=1
  assert_output_contains "$s" "見送り（理由）" "each item is sorted (left, with the reason)" || ok=1
  assert_output_contains "$s" "該当なし" "an empty result is written out" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 4: claims are checked against the files before the report is shown ---

test_primary_source_check_before_the_report() {
  local test_name="audit: claims that decide a choice are checked before the report is shown"
  echo "--- [$test_name] ---"
  local ok=0 s

  s="$(section 'Step 3: 監査レポートの提示')"
  assert_output_contains "$s" "提示する前に" "the check comes before the presentation" || ok=1
  assert_output_contains "$s" "否定的な報告" "negative reports are checked" || ok=1
  assert_output_contains "$s" "どちらが本文でどちらがポインタか" "the direction of a merge is checked" || ok=1
  assert_output_contains "$s" "auditor の報告は誤り" "an overturned claim is shown as such" || ok=1
  in_order "$s" "提示する前に" '## 監査レポート' "the check is written before the report template" || ok=1
  assert_output_contains "$s" "全文を転載しない" "the report is a synthesis, not a copy" || ok=1
  assert_output_contains "$s" "### 監査を待っていた項目" "the Step 1.6 result has its place in the report" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 5: a proposal that is not carried out gets a place to be tracked ---

test_untaken_proposals_are_tracked() {
  local test_name="audit: what is not carried out is given a tracking place in the same turn"
  echo "--- [$test_name] ---"
  local ok=0 s lang

  s="$(section 'Step 6: AUDIT_HISTORY.md への記録')"
  assert_output_contains "$s" "そのターンで追跡先を決める" "the rule is stated" || ok=1
  assert_output_contains "$s" "メインが持ち越しを決めた提案" "not only what the auditor handed over" || ok=1
  assert_output_contains "$s" '（→ NEXT_STEPS: ' "the log entry carries the tracking place" || ok=1
  assert_output_contains "$s" '/kaizen-update-docs' "the filing goes through the command that owns the file" || ok=1
  assert_output_contains "$s" "本コマンドは \`docs/NEXT_STEPS.md\` に書き込まない" "the audit does not write the file itself" || ok=1
  assert_output_contains "$s" "3 回" "a candidate proposed again and again can be closed" || ok=1
  assert_output_contains "$s" "[却下確定]" "the closing tag is named" || ok=1
  # The count needs a trace: a candidate left for next time is written by name.
  assert_output_contains "$s" '`[再提示] 候補X`' "a candidate left for the next audit is recorded by name" || ok=1
  assert_file_contains "$TEMPLATES/ja/knowledge/meta/AUDIT_HISTORY.md" '`[再提示]`' || ok=1
  assert_file_contains "$TEMPLATES/en/knowledge/meta/AUDIT_HISTORY.md" '`[Re-present]`' || ok=1

  # The templates carry the same vocabulary, in both languages.
  assert_file_contains "$TEMPLATES/ja/knowledge/meta/AUDIT_HISTORY.md" '`[却下確定]`' || ok=1
  assert_file_contains "$TEMPLATES/ja/knowledge/meta/AUDIT_HISTORY.md" '（→ NEXT_STEPS: ' || ok=1
  assert_file_contains "$TEMPLATES/en/knowledge/meta/AUDIT_HISTORY.md" '`[Rejected]`' || ok=1
  assert_file_contains "$TEMPLATES/en/knowledge/meta/AUDIT_HISTORY.md" '(→ NEXT_STEPS: ' || ok=1
  # A candidate that was closed is not shown again.
  assert_output_contains "$(section 'Step 3: 監査レポートの提示')" "[却下確定]" "closed candidates are left out of the report" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 6: what to do when an auditor cannot be started ---

test_launch_failure_rule() {
  local test_name="audit: one retry on the same model, and a lowered model is written down"
  echo "--- [$test_name] ---"
  local ok=0 s lang

  s="$(cat "$AUDIT")"
  assert_output_contains "$s" "同じモデルでの再試行は 1 回まで" "the retry limit" || ok=1
  assert_output_contains "$s" "実行したモデルを書く" "the model is recorded" || ok=1
  assert_file_contains "$TEMPLATES/ja/knowledge/meta/AUDIT_HISTORY.md" '**実行モデル**' || ok=1
  assert_file_contains "$TEMPLATES/en/knowledge/meta/AUDIT_HISTORY.md" '**model**' || ok=1
  # The order of the two auditors is a decision that stays.
  assert_output_contains "$s" "順次実行（並列ではなく逐次）" "the auditors still run one after the other" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 7: a rejection that was rotated out of the ledger still counts ---

test_archived_tags_are_still_read() {
  local test_name="audit: tags in entries that were moved to meta/archive/ are still read, with the search that reaches them"
  echo "--- [$test_name] ---"
  local ok=0 s out d

  s="$(section 'Step 3: 監査レポートの提示')"
  assert_output_contains "$s" "過去のエントリは、切り出された分も含む" "the rule is stated" || ok=1
  assert_output_contains "$s" '`meta/archive/`' || ok=1
  assert_output_contains "$s" "kaizen-search-knowledge.sh\" '[却下確定]' '[Rejected]' '[再提示]' '[Re-present]'" "the four tags are searched, both languages" || ok=1
  assert_output_contains "$s" "kaizen-extract-section.sh" "the entry is read whole: the listed line is cut short" || ok=1

  # The claim behind the step: the search reaches a tag in an archive file.
  d="$(mktemp -d)"
  mkdir -p "$d/kn/meta/archive"
  printf '# L\n\n## Log\n\n### 2026-03-05 — knowledge/\n\n- **outcome**: [Adopted] A\n' > "$d/kn/meta/AUDIT_HISTORY.md"
  printf '# L (archive)\n\n## Log\n\n### 2026-01-10 — projects/learnings/\n\n- **outcome**: [Rejected] candidate B (reason) / [Re-present] candidate C\n' \
    > "$d/kn/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md"
  out="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" --knowledge "$d/kn" '[Rejected]' '[Re-present]' 2>&1)" || true
  assert_output_contains "$out" "  knowledge/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md" "the archive file is listed as a hit" || ok=1
  assert_output_contains "$out" "(§ 2026-01-10 — projects/learnings/)" "with the entry it stands in" || ok=1
  rm -rf "$d"

  record_result "$test_name" "$ok"
}

# --- Test 8: one place for a new entry, the same in every file that states it ---

# ledger_of <file> <date>... — a ledger over the rotation trigger, entries in the given order
ledger_of() {
  local f="$1" d pad
  shift
  pad="$(printf '%45000s' '' | tr ' ' x)"
  {
    printf '# L\n\n---\n\n## Log\n\n'
    for d in "$@"; do printf '### %s — knowledge/\n\n- **scope**: %s\n\n' "$d" "$pad"; done
    printf -- '---\n\n**Last updated**: 2026-12-15\n'
  } > "$f"
}

test_one_place_for_a_new_entry() {
  local test_name="audit: a new entry goes above the existing ones, and the five files say so in the same words"
  echo "--- [$test_name] ---"
  local ok=0 s f d out
  local ja='`## ログ`（`## Log`）の節の、既存のエントリより上に追記する（新しいものが上）'
  local ja_t="$TEMPLATES/ja/knowledge/meta/AUDIT_HISTORY.md" en_t="$TEMPLATES/en/knowledge/meta/AUDIT_HISTORY.md"

  for f in "$AUDIT" "$K_AUDITOR" "$L_AUDITOR" "$ja_t"; do
    assert_file_contains "$f" "$ja" || ok=1
  done
  assert_file_contains "$en_t" 'Add new entries in the `## Log` section, above the existing entries (newest first)' || ok=1
  # The old place is gone from all of them.
  for f in "$AUDIT" "$K_AUDITOR" "$L_AUDITOR" "$ja_t" "$en_t"; do
    s="$(cat "$f")"
    assert_output_not_contains "$s" "行の直前" "$(basename "$f") no longer names the last line as the place" || ok=1
    assert_output_not_contains "$s" "right before" "$(basename "$f") no longer names the last line as the place" || ok=1
  done
  # The comment in the log section does not say the opposite.
  assert_file_contains "$ja_t" '<!-- 新しいエントリは、このコメントのすぐ下に追加する（新しいものが上） -->' || ok=1
  assert_file_contains "$en_t" '<!-- Add new entries right below this comment (newest first) -->' || ok=1

  s="$(section 'Step 6: AUDIT_HISTORY.md への記録')"
  assert_output_contains "$s" "2 ブロックをひと続きで置く" "the two entries of one run stay together" || ok=1
  in_order "$s" '   - 上に `kaizen-knowledge-auditor` のログサマリーブロック' '   - その下に `kaizen-learning-auditor` のログサマリーブロック' \
    "knowledge first, learning second" || ok=1
  assert_output_contains "$s" "古い順に並んでいる台帳" "a ledger that grew the other way keeps its order" || ok=1
  assert_output_contains "$s" "下の例外も含めて、位置はこの手順で決まる" "the step wins over the other places that name the position" || ok=1

  # The claim behind that rule: one order can be rotated, whichever it is; a mixed one is refused.
  if command -v python3 >/dev/null 2>&1; then
    d="$(mktemp -d)"
    mkdir -p "$d/meta"
    ledger_of "$d/meta/newest.md" 2026-12-01 2026-11-01 2026-10-01
    ledger_of "$d/meta/oldest.md" 2026-10-01 2026-11-01 2026-12-01
    ledger_of "$d/meta/mixed.md" 2026-12-01 2026-10-01 2026-11-01
    for f in newest oldest; do
      out="$(python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-rotate-ledger.py" --file "$d/meta/$f.md" --to 2026-10-01 2>&1)" || true
      assert_output_contains "$out" "status=dry-run" "$f first can be rotated" || ok=1
    done
    out="$(python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-rotate-ledger.py" --file "$d/meta/mixed.md" --to 2026-11-01 2>&1)" || true
    assert_output_contains "$out" "status=dry-run" "the old entries of this mixed ledger are still one run" || ok=1
    out="$(python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-rotate-ledger.py" --file "$d/meta/mixed.md" --to 2026-10-01 2>&1)" || true
    assert_output_contains "$out" "status=refused" "a mixed ledger is refused" || ok=1
    rm -rf "$d"
  else
    echo "  note: python3 not found — the rotation was not run"
  fi

  record_result "$test_name" "$ok"
}

# --- Test 9: the number of review criteria ---

test_number_of_criteria() {
  local test_name="audit: the auditor's six criteria are the five of the guidelines and one more, and the docs say so"
  echo "--- [$test_name] ---"
  local ok=0 s n

  # What the guidelines hold, counted.
  s="$(bash "$EXTRACT" "$TEMPLATES/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" '精査の基準')"
  n="$(printf '%s\n' "$s" | grep -cE '^[0-9]+\. ' || true)"
  [ "$n" = 5 ] || { echo "  FAIL: the Japanese guidelines list $n criteria (the auditor says 5)"; ok=1; }
  s="$(bash "$EXTRACT" "$TEMPLATES/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" 'Review Criteria')"
  n="$(printf '%s\n' "$s" | grep -cE '^[0-9]+\. ' || true)"
  [ "$n" = 5 ] || { echo "  FAIL: the English guidelines list $n criteria (the auditor says 5)"; ok=1; }

  # What the auditor holds.
  s="$(bash "$EXTRACT" "$K_AUDITOR" '3. 各ファイルのスキャン')"
  n="$(printf '%s\n' "$s" | grep -cE '^[0-9]+\. ' || true)"
  [ "$n" = 6 ] || { echo "  FAIL: the auditor lists $n criteria (want 6)"; ok=1; }
  assert_output_contains "$s" "1〜5 は DOCUMENTATION_GUIDELINES.md の「精査の基準」（Review Criteria）の 5 項目、6 はこの定義で足す項目" \
    "the list says where each criterion comes from" || ok=1
  s="$(bash "$EXTRACT" "$K_AUDITOR" '1. DOCUMENTATION_GUIDELINES.md を読む')"
  assert_output_contains "$s" "5 項目" "the first step promises what the file holds" || ok=1
  assert_output_not_contains "$s" "6項目" "the first step no longer promises six" || ok=1

  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.md" \
    'six review criteria (five from `DOCUMENTATION_GUIDELINES.md`, and one of its own: content that is self-evident to an AI model)' || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.ja.md" \
    '6つの精査基準（`DOCUMENTATION_GUIDELINES.md` の 5 つと、エージェントの定義で足す 1 つ — AI モデルにとって自明な内容）' || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 10: the language of a ledger that is created ---

test_language_of_a_new_ledger() {
  local test_name="audit: the language of a new ledger is read from the guidelines, then from .lang, then English"
  echo "--- [$test_name] ---"
  local ok=0 s

  s="$(section 'Step 6: AUDIT_HISTORY.md への記録')"
  assert_output_not_contains "$s" "レジストリの言語に合わせる" "the rule that left two answers is gone" || ok=1
  assert_output_contains "$s" '`knowledge/meta/DOCUMENTATION_GUIDELINES.md` に「精査の基準」の見出しがあれば `ja`、「Review Criteria」の見出しがあれば `en`' \
    "the first test is a heading, not a judgement" || ok=1
  assert_output_contains "$s" 'どちらも無ければ `knowledge/.lang` の値、そのファイルも無ければ `en`' "the fallbacks are named" || ok=1
  assert_output_contains "$s" "既にある台帳の言語は変えない" "the rule is for a new ledger" || ok=1
  assert_output_contains "$s" "英語の台帳に書くとき" "the Japanese labels of the summary in an English ledger" || ok=1
  assert_output_contains "$s" '（英語の台帳では `- **outcome**: ...`）' "and the label of the result line" || ok=1
  assert_file_contains "$TEMPLATES/en/knowledge/meta/AUDIT_HISTORY.md" "with the labels shown here (the auditors write them in Japanese)" || ok=1
  # The two headings the rule reads are the ones the templates have.
  assert_file_contains "$TEMPLATES/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "### 精査の基準" || ok=1
  assert_file_contains "$TEMPLATES/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "### Review Criteria" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 11: a correction to the lesson of another project ---

test_correction_for_another_project() {
  local test_name="audit: a correction to another project's lesson is written in the ledger by project id, and that project's /kaizen-update-docs reads it"
  echo "--- [$test_name] ---"
  local ok=0 s d out
  local update="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs/SKILL.md"
  local line='- **訂正依頼**: → project `<project-id>` — 「<エントリの見出し>」: <直す内容>（根拠: <knowledge/ のファイルと節>）'

  # The writing side.
  s="$(section 'Step 6: AUDIT_HISTORY.md への記録')"
  assert_output_contains "$s" "$line" "the line has one form" || ok=1
  assert_output_contains "$s" "ミラー（\`knowledge/projects/learnings/\`）は直さない" "the mirror is not the place" || ok=1
  assert_output_contains "$s" '監査を実行したプロジェクトの `docs/NEXT_STEPS.md` も、追跡先にならない' "nor the project that ran the audit" || ok=1
  assert_output_contains "$s" "監査を実行したプロジェクト自身の教訓なら" "its own lesson takes the ordinary way" || ok=1
  assert_output_contains "$s" "同じ依頼が既にあるか" "an open request is not written twice" || ok=1
  assert_output_contains "$s" "**訂正依頼は採らない**" "a declined request is not written again" || ok=1
  assert_file_contains "$TEMPLATES/ja/knowledge/meta/AUDIT_HISTORY.md" "$line" || ok=1
  assert_file_contains "$TEMPLATES/en/knowledge/meta/AUDIT_HISTORY.md" \
    '- **correction request**: → project `<project-id>` — "<heading of the entry>": <what to correct> (basis: <file and section in knowledge/>)' || ok=1

  # The reading side.
  s="$(bash "$EXTRACT" "$update" 'Step 2: 作業履歴から更新候補を抽出')"
  assert_output_contains "$s" "**監査からの訂正依頼**" "the step exists" || ok=1
  assert_output_contains "$s" "kaizen-search-knowledge.sh\" --max-files 100 --max-lines 100 '→ project \`<project.id>\`'" "the search is written out, with its limits raised" || ok=1
  assert_output_contains "$s" "監査ログは書き換えない" "the ledger is not edited by the receiver" || ok=1
  assert_output_contains "$s" 'ヒットがあれば、`.claude/skills/kaizen-update-docs/CASES.md § 監査からの訂正依頼がある` を読み' "a hit sends the reader to what to do with it" || ok=1
  in_order "$s" "**卒業の照合方法**" "**監査からの訂正依頼**" || ok=1
  s="$(bash "$EXTRACT" "${update%/*}/CASES.md" '監査からの訂正依頼がある')"
  assert_output_contains "$s" '`- **訂正依頼は採らない**: <監査の日付> — <理由>`' "a refusal is kept in the entry" || ok=1
  assert_output_contains "$s" "| 済み。何もしない |" "a request that was handled is recognized" || ok=1
  s="$(bash "$EXTRACT" "$update" 'Step 3: 更新提案を一括表示')"
  assert_output_contains "$s" "- **監査からの訂正依頼**: " "the evidence has a line for it" || ok=1
  assert_output_contains "$s" '対象外（`knowledge/` か `docs/LEARNINGS.md` が無い）' "and a value for a project it does not apply to" || ok=1

  # The claim behind the search: it finds the id and not a longer one, in the
  # ledger and in meta/archive/, in both languages; the example does not count.
  d="$(mktemp -d)"
  mkdir -p "$d/kn/meta/archive" "$d/kn/projects/learnings"
  printf '# L\n\n## Log\n\n### 2026-12-15 — projects/learnings/\n\n%s\n%s\n\n### 2026-12-01 — projects/learnings/\n\n%s\n' \
    '- **訂正依頼**: → project `demo` — 「A (2026-01-01)」: 値を直す' \
    '- **訂正依頼**: → project `demo-two` — 「B」: 別のプロジェクト' \
    "$line" > "$d/kn/meta/AUDIT_HISTORY.md"
  printf '# L (archive)\n\n## Log\n\n### 2026-01-10 — projects/learnings/\n\n%s\n' \
    '- **correction request**: → project `demo` — "C": fix the value' > "$d/kn/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md"
  out="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" --knowledge "$d/kn" --max-files 100 --max-lines 100 '→ project `demo`' 2>&1)" || true
  assert_output_contains "$out" '[K] "→ project `demo`": 2 file(s)' "the ledger and the archive, and no distributed file" || ok=1
  assert_output_contains "$out" "(§ 2026-12-15 — projects/learnings/): - **訂正依頼**: → project \`demo\` — 「A (2026-01-01)」" || ok=1
  assert_output_contains "$out" "(§ 2026-01-10 — projects/learnings/): - **correction request**" || ok=1
  assert_output_not_contains "$out" "demo-two" "a longer id is not a hit" || ok=1
  assert_output_not_contains "$out" "2026-12-01" "the form with the placeholder is not a hit" || ok=1
  # The line is not a broken reference: the commit of the audit is not blocked by it.
  if command -v python3 >/dev/null 2>&1; then
    out="$(python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" --corpus "$d/kn" 2>&1)" || true
    assert_output_not_contains "$out" "MISS" "the reference check has nothing to say about it" || ok=1
  fi
  rm -rf "$d"

  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.md" "A correction to a lesson of another project" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.ja.md" "ほかのプロジェクトの教訓への訂正" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/QUICKSTART.md" "a correction to a lesson of another project" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/QUICKSTART.ja.md" "ほかのプロジェクトの教訓への訂正" || ok=1

  record_result "$test_name" "$ok"
}

echo "=== /kaizen-audit-knowledge flow tests ==="
echo ""

test_check_result_is_passed_by_path
test_single_file_mode
test_items_waiting_for_the_audit
test_primary_source_check_before_the_report
test_untaken_proposals_are_tracked
test_launch_failure_rule
test_archived_tags_are_still_read
test_one_place_for_a_new_entry
test_number_of_criteria
test_language_of_a_new_ledger
test_correction_for_another_project

print_results
