#!/bin/bash
# Structural tests for the reflect-learning pipeline
# (skills/kaizen-reflect-learning/{SKILL.md,CRITERIA.md}, the reflector and the
# verifier agent definitions).
# Usage: bash tests/test_reflect_structure.sh
#
# The pipeline is prose, so nothing fails at runtime when its parts drift apart:
# a subagent that reads the main agent's flow still returns a verdict, and a
# verifier fed the reflector's summary still "verifies". These tests pin the
# information flow instead:
#   - the subagents read the criteria file and nothing else of the skill, except
#     the one section of the flow that the payload names as not followed (and
#     only from the preparation to Step 3, before the routing starts)
#   - the payload can be handed over as a file, and that file carries no verdict
#   - the verifier is given the main agent's fact payload verbatim
#   - criteria and flow each live in one file
#   - every section the three files point to in CRITERIA.md exists
#   - the criteria say what a record is for, and no file falls back to "a failure
#     is always recorded"
#   - routing (the four choices, the lane that is not written at once) stays in
#     the main flow, out of what the subagents read
#   - a defect of a distributed file goes to an issue of kaizen-cli, after a search
#     and an approval of its own; the commands for it are in one file, and are run here

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

DIST="$KAIZEN_CLI_DIR/framework/.claude"
SKILL_DIR="$DIST/skills/kaizen-reflect-learning"
SKILL_MD="$SKILL_DIR/SKILL.md"
CRITERIA_MD="$SKILL_DIR/CRITERIA.md"
DEFECT_MD="$SKILL_DIR/DEFECT_REPORT.md"
REFLECTOR="$DIST/agents/kaizen-learning-reflector.md"
VERIFIER="$DIST/agents/kaizen-learning-verifier.md"
KAIZEN_INIT="$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh"
CRITERIA_PATH=".claude/skills/kaizen-reflect-learning/CRITERIA.md"

# --- Helpers ---

# assert_file_lacks <file> <fixed string> [message]
assert_file_lacks() {
  local file="$1" pattern="$2"
  local msg="${3:-$(basename "$file") should not contain '$pattern'}"
  assert_one_line "$pattern" || return 1
  # A missing file must not read as "does not contain".
  if [ ! -f "$file" ]; then
    echo "  FAIL: file does not exist: $file"
    return 1
  fi
  if grep -qF -- "$pattern" "$file"; then
    echo "  FAIL: $msg"
    grep -nF -- "$pattern" "$file" | sed 's/^/    | /'
    return 1
  fi
}

# assert_has_heading <file> <heading line>
assert_has_heading() {
  local file="$1" heading="$2"
  assert_one_line "$heading" || return 1
  if ! grep -qxF -- "$heading" "$file"; then
    echo "  FAIL: $(basename "$file") should have the heading '$heading'"
    return 1
  fi
}

# assert_no_heading <file> <heading line>
assert_no_heading() {
  local file="$1" heading="$2"
  assert_one_line "$heading" || return 1
  if grep -qxF -- "$heading" "$file"; then
    echo "  FAIL: $(basename "$file") should not have the heading '$heading'"
    return 1
  fi
}

# Headings of CRITERIA.md that the flow and the agents point to by name.
criteria_headings() {
  cat <<'EOF'
## 何を残すか
## 抽出カテゴリ（9カテゴリ）
## 手順から外れた箇所の読み方
## 昇格候補の扱い
## データ主張を含む知見の粒度分離
## ファイル反映のルール
## knowledge/ の検索方法
## 簡潔性の原則
EOF
}

# --- Test 1: layout ---

