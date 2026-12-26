#!/bin/bash
# Tests for framework/bin/kaizen-git-state.sh, and for every script that asks
# it: a .git that git does not open is not "not a git repository".
# Usage: bash tests/test_git_state.sh
#
# Runs in isolated temp directories — does not affect the real environment.
# The states without a permission (a .git without HEAD, an owner that git does
# not trust) work for root as well; mode 000 is skipped there.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

BIN="$KAIZEN_CLI_DIR/framework/bin"
STATE="$BIN/kaizen-git-state.sh"

export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# --- Helpers ---

# run <command...> — sets OUT (stdout + stderr) and RC
run() {
  RC=0
  OUT=$("$@" 2>&1) || RC=$?
}

rc_is() {
  if [ "$RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: ${2:-exit code}: want $1, got $RC"
  sed 's/^/    | /' <<<"$OUT"
  return 1
}
has() { assert_output_contains "$OUT" "$1" "${2:-output should contain '$1'}"; }
hasnt() { assert_output_not_contains "$OUT" "$1" "${2:-output should not contain '$1'}"; }

# state <dir> <expected exit code> <label>
state() {
  run bash "$STATE" "$1"
  rc_is "$2" "$3" || return 1
  if [ "$2" -eq 2 ]; then
    has "/.git is there, but git does not open it" "$3: the reason names the .git" || return 1
    if [ "$(wc -l <<<"$OUT" | tr -d ' ')" -ne 1 ]; then echo "  FAIL: $3: the reason is one line"; return 1; fi
  elif [ -n "$OUT" ]; then
    echo "  FAIL: $3: nothing is printed, got: $OUT"
    return 1
  fi
}

make_repo() {
  mkdir -p "$1"
  git -C "$1" init -q
  git -C "$1" config commit.gpgsign false
  echo a > "$1/a.txt"
  git -C "$1" add a.txt
  git -C "$1" commit -q -m init
}

# close_git <dir> <how> / open_git <dir> — a .git that git does not open
close_git() {
  case "$2" in
    no-head) mv "$1/.git/HEAD" "$1/.git/HEAD.away" ;;
    mode-000) chmod 000 "$1/.git" ;;
  esac
}
open_git() {
  chmod 755 "$1/.git"
  if [ -f "$1/.git/HEAD.away" ]; then mv "$1/.git/HEAD.away" "$1/.git/HEAD"; fi
}

# ways — how a .git can be closed here (mode 000 means nothing to root)
ways() {
  echo no-head
  mkdir -p "$TEST_HOME/probe"
  chmod 000 "$TEST_HOME/probe"
  if [ ! -r "$TEST_HOME/probe" ]; then echo mode-000; fi
  chmod 755 "$TEST_HOME/probe"
}

# --- Test 1: the answers ---

