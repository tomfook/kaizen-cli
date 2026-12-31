#!/bin/bash
# Tests for framework/bin/kaizen-project-commit.sh
# Usage: bash tests/test_project_commit.sh
#
# Runs in throwaway repositories. `commit` refuses a call that follows `stage`
# within two seconds; instead of waiting, the tests set the time that `stage`
# wrote down back (wait_for_reader).

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

PC="$KAIZEN_CLI_DIR/framework/bin/kaizen-project-commit.sh"

# Keep the developer's git configuration (signing, hooks path, templates) out.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

# --- Helpers ---

# run_pc <cwd> <args...> — sets OUT (stdout + stderr) and RC; stdin is passed on
run_pc() {
  local dir="$1"
  shift
  RC=0
  OUT=$(cd "$dir" && bash "$PC" "$@" 2>&1) || RC=$?
}

# The output can hold a line that is not UTF-8 (test_secrets), and the sed of
# macOS stops at one in a UTF-8 locale: what reads it here reads bytes.

# stage <cwd> <args...> — run `stage`, set ID from the last line of what it
# printed (or of the file it names), and let time pass
stage() {
  local dir="$1" file
  shift
  run_pc "$dir" stage "$@"
  file="$(LC_ALL=C sed -n 's/^diff_file=//p' <<<"$OUT")"
  if [ -n "$file" ]; then
    ID="$(tail -n 1 "$file" | LC_ALL=C sed -n 's/^staged=//p')"
  else
    ID="$(tail -n 1 <<<"$OUT" | LC_ALL=C sed -n 's/^staged=//p')"
  fi
  wait_for_reader "$dir"
}

# wait_for_reader <cwd> — as if the diff had been read since
wait_for_reader() {
  local f
  for f in "$(git -C "$1" rev-parse --absolute-git-dir 2>/dev/null)"/kaizen-project-commit/run.*/at; do
    if [ -f "$f" ]; then echo $(($(cat "$f") - 60)) > "$f"; fi
  done
}

has() { LC_ALL=C assert_output_contains "$OUT" "$1" "${2:-output should contain '$1'}"; }
lacks() { LC_ALL=C assert_output_not_contains "$OUT" "$1" "${2:-output should not contain '$1'}"; }
rc_is() {
  if [ "$RC" -eq "$1" ]; then return 0; fi
  echo "  FAIL: exit code $RC (want $1)"
  printf '%s\n' "$OUT" | LC_ALL=C sed 's/^/    | /'
  return 1
}
same() {
  if [ "$1" = "$2" ]; then return 0; fi
  echo "  FAIL: ${3:-values differ}"
  echo "    expected: $2"
  echo "    actual:   $1"
  return 1
}

commits() { git -C "$R" rev-list --count HEAD; }
staged_names() { git -C "$R" diff --cached --name-only --no-renames | tr '\n' ' '; }
head_files() { git -C "$R" show --name-status --format= -M HEAD | tr '\t\n' ' ;'; }

# new_repo <name> — a repository with committed files; sets R
new_repo() {
  R="$TEST_HOME/$1"
  mkdir -p "$R/docs/sub"
  git -C "$R" init -q
  git -C "$R" config commit.gpgsign false
  printf 'one\n' > "$R/a.txt"
  printf 'one\n' > "$R/b.txt"
  printf 'l1\nl2\nl3\nl4\nl5\nl6\n' > "$R/old.md"
  printf 'x\n' > "$R/docs/sub/x.md"
  printf 'ignored.txt\n' > "$R/.gitignore"
  git -C "$R" add a.txt b.txt old.md docs/sub/x.md .gitignore
  git -C "$R" commit -q -m 'chore: base'
  printf 'feat: the subject\n\nThe body has `backticks` and $HOME.\nLast line.\n' > "$TEST_HOME/msg.txt"
}

