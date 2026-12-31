#!/bin/bash
# Tests for the commit skill (kaizen-committing-project): what it says every
# time, where it sends the reader for a special case, and the facts about git
# its rules rest on.
# Usage: bash tests/test_commit_skill.sh
#
# The skill is read by a model, so most of what is fixed here is wording: the
# order of the steps, the form of the commit command, and the table that tells
# when a section of the supporting file must be read (a section without a
# condition in SKILL.md is never read).
#
# The commit itself is made by kaizen-project-commit.sh, which has its own tests
# (test_project_commit.sh). The form without the script is in the supporting
# file, and its commands are taken from there and run below.
#
# The second half runs git in throwaway repositories. Every rule of the skill
# that says "git does X" is reproduced there: a commit without paths takes what
# another session staged, a renamed file needs both of its paths, a path given
# to `git commit` is taken from the work tree and not from the index, a merge
# that stopped on a conflict is concluded without paths because git refuses them
# there. A rule that rests on a fact nobody checked is how a wrong recipe gets
# distributed.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

SKILL_DIR="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-committing-project"
SKILL="$SKILL_DIR/SKILL.md"
CASES="$SKILL_DIR/COMMIT_CASES.md"
FORMAT="$SKILL_DIR/COMMIT_FORMAT.md"
EDITING="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-editing-knowledge"
UPDATE_DOCS="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# --- Helpers ---

# section <file> <heading> — the body of one section, lower headings included
section() { bash "$EXTRACT" --subtree "$1" "$2"; }

# line_of <text> <fixed string> — the number of the first line that contains it (empty when none)
line_of() { grep -nF -- "$2" <<<"$1" | head -1 | cut -d: -f1; }

