#!/bin/bash
# kaizen-git-state.sh — Is a directory in a git work tree, or can that not be told?
#
# Usage: kaizen-git-state.sh <dir>
#
# git answers "not a git repository" (exit 128) for a .git that it cannot enter
# in the same words as for a directory without one. When a directory further up
# is a repository, it leaves the closed one out and answers for the one above,
# with exit 0. A caller that asks git alone then says "nothing is uncommitted"
# or "not a git repository", and nobody learns that it could not look.
#
# So the nearest .git above <dir> is looked for first, and git is asked about
# that place: a .git that is there and that git does not open is "cannot be
# told". That covers a .git without the permission to enter it, a directory
# owned by someone else (safe.directory), a worktree whose repository is gone,
# and a .git that is no repository.
#
# A .git that git opens, but does not reach from <dir> (another file system in
# between, GIT_CEILING_DIRECTORIES), leaves <dir> outside git: exit 1.
#
# With GIT_DIR set, git looks for no .git: it answers for the repository that
# GIT_DIR names, and takes the directory it is asked about for the top of the
# work tree, whichever that is, unless a work tree is named as well
# (GIT_WORK_TREE, core.worktree). The hooks of a worktree run like that. Asked
# about knowledge/ from such a hook, git says yes for the repository of the
# project, and a commit would put knowledge/ into it. So the answer counts only
# when it is the one that git would give without GIT_DIR: the repository of the
# nearest .git, with the same top. Any other answer, and GIT_DIR naming what git
# does not open, is "cannot be told". Where there is no .git, <dir> is outside
# git, unless a named work tree holds it.
#
# GIT_INDEX_FILE does not change this answer, but what git says after it. In the
# hooks of `git commit -- <paths>` and `git commit -a`, it is the absolute path of
# an index of the project, and GIT_DIR is not set. `git -C <knowledge>` then
# compares knowledge/ with the files of the project, and an add or a commit writes
# to the index of the project. So a script that runs git in knowledge/ unsets it
# first; it cannot be done here, for the caller. The other variables stay: GIT_DIR
# and GIT_WORK_TREE may name knowledge/ on purpose. In a script that asks about the
# project (kaizen-ref-grep.py, kaizen-init.sh check-ignore), and in the gate as a
# hook of its own (kaizen-check-refs.py --staged), the index of the hook is right.
#
# Without a git command, a .git that is there cannot be told either. Where there
# is none, <dir> is outside git all the same.
#
# The one place that decides this: the other scripts call it instead of reading
# the exit code of `git rev-parse` as "not a git repository", and do not ask
# first whether git is installed.
#
# Output: nothing, or with exit 2 one line that says what could not be read.
#
# Exit codes:
#   0 = in a git work tree
#   1 = not in one (a bare repository has none)
#   2 = cannot be told
#   3 = usage error, or <dir> cannot be entered

set -uo pipefail
export LC_ALL=C
unset CDPATH

if [ $# -ne 1 ] || [ -z "$1" ]; then
  echo "Usage: kaizen-git-state.sh <dir>" >&2
  exit 3
fi
DIR="$(cd -- "$1" 2>/dev/null && pwd -P)" || { echo "cannot enter $1" >&2; exit 3; }

# cannot_tell <reason>
cannot_tell() {
  printf '%s\n' "$1"
  exit 2
}

# fatal_line <what git said> — the line that says why it failed
fatal_line() {
  local fatal
  fatal="$(grep '^fatal: ' <<<"$1")" || fatal="$1"
  head -n 1 <<<"$fatal"
}

# physical <dir> — with every symlink resolved; as given when it cannot be entered
physical() { (cd -- "$1" 2>/dev/null && pwd -P) || printf '%s\n' "$1"; }

# The nearest .git, from DIR upwards. A dangling symlink counts as one.
TOP=""
d="$DIR"
while :; do
  if [ -e "${d%/}/.git" ] || [ -L "${d%/}/.git" ]; then TOP="$d"; break; fi
  [ "$d" != "/" ] || break
  d="${d%/*}"
  [ -n "$d" ] || d="/"
done
DOT_GIT="${TOP%/}/.git"

if ! command -v git >/dev/null 2>&1; then
  [ -n "$TOP" ] || exit 1
  cannot_tell "$DOT_GIT is there, but the git command was not found"
fi

# git_dir_of_top — the repository that the .git in TOP leads to
git_dir_of_top() { (unset GIT_DIR; git -C "$TOP" rev-parse --absolute-git-dir); }

# work_tree — the top of the work tree that git sees from DIR
work_tree() { git -C "$DIR" rev-parse --show-toplevel 2>/dev/null; }

OWN=""
if [ -n "$TOP" ]; then
  if ! said="$(git_dir_of_top 2>/dev/null)"; then
    said="$(git_dir_of_top 2>&1)" || true
    cannot_tell "$DOT_GIT is there, but git does not open it (check its permissions and owner): $(fatal_line "$said")"
  fi
  OWN="$(physical "$said")"
  # A directory that git leaves out: the answer is about a repository above it.
  if [ ! -f "$DOT_GIT" ] && [ "$(physical "$DOT_GIT")" != "$OWN" ]; then
    cannot_tell "$DOT_GIT is there, but git does not open it (check its permissions and owner): it answers for $OWN instead"
  fi
fi

if [ -n "${GIT_DIR+set}" ]; then
  if ! said="$(git -C "$DIR" rev-parse --absolute-git-dir 2>/dev/null)"; then
    said="$(git -C "$DIR" rev-parse --absolute-git-dir 2>&1)" || true
    cannot_tell "GIT_DIR is set to '$GIT_DIR', and git does not open it from $DIR: $(fatal_line "$said")"
  fi
  said="$(physical "$said")"
  if [ -n "$TOP" ]; then
    [ "$said" = "$OWN" ] ||
      cannot_tell "GIT_DIR is set to '$GIT_DIR', so git answers for $said instead of $OWN"
    with="$(work_tree)" || with="none"
    without="$(unset GIT_DIR GIT_WORK_TREE; work_tree)" || without="none"
    [ "$with" = "$without" ] ||
      cannot_tell "GIT_DIR is set to '$GIT_DIR', so git takes $with for the top of the work tree instead of $without"
  elif [ -z "${GIT_WORK_TREE:-}" ] && ! git -C "$DIR" config --get core.worktree >/dev/null 2>&1; then
    exit 1   # no work tree is named: git only took DIR for one
  fi
fi

[ "$(git -C "$DIR" rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ] || exit 1
exit 0
