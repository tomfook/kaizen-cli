#!/bin/bash
# Tests for the flow of /kaizen-audit-knowledge: what the main agent checks
# before it shows a report, where a proposal that is not carried out goes,
# and how the mechanical check reaches the auditor.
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

echo "=== /kaizen-audit-knowledge flow tests ==="
echo ""

test_check_result_is_passed_by_path
test_single_file_mode
test_items_waiting_for_the_audit
test_primary_source_check_before_the_report
test_untaken_proposals_are_tracked
test_launch_failure_rule
test_archived_tags_are_still_read

print_results