# --- Test 1: stage shows, commit commits what was shown ---
test_two_calls() {
  local test_name="two calls: stage commits nothing and ends with the id, commit takes only the files that were shown"
  setup_test_env "$test_name"
  local ok=0 i done_id

  new_repo two
  printf 'two\n' >> "$R/a.txt"
  printf 'new\n' > "$R/new file.txt"
  printf 'two\n' >> "$R/b.txt"; git -C "$R" add b.txt        # another session
  printf 'l7\n' >> "$R/old.md"                               # forgotten
  stage "$R" -- a.txt "new file.txt"
  rc_is 0 || ok=1
  has "status=staged" || ok=1
  has "files=2" || ok=1
  has "file: M	a.txt" || ok=1
  has "file: A	new file.txt" || ok=1
  has "other_staged=1" || ok=1
  has "other_staged: M	b.txt" || ok=1
  has "not_given=1" || ok=1
  has "not_given:  M old.md" || ok=1
  has "+two" "the diff is printed" || ok=1
  lacks "+l7" "the diff has only the given files" || ok=1
  same "$(commits)" 1 "stage commits nothing" || ok=1
  # The id comes after the diff: a cut output does not have it.
  same "$(grep -c '^staged=[0-9a-f][0-9a-f]*$' <<<"$OUT")" 1 "the id is printed once" || ok=1
  same "$(tail -n 1 <<<"$OUT")" "staged=$ID" "the id is the last line" || ok=1
  same "${#ID}" 12 "the length of the id" || ok=1

  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 0 || ok=1
  has "status=committed" || ok=1
  done_id="$ID"
  lacks "status=committed-differs" || ok=1
  has "message: feat: the subject" || ok=1
  has "message: Last line." "the message is shown to its end" || ok=1
  has "committed: M	a.txt" || ok=1
  has "remaining=2" || ok=1
  has "remaining: M  b.txt" "what the other session staged is still staged" || ok=1
  same "$(head_files)" "M a.txt;A new file.txt;" || ok=1
  same "$(git -C "$R" log -1 --format=%B)" "$(cat "$TEST_HOME/msg.txt")" "the message is recorded as written" || ok=1
  same "$(ls "$R/.git/kaizen-project-commit" | wc -l | tr -d ' ')" 0 "nothing is kept after the commit" || ok=1

  # A list that is cut says so: a file that was forgotten may be in the rest.
  for i in $(seq 1 60); do printf 'x\n' > "$R/left$i.txt"; done
  printf 'three\n' >> "$R/a.txt"
  stage "$R" -- a.txt
  has "not_given=61" || ok=1
  has "not_given: ... (11 more: git status --short)" || ok=1
  git -C "$R" checkout -q HEAD -- a.txt; rm "$R"/left*.txt

  # The same id a second time, and an id nobody printed.
  run_pc "$R" commit --staged "$done_id" -F "$TEST_HOME/msg.txt"
  rc_is 1 || ok=1
  has "status=unknown" || ok=1
  run_pc "$R" commit --staged 0123456789ab -F "$TEST_HOME/msg.txt"
  rc_is 1 || ok=1
  has "status=unknown" || ok=1
  same "$(commits)" 2 || ok=1

  # The message from standard input, from a subdirectory, with a path relative to it.
  printf 'y\n' >> "$R/docs/sub/x.md"
  stage "$R/docs/sub" -- x.md
  has "file: M	docs/sub/x.md" || ok=1
  run_pc "$R/docs" commit --staged "$ID" -F - < "$TEST_HOME/msg.txt"
  rc_is 0 || ok=1
  same "$(git -C "$R" log -1 --format=%B)" "$(cat "$TEST_HOME/msg.txt")" "the message from stdin is intact" || ok=1
  same "$(head_files)" "M docs/sub/x.md;" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: the two calls chained in one command ---
test_chained() {
  local test_name="chained: a commit right after stage is refused, and the same id goes through once there was time to read"
  setup_test_env "$test_name"
  local ok=0

  new_repo chain
  printf 'two\n' >> "$R/a.txt"
  RC=0
  OUT="$(cd "$R" && id="$(bash "$PC" stage -- a.txt | sed -n 's/^staged=//p')" &&
    bash "$PC" commit --staged "$id" -F "$TEST_HOME/msg.txt" 2>&1)" || RC=$?
  rc_is 1 || ok=1
  has "status=too-soon" || ok=1
  same "$(commits)" 1 "nothing is committed" || ok=1

  ID="$(cat "$R"/.git/kaizen-project-commit/run.*/id 2>/dev/null || true)"
  wait_for_reader "$R"
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 0 || ok=1
  has "status=committed" || ok=1

  # The time counts from the last time the diff was shown.
  printf 'three\n' >> "$R/a.txt"
  stage "$R" -- a.txt
  run_pc "$R" stage -- a.txt
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  has "status=too-soon" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: content that changed between the calls ---
test_changed() {
  local test_name="changed: an edit after stage, and another commit to the same file, are refused with the file named"
  setup_test_env "$test_name"
  local ok=0 first

  new_repo changed
  printf 'two\n' >> "$R/a.txt"
  printf 'two\n' >> "$R/b.txt"
  stage "$R" -- a.txt b.txt
  first="$ID"
  printf 'not shown\n' >> "$R/a.txt"
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 1 || ok=1
  has "status=changed" || ok=1
  has "changed: a.txt" || ok=1
  lacks "changed: b.txt" "a file that is the same is not named" || ok=1
  same "$(commits)" 1 "nothing is committed" || ok=1

  stage "$R" -- a.txt b.txt
  has "+not shown" || ok=1
  if [ "$first" = "$ID" ]; then echo "  FAIL: another content should have another id"; ok=1; fi
  # The old id does not stand for the new content.
  run_pc "$R" commit --staged "$first" -F "$TEST_HOME/msg.txt"
  has "status=changed" || ok=1

  # Another session commits the same file: the diff that was shown is no longer
  # what the commit would change.
  printf 'one\ntheirs\n' > "$TEST_HOME/keep"; cp "$R/a.txt" "$TEST_HOME/mine"
  cp "$TEST_HOME/keep" "$R/a.txt"
  git -C "$R" commit -q -m 'feat: theirs' -- a.txt
  cp "$TEST_HOME/mine" "$R/a.txt"
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 1 || ok=1
  has "status=changed" || ok=1
  has "changed: a.txt" || ok=1

  # A commit to another file does not matter.
  stage "$R" -- a.txt
  printf 'l7\n' >> "$R/old.md"
  git -C "$R" commit -q -m 'docs: other file' -- old.md
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 0 || ok=1
  has "status=committed" || ok=1

  # A file that was removed, and is there again.
  git -C "$R" rm -q old.md
  stage "$R" -- old.md
  has "file: D	old.md" || ok=1
  printf 'again\n' > "$R/old.md"
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 1 || ok=1
  has "status=changed" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: paths that cannot be committed ---
test_refused_paths() {
  local test_name="refused: every bad path is named, and nothing is staged, not even the good path beside it"
  setup_test_env "$test_name"
  local ok=0

  new_repo refused
  mkdir -p "$TEST_HOME/kn"; printf 'k\n' > "$TEST_HOME/kn/K.md"
  ln -s "$TEST_HOME/kn" "$R/knowledge"
  printf 'i\n' > "$R/ignored.txt"
  printf 'two\n' >> "$R/a.txt"
  stage "$R" -- a.txt docs knowledge/K.md ignored.txt nofile.txt "$TEST_HOME/msg.txt" ""
  rc_is 3 || ok=1
  has "status=error" || ok=1
  has "refused: docs: is a directory" || ok=1
  has "refused: knowledge/K.md: fatal: pathspec 'knowledge/K.md' is beyond a symbolic link" || ok=1
  has "refused: ignored.txt: The following paths are ignored" || ok=1
  has "refused: nofile.txt: fatal: pathspec 'nofile.txt' did not match any files" || ok=1
  has "is outside repository" || ok=1
  has "refused: an empty path" || ok=1
  lacks "refused: a.txt" || ok=1
  same "$ID" "" "there is no id" || ok=1
  same "$(staged_names)" "" "nothing is staged" || ok=1

  # A directory that is gone, removed with rm and with git rm.
  rm -r "$R/docs"
  stage "$R" -- docs
  has "refused: docs: was a directory" || ok=1
  git -C "$R" rm -q docs/sub/x.md
  stage "$R" -- docs
  has "refused: docs: was a directory" || ok=1

  # git rm --cached: a commit with paths would undo it without an error.
  git -C "$R" rm -q --cached b.txt
  stage "$R" -- b.txt
  rc_is 3 || ok=1
  has "refused: b.txt: its removal is staged, and the file is still in the work tree" || ok=1
  same "$(staged_names)" "b.txt docs/sub/x.md " "the removal is still staged" || ok=1

  # A pathspec is a name here, not a pattern.
  stage "$R" -- '*.txt'
  rc_is 3 || ok=1
  has "refused: *.txt" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: renames and removals ---
test_renames() {
  local test_name="renames: both names make one rename, the new name alone shows what is left, and removals are committed"
  setup_test_env "$test_name"
  local ok=0

  new_repo renames
  git -C "$R" mv old.md new.md
  stage "$R" -- new.md
  has "other_staged: D	old.md" "the old name is shown as left out" || ok=1
  stage "$R" -- old.md new.md
  rc_is 0 || ok=1
  has "file: R100	old.md	new.md" || ok=1
  has "other_staged=0" || ok=1
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  has "status=committed" || ok=1
  has "remaining=0" || ok=1
  same "$(head_files)" "R100 old.md new.md;" || ok=1

  rm "$R/a.txt"                       # not staged yet
  git -C "$R" rm -q b.txt             # staged already
  stage "$R" -- a.txt b.txt new.md
  has "unchanged: new.md" "a path without a change is named" || ok=1
  has "files=2" || ok=1
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  has "status=committed" || ok=1
  same "$(head_files)" "D a.txt;D b.txt;" || ok=1

  stage "$R" -- new.md
  rc_is 0 || ok=1
  has "status=nothing" || ok=1
  same "$ID" "" "there is no id without a change" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6: a diff that is too long for the output ---
test_long_diff() {
  local test_name="long diff: it is written to a file whose last line is the id, and the output has the name of the file and no id"
  setup_test_env "$test_name"
  local ok=0 file i

  new_repo long
  i=0
  while [ "$i" -lt 400 ]; do printf 'line %s of a file that is long enough to be cut\n' "$i"; i=$((i + 1)); done > "$R/long.txt"
  stage "$R" -- long.txt
  rc_is 0 || ok=1
  file="$(sed -n 's/^diff_file=//p' <<<"$OUT")"
  assert_file_exists "$file" || ok=1
  has "next=read diff_file to its last line" || ok=1
  lacks "+line 1 of" "the diff is not in the output" || ok=1
  if grep -q '^staged=' <<<"$OUT"; then echo "  FAIL: the id should be in the file only"; ok=1; fi
  assert_file_contains "$file" "+line 399 of a file" || ok=1
  same "$(tail -n 1 "$file")" "staged=$ID" || ok=1
  case "$file" in *"$ID"*) echo "  FAIL: the name of the file gives the id away"; ok=1 ;; esac
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 0 || ok=1
  has "status=committed" || ok=1
  assert_file_not_exists "$file" || ok=1

  # The search the skill gives for skipping a generated file: one line for each
  # file, also in the diff by character, and none for a line that looks like one.
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-committing-project/COMMIT_CASES.md" \
    "   grep -n '^diff --git ' <diff_file の値>" || ok=1
  head -c 30000 /dev/zero | tr '\0' x > "$R/bundle.min.js"
  printf 'diff --git a/fake b/fake\n' > "$R/notes.md"
  for i in "" --chars; do
    stage "$R" $i -- bundle.min.js notes.md
    file="$(sed -n 's/^diff_file=//p' <<<"$OUT")"
    same "$(grep '^diff --git ' "$file" | tr '\n' ';')" \
      "diff --git a/bundle.min.js b/bundle.min.js;diff --git a/notes.md b/notes.md;" || ok=1
  done
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  has "status=committed" || ok=1

  # What was never committed goes away after a week, and not before.
  printf 'two\n' >> "$R/a.txt"
  stage "$R" -- a.txt
  mkdir "$R/.git/kaizen-project-commit/run.old"
  touch -t 202001010000 "$R/.git/kaizen-project-commit/run.old"
  printf 'three\n' >> "$R/a.txt"
  stage "$R" -- a.txt
  same "$(ls "$R/.git/kaizen-project-commit" | wc -l | tr -d ' ')" 2 "the two of today are kept, the old one is not" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 7: the diff by character ---
test_chars() {
  local test_name="chars: the diff by character has the same id, shows the changed characters, and needs a UTF-8 locale"
  setup_test_env "$test_name"
  local ok=0 first utf8

  utf8="$(locale -a 2>/dev/null | grep -iE 'utf-?8$' | sed -n 1p)"
  if [ -z "$utf8" ]; then
    echo "  SKIP: no UTF-8 locale on this machine"
    teardown_test_env
    record_result "$test_name" 0
    return
  fi
  new_repo chars
  printf '前の文は長いので、語あをここに書く。後ろの文も続く。\n' > "$R/long.md"
  git -C "$R" add long.md; git -C "$R" commit -q -m 'docs: long' -- long.md
  printf '前の文は長いので、語いをここに書く。後ろの文も続く。\n' > "$R/long.md"
  stage "$R" -- long.md
  first="$ID"
  has "+前の文は長いので、語いをここに書く。" || ok=1
  # The locale of the caller does not matter.
  RC=0
  OUT="$(cd "$R" && LC_ALL=C bash "$PC" stage --chars -- long.md 2>&1)" || RC=$?
  rc_is 0 || ok=1
  same "$(grep -E '^[-+][^-+]' <<<"$OUT" | tr '\n' ' ')" "-あ +い " "only the changed characters are marked" || ok=1
  same "$(tail -n 1 <<<"$OUT")" "staged=$first" "the id is the same" || ok=1

  # No such locale here: said, not worked around.
  mkdir -p "$TEST_HOME/bin"
  printf '#!/bin/sh\n[ "$1" = charmap ] && echo ANSI_X3.4-1968\n[ "$1" = -a ] && echo C\nexit 0\n' > "$TEST_HOME/bin/locale"
  chmod +x "$TEST_HOME/bin/locale"
  RC=0
  OUT="$(cd "$R" && PATH="$TEST_HOME/bin:$PATH" bash "$PC" stage --chars -- long.md 2>&1)" || RC=$?
  rc_is 3 || ok=1
  has "error=--chars needs a UTF-8 locale" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 8: words beside a secret, and files without a diff ---
test_secrets() {
  local test_name="secrets: a word in an added line is named with its file, an unnamed value is not found, a binary file is listed"
  setup_test_env "$test_name"
  local ok=0

  new_repo secrets
  printf 'old_token = 1\n' >> "$R/b.txt"; git -C "$R" commit -q -m 'chore: b' -- b.txt
  printf 'PASSWORD=hunter2\ndb_pass: hunter2\nurl = https://user:hunter2@example.com/\n' >> "$R/a.txt"
  printf 'one\n' > "$R/b.txt"                                  # the word is in a removed line
  printf '++ api-key: x\naws = AKIAABCDEFGHIJKLMNOP\n-----BEGIN OPENSSH PRIVATE KEY-----\n' > "$R/new.cfg"
  printf 'x\0y' > "$R/key.bin"
  mkdir "$R/dir&"
  printf '\202\240\202\242 secret = \202\240\n' > "$R/dir&/sjis.txt"   # not UTF-8
  printf 'ここには、長い説明のあとに書かれた token があり、そのあとにも長い説明が続く。\n' > "$R/long.md"
  stage "$R" -- a.txt b.txt new.cfg key.bin 'dir&/sjis.txt' long.md
  rc_is 0 || ok=1
  has "secret=6" || ok=1
  has "secret: dir&/sjis.txt:" "a file in another encoding is searched" || ok=1
  has "た token があり" "the words around a hit are readable" || ok=1
  has "secret: a.txt: PASSWORD=hunter2" || ok=1
  has "secret: new.cfg: ++ api-key: x" "a line that looks like a header is searched" || ok=1
  has "secret: new.cfg: aws = AKIAABCDEFGHIJKLMNOP" || ok=1
  has "secret: new.cfg: -----BEGIN OPENSSH PRIVATE KEY-----" || ok=1
  lacks "secret: a.txt: db_pass" "a shortened name is not found (the reason the diff is still read)" || ok=1
  lacks "secret: b.txt" "a removed line is not searched" || ok=1
  has "binary: key.bin" || ok=1
  lacks "binary: a.txt" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 9: states in which git takes no commit with paths ---
test_in_progress() {
  local test_name="in progress: a merge and a cherry-pick stop both calls, and what is staged stays"
  setup_test_env "$test_name"
  local ok=0 kind base

  for kind in merge cherry-pick; do
    new_repo "progress-$kind"
    base="$(git -C "$R" symbolic-ref --short HEAD)"
    git -C "$R" checkout -q -b side
    printf 'side\n' > "$R/a.txt"; git -C "$R" commit -q -m 'feat: side' -- a.txt
    git -C "$R" checkout -q "$base"
    printf 'base\n' > "$R/a.txt"; git -C "$R" commit -q -m 'feat: base' -- a.txt
    printf 'two\n' >> "$R/b.txt"
    stage "$R" -- b.txt
    git -C "$R" reset -q; git -C "$R" stash -q
    git -C "$R" "$kind" side >/dev/null 2>&1 || true
    run_pc "$R" stage -- a.txt
    rc_is 3 || ok=1
    has "error=a merge or a cherry-pick is in progress" || ok=1
    run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
    rc_is 3 || ok=1
    has "is in progress" || ok=1
    same "$(commits)" 2 || ok=1
  done

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 10: hooks of the repository ---
test_hooks() {
  local test_name="hooks: a hook that refuses leaves the paths staged, and a hook that changes the commit is reported"
  setup_test_env "$test_name"
  local ok=0

  new_repo hooks
  mkdir -p "$R/.git/hooks"
  printf '#!/bin/sh\necho "lint: line 2 is bad" >&2\nexit 1\n' > "$R/.git/hooks/pre-commit"
  chmod +x "$R/.git/hooks/pre-commit"
  printf 'two\n' >> "$R/a.txt"
  stage "$R" -- a.txt
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 2 || ok=1
  has "git: lint: line 2 is bad" || ok=1
  has "status=error" || ok=1
  same "$(commits)" 1 || ok=1
  same "$(staged_names)" "a.txt " || ok=1

  # The same id after the cause was removed: the content is the same.
  printf '#!/bin/sh\nprintf "added by the hook\\n" >> a.txt\ngit add a.txt\n' > "$R/.git/hooks/pre-commit"
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 0 || ok=1
  has "status=committed-differs" || ok=1
  has "differs=the commit is not what stage showed" || ok=1
  same "$(git -C "$R" show HEAD:a.txt | tail -n 1)" "added by the hook" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 11: where it runs ---
test_places() {
  local test_name="places: no commit yet, a linked work tree, a submodule, and no repository"
  setup_test_env "$test_name"
  local ok=0

  new_repo places
  R="$TEST_HOME/fresh"; mkdir "$R"; git -C "$R" init -q; git -C "$R" config commit.gpgsign false
  printf 'first\n' > "$R/first.txt"
  stage "$R" -- first.txt
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  rc_is 0 || ok=1
  has "status=committed" || ok=1
  lacks "committed-differs" || ok=1

  # The id belongs to the work tree it was printed in.
  R="$TEST_HOME/places"
  git -C "$R" worktree add -q "$TEST_HOME/linked" >/dev/null 2>&1
  printf 'two\n' >> "$TEST_HOME/linked/a.txt"
  stage "$TEST_HOME/linked" -- a.txt
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  has "status=unknown" || ok=1
  run_pc "$TEST_HOME/linked" commit --staged "$ID" -F "$TEST_HOME/msg.txt"
  has "status=committed" || ok=1

  # A submodule is a directory on disk and one entry for git.
  git clone -q "$TEST_HOME/fresh" "$R/module" 2>/dev/null
  git -C "$R" add module 2>/dev/null; git -C "$R" commit -q -m 'chore: module' -- module
  printf 'more\n' >> "$R/module/first.txt"
  git -C "$R/module" commit -q -m 'feat: more' -- first.txt
  stage "$R" -- module
  rc_is 0 || ok=1
  has "file: M	module" || ok=1

  mkdir "$TEST_HOME/plain"; printf 'x\n' > "$TEST_HOME/plain/x.txt"
  RC=0
  OUT="$(cd "$TEST_HOME/plain" && GIT_CEILING_DIRECTORIES="$TEST_HOME" bash "$PC" stage -- x.txt 2>&1)" || RC=$?
  rc_is 3 || ok=1
  has "error=not a git repository" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 12: arguments ---
test_arguments() {
  local test_name="arguments: what is missing or unknown is said, and nothing is staged or committed"
  setup_test_env "$test_name"
  local ok=0

  new_repo arguments
  printf 'two\n' >> "$R/a.txt"
  run_pc "$R"; rc_is 3 || ok=1; has "error=say what to do: stage or commit" || ok=1
  run_pc "$R" push; rc_is 3 || ok=1; has "error=unknown command: push" || ok=1
  run_pc "$R" stage --; rc_is 3 || ok=1; has "error=no path given" || ok=1
  run_pc "$R" stage a.txt; rc_is 3 || ok=1; has "error=unknown argument: a.txt" || ok=1
  same "$(staged_names)" "" || ok=1
  stage "$R" -- a.txt
  run_pc "$R" commit -F "$TEST_HOME/msg.txt"; rc_is 3 || ok=1; has "error=--staged <id> is required" || ok=1
  run_pc "$R" commit --staged "$ID"; rc_is 3 || ok=1; has "error=a commit message is required" || ok=1
  run_pc "$R" commit --staged "$ID" --amend; rc_is 3 || ok=1; has "error=unknown argument: --amend" || ok=1
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/none.txt"; rc_is 3 || ok=1; has "error=no such message file" || ok=1
  printf ' \n\n' > "$TEST_HOME/blank.txt"
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/blank.txt"; rc_is 3 || ok=1; has "error=the commit message is empty" || ok=1
  same "$(commits)" 1 || ok=1
  run_pc "$R" commit --staged "$ID" -F "$TEST_HOME/msg.txt"; rc_is 0 || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run all tests ---
test_two_calls
test_chained
test_changed
test_refused_paths
test_renames
test_long_diff
test_chars
test_secrets
test_in_progress
test_hooks
test_places
test_arguments
print_results
