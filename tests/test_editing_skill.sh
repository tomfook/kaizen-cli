#!/bin/bash
# Tests for the structure of the kaizen-editing-knowledge skill: a skeleton
# that is read every time, supporting files that are read on a condition, and
# a file of reasons that is read on demand.
# Usage: bash tests/test_editing_skill.sh
#
# A supporting file is read only when SKILL.md says when: a file without a
# row in the table is never read, and a row that names a missing file sends
# the reader nowhere. Both fail silently.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

FW="$KAIZEN_CLI_DIR/framework/.claude"
SKILL_DIR="$FW/skills/kaizen-editing-knowledge"
SKILL="$SKILL_DIR/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"

# --- Test 1: every supporting file has a reading condition, and every row a file ---

test_table_and_files_agree() {
  local test_name="editing skill: each supporting file has a row in the table of SKILL.md, and each row a file"
  echo "--- [$test_name] ---"
  local ok=0 f name table n_rows=0 n_files=0

  table="$(grep -E '^\| \[[A-Z_]+\.md\]\([A-Z_]+\.md\) \|' "$SKILL" || true)"
  assert_file_contains "$SKILL" "| 分冊 | 読む条件（成立したら、作業の前に Read する） |" || ok=1

  for f in "$SKILL_DIR"/*.md; do
    name="$(basename "$f")"
    [ "$name" = "SKILL.md" ] && continue
    n_files=$((n_files + 1))
    assert_output_contains "$table" "| [$name]($name) |" \
      "$name has no row in the table of SKILL.md, so nobody is told when to read it" || ok=1
  done
  while IFS= read -r name; do
    [ -z "$name" ] && continue
    n_rows=$((n_rows + 1))
    assert_file_exists "$SKILL_DIR/$name" "the table names $name, and the skill has no such file" || ok=1
  done < <(sed -n 's/^| \[\([A-Z_]*\.md\)\](.*/\1/p' <<<"$table")
  if [ "$n_rows" -ne "$n_files" ] || [ "$n_files" -lt 4 ]; then
    echo "  FAIL: rows in the table: $n_rows, supporting files: $n_files (want the same number, at least 4)"
    ok=1
  fi

  # The table is judged at the start, and skipping it is named as forbidden.
  assert_file_contains "$SKILL" "作業の冒頭で、上の表を上から順に判定し" || ok=1
  assert_file_contains "$SKILL" "| 読む条件に当たるのに、分冊を読まずに作業する |" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 2: the skeleton stays small and says where new text goes ---

test_skeleton_stays_small() {
  local test_name="editing skill: the skeleton does not grow, and new text has a stated place"
  echo "--- [$test_name] ---"
  local ok=0 lines bytes

  lines=$(wc -l < "$SKILL" | tr -d ' ')
  bytes=$(wc -c < "$SKILL" | tr -d ' ')
  # 138 lines / 7,616 bytes before the split. The skeleton is loaded on every
  # activation. Bytes are the axis that counts: the lines of a checklist are long.
  if [ "$lines" -gt 150 ]; then
    echo "  FAIL: SKILL.md has $lines lines (limit 150): move the addition to a supporting file"
    ok=1
  fi
  if [ "$bytes" -gt 9500 ]; then
    echo "  FAIL: SKILL.md has $bytes bytes (limit 9500): move the addition to a supporting file"
    ok=1
  fi
  assert_file_contains "$SKILL" "**追記規約**" || ok=1
  assert_file_contains "$SKILL" "→ なぜ: RATIONALE.md §" || ok=1
  assert_file_contains "$SKILL_DIR/RATIONALE.md" "チェックの作業中は読まなくてよい" || ok=1

  record_result "$test_name" "$ok"
}

# --- Every edit starts the skill ---

test_invoked_every_time() {
  local test_name="editing skill: the description asks for a new invocation, also when it is already loaded"
  echo "--- [$test_name] ---"
  local ok=0 fm

  # The description is what decides whether the skill is invoked, so the words
  # have to be in the frontmatter, not only somewhere in the file.
  fm="$(awk 'NR > 1 && $0 == "---" { exit } NR > 1' "$SKILL")"
  assert_output_contains "$fm" "Must auto-activate whenever these directory paths are part of the operation," || ok=1
  assert_output_contains "$fm" "every time, even when it is already loaded in this session." || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 3: every pointer to a reason lands on a section ---

test_rationale_pointers_resolve() {
  local test_name="editing skill: every 'RATIONALE.md §n' points at a section that exists"
  echo "--- [$test_name] ---"
  local ok=0 n pointers=0

  while IFS= read -r n; do
    [ -z "$n" ] && continue
    pointers=$((pointers + 1))
    if ! grep -qE "^## §$n " "$SKILL_DIR/RATIONALE.md"; then
      echo "  FAIL: a pointer names RATIONALE.md §$n, and RATIONALE.md has no '## §$n ' heading"
      ok=1
    fi
  done < <(grep -ohE 'RATIONALE\.md §[0-9]+' "$SKILL_DIR"/*.md | sed 's/.*§//' | sort -un)
  [ "$pointers" -ge 3 ] || { echo "  FAIL: only $pointers pointer(s) to RATIONALE.md found (want at least 3)"; ok=1; }

  # ... and no section of reasons is left without a pointer.
  while IFS= read -r n; do
    [ -z "$n" ] && continue
    if ! grep -qE "RATIONALE\.md §$n([^0-9]|\$)" "$SKILL_DIR/SKILL.md" "$SKILL_DIR/DELETION_MOVE.md" \
         "$SKILL_DIR/FILE_OPERATIONS.md" "$SKILL_DIR/SKILL_DEVELOPMENT.md"; then
      echo "  FAIL: RATIONALE.md §$n is pointed at from nowhere"
      ok=1
    fi
  done < <(sed -n 's/^## §\([0-9][0-9]*\) .*/\1/p' "$SKILL_DIR/RATIONALE.md")

  record_result "$test_name" "$ok"
}

# --- Test 4: what moved out of the skeleton is still reachable from its callers ---

test_moved_sections_are_reachable() {
  local test_name="editing skill: the checks for delete / move / merge live in DELETION_MOVE.md and the callers point there"
  echo "--- [$test_name] ---"
  local ok=0 h

  for h in '参照確認（必須）' '転記確認（必須）' 'セクション移動時の追加チェック' 'セクション集約・圧縮時の追加チェック' \
           '移動後の検証（必須）' 'セクション分割・再分類時の追加チェック'; do
    if ! bash "$EXTRACT" "$SKILL_DIR/DELETION_MOVE.md" "$h" > /dev/null 2>&1; then
      echo "  FAIL: DELETION_MOVE.md has no section '$h'"
      ok=1
    fi
  done
  # The callers name the file the section is in now.
  assert_file_contains "$FW/skills/kaizen-reflect-learning/SKILL.md" \
    '`.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § セクション集約・圧縮時の追加チェック`' || ok=1
  assert_file_contains "$FW/skills/kaizen-committing-project/SKILL.md" \
    '`.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § セクション集約・圧縮時の追加チェック`' || ok=1
  assert_file_contains "$SKILL_DIR/FILE_OPERATIONS.md" \
    '`.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § 参照確認（必須）`' || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 5: reference searches use the scripts, not a recipe written on the spot ---

test_no_recursive_grep_recipe() {
  local test_name="editing skill: no 'grep -r' recipe in a code fence (it does not follow the per-skill symlinks)"
  echo "--- [$test_name] ---"
  local ok=0 f hits

  for f in "$SKILL_DIR"/*.md; do
    hits="$(awk '/^[ \t]*```/ { inf = !inf; next } inf && /grep -r/ { print FILENAME ":" FNR ": " $0 }' "$f")"
    if [ -n "$hits" ]; then
      echo "  FAIL: a recursive grep is given as a command:"
      printf '%s\n' "$hits" | sed 's/^/    /'
      ok=1
    fi
  done
  assert_file_contains "$SKILL_DIR/DELETION_MOVE.md" 'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh"' || ok=1
  assert_file_contains "$SKILL_DIR/DELETION_MOVE.md" 'kaizen-check-knowledge.sh" --links-only' || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 6: the checks the issue asked for are in the place that is read ---

test_new_checks_are_present() {
  local test_name="editing skill: the new checks are where they are read"
  echo "--- [$test_name] ---"
  local ok=0 s

  s="$(cat "$SKILL")"
  assert_output_contains "$s" '`knowledge/projects/` は派生物' "derived files are not edited by hand" || ok=1
  assert_output_contains "$s" "個人固有情報" "no personal information" || ok=1
  assert_output_contains "$s" "転記・要約する前に" "verify before copying a statement" || ok=1
  assert_output_contains "$s" "同種の指摘を 2 回受けたら" "two remarks of the same kind" || ok=1
  assert_output_contains "$s" "スキル間の重複" "duplicates across skills" || ok=1
  assert_output_contains "$s" "テンプレートは見出しと記入欄だけにする" "no second copy of the writing rules in a template" || ok=1
  assert_output_contains "$s" '`git diff` を読む' "a scripted rewrite is read back" || ok=1
  s="$(cat "$SKILL_DIR/FILE_OPERATIONS.md")"
  assert_output_contains "$s" "打ち直さずコピーする" "old_string is copied, not retyped" || ok=1
  assert_output_contains "$s" "2 回失敗したら" "read again after two failures" || ok=1
  s="$(cat "$SKILL_DIR/SKILL_DEVELOPMENT.md")"
  assert_output_contains "$s" "## 分冊構成パターン" || ok=1
  assert_output_contains "$s" "## サブエージェント分離パターン" || ok=1
  assert_output_contains "$s" "## 新規スキル作成後チェックリスト" || ok=1
  # The commit skill checks the cross references of files changed together.
  assert_file_contains "$FW/skills/kaizen-committing-project/SKILL.md" "複数のスキル・コマンドを協調して改修した" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 7: a split and a ledger rotation go through the scripts, and the steps name what the scripts print ---

test_split_and_rotation_steps() {
  local test_name="editing skill: split and rotation use the scripts; options and output names in the steps are those of the scripts"
  echo "--- [$test_name] ---"
  local ok=0 s opt word
  local split="$KAIZEN_CLI_DIR/framework/bin/kaizen-split-section.py"
  local rotate="$KAIZEN_CLI_DIR/framework/bin/kaizen-rotate-ledger.py"
  local refs="$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py"
  local audit="$FW/commands/kaizen-audit-knowledge.md"

  assert_file_contains "$SKILL" "監査ログの古いエントリを切り出す" "the reading condition of DELETION_MOVE.md covers the rotation" || ok=1

  s="$(bash "$EXTRACT" "$SKILL_DIR/DELETION_MOVE.md" '節を別ファイルへ移す（逐語移設）')" || { echo "  FAIL: no section for the verbatim move"; ok=1; }
  assert_output_contains "$s" 'python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-split-section.py"' || ok=1
  assert_output_contains "$s" "既定は dry-run" || ok=1
  assert_output_contains "$s" "--also knowledge/projects/learnings" "other projects' lessons are searched with the search script" || ok=1
  assert_output_contains "$s" "python3 が無い環境" "the manual steps are given" || ok=1
  for opt in --src --dst --title --heading --index --stub-section --apply; do
    assert_output_contains "$s" "$opt" "the steps name $opt" || ok=1
    assert_file_contains "$split" "'$opt'" "kaizen-split-section.py takes $opt" || ok=1
  done
  # The words the steps tell the reader to look for are printed by the script.
  for word in 'crossing=' 'unstubbed=' 'unmatched' 'verify=round trip ok' 'status=' 'refused=' 'error=' 'incomplete='; do
    assert_output_contains "$s" "$word" "the steps name $word" || ok=1
    assert_file_contains "$split" "$word" "kaizen-split-section.py prints $word" || ok=1
  done
  assert_output_contains "$s" "Resolved to a heading stub" || ok=1
  assert_file_contains "$refs" "Resolved to a heading stub" "kaizen-check-refs.py prints that block" || ok=1

  s="$(bash "$EXTRACT" "$SKILL_DIR/DELETION_MOVE.md" '監査ログの切り出し（ローテーション）')" || { echo "  FAIL: no section for the rotation"; ok=1; }
  assert_output_contains "$s" 'python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-rotate-ledger.py"' || ok=1
  assert_output_contains "$s" "python3 が無い環境" "the manual steps are given" || ok=1
  assert_output_contains "$s" "凍結" "an archive is frozen" || ok=1
  for opt in --file --to --trigger-bytes --apply; do
    assert_output_contains "$s" "$opt" "the steps name $opt" || ok=1
    assert_file_contains "$rotate" "'$opt'" "kaizen-rotate-ledger.py takes $opt" || ok=1
  done
  for word in 'trigger=not met' 'suggest=--to' 'origin=' 'refused' 'status=applied' 'verify=round trip ok (files read back)'; do
    assert_output_contains "$s" "$word" "the steps name $word" || ok=1
  done
  assert_file_contains "$rotate" "trigger=not met" || ok=1
  assert_file_contains "$rotate" "suggest=--to" || ok=1
  assert_file_contains "$rotate" "verify=round trip ok (files read back)" || ok=1

  # The audit command sends an approved split or rotation here, by section.
  s="$(bash "$EXTRACT" "$audit" 'Step 5: 編集の実行')"
  assert_output_contains "$s" '`.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § 節を別ファイルへ移す（逐語移設）`' || ok=1
  assert_output_contains "$s" '`.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md § 監査ログの切り出し（ローテーション）`' || ok=1
  assert_output_contains "$s" "framework/bin/kaizen-split-section.py" || ok=1
  assert_output_contains "$s" "framework/bin/kaizen-rotate-ledger.py" || ok=1
  assert_output_contains "$s" "手で切り貼りしない" || ok=1
  s="$(bash "$EXTRACT" "$audit" 'Step 1.5: 機械チェックの実行')"
  assert_output_contains "$s" "Resolved to a heading stub" "the command says how to read the stub list" || ok=1
  assert_output_contains "$s" '`meta/archive/`（監査ログの隣）' "and the archive line" || ok=1
  assert_file_contains "$FW/agents/kaizen-knowledge-auditor.md" "Resolved to a heading stub" "the auditor is told as well" || ok=1
  assert_file_contains "$FW/agents/kaizen-knowledge-auditor.md" '`meta/archive/` の下のファイル' || ok=1

  # The templates name the same convention in both languages.
  for word in "kaizen-split-section.py" "kaizen-rotate-ledger.py" '`meta/archive/`'; do
    assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "$word" || ok=1
    assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "$word" || ok=1
  done
  assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/en/knowledge/meta/AUDIT_HISTORY.md" "kaizen-rotate-ledger.py" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/templates/ja/knowledge/meta/AUDIT_HISTORY.md" "kaizen-rotate-ledger.py" || ok=1

  record_result "$test_name" "$ok"
}

# --- Test 8: a section rewritten by a script is read back like one rewritten by Edit ---
# The condition used to name Edit only. A section rewritten by a script matched
# the other check alone (read the diff), and a diff shows the changed lines and
# a few around them: an old rule left elsewhere in the section stays unseen.

test_reread_covers_scripts() {
  local test_name="editing skill: the re-read of a rewritten section covers scripts and Bash, and a diff does not stand in for it"
  echo "--- [$test_name] ---"
  local ok=0 s repo out
  local new_h='Edit・スクリプト・Bash で既存の節を書き換えたら、節全体を抽出して読み返す'

  # The skeleton: the condition, the command, and what does not replace the re-read.
  s="$(bash "$EXTRACT" "$SKILL" "$new_h" 2>/dev/null)" || { echo "  FAIL: SKILL.md has no section '$new_h'"; ok=1; }
  assert_output_contains "$s" "kaizen-extract-section.sh\" <file> '<見出し名>'" || ok=1
  assert_output_contains "$s" "置換範囲の外に旧本文が残る" || ok=1
  assert_output_contains "$s" '`git diff` に出るのも、変えた行とその前後だけ' "the reason does not rest on old_string alone" || ok=1
  assert_output_contains "$s" "残した文が、変えた文と食い違っていないこと" "what the re-read looks for" || ok=1
  assert_output_contains "$s" '**禁止**: 読み返しを、行範囲の表示（`sed -n`、その場の `awk`、行を指定した Read）で代えること' || ok=1
  assert_output_contains "$s" "最初の見出しより前の行" "the one part that cannot be extracted" || ok=1

  # The diff stays a check of its own, and says what it does not show.
  s="$(bash "$EXTRACT" "$SKILL" 'スクリプトで書き換えたら、差分を読む' 2>/dev/null)" || { echo "  FAIL: SKILL.md has no section on reading the diff"; ok=1; }
  assert_output_contains "$s" '`git diff` を読む' || ok=1
  assert_output_contains "$s" "上の抽出の代わりにはならない" || ok=1

  # The supporting file that a script writer reads gives both checks, and the scope.
  s="$(bash "$EXTRACT" "$SKILL_DIR/FILE_OPERATIONS.md" 'Bash・スクリプトで書いたあとの Edit' 2>/dev/null)" || { echo "  FAIL: FILE_OPERATIONS.md has no section on writing with a script"; ok=1; }
  assert_output_contains "$s" "片方で、もう片方を代えない" || ok=1
  assert_output_contains "$s" '**`git diff`**: 何が変わったか' || ok=1
  assert_output_contains "$s" "変わらずに残ったものが、変えたものと食い違っていないか" || ok=1
  assert_output_contains "$s" "対象は、既存の行を書き換えた・消した節である" "the same scope as Step 4 of /kaizen-update-docs" || ok=1
  assert_output_contains "$s" 'まだ追跡されていない新しいファイルは `git diff` に出ない' || ok=1
  # Deleting lines by range is a rewrite as well: it does not end at the diff.
  s="$(bash "$EXTRACT" "$SKILL_DIR/FILE_OPERATIONS.md" 'Edit の `old_string` は打ち直さずコピーする' 2>/dev/null)" || ok=1
  assert_output_contains "$s" '消したあとで `git diff` を読み、節を抽出して読み返す' || ok=1

  # What the text says about git, in a throwaway repository: a new file is not
  # in the diff, and nothing says so.
  repo="$(mktemp -d)"
  git -C "$repo" init -q
  printf 'text\n' > "$repo/new.md"
  out="$(git -C "$repo" diff 2>&1)" || { echo "  FAIL: git diff failed in the throwaway repository"; ok=1; }
  [ -z "$out" ] || { echo "  FAIL: git diff prints something for an untracked file: $out"; ok=1; }
  out="$(git -C "$repo" status --short)"
  assert_output_contains "$out" "?? new.md" "the file is there, and untracked" || ok=1
  rm -rf "$repo"

  record_result "$test_name" "$ok"
}

echo "=== kaizen-editing-knowledge skill structure tests ==="
echo ""

test_table_and_files_agree
test_skeleton_stays_small
test_invoked_every_time
test_rationale_pointers_resolve
test_moved_sections_are_reachable
test_no_recursive_grep_recipe
test_new_checks_are_present
test_split_and_rotation_steps
test_reread_covers_scripts

print_results
