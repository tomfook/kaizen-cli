#!/bin/bash
# Tests for Step 1.6 of the init skill: a project that lost docs/PROJECT_SUMMARY.md
# while the registry still has its mirror.
# Usage: bash tests/test_kaizen_init_restore.sh
#
# The commands are taken out of SKILL.md and run as they are written there, in a
# throwaway project. What Claude answers or asks is not run: for that, only the
# wording of the branch is held.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

INIT_SKILL="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-init-project/SKILL.md"
EXTRACT="$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh"
REGISTRY="$KAIZEN_CLI_DIR/framework/bin/kaizen-registry.sh"
RESTORE_HEADING='1.6 レジストリに写しだけが残っていれば、復元するかを確認する'

section() { bash "$EXTRACT" "$INIT_SKILL" "$1"; }

# code_block <n> — the n-th code block of Step 1.6, without its indentation
code_block() {
  section "$RESTORE_HEADING" | awk -v n="$1" '
    /^ *```/ { inside = !inside; if (inside) k++; next }
    inside && k == n { sub(/^   /, ""); print }'
}

# A registered project with real text in both mirrors, all of it committed; the
# project directory has only the knowledge link left.
setup_lost_project() {
  setup_test_env "$1"
  REG="$TEST_KNOWLEDGE_DIR/default"
  PROJ="$TEST_HOME/demo"
  mkdir -p "$REG/projects/details" "$REG/projects/learnings" "$PROJ"
  cat > "$REG/projects/details/demo.md" <<'DOC'
---
project:
  id: "demo"
  name: "Demo Project"
  status: developing
  created: "2026-01-01"
---

# Demo Project

## Purpose

Text that exists nowhere else.
DOC
  cat > "$REG/projects/learnings/demo.md" <<'DOC'
# Lessons

## Pitfalls

### 2026-01-02: A lesson that exists nowhere else

- Do not lose it
DOC
  git -C "$TEST_KNOWLEDGE_DIR" init -q
  git -C "$TEST_KNOWLEDGE_DIR" add default/projects
  git -C "$TEST_KNOWLEDGE_DIR" commit -q -m init
  ln -s "$REG" "$PROJ/knowledge"
}

# run_block <n> — run the n-th block of Step 1.6 in the project; sets OUT and RC
run_block() {
  local code
  code="$(code_block "$1")"
  RC=0
  OUT="$(cd "$PROJ" && KAIZEN_CLI_DIR="$KAIZEN_CLI_DIR" PROJECT_ID=demo bash -euc "$code" 2>&1)" || RC=$?
}

register() { OUT="$(cd "$PROJ" && bash "$REGISTRY" register knowledge --expect-id demo 2>&1)" || true; }

same() {
  if ! cmp -s "$1" "$2"; then echo "  FAIL: $3"; return 1; fi
}

registry_clean() {
  local st
  st="$(git -C "$TEST_KNOWLEDGE_DIR" status --porcelain)"
  if [ -n "$st" ]; then echo "  FAIL: $1"; echo "$st"; return 1; fi
}

test_check_reports_and_writes_nothing() {
  local test_name="step 1.6: the check finds the lost source and writes nothing"
  setup_lost_project "$test_name"
  local ok=0
  assert_output_contains "$(code_block 1)" "kaizen-registry.sh\" status knowledge" "the first command is the check" || ok=1
  run_block 1
  assert_output_contains "$OUT" "source_lost=projects/details/demo.md" "the mirror is named" || ok=1
  registry_clean "the check must not write to the registry" || ok=1
  if [ -e "$PROJ/docs" ]; then echo "  FAIL: the check must not create docs/"; ok=1; fi
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_check_is_silent_elsewhere() {
  local test_name="step 1.6: no source_lost for a new project, a fresh clone, or one with its docs"
  setup_lost_project "$test_name"
  local ok=0
  # Only docs/, no knowledge link (a fresh clone).
  rm "$PROJ/knowledge"
  mkdir "$PROJ/docs"
  cp "$REG/projects/details/demo.md" "$PROJ/docs/PROJECT_SUMMARY.md"
  run_block 1
  assert_output_contains "$OUT" "[kaizen-registry-status]" "the check ran" || ok=1
  assert_output_not_contains "$OUT" "source_lost=" "a fresh clone" || ok=1
  # Both there.
  ln -s "$REG" "$PROJ/knowledge"
  run_block 1
  assert_output_contains "$OUT" "details=match" "the check ran" || ok=1
  assert_output_not_contains "$OUT" "source_lost=" "a project with its docs" || ok=1
  # Never registered.
  rm -r "$PROJ/docs" "$REG/projects/details/demo.md"
  run_block 1
  assert_output_contains "$OUT" "status=error" "the check ran" || ok=1
  assert_output_not_contains "$OUT" "source_lost=" "a project without a mirror" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_check_that_cannot_look() {
  local test_name="step 1.6: a registry that cannot be read is not a registry without a mirror"
  setup_lost_project "$test_name"
  local ok=0 d s
  chmod 000 "$REG/projects/details"
  if [ -r "$REG/projects/details" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
    chmod 755 "$REG/projects/details"
  else
    chmod 755 "$REG/projects/details"
    for d in "$REG/projects/details" "$REG/projects" "$REG"; do
      chmod 000 "$d"
      run_block 1
      chmod 755 "$d"
      assert_output_contains "$OUT" "source_lost=unknown" "${d#"$TEST_HOME"/}" || ok=1
      assert_output_contains "$OUT" "cannot be read" "${d#"$TEST_HOME"/}: the reason" || ok=1
    done
  fi
  # The skill has a branch for it, and that branch writes nothing.
  s="$(section "$RESTORE_HEADING")"
  assert_output_contains "$s" '`source_lost=unknown` がある → 写しが残っているかを判定できていない。`error=` の内容をユーザーに表示して終了する' || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_restore_gives_back_both_files() {
  local test_name="step 1.6: restoring gives back both files, and registering changes nothing"
  setup_lost_project "$test_name"
  local ok=0
  run_block 2
  if [ "$RC" -ne 0 ]; then echo "  FAIL: the restore failed: $OUT"; ok=1; fi
  same "$PROJ/docs/PROJECT_SUMMARY.md" "$REG/projects/details/demo.md" "the summary should equal the mirror" || ok=1
  same "$PROJ/docs/LEARNINGS.md" "$REG/projects/learnings/demo.md" "the lessons should equal the mirror" || ok=1
  register
  assert_output_contains "$OUT" "details=unchanged" "register finds the same summary" || ok=1
  assert_output_contains "$OUT" "learnings=unchanged" "register finds the same lessons" || ok=1
  registry_clean "the registry should be as it was" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_restore_keeps_what_is_there() {
  local test_name="step 1.6: restoring keeps an existing LEARNINGS.md, and needs no mirror of it"
  setup_lost_project "$test_name"
  local ok=0
  mkdir "$PROJ/docs"
  echo "newer than the mirror" > "$PROJ/docs/LEARNINGS.md"
  run_block 2
  if [ "$RC" -ne 0 ]; then echo "  FAIL: the restore failed: $OUT"; ok=1; fi
  assert_file_contains "$PROJ/docs/LEARNINGS.md" "newer than the mirror" || ok=1
  same "$PROJ/docs/PROJECT_SUMMARY.md" "$REG/projects/details/demo.md" "the summary should equal the mirror" || ok=1

  rm -r "$PROJ/docs" "$REG/projects/learnings/demo.md"
  run_block 2
  if [ "$RC" -ne 0 ]; then echo "  FAIL: without a mirror of the lessons: $OUT"; ok=1; fi
  assert_file_exists "$PROJ/docs/PROJECT_SUMMARY.md" || ok=1
  assert_file_not_exists "$PROJ/docs/LEARNINGS.md" "left to Step 8" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

# Why the skill has to ask: what it says about register is true.
test_templates_would_replace_the_mirrors() {
  local test_name="step 1.6: files made from the templates replace both committed mirrors"
  setup_lost_project "$test_name"
  local ok=0 t="$KAIZEN_CLI_DIR/framework/templates/en/docs"
  mkdir "$PROJ/docs"
  sed 's/{{PROJECT_ID}}/demo/' "$t/PROJECT_SUMMARY.md.template" > "$PROJ/docs/PROJECT_SUMMARY.md"
  cp "$t/LEARNINGS.md.template" "$PROJ/docs/LEARNINGS.md"
  register
  assert_output_contains "$OUT" "details=updated" "register does not stop for the summary" || ok=1
  assert_output_contains "$OUT" "learnings=updated" "nor for the lessons" || ok=1
  assert_output_contains "$OUT" "status=ok" "and reports success" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_skill_asks_before_it_writes() {
  local test_name="init skill: the choice comes before any write, and Step 3 has no silent way through"
  setup_test_env "$test_name"
  local ok=0 s q
  s="$(section "$RESTORE_HEADING")"
  assert_output_contains "$s" '**答えを得るまで、何も書き込まない**' "nothing is written before the answer" || ok=1
  assert_output_contains "$s" '1. **写しから復元する**（推奨）' "the first choice" || ok=1
  assert_output_contains "$s" '2. **新しく作る**' "the second choice" || ok=1
  assert_output_contains "$s" '**Step 3（質問）・Step 4（リンクは既にある）・Step 7（復元した）は行わない**' "what a restore skips" || ok=1
  if [ "$(grep -c '^ *```bash' <<<"$s")" -ne 2 ]; then
    echo "  FAIL: Step 1.6 should have two commands: the check, and the restore after the answer"
    ok=1
  fi
  # The check, the question, the restore: in this order.
  if [ "$(grep -oE 'status knowledge|答えを得るまで|^ *cp "knowledge/projects/details' <<<"$s" | sed 's/^ *//' | tr '\n' '|')" != 'status knowledge|答えを得るまで|cp "knowledge/projects/details|' ]; then
    echo "  FAIL: the question should stand between the check and the restore"
    ok=1
  fi

  q="$(section '3. ユーザーへの質問')"
  assert_output_contains "$q" 'Step 1.6 で「新しく作る」が選ばれ、レジストリと ID がそこで示した写しのもの' "the only way on without a question" || ok=1
  assert_output_contains "$q" '質問を省かない' "a re-run is no reason to skip it" || ok=1
  assert_output_contains "$q" '**写しから復元する**（`docs/PROJECT_SUMMARY.md` が無いときだけ示す）' "an id other than the directory name" || ok=1
  assert_output_not_contains "$q" 'プロンプトなしで続行' "no silent branch" || ok=1
  assert_output_not_contains "$q" 'readlink' "the link alone decides nothing" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

echo "=== init skill: restore from the mirror ==="
echo ""

test_check_reports_and_writes_nothing
test_check_is_silent_elsewhere
test_check_that_cannot_look
test_restore_gives_back_both_files
test_restore_keeps_what_is_there
test_templates_would_replace_the_mirrors
test_skill_asks_before_it_writes

print_results
