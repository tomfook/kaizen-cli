#!/bin/bash
# Tests for the part of /kaizen-update-docs that hands the reading of docs/ to
# a subagent (kaizen-docs-scanner) when there is too much of it.
# Usage: bash tests/test_docs_scan.sh
#
# When the inventory says docs_scan=yes is measured here on both sides of the
# mark. The command that writes the change list is copied from CASES.md and run
# in a throwaway repository. The rest fixes what the two texts have to agree on.
# Whether the subagent finds a stale statement is not something a test here sees.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

BIN="$KAIZEN_CLI_DIR/framework/bin"
DIST="$KAIZEN_CLI_DIR/framework/.claude"
SKILL="$DIST/skills/kaizen-update-docs/SKILL.md"
CASES="$DIST/skills/kaizen-update-docs/CASES.md"
AGENT="$DIST/agents/kaizen-docs-scanner.md"
SCAN='docs/ の走査を任せる'

section() { bash "$BIN/kaizen-extract-section.sh" "$1" "$2"; }

# sized <file> <bytes> — one line of that many bytes, the newline included
sized() { { head -c "$(($2 - 1))" /dev/zero | tr '\0' 'x'; echo; } > "$1"; }

# assert_eq <actual> <expected> <what it says>
assert_eq() {
  [ "$1" = "$2" ] || { echo "  FAIL: $3 — expected '$2', got '$1'"; return 1; }
}

assert_file_lacks() {
  ! grep -qF -- "$2" "$1" || { echo "  FAIL: $3 — '$2' is in $(basename "$1")"; return 1; }
}

scan_line() { bash "$BIN/kaizen-docs-inventory.sh" --project "$1" 2>&1 | grep '^docs_scan=' || true; }

