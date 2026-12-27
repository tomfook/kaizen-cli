#!/bin/bash
# kaizen-project-commit.sh — Commit the given files of a project, in two calls:
# the first stages them and shows what would be committed, the second commits
# exactly that.
#
# Usage:
#   kaizen-project-commit.sh stage [--chars] -- <path>...
#   kaizen-project-commit.sh commit --staged <id> -F <file>
#
#   stage                Stage the paths, list them, and print the staged diff.
#                        The last line is `staged=<id>`. Nothing is committed.
#     --chars            Print the diff by character. For files with long lines,
#                        where the ordinary diff does not show what changed. A
#                        change of line breaks alone has no mark in it. The id
#                        is the same as without the option.
#     <path>...          The files you edited, created, or removed. For a
#                        renamed file, both names. Files only — not directories.
#   commit               Commit the files that `stage` showed under this id.
#     --staged <id>      The value of the last line of `stage`.
#     -F <file>          The commit message; `-` reads it from standard input.
#
# Why two calls: the diff has to be read after staging, because only then does
# it show what goes into the commit (a change that was in the file before, a
# file that was forgotten). Written as a rule, that step was skipped: staging,
# a look, and the commit were chained in one command, and a look that nobody can
# act on is not a look. Here the commit needs a value that is printed after the
# diff, so there is a point between the two where the reader can stop.
#
# What this does not show: that anyone read the diff. The id says which content
# was printed, and that it is the content being committed. It is not called a
# receipt for that reason.
#
# What `stage` does:
#   1. Checks every path before it stages any: a directory, a path outside the
#      repository or beyond a symbolic link (knowledge/, linked skills), an
#      ignored file, and a path that git does not know stop the call.
#   2. Stages the paths. What others staged stays as it is, and is listed
#      (other_staged:), like the uncommitted changes that were not given
#      (not_given:).
#   3. Lists the files of the commit (file:), those without a readable diff
#      (binary:), and words in the added lines that often stand beside a secret
#      (secret:). The words are examples: no hit does not mean no secret.
#   4. Prints the diff, and then the id. A diff of more than DIFF_LIMIT bytes
#      is written to a file (diff_file=) with the id as its last line, because a
#      long output is cut before it reaches the reader.
#
# What `commit` does:
#   1. Refuses an id that `stage` did not print here (status=unknown), a file
#      that has changed since (status=changed), and a commit that follows
#      `stage` within MIN_SECONDS (status=too-soon: the two were chained).
#   2. Commits with `git commit -- <paths>`, never without paths.
#   3. Prints the message as recorded, the files of the commit, and what is
#      still uncommitted, and compares the commit with what was shown. A hook
#      of the repository may have changed it (status=committed-differs).
#
# What it refuses, because a commit with paths cannot do it: a commit during a
# merge or a cherry-pick, and a file whose removal is staged while it is still in
# the work tree (`git rm --cached`). The commit skill has the steps for those
# (COMMIT_CASES.md). It has no option for --amend or --no-verify.
#
# Between the calls, the id and the diff are kept in <git dir>/kaizen-project-commit/.
# `commit` removes them, and `stage` removes what is older than 7 days.
#
# Exit codes:
#   0 = staged / nothing to commit in the given paths / committed
#       (status=staged | nothing | committed | committed-differs)
#   1 = refused; nothing was committed (status=unknown | changed | too-soon)
#   2 = git failed; nothing was committed (status=error)
#   3 = usage error, a path that cannot be committed, or not a git repository;
#       nothing was staged or committed (status=error)

set -uo pipefail
unset CDPATH

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TAG="kaizen-project-commit"
LIST_LIMIT=50
DIFF_LIMIT=20000
MIN_SECONDS=2
SECRET_WORDS='password|passwd|secret|token|api[_-]?key|private[_-]?key|BEGIN [A-Z ]*PRIVATE KEY|AKIA[0-9A-Z]{16}'

