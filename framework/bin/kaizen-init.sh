#!/bin/bash
# kaizen-init.sh — Helper script for kaizen-init-project skill
# Extracts mechanical processing into a testable shell script.
#
# Usage: bash kaizen-init.sh <subcommand>
# Subcommands:
#   verify                        — Validate environment and list registries
#                                   Output includes knowledge_git=yes|no|unknown (git status of knowledge dir;
#                                   unknown: a .git is there that cannot be read, see knowledge_git_reason=)
#                                   and initialized=yes|no (is $PWD a project that is already set up),
#                                   and one `registry: <name> lang=<en|ja>` line per registry: the
#                                   language in which the documents of a project are made there.
#                                   A reason follows in parentheses when it is not what .lang says
#                                   (lang=unknown: it cannot be read)
#   list-registries               — List registry names (one per line)
#   validate-registry-name <name> — Validate a registry name
#   validate-project-id <id>      — Validate a project ID (rejects generic words)
#   check-links [project_dir]     — Compare the project's .claude/ links with the
#                                   distributed skills/commands/agents (read-only)
#   sync-links [project_dir]      — Create missing links and remove dangling ones
#                                   (idempotent; never touches non-kaizen entries)
#   check-ignore [project_dir]    — Would git leave the links that initialization creates
#                                   (knowledge, .claude/*/kaizen-*) out of a commit? (read-only)
#   add-ignore [project_dir]      — Append the lines check-ignore reports to .gitignore
#                                   (idempotent; existing lines are not changed)
#
# Exit codes: 0=success, 1=validation/environment error, 2=usage error,
#             3=valid but generic project ID
# Exit codes (check-links): 0=clean (foreign entries alone do not count as drift),
#             1=drift found (missing or dangling), 2=usage error,
#             3=cannot determine (project dir missing / nothing distributed /
#             a directory of links cannot be read)
# Exit codes (sync-links):  0=in sync after the run, 1=a link operation failed,
#             2=usage error, 3=cannot determine
# Exit codes (check-ignore): 0=clean, 1=drift (a line is missing, or a link is already
#             tracked), 2=usage error, 3=cannot determine (no git, project dir missing,
#             a directory of links cannot be read, a .git that git does not open)
# Exit codes (add-ignore):  0=no line is missing after the run, 1=could not be written or
#             a link is still not ignored, 2=usage error, 3=cannot determine

set -euo pipefail

# Auto-detect KAIZEN_CLI_DIR from script location (bin/ -> framework/ -> repo root)
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
KAIZEN_CLI_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

# Shared slug rule for registry names and project IDs (single source of truth)
readonly SLUG_PATTERN='^[a-z0-9][a-z0-9-]*$'
readonly SLUG_RULE="must match $SLUG_PATTERN (lowercase letters, numbers, hyphens; must start with letter or number)"

# is_valid_slug <value> — returns 0 if valid, 1 otherwise
is_valid_slug() {
  grep -qE "$SLUG_PATTERN" <<<"$1"
}