test_states() {
  local test_name="git-state: a .git that git does not open is told apart from no .git"
  setup_test_env "$test_name"
  local ok=0 t="$TEST_HOME" way

  mkdir -p "$t/plain"
  make_repo "$t/repo"
  mkdir -p "$t/repo/sub/deep"
  state "$t/plain" 1 "no .git anywhere" || ok=1
  state "$t/repo" 0 "a repository" || ok=1
  state "$t/repo/sub/deep" 0 "below the top" || ok=1
  ln -s "$t/repo/sub" "$t/link"
  state "$t/link" 0 "through a symlink" || ok=1

  # A repository inside another one: git answers for the outer one, with exit 0.
  make_repo "$t/repo/inner"
  state "$t/repo/inner" 0 "a nested repository" || ok=1

  for way in $(ways); do
    close_git "$t/repo/inner" "$way"
    run git -C "$t/repo/inner" rev-parse --is-inside-work-tree
    rc_is 0 "premise ($way): git answers for the outer repository" || ok=1
    state "$t/repo/inner" 2 "nested, $way" || ok=1
    has "it answers for " "nested, $way: the reason says so" || ok=1
    open_git "$t/repo/inner"

    close_git "$t/repo" "$way"
    state "$t/repo" 2 "$way" || ok=1
    has "fatal: " "$way: what git said is passed on" || ok=1
    state "$t/repo/sub/deep" 2 "$way, below the top" || ok=1
    open_git "$t/repo"
  done
  state "$t/repo" 0 "opened again" || ok=1

  # Another owner: git refuses with other words, and the same exit code.
  run env GIT_TEST_ASSUME_DIFFERENT_OWNER=1 bash "$STATE" "$t/repo"
  rc_is 2 "another owner" || ok=1
  has "dubious ownership" || ok=1

  # A worktree: .git is a file. Without its repository it is not "no repository".
  git -C "$t/repo" worktree add -q "$t/tree" >/dev/null 2>&1
  state "$t/tree" 0 "a worktree" || ok=1
  mv "$t/repo" "$t/moved"
  state "$t/tree" 2 "a worktree whose repository is gone" || ok=1
  mv "$t/moved" "$t/repo"

  mkdir -p "$t/dangling" "$t/shared"
  ln -s nowhere "$t/dangling/.git"
  state "$t/dangling" 2 "a dangling .git" || ok=1
  ln -s "$t/repo/.git" "$t/shared/.git"
  state "$t/shared" 0 "a .git that is a symlink" || ok=1

  # What git opens, and leaves out for a reason of its own, is not closed.
  run env GIT_CEILING_DIRECTORIES="$(cd "$t/repo" && pwd -P)" bash "$STATE" "$t/repo/sub"
  rc_is 1 "GIT_CEILING_DIRECTORIES" || ok=1
  git init -q --bare "$t/bare.git"
  state "$t/bare.git" 1 "a bare repository has no work tree" || ok=1

  # A warning of git on the way is not part of the answer.
  run env GIT_TRACE=1 bash "$STATE" "$t/repo"
  rc_is 0 "git writes to stderr" || ok=1

  run bash "$STATE" "$t/not-there"
  rc_is 3 "no such directory" || ok=1
  run bash "$STATE"
  rc_is 3 "no argument" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: the scripts that ask ---

# setup_project — a project ($P) whose knowledge/ ($K) is registered and
# committed, with one mirror that is not.
setup_project() {
  setup_test_env "$1"
  K="$TEST_HOME/know"
  P="$TEST_HOME/proj"
  mkdir -p "$K/projects" "$K/meta" "$P/docs"
  cp "$KAIZEN_CLI_DIR/framework/templates/en/knowledge/projects/INDEX.md.template" "$K/projects/INDEX.md"
  echo "# Note" > "$K/meta/NOTE.md"
  printf -- '---\nproject:\n  id: "demo"\n  name: "Demo"\n  status: planning\n  created: "2026-01-01"\n  updated: "2026-01-01"\n---\n\n# Demo\n' > "$P/docs/PROJECT_SUMMARY.md"
  printf '# Learnings\n\n### First lesson\n' > "$P/docs/LEARNINGS.md"
  ln -s "$K" "$P/knowledge"
  bash "$BIN/kaizen-registry.sh" register "$K" "$P" >/dev/null
  bash "$BIN/kaizen-registry.sh" sync-index "$K" >/dev/null
  make_repo "$K"
  make_repo "$P"
  git -C "$K" add -A
  git -C "$K" commit -q -m base
  git -C "$P" add docs
  git -C "$P" commit -q -m base
  echo "only in the mirror" >> "$K/projects/details/demo.md"
}

files_of() { (cd "$K" && find . -path ./.git -prune -o -type f -exec cksum {} + | sort); }

test_registry_and_commit() {
  local test_name="registry, knowledge-commit, unregister: nothing is written or removed, and nothing is called committed or clean"
  setup_project "$test_name"
  local ok=0 way before sub
  before="$(files_of)"

  for way in $(ways); do
    close_git "$K" "$way"
    (
      ok=0
      cd "$P"
      run bash "$BIN/kaizen-registry.sh" status knowledge
      rc_is 3 "$way: status" || ok=1
      has "/.git is there, but git does not open it" "$way: status says why" || ok=1
      hasnt "uncommitted=0" "$way: status" || ok=1
      hasnt "not a git repository, so" "$way: status" || ok=1
      for sub in "register knowledge" "sync-index knowledge" "sync knowledge" "sync knowledge . --overwrite-mirror"; do
        # shellcheck disable=SC2086
        run bash "$BIN/kaizen-registry.sh" $sub
        rc_is 1 "$way: $sub" || ok=1
        has "status=error" "$way: $sub" || ok=1
        has "/.git is there, but git does not open it" "$way: $sub says why" || ok=1
        hasnt "status=synced" "$way: $sub" || ok=1
      done
      run bash "$BIN/kaizen-unregister.sh" execute knowledge demo
      rc_is 1 "$way: unregister" || ok=1
      has "git does not open it" "$way: unregister says why" || ok=1

      run bash "$BIN/kaizen-knowledge-commit.sh" -m "x" -- knowledge/projects/details/demo.md
      rc_is 2 "$way: knowledge-commit" || ok=1
      has "status=error" "$way: knowledge-commit" || ok=1
      has "git: " "$way: knowledge-commit says why" || ok=1
      hasnt "skipped" "$way: knowledge-commit" || ok=1
      exit "$ok"
    ) || ok=1
    open_git "$K"
  done
  if [ "$(files_of)" != "$before" ]; then echo "  FAIL: a file of the registry changed"; ok=1; fi

  # Without any .git it is still "not a git repository", and no error.
  mv "$K/.git" "$TEST_HOME/away"
  run bash "$BIN/kaizen-registry.sh" status "$K" "$P"
  rc_is 1 "no .git: status" || ok=1
  has "the knowledge directory is not a git repository" || ok=1
  run bash "$BIN/kaizen-knowledge-commit.sh" --knowledge "$K" -m "x" -- "$K/meta/NOTE.md"
  rc_is 0 "no .git: knowledge-commit" || ok=1
  has "reason=not a git repository" || ok=1
  run bash "$BIN/kaizen-registry.sh" sync "$K" "$P"
  rc_is 0 "no .git: sync" || ok=1
  has "commit=skipped (not a git repository)" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# git opens the repository, and `git status` fails: that is not "nothing" either.
test_status_fails() {
  local test_name="registry, knowledge-commit: a git status that fails is not 'nothing uncommitted'"
  setup_project "$test_name"
  local ok=0
  echo "not an index" > "$K/.git/index"
  run bash "$STATE" "$K"
  rc_is 0 "premise: the repository opens" || ok=1
  run bash "$BIN/kaizen-registry.sh" status "$K" "$P"
  rc_is 3 "status" || ok=1
  has "uncommitted=unknown" || ok=1
  hasnt "uncommitted=0" || ok=1
  run bash "$BIN/kaizen-registry.sh" sync-index "$K"
  has "warning: git status failed in the registry" || ok=1
  run bash "$BIN/kaizen-knowledge-commit.sh" --knowledge "$K" -m "x" -- "$K/meta/NOTE.md"
  rc_is 2 "knowledge-commit" || ok=1
  has "other_changes=not counted (git status failed)" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

test_readers() {
  local test_name="learnings-inventory, check-knowledge, search, init: say that the repository cannot be read"
  setup_project "$test_name"
  local ok=0 way

  for way in $(ways); do
    close_git "$K" "$way"
    run bash "$BIN/kaizen-learnings-inventory.sh" --file "$P/docs/LEARNINGS.md" --knowledge "$K"
    has "knowledge_head=unknown" "$way" || ok=1
    has "scope=full" "$way" || ok=1
    has "scope_reason=git cannot read the repository of the knowledge directory" "$way" || ok=1
    has "warning: the repository of the knowledge directory cannot be read" "$way" || ok=1
    has "new_entries=0 " "$way: the project's own repository is read" || ok=1
    hasnt "not a git repository, so" "$way: inventory" || ok=1

    run env KAIZEN_KNOWLEDGE_DIR="$K" bash "$BIN/kaizen-check-knowledge.sh"
    rc_is 2 "$way: check-knowledge" || ok=1
    has "footer line (git cannot read the repository)" "$way" || ok=1
    has "not run (git cannot read the repository)" "$way" || ok=1
    has "**git not read**: " "$way" || ok=1
    hasnt "(not a git repository)" "$way: check-knowledge" || ok=1
    assert_output_contains "$(tail -n 1 <<<"$OUT")" "dates and changes from git" "$way: the last line" || ok=1
    run env KAIZEN_KNOWLEDGE_DIR="$K" bash "$BIN/kaizen-check-knowledge.sh" --links-only
    hasnt "git not read" "$way: the links need no git" || ok=1

    run bash -c 'cd "$1" && bash "$2" lesson' _ "$P" "$BIN/kaizen-search-knowledge.sh"
    has "[S] not checked: the repository of the knowledge directory cannot be read" "$way" || ok=1

    run env KAIZEN_KNOWLEDGE_DIR="$K" bash "$BIN/kaizen-init.sh" verify
    rc_is 0 "$way: verify" || ok=1
    has "knowledge_git=unknown" "$way" || ok=1
    has "knowledge_git_reason=" "$way" || ok=1
    open_git "$K"
  done
  run env KAIZEN_KNOWLEDGE_DIR="$K" bash "$BIN/kaizen-init.sh" verify
  has "knowledge_git=yes" || ok=1
  hasnt "knowledge_git_reason=" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

test_project_side() {
  local test_name="learnings-inventory, init, ref-grep: a project whose .git cannot be read is not one without git"
  setup_project "$test_name"
  local ok=0 way

  for way in $(ways); do
    close_git "$P" "$way"
    run bash "$BIN/kaizen-learnings-inventory.sh" --file "$P/docs/LEARNINGS.md" --knowledge "$K"
    has "new_entries=unknown (git cannot read the repository of the lessons file)" "$way" || ok=1
    has "warning: the repository of $P/docs/LEARNINGS.md cannot be read" "$way" || ok=1
    has "knowledge_head=knowledge@" "$way: the knowledge repository is read" || ok=1

    run bash "$BIN/kaizen-init.sh" check-ignore "$P"
    rc_is 3 "$way: check-ignore" || ok=1
    has "error=the project's repository cannot be read" "$way" || ok=1
    hasnt "repo=no" "$way" || ok=1
    run bash "$BIN/kaizen-init.sh" add-ignore "$P"
    rc_is 3 "$way: add-ignore" || ok=1
    assert_file_not_exists "$P/.gitignore" "$way: nothing is written" || ok=1

    if command -v python3 >/dev/null 2>&1; then
      run python3 "$BIN/kaizen-ref-grep.py" --project "$P"
      rc_is 2 "$way: ref-grep" || ok=1
      has "error=the repository of the project cannot be read" "$way" || ok=1
      has "status=incomplete" "$way" || ok=1
      hasnt "status=skipped" "$way" || ok=1
    fi
    open_git "$P"
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: one place decides ---

test_one_place() {
  local test_name="git-state: no other script reads the exit code of rev-parse as 'not a git repository'"
  setup_test_env "$test_name"
  local ok=0 found
  found="$(grep -l -e 'rev-parse --is-inside-work-tree' "$BIN"/*)" || true
  if [ "$found" != "$STATE" ]; then
    echo "  FAIL: only kaizen-git-state.sh asks git that question, found in: $found"
    ok=1
  fi
  record_result "$test_name" "$ok"
  teardown_test_env
}

echo "=== kaizen-git-state.sh tests ==="
echo ""
test_states
test_registry_and_commit
test_status_fails
test_readers
test_project_side
test_one_place
print_results