# in_order <text> <first> <second>
in_order() {
  local a b
  assert_one_line "$2" && assert_one_line "$3" || return 1
  a="$(line_of "$1" "$2")"
  b="$(line_of "$1" "$3")"
  if [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; then return 0; fi
  echo "  FAIL: '$2' should come before '$3' (lines: '${a:-none}', '${b:-none}')"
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
lacks() { assert_output_not_contains "$OUT" "$1" "${2:-output should not contain '$1'}"; }
rc_is() {
  if [ "$RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: exit code $RC (want $1)"
  printf '%s\n' "$OUT" | sed 's/^/    | /'
  return 1
}
rc_is_not_0() {
  if [ "$RC" -ne 0 ]; then return 0; fi
  echo "  FAIL: exit code 0 (want a failure)"
  printf '%s\n' "$OUT" | sed 's/^/    | /'
  return 1
}

# new_repo <name> — a repository with three committed files; sets R
new_repo() {
  R="$TEST_HOME/$1"
  mkdir -p "$R"
  (
    cd "$R"
    git init -q . >/dev/null 2>&1
    printf 'one\n' > mine.txt
    printf 'one\n' > theirs.txt
    printf 'l1\nl2\nl3\nl4\nl5\nl6\n' > old.md
    git add mine.txt theirs.txt old.md
    git commit -q -m 'chore: base' -- mine.txt theirs.txt old.md
  )
}

# new_merge_repo <name> [conflict] — new_repo plus a branch `side` that adds
# side.txt; with `conflict`, both branches also change old.md. Leaves the base
# branch checked out (whatever git calls it here); sets R.
new_merge_repo() {
  new_repo "$1"
  (
    cd "$R"
    git checkout -q -b side
    printf 's\n' > side.txt
    git add side.txt
    git commit -q -m 'feat: side' -- side.txt
    if [ "${2:-}" = conflict ]; then
      printf 'from side\n' > old.md
      git add old.md
      git commit -q -m 'docs: side' -- old.md
    fi
    git checkout -q -
    if [ "${2:-}" = conflict ]; then
      printf 'from base\n' > old.md
      git add old.md
      git commit -q -m 'docs: base' -- old.md
    fi
  )
}

# parents_of <repo> — how many parents the last commit has
parents_of() { (cd "$1" && git log -1 --format=%p | wc -w | tr -d ' '); }

# committed <repo> — name and status of what the last commit holds, on one line
committed() { (cd "$1" && git show --name-status --format= -M HEAD | tr '\t\n' ' ;'); }

# status_of <repo> — `git status --short`, on one line
status_of() { (cd "$1" && git status --short | tr '\n' ';'); }

# commit_from_stdin <repo> <path...> — the form of the example in the skill
commit_from_stdin() {
  local dir="$1"
  shift
  (cd "$dir" && git commit -q -F - -- "$@" <<'MSG'
feat(api): the subject line

The body says why.
MSG
  )
}

# ============================================================
# What the skill says
# ============================================================

# --- Every commit request starts the skill ---
test_invoked_every_time() {
  local test_name="start: the skill is invoked for every commit request, also when it is already loaded"
  setup_test_env "$test_name"
  local ok=0 fm intro

  # The description decides whether it is invoked; the body is what is in the
  # context when it was loaded earlier in the session. Both have to say it.
  fm="$(awk 'NR > 1 && $0 == "---" { exit } NR > 1' "$SKILL")"
  assert_output_contains "$fm" "every time, even when it is already loaded in this session." || ok=1
  intro="$(section "$SKILL" 'kaizen-committing-project' | awk '/^## / { past = 1 } !past { print }')"
  assert_output_contains "$intro" "**コミットの依頼のたびに、発動し直す**" || ok=1
  assert_output_contains "$intro" "引数を付けずに発動し直せば" "how to invoke it again without loading the text twice" || ok=1
  assert_output_contains "$intro" "前の回の引数を使い回さない" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 1: the commit is made by the script, in two calls ---
test_commit_form() {
  local test_name="form: the skill stages and commits through the script in two calls, and the form without it names its paths"
  setup_test_env "$test_name"
  local ok=0 run manual item fence script='bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh"'

  assert_file_contains "$SKILL" "  $script stage -- <paths>" || ok=1
  assert_file_contains "$SKILL" "$script commit --staged <値> -F - <<'EOF'" || ok=1
  assert_file_contains "$SKILL" "$script commit --staged <値> -F <message-file>" || ok=1
  # The example is what gets copied: no plain git command, and no block with both calls.
  fence="$(awk '/^ *```/ { f = !f; n += f; next } f { print n ": " $0 }' "$SKILL")"
  assert_output_not_contains "$fence" "git commit" "no code block of SKILL.md should commit without the script" || ok=1
  assert_output_not_contains "$fence" "git add" "no code block of SKILL.md should stage without the script" || ok=1
  if [ "$(grep -c 'kaizen-project-commit' <<<"$fence")" != "$(grep 'kaizen-project-commit' <<<"$fence" | cut -d: -f1 | sort -u | wc -l | tr -d ' ')" ]; then
    echo "  FAIL: a code block of SKILL.md has more than one call of the script"
    ok=1
  fi

  run="$(section "$SKILL" 'コミット実行')" || ok=1
  assert_output_contains "$run" "- [ ] **\`staged=\` の値を渡して、コミットする**: \`stage\` とは別の呼び出しで行う" || ok=1
  assert_output_contains "$run" "  - **\`stage\` と \`commit\` を、1 回の呼び出しにまとめない**" || ok=1
  assert_output_contains "$run" "- [ ] **メッセージは、標準入力（HEREDOC）かファイルで渡す**" || ok=1
  assert_output_contains "$run" "ファイルに書いて渡す — 本文の中に終端語と同じ行があると、メッセージはそこで切れ、残りの行はコマンドとして実行される" || ok=1
  assert_output_contains "$run" "\`message:\` の 1 行目が件名で、本文が最後の行まであるか。" || ok=1
  assert_output_contains "$run" "\`remaining:\` に、今回のファイルが残っていないか" || ok=1
  assert_output_contains "$run" "フックを飛ばしてやり直さない" || ok=1
  # Every status that `commit` can end with has a row, and the names are the script's.
  for item in committed committed-differs changed too-soon unknown error; do
    assert_output_contains "$run" "\`$item\`" "the table should name the status '$item'" || ok=1
    grep -qE "finish $item [0-9]|r=$item" "$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh" || {
      echo "  FAIL: the script does not print the status '$item'"
      ok=1
    }
  done

  # Without the script: the same order, by hand.
  manual="$(section "$CASES" 'スクリプトを使えない回')" || ok=1
  assert_output_contains "$manual" "スクリプトが拒否した（\`refused:\`・\`status=changed\` など）ことは、使えないことではない。" || ok=1
  assert_output_contains "$manual" "\`git add <paths>\` は個別ファイル指定（\`git add -A\` / \`git add .\` は使わない）。出力を捨てない" || ok=1
  assert_output_contains "$manual" "5. **差分を読み終えてから、別の呼び出しで、パスを付けてコミットする**" || ok=1
  assert_output_contains "$manual" "   git commit -F <message-file> -- <paths>" || ok=1
  assert_output_contains "$manual" "- オプションは \`--\` の前に置く。" || ok=1
  assert_output_contains "$manual" "- 新しいファイルも、先に \`git add\` する。" || ok=1
  assert_output_contains "$manual" "パスを付けたコミットは、ステージした版ではなく、作業ツリーのいまの内容をコミットする" || ok=1
  for item in 'git diff --cached --name-status' 'git diff --cached -- <paths>' 'git show --stat --format= HEAD' 'git log -1 --format=%B' 'git status --short'; do
    assert_output_contains "$manual" "   $item" "the form without the script should run '$item'" || ok=1
  done
  in_order "$manual" "   git diff --cached -- <paths>" "   git commit -F <message-file> -- <paths>" || ok=1
  in_order "$manual" "   git commit -F <message-file> -- <paths>" "   git show --stat --format= HEAD" || ok=1

  # The table of prohibitions carries the same rules, the second with its two exceptions.
  assert_file_contains "$SKILL" "| **差分を読む前にコミットする**（" || ok=1
  assert_file_contains "$SKILL" "| **パスを付けない \`git commit\`** | ステージされているものをすべて確定する。" || ok=1
  assert_file_contains "$SKILL" "例外は 2 つだけである: \`.claude/skills/kaizen-committing-project/COMMIT_CASES.md § ステージした版と作業ツリーの版が違うファイル\` の手順と、衝突を解消したマージの確定（\`.claude/skills/kaizen-committing-project/COMMIT_CASES.md § マージコミット\`） |" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: what is staged is looked at, and the look feeds the message ---
test_stage_and_look() {
  local test_name="stage: what was staged is listed and read before the message is written, and an edit after it starts over"
  setup_test_env "$test_name"
  local ok=0 body stage msg list label

  body="$(cat "$SKILL")"
  in_order "$body" "## コミット前チェックリスト" "## ステージと確認" || ok=1
  in_order "$body" "## ステージと確認" "## コミットメッセージ生成チェック" || ok=1
  in_order "$body" "## コミットメッセージ生成チェック" "## コミット実行" || ok=1

  stage="$(section "$SKILL" 'ステージと確認')" || ok=1
  assert_output_contains "$stage" "\`git add\` と \`git commit\` を自分で並べて代えない。" || ok=1
  assert_output_contains "$stage" "- [ ] **ステージして、差分を出す**: 編集・作成・削除したファイルを、1 つずつ名前で渡す" || ok=1
  assert_output_contains "$stage" "**今回編集したファイルがすべてあるか**。" || ok=1
  assert_output_contains "$stage" "覚えが無ければ、ほかのセッションの変更なので、触らない |" || ok=1
  assert_output_contains "$stage" "- [ ] **差分を、最後の行まで読む**: 見るのは、編集したときの記憶ではなく、ステージした結果である。" || ok=1
  assert_output_contains "$stage" "そのファイルを Read で、最後の行まで読む" || ok=1
  assert_output_contains "$stage" "  - **ステージの前に作業ツリーの差分を読んでいても、省かない**。" || ok=1
  assert_output_contains "$stage" "同じファイルに前から残っていた未コミットの変更（以前の作業の残り、ほかのセッションが書いた行）は、ここにしか出ない" || ok=1
  assert_output_contains "$stage" "自分のものでない行があれば、そのファイルはコミットせず、ユーザーに伝える" || ok=1
  assert_output_contains "$stage" "全部は読まないファイル（ロックファイルなど、ツールが生成したもの）がある回は、その名前と理由を、コミットの報告に書く" || ok=1
  assert_output_contains "$stage" "- [ ] **このあとで編集したら、\`stage\` からやり直す**" || ok=1
  in_order "$stage" "- [ ] **ステージして、差分を出す**:" "- [ ] **差分を、最後の行まで読む**:" || ok=1
  # The lines the table explains are lines the script prints.
  for label in file other_staged not_given unchanged secret binary refused; do
    assert_output_contains "$stage" "\`$label:\`" || ok=1
    assert_file_contains "$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh" "print_list \"$label\"" || ok=1
  done

  # Two calls in one response are chained as well: the checks may stand beside
  # stage, and commit stands alone.
  assert_output_contains "$stage" "と \`stage\` は、同じ応答の中で並べて呼び出してよい（\`stage\` はコミットしない）。\`commit\` は、何とも並べない。並べたものすべての結果を読んだあとの、次の応答で呼び出す。結果を受けて 1 か所でも編集したら、\`stage\` からやり直す。ファイルを書き換えるもの（生成物の作り直し、整形など）は、並べずに、先に済ませる。" || ok=1
  assert_file_contains "$SKILL" "同じ応答に並べた 2 つの呼び出しは、別の呼び出しに数えない" || ok=1

  # The project's own checks: after the last edit, and the report says so.
  list="$(section "$SKILL" 'コミット前チェックリスト')" || ok=1
  assert_output_contains "$list" "- [ ] **最後の編集のあとで、検証を流したか**: " || ok=1
  assert_output_contains "$list" "最後に流したのが、最後の編集よりあとかを見る。あとでなければ、流し直す" || ok=1
  assert_output_contains "$list" "  - コミットの報告に 1 行書く: \`検証: <コマンド> — 最後の編集のあとに流した（<結果>） / 一部だけ流した（<流したもの>、<理由>） / 流していない（<理由>）\`。" || ok=1
  # The reference scan can end in an edit, so it comes first.
  in_order "$list" "- [ ] **参照陳腐化スキャン**" "- [ ] **最後の編集のあとで、検証を流したか**" || ok=1

  # Before anything is staged: what another session staged is recognised and left alone.
  assert_file_contains "$SKILL" "- [ ] \`git status --short\` で変更対象を確認。**1 列目に印のあるファイル（既にステージされている変更）が、自分でステージしたものかを見る**。" || ok=1
  assert_file_contains "$SKILL" "触らない（ステージから外すこともしない）。" || ok=1

  msg="$(section "$SKILL" 'コミットメッセージ生成チェック')" || ok=1
  assert_output_contains "$msg" "- [ ] 差分を読み終えてから書く。body に書くファイル名・件数と「含めた」「除いた」は、\`stage\` の \`file:\` の行から写す。行数・サイズは、実行したコマンドの出力から写す（「約」で丸めた推定を書かない）" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: the reference scan runs for every commit and its zero is read ---
test_reference_scan() {
  local test_name="reference scan: it is not chosen by the kind of change, 'refs_total=' is read before 'fired=none', and a correction passes --term"
  setup_test_env "$test_name"
  local ok=0

  assert_file_contains "$SKILL" "変更の種類を見て、実行するかどうかを決めない — 何を探すかは、スクリプトが差分から決める" || ok=1
  assert_file_contains "$SKILL" "ソースコードの行が増減すれば、\`ファイル名:行番号\` の形の参照がずれる" || ok=1
  assert_file_contains "$SKILL" "  - **\`fired=none\` を読む前に、\`refs_total=\` を見る**: その行の \`scanned N file(s)\` が、今回編集した \`docs/\` 配下と \`CLAUDE.md\` の数と合っているか。" || ok=1
  assert_file_contains "$SKILL" "\`refs_total=\` の行が無い回と、\`d4=not-run\`・\`changed=0\` の回は「問題なし」ではなく、参照を判定していない。" || ok=1
  assert_file_contains "$SKILL" "  - 参照を判定するのは、\`docs/\` 配下と \`CLAUDE.md\` に書いたものだけである。" || ok=1
  assert_file_contains "$SKILL" "  - **既存の記述を訂正・撤回・限定した変更**なら、\`--term <旧い記述の語>\` を足す（複数可）。渡すのは、消した側の値・名前である。" || ok=1
  assert_file_contains "$SKILL" "  - **保留・先送り・検討中だった論点が決着した変更**（先送りを解いた回も）なら、\`--pending\` を足す。" || ok=1

  # The skill does not bring a second gate: one script, read in one place.
  if grep -nE 'check-refs[^`]*--staged' "$SKILL" "$CASES" >/dev/null 2>&1; then
    echo "  FAIL: the skill should not add a second reference gate (--staged); kaizen-ref-grep.py judges the same lines"
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: every special case has a condition in SKILL.md, and every condition a section ---
test_cases_table() {
  local test_name="cases: each row of the table points at a section of COMMIT_CASES.md that exists, and no section is left without a row"
  setup_test_env "$test_name"
  local ok=0 table heading n_rows=0 n_sections=0 listing

  assert_file_contains "$SKILL" "| [COMMIT_CASES.md](COMMIT_CASES.md) | 「コミット前チェックリスト」の「条件つきの確認」の表の、どれかに当たる |" || ok=1
  assert_file_contains "$SKILL" "- No（特定の変更のときだけ要る） → [COMMIT_CASES.md](COMMIT_CASES.md) に節を足し、読む条件を「条件つきの確認」の表に 1 行足す（条件がこのファイルに無い節は、読まれない）" || ok=1
  assert_file_contains "$SKILL" "- [ ] **条件つきの確認**: 今回の変更が次のどれかに当たるなら、その節を読んでから進む" || ok=1

  # Rows of the table -> sections.
  table="$(grep -F '| `.claude/skills/kaizen-committing-project/COMMIT_CASES.md § ' "$SKILL" || true)"
  while IFS= read -r heading; do
    [ -n "$heading" ] || continue
    n_rows=$((n_rows + 1))
    if ! bash "$EXTRACT" "$CASES" "$heading" >/dev/null 2>&1; then
      echo "  FAIL: the table names '§ $heading', and COMMIT_CASES.md has no such section"
      ok=1
    fi
  done < <(sed -n 's/.*COMMIT_CASES\.md § \(.*\)` |$/\1/p' <<<"$table")

  # Sections -> rows of the table.
  listing="$(bash "$EXTRACT" --list "$CASES")" || ok=1
  while IFS= read -r heading; do
    [ -n "$heading" ] || continue
    n_sections=$((n_sections + 1))
    assert_output_contains "$table" "COMMIT_CASES.md § $heading\` |" \
      "the section '$heading' of COMMIT_CASES.md has no row in the table of SKILL.md, so nobody is told to read it" || ok=1
  done < <(sed -n 's/^.*[[:space:]]## \(.*\)$/\1/p' <<<"$listing")

  if [ "$n_rows" -lt 1 ] || [ "$n_rows" -ne "$n_sections" ]; then
    echo "  FAIL: rows in the table: $n_rows, sections in COMMIT_CASES.md: $n_sections (want the same number, at least 1)"
    printf '%s\n' "$listing" | sed 's/^/    | /'
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: the supporting file gives the commands the tests below run ---
test_cases_wording() {
  local test_name="cases: the supporting file carries the recipes and their reasons"
  setup_test_env "$test_name"
  local ok=0 part

  part="$(section "$CASES" '追記だけのはずの変更')" || ok=1
  assert_output_contains "$part" "git diff --cached --numstat -- <paths>" || ok=1
  assert_output_contains "$part" "**2 列目（削除行数）がすべて \`0\`** なら、追記だけである" || ok=1
  assert_output_contains "$part" "Markdown の箇条書き（\`- \` で始まる行）の削除が落ちる" || ok=1

  part="$(section "$CASES" '挙動を変えないはずの変更')" || ok=1
  assert_output_contains "$part" "- **テストを増やす変更は、別のコミットに分ける**。" || ok=1
  assert_output_contains "$part" "件数は、テストランナーの集計の行から写す（数えない）。" || ok=1

  part="$(section "$CASES" 'docs に足したコマンド')" || ok=1
  assert_output_contains "$part" "\`bash -n <一時ファイル>\` に通す" || ok=1
  assert_output_contains "$part" "プレースホルダを仮の値に置き換えてから通す" || ok=1

  part="$(section "$CASES" '全部は読まない生成物')" || ok=1
  # An output nobody rebuilt is not in the change, so its source is a condition too.
  assert_file_contains "$SKILL" "リポジトリに入っている生成物の、生成元を変えた | \`" || ok=1
  assert_output_contains "$part" "は、ソースの最後の編集のあとで作り直してから、\`stage\` する。" || ok=1
  assert_output_contains "$part" "- \`not_given:\` の行に、生成元のファイルがあれば、出力は、コミットに入らない変更からも作られている。" || ok=1
  assert_output_contains "$part" "と、作り方の分からないものは、作り直さない" || ok=1
  assert_output_contains "$part" "2. **残りの差分は、全部読む**" || ok=1
  assert_output_contains "$part" "- 飛ばす範囲の外を、Read の \`offset\` と \`limit\` で、\`staged=\` の行まで読む。" || ok=1
  assert_output_contains "$part" "3. **コミットの報告に 1 行書く**: \`全部は読まなかった生成物: " || ok=1
  assert_file_contains "$SKILL" "いまのソースから作ったものかの確かめ方は \`.claude/skills/kaizen-committing-project/COMMIT_CASES.md § 全部は読まない生成物\`" || ok=1

  part="$(section "$CASES" 'リネーム・移動・削除を含むコミット')" || ok=1
  assert_output_contains "$part" 'kaizen-project-commit.sh" stage -- <old> <new> <other-changed-files>' || ok=1
  assert_output_contains "$part" "- **新しいパスだけを渡すと、旧パスの削除がステージに残る**" || ok=1
  assert_output_contains "$part" "| \`git add\` | **渡さない** |" || ok=1
  assert_output_contains "$part" "| \`git commit\` | **渡す** |" || ok=1

  part="$(section "$CASES" 'ステージした版と作業ツリーの版が違うファイル')" || ok=1
  assert_output_contains "$part" "このパスを付けてコミットすると、削除が**黙って消える**。" || ok=1
  assert_output_contains "$part" "スクリプトの \`stage\` は、このパスを拒否する" || ok=1
  assert_output_contains "$part" "1. \`git diff --cached --name-status\` を実行し、ステージされているのが、その削除だけであることを確かめる" || ok=1
  assert_output_contains "$part" "3. \`git ls-files <file>\` が何も返さないことを確かめる" || ok=1
  assert_output_contains "$part" "自分のものでなければ、コミットせず、ユーザーに伝える。" || ok=1

  part="$(section "$CASES" 'コミットを分ける')" || ok=1
  assert_output_contains "$part" "- **境界は、編集を始める前に決める**。" || ok=1
  # Read at the commit, when the edits are done: it has to say what is still possible (#143).
  assert_output_contains "$part" "どのファイルも 1 つの意図だけに属するなら、分けてよい" || ok=1
  assert_output_contains "$part" "同じファイルに混ざってから気づいたら、無理に分けず 1 コミットにし" || ok=1
  assert_output_contains "$part" "- **次の \`stage\` は、前の \`commit\` の結果（\`status=\`、\`remaining:\`）を読んだあとの、次の応答で呼び出す**" || ok=1
  assert_output_contains "$part" "- 検証は、すべての変更がそろった状態で流せばよい。" || ok=1
  assert_output_contains "$part" "\`.claude/skills/kaizen-update-docs/SKILL.md § Step 3: 更新提案を一括表示\`" || ok=1
  assert_output_contains "$(bash "$EXTRACT" "$UPDATE_DOCS" 'Step 3: 更新提案を一括表示' 2>&1)" "**コミットを分けるなら、ここで決める**" \
    "the words the supporting file quotes should be in Step 3 of the command" || ok=1

  part="$(section "$CASES" 'ブランチ')" || ok=1
  assert_output_contains "$part" "git log --oneline -20 --first-parent" || ok=1
  assert_output_contains "$part" "3. 判断がつかなければ、ブランチを切る" || ok=1
  assert_output_contains "$part" "その旨を報告に 1 行書く" || ok=1

  # The supporting file does not tell its reader to push either.
  if grep -nF 'git push' "$CASES" >/dev/null 2>&1; then
    echo "  FAIL: the supporting file should not carry a 'git push' line"
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 12: a merge commit has one place that says how it is made ---
test_merge_wording() {
  local test_name="merge: the scope table sends a merge commit to its section, the prohibitions name it, and the section gives one recipe"
  setup_test_env "$test_name"
  local ok=0 scope part ref='.claude/skills/kaizen-committing-project/COMMIT_CASES.md § マージコミット'

  # Decided before the checklist: the scope table, with a pointer that can be checked.
  scope="$(section "$SKILL" '適用範囲の判定')" || ok=1
  assert_output_contains "$scope" "| マージコミット（\`git merge\` が作るコミット。衝突を解消したあとの確定を含む） | **下のチェックリストと、メッセージの書式（type・body）は当てない**。" || ok=1
  assert_output_contains "$scope" "レジストリのずれだけは、マージのあとに見る。手順は \`$ref\` |" || ok=1
  in_order "$(cat "$SKILL")" "| マージコミット（\`git merge\` が作るコミット。" "## コミット前チェックリスト" || ok=1

  # And from the table of conditions, like every other section of the supporting file.
  assert_file_contains "$SKILL" "  | マージする（\`git merge\`・\`git pull\`、プルリクエストの \`gh pr merge\`。衝突を解消したあとの確定を含む） | \`$ref\` |" || ok=1

  # The two prohibitions a merge runs into say so themselves.
  assert_file_contains "$SKILL" "| **body なしのコミット** | 変更の背景が不明になる。マージコミットには当てない（→ \`$ref\`） |" || ok=1
  assert_file_contains "$FORMAT" "マージコミット（\`git merge\` が作るコミット）には、この書式を当てない（→ \`$ref\`）。" || ok=1
  assert_output_contains "$(section "$CASES" 'ステージした版と作業ツリーの版が違うファイル')" \
    "（パスを付けないコミットが要るのは、この場合と、衝突を解消したマージの確定だけである。後者は「マージコミット」の節）" || ok=1

  part="$(section "$CASES" 'マージコミット')" || ok=1
  assert_output_contains "$part" "\`git merge\` が作るコミットには、[SKILL.md](SKILL.md) のチェックリストと、メッセージの書式（type・body）を当てない。" || ok=1
  assert_output_contains "$part" "- マージは、ユーザーが求めたときだけ行う。コミットの依頼・承認は、マージを含まない" || ok=1
  # The same sources as the section on branches, so the two cannot disagree.
  assert_output_contains "$part" "「ブランチ」の節と同じものから決める" || ok=1
  assert_output_contains "$part" "\`git log --oneline -20 --first-parent\`" || ok=1
  assert_output_contains "$part" "fast-forward で済んだマージは、コミットを作らない" || ok=1
  assert_output_contains "$part" "git merge --no-ff --no-edit <branch>" || ok=1
  assert_output_contains "$part" "- ステージされた変更があると、このコマンドは始まらない（エラーで止まり、ステージされた変更はそのまま残る）。" || ok=1
  # After a conflict: the order, and the one branch that is neither commit nor abort.
  assert_output_contains "$part" "   git diff --cached --check -- <files>" || ok=1
  assert_output_contains "$part" "印を残したまま \`git add\` しても、git は止めない。7 文字の \`=======\` だけの行にも出るので、Markdown の見出しの下線なら、印ではない" || ok=1
  assert_output_contains "$part" "   git diff --cached --name-status" || ok=1
  assert_output_contains "$part" "   git diff --name-status HEAD...MERGE_HEAD" || ok=1
  assert_output_contains "$part" "**確定も中止もせず、ユーザーに伝える**" || ok=1
  assert_output_contains "$part" "中止（\`git merge --abort\`）は、それをステージからも作業ツリーからも消す" || ok=1
  assert_output_contains "$part" "5. 確定する: \`git commit --no-edit\`（パスを付けない）" || ok=1
  assert_output_contains "$part" "4. プロジェクトにテストや lint があれば、確定の前に流す。衝突を解消した結果は、どちらのブランチのテストも通っていない。失敗したら、確定せずに直し、手順 1 からやり直す。" || ok=1
  assert_output_contains "$part" "マージの途中では、パスを付けたコミットは拒否される（\`fatal: cannot do a partial commit during a merge.\`）。" || ok=1
  assert_output_contains "$part" "付けない \`git commit\` と \`git merge --continue\` は、エディタを起動する" || ok=1
  assert_output_contains "$part" "（\`# Conflicts:\` で始まる行のまま、本文に残る）" || ok=1
  in_order "$part" "   git diff --cached --check -- <files>" "   git diff --name-status HEAD...MERGE_HEAD" || ok=1
  in_order "$part" "   git diff --name-status HEAD...MERGE_HEAD" "4. プロジェクトにテスト" || ok=1
  in_order "$part" "4. プロジェクトにテスト" "5. 確定する:" || ok=1
  # What only the merge itself can show: the registry copies went stale (#143).
  assert_output_contains "$part" "**マージのあとに、レジストリのずれを見る**（fast-forward で済んだ回と、\`git pull\` で取り込んだ回も）" || ok=1
  assert_output_contains "$part" '/framework/bin/kaizen-registry.sh" status knowledge' || ok=1
  assert_output_contains "$part" "衝突で止まっている間は同期しない。確定したあとに行う" || ok=1
  in_order "$part" "5. 確定する:" "**マージのあとに、レジストリのずれを見る**" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 12b: a pull request is merged only in the version that was tested ---
test_pull_request_wording() {
  local test_name="pull request: the skill is loaded for a merge, only the tested commit is merged, and the result is compared with it"
  setup_test_env "$test_name"
  local ok=0 fm part

  fm="$(awk 'NR > 1 && /^---$/ { exit } { print }' "$SKILL")"
  assert_output_contains "$fm" 'Also on requests to merge a branch or a pull request ("merge this PR", "マージして").' || ok=1

  part="$(section "$CASES" 'マージコミット')" || ok=1
  assert_output_contains "$part" "**プルリクエストをマージする**（\`gh pr merge\`。" || ok=1
  assert_output_contains "$part" "頼まれたときだけ行う。push やプルリクエストの作成の依頼は、マージを含まない。" || ok=1
  assert_output_contains "$part" "   gh pr view <番号> --json state,mergeable,baseRefName,headRefOid" || ok=1
  assert_output_contains "$part" "が、テストを流したコミットと違えば、いまの先頭で流し直す" || ok=1
  assert_output_contains "$part" "失敗か実行中のものがあれば、マージせずに、ユーザーに伝える。\`no checks reported\` は合格ではない" || ok=1
  # A failure is looked into, and running it again is not Claude's decision.
  assert_output_contains "$part" "   - **失敗は、原因を調べてから伝える**（GitHub Actions の場合）: \`gh run view <run の番号>\` を読む" || ok=1
  assert_output_contains "$part" "テストは始まっていない。\`--log-failed\` は、エラーなしに空を返す" || ok=1
  assert_output_contains "$part" "   - **再実行するかは、ユーザーが決める**: " || ok=1
  assert_output_contains "$part" "実行環境の都合で落ちた回も、そのジョブは合格していないので、マージしない。" || ok=1
  # A cancelled job is shown as "fail" while the exit code stays 0, so the rows
  # are read, and the merge is a call of its own.
  assert_output_contains "$part" "**判定は、終了コードではなく、出力の全部の行で行う**" || ok=1
  assert_output_contains "$part" "**確認とマージを、1 回の呼び出しにまとめない**" || ok=1
  in_order "$part" "**確認とマージを、1 回の呼び出しにまとめない**" "   gh pr merge <番号> --merge" || ok=1
  assert_output_contains "$part" "   gh pr merge <番号> --merge --match-head-commit <headRefOid の値>" || ok=1
  assert_output_contains "$part" "は、ユーザーが求めたときだけ付ける" || ok=1
  assert_output_contains "$part" "   git fetch origin <baseRefName の値> pull/<番号>/head" || ok=1
  assert_output_contains "$part" "その結果でテストを流し、失敗したらユーザーに伝える" || ok=1
  in_order "$part" "   gh pr checks <番号>" "   gh pr merge <番号> --merge" || ok=1
  in_order "$part" "   gh pr merge <番号> --merge" "   git rev-parse '<headRefOid の値>^{tree}'" || ok=1
  in_order "$part" "   git rev-parse '<headRefOid の値>^{tree}'" "**マージのあとに、レジストリのずれを見る**" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5b: what a commit request covers, and where the sync stops ---
test_request_range() {
  local test_name="range: a commit request covers the registry sync and no other write to knowledge/, and the options wait for an answer"
  setup_test_env "$test_name"
  local ok=0 range list text code

  range="$(section "$SKILL" 'コミットの依頼が覆う範囲')" || ok=1
  assert_output_contains "$range" "| レジストリの同期（自分のプロジェクトの写しと INDEX の更新と、その \`knowledge/\` のリポジトリへのコミット） | 含む。" || ok=1
  assert_output_contains "$range" "\`docs/PROJECT_SUMMARY.md\` か \`docs/LEARNINGS.md\` を含むコミットの回に、\`kaizen-registry.sh sync\` で行う。事前の確認は取らず、行ったことを最後の報告に書く |" || ok=1
  for text in \
    "| 上の同期が \`needs-confirmation\` で止まったときの、その先 | 含まない。ユーザーに確認する |" \
    "| \`knowledge/\` の、それ以外のファイルの編集とコミット | 含まない |" \
    "（\`/kaizen-update-docs\`） | 含まない。コミットの依頼から、同コマンドを始めない |" \
    "| push（プロジェクトと \`knowledge/\` の、どちらのリポジトリも） | 含まない |" \
    "- **頼まれたマージ（\`git pull\` を含む）も、同じ範囲で同期を含む**" \
    "コミットの依頼は、マージを含まない" \
    "ユーザーが \`knowledge/\` に触らないよう求めた回は、同期しない。"; do
    assert_output_contains "$range" "$text" || ok=1
  done

  # The range is known before the checklist acts on it.
  in_order "$(cat "$SKILL")" "## コミットの依頼が覆う範囲" "## コミット前チェックリスト" || ok=1

  list="$(section "$SKILL" 'コミット前チェックリスト')" || ok=1
  in_order "$list" '/framework/bin/kaizen-registry.sh" status knowledge' '/framework/bin/kaizen-registry.sh" sync knowledge' || ok=1
  assert_output_contains "$list" "下のコマンドで同期してからコミットする" || ok=1
  assert_output_contains "$list" "その行についてユーザーが承認したあとにだけ付ける。" || ok=1
  assert_output_contains "$list" "ユーザーに確認できないセッションでは、付けずにコミットへ進み、同期していないことと \`confirm:\` の行を報告に書く |" || ok=1
  assert_output_contains "$list" "\`レジストリ: 写しを同期した（" "what was done without asking is reported" || ok=1
  assert_output_contains "$list" "\`棚卸し: していない（" "the inventory that did not happen is reported" || ok=1
  assert_file_contains "$SKILL" "| **確認の前に、\`--overwrite-mirror\`・\`--new-mirror\` を付けて同期する** |" || ok=1

  # No line of the skill sends a commit request through the command, and no example carries an option.
  for text in "を通してからコミットする" "\`/kaizen-update-docs\` を実行して" "コミット前に通すこと"; do
    assert_output_not_contains "$(cat "$SKILL")" "$text" "the commit skill should not start /kaizen-update-docs ('$text')" || ok=1
  done
  if grep -nE 'kaizen-registry\.sh" sync .*--' "$SKILL"; then
    echo "  FAIL: the command to copy should carry no option"
    ok=1
  fi

  # The statuses in the table are the ones the script prints, with their exit codes.
  code="$(sed -n '/^do_sync() {/,/^}/p' "$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh")"
  for text in "synced 0" "unchanged 0" "skipped 0" "needs-confirmation 4" "not-committed 3"; do
    assert_output_contains "$code" "close_block $text" || ok=1
    assert_output_contains "$list" "\`${text% *}\`" || ok=1
  done
  assert_output_contains "$list" "| \`4\` | \`needs-confirmation\` | **何も書き込まれていない**。" || ok=1
  assert_output_contains "$list" "| \`3\` | \`not-committed\` |" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6: the user-facing documents describe the skill, in both languages ---
test_docs_both_languages() {
  local test_name="docs: DESIGN_PRINCIPLES and CUSTOMIZATION describe the commit with paths and the supporting file, in both languages"
  setup_test_env "$test_name"
  local ok=0 d="$KAIZEN_CLI_DIR/docs"

  assert_file_contains "$d/DESIGN_PRINCIPLES.md" \
    "The commit skill (\`kaizen-committing-project\`) holds a project's own repository to the same rule" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "the commit carries \`-- <paths>\`" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "a table in \`SKILL.md\` says when to read which section" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" \
    "コミット用のスキル（\`kaizen-committing-project\`）は、プロジェクト自身のリポジトリにも同じ規則を当てる。" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "コミットには \`-- <paths>\` を付け" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "どの節をいつ読むかは \`SKILL.md\` の表が決める" || ok=1
  assert_file_contains "$d/CUSTOMIZATION.md" "a look at what was staged, in a call of its own (\`kaizen-project-commit.sh\`), and a commit that names its paths." || ok=1
  assert_file_contains "$d/CUSTOMIZATION.md" "are in its supporting file \`COMMIT_CASES.md\` |" || ok=1
  assert_file_contains "$d/CUSTOMIZATION.md" "(additions that must not change existing lines, changes that must not change behavior, commands added to docs, generated files that are not read in full, renames, untracking, split commits, branch choice, merge commits, merging a pull request, a commit without the script)" || ok=1
  assert_file_contains "$d/CUSTOMIZATION.ja.md" "（追記だけのはずの変更、挙動を変えないはずの変更、docs に足したコマンド、全部は読まない生成物、リネーム、追跡の解除、コミットの分割、ブランチの選び方、マージコミット、プルリクエストのマージ、スクリプトを使わないコミット）" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "A merge commit is the one commit the checklist is not applied to" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "git refuses a commit with paths while a merge is in progress" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "マージコミットだけは、チェックリストを当てない。" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "マージの途中では、git がパスを付けたコミットを拒否する" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "Two things can be checked only on the merge itself." || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "マージのあとでしか確かめられないものが 2 つある。" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "A merge you ask for is followed by the same update" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "マージのあとに同じ更新をします" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "is given the tested commit and refuses any other head" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "マージを、テストした版に結び付ける" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "So the rows are read, and the merge is a call of its own" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "行を読んでから、マージは別の呼び出しで行う" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "Running it again is the user's decision, and until it has passed nothing is merged" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "再実行するかはユーザーが決め、合格するまではマージしない" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "The project's own checks count only when they ran after the last edit" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "プロジェクトの検証は、最後の編集よりあとに流したものだけを数える。" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "is built again from the sources being committed" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "は、コミットするソースから作り直す。" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "\`commit\` stands alone, after all of their results" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "\`commit\` は、それらの結果をすべて読んだあとに、単独で呼び出す" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "whether to run it again is your decision" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "再実行するかは、あなたが決めます" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "only the commit that was tested is merged" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "テストした版に限ってマージし" || ok=1
  assert_file_contains "$d/CUSTOMIZATION.ja.md" "呼び出しを分けた、ステージしたものの確認（\`kaizen-project-commit.sh\`）・パスを付けたコミット。" || ok=1
  assert_file_contains "$d/CUSTOMIZATION.ja.md" "は、分冊 \`COMMIT_CASES.md\` にある |" || ok=1

  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "**A check that has to come before a step gets a call of its own.**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "**ある手順の前に要る確認は、呼び出しを分ける。**" || ok=1
  # What it does not prove is said where the reasons are, in both languages.
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "The id says which content was printed, not that anyone read it" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "値が示すのは、どの内容を出力したかで、読まれたことではない" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "a permission rule or a Claude Code hook written for \`git commit\` does not match this command" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "\`git commit\` に合わせた権限の設定や Claude Code のフックは、このコマンドには当たりません" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "A file with long lines is read as a diff by character" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "1 行の長いファイルは、文字単位の差分で読む。" || ok=1

  # The description that decides when the skill is loaded names the rule as well.
  assert_file_contains "$SKILL" "registry sync before commit, and a commit that names its paths." || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# ============================================================
# What git does (the facts the rules rest on)
# ============================================================

# --- Test 7: a commit without paths takes what another session staged ---
test_git_pathless_commit() {
  local test_name="git: a commit without paths takes what another session staged; with paths it does not, and the message from stdin is intact"
  setup_test_env "$test_name"
  local ok=0

  new_repo sweep
  printf 'two\n' >> "$R/theirs.txt"; (cd "$R" && git add theirs.txt)      # another session
  printf 'two\n' >> "$R/mine.txt";   (cd "$R" && git add mine.txt)
  run_in "$R" git commit -q -m 'feat: mine only'
  rc_is 0 || ok=1
  OUT="$(committed "$R")"
  has "M mine.txt" || ok=1
  has "M theirs.txt" "without paths, the file another session staged is in the commit" || ok=1

  new_repo named
  printf 'two\n' >> "$R/theirs.txt"; (cd "$R" && git add theirs.txt)
  printf 'two\n' >> "$R/mine.txt";   (cd "$R" && git add mine.txt)
  run_in "$TEST_HOME" commit_from_stdin "$R" mine.txt
  rc_is 0 || ok=1
  OUT="$(committed "$R")"
  has "M mine.txt" || ok=1
  lacks "theirs.txt" "with paths, the file another session staged stays out" || ok=1
  OUT="$(status_of "$R")"
  has "M  theirs.txt;" "what the other session staged is still staged, untouched" || ok=1
  run_in "$R" git log -1 --format=%B
  if [ "$(printf '%s\n' "$OUT" | head -1)" != "feat(api): the subject line" ]; then
    echo "  FAIL: the first line of the message should be the subject"
    printf '%s\n' "$OUT" | sed 's/^/    | /'
    ok=1
  fi
  has "The body says why." || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 8: options after --, files never added, a message file ---
test_git_command_form() {
  local test_name="git: an option after -- is read as a path, an untracked file named in the commit is refused, a message file keeps its backticks"
  setup_test_env "$test_name"
  local ok=0

  new_repo late
  printf 'two\n' >> "$R/mine.txt"; (cd "$R" && git add mine.txt)
  run_in "$R" git commit -q -- mine.txt -m 'feat: late option'
  rc_is_not_0 || ok=1
  has "pathspec '-m' did not match" || ok=1

  new_repo fresh
  printf 'x\n' > "$R/fresh.txt"
  run_in "$R" git commit -q -m 'feat: fresh' -- fresh.txt
  rc_is_not_0 || ok=1
  has "pathspec 'fresh.txt' did not match" || ok=1

  new_repo msgfile
  printf 'two\n' >> "$R/mine.txt"
  printf '%s\n' 'fix: from a file' '' 'The body has `backticks` and $VAR.' > "$TEST_HOME/msg.txt"
  (cd "$R" && git add mine.txt)
  run_in "$R" git commit -q -F "$TEST_HOME/msg.txt" -- mine.txt
  rc_is 0 || ok=1
  run_in "$R" git log -1 --format=%B
  has 'The body has `backticks` and $VAR.' || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9: a rename needs both paths in the commit and only the new one in the add ---
test_git_rename() {
  local test_name="git: after git mv, the commit needs both paths (one leaves the deletion staged) and git add stops on the old path"
  setup_test_env "$test_name"
  local ok=0

  new_repo new_only
  (cd "$R" && git mv old.md new.md)
  run_in "$R" git commit -q -m 'docs: move' -- new.md
  rc_is 0 || ok=1
  OUT="$(committed "$R")"
  has "A new.md" "with the new path only, the history records an addition" || ok=1
  lacks "old.md" || ok=1
  OUT="$(status_of "$R")"
  has "D  old.md;" "the deletion of the old path is left staged" || ok=1

  new_repo both
  (cd "$R" && git mv old.md new.md)
  run_in "$R" git commit -q -m 'docs: move' -- old.md new.md
  rc_is 0 || ok=1
  OUT="$(committed "$R")"
  has "old.md new.md" "with both paths, the commit is a rename" || ok=1
  case "$OUT" in
    R*) ;;
    *) echo "  FAIL: the commit should be recorded as a rename (R…), got: $OUT"; ok=1 ;;
  esac
  if [ -n "$(status_of "$R")" ]; then
    echo "  FAIL: nothing should be left after the commit, got: $(status_of "$R")"
    ok=1
  fi

  # git add with the old path: the whole call stops, and the other file is not staged either.
  new_repo add_old
  (cd "$R" && git mv old.md new.md)
  printf 'two\n' >> "$R/mine.txt"
  run_in "$R" git add old.md new.md mine.txt
  rc_is_not_0 || ok=1
  has "pathspec 'old.md' did not match" || ok=1
  OUT="$(status_of "$R")"
  has " M mine.txt;" "the file given in the same call was not staged" || ok=1

  # git rm: the deleted path goes into the commit.
  new_repo removed
  (cd "$R" && git rm -q theirs.txt)
  run_in "$R" git commit -q -m 'chore: drop' -- theirs.txt
  rc_is 0 || ok=1
  OUT="$(committed "$R")"
  has "D theirs.txt" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 10: a path given to the commit is taken from the work tree ---
test_git_worktree_version() {
  local test_name="git: a path given to the commit is taken from the work tree — an edit after git add goes in, and git rm --cached is lost without an error"
  setup_test_env "$test_name"
  local ok=0

  new_repo later
  printf 'staged\n' >> "$R/mine.txt"; (cd "$R" && git add mine.txt)
  printf 'later\n' >> "$R/mine.txt"
  run_in "$R" git commit -q -m 'feat: which version' -- mine.txt
  rc_is 0 || ok=1
  run_in "$R" git show HEAD:mine.txt
  has "later" "the line written after git add is in the commit" || ok=1

  # git rm --cached, then a commit that names the path: no error, nothing left, still tracked.
  new_repo untrack_named
  (cd "$R" && git rm -q --cached theirs.txt)
  printf 'two\n' >> "$R/mine.txt"; (cd "$R" && git add mine.txt)
  run_in "$R" git commit -q -m 'chore: untrack' -- theirs.txt mine.txt
  rc_is 0 || ok=1
  OUT="$(committed "$R")"
  lacks "theirs.txt" "the deletion is not in the commit" || ok=1
  if [ -n "$(status_of "$R")" ]; then
    echo "  FAIL: git status should show nothing (that is why the loss goes unnoticed), got: $(status_of "$R")"
    ok=1
  fi
  run_in "$R" git ls-files theirs.txt
  has "theirs.txt" "the file is still tracked" || ok=1

  # The procedure of the supporting file: alone, without paths.
  new_repo untrack_alone
  (cd "$R" && git rm -q --cached theirs.txt)
  run_in "$R" git diff --cached --name-status
  if [ "$(printf '%s' "$OUT" | tr '\t' ' ')" != "D theirs.txt" ]; then
    echo "  FAIL: the deletion should be the only staged change, got: $OUT"
    ok=1
  fi
  run_in "$R" git commit -q -m 'chore: untrack'
  rc_is 0 || ok=1
  OUT="$(committed "$R")"
  has "D theirs.txt" || ok=1
  run_in "$R" git ls-files theirs.txt
  if [ -n "$OUT" ]; then
    echo "  FAIL: the file should not be tracked any more, git ls-files printed: $OUT"
    ok=1
  fi
  if [ ! -f "$R/theirs.txt" ]; then
    echo "  FAIL: the file itself should still be in the work tree"
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 11: numstat sees a deleted list item, the search for "-" lines does not ---
test_git_append_only() {
  local test_name="git: --numstat counts a deleted Markdown list item, and the search for lines that start with one '-' misses it"
  setup_test_env "$test_name"
  local ok=0 missed

  new_repo list
  printf -- '- a\n- b\n' > "$R/list.md"
  (cd "$R" && git add list.md && git commit -q -m 'docs: list' -- list.md)
  printf -- '- a\n' > "$R/list.md"
  printf 'three\n' >> "$R/mine.txt"
  (cd "$R" && git add list.md mine.txt)
  run_in "$R" git diff --cached --numstat -- list.md mine.txt
  OUT="$(printf '%s\n' "$OUT" | tr '\t' ' ')"
  has "0 1 list.md" "the deletion is in the second column" || ok=1
  has "1 0 mine.txt" "an append-only file has 0 in the second column" || ok=1

  missed="$(cd "$R" && git diff --cached -U0 -- list.md | grep -c '^-[^-]' || true)"
  if [ "$missed" != "0" ]; then
    echo "  FAIL: the old recipe was expected to miss the deleted list item (0 lines), got $missed"
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 15: the search for secrets in the added lines, run as the skill writes it ---
test_git_secret_search() {
  local test_name="git: the secret search of the form without the script finds the words in staged lines, misses an unnamed value, and does not show a binary file"
  setup_test_env "$test_name"
  local ok=0 stage list cmd hits

  # What the skill says: where the search is, and what its output is not.
  list="$(section "$SKILL" 'コミット前チェックリスト')" || ok=1
  assert_output_contains "$list" "- [ ] **機密情報（ファイルの名前で）**: 名前から中身が鍵・認証情報と分かるファイル" || ok=1
  stage="$(section "$SKILL" 'ステージと確認')" || ok=1
  assert_output_contains "$stage" "差分を読む代わりにはならない" || ok=1
  stage="$(section "$CASES" 'スクリプトを使えない回')" || ok=1
  assert_output_contains "$stage" "ヒットは、\`+++ \` で始まらない行である" || ok=1
  assert_output_contains "$stage" "行数の 2 列が \`-\` になるファイルがそれである" || ok=1

  # The command is taken from the skill, so the run below checks what is distributed.
  cmd="$(grep -F '  git diff --cached -U0 -- <paths> | grep -iE ' "$CASES" | head -1 | sed 's/^ *//' || true)"
  if [ -z "$cmd" ]; then
    echo "  FAIL: the search command is not in COMMIT_CASES.md"
    ok=1
  fi
  # The script searches for the same words.
  assert_output_contains "$cmd" "($(sed -n "s/^SECRET_WORDS='\(.*\)'$/\1/p" "$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh"))" || ok=1
  cmd="${cmd//<paths>/a.txt new.cfg key.bin}"

  new_repo secrets
  printf 'one\n' > "$R/a.txt"
  (cd "$R" && git add a.txt && git commit -q -m 'chore: a' -- a.txt)
  printf 'PASSWORD=hunter2\ndb_pass: hunter2\nurl = https://user:hunter2@example.com/\n' >> "$R/a.txt"
  printf 'aws_key = AKIAABCDEFGHIJKLMNOP\n-----BEGIN OPENSSH PRIVATE KEY-----\nplain\n' > "$R/new.cfg"
  printf 'x\0y' > "$R/key.bin"
  (cd "$R" && git add a.txt new.cfg key.bin)

  run_in "$R" bash -c "$cmd"
  rc_is 0 || ok=1
  has "+++ b/a.txt" "the file of a hit is named above it" || ok=1
  has "+PASSWORD=hunter2" "the word is found whatever its case" || ok=1
  has "+++ b/new.cfg" "a new file is searched once it is staged" || ok=1
  has "+aws_key = AKIAABCDEFGHIJKLMNOP" "an access key id is found by its form" || ok=1
  has "+-----BEGIN OPENSSH PRIVATE KEY-----" || ok=1
  lacks "db_pass" "a value under a shortened name is not found (the reason the diff is still read)" || ok=1
  lacks "user:hunter2@" "a credential inside a URL is not found (the reason the diff is still read)" || ok=1
  lacks "plain" "a line without a word is not shown" || ok=1
  lacks "key.bin" "a binary file is not in the output at all" || ok=1
  hits="$(printf '%s\n' "$OUT" | grep -vc '^+++ ' || true)"
  if [ "$hits" != "3" ]; then
    echo "  FAIL: want 3 hits (lines that do not start with '+++ '), got $hits"
    ok=1
  fi

  # ... and the binary file is the one whose line counts are '-'.
  run_in "$R" git diff --cached --numstat -- a.txt new.cfg key.bin
  OUT="$(printf '%s\n' "$OUT" | tr '\t' ' ')"
  has "- - key.bin" || ok=1
  has "3 0 a.txt" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 13: what git merge makes, and what stops it ---
test_git_merge() {
  local test_name="git: a fast-forward makes no commit, --no-ff --no-edit makes one with two parents and a subject only, and a staged change stops the merge and stays staged"
  setup_test_env "$test_name"
  local ok=0 before

  new_merge_repo ff
  run_in "$R" git merge -q side
  rc_is 0 || ok=1
  if [ "$(parents_of "$R")" != "1" ]; then
    echo "  FAIL: a fast-forward should leave a commit with one parent at HEAD, got $(parents_of "$R")"
    ok=1
  fi

  new_merge_repo noff
  run_in "$R" git merge -q --no-ff --no-edit side
  rc_is 0 || ok=1
  if [ "$(parents_of "$R")" != "2" ]; then
    echo "  FAIL: --no-ff should make a commit with two parents, got $(parents_of "$R")"
    ok=1
  fi
  run_in "$R" git log -1 --format=%s
  has "Merge branch 'side'" "the subject is the one git writes" || ok=1
  run_in "$R" git log -1 --format=%b
  if [ -n "$OUT" ]; then
    echo "  FAIL: the merge commit should have no body, got: $OUT"
    ok=1
  fi
  if [ -n "$(status_of "$R")" ]; then
    echo "  FAIL: nothing should be left after the merge, got: $(status_of "$R")"
    ok=1
  fi

  # Something is staged (another session, or one's own): the merge does not start.
  new_merge_repo staged
  printf 'two\n' >> "$R/theirs.txt"; (cd "$R" && git add theirs.txt)
  before="$(cd "$R" && git rev-parse HEAD)"
  run_in "$R" git merge -q --no-ff --no-edit side
  rc_is_not_0 || ok=1
  if [ "$(cd "$R" && git rev-parse HEAD)" != "$before" ]; then
    echo "  FAIL: no commit should have been made"
    ok=1
  fi
  OUT="$(status_of "$R")"
  has "M  theirs.txt;" "what was staged is still staged" || ok=1
  lacks "side.txt" "nothing of the other branch came in" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 13b: the tree of the merge tells whether it is what was tested ---
test_git_merge_tree() {
  local test_name="git: a merge has the tree of the branch it brought in, squashed or not, unless the base had moved on"
  setup_test_env "$test_name"
  local ok=0 how moved same

  for how in --no-ff --squash; do
    for moved in no yes; do
      new_merge_repo "tree$how-$moved"
      if [ "$moved" = yes ]; then
        printf 'on base\n' > "$R/base.txt"
        (cd "$R" && git add base.txt && git commit -q -m 'feat: base' -- base.txt)
      fi
      run_in "$R" git merge -q "$how" --no-edit side
      rc_is 0 || ok=1
      [ "$how" = --no-ff ] || (cd "$R" && git commit -q -m 'feat: squashed' -- side.txt)
      same=no
      [ "$(cd "$R" && git rev-parse 'side^{tree}')" != "$(cd "$R" && git rev-parse 'HEAD^{tree}')" ] || same=yes
      if [ "$same" = "$moved" ]; then
        echo "  FAIL: $how, base moved on: $moved — the two trees are the same: $same"
        ok=1
      fi
    done
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 14: a merge that stopped on a conflict ---
test_git_merge_conflict() {
  local test_name="git: after a conflict the commit takes no paths and --no-edit concludes it; what another session staged goes in, and --abort erases it"
  setup_test_env "$test_name"
  local ok=0 ed extra

  # An editor that leaves a trace and fails: who calls it is visible.
  ed="$TEST_HOME/editor.sh"
  printf '%s\n' '#!/bin/sh' "echo called >> '$TEST_HOME/editor.log'" 'exit 1' > "$ed"
  chmod +x "$ed"

  new_merge_repo conflict conflict
  run_in "$R" git merge --no-ff --no-edit side
  rc_is_not_0 || ok=1
  OUT="$(status_of "$R")"
  has "UU old.md;" "the conflicted file is unmerged" || ok=1
  if [ "$(parents_of "$R")" != "1" ]; then
    echo "  FAIL: no merge commit should exist yet"
    ok=1
  fi

  # Staged with the markers still in it: git takes it, --check names the lines.
  run_in "$R" git add old.md
  rc_is 0 || ok=1
  run_in "$R" git diff --cached --check -- old.md
  rc_is_not_0 || ok=1
  has "leftover conflict marker" || ok=1
  printf 'from base and side\n' > "$R/old.md"
  run_in "$R" git add old.md
  rc_is 0 || ok=1
  run_in "$R" git diff --cached --check -- old.md
  rc_is 0 || ok=1
  lacks "leftover conflict marker" || ok=1

  # The same words for the underline of a Markdown heading: a hit is read, not obeyed.
  printf 'Title\n=======\n' > "$R/heading.md"
  run_in "$R" git add heading.md
  rc_is 0 || ok=1
  run_in "$R" git diff --cached --check -- heading.md
  has "heading.md:2: leftover conflict marker" || ok=1
  (cd "$R" && git rm -q --cached heading.md && rm heading.md)

  # What is staged is what the other branch changed.
  extra="$(cd "$R" && comm -23 <(git diff --cached --name-only | sort) <(git diff --name-only HEAD...MERGE_HEAD | sort))"
  if [ -n "$extra" ]; then
    echo "  FAIL: nothing but the merge should be staged, extra: $extra"
    ok=1
  fi
  run_in "$R" git diff --name-status HEAD...MERGE_HEAD
  has "old.md" || ok=1
  has "side.txt" || ok=1

  # Paths are refused, with -m and with -F alike.
  run_in "$R" git commit -q -m 'merge' -- old.md side.txt
  rc_is_not_0 || ok=1
  has "cannot do a partial commit during a merge" || ok=1
  printf 'merge\n' > "$TEST_HOME/msg.txt"
  run_in "$R" git commit -q -F "$TEST_HOME/msg.txt" -- old.md
  rc_is_not_0 || ok=1
  has "cannot do a partial commit during a merge" || ok=1

  # Without --no-edit the editor is called, by `git commit` and by `git merge --continue`.
  run_in "$R" env GIT_EDITOR="$ed" git commit -q
  rc_is_not_0 || ok=1
  run_in "$R" env GIT_EDITOR="$ed" git merge --continue
  rc_is_not_0 || ok=1
  if [ "$(wc -l < "$TEST_HOME/editor.log" 2>/dev/null | tr -d ' ')" != "2" ]; then
    echo "  FAIL: the editor should have been called twice (git commit, git merge --continue)"
    ok=1
  fi
  if [ "$(parents_of "$R")" != "1" ]; then
    echo "  FAIL: neither of the two should have concluded the merge"
    ok=1
  fi

  # The recipe: no paths, --no-edit. The editor is not called, and the message is git's.
  run_in "$R" env GIT_EDITOR="$ed" git commit -q --no-edit
  rc_is 0 || ok=1
  if [ "$(wc -l < "$TEST_HOME/editor.log" | tr -d ' ')" != "2" ]; then
    echo "  FAIL: --no-edit should not call the editor"
    ok=1
  fi
  if [ "$(parents_of "$R")" != "2" ]; then
    echo "  FAIL: the merge commit should have two parents, got $(parents_of "$R")"
    ok=1
  fi
  run_in "$R" git log -1 --format=%s
  has "Merge branch 'side'" || ok=1
  run_in "$R" git log -1 --format=%b
  has "# Conflicts:" "the list of conflicted files stays in the body, as comment lines" || ok=1
  has "old.md" || ok=1
  run_in "$R" git show HEAD:old.md
  has "from base and side" || ok=1
  if [ -n "$(status_of "$R")" ]; then
    echo "  FAIL: nothing should be left after the merge is concluded, got: $(status_of "$R")"
    ok=1
  fi

  # Another session stages a file while the merge waits: the commit without paths takes it,
  # and the comparison with the other branch shows it first.
  new_merge_repo foreign_in conflict
  (cd "$R" && git merge -q --no-ff --no-edit side >/dev/null 2>&1) || true
  printf 'from base and side\n' > "$R/old.md"; (cd "$R" && git add old.md)
  printf 'two\n' >> "$R/theirs.txt";            (cd "$R" && git add theirs.txt)   # another session
  extra="$(cd "$R" && comm -23 <(git diff --cached --name-only | sort) <(git diff --name-only HEAD...MERGE_HEAD | sort))"
  if [ "$extra" != "theirs.txt" ]; then
    echo "  FAIL: the file that is staged and is not of the other branch should be theirs.txt, got: '$extra'"
    ok=1
  fi
  run_in "$R" git commit -q --no-edit
  rc_is 0 || ok=1
  run_in "$R" git show --name-only --format= --diff-merges=first-parent HEAD
  has "theirs.txt" "the file another session staged is in the merge commit" || ok=1

  # ... and --abort erases it, from the index and from the work tree, without an error.
  new_merge_repo foreign_abort conflict
  (cd "$R" && git merge -q --no-ff --no-edit side >/dev/null 2>&1) || true
  printf 'two\n' >> "$R/theirs.txt"; (cd "$R" && git add theirs.txt)               # another session
  run_in "$R" git merge --abort
  rc_is 0 || ok=1
  if [ "$(cat "$R/theirs.txt")" != "one" ]; then
    echo "  FAIL: --abort was expected to put theirs.txt back (that is the loss the skill warns of), got: $(cat "$R/theirs.txt")"
    ok=1
  fi
  if [ -n "$(status_of "$R")" ]; then
    echo "  FAIL: nothing should be left after --abort, got: $(status_of "$R")"
    ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 18: a file with long lines is read as a diff by character ---
test_git_long_lines() {
  local test_name="git: the character diff of the skill shows the changed characters of a long Japanese line, does not mark a change of line breaks, and needs a UTF-8 locale"
  setup_test_env "$test_name"
  local ok=0 stage cmd del utf8 marks

  stage="$(section "$SKILL" 'ステージと確認')" || ok=1
  assert_output_contains "$stage" "  - **1 行が長くて、どこが変わったかを読み取れないファイル**" || ok=1
  assert_output_contains "$stage" "節の全文を読むことでは代えない" || ok=1
  assert_output_contains "$stage" "\`stage --chars -- <paths>\` で、同じ内容を文字単位の差分で読む" || ok=1
  assert_output_contains "$stage" "**改行だけの変更には、\`+\` も \`-\` も付かない**" || ok=1
  assert_output_contains "$stage" "どちらも無いハンクは、\`--chars\` を付けない差分で読む" || ok=1
  stage="$(section "$CASES" 'スクリプトを使えない回')" || ok=1
  assert_output_contains "$stage" "\`--word-diff-regex=.\` を外さない" || ok=1
  assert_output_contains "$stage" "\`locale charmap\` が \`UTF-8\` を返す環境で実行する" || ok=1
  in_order "$stage" "  git diff --cached -- <paths>" "   git diff --cached --word-diff=porcelain" || ok=1

  # The commands are taken from the skills, so the runs below check what is distributed.
  cmd="$(grep -F 'git diff --cached --word-diff=porcelain ' "$CASES" | head -1 | sed 's/^ *//' || true)"
  cmd="${cmd//<paths>/long.md}"
  del="$(grep -oE 'git diff --word-diff[^`]* -- <file>' "$EDITING/DELETION_MOVE.md" | head -1 || true)"
  del="${del//<file>/long.md}"
  if [ -z "$cmd" ] || [ -z "$del" ]; then
    echo "  FAIL: the commands should be in COMMIT_CASES.md and DELETION_MOVE.md (got '$cmd', '$del')"
    ok=1
  fi

  # The names differ: C.UTF-8, C.utf8, en_US.UTF-8.
  utf8="$(locale -a 2>/dev/null | grep -iE '^(C|en_US)[.]utf-?8$' | head -1 || true)"
  if [ -z "$utf8" ]; then
    echo "  NOTE: no UTF-8 locale here — the runs are skipped"
    teardown_test_env
    record_result "$test_name" "$ok"
    return 0
  fi

  new_repo longlines
  printf '前の文は長いので、語あをここに書く。後ろの文も続く。\n' > "$R/long.md"
  (cd "$R" && git add long.md && git commit -q -m 'docs: long' -- long.md)
  printf '前の文は長いので、語いをここに書く。後ろの文も続く。\n' > "$R/long.md"

  # Not staged yet: the command of the editing skill.
  run_in "$R" env LC_ALL="$utf8" bash -c "$del"
  rc_is 0 || ok=1
  has "語[-あ-]{+い+}をここに書く" || ok=1

  (cd "$R" && git add long.md)
  run_in "$R" env LC_ALL="$utf8" bash -c "$cmd"
  rc_is 0 || ok=1
  marks="$(printf '%s\n' "$OUT" | grep -E '^[-+~]' | grep -vE '^(---|[+][+][+]) ' | tr '\n' '|')"
  if [ "$marks" != "-あ|+い|~|" ]; then
    echo "  FAIL: only the changed characters should be marked, got '$marks'"
    ok=1
  fi

  # Without the regular expression a line without spaces is one word.
  run_in "$R" env LC_ALL="$utf8" git diff --cached --word-diff=porcelain -U0 -- long.md
  has "-前の文は長いので、語あをここに書く。後ろの文も続く。" || ok=1
  has "+前の文は長いので、語いをここに書く。後ろの文も続く。" || ok=1

  # Outside UTF-8 a character is cut into bytes, and nothing says so.
  run_in "$R" env LC_ALL=C bash -c "$cmd"
  rc_is 0 || ok=1
  lacks "+い" "in the C locale the changed character is not shown whole" || ok=1

  # A line that was split: no mark here, both lines in the ordinary diff.
  (cd "$R" && git commit -q -m 'docs: long 2' -- long.md)
  printf '前の文は長いので、語いをここに書く。\n後ろの文も続く。\n' > "$R/long.md"
  (cd "$R" && git add long.md)
  run_in "$R" env LC_ALL="$utf8" bash -c "$cmd"
  has "@@ -1 +1,2 @@" "the hunk is there" || ok=1
  marks="$(printf '%s\n' "$OUT" | grep -E '^[-+]' | grep -vE '^(---|[+][+][+]) ' || true)"
  if [ -n "$marks" ]; then
    echo "  FAIL: a change of line breaks alone should have no mark, got '$marks'"
    ok=1
  fi
  run_in "$R" git diff --cached -- long.md
  has "+後ろの文も続く。" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run all tests ---
test_invoked_every_time
test_commit_form
test_stage_and_look
test_reference_scan
test_cases_table
test_cases_wording
test_request_range
test_docs_both_languages
test_git_pathless_commit
test_git_command_form
test_git_rename
test_git_worktree_version
test_git_append_only
test_git_secret_search
test_merge_wording
test_pull_request_wording
test_git_merge
test_git_merge_tree
test_git_merge_conflict
test_git_long_lines
print_results