# shut <path>... — the first of the paths that is there but cannot be read: a
# file without the permission, a directory that cannot be listed or entered.
# Nothing, and 1, when there is none. A glob over such a directory and [ -f ] on
# what is in it both say "no file", without an error. Name a directory before
# what is in it: a path in a closed directory looks like one that is not there.
shut() {
  local p
  for p in "$@"; do
    [ -e "$p" ] || continue
    if [ ! -r "$p" ] || { [ -d "$p" ] && [ ! -x "$p" ]; }; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

# --- verify subcommand ---

do_verify() {
  local status="ok"
  local error=""
  local knowledge_dir=""
  local registries=""
  local reg_output=""
  local template_dir="$KAIZEN_CLI_DIR/framework/templates"

  # 1. Validate KAIZEN_CLI_DIR (framework/ must exist)
  if [ ! -d "$KAIZEN_CLI_DIR/framework" ]; then
    status="error"
    error="KAIZEN_CLI_DIR is invalid: $KAIZEN_CLI_DIR/framework not found"
  fi

  # 2. Check KAIZEN_KNOWLEDGE_DIR environment variable
  if [ "$status" = "ok" ]; then
    if [ -z "${KAIZEN_KNOWLEDGE_DIR:-}" ]; then
      status="error"
      error="KAIZEN_KNOWLEDGE_DIR is not set"
    elif [ ! -d "$KAIZEN_KNOWLEDGE_DIR" ]; then
      status="error"
      error="KAIZEN_KNOWLEDGE_DIR directory does not exist: $KAIZEN_KNOWLEDGE_DIR"
    elif shut "$KAIZEN_KNOWLEDGE_DIR" >/dev/null; then
      status="error"
      error="KAIZEN_KNOWLEDGE_DIR cannot be read: $KAIZEN_KNOWLEDGE_DIR (check its permissions)"
    else
      knowledge_dir="$KAIZEN_KNOWLEDGE_DIR"
    fi
  fi

  # 3. List registries (subdirectories of KAIZEN_KNOWLEDGE_DIR)
  if [ "$status" = "ok" ]; then
    reg_output="$(do_list_registries "$knowledge_dir")"
    if [ -n "$reg_output" ]; then
      registries="$(printf '%s' "$reg_output" | tr '\n' ',')"
    fi
  fi

  # 4. Check git status of knowledge directory
  local knowledge_git="no"
  if [ "$status" = "ok" ]; then
    knowledge_git="$(git_state "$knowledge_dir")"
  fi

  # 5. Check template directory
  if [ "$status" = "ok" ] && [ ! -d "$template_dir" ]; then
    status="error"
    error="Template directory not found: $template_dir"
  fi

  # 6. Is the current directory a project that is already set up? Both have to be
  #    there: a fresh clone has docs/ but no knowledge/ (a link is not committed),
  #    and a dangling knowledge link gives access to nothing (-d follows the link).
  local initialized="no"
  if [ -d knowledge ] && [ -f docs/PROJECT_SUMMARY.md ]; then
    initialized="yes"
  elif [ "$status" = "ok" ] && shut docs >/dev/null; then
    status="error"
    error="docs/ cannot be read (check its permissions): whether this project is already set up was not judged"
  fi

  # Output structured result
  echo "[kaizen-verify]"
  echo "status=$status"
  if [ "$status" = "ok" ]; then
    echo "kaizen_cli_dir=$KAIZEN_CLI_DIR"
    echo "knowledge_dir=$knowledge_dir"
    echo "registries=$registries"
    local name
    while IFS= read -r name; do
      [ -z "$name" ] || echo "registry: $name lang=$(registry_lang "$knowledge_dir/$name")"
    done <<<"$reg_output"
    echo "knowledge_git=${knowledge_git%% *}"
    [ "${knowledge_git%% *}" != "unknown" ] || echo "knowledge_git_reason=${knowledge_git#* }"
    echo "template_dir=$template_dir"
    echo "initialized=$initialized"
  else
    echo "error=$error"
  fi
  echo "[/kaizen-verify]"

  if [ "$status" = "error" ]; then
    return 1
  fi
  return 0
}

# registry_lang <registry_dir> — the language of the templates that are used for
# a project of this registry. The fallback to en is the one of setup.sh and
# kaizen-registry.sh; the reason in parentheses says that it was taken.
registry_lang() {
  local lang
  if shut "$1" "$1/.lang" >/dev/null; then
    echo "unknown (.lang cannot be read: check the permissions)"
  elif [ ! -f "$1/.lang" ]; then
    echo "en (no .lang)"
  else
    lang="$(tr -d '[:space:]' < "$1/.lang")"
    if is_valid_slug "$lang" && [ -d "$KAIZEN_CLI_DIR/framework/templates/$lang" ]; then
      echo "$lang"
    else
      echo "en (no templates for the language in .lang: '$lang')"
    fi
  fi
}

# git_state <dir> — yes | no: is it in a git work tree? `unknown` and the reason
# (after a space) when a .git is there that git does not open.
git_state() {
  local why rc=0
  why="$(bash "$SCRIPT_DIR/kaizen-git-state.sh" "$1" 2>&1)" || rc=$?
  case "$rc" in
    0) echo "yes" ;;
    1) echo "no" ;;
    *) echo "unknown ${why:-kaizen-git-state.sh exited $rc}" ;;
  esac
}