usage() {
  echo "Usage: kaizen-project-commit.sh stage [--chars] -- <path>..." >&2
  echo "       kaizen-project-commit.sh commit --staged <id> -F <file>" >&2
}

# finish <status> <exit code> — closes the block and exits.
finish() {
  echo "status=$1"
  echo "[/$TAG]"
  exit "$2"
}

# die <message> — nothing was staged or committed.
die() {
  echo "error=$1"
  finish error 3
}

# print_list <label> <text> [all] — one `label: line` per line, at most LIST_LIMIT.
print_list() {
  local label="$1" text="$2" total
  [ -n "$text" ] || return 0
  total=$(printf '%s\n' "$text" | wc -l | tr -d ' ')
  if [ "${3:-}" = all ] || [ "$total" -le "$LIST_LIMIT" ]; then
    printf '%s\n' "$text" | LC_ALL=C sed "s/^/$label: /"
  else
    printf '%s\n' "$text" | LC_ALL=C sed -n "1,${LIST_LIMIT}s/^/$label: /p"
    echo "$label: ... ($((total - LIST_LIMIT)) more: git status --short)"
  fi
}

# count_lines <text>
count_lines() {
  if [ -z "$1" ]; then echo 0; else printf '%s\n' "$1" | wc -l | tr -d ' '; fi
}

# git_paths <git arguments> — git, with the paths taken as they are written
git_paths() { git -c core.quotepath=false --literal-pathspecs "$@"; }

# exists <path> — in the work tree; a symbolic link counts, whatever it points to
exists() { [ -e "$1" ] || [ -L "$1" ]; }

# raw_staged — what the staged versions of NAMES change, one line per file: the
# modes and the contents (as object names) on both sides. Run at the top.
raw_staged() {
  git_paths diff --cached --raw --no-abbrev --no-renames --no-color --no-ext-diff -- "${NAMES[@]}"
}

# open_repo — sets TOP and STATE, or ends the script
open_repo() {
  local state=0 why head
  why="$(bash "$SCRIPT_DIR/kaizen-git-state.sh" "$PWD" 2>&1)" || state=$?
  [ "$state" -ne 1 ] || die "not a git repository: $PWD"
  if [ "$state" -ne 0 ]; then
    print_list "git" "${why:-kaizen-git-state.sh exited $state}"
    echo "error=the repository cannot be read"
    finish error 2
  fi
  TOP="$(git rev-parse --show-toplevel)" && STATE="$(git rev-parse --absolute-git-dir)/$TAG" || {
    echo "error=git rev-parse failed"
    finish error 2
  }
  for head in MERGE_HEAD CHERRY_PICK_HEAD; do
    if git rev-parse -q --verify "$head" >/dev/null 2>&1; then
      die "a merge or a cherry-pick is in progress ($head), and git takes no commit with paths then: see the section on merge commits in COMMIT_CASES.md of the commit skill"
    fi
  done
  echo "repo=$TOP"
}

# --- stage ---

# check_path <path> — why the path cannot be staged; nothing when it can
check_path() {
  local p="$1" err
  [ -n "$p" ] || { echo "an empty path"; return; }
  if [ -d "$p" ] && [ ! -L "$p" ]; then
    # A submodule is a directory here and one entry for git.
    case "$(git_paths ls-files -s -- "$p" 2>/dev/null)" in "160000 "*) return ;; esac
    echo "$p: is a directory — pass the files you changed"
    return
  fi
  if ! exists "$p"; then
    if [ -n "$(git_paths ls-files -- "$p/" 2>/dev/null)$(git_paths diff --cached --name-only -- "$p/" 2>/dev/null)" ]; then
      echo "$p: was a directory — pass the removed files one by one"
      return
    fi
    # Removed with `git rm` or `git mv`: staged already, and `git add` would fail.
    [ -z "$(git_paths diff --cached --name-only --no-renames --diff-filter=D -- "$p" 2>/dev/null)" ] || return
  elif [ -z "$(git_paths ls-files -- "$p" 2>/dev/null)" ] &&
       [ -n "$(git_paths diff --cached --name-only --no-renames --diff-filter=D -- "$p" 2>/dev/null)" ]; then
    echo "$p: its removal is staged, and the file is still in the work tree — a commit with paths would put it back. To stop tracking it, see COMMIT_CASES.md of the commit skill; if you wrote it anew, run git add on it first"
    return
  fi
  err="$(git_paths add --dry-run -- "$p" 2>&1 >/dev/null)" ||
    printf '%s: %s\n' "$p" "$(printf '%s' "$err" | tr '\n' ' ')"
}

