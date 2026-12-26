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
# The one place that decides this: the other scripts call it instead of reading
# the exit code of `git rev-parse` as "not a git repository". Whether git is
# installed is for the caller to ask first; without it the answer is exit 1.
#
# Output: nothing, or with exit 2 one line that says what could not be read.
#
# Exit codes:
#   0 = in a git work tree
#   1 = not in one (a bare repository has none; or no git command)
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
command -v git >/dev/null 2>&1 || exit 1

# cannot_tell <directory that holds the .git> <what git said>
cannot_tell() {
  printf '%s\n' "${1%/}/.git is there, but git does not open it (check its permissions and owner): $2"
  exit 2
}

# The nearest .git, from DIR upwards. A dangling symlink counts as one.
# With GIT_DIR set, git looks for none.
TOP=""
if [ -z "${GIT_DIR:-}" ]; then
  d="$DIR"
  while :; do
    if [ -e "${d%/}/.git" ] || [ -L "${d%/}/.git" ]; then TOP="$d"; break; fi
    [ "$d" != "/" ] || break
    d="${d%/*}"
    [ -n "$d" ] || d="/"
  done
fi

if [ -n "$TOP" ]; then
  if ! said="$(git -C "$TOP" rev-parse --absolute-git-dir 2>/dev/null)"; then
    said="$(git -C "$TOP" rev-parse --absolute-git-dir 2>&1)" || true
    fatal="$(grep '^fatal: ' <<<"$said")" || fatal="$said"
    cannot_tell "$TOP" "$(head -n 1 <<<"$fatal")"
  fi
  # A directory that git leaves out: the answer is about a repository above it.
  if [ ! -f "${TOP%/}/.git" ]; then
    own="$(cd -- "${TOP%/}/.git" 2>/dev/null && pwd -P)" || own=""
    got="$(cd -- "$said" 2>/dev/null && pwd -P)" || got="$said"
    [ "$own" = "$got" ] || cannot_tell "$TOP" "it answers for $got instead"
  fi
fi

[ "$(git -C "$DIR" rev-parse --is-inside-work-tree 2>/dev/null)" = "true" ] || exit 1
exit 0
