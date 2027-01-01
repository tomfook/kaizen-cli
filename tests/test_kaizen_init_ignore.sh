#!/bin/bash
# Tests for the check-ignore / add-ignore subcommands of framework/bin/kaizen-init.sh,
# and for what a project's repository says about knowledge/ to someone who has none.
# Usage: bash tests/test_kaizen_init_ignore.sh
#
# The outcome is read from git itself (what `git add -A` stages), not from the
# text of .gitignore.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

INIT="$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh"
INIT_SKILL="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-init-project/SKILL.md"
UPDATE_SKILL="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
TEMPLATES="$KAIZEN_CLI_DIR/framework/templates"
COPY=".claude/skills/kaizen-reflect-learning"

# setup_project <name> [git] — a project with its links, a git repository if asked
setup_project() {
  setup_test_env "$1"
  P="$TEST_HOME/project"
  mkdir -p "$P" "$TEST_KNOWLEDGE_DIR/default"
  # The developer's global ignore file must not decide a test.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 XDG_CONFIG_HOME="$TEST_HOME/xdg"
  ln -s "$TEST_KNOWLEDGE_DIR/default" "$P/knowledge"
  bash "$INIT" sync-links "$P" >/dev/null
  if [ "${2:-}" = "git" ]; then git -C "$P" init -q; fi
}

run() {
  RC=0
  OUT=$(bash "$INIT" "$@" 2>&1) || RC=$?
}

rc() {
  if [ "$RC" -ne "$1" ]; then
    echo "  FAIL: exit code should be $1, got $RC ($2)"
    echo "$OUT" | sed 's/^/    | /'
    return 1
  fi
}

# staged_links — symlinks that `git add -A` puts into the index
staged_links() {
  git -C "$P" add -A
  git -C "$P" ls-files -s | grep '^120000 ' | cut -f 2- || true
}

# unstage_all — empty the index; the files stay
unstage_all() {
  git -C "$P" read-tree --empty
}

# make_copy — a customized copy under a distributed name
make_copy() {
  unlink "${P:?}/${COPY:?}"
  mkdir "$P/$COPY"
  echo mine > "$P/$COPY/SKILL.md"
}