# secret_hits — `<file>: <word with what stands around it>` for the added lines.
# Read as bytes: in a UTF-8 locale the sed of macOS stops at a line in another
# encoding ("illegal byte sequence"), and a hit would be lost. iconv drops the
# characters cut in half.
secret_hits() {
  local name hits clean
  for name in "${NAMES[@]}"; do
    hits="$(git_paths diff --cached -U0 --no-color --no-ext-diff -- "$name" |
      LC_ALL=C sed '1,/^@@/d' | LC_ALL=C sed -n 's/^+//p' |
      LC_ALL=C grep -aoiE ".{0,40}($SECRET_WORDS).{0,40}")"
    [ -n "$hits" ] || continue
    clean="$(printf '%s\n' "$hits" | iconv -c -f UTF-8 -t UTF-8 2>/dev/null)"
    print_list "$(LC_ALL=C sed 's/[\\/&]/\\&/g' <<<"$name")" "${clean:-$hits}" all
  done
}

# utf8_locale — the locale for the diff by character: outside UTF-8 a character
# is cut into bytes, without an error
utf8_locale() {
  if [ "$(locale charmap 2>/dev/null)" = UTF-8 ]; then
    printf '%s\n' "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}"
  else
    locale -a 2>/dev/null | awk 'tolower($0) ~ /utf-?8$/ && !found { print; found = 1 }'
  fi
}