# --- list-registries subcommand ---

do_list_registries() {
  local knowledge_dir="${1:-${KAIZEN_KNOWLEDGE_DIR:-}}"

  if [ -z "$knowledge_dir" ]; then
    echo "Error: No knowledge directory specified and KAIZEN_KNOWLEDGE_DIR is not set" >&2
    return 1
  fi
  if [ ! -d "$knowledge_dir" ]; then
    echo "Error: Directory does not exist: $knowledge_dir" >&2
    return 1
  fi
  if shut "$knowledge_dir" >/dev/null; then
    echo "Error: Directory cannot be read: $knowledge_dir" >&2
    return 1
  fi

  for entry in "$knowledge_dir"/*/; do
    [ -d "$entry" ] || continue
    basename "$entry"
  done
  return 0
}

# --- validate-registry-name subcommand ---

do_validate_registry_name() {
  local name="${1:-}"

  if [ -z "$name" ]; then
    echo "Error: Registry name is required" >&2
    return 2
  fi

  if is_valid_slug "$name"; then
    return 0
  else
    echo "Error: Registry name $SLUG_RULE" >&2
    return 1
  fi
}

# --- validate-project-id subcommand ---

do_validate_project_id() {
  local id="${1:-}"
  local generic="tmp work project test new app dev sandbox"

  if [ -z "$id" ]; then
    echo "Error: Project ID is required" >&2
    return 2
  fi

  if ! is_valid_slug "$id"; then
    echo "Error: Project ID $SLUG_RULE" >&2
    return 1
  fi

  for w in $generic; do
    if [ "$id" = "$w" ]; then
      echo "Warning: Project ID '$id' is too generic; choose a more descriptive name" >&2
      return 3
    fi
  done

  return 0
}

# --- check-links / sync-links subcommands ---
#
# Distributed items are linked into each project one by one, so a project does
# not receive items added after its last init, and keeps dangling links to items
# that were renamed or removed. Both failures are silent in Claude Code.
#
# Categories (item = <kind>/<name>, e.g. commands/kaizen-foo.md):
#   missing  — distributed, but nothing exists at the project path
#   dangling — a kaizen-* symlink in the project whose target no longer exists
#   foreign  — distributed name exists in the project but is not a link to the
#              distributed item (a copy, or a link to another location).
#              Listed for information only: copying an item is the documented
#              way to customize it, so it is neither drift nor modified.

readonly LINK_KINDS="skills commands agents"
# Linked globally by setup.sh, so it is not linked per project.
readonly GLOBAL_ONLY_SKILL="kaizen-init-project"

# links_shut <project_dir> — a directory of either side that cannot be read: the
# links in it would be reported as missing, or the items in it not expected.
links_shut() {
  local dist="$KAIZEN_CLI_DIR/framework/.claude" own="$1/.claude"
  shut "$dist" "$dist/skills" "$dist/commands" "$dist/agents" \
    "$own" "$own/skills" "$own/commands" "$own/agents"
}

# list_expected <kind> — names that should exist under <project>/.claude/<kind>/
list_expected() {
  local kind="$1"
  local src="$KAIZEN_CLI_DIR/framework/.claude/$kind"
  local entry name

  [ -d "$src" ] || return 0
  for entry in "$src"/kaizen-*; do
    [ -e "$entry" ] || continue
    name="$(basename "$entry")"
    if [ "$kind" = "skills" ]; then
      [ -d "$entry" ] || continue
      [ "$name" != "$GLOBAL_ONLY_SKILL" ] || continue
    else
      [ -f "$entry" ] || continue
      case "$name" in *.md) ;; *) continue ;; esac
    fi
    echo "$name"
  done
}

# scan_links <project_dir> — fills LINKS_* globals (newline-separated lists).
# Strings instead of arrays: empty arrays break under `set -u` on bash 3.2.
scan_links() {
  local project_dir="$1"
  local kind name src dest entry

  LINKS_EXPECTED=0
  LINKS_MISSING=""
  LINKS_DANGLING=""
  LINKS_FOREIGN=""

  for kind in $LINK_KINDS; do
    src="$KAIZEN_CLI_DIR/framework/.claude/$kind"

    # Dangling: any kaizen-* symlink in the project that resolves to nothing.
    for entry in "$project_dir/.claude/$kind"/kaizen-*; do
      if [ -L "$entry" ] && [ ! -e "$entry" ]; then
        LINKS_DANGLING="${LINKS_DANGLING}${kind}/$(basename "$entry")"$'\n'
      fi
    done

    while IFS= read -r name; do
      [ -n "$name" ] || continue
      LINKS_EXPECTED=$((LINKS_EXPECTED + 1))
      dest="$project_dir/.claude/$kind/$name"
      if [ -L "$dest" ] && [ ! -e "$dest" ]; then
        :  # dangling — already recorded above
      elif [ ! -e "$dest" ]; then
        LINKS_MISSING="${LINKS_MISSING}${kind}/${name}"$'\n'
      elif [ ! -L "$dest" ] || [ ! "$dest" -ef "$src/$name" ]; then
        LINKS_FOREIGN="${LINKS_FOREIGN}${kind}/${name}"$'\n'
      fi
    done < <(list_expected "$kind")
  done
}

# count_lines <newline-separated list> — number of non-empty lines
count_lines() {
  local n=0 line
  while IFS= read -r line; do
    if [ -n "$line" ]; then
      n=$((n + 1))
    fi
  done <<<"$1"
  echo "$n"
}

# print_items <label> <project_dir> <list> — one "<label>: <item>[ detail]" per line
print_items() {
  local label="$1" project_dir="$2" list="$3"
  local item path
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    path="$project_dir/.claude/$item"
    case "$label" in
      dangling)
        echo "$label: $item -> $(readlink "$path" 2>/dev/null || echo '?')" ;;
      foreign)
        if [ -L "$path" ]; then
          echo "$label: $item -> $(readlink "$path" 2>/dev/null || echo '?')"
        else
          echo "$label: $item (not a symlink)"
        fi ;;
      *)
        echo "$label: $item" ;;
    esac
  done <<<"$list"
}

# resolve_links_target <subcommand> [project_dir] — validates args, runs the scan.
# Sets LINKS_PROJECT_DIR. Returns 2 (usage) or 3 (cannot determine) after
# printing an error block.
resolve_links_target() {
  local sub="$1"; shift
  if [ "$#" -gt 1 ]; then
    echo "Usage: kaizen-init.sh $sub [project_dir]" >&2
    return 2
  fi

  local project_dir="${1:-$PWD}"
  local error="" closed
  if [ ! -d "$project_dir" ]; then
    error="project directory does not exist: $project_dir"
  elif closed="$(links_shut "$project_dir")"; then
    error="$closed cannot be read (check its permissions): the links were not judged"
  else
    project_dir="$(cd "$project_dir" && pwd)"
    scan_links "$project_dir"
    if [ "$LINKS_EXPECTED" -eq 0 ]; then
      # Zero expected items means the distribution is unreadable, not "clean".
      error="no distributed kaizen-* items found under $KAIZEN_CLI_DIR/framework/.claude"
    fi
  fi

  if [ -n "$error" ]; then
    echo "[kaizen-links]"
    echo "status=error"
    echo "error=$error"
    echo "[/kaizen-links]"
    return 3
  fi
  LINKS_PROJECT_DIR="$project_dir"
  return 0
}

readonly FOREIGN_NOTE="foreign entries are customized copies or links to another location; they are left untouched (remove one and run sync-links to restore the distributed version)"

do_check_links() {
  local rc=0
  resolve_links_target check-links "$@" || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"

  local project_dir="$LINKS_PROJECT_DIR"
  local n_missing n_dangling n_foreign status="clean"
  n_missing="$(count_lines "$LINKS_MISSING")"
  n_dangling="$(count_lines "$LINKS_DANGLING")"
  n_foreign="$(count_lines "$LINKS_FOREIGN")"
  if [ $((n_missing + n_dangling)) -gt 0 ]; then
    status="drift"
  fi

  echo "[kaizen-links]"
  echo "status=$status"
  echo "project_dir=$project_dir"
  echo "expected=$LINKS_EXPECTED"
  echo "missing=$n_missing"
  echo "dangling=$n_dangling"
  echo "foreign=$n_foreign"
  print_items missing "$project_dir" "$LINKS_MISSING"
  print_items dangling "$project_dir" "$LINKS_DANGLING"
  print_items foreign "$project_dir" "$LINKS_FOREIGN"
  if [ $((n_missing + n_dangling)) -gt 0 ]; then
    echo "fix=bash \"$SCRIPT_DIR/kaizen-init.sh\" sync-links \"$project_dir\""
  fi
  if [ "$n_foreign" -gt 0 ]; then
    echo "note=$FOREIGN_NOTE"
  fi
  echo "[/kaizen-links]"

  [ "$status" = "clean" ] || return 1
  return 0
}

do_sync_links() {
  local rc=0
  resolve_links_target sync-links "$@" || rc=$?
  [ "$rc" -eq 0 ] || return "$rc"

  local project_dir="$LINKS_PROJECT_DIR"
  local item path removed="" linked="" failed=""

  # 1) Remove dangling kaizen-* symlinks (re-checked right before removal).
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    path="$project_dir/.claude/$item"
    if [ -L "$path" ] && [ ! -e "$path" ]; then
      if rm -f "$path"; then
        removed="${removed}${item}"$'\n'
      else
        failed="${failed}${item}"$'\n'
      fi
    fi
  done <<<"$LINKS_DANGLING"

  # 2) Re-scan: a dangling link under a distributed name is now missing.
  scan_links "$project_dir"

  # 3) Create missing links.
  while IFS= read -r item; do
    [ -n "$item" ] || continue
    path="$project_dir/.claude/$item"
    if mkdir -p "$(dirname "$path")" \
      && ln -s "$KAIZEN_CLI_DIR/framework/.claude/$item" "$path"; then
      linked="${linked}${item}"$'\n'
    else
      failed="${failed}${item}"$'\n'
    fi
  done <<<"$LINKS_MISSING"

  local n_linked n_removed n_foreign n_failed status="unchanged"
  n_linked="$(count_lines "$linked")"
  n_removed="$(count_lines "$removed")"
  n_foreign="$(count_lines "$LINKS_FOREIGN")"
  n_failed="$(count_lines "$failed")"
  if [ $((n_linked + n_removed)) -gt 0 ]; then
    status="synced"
  fi
  if [ "$n_failed" -gt 0 ]; then
    status="error"
  fi

  echo "[kaizen-links]"
  echo "status=$status"
  echo "project_dir=$project_dir"
  echo "expected=$LINKS_EXPECTED"
  echo "linked=$n_linked"
  echo "removed=$n_removed"
  echo "foreign=$n_foreign"
  print_items linked "$project_dir" "$linked"
  print_items removed "$project_dir" "$removed"
  print_items foreign "$project_dir" "$LINKS_FOREIGN"
  print_items failed "$project_dir" "$failed"
  if [ "$n_foreign" -gt 0 ]; then
    echo "note=$FOREIGN_NOTE"
  fi
  if [ "$n_failed" -gt 0 ]; then
    echo "error=$n_failed link operation(s) failed"
  fi
  echo "[/kaizen-links]"

  [ "$n_failed" -eq 0 ] || return 1
  return 0
}

# --- check-ignore / add-ignore subcommands ---
#
# The links hold machine-specific absolute paths and point at private knowledge,
# so they do not belong in a project's repository. git is asked about each path
# instead of comparing the text of .gitignore: "/knowledge/" looks right and does
# not match a symlink, while a line such as "/.claude/" covers three of ours.
#
#   missing — a line to add: at least one of the links it stands for is not ignored
#   keep    — a line to add with it: a customized copy under a distributed name that
#             the new pattern would hide although it can be committed today
#   hidden  — a customized copy that is ignored already (information only)
#   tracked — a link that is in the index; an ignore line has no effect on it
#
# A project that is not a git repository yet is judged as well (repo=no), against
# an empty throwaway repository: the lines are wanted before the first `git add`.

readonly IGNORE_HEADER="# Links created by Kaizen-CLI (machine-specific; knowledge/ is private)"

# ignore_git <args...> — git, run for the project in the current directory
ignore_git() {
  if [ -n "$IGNORE_TMP" ]; then
    git --git-dir="$IGNORE_TMP" --work-tree=. "$@"
  else
    git "$@"
  fi
}

# is_ignored <path> — 0=ignored, 1=not ignored; a failure of git sets IGNORE_ERROR.
# --no-index: a tracked path is judged by the patterns too.
is_ignored() {
  local rc=0 out
  out="$(ignore_git check-ignore -q --no-index -- "$1" 2>&1)" || rc=$?
  if [ "$rc" -gt 1 ]; then
    IGNORE_ERROR="git check-ignore failed for $1: $out"
  fi
  [ "$rc" -eq 0 ]
}

# scan_ignore — for the current directory; fills IGNORE_* globals.
scan_ignore() {
  local kind name path entry line_missing copies

  IGNORE_MISSING=""
  IGNORE_KEEP=""
  IGNORE_HIDDEN=""
  IGNORE_TRACKED=""
  IGNORE_ERROR=""

  # A real directory called knowledge is not ours to ignore.
  if [ -L knowledge ] || [ ! -e knowledge ]; then
    is_ignored knowledge || IGNORE_MISSING="/knowledge"$'\n'
  fi

  for kind in $LINK_KINDS; do
    line_missing="no"
    while IFS= read -r name; do
      [ -n "$name" ] || continue
      path=".claude/$kind/$name"
      if [ -e "$path" ] && [ ! -L "$path" ]; then continue; fi
      is_ignored "$path" || line_missing="yes"
    done < <(list_expected "$kind")

    copies=""
    for entry in ".claude/$kind"/kaizen-*; do
      if [ ! -e "$entry" ] || [ -L "$entry" ]; then continue; fi
      if is_ignored "$entry"; then
        if [ -z "$(ignore_git ls-files -- "$entry" 2>/dev/null)" ]; then
          IGNORE_HIDDEN="${IGNORE_HIDDEN}${kind}/$(basename "$entry")"$'\n'
        fi
      else
        copies="${copies}!/${entry}"$'\n'
      fi
    done

    if [ "$line_missing" = "yes" ]; then
      IGNORE_MISSING="${IGNORE_MISSING}/.claude/${kind}/kaizen-*"$'\n'
      IGNORE_KEEP="${IGNORE_KEEP}${copies}"
    fi
  done

  # Mode 120000 = symlink: a customized copy in the index is meant to be there.
  IGNORE_TRACKED="$(ignore_git ls-files -s -- knowledge '.claude/skills/kaizen-*' \
    '.claude/commands/kaizen-*' '.claude/agents/kaizen-*' 2>/dev/null \
    | grep '^120000 ' | cut -f 2-)" || IGNORE_TRACKED=""

  [ -z "$IGNORE_ERROR" ]
}

# ignore_error <message> — the block for "cannot determine"
ignore_error() {
  echo "[kaizen-ignore]"
  echo "status=error"
  echo "error=$1"
  echo "[/kaizen-ignore]"
}

print_ignore_lines() {
  local label="$1" list="$2" item
  while IFS= read -r item; do
    [ -z "$item" ] || echo "$label: $item"
  done <<<"$list"
}

# run_ignore <check-ignore|add-ignore> [project_dir]
run_ignore() {
  local sub="$1"; shift
  if [ "$#" -gt 1 ]; then
    echo "Usage: kaizen-init.sh $sub [project_dir]" >&2
    return 2
  fi
  local project_dir="${1:-$PWD}" repo rc=0 closed
  if [ ! -d "$project_dir" ]; then
    ignore_error "project directory does not exist: $project_dir"
    return 3
  fi
  if closed="$(links_shut "$project_dir")"; then
    ignore_error "$closed cannot be read (check its permissions): the links were not judged"
    return 3
  fi
  if ! command -v git >/dev/null 2>&1; then
    ignore_error "git not found"
    return 3
  fi
  cd "$project_dir"
  project_dir="$(pwd)"

  if [ -z "$(list_expected skills)$(list_expected commands)$(list_expected agents)" ]; then
    ignore_error "no distributed kaizen-* items found under $KAIZEN_CLI_DIR/framework/.claude"
    return 3
  fi

  IGNORE_TMP=""
  repo="$(git_state .)"
  if [ "${repo%% *}" = "unknown" ]; then
    ignore_error "the project's repository cannot be read, so what git ignores was not judged: ${repo#* }"
    return 3
  fi
  if [ "$repo" = "no" ]; then
    IGNORE_TMP="$(mktemp -d)"
    trap 'rm -rf "$IGNORE_TMP"' EXIT
    git init -q --bare "$IGNORE_TMP" >/dev/null 2>&1 || rc=$?
    if [ "$rc" -ne 0 ]; then
      ignore_error "could not create a temporary git repository"
      return 3
    fi
  fi

  if ! scan_ignore; then
    ignore_error "$IGNORE_ERROR"
    return 3
  fi

  if [ "$sub" = "check-ignore" ]; then
    report_ignore "$project_dir" "$repo"
  else
    add_ignore "$project_dir" "$repo"
  fi
}

report_ignore() {
  local status="clean"
  if [ -n "$IGNORE_MISSING$IGNORE_TRACKED" ]; then status="drift"; fi

  echo "[kaizen-ignore]"
  echo "status=$status"
  echo "project_dir=$1"
  echo "repo=$2"
  print_ignore_lines missing "$IGNORE_MISSING"
  print_ignore_lines keep "$IGNORE_KEEP"
  print_ignore_lines hidden "$IGNORE_HIDDEN"
  print_ignore_lines tracked "$IGNORE_TRACKED"
  echo "[/kaizen-ignore]"
  [ "$status" = "clean" ]
}

add_ignore() {
  local added="$IGNORE_MISSING$IGNORE_KEEP" status="unchanged" error="" gap=""

  if [ -n "$added" ]; then
    status="added"
    if [ -s .gitignore ]; then
      gap=$'\n'
      # Without a second one, the first line would be glued to an unterminated last line.
      if [ -n "$(tail -c 1 .gitignore)" ]; then gap=$'\n\n'; fi
    fi
    # One simple command: a failed redirection of a { group; } passes `if !` unseen.
    if ! printf '%s%s\n%s' "$gap" "$IGNORE_HEADER" "$added" >> .gitignore; then
      status="error"
      error="could not write .gitignore"
      added=""
    elif ! scan_ignore; then
      status="error"
      error="$IGNORE_ERROR"
    elif [ -n "$IGNORE_MISSING" ]; then
      status="error"
      error="the lines were added, but a link is still not ignored (another ignore file may re-include it)"
    fi
  fi

  echo "[kaizen-ignore]"
  echo "status=$status"
  echo "project_dir=$1"
  echo "repo=$2"
  print_ignore_lines added "$added"
  if [ "$status" = "error" ]; then
    print_ignore_lines missing "$IGNORE_MISSING"
    echo "error=$error"
  fi
  print_ignore_lines hidden "$IGNORE_HIDDEN"
  print_ignore_lines tracked "$IGNORE_TRACKED"
  echo "[/kaizen-ignore]"
  [ "$status" != "error" ]
}

# --- Main dispatch ---

case "${1:-}" in
  verify) shift; do_verify "$@" ;;
  list-registries) shift; do_list_registries "$@" ;;
  validate-registry-name) shift; do_validate_registry_name "$@" ;;
  validate-project-id) shift; do_validate_project_id "$@" ;;
  check-links) shift; do_check_links "$@" ;;
  sync-links) shift; do_sync_links "$@" ;;
  check-ignore|add-ignore) run_ignore "$@" ;;
  *)
    echo "Usage: kaizen-init.sh <verify|list-registries|validate-registry-name|validate-project-id|check-links|sync-links|check-ignore|add-ignore>" >&2
    exit 2
    ;;
esac