test_add_keeps_links_out_of_a_commit() {
  local test_name="add-ignore: git add -A stages no link afterwards; it did before; the second run changes nothing"
  setup_project "$test_name" git
  local ok=0 before
  if [ -z "$(staged_links)" ]; then echo "  FAIL: without the lines the links should be staged"; ok=1; fi
  unstage_all

  run check-ignore "$P"
  rc 1 "lines are missing" || ok=1
  assert_output_contains "$OUT" "status=drift" "drift" || ok=1
  if [ "$(grep -c '^missing: ' <<<"$OUT")" -ne 4 ]; then echo "  FAIL: four lines should be missing"; ok=1; fi
  assert_file_not_exists "$P/.gitignore" "check-ignore writes nothing" || ok=1

  run add-ignore "$P"
  rc 0 "added" || ok=1
  assert_output_contains "$OUT" "status=added" "added" || ok=1
  if [ -n "$(staged_links)" ]; then echo "  FAIL: a link is still staged: $(staged_links)"; ok=1; fi

  before="$(cat "$P/.gitignore")"
  run add-ignore "$P"
  rc 0 "nothing to add" || ok=1
  assert_output_contains "$OUT" "status=unchanged" "idempotent" || ok=1
  if [ "$before" != "$(cat "$P/.gitignore")" ]; then echo "  FAIL: the second run changed .gitignore"; ok=1; fi
  run check-ignore "$P"
  rc 0 "clean" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_existing_lines() {
  local test_name="check-ignore: git decides — /knowledge/ does not count, /.claude/ covers three; the file is only appended to"
  setup_project "$test_name" git
  local ok=0
  printf '/.claude/\n/knowledge/' > "$P/.gitignore"   # no newline at the end
  run check-ignore "$P"
  rc 1 "the link is not covered" || ok=1
  if [ "$(grep '^missing: ' <<<"$OUT")" != "missing: /knowledge" ]; then
    echo "  FAIL: only /knowledge should be missing"; echo "$OUT" | sed 's/^/    | /'; ok=1
  fi
  run add-ignore "$P"
  rc 0 "added" || ok=1
  if [ "$(head -2 "$P/.gitignore")" != "$(printf '/.claude/\n/knowledge/')" ]; then
    echo "  FAIL: the existing lines should stay as they are"; ok=1
  fi
  if [ -n "$(staged_links)" ]; then echo "  FAIL: a link is still staged"; ok=1; fi
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_customized_copy() {
  local test_name="add-ignore: a customized copy can be committed before and after; one already ignored is named"
  setup_project "$test_name" git
  local ok=0
  make_copy
  run add-ignore "$P"
  rc 0 "added" || ok=1
  assert_output_contains "$OUT" "added: !/$COPY" "the copy is kept visible" || ok=1
  if [ -n "$(staged_links)" ]; then echo "  FAIL: a link is staged"; ok=1; fi
  if [ -z "$(git -C "$P" ls-files -- "$COPY/SKILL.md")" ]; then echo "  FAIL: the copy should be staged"; ok=1; fi

  unstage_all
  echo '/.claude/skills/kaizen-*' >> "$P/.gitignore"
  run check-ignore "$P"
  rc 0 "a hidden copy is information, not drift" || ok=1
  assert_output_contains "$OUT" "hidden: skills/kaizen-reflect-learning" "the hidden copy is named" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_tracked_link() {
  local test_name="check-ignore: a link that is tracked already is reported even when the lines are there"
  setup_project "$test_name" git
  local ok=0
  git -C "$P" add knowledge
  run add-ignore "$P"
  rc 0 "the lines are written" || ok=1
  assert_output_contains "$OUT" "tracked: knowledge" "add-ignore names it" || ok=1
  run check-ignore "$P"
  rc 1 "still drift" || ok=1
  assert_output_contains "$OUT" "tracked: knowledge" "check-ignore names it" || ok=1
  assert_output_not_contains "$OUT" "missing:" "no line is missing" || ok=1
  git -C "$P" rm -q --cached -- knowledge
  run check-ignore "$P"
  rc 0 "clean after the command the skill shows" || ok=1
  if [ ! -L "$P/knowledge" ]; then echo "  FAIL: the link itself should still be there"; ok=1; fi
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_before_git_init() {
  local test_name="add-ignore: works before git init, and leaves no repository and no temporary directory behind"
  setup_project "$test_name"
  local ok=0
  mkdir "$TEST_HOME/tmp"
  export TMPDIR="$TEST_HOME/tmp"
  run add-ignore "$P"
  unset TMPDIR
  rc 0 "added" || ok=1
  assert_output_contains "$OUT" "repo=no" "said to be no repository" || ok=1
  assert_file_not_exists "$P/.git" "no repository is created" || ok=1
  if [ -n "$(ls -A "$TEST_HOME/tmp")" ]; then echo "  FAIL: a temporary directory was left"; ok=1; fi
  git -C "$P" init -q
  if [ -n "$(staged_links)" ]; then echo "  FAIL: a link is staged after git init"; ok=1; fi
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_real_knowledge_directory() {
  local test_name="check-ignore: a real directory called knowledge is not ours to ignore"
  setup_project "$test_name" git
  local ok=0
  unlink "${P:?}/knowledge"
  mkdir "$P/knowledge"
  run check-ignore "$P"
  rc 1 "the other lines are missing" || ok=1
  assert_output_not_contains "$OUT" "missing: /knowledge" "the directory is left alone" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_cannot_determine() {
  local test_name="check-ignore: what could not be judged is an error, never clean; a write that failed is said"
  setup_project "$test_name" git
  local ok=0
  run check-ignore "$TEST_HOME/none"
  rc 3 "no such project" || ok=1
  run check-ignore "$P" extra
  rc 2 "usage" || ok=1

  # .claude/skills as one link to a directory: git refuses paths beyond a symlink.
  mv "$P/.claude/skills" "$TEST_HOME/skills"
  ln -s "$TEST_HOME/skills" "$P/.claude/skills"
  run check-ignore "$P"
  rc 3 "git refused" || ok=1
  assert_output_contains "$OUT" "status=error" "error" || ok=1
  unlink "${P:?}/.claude/skills"
  mv "$TEST_HOME/skills" "$P/.claude/skills"

  mkdir "$P/.gitignore"   # cannot be appended to, whoever runs the test
  run add-ignore "$P"
  rc 1 "not written" || ok=1
  assert_output_contains "$OUT" "status=error" "error" || ok=1
  assert_output_not_contains "$OUT" "added:" "nothing was added" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_skill_asks_before_it_appends() {
  local test_name="init skill: Step 5.5 asks before add-ignore, and a restore goes through it"
  setup_test_env "$test_name"
  local ok=0 s r
  s="$(bash "$EXTRACT" "$INIT_SKILL" '5.5 リンクを `.gitignore` で除外する')" || ok=1
  if [ "$(grep -oE 'kaizen-init.sh" (check|add)-ignore|追記してよいかを聞く' <<<"$s" | sed 's/.*" //' | tr '\n' '|')" != 'check-ignore|追記してよいかを聞く|add-ignore|' ]; then
    echo "  FAIL: the question should stand between the check and the append"; ok=1
  fi
  r="$(bash "$EXTRACT" "$INIT_SKILL" '1.6 レジストリに写しだけが残っていれば、復元するかを確認する')" || ok=1
  assert_output_contains "$r" 'Step 2 → 5 → 5.5 → 6' "a restore checks it too" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_templates_explain_knowledge() {
  local test_name="templates: a clone without knowledge/ is told what it is (both languages), also by the section that is appended"
  setup_test_env "$test_name"
  local ok=0 en ja
  en="$(bash "$EXTRACT" --subtree "$TEMPLATES/en/CLAUDE.md.template" 'Reference Documentation')" || ok=1
  ja="$(bash "$EXTRACT" --subtree "$TEMPLATES/ja/CLAUDE.md.template" 'リファレンスドキュメント')" || ok=1
  assert_output_contains "$en" 'is not part of this repository' "en: CLAUDE.md" || ok=1
  assert_output_contains "$en" 'states the point itself' "en: the rule for references" || ok=1
  assert_output_contains "$ja" 'このリポジトリには含まれない' "ja: CLAUDE.md" || ok=1
  assert_output_contains "$ja" '要点をその場に書き' "ja: the rule for references" || ok=1
  assert_file_contains "$TEMPLATES/en/docs/LEARNINGS.md.template" '`knowledge/` is not in this repository' "en: LEARNINGS" || ok=1
  assert_file_contains "$TEMPLATES/ja/docs/LEARNINGS.md.template" '`knowledge/` はこのリポジトリに含まれない' "ja: LEARNINGS" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_no_pointer_only_entries() {
  local test_name="update-docs: neither a duplicate nor a graduated lesson leaves a pointer without its body"
  setup_test_env "$test_name"
  local ok=0 s d
  s="$(bash "$EXTRACT" "$UPDATE_SKILL" 'Step 2: 作業履歴から更新候補を抽出')" || ok=1
  d="$(bash "$EXTRACT" "$(dirname "$UPDATE_SKILL")/CASES.md" '新規教訓の重複チェック')" || ok=1
  assert_output_contains "$(grep -F '| **完全重複** |' <<<"$d")" '参照だけの行も書かない' "a full duplicate" || ok=1
  assert_output_contains "$(grep -F '| 卒業 | エントリを削除する' <<<"$s")" '本文はそのままにして' "a graduated entry that stays" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

echo "=== kaizen-init.sh check-ignore / add-ignore tests ==="
echo ""

test_add_keeps_links_out_of_a_commit
test_existing_lines
test_customized_copy
test_tracked_link
test_before_git_init
test_real_knowledge_directory
test_cannot_determine
test_skill_asks_before_it_appends
test_templates_explain_knowledge
test_no_pointer_only_entries

print_results
