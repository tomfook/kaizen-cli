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
# Run from a hook, the tests would otherwise ask about that repository.
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE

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

# --- Test 2: GIT_DIR, as a hook of a worktree has it ---

# with_git_dir <GIT_DIR> <dir> <expected exit code> <label> [<VAR=value>...]
with_git_dir() {
  local value="$1" dir="$2" want="$3" label="GIT_DIR: $4"
  shift 4
  run env GIT_DIR="$value" ${1+"$@"} bash "$STATE" "$dir"
  rc_is "$want" "$label" || return 1
  if [ "$want" -eq 2 ]; then
    if [ -z "$OUT" ] || [ "$(wc -l <<<"$OUT" | tr -d ' ')" -ne 1 ]; then
      echo "  FAIL: $label: the reason is one line, got: $OUT"
      return 1
    fi
  elif [ -n "$OUT" ]; then
    echo "  FAIL: $label: nothing is printed, got: $OUT"
    return 1
  fi
}

test_git_dir() {
  local test_name="git-state: with GIT_DIR, a failure of git and an answer about another repository cannot be told"
  setup_test_env "$test_name"
  local ok=0 t way
  t="$(cd "$TEST_HOME" && pwd -P)"
  mkdir -p "$t/plain"
  make_repo "$t/repo"
  mkdir -p "$t/repo/sub"
  make_repo "$t/other"
  git init -q --bare "$t/bare.git"
  git -C "$t/repo" worktree add -q "$t/tree" >/dev/null 2>&1

  with_git_dir "$t/repo/.git" "$t/repo" 0 "its own repository" || ok=1
  with_git_dir "$t/repo/.git" "$t/repo/sub" 0 "its own, below the top that is named" "GIT_WORK_TREE=$t/repo" || ok=1
  with_git_dir .git "$t/repo" 0 "a relative one that fits" || ok=1
  with_git_dir "$t/repo/.git/worktrees/tree" "$t/tree" 0 "a worktree" || ok=1

  # git fails: whatever the reason, that is not "not in git".
  for way in $(ways); do
    close_git "$t/repo" "$way"
    with_git_dir "$t/repo/.git" "$t/repo" 2 "$way" || ok=1
    has "$t/repo/.git is there, but git does not open it" "$way: the reason names the .git" || ok=1
    open_git "$t/repo"
  done
  with_git_dir .git "$t/repo/sub" 2 "a relative one that does not fit" || ok=1
  has "GIT_DIR is set to '.git', and git does not open it" || ok=1
  has "fatal: " "what git said is passed on" || ok=1
  with_git_dir "$t/gone" "$t/repo" 2 "one that is not there" || ok=1
  with_git_dir "$t/gone" "$t/plain" 2 "one that is not there, and no .git" || ok=1
  with_git_dir "" "$t/repo" 2 "set and empty" || ok=1

  # Another repository: git takes any directory for its work tree and says yes.
  run env GIT_DIR="$t/other/.git" git -C "$t/repo" rev-parse --is-inside-work-tree
  has "true" "premise: git says yes for a directory of another repository" || ok=1
  with_git_dir "$t/other/.git" "$t/repo" 2 "another repository" || ok=1
  has "GIT_DIR is set to '$t/other/.git', so git answers for $t/other/.git instead of $t/repo/.git" || ok=1
  with_git_dir "$t/repo/.git" "$t/tree" 2 "the repository of a worktree, not the worktree" || ok=1
  with_git_dir "$t/bare.git" "$t/repo" 2 "a bare repository" || ok=1

  # Its own repository, asked from below: git takes the wrong top, so the paths
  # of a commit would be wrong too.
  run env GIT_DIR="$t/repo/.git" git -C "$t/repo/sub" rev-parse --show-toplevel
  has "$t/repo/sub" "premise: git takes the directory for the top" || ok=1
  with_git_dir "$t/repo/.git" "$t/repo/sub" 2 "its own, below the top" || ok=1
  has "so git takes $t/repo/sub for the top of the work tree instead of $t/repo" || ok=1
  with_git_dir "$t/repo/.git" "$t/repo/sub" 2 "its own, with another top that is named" "GIT_WORK_TREE=$t/repo/sub" || ok=1

  # No .git: only a work tree that is named makes the directory part of it.
  run env GIT_DIR="$t/other/.git" git -C "$t/plain" rev-parse --is-inside-work-tree
  has "true" "premise: git says yes for a directory without a .git" || ok=1
  with_git_dir "$t/other/.git" "$t/plain" 1 "no .git" || ok=1
  with_git_dir "$t/bare.git" "$t/plain" 1 "no .git, a bare repository" || ok=1
  with_git_dir "$t/other/.git" "$t/plain" 0 "no .git, named by GIT_WORK_TREE" "GIT_WORK_TREE=$t/plain" || ok=1
  with_git_dir "$t/other/.git" "$t/plain" 1 "no .git, GIT_WORK_TREE elsewhere" "GIT_WORK_TREE=$t/other" || ok=1
  git -C "$t/other" config core.worktree "$t/plain"
  with_git_dir "$t/other/.git" "$t/plain" 0 "no .git, named by core.worktree" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# A hook of a worktree of the project, as git runs it: GIT_DIR names the project.
test_worktree_hook() {
  local test_name="knowledge-commit, registry: in a hook of a project's worktree, knowledge/ is never committed to the project"
  setup_project "$test_name"
  local ok=0 head
  git -C "$P" worktree add -q "$TEST_HOME/tree" >/dev/null 2>&1
  cat > "$P/.git/hooks/post-commit" <<EOF
#!/bin/sh
echo "GIT_DIR=\$GIT_DIR"
bash "$BIN/kaizen-knowledge-commit.sh" --knowledge "$K" -m private -- "$K/projects/details/demo.md"
echo "commit_rc=\$?"
bash "$BIN/kaizen-registry.sh" status "$K" "$P"
echo "status_rc=\$?"
EOF
  chmod +x "$P/.git/hooks/post-commit"
  head="$(git -C "$K" rev-parse HEAD)"

  echo b > "$TEST_HOME/tree/b.txt"
  git -C "$TEST_HOME/tree" add b.txt
  run git -C "$TEST_HOME/tree" commit -q -m work
  has "/.git/worktrees/tree" "premise: git sets GIT_DIR for the hook" || ok=1
  has "commit_rc=2" || ok=1
  has "status_rc=3" || ok=1
  has "so git answers for " "the reason is given" || ok=1
  hasnt "status=committed" || ok=1
  hasnt "uncommitted=" || ok=1
  assert_output_not_contains "$(git -C "$P" log --all --format=%s)" "private" "nothing of knowledge/ is in the project" || ok=1
  if [ "$(git -C "$K" rev-parse HEAD)" != "$head" ]; then echo "  FAIL: knowledge/ got a commit"; ok=1; fi

  # The same without a .git in knowledge/: it is outside git, as it is without the hook.
  mv "$K/.git" "$TEST_HOME/away"
  echo c > "$TEST_HOME/tree/c.txt"
  git -C "$TEST_HOME/tree" add c.txt
  run git -C "$TEST_HOME/tree" commit -q -m more
  has "reason=not a git repository" || ok=1
  has "commit_rc=0" || ok=1
  has "status_rc=1" || ok=1
  hasnt "status=committed" || ok=1
  assert_output_not_contains "$(git -C "$P" log --all --format=%s)" "private" "no .git: nothing of knowledge/ is in the project" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: no git command ---

# without_git <script> <arg...> — runs it with a PATH that has no git
without_git() { run env PATH="$TEST_HOME/nogit" "$BASH_BIN" "$@"; }

make_nogit() {
  local c path
  BASH_BIN="$(type -P bash)"
  mkdir -p "$TEST_HOME/nogit"
  for c in awk basename bash cat cksum cmp cp cut date dirname env find grep head ls mkdir mktemp mv \
           paste printf pwd readlink rm rmdir sed seq sort tail tee touch tr uniq wc xargs; do
    path="$(type -P "$c")" || continue
    ln -s "$path" "$TEST_HOME/nogit/$c"
  done
  # Not a link: an interpreter may look for its library beside the name it was called by.
  if path="$(type -P python3)"; then
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$path" > "$TEST_HOME/nogit/python3"
    chmod +x "$TEST_HOME/nogit/python3"
  fi
}

test_no_git_command() {
  local test_name="no git command: a .git that is there cannot be told, and without one it is 'not a git repository'"
  setup_project "$test_name"
  local ok=0 before sub complete=0 why="/.git is there, but the git command was not found"
  make_nogit
  before="$(files_of)"
  if [ -n "$(PATH="$TEST_HOME/nogit" "$BASH_BIN" -c 'type -P git')" ]; then echo "  FAIL: premise: no git in the PATH"; ok=1; fi

  mkdir -p "$TEST_HOME/plain" "$K/sub"
  without_git "$STATE" "$TEST_HOME/plain"
  rc_is 1 "no .git" || ok=1
  for sub in "$K" "$K/sub"; do
    without_git "$STATE" "$sub"
    rc_is 2 "a .git, $sub" || ok=1
    has "$why" || ok=1
  done
  rmdir "$K/sub"

  without_git "$BIN/kaizen-registry.sh" status "$K" "$P"
  rc_is 3 "status" || ok=1
  has "$why" "status says why" || ok=1
  hasnt "uncommitted=" "status" || ok=1
  hasnt "status=clean" "status" || ok=1
  for sub in register sync-index sync; do
    if [ "$sub" = sync-index ]; then without_git "$BIN/kaizen-registry.sh" "$sub" "$K"
    else without_git "$BIN/kaizen-registry.sh" "$sub" "$K" "$P"; fi
    rc_is 1 "$sub" || ok=1
    has "$why" "$sub says why" || ok=1
    hasnt "status=synced" "$sub" || ok=1
  done
  without_git "$BIN/kaizen-unregister.sh" execute "$K" demo
  rc_is 1 "unregister" || ok=1
  has "$why" "unregister says why" || ok=1
  if [ "$(files_of)" != "$before" ]; then echo "  FAIL: a file of the registry changed"; ok=1; fi

  without_git "$BIN/kaizen-knowledge-commit.sh" --knowledge "$K" -m "x" -- "$K/meta/NOTE.md"
  rc_is 2 "knowledge-commit" || ok=1
  has "status=error" "knowledge-commit" || ok=1
  has "$why" "knowledge-commit says why" || ok=1
  hasnt "skipped" "knowledge-commit" || ok=1

  without_git "$BIN/kaizen-learnings-inventory.sh" --file "$P/docs/LEARNINGS.md" --knowledge "$K"
  has "knowledge_head=unknown" || ok=1
  has "new_entries=unknown (git cannot read the repository of the lessons file)" || ok=1
  has "$why" "the inventory says why" || ok=1
  hasnt "not a git repository" "inventory" || ok=1

  run env PATH="$TEST_HOME/nogit" KAIZEN_KNOWLEDGE_DIR="$K" "$BASH_BIN" "$BIN/kaizen-check-knowledge.sh"
  rc_is 2 "check-knowledge" || ok=1
  has "$why" "check-knowledge says why" || ok=1
  hasnt "not a git repository" "check-knowledge" || ok=1

  run env PATH="$TEST_HOME/nogit" "$BASH_BIN" -c 'cd "$1" && bash "$2" lesson' _ "$P" "$BIN/kaizen-search-knowledge.sh"
  has "[S] not checked: the repository of the knowledge directory cannot be read" || ok=1
  has "$why" "search says why" || ok=1

  run env PATH="$TEST_HOME/nogit" KAIZEN_KNOWLEDGE_DIR="$K" "$BASH_BIN" "$BIN/kaizen-init.sh" verify
  has "knowledge_git=unknown" || ok=1
  has "$why" "verify says why" || ok=1

  if [ -x "$TEST_HOME/nogit/python3" ]; then
    run env PATH="$TEST_HOME/nogit" "$TEST_HOME/nogit/python3" "$BIN/kaizen-ref-grep.py" --project "$P"
    rc_is 2 "ref-grep" || ok=1
    has "$why" "ref-grep says why" || ok=1
    hasnt "status=skipped" "ref-grep" || ok=1
  fi

  # Without a .git there is nothing that git could have told: no error.
  mv "$K/.git" "$TEST_HOME/away"
  mv "$P/.git" "$TEST_HOME/away-too"
  without_git "$BIN/kaizen-registry.sh" status "$K" "$P"
  rc_is 1 "no .git: status" || ok=1
  has "the knowledge directory is not a git repository" || ok=1
  hasnt "command not found" "premise: the PATH has what the scripts need" || ok=1
  without_git "$BIN/kaizen-knowledge-commit.sh" --knowledge "$K" -m "x" -- "$K/meta/NOTE.md"
  rc_is 0 "no .git: knowledge-commit" || ok=1
  has "reason=not a git repository" || ok=1
  run env PATH="$TEST_HOME/nogit" KAIZEN_KNOWLEDGE_DIR="$K" "$BASH_BIN" "$BIN/kaizen-check-knowledge.sh"
  [ -x "$TEST_HOME/nogit/python3" ] || complete=2   # the anchors are not checked then
  rc_is "$complete" "no .git: check-knowledge" || ok=1
  has "footer line (not a git repository)" || ok=1
  hasnt "command not found" "premise: the PATH has what the check needs" || ok=1
  run env PATH="$TEST_HOME/nogit" "$BASH_BIN" -c 'cd "$1" && bash "$2" lesson' _ "$P" "$BIN/kaizen-search-knowledge.sh"
  has "[S] not checked: the knowledge directory is not a git repository" || ok=1
  if [ -x "$TEST_HOME/nogit/python3" ]; then
    run env PATH="$TEST_HOME/nogit" "$TEST_HOME/nogit/python3" "$BIN/kaizen-ref-grep.py" --project "$P"
    rc_is 3 "no .git: ref-grep" || ok=1
    has "status=skipped" || ok=1
  fi
  without_git "$BIN/kaizen-registry.sh" sync "$K" "$P"
  rc_is 0 "no .git: sync" || ok=1
  has "commit=skipped (not a git repository)" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: the scripts that ask ---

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

# --- Test 5: one place decides ---

test_one_place() {
  local test_name="git-state: no other script reads the exit code of rev-parse as 'not a git repository'"
  setup_test_env "$test_name"
  local ok=0 found
  found="$(grep -l -e 'rev-parse --is-inside-work-tree' "$BIN"/*)" || true
  if [ "$found" != "$STATE" ]; then
    echo "  FAIL: only kaizen-git-state.sh asks git that question, found in: $found"
    ok=1
  fi
  # Asked first, a missing git command would leave before the .git is looked for.
  # kaizen-init.sh check-ignore needs git itself, also where there is no .git.
  found="$(cd "$BIN" && grep -l -e 'command -v git ' -- *)" || true
  if [ "$found" != "$(printf 'kaizen-git-state.sh\nkaizen-init.sh')" ]; then
    echo "  FAIL: a caller of kaizen-git-state.sh asks for the git command itself: $found"
    ok=1
  fi
  record_result "$test_name" "$ok"
  teardown_test_env
}

echo "=== kaizen-git-state.sh tests ==="
echo ""
test_states
test_git_dir
test_worktree_hook
test_no_git_command
test_registry_and_commit
test_status_fails
test_readers
test_project_side
test_one_place
print_results