test_scan_mark() {
  local test_name="inventory: docs_scan= adds up the files besides the three the main agent reads, and says yes only over the mark"
  setup_test_env "$test_name"
  local ok=0 p="$TEST_HOME/proj"
  local rest='directly under docs/ besides PROJECT_SUMMARY.md, LEARNINGS.md and NEXT_STEPS.md'
  mkdir -p "$p/docs/sub"

  # The three core files and a subdirectory do not count, however large they are.
  sized "$p/docs/PROJECT_SUMMARY.md" 70000
  sized "$p/docs/LEARNINGS.md" 70000
  sized "$p/docs/NEXT_STEPS.md" 70000
  sized "$p/docs/sub/BIG.md" 70000
  assert_output_contains "$(scan_line "$p")" "docs_scan=no; 0 file(s), 0 byte(s) $rest (61440 or less)" || ok=1

  # The sum decides, not the size of one file: neither of the two is over the mark.
  sized "$p/docs/A.md" 30720
  sized "$p/docs/B.md" 30720
  assert_output_contains "$(scan_line "$p")" "docs_scan=no; 2 file(s), 61440 byte(s) $rest (61440 or less)" || ok=1
  sized "$p/docs/B.md" 30721
  assert_output_contains "$(scan_line "$p")" "docs_scan=yes; 2 file(s), 61441 byte(s) $rest (over 61440)" || ok=1

  # Without docs/ there is nothing to decide, and no line.
  rm -r "$p/docs"
  if [ -n "$(scan_line "$p")" ]; then
    echo "  FAIL: docs_scan= is printed for a project without docs/"; ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_change_list_command() {
  local test_name="CASES.md: the command for the change list leaves out docs/ and CLAUDE.md, also in a subdirectory of the repository"
  setup_test_env "$test_name"
  local ok=0 repo="$TEST_HOME/repo" base cmd out list="$TEST_HOME/list.txt" p rc
  cmd="$(section "$CASES" "$SCAN" | awk '$0 == "```bash" { inside = 1; next } $0 == "```" { inside = 0 } inside')"
  assert_output_contains "$cmd" "git diff <起点>" || ok=1

  for p in "$repo" "$repo/sub"; do
    rm -rf "$repo"
    mkdir -p "$p/docs"
    git -C "$TEST_HOME" init -q "$repo"
    git -C "$repo" config user.email t@example.com
    git -C "$repo" config user.name t
    echo one > "$p/code.sh"; echo one > "$p/docs/x.md"; echo one > "$p/CLAUDE.md"
    git -C "$repo" add .
    git -C "$repo" commit -qm "first"
    base="$(git -C "$repo" rev-parse HEAD)"
    echo COMMITTED_LINE >> "$p/code.sh"
    git -C "$repo" commit -qam "feat: second"
    echo OPEN_LINE >> "$p/code.sh"
    echo DOCS_LINE >> "$p/docs/x.md"
    echo CLAUDE_LINE >> "$p/CLAUDE.md"
    echo NEW_LINE > "$p/new.txt"

    rc=0
    (cd "$p" && bash -c "$(printf '%s' "$cmd" | sed "s|<起点>|$base|g; s|<一時ファイル>|$list|")") || rc=$?
    assert_eq "$rc" 0 "the command should succeed in $p" || ok=1
    out="$(cat "$list")"
    assert_output_contains "$out" "feat: second" || ok=1
    assert_output_not_contains "$out" "first" "the starting commit itself is not part of the change" || ok=1
    assert_output_contains "$out" "+COMMITTED_LINE" || ok=1
    assert_output_contains "$out" "+OPEN_LINE" || ok=1
    assert_output_contains "$out" "?? new.txt" "an untracked file shows by name" || ok=1
    assert_output_not_contains "$out" "NEW_LINE" "and only by name, as the text says" || ok=1
    assert_output_not_contains "$out" "DOCS_LINE" || ok=1
    assert_output_not_contains "$out" "CLAUDE_LINE" || ok=1
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_scan_flow() {
  local test_name="update-docs: the scan starts from the measurement, is waited for, and falls back to reading"
  setup_test_env "$test_name"
  local ok=0 step1 step3 cases
  step1="$(section "$SKILL" 'Step 1: 現状把握')"
  step3="$(section "$SKILL" 'Step 3: 更新提案を一括表示')"
  cases="$(section "$CASES" "$SCAN")"

  assert_file_contains "$SKILL" '| `docs_scan=yes` である（計測の直後、`docs/` を読む前に読む） | `.claude/skills/kaizen-update-docs/CASES.md § docs/ の走査を任せる` |' || ok=1
  assert_output_contains "$step1" '| `docs_scan=` | ' || ok=1
  assert_output_contains "$step1" '`docs/PROJECT_SUMMARY.md`・`docs/LEARNINGS.md`・`docs/NEXT_STEPS.md` だけを自分で読み' || ok=1
  assert_output_contains "$step1" "**結果を受け取って確かめるまで、Step 3 の提案を出さない**" || ok=1
  assert_output_contains "$step1" "任せられない回は、残りも自分で読む" || ok=1
  assert_output_contains "$step1" "走査に任せたファイルは本文がメインの文脈に無いので、この条件ではなく" \
    "the condition for a second run does not ask for a text the main agent never had" || ok=1
  assert_output_contains "$step3" "うち走査に任せたのは K ファイル" "the evidence counts them apart" || ok=1
  assert_output_contains "$step3" "- **docs/ の走査**: " || ok=1

  assert_output_contains "$cases" "「不確か」の指摘も確かめる" || ok=1
  assert_output_contains "$cases" "指された節と、根拠のファイルを、自分で開く" "a finding is not taken over unchecked" || ok=1
  assert_output_contains "$cases" "該当する節を抽出して読む" "a section is read before it is edited" || ok=1
  assert_output_contains "$cases" "渡した一覧にあって返却に無いファイルは、自分で全文を読む" || ok=1
  assert_output_contains "$cases" "**任せられない回**" || ok=1
  assert_output_contains "$cases" "残りのファイルも、自分で全文を読む" || ok=1
  assert_output_contains "$cases" "**同じセッションの 2 回目**" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_scan_contract() {
  local test_name="kaizen-docs-scanner: the five inputs agree with CASES.md, and the definition neither edits nor routes"
  setup_test_env "$test_name"
  local ok=0 cases input tools word n_cases n_agent
  cases="$(section "$CASES" "$SCAN")"
  input="$(section "$AGENT" '入力')"
  n_cases="$(printf '%s\n' "$cases" | grep -cE '^[0-9]+\. ')"
  n_agent="$(printf '%s\n' "$input" | grep -cE '^[0-9]+\. ')"
  assert_eq "$n_cases" 5 "CASES.md lists five items" || ok=1
  assert_eq "$n_agent" 5 "the definition lists five items" || ok=1
  for word in "プロジェクトの絶対パス" "読むファイルの一覧" "変わった振る舞いの箇条書き" "当たらないと"; do
    assert_output_contains "$cases" "$word" || ok=1
    assert_output_contains "$input" "$word" || ok=1
  done

  tools="$(grep '^tools:' "$AGENT")"
  assert_eq "$tools" "tools: Read, Grep, Bash" "it cannot edit" || ok=1
  # Found by a replay of an earlier state: without this line, an enumeration
  # that lacked what the change had added was read and not reported.
  assert_file_contains "$AGENT" "**列挙から抜けたもの**" || ok=1
  assert_file_contains "$AGENT" "語の検索を、読むことの代わりにしない" || ok=1
  assert_file_contains "$AGENT" "読み終えていない" || ok=1
  # A record of the past is left as it is, but a line that guides today's
  # reader stays a finding wherever it stands, and a doubt is not swallowed.
  assert_file_contains "$AGENT" "- **過去の記録が、あとの変更と合わないこと**: " || ok=1
  assert_file_contains "$AGENT" "日付つきの節の中でも、いまの仕様・手順・場所を案内している行は、指摘にする。どちらか決められなければ、「不確か」と書いて返す" || ok=1
  assert_output_contains "$cases" "| 過去の記録で、当時は正しかった（日付つきの経緯など。あとの節で変わった） | 据え置き、" || ok=1
  for word in "SKILL.md" "CASES.md" "NEXT_STEPS" "起票" "要熟考"; do
    assert_file_lacks "$AGENT" "$word" "a subagent that reads the routing judges toward it" || ok=1
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_scan_documented() {
  local test_name="docs: who reads docs/ is said in both languages"
  setup_test_env "$test_name"
  local ok=0 f
  for f in DESIGN_PRINCIPLES QUICKSTART; do
    assert_file_contains "$KAIZEN_CLI_DIR/docs/$f.md" '`kaizen-docs-scanner`' || ok=1
    assert_file_contains "$KAIZEN_CLI_DIR/docs/$f.ja.md" '`kaizen-docs-scanner`' || ok=1
  done
  record_result "$test_name" "$ok"
  teardown_test_env
}

echo "=== docs scan tests ==="
echo ""

test_scan_mark
test_change_list_command
test_scan_flow
test_scan_contract
test_scan_documented

print_results