test_layout() {
  local test_name="reflect: a skill directory with the flow and the criteria, no command of the same name"
  setup_test_env "$test_name"
  local ok=0

  assert_file_exists "$SKILL_MD" || ok=1
  assert_file_exists "$CRITERIA_MD" || ok=1
  # A command and a skill of the same name would both register /kaizen-reflect-learning.
  assert_file_not_exists "$DIST/commands/kaizen-reflect-learning.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: the subagents read CRITERIA.md only ---

test_agents_read_criteria_only() {
  local test_name="reflect: reflector and verifier read CRITERIA.md, not the main flow"
  setup_test_env "$test_name"
  local ok=0 agent paths

  for agent in "$REFLECTOR" "$VERIFIER"; do
    assert_file_contains "$agent" "$CRITERIA_PATH" \
      "$(basename "$agent") should name the criteria file" || ok=1
    assert_file_lacks "$agent" ".claude/commands/kaizen-reflect-learning" || ok=1
    assert_file_lacks "$agent" "コマンドファイル" || ok=1
    assert_file_contains "$agent" '`SKILL.md` は読まない' \
      "$(basename "$agent") should say that the main flow is not read" || ok=1
    assert_file_contains "$agent" "CRITERIA.md を読めない場合は判定しない" \
      "$(basename "$agent") should stop when the criteria cannot be read" || ok=1

    # The only file of the skill directory that an agent names by path is CRITERIA.md.
    paths="$(grep -oE 'skills/kaizen-reflect-learning/[A-Za-z0-9_.-]+' "$agent" | sort -u)"
    if [ "$paths" != "skills/kaizen-reflect-learning/CRITERIA.md" ]; then
      echo "  FAIL: $(basename "$agent") should point into the skill directory at CRITERIA.md only, got:"
      echo "$paths" | sed 's/^/    | /'
      ok=1
    fi
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: the reflector works from the payload and does not relay it ---

test_reflector_payload() {
  local test_name="reflect: reflector scans the fact payload and returns no summary of it"
  setup_test_env "$test_name"
  local ok=0

  assert_file_lacks "$REFLECTOR" "会話履歴のスキャン" || ok=1
  assert_file_contains "$REFLECTOR" "### 2. 事実ペイロードのスキャン" || ok=1
  assert_file_contains "$REFLECTOR" "ペイロード欠落の検知" || ok=1
  assert_file_contains "$REFLECTOR" "ペイロードの欠落項目:" \
    "the hand-over should have a slot for missing payload items" || ok=1
  # The old return format carried a "facts" section that the main agent relayed.
  assert_file_lacks "$REFLECTOR" "### 事実情報" || ok=1
  assert_file_lacks "$REFLECTOR" "kaizen-learning-verifier入力用" || ok=1
  assert_file_contains "$REFLECTOR" "ペイロードの再要約は返さない" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: the verifier's input is the payload verbatim ---

test_verifier_input() {
  local test_name="reflect: verifier input is the main agent's payload verbatim"
  setup_test_env "$test_name"
  local ok=0

  assert_file_contains "$VERIFIER" "**事実ペイロードの原文**" || ok=1
  assert_file_contains "$VERIFIER" "reflector による再要約ではない" || ok=1
  assert_file_lacks "$VERIFIER" "reflectorが収集したもの" || ok=1
  assert_file_lacks "$VERIFIER" "から抽出）" \
    "the verifier should read the criteria itself, not receive an excerpt" || ok=1

  # The flow must hand over the same thing the verifier expects.
  assert_file_contains "$SKILL_MD" "事実ペイロードの**原文**" || ok=1
  assert_file_contains "$SKILL_MD" "spawn 後に判明した事実" || ok=1
  assert_file_contains "$VERIFIER" "spawn 後に判明した事実" || ok=1
  # ... and must not go back to relaying the reflector's wording.
  assert_file_lacks "$SKILL_MD" "「事実情報」セクション" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: criteria and flow each live in one file ---

test_criteria_flow_split() {
  local test_name="reflect: criteria live in CRITERIA.md, the flow in SKILL.md"
  setup_test_env "$test_name"
  local ok=0 heading f

  while IFS= read -r heading; do
    assert_has_heading "$CRITERIA_MD" "$heading" || ok=1
    assert_no_heading "$SKILL_MD" "$heading" || ok=1
  done < <(criteria_headings)

  # Main-only material: reading it would pull the verifier toward the main
  # agent's routing instead of an independent verdict.
  assert_file_lacks "$CRITERIA_MD" "代替先推奨マトリクス" || ok=1
  assert_file_lacks "$CRITERIA_MD" "### Step" || ok=1
  assert_file_lacks "$CRITERIA_MD" "kaizen-knowledge-commit.sh" || ok=1
  assert_file_contains "$SKILL_MD" "#### 代替先推奨マトリクス" || ok=1
  assert_file_contains "$SKILL_MD" "### Step 9:" || ok=1

  # The payload spec is the contract between the three files.
  assert_file_contains "$SKILL_MD" "#### 必須ペイロード（7項目）" || ok=1
  assert_file_contains "$REFLECTOR" "必須7項目" || ok=1
  assert_file_contains "$VERIFIER" "必須7項目" || ok=1
  for f in "$SKILL_MD" "$REFLECTOR" "$VERIFIER"; do
    assert_file_lacks "$f" "5項目" "$(basename "$f") still counts five payload items" || ok=1
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: every section reference into CRITERIA.md resolves ---

test_section_references() {
  local test_name="reflect: section references into CRITERIA.md resolve"
  setup_test_env "$test_name"
  local ok=0 out rc=0 n resolved

  if ! command -v python3 >/dev/null 2>&1; then
    echo "  (skipped: python3 not available)"
    record_result "$test_name" 0
    teardown_test_env
    return
  fi

  # An empty knowledge directory: these files must not depend on the developer's own.
  mkdir -p "$TEST_HOME/empty-knowledge"
  out=$(python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" \
    --project "$KAIZEN_CLI_DIR/framework" --knowledge "$TEST_HOME/empty-knowledge" \
    .claude/skills/kaizen-reflect-learning/SKILL.md \
    .claude/skills/kaizen-reflect-learning/CRITERIA.md \
    .claude/agents/kaizen-learning-reflector.md \
    .claude/agents/kaizen-learning-verifier.md 2>&1) || rc=$?

  if [ "$rc" -ne 0 ]; then
    echo "  FAIL: kaizen-check-refs.py exit code should be 0, got $rc"
    echo "$out" | sed 's/^/    | /'
    ok=1
  fi
  assert_output_contains "$out" "scanned 4 file(s)" "all four files should be scanned" || ok=1
  assert_output_contains "$out" "MISS 0" || ok=1

  # "No broken reference" must not be reached by extracting nothing.
  n="$(grep -oF -- "\`$CRITERIA_PATH § " "$REFLECTOR" "$VERIFIER" "$SKILL_MD" | wc -l | tr -d ' ')"
  if [ "$n" -lt 8 ]; then
    echo "  FAIL: expected at least 8 section references into CRITERIA.md, found $n"
    ok=1
  fi
  resolved="$(echo "$out" | sed -n 's/.*references OK \([0-9][0-9]*\) .*/\1/p' | tail -1)"
  if [ -z "$resolved" ] || [ "$resolved" -lt "$n" ]; then
    echo "  FAIL: $n references into CRITERIA.md are written, but only '${resolved:-none}' were resolved"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: a project linked before the move is repaired by sync-links ---

test_migration_from_command() {
  local test_name="reflect: sync-links replaces the old command link with the skill directory"
  setup_test_env "$test_name"
  local ok=0 out rc=0
  local project="$TEST_HOME/project"

  # A project initialized when reflect-learning was a command.
  mkdir -p "$project/.claude/commands"
  ln -s "$DIST/commands/kaizen-reflect-learning.md" \
    "$project/.claude/commands/kaizen-reflect-learning.md"

  out=$(bash "$KAIZEN_INIT" check-links "$project" 2>&1) || rc=$?
  if [ "$rc" -ne 1 ]; then
    echo "  FAIL: check-links should report drift (exit 1), got $rc"
    ok=1
  fi
  assert_output_contains "$out" "dangling: commands/kaizen-reflect-learning.md" || ok=1
  assert_output_contains "$out" "missing: skills/kaizen-reflect-learning" || ok=1

  rc=0
  out=$(bash "$KAIZEN_INIT" sync-links "$project" 2>&1) || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "  FAIL: sync-links should succeed, got $rc"
    echo "$out" | sed 's/^/    | /'
    ok=1
  fi
  assert_output_contains "$out" "removed: commands/kaizen-reflect-learning.md" || ok=1
  assert_output_contains "$out" "linked: skills/kaizen-reflect-learning" || ok=1

  if [ -e "$project/.claude/commands/kaizen-reflect-learning.md" ] || \
     [ -L "$project/.claude/commands/kaizen-reflect-learning.md" ]; then
    echo "  FAIL: the old command link should be gone"
    ok=1
  fi
  # The path the agents read must resolve from inside the project.
  assert_file_contains "$project/$CRITERIA_PATH" "## 何を残すか" \
    "CRITERIA.md should be readable through the project link" || ok=1
  assert_file_exists "$project/.claude/skills/kaizen-reflect-learning/SKILL.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: the criteria state a purpose, not a rule keyed on failure ---

test_purpose_criteria() {
  local test_name="reflect: the criteria say what a record is for, in all three files"
  setup_test_env "$test_name"
  local ok=0 f hits

  assert_file_contains "$CRITERIA_MD" "これが書いてあれば、次は時間を失わない・誤らない" || ok=1
  assert_file_contains "$CRITERIA_MD" "それだけでは採用の理由にしない" || ok=1
  # What the old condition 3 guarded stays: written already, and it still went wrong.
  assert_file_contains "$CRITERIA_MD" "「記載済みだから不要」で終えない" || ok=1
  assert_file_contains "$VERIFIER" "「既存ゆえ記録不要」の差し戻し" || ok=1
  # The categories are a lookup table. "Check all of them" is the fixed rule again.
  assert_file_contains "$CRITERIA_MD" "全カテゴリを埋めるチェックリストではない" || ok=1
  assert_file_lacks "$CRITERIA_MD" "漏れなく確認" || ok=1
  assert_file_lacks "$REFLECTOR" "漏れなくスキャン" || ok=1

  for f in "$REFLECTOR" "$VERIFIER"; do
    assert_file_contains "$f" "\`$CRITERIA_PATH § 何を残すか\`" \
      "$(basename "$f") should point at the purpose section" || ok=1
  done
  # The reflector accounts for every failure and correction, without having to adopt it.
  assert_file_contains "$REFLECTOR" "通過か不通過のどちらかに必ず置く" || ok=1
  assert_file_contains "$REFLECTOR" "残す理由:" || ok=1
  assert_file_contains "$REFLECTOR" "確度:" || ok=1
  assert_file_lacks "$REFLECTOR" "通過条件:" || ok=1
  # The reflector's reason is reasoning: it does not go to the verifier.
  assert_file_contains "$SKILL_MD" "通過とした理由（「残す理由」「確度」）" || ok=1

  # No distributed file or public doc still describes the fixed rule.
  hits="$(grep -rnE '条件 ?3|無条件採用|無条件で採用されます|禁止フィルタ|unconditionally captured|auto-approved|[Gg]eneralization ([Tt]est|[Cc]riteria)|一般化条件' \
    "$KAIZEN_CLI_DIR/framework" "$KAIZEN_CLI_DIR"/docs/*.md \
    "$KAIZEN_CLI_DIR/README.md" "$KAIZEN_CLI_DIR/README.ja.md" 2>/dev/null || true)"
  if [ -n "$hits" ]; then
    echo "  FAIL: the fixed rule is still described in:"
    echo "$hits" | sed 's/^/    | /'
    ok=1
  fi
  hits="$(grep -rnF '一般化テスト' "$KAIZEN_CLI_DIR/framework" "$KAIZEN_CLI_DIR"/docs/*.md || true)"
  if [ -n "$hits" ]; then
    echo "  FAIL: the old section name is still used in:"
    echo "$hits" | sed 's/^/    | /'
    ok=1
  fi

  # The audit promotes by the same criteria: having failed is no reason in itself.
  local auditor="$DIST/agents/kaizen-learning-auditor.md"
  assert_file_lacks "$auditor" "失敗・リトライに基づく知見" || ok=1
  assert_file_contains "$auditor" "それだけでは候補にしない" || ok=1
  assert_file_contains "$auditor" "\`$CRITERIA_PATH § 何を残すか\`" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: four choices; the lane that is not written at once ---

test_deliberate_lane() {
  local test_name="reflect: four choices, and the deliberate lane goes to NEXT_STEPS through update-docs"
  setup_test_env "$test_name"
  local ok=0 f lane

  assert_file_contains "$SKILL_MD" "④ 要熟考" || ok=1
  assert_file_contains "$SKILL_MD" "の4択で提示する" || ok=1
  assert_file_lacks "$SKILL_MD" "の3択で提示する" || ok=1
  assert_file_contains "$SKILL_MD" "| **要熟考** ＝" "the routing table should have the lane" || ok=1
  assert_file_contains "$SKILL_MD" "| **判定一致（通過）／反映先だけが食い違う**" || ok=1
  assert_file_contains "$SKILL_MD" "**verifier が持ち帰った新しい事実**" || ok=1

  # Where the lane leads, and who writes there.
  lane="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$SKILL_MD" '要熟考の行き先' 2>/dev/null)" || {
    echo "  FAIL: SKILL.md should have the section '要熟考の行き先'"
    lane=""
    ok=1
  }
  assert_output_contains "$lane" 'docs/NEXT_STEPS.md' || ok=1
  assert_output_contains "$lane" '/kaizen-update-docs' || ok=1
  assert_output_contains "$lane" '書き込まない' "reflect itself must not write the project's NEXT_STEPS" || ok=1
  assert_output_contains "$lane" '迷ったら要熟考に倒す' || ok=1
  assert_file_contains "$SKILL_MD" "| 要熟考 | 起票文を示し、\`/kaizen-update-docs\` を案内する" || ok=1
  # update-docs is the writer of NEXT_STEPS: it must know this source.
  assert_file_contains "$DIST/skills/kaizen-update-docs/SKILL.md" "要熟考" \
    "kaizen-update-docs should pick up what reflect set aside" || ok=1

  # Routing is the main agent's. A subagent that reads it judges toward it.
  for f in "$CRITERIA_MD" "$REFLECTOR" "$VERIFIER"; do
    assert_file_lacks "$f" "要熟考" || ok=1
    assert_file_lacks "$f" "NEXT_STEPS" || ok=1
  done
  # The verifier supplies the signal the lane is keyed on, in its own words.
  assert_file_contains "$VERIFIER" "記述の追加では止まらない" || ok=1
  assert_file_contains "$VERIFIER" "反映先の候補:" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10: causal claims, counts, and size ---

test_claims_and_size() {
  local test_name="reflect: causal claims and counts are separated; size is no reason to drop or defer"
  setup_test_env "$test_name"
  local ok=0 fix

  assert_has_heading "$CRITERIA_MD" "### 因果の主張にも同じ分離が要る" || ok=1
  assert_has_heading "$CRITERIA_MD" "### 回数・時間・件数は数え直す" || ok=1
  assert_file_contains "$CRITERIA_MD" "1 つだけを変えた再現を 1 回" || ok=1
  assert_file_contains "$SKILL_MD" "**因果の主張と数も、同じ節に従う**" || ok=1
  assert_file_contains "$SKILL_MD" "**未検証の主張への対応**" || ok=1
  assert_file_contains "$SKILL_MD" "棄却の経緯ごと Step 5 で報告する" || ok=1
  assert_file_contains "$REFLECTOR" "未検証の派生主張・因果:" || ok=1
  assert_file_contains "$VERIFIER" "### 未検証の主張（因果・数）" || ok=1
  assert_file_contains "$VERIFIER" "未検証の主張: N件" || ok=1

  # Size: compress wording, keep content, never defer.
  assert_file_lacks "$CRITERIA_MD" "ファイルサイズ管理（800行以内）を遵守" || ok=1
  assert_file_contains "$CRITERIA_MD" "| 圧縮してよい（表現） | 削ってはいけない（内容） |" || ok=1
  assert_file_contains "$CRITERIA_MD" "**サイズを反映先の決定理由にしない**" || ok=1
  assert_file_contains "$CRITERIA_MD" "**追記先の節の、既存の規約と衝突しないか確かめる**" || ok=1
  assert_file_contains "$REFLECTOR" "反映を保留する案は出さない" || ok=1
  assert_file_contains "$SKILL_MD" "**書き込む前に、追記先の節を通読する**" || ok=1
  assert_file_contains "$SKILL_MD" "**サイズを理由に、反映を保留しない・別テーマの節へ移さない**" || ok=1

  # Correcting a promoted claim: one search, the shortest needle, the origin, the heading.
  fix="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$SKILL_MD" '昇格済み知見の誤認発覚時の修正フロー' 2>/dev/null)" || {
    echo "  FAIL: SKILL.md should have the correction flow"
    fix=""
    ok=1
  }
  assert_output_contains "$fix" 'framework/bin/kaizen-search-knowledge.sh' || ok=1
  assert_output_not_contains "$fix" 'grep -rn' || ok=1
  assert_output_contains "$fix" '最短の語に切る' || ok=1
  assert_output_contains "$fix" 'log -S' || ok=1
  assert_output_contains "$fix" '見出し・症状・対策の主張も、同じ回に見直す' || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10b: where a reverse-lookup row goes, and what a directory without an INDEX gets ---

test_index_rows() {
  local test_name="reflect: an INDEX row goes to the directory of its file; a missing INDEX is created with a pointer row"
  setup_test_env "$test_name"
  local ok=0 sect lang tpl

  assert_file_contains "$SKILL_MD" "下の「逆引きの登録」に従って、同じディレクトリの \`INDEX.md\` に登録する（無ければ作る）" || ok=1
  sect="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$SKILL_MD" '逆引きの登録' 2>/dev/null)" || {
    echo "  FAIL: SKILL.md should have the section on INDEX rows"
    sect=""
    ok=1
  }
  assert_output_contains "$sect" "ほかのディレクトリのファイルを指す行を足さない" || ok=1
  assert_output_contains "$sect" "が同じ行が既にあれば、行を足さない" || ok=1
  assert_output_contains "$sect" "**1 列目は 1 文にする**" || ok=1
  assert_output_contains "$sect" "に案内行を置く" || ok=1
  assert_output_contains "$sect" "には、2 つの INDEX を両方渡す" || ok=1

  assert_output_contains "$sect" "Other Directories / ほかのディレクトリ" "the place of the pointer row is named" || ok=1
  assert_output_contains "$sect" "どの INDEX にも載っていなかった既存の節は、行を作らず" || ok=1
  assert_output_contains "$sect" "話題の語を 1 つ足す" "an existing pointer row is looked at as well" || ok=1

  # The audit adds sections too, and points here instead of repeating the rules.
  assert_file_contains "$DIST/commands/kaizen-audit-knowledge.md" \
    ".claude/skills/kaizen-reflect-learning/SKILL.md § 逆引きの登録" || ok=1

  # The template carries the same rules in both languages, and no line limit.
  for lang in en ja; do
    tpl="$KAIZEN_CLI_DIR/framework/templates/$lang/knowledge/meta/DOCUMENTATION_GUIDELINES.md"
    assert_file_contains "$tpl" "50KB" || ok=1
    assert_file_lacks "$tpl" "INDEX.md under 100 lines" || ok=1
    assert_file_lacks "$tpl" "INDEX.mdは100行以内" || ok=1
  done
  assert_has_heading "$KAIZEN_CLI_DIR/framework/templates/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "### Adding Rows" || ok=1
  assert_has_heading "$KAIZEN_CLI_DIR/framework/templates/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "### 行の足し方" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11: steps that were not followed, and candidates left by update-docs ---

test_offscript_and_candidates() {
  local test_name="reflect: the payload carries off-script steps and the candidates update-docs left"
  setup_test_env "$test_name"
  local ok=0 f prep kind
  local UPDATE_DOCS="$DIST/skills/kaizen-update-docs/SKILL.md"
  local INV='framework/bin/kaizen-learnings-inventory.sh'

  prep="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$SKILL_MD" '必須ペイロード（7項目）' 2>/dev/null)" || {
    echo "  FAIL: SKILL.md should have the payload spec"
    prep=""
    ok=1
  }

  # Item 6: the four kinds, each asked for by name (an item that is not asked for is not reported).
  assert_output_contains "$prep" '6. **呼び出したスキル・コマンドの手順から外れた箇所の全列挙**' || ok=1
  for kind in '**(a) 従わなかった項目**' '**(b) 自主的に足した確認**' '**(c) 書き換えた箇所**' '**(d) 回避した箇所**'; do
    assert_output_contains "$prep" "$kind" || ok=1
  done
  assert_output_contains "$prep" '(a)〜(d) のそれぞれに「なし」か件を書く' || ok=1
  for kind in '| 従わなかった項目 |' '| 自主的に足した確認 |' '| 書き換えた箇所 |' '| 回避した箇所 |'; do
    assert_file_contains "$CRITERIA_MD" "$kind" || ok=1
  done
  assert_output_contains "$prep" "\`$CRITERIA_PATH § 手順から外れた箇所の読み方\`" || ok=1

  # Item 7: read by the script, pasted whole, and "not checked" is not "none".
  assert_output_contains "$prep" '7. **未消化の昇格候補マーカー**' || ok=1
  assert_output_contains "$prep" "$INV" || ok=1
  assert_output_contains "$prep" '**全件、そのまま**' || ok=1
  assert_output_contains "$prep" '「未確認」と書く（「なし」と書かない）' || ok=1
  assert_output_contains "$prep" 'エントリの本文も貼る' || ok=1
  assert_file_lacks "$SKILL_MD" "grep -n '昇格候補'" "the candidates are read by the script, not by a grep recipe" || ok=1

  # Both items reach the verifier as written, and either one keeps the verifier on.
  assert_file_contains "$SKILL_MD" "項目 6（手順から外れた箇所）と項目 7（昇格候補）が原文に残っていることを確かめる" || ok=1
  assert_file_contains "$SKILL_MD" "項目 6〜7（手順から外れた箇所／昇格候補マーカー）がすべて「なし」" \
    "the verifier must not be skipped when item 6 or 7 has content" || ok=1
  assert_file_contains "$SKILL_MD" "（該当箇所と直し方は渡さない）" || ok=1

  # The agents: both read the two items, account for every open candidate, and open the procedure.
  for f in "$REFLECTOR" "$VERIFIER"; do
    assert_file_contains "$f" "⑥ 呼び出したスキル・コマンドの手順から外れた箇所" || ok=1
    assert_file_contains "$f" "⑦ 未消化の昇格候補マーカー" || ok=1
    assert_file_contains "$f" "\`$CRITERIA_PATH § 手順から外れた箇所の読み方\`" || ok=1
    assert_file_contains "$f" "\`$CRITERIA_PATH § 昇格候補の扱い\`" || ok=1
    assert_file_contains "$f" "### 手順から外れた箇所の読み（ペイロードの ⑥ に件があるときだけ）" || ok=1
    assert_file_contains "$f" "Read で開いて確かめる" || ok=1
  done
  assert_file_contains "$REFLECTOR" "**⑦ の \`[open]\` の候補も、1 件ずつ、通過か不通過のどちらかに必ず置く**" || ok=1
  assert_file_contains "$VERIFIER" "**⑦ の \`[open]\` の候補が、1 件ずつ一覧に置かれているか**" || ok=1
  assert_file_contains "$VERIFIER" "### 4. 手順から外れた箇所の再判定" || ok=1
  assert_file_contains "$VERIFIER" "手順の読みの食い違い: N件" || ok=1
  assert_file_contains "$CRITERIA_MD" "**判定を引き継がない**" || ok=1
  assert_file_contains "$CRITERIA_MD" "**「手順の不備」は、knowledge/ に書いても直らない**" || ok=1

  # Routing stays with the main flow: a procedure is not fixed through knowledge/,
  # and reflect does not rewrite the project's markers.
  assert_file_contains "$SKILL_MD" "| **手順から外れた箇所**（項目 6）: reflector / verifier の読みが「手順の不備」 | **knowledge/ に書かない**" || ok=1
  assert_file_contains "$SKILL_MD" "kaizen-cli のリポジトリへの報告、プロジェクト独自のスキル・コマンドなら修正案" || ok=1
  assert_file_contains "$SKILL_MD" "\`docs/LEARNINGS.md\` のマーカーは本スキルでは書き換えない" || ok=1
  assert_file_contains "$SKILL_MD" "- 昇格候補の結果:" "Step 8 should report what became of each candidate" || ok=1

  # update-docs: the writer of the markers. Same script, same labels, and an
  # inventory with an open candidate is not finished.
  assert_file_contains "$UPDATE_DOCS" "$INV" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**昇格候補の処理（棚卸しの完了条件）**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "\`[open]\` の候補が残っている間は、棚卸しを完了としない" || ok=1
  assert_file_contains "$UPDATE_DOCS" "このあと \`/kaizen-reflect-learning\` を実行する予定でも書く" || ok=1
  assert_file_contains "$UPDATE_DOCS" '`- **昇格候補**: <横断で残す理由を 1 行>`' || ok=1
  assert_file_contains "$UPDATE_DOCS" '`（先送り: <再検出条件>）`' || ok=1
  assert_file_contains "$UPDATE_DOCS" '- **棚卸し**: <record= の値> — ' || ok=1
  assert_file_contains "$UPDATE_DOCS" '`- **昇格先**: → knowledge/<path>.md § <節>`' || ok=1
  assert_file_contains "$UPDATE_DOCS" '`Promotion candidate`（先送りは `(deferred until: <condition>)`、棚卸しの記録は `Inventory`）' \
    "update-docs should name the English labels for an English LEARNINGS.md" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**書いたあとで、スクリプトをもう一度実行する**" || ok=1
  assert_file_contains "$UPDATE_DOCS" "**卒業の判定だけ**" "only the graduation check may be narrowed" || ok=1
  assert_file_contains "$UPDATE_DOCS" "### 昇格候補（\`candidate:\` の行が 1 件でもあれば、全件を表示）" || ok=1

  # The cross-project auditor reads the same labels and does not treat a candidate as covered.
  assert_file_contains "$DIST/agents/kaizen-learning-auditor.md" '`- **Promotion candidate**:` / `- **昇格候補**:`' || ok=1
  assert_file_contains "$DIST/agents/kaizen-learning-auditor.md" "カバー済みではないので除外しない" || ok=1
  # The auditor does not take the example in the entry format for an entry: the
  # mirror is a full copy, so the fenced example is in every file it reads.
  assert_file_contains "$DIST/agents/kaizen-learning-auditor.md" "コードフェンスの外にある \`### \` 見出しで区切られた個別エントリ" || ok=1
  assert_file_contains "$DIST/agents/kaizen-learning-auditor.md" "エントリも昇格候補の行（Step 1.5）も無いファイル（テンプレートのまま）はスキップ" || ok=1
  assert_output_not_contains "$(cat "$DIST/agents/kaizen-learning-auditor.md")" "5 行未満" \
    "a line count does not tell a template from a file with entries" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 12: the one exception to "the main flow is not read" ---

test_own_flow_exception() {
  local test_name="reflect: a step of the flow itself can be checked, one section at a time, and no routing is opened"
  setup_test_env "$test_name"
  local ok=0 f reading prep line heading body open=0 closed_hits=0 before_hits=0 in_range=0
  local X="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
  local ROUTING='要熟考|NEXT_STEPS|代替先|起票'

  # The rule is written once, in the section both agents are sent to.
  reading="$(bash "$X" "$CRITERIA_MD" '手順から外れた箇所の読み方' 2>/dev/null)" || ok=1
  assert_output_contains "$reading" '**指された手順が、reflect 自身のフロー（同じディレクトリの `SKILL.md`）のとき**' || ok=1
  assert_output_contains "$reading" 'kaizen-extract-section.sh" <ペイロードに書かれたパス>' || ok=1
  assert_output_contains "$reading" 'ファイル全体を Read・grep しない' || ok=1
  assert_output_contains "$reading" '`--subtree` は付けない' || ok=1
  # The script takes a title, not a heading line, and an agent cannot see where
  # in the flow a title stands: both were found by running an agent on the rule.
  assert_output_contains "$reading" '見出しは、行頭の `#` を外して渡す' || ok=1
  assert_output_contains "$reading" '位置を確かめずに開いてよい' || ok=1
  assert_output_contains "$reading" '開いてよいのは、事前準備〜Step 3 の節だけ' || ok=1
  assert_output_contains "$reading" '「開いていない（理由）」' || ok=1
  assert_file_contains "$CRITERIA_MD" '例外は 1 つだけ' || ok=1

  for f in "$REFLECTOR" "$VERIFIER"; do
    assert_file_contains "$f" 'ペイロードの ⑥ が `SKILL.md` の節を指しているときだけ' \
      "$(basename "$f") should name the exception where it says the flow is not read" || ok=1
    assert_file_contains "$f" '/ 開いていない（理由）]' \
      "$(basename "$f") should have a value for a step that was not opened" || ok=1
  done
  # A second, unconditional "do not open" would contradict the exception again.
  assert_file_lacks "$VERIFIER" '読む基準は CRITERIA.md だけ。`SKILL.md` は開かない' || ok=1

  # The main agent's side: what item 6 may name, and who reads what stays closed.
  prep="$(bash "$X" "$SKILL_MD" '必須ペイロード（7項目）' 2>/dev/null)" || ok=1
  assert_output_contains "$prep" '**外れた手順が、本ファイル（reflect 自身のフロー）のとき**' || ok=1
  assert_output_contains "$prep" '見出しの全文を書く（行頭の `#` は付けない' || ok=1
  assert_output_contains "$prep" '事前準備〜Step 3 の外の節（「このSkillの範囲」と、Step 4 から後ろのすべて。番号の無い節も含む）なら、見出しを書かず' || ok=1
  assert_file_contains "$SKILL_MD" '例外は、ペイロードの項目 6 だけ' \
    "the ban on naming SKILL.md in the prompt should allow item 6" || ok=1
  assert_file_contains "$SKILL_MD" '| **手順から外れた箇所**: 「開いていない」と返った' || ok=1
  assert_file_contains "$SKILL_MD" '「独立の確認なし」' || ok=1

  # Where the line is drawn: nothing that can be opened carries routing, and the
  # pattern does hit outside the range, on both sides of it (the section on the
  # scope of the skill comes before the preparation and names the routing table).
  while IFS= read -r line; do
    heading="$(printf '%s\n' "$line" | sed -E 's/^[0-9]+: #+ //')"
    case "$heading" in
      '事前準備'*) in_range=1 ;;
      'Step 4:'*) in_range=2 ;;
    esac
    body="$(bash "$X" "$SKILL_MD" "$heading" 2>/dev/null </dev/null)" || {
      echo "  FAIL: section cannot be extracted: $heading"
      ok=1
      continue
    }
    if [ "$in_range" -eq 1 ]; then
      open=$((open + 1))
      if grep -qE "$ROUTING" <<<"$body"; then
        echo "  FAIL: a section the subagents may open carries routing: $heading"
        printf '%s\n' "$body" | grep -nE "$ROUTING" | sed 's/^/    | /'
        ok=1
      fi
    elif grep -qE "$ROUTING" <<<"$body"; then
      closed_hits=$((closed_hits + 1))
      [ "$in_range" -eq 0 ] && before_hits=$((before_hits + 1))
    fi
  done < <(bash "$X" --list "$SKILL_MD")
  if [ "$open" -lt 6 ] || [ "$closed_hits" -lt 4 ] || [ "$before_hits" -lt 1 ]; then
    echo "  FAIL: expected 6+ open sections and 4+ closed ones with routing (1+ before the range), got $open, $closed_hits, $before_hits"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 13: the payload as a file ---

test_payload_file() {
  local test_name="reflect: the payload can be handed over as a file that holds the payload only"
  setup_test_env "$test_name"
  local ok=0 way snippet out path f

  way="$(bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$SKILL_MD" 'ペイロードの渡し方' 2>/dev/null)" || {
    echo "  FAIL: SKILL.md should have the section 'ペイロードの渡し方'"
    way=""
    ok=1
  }
  assert_output_contains "$way" 'Step 1 と Step 3 で**同じ原文**を渡す' || ok=1
  assert_output_contains "$way" '**ファイルに書いて、パスを渡す**' || ok=1
  assert_output_contains "$way" '**プロンプトに貼る**' || ok=1
  assert_output_contains "$way" '**ファイルに書くのは、ペイロードだけ**' || ok=1
  assert_output_contains "$way" '「spawn 後に判明した事実」は、同じファイルの末尾に追記する' || ok=1

  # The command in the section makes a private directory outside the project and
  # leaves the file itself to be created (the Write tool refuses an unread file).
  snippet="$(printf '%s\n' "$way" | sed -n '/^```bash$/,/^```$/p' | sed '1d;$d')"
  if [ -z "$snippet" ]; then
    echo "  FAIL: the section should show the command that makes the place"
    ok=1
  else
    mkdir -p "$TEST_HOME/tmp"
    out="$(TMPDIR="$TEST_HOME/tmp" bash -c "$snippet" 2>&1)" || ok=1
    path="${out#file=}"
    case "$path" in
      "$TEST_HOME/tmp/"*/payload.md) ;;
      *) echo "  FAIL: expected file=<TMPDIR>/…/payload.md, got: $out"; ok=1 ;;
    esac
    if [ ! -d "$(dirname "$path")" ] || [ -e "$path" ]; then
      echo "  FAIL: the directory should exist and the file should not: $path"
      ok=1
    fi
    # No directory, no path: a failed mktemp must not print "file=/payload.md".
    out="$(TMPDIR="$TEST_HOME/no-such-dir" bash -c "$snippet" 2>/dev/null)" || true
    if [ -n "$out" ]; then
      echo "  FAIL: nothing should be printed when the directory cannot be made, got: $out"
      ok=1
    fi
  fi

  for f in "$REFLECTOR" "$VERIFIER"; do
    assert_file_contains "$f" 'ファイルのパスで渡されたら、Read で最後まで読む' || ok=1
    assert_file_contains "$f" 'ペイロードを読めない場合は判定しない' || ok=1
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 14: a defect of a distributed file is reported to kaizen-cli ---

# defect_command <fixed string> — the code block of DEFECT_REPORT.md that contains the string
defect_command() {
  LC_ALL=C awk -v want="$1" '
    /^```bash$/ { inside = 1; block = ""; next }
    /^```$/ { if (inside && index(block, want)) { printf "%s", block; n++ } inside = 0; next }
    inside { block = block $0 "\n" }
    END { exit n != 1 }
  ' "$DEFECT_MD" || { echo "  FAIL: exactly one code block of DEFECT_REPORT.md should contain '$1'" >&2; return 1; }
}

test_defect_report_text() {
  local test_name="reflect: a defect of a distributed file becomes an issue of kaizen-cli, never an entry of the project's NEXT_STEPS"
  setup_test_env "$test_name"
  local ok=0 f lane step5 step8 row files order
  local X="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
  local ref='`.claude/skills/kaizen-reflect-learning/DEFECT_REPORT.md`'

  lane="$(bash "$X" "$SKILL_MD" '要熟考の行き先' 2>/dev/null)" || ok=1
  assert_output_contains "$lane" '| 読む条件 | 読むファイル |' || ok=1
  row="$(grep -F -- "| $ref" <<<"$lane")" || { echo "  FAIL: the lane should have a row for DEFECT_REPORT.md"; ok=1; }
  assert_output_contains "$row" 'いまのプロジェクトが kaizen-cli 自身ではない' || ok=1
  assert_output_contains "$row" '従わなかった件（「外れた側の誤り」）も含む' || ok=1
  assert_output_contains "$row" '`docs/NEXT_STEPS.md` には足さない' || ok=1
  # The earlier wording: an entry in the project's file that only says "report it".
  assert_file_lacks "$SKILL_MD" '起票文に「kaizen-cli のリポジトリへ報告する」と書く' || ok=1
  step5="$(bash "$X" "$SKILL_MD" 'Step 5: ユーザー確認（必須・スキップ不可）' 2>/dev/null)" || ok=1
  assert_output_contains "$step5" 'ほかの項目への承認は、報告を含まない' || ok=1
  assert_output_contains "$step5" '| 要熟考のうち、kaizen-cli への報告 |' || ok=1
  step8="$(bash "$X" "$SKILL_MD" 'Step 8: 変更内容報告' 2>/dev/null)" || ok=1
  assert_output_contains "$step8" 'kaizen-cli への報告の結果' || ok=1

  # Search, write, approve, create: in this order, and nothing leaves before the approval.
  order="$(grep -E '^### [0-9]\. ' "$DEFECT_MD" | tr '\n' ' ')"
  if [ "$order" != '### 1. 既に報告・判断されていないかを探す ### 2. 報告を書く ### 3. 承認を得る ### 4. 作る ' ]; then
    echo "  FAIL: the steps of DEFECT_REPORT.md are not in the expected order: $order"
    ok=1
  fi
  assert_file_contains "$DEFECT_MD" '3 の承認までは、外に何も送らない' || ok=1
  assert_file_contains "$DEFECT_MD" '本文の**全文**を見せ' || ok=1
  assert_file_contains "$DEFECT_MD" '提案への承認は、報告を含まない' || ok=1
  assert_file_contains "$DEFECT_MD" 'ユーザーに確認できないセッションでは、作らない' || ok=1
  assert_file_contains "$DEFECT_MD" '**使う側の情報は、既定では書かない**' || ok=1
  assert_file_contains "$DEFECT_MD" '同じ不備の、開いている issue | 新しく作らない' || ok=1
  assert_file_contains "$DEFECT_MD" '`total=` の行が出なければ、検索できていない（0 件ではない）' || ok=1
  assert_file_contains "$DEFECT_MD" '`docs/NEXT_STEPS.md` には足さない（残すように、ユーザーが頼んだときを除く）' || ok=1

  # One procedure: the others name the file, and do not write the command again.
  for f in "$DIST/skills/kaizen-update-docs/SKILL.md" "$DIST/commands/kaizen-audit-knowledge.md"; do
    assert_file_contains "$f" "$ref" "$(basename "$f") should name the procedure" || ok=1
  done
  assert_file_contains "$DIST/skills/kaizen-update-docs/SKILL.md" '**直す先が kaizen-cli の配布物の件は、足さない**' || ok=1
  assert_file_contains "$DIST/skills/kaizen-update-docs/SKILL.md" '直す先が kaizen-cli の配布物の残件は、`docs/NEXT_STEPS.md` に起票せず、kaizen-cli の issue にする' || ok=1
  files="$(grep -rlE 'gh issue (create|comment)' "$DIST" | sort)"
  if [ "$files" != "$DEFECT_MD" ]; then
    echo "  FAIL: only DEFECT_REPORT.md should create an issue or a comment, got:"
    printf '%s\n' "$files" | sed 's/^/    | /'
    ok=1
  fi
  # It is routing: what the subagents read does not name it.
  for f in "$CRITERIA_MD" "$REFLECTOR" "$VERIFIER"; do
    assert_file_lacks "$f" "DEFECT_REPORT" || ok=1
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_defect_report_commands() {
  local test_name="reflect: the commands of the report tell a search that did not run from no hit, and find what should not be written"
  setup_test_env "$test_name"
  local ok=0 cmd out rc dir p="$TEST_HOME/secret-proj" log="$TEST_HOME/gh.log"

  # Is this kaizen-cli itself?
  cmd="$(defect_command 'self=yes')" || ok=1
  mkdir -p "$p" "$TEST_HOME/bin" "$TEST_HOME/clone" "$TEST_HOME/tmp"
  out="$(cd "$p" && bash -c "$cmd")" || ok=1
  [ "$out" = "self=no" ] || { echo "  FAIL: another project should give self=no, got: $out"; ok=1; }
  out="$(cd "$KAIZEN_CLI_DIR" && bash -c "$cmd")" || ok=1
  [ "$out" = "self=yes" ] || { echo "  FAIL: this repository should give self=yes, got: $out"; ok=1; }

  # The search of the issues, with a gh that writes down what it was asked.
  cat > "$TEST_HOME/bin/gh" <<'EOF'
#!/bin/bash
printf '%s|%s\n' "$PWD" "$*" >> "$GH_LOG"
case "$1" in
  repo) [ "$GH_MODE" = no-repo ] && { echo "Could not resolve to a Repository" >&2; exit 1; }
        echo "owner/kaizen" ;;
  api)  [ "$GH_MODE" = no-search ] && { echo "HTTP 422" >&2; exit 1; }
        echo "total=0 rows=0 incomplete=false" ;;
esac
EOF
  chmod +x "$TEST_HOME/bin/gh"
  cmd="$(defect_command 'search/issues')" || ok=1
  cmd="${cmd//<語>/some-word}"
  search() {
    : > "$log"
    rc=0
    out="$(cd "$p" && PATH="$TEST_HOME/bin:$PATH" GH_LOG="$log" GH_MODE="$1" \
      KAIZEN_CLI_DIR="$TEST_HOME/clone" bash -c "$cmd" 2>/dev/null)" || rc=$?
  }
  search ok
  assert_output_contains "$out" "repo=owner/kaizen" || ok=1
  assert_output_contains "$out" "total=0 rows=0" || ok=1
  assert_file_contains "$log" "/clone|repo view" "the repository should be that of the kaizen-cli checkout, not of the project" || ok=1
  assert_file_contains "$log" "q=repo:owner/kaizen is:issue some-word" "closed issues should be searched as well" || ok=1
  search no-repo
  if [ "$rc" -eq 0 ] || [ -n "$out" ] || grep -qF 'api' "$log"; then
    echo "  FAIL: without a repository nothing should be searched or printed, got rc=$rc: $out"
    ok=1
  fi
  search no-search
  if [ "$rc" -eq 0 ]; then echo "  FAIL: a failed search should not exit 0"; ok=1; fi
  assert_output_not_contains "$out" "total=" "a failed search is not zero hits" || ok=1

  # The place for the text is outside the project.
  cmd="$(defect_command 'mktemp -d')" || ok=1
  out="$(cd "$p" && TMPDIR="$TEST_HOME/tmp" bash -c "$cmd")" || ok=1
  dir="${out#dir=}"
  case "$dir" in
    "$TEST_HOME/tmp/"*) [ -d "$dir" ] || { echo "  FAIL: not made: $dir"; ok=1; dir="$TEST_HOME/tmp"; } ;;
    *) echo "  FAIL: expected dir=<TMPDIR>/…, got: $out"; ok=1; dir="$TEST_HOME/tmp" ;;
  esac

  # What should not be written: the path and the name of the project, in the title too.
  cmd="$(defect_command 'basename "$PWD"')" || ok=1
  cmd="${cmd//<置き場>/$dir}"
  cmd="${cmd//<本文にある語>/control-word}"
  cmd="${cmd//<ほかに書かない名前>/Example Corp}"
  printf '%s\n' 'fix: Secret-Proj fails' > "$dir/title"
  printf '%s\n' 'a control-word' "at $TEST_HOME/x" 'for example corp' 'harmless' > "$dir/body.md"
  out="$(cd "$p" && HOME="$TEST_HOME" bash -c "$cmd")" || ok=1
  assert_output_contains "$out" "title:1:" "the title should be searched too" || ok=1
  assert_output_contains "$out" "body.md:1:" || ok=1
  assert_output_contains "$out" "body.md:2:" || ok=1
  assert_output_contains "$out" "body.md:3:" || ok=1
  assert_output_not_contains "$out" "harmless" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run ---

echo "=== reflect-learning structure tests ==="
test_layout
test_agents_read_criteria_only
test_reflector_payload
test_verifier_input
test_criteria_flow_split
test_section_references
test_migration_from_command
test_purpose_criteria
test_deliberate_lane
test_claims_and_size
test_index_rows
test_offscript_and_candidates
test_own_flow_exception
test_payload_file
test_defect_report_text
test_defect_report_commands

print_results