do_stage() {
  local chars=0 p why refused="" unchanged="" failed="" err rel run id loc="" text size
  local ALL=() EXCLUDES=() DIFF=(diff --cached --no-color --no-ext-diff)
  while [ $# -gt 0 ]; do
    case "$1" in
      --chars) chars=1; shift ;;
      --) shift; break ;;
      *) usage; die "unknown argument: $1 (paths go after --)" ;;
    esac
  done
  if [ $# -eq 0 ]; then usage; die "no path given: list the files you changed after --"; fi
  if [ "$chars" -eq 1 ]; then
    loc="$(utf8_locale)"
    [ -n "$loc" ] || die "--chars needs a UTF-8 locale, and there is none here (locale -a)"
    DIFF+=(--word-diff=porcelain --word-diff-regex=. -U0)
  fi
  open_repo

  for p in "$@"; do
    why="$(check_path "$p")"
    [ -z "$why" ] || refused="${refused}${why}"$'\n'
  done
  if [ -n "$refused" ]; then
    print_list "refused" "${refused%$'\n'}" all
    die "the paths above cannot be committed; nothing was staged"
  fi

  for p in "$@"; do
    if exists "$p" || [ -n "$(git_paths ls-files -- "$p")" ]; then
      err="$(git_paths add -- "$p" 2>&1)" || failed="${failed}${p}: ${err}"$'\n'
    fi
    ALL+=("$p")
    if git_paths diff --cached --quiet -- "$p"; then unchanged="${unchanged}${p}"$'\n'; fi
  done
  if [ -n "$failed" ]; then
    print_list "failed" "${failed%$'\n'}" all
    echo "error=git add failed; nothing was committed (what was staged before the failure stays staged)"
    finish error 2
  fi
  print_list "unchanged" "${unchanged%$'\n'}" all

  NAMES=()
  while IFS= read -r -d '' rel; do NAMES+=("$rel"); done \
    < <(git_paths diff --cached --name-only --no-renames -z -- "${ALL[@]}")
  if [ ${#NAMES[@]} -eq 0 ]; then
    echo "reason=no changes in the given paths"
    finish nothing 0
  fi
  cd "$TOP" || die "cannot enter $TOP"

  # The rest of the repository: shown, never touched.
  for rel in "${NAMES[@]}"; do EXCLUDES+=(":(top,exclude,literal)$rel"); done
  text="$(git -c core.quotepath=false diff --cached --name-status -- ':/' "${EXCLUDES[@]}")"
  echo "other_staged=$(count_lines "$text")"
  print_list "other_staged" "$text"
  text="$(git -c core.quotepath=false status --short -- ':/' "${EXCLUDES[@]}" | LC_ALL=C awk 'substr($0, 2, 1) != " "')"
  echo "not_given=$(count_lines "$text")"
  print_list "not_given" "$text"

  text="$(git_paths diff --cached --name-status -- "${NAMES[@]}")"
  echo "files=$(count_lines "$text")"
  print_list "file" "$text" all
  print_list "binary" "$(git_paths diff --cached --numstat -- "${NAMES[@]}" | LC_ALL=C sed -n 's/^-	-	//p')" all
  text="$(secret_hits)"
  echo "secret=$(count_lines "$text")"
  print_list "secret" "$text" all

  # What was shown, kept for `commit`.
  mkdir -p "$STATE" && run="$(mktemp -d "$STATE/run.XXXXXX")" || {
    echo "error=cannot write to $STATE; the paths stay staged"
    finish error 2
  }
  find "$STATE" -mindepth 1 -maxdepth 1 -type d -mtime +7 -exec rm -rf {} + 2>/dev/null
  if [ "$chars" -eq 1 ]; then
    LC_ALL="$loc" git_paths "${DIFF[@]}" -- "${NAMES[@]}" > "$run/diff.txt"
  else
    git_paths "${DIFF[@]}" -- "${NAMES[@]}" > "$run/diff.txt"
  fi && raw_staged > "$run/raw" && id="$(git hash-object --stdin < "$run/raw")" && [ -n "$id" ] || {
    rm -rf "$run"
    echo "error=git diff failed; the paths stay staged"
    finish error 2
  }
  id="${id:0:12}"
  printf '%s\0' "${NAMES[@]}" > "$run/names"

  size="$(wc -c < "$run/diff.txt" | tr -d ' ')"
  printf '\nstaged=%s\n' "$id" >> "$run/diff.txt"
  echo "diff_bytes=$size"
  if [ "$size" -gt "$DIFF_LIMIT" ]; then
    echo "diff_file=$run/diff.txt"
    echo "next=read diff_file to its last line, which is staged=<id>; then, in another call: commit --staged <id> -F <message file>"
  else
    echo "next=read the diff below to its last line, which is staged=<id>; then, in another call: commit --staged <id> -F <message file>"
  fi
  echo "status=staged"
  echo "[/$TAG]"
  if [ "$size" -le "$DIFF_LIMIT" ]; then
    echo ""
    cat "$run/diff.txt"
  fi
  # Last of all, so that the time it took to print does not count.
  printf '%s\n' "$id" > "$run/id"
  date +%s > "$run/at"
}

# --- commit ---

do_commit() {
  local id="" message="" run="" r at last=0 now rel err out changed
  while [ $# -gt 0 ]; do
    case "$1" in
      --staged)
        [ $# -ge 2 ] || { usage; die "--staged needs the id that stage printed"; }
        id="$2"; shift 2 ;;
      -F)
        [ $# -ge 2 ] || { usage; die "-F needs a file, or - for standard input"; }
        message="$2"; shift 2 ;;
      *) usage; die "unknown argument: $1 (the paths are the ones that stage showed)" ;;
    esac
  done
  [ -n "$id" ] || { usage; die "--staged <id> is required: the last line that stage printed"; }
  [ -n "$message" ] || { usage; die "a commit message is required (-F <file>, or -F - for standard input)"; }
  open_repo

  for r in "$STATE"/run.*; do
    [ -f "$r/at" ] && [ "$(cat "$r/id")" = "$id" ] || continue
    run="$r"
    at="$(cat "$r/at")"
    if [ "$at" -gt "$last" ]; then last="$at"; fi
  done
  if [ -z "$run" ]; then
    echo "error=stage did not print this id in this work tree, or it was committed already; nothing was committed"
    finish unknown 1
  fi
  now="$(date +%s)"
  if [ "$((now - last))" -lt "$MIN_SECONDS" ]; then
    echo "error=commit was called right after stage, in the same command, so nobody can have read the diff in between; nothing was committed"
    echo "fix=read the diff that stage printed, and call commit again on its own"
    finish too-soon 1
  fi

  if [ "$message" = - ]; then
    cat > "$run/message"
  elif [ -f "$message" ]; then
    cat -- "$message" > "$run/message"
  else
    die "no such message file: $message"
  fi
  LC_ALL=C grep -aq '[^[:space:]]' "$run/message" || die "the commit message is empty"

  # Stage again, so that an edit made since shows as a difference.
  cd "$TOP" || die "cannot enter $TOP"
  NAMES=()
  while IFS= read -r -d '' rel; do NAMES+=("$rel"); done < "$run/names"
  for rel in "${NAMES[@]}"; do
    if exists "$rel" || [ -n "$(git_paths ls-files -- "$rel")" ]; then
      if ! err="$(git_paths add -- "$rel" 2>&1)"; then
        print_list "failed" "$rel: $err" all
        echo "error=git add failed; nothing was committed"
        finish error 2
      fi
    fi
  done
  raw_staged > "$run/raw.now" || { echo "error=git diff failed; nothing was committed"; finish error 2; }
  if ! cmp -s "$run/raw" "$run/raw.now"; then
    changed="$(LC_ALL=C sort "$run/raw" "$run/raw.now" | LC_ALL=C uniq -u | LC_ALL=C cut -f 2- | LC_ALL=C sort -u)"
    print_list "changed" "$changed" all
    echo "error=the files above are not what stage showed: they were edited, or another commit changed them; nothing was committed"
    echo "fix=run stage again and read the diff"
    finish changed 1
  fi

  if ! out="$(git_paths commit -q -F "$run/message" -- "${NAMES[@]}" 2>&1)"; then
    print_list "git" "$out" all
    echo "error=git commit failed; the paths stay staged"
    finish error 2
  fi
  print_list "git" "$out" all
  echo "commit=$(git rev-parse --short HEAD)"
  print_list "message" "$(git log -1 --format=%B)" all
  print_list "committed" "$(git -c core.quotepath=false show --name-status --format= HEAD)" all
  out="$(git -c core.quotepath=false status --short)"
  echo "remaining=$(count_lines "$out")"
  print_list "remaining" "$out"

  git -c core.quotepath=false diff-tree --root -r --no-commit-id --raw --no-abbrev --no-renames HEAD > "$run/raw.now"
  if cmp -s "$run/raw" "$run/raw.now"; then r=committed; else r=committed-differs; fi
  if [ "$r" = committed-differs ]; then
    echo "differs=the commit is not what stage showed (a hook of the repository can do that): read git show HEAD"
  fi
  for run in "$STATE"/run.*; do
    if [ "$(cat "$run/id" 2>/dev/null)" = "$id" ]; then rm -rf "$run"; fi
  done
  finish "$r" 0
}

case "${1:-}" in
  -h|--help) usage; exit 0 ;;
esac
echo "[$TAG]"
case "${1:-}" in
  stage) shift; do_stage "$@" ;;
  commit) shift; do_commit "$@" ;;
  "") usage; die "say what to do: stage or commit" ;;
  *) usage; die "unknown command: $1 (stage or commit)" ;;
esac
