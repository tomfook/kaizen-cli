#!/bin/bash
# kaizen-check-knowledge.sh — Mechanical checks for knowledge/ files (Phase 1).
#
# Usage: bash kaizen-check-knowledge.sh [--links-only] [--since YYYY-MM-DD] [subdir]
#   subdir        path relative to $KAIZEN_KNOWLEDGE_DIR (default: whole tree)
#   --links-only  run only the link sections (5, 5b, 6): a quick check after
#                 files were moved or renamed
#   --since       origin of "changes since the last audit" (4b), instead of the
#                 latest entry of meta/AUDIT_HISTORY.md. A real date before
#                 today; whole-tree scan only. The growth list keeps the
#                 ledger's origin.
#   Arguments may come in any order. An unknown option, a second subdir, or a
#   bad date is an error (exit 1) — never silently the default mode.
#
# Note: projects/ below the knowledge directory is always excluded from
# scanning (a projects/ in the path above it does not count). The files under
# projects/details/ and projects/learnings/ are registry data automatically
# synced from each project's PROJECT_SUMMARY.md / LEARNINGS.md by
# /kaizen-update-docs — they are not knowledge content and must not be audited.
# meta/archive/ — the directory beside the audit ledger — holds frozen files
# (the old side of a rotated ledger, kaizen-rotate-ledger.py): nobody edits
# them again, so their size, their age and what they cite are not judged. The
# header says how many files were left out for that reason. Only that place:
# another directory that happens to be called archive/ is scanned as usual.
#
# A directory that cannot be listed (no permission, a find that fails) does not
# look like an empty one: the header names it ("not listed"), no section says
# "none", and the scan counts as incomplete. A link into such a directory is
# "not judged", not "not found". What is never scanned (projects/, .git,
# meta/archive/) is not entered, so it cannot make a scan incomplete.
#
# Checks:
#   1.  File inventory: lines, size in KB, size warnings. Two axes side by
#       side: lines (>600 / >800) measure how much was written, bytes
#       (>60KB / >100KB) measure what a reader has to load — a dense file
#       stops fitting into one Read long before it reaches 600 lines. One
#       pair of byte thresholds for every language (the conservative side).
#       The audit ledger (meta/AUDIT_HISTORY.md) only grows by appending: it
#       gets its own label (archive the oldest entries), never a split warning.
#       An INDEX.md is read whole to find one row, so its byte warning comes
#       earlier (>50KB instead of >60KB) and names what to do about the rows.
#   1c. Long lines (information only): lines over 3000 bytes.
#   2.  Freshness (days since the last update). The date is that of the last
#       commit (git log) when the knowledge directory is inside a git work
#       tree; otherwise the footer line (**Last updated** / **最終更新**).
#       A commit date moves with any edit, mechanical ones included: read it
#       as a priority for review, not as the day the content was reviewed.
#   3.  Files without a date (git: no commit yet / footer: no line).
#   4.  INDEX.md line-count deviation (±50 lines). Judged: rows that carry `~N`
#       and a link starting with `./` or `../` (the first one of the row).
#   4b. Changes since the last audit (whole-tree scan, git only): files added,
#       deleted, renamed, with the commit subject; growth in bytes of the
#       files over 60KB. The origin is the latest `### YYYY-MM-DD` heading
#       before today, outside code fences, in meta/AUDIT_HISTORY.md (entries
#       of projects/learnings/ are skipped). When $KAIZEN_KNOWLEDGE_DIR holds
#       several registries, each ledger found is the origin for its own
#       registry. Changes that reached the branch through a merge commit
#       carry the date of their own commit and may fall before the origin.
#   5.  Broken relative links (target inside knowledge/ does not exist).
#   5b. Relative links that resolve outside knowledge/ (they depend on where
#       the directory sits on one machine).
#       Both read what kaizen-extract-section.sh --unfenced prints (no python3
#       needed). A file with a code fence that is never closed is named as "not
#       read" below that line, and the scan counts as incomplete.
#   6.  Broken anchors / section references (kaizen-check-refs.py --corpus;
#       requires python3 — without it the check is skipped with a note and
#       the scan counts as incomplete).
#
# Output: Markdown, read by /kaizen-audit-knowledge and kaizen-knowledge-auditor.
# The last line is "==== result: scanned" or "==== result: incomplete (...)".
# Exit codes: findings are read from the output, never from the exit code.
#   0 = scanned
#   1 = environment or arguments (nothing was scanned)
#   2 = incomplete: a section could not be judged, or not in full (named in the
#       last line)

set -uo pipefail
# In a hook, this names an index of the project, not the one of knowledge/
# (kaizen-git-state.sh says more).
unset GIT_INDEX_FILE

if [ -z "${KAIZEN_KNOWLEDGE_DIR:-}" ]; then
    echo "Error: KAIZEN_KNOWLEDGE_DIR is not set" >&2
    exit 1
fi

KNOWLEDGE_DIR="$(cd "$KAIZEN_KNOWLEDGE_DIR" 2>/dev/null && pwd || true)"
if [ -z "$KNOWLEDGE_DIR" ] || [ ! -d "$KNOWLEDGE_DIR" ]; then
    echo "Error: KAIZEN_KNOWLEDGE_DIR does not point to a directory: $KAIZEN_KNOWLEDGE_DIR" >&2
    exit 1
fi

# Parse a YYYY-MM-DD date into epoch seconds at midnight (GNU date, then BSD
# date). Prints nothing when the date cannot be parsed. The time is given to
# BSD date explicitly: it fills the fields the format leaves out with the
# current time, which makes "N days ago" come out as N-1.
date_ts() {
    date -d "$1" +%s 2>/dev/null \
        || date -j -f "%Y-%m-%d %H:%M:%S" "$1 00:00:00" +%s 2>/dev/null || true
}

# True when $1 is a date that exists. BSD date rolls 02-31 over into March
# instead of failing, so the parsed date is printed back and compared.
valid_date() {
    local back
    case "$1" in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
        *) return 1 ;;
    esac
    back="$(date -d "$1" +%Y-%m-%d 2>/dev/null || date -j -f "%Y-%m-%d" "$1" +%Y-%m-%d 2>/dev/null || true)"
    [ "$back" = "$1" ]
}

LINKS_ONLY=0
STRUCT_SINCE=""
TARGET_SUBDIR=""
while [ $# -gt 0 ]; do
    case "$1" in
        --links-only)
            LINKS_ONLY=1; shift ;;
        --since)
            if [ $# -lt 2 ]; then
                echo "Error: --since needs a date (YYYY-MM-DD)" >&2
                exit 1
            fi
            STRUCT_SINCE="$2"; shift 2 ;;
        -*)
            printf 'Error: unknown option: %s\n' "$1" >&2
            exit 1 ;;
        *)
            if [ -n "$TARGET_SUBDIR" ]; then
                printf 'Error: only one subdirectory can be given (second: %s)\n' "$1" >&2
                exit 1
            fi
            TARGET_SUBDIR="$1"; shift
            # BSD find would put "//" into every path below "meta/", which the
            # patterns that leave meta/archive/ out do not match.
            while [ "${TARGET_SUBDIR%/}" != "$TARGET_SUBDIR" ]; do TARGET_SUBDIR="${TARGET_SUBDIR%/}"; done ;;
    esac
done

TODAY_YMD="$(date +%Y-%m-%d)"
if [ -n "$STRUCT_SINCE" ]; then
    # 4b is printed by the whole-tree scan only: an origin that nothing reads
    # is an error, not something to ignore.
    if [ "$LINKS_ONLY" -eq 1 ] || [ -n "$TARGET_SUBDIR" ]; then
        echo "Error: --since works with the whole-tree scan only (no --links-only, no subdir)" >&2
        exit 1
    fi
    if ! valid_date "$STRUCT_SINCE"; then
        printf 'Error: --since is not a real date (YYYY-MM-DD): %s\n' "$STRUCT_SINCE" >&2
        exit 1
    fi
    # From today on the list is always empty, which reads the same as "no change".
    if [ ! "$STRUCT_SINCE" \< "$TODAY_YMD" ]; then
        printf 'Error: --since must be before today (%s): %s\n' "$TODAY_YMD" "$STRUCT_SINCE" >&2
        exit 1
    fi
fi

if [ -n "$TARGET_SUBDIR" ]; then
    SCAN_PATH="$KNOWLEDGE_DIR/$TARGET_SUBDIR"
else
    SCAN_PATH="$KNOWLEDGE_DIR"
fi

if [ ! -d "$SCAN_PATH" ]; then
    echo "Error: directory does not exist: $SCAN_PATH" >&2
    exit 1
fi

TODAY_TS=$(date +%s)
# projects/ and meta/archive/ are matched below the knowledge directory only
# (its own, or a registry's): a knowledge directory that itself sits under
# such a path — ~/projects/knowledge is an ordinary place for one — is still
# scanned. A pattern that starts with "*/" also matches the part of the path
# above the knowledge directory, and the list comes out empty without an error.
#
# -prune, not -not -path: the latter still enters the directory, and one that
# cannot be read there would fail the scan of everything else. (Each place has
# two patterns: the directory itself, and what is below it when the scan starts
# there.) -H: a starting point that is a symbolic link is followed; without it
# find lists nothing, and exits 0.
SKIP=( -name .git
    -o -path "$KNOWLEDGE_DIR/projects" -o -path "$KNOWLEDGE_DIR/*/projects"
    -o -path "$KNOWLEDGE_DIR/projects/*" -o -path "$KNOWLEDGE_DIR/*/projects/*" )
ARCHIVE=( -path "$KNOWLEDGE_DIR/meta/archive" -o -path "$KNOWLEDGE_DIR/*/meta/archive"
    -o -path "$KNOWLEDGE_DIR/meta/archive/*" -o -path "$KNOWLEDGE_DIR/*/meta/archive/*" )
list_files() {
    find -H "$SCAN_PATH" \( "${SKIP[@]}" -o "${ARCHIVE[@]}" \) -prune -o -type f -name "*.md" -print
}

# A failed find prints less, or nothing: the same as a smaller directory. Its
# exit code is the only difference (pipefail passes it through the sort).
LIST_RC=0
files=$(list_files 2>/dev/null | sort) || LIST_RC=$?
LIST_ERRORS=""
if [ "$LIST_RC" -ne 0 ]; then
    # Once more for the messages alone: mixed into the list, they would be paths.
    LIST_ERRORS="$(list_files 2>&1 >/dev/null || true)"
    LIST_ERRORS="${LIST_ERRORS//"$KNOWLEDGE_DIR/"/}"
fi
ARCHIVED_RC=0
archived_n=$(find -H "$SCAN_PATH" \( "${SKIP[@]}" \) -prune -o -type f -name "*.md" \( "${ARCHIVE[@]}" \) -print 2>/dev/null \
    | wc -l | tr -d ' ') || ARCHIVED_RC=$?

# Where the dates come from. Decided once for the whole run: a mix (git for
# some files, footer for others) would put two kinds of date into one column.
# NO_GIT says why git is not used. A .git that git does not open (or that no git
# command is there for) is not "not a git repository": the dates fall back to
# the footer line, and the run is incomplete (GIT_WHY).
USE_GIT=0
NO_GIT="not a git repository"
GIT_WHY=""
git_rc=0
GIT_WHY="$(bash "$(dirname "${BASH_SOURCE[0]}")/kaizen-git-state.sh" "$KNOWLEDGE_DIR" 2>&1)" || git_rc=$?
case "$git_rc" in
    0) USE_GIT=1; GIT_WHY="" ;;
    1) GIT_WHY="" ;;
    *) NO_GIT="git cannot read the repository"
       GIT_WHY="${GIT_WHY:-kaizen-git-state.sh exited $git_rc}" ;;
esac

# Last-updated date of a file, YYYY-MM-DD; empty when there is none.
#   git:    date of the last commit that touched the file (empty: no commit yet)
#   footer: **Last updated**: / **最終更新**: line
extract_updated() {
    local file="$1"
    if [ "$USE_GIT" -eq 1 ]; then
        git -C "$KNOWLEDGE_DIR" log -1 --format=%ad --date=short -- "$file" 2>/dev/null || true
    else
        grep -E "^\*\*(Last updated|最終更新)\*\*: " "$file" 2>/dev/null \
            | head -1 | sed 's/.*: //' | tr -d '[:space:]' || true
    fi
}

# Lexical path normalization (resolves "." and ".." without touching the file
# system). Not realpath: its -m option is GNU-only, and a resolved symlink
# (/tmp on macOS) would no longer start with $KNOWLEDGE_DIR, which turns every
# link into "outside" without an error.
normpath() {
    local path="$1" out="" part
    local IFS=/
    set -f
    for part in $path; do
        case "$part" in
            ''|.) ;;
            ..)   out="${out%/*}" ;;
            *)    out="$out/$part" ;;
        esac
    done
    set +f
    printf '%s\n' "${out:-/}"
}

# Sections that could not be judged, for the last line and the exit code.
INCOMPLETE=""
mark_incomplete() {
    INCOMPLETE="${INCOMPLETE:+$INCOMPLETE; }$1"
}

# say_none — "nothing found". Only a complete list of files can support "none".
say_none() {
    if [ "$LIST_RC" -eq 0 ]; then
        echo "none"
    else
        echo "not judged in full: nothing found in the files that were listed (see \"not listed\" at the top)"
    fi
}

# out_of_sight <path> — true when a directory on the way cannot be entered: the
# file may be there, and [ -f ] says no all the same.
out_of_sight() {
    local d="${1%/*}"
    while [ -n "$d" ] && [ ! -e "$d" ]; do
        d="${d%/*}"
    done
    [ -n "$d" ] && [ -d "$d" ] && [ ! -x "$d" ]
}

# The reader of headings and code fences. What it prints starts with a line
# number ("<line>: <text>"); its note about a code fence that is never closed
# does not, so both can be read from one stream.
EXTRACT_SECTION="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/kaizen-extract-section.sh"

# open_fence_line — from that output on stdin, the line of the open fence
# (nothing when every fence is closed).
open_fence_line() {
    sed -n 's/^Note: the code fence opened at line \([0-9][0-9]*\) is never closed.*/\1/p'
}

# ---- Header -------------------------------------------------------------

if [ -n "$TARGET_SUBDIR" ]; then
    target_label="$TARGET_SUBDIR"
else
    target_label="(whole knowledge/ tree)"
fi

echo "## Mechanical check results"
echo ""
echo "- **target**: \`$target_label\`"
echo "- **date**: $TODAY_YMD"
if [ "$LINKS_ONLY" -eq 1 ]; then
    echo "- **mode**: links-only (broken links and anchors only; inventory, freshness and INDEX deviation skipped)"
elif [ "$USE_GIT" -eq 1 ]; then
    echo "- **freshness source**: git log (date of the last commit; the footer line is not read)"
else
    echo "- **freshness source**: footer line ($NO_GIT)"
fi
if [ -n "$GIT_WHY" ] && [ "$LINKS_ONLY" -eq 0 ]; then
    echo "- **git not read**: $GIT_WHY"
    mark_incomplete "dates and changes from git: the repository cannot be read (see \"git not read\" at the top)"
fi
if [ "$LIST_RC" -ne 0 ]; then
    echo "- **not listed**: find exited $LIST_RC, so files are missing from the list; every section below covers only the files that were listed"
    [ -z "$LIST_ERRORS" ] || sed 's/^/  - /' <<< "$LIST_ERRORS"
    mark_incomplete "file list: find exited $LIST_RC (see \"not listed\" at the top)"
fi
if [ "$ARCHIVED_RC" -ne 0 ]; then
    echo "- **archive**: not counted (a directory could not be listed); what lies under \`meta/archive/\` is left out (frozen: size, freshness, links and references are not judged)"
elif [ "$archived_n" -gt 0 ]; then
    echo "- **archive**: $archived_n file(s) under \`meta/archive/\` left out (frozen: size, freshness, links and references are not judged)"
fi
echo ""

if [ "$LINKS_ONLY" -eq 0 ]; then

# ---- 1+2+3. File inventory (lines / size / freshness) ------------------

# The audit ledger: meta/AUDIT_HISTORY.md of the knowledge directory, or of
# each registry below it.
LEDGER_REL="meta/AUDIT_HISTORY.md"
is_ledger() {
    case "$1" in "$LEDGER_REL"|*/"$LEDGER_REL") return 0 ;; esac
    return 1
}
WARN_BYTES=61440     # 60KB
INDEX_BYTES=51200    # 50KB, for an INDEX.md
RED_BYTES=102400     # 100KB

echo "### File inventory (lines, size, freshness)"
echo ""
echo "| file | lines | size | last updated | days | freshness |"
echo "|------|------:|------|--------------|-----:|-----------|"

no_updated=""
while IFS= read -r file; do
    [ -z "$file" ] && continue
    relpath="${file#$KNOWLEDGE_DIR/}"
    lines=$(wc -l < "$file" | tr -d ' ')
    bytes=$(wc -c < "$file" | tr -d ' ')
    kb_tenth=$(( (bytes * 10 + 512) / 1024 ))
    size="$((kb_tenth / 10)).$((kb_tenth % 10))KB"

    if is_ledger "$relpath"; then
        if [ "$bytes" -gt "$RED_BYTES" ]; then
            size="$size 🔴 ledger >100KB (do not split — move the oldest entries to an archive file: kaizen-rotate-ledger.py)"
        fi
    else
        level=""
        reasons=""
        if [ "$lines" -gt 800 ]; then
            level="🔴"; reasons=">800 lines"
        elif [ "$lines" -gt 600 ]; then
            level="⚠️"; reasons=">600 lines"
        fi
        if [ "$bytes" -gt "$RED_BYTES" ]; then
            level="🔴"; reasons="${reasons:+$reasons, }>100KB"
        elif [ "$(basename "$file")" = "INDEX.md" ]; then
            if [ "$bytes" -gt "$INDEX_BYTES" ]; then
                [ "$level" = "🔴" ] || level="⚠️"
                reasons="${reasons:+$reasons, }INDEX >50KB (move rows to the INDEX.md of the directory they point at, or shorten them)"
            fi
        elif [ "$bytes" -gt "$WARN_BYTES" ]; then
            [ "$level" = "🔴" ] || level="⚠️"
            reasons="${reasons:+$reasons, }>60KB"
        fi
        [ -n "$level" ] && size="$size $level $reasons"
    fi

    updated="$(extract_updated "$file")"

    if [ -z "$updated" ]; then
        echo "| $relpath | $lines | $size | - | - | - |"
        if [ "$USE_GIT" -eq 1 ]; then
            [[ "$file" == */templates/* ]] || no_updated="${no_updated}- ${relpath} (no commit yet)"$'\n'
        else
            # Footer mode: an INDEX.md and a template carry no footer by design.
            if [ "$(basename "$file")" != "INDEX.md" ] && [[ "$file" != */templates/* ]]; then
                no_updated="${no_updated}- ${relpath} (no last-updated line)"$'\n'
            fi
        fi
        continue
    fi

    updated_ts="$(date_ts "$updated")"
    if [ -z "$updated_ts" ]; then
        echo "| $relpath | $lines | $size | $updated | (unparseable) | ❓ |"
        continue
    fi

    days=$(( (TODAY_TS - updated_ts) / 86400 ))

    if [ "$days" -gt 180 ]; then
        freshness="🔴"
    elif [ "$days" -gt 90 ]; then
        freshness="⚠️"
    else
        freshness="✅"
    fi

    echo "| $relpath | $lines | $size | $updated | ${days} | $freshness |"
done <<< "$files"

# ---- 1c. Long lines (information only) ---------------------------------
# Line and size warnings do not see a list item that grew one clause at a
# time: the remedy ends up at the end of one long line, where nobody finds it.
# Listed only — whether to break the line up is decided in the audit.
# Bytes, not characters: LC_ALL=C.

LONG_LINE_BYTES=3000
echo ""
echo "### Long lines (info, over ${LONG_LINE_BYTES} bytes)"
echo ""
long_lines=""
while IFS= read -r file; do
    [ -z "$file" ] && continue
    hit="$(LC_ALL=C awk -v max="$LONG_LINE_BYTES" -v name="${file#$KNOWLEDGE_DIR/}" \
        'length($0) > max { printf "- `%s`:%d (%dB)\n", name, FNR, length($0) }' "$file")"
    [ -n "$hit" ] && long_lines="${long_lines}${hit}"$'\n'
done <<< "$files"

if [ -z "$long_lines" ]; then
    say_none
else
    printf '%s' "$long_lines"
fi

# ---- 3. Files without a date -------------------------------------------

echo ""
echo "### No last-updated date"
echo ""
if [ -z "$no_updated" ]; then
    say_none
else
    printf '%s' "$no_updated"
fi

# ---- 4. INDEX.md line-count deviation ----------------------------------

echo ""
echo "### INDEX.md line-count deviation (±50)"
echo ""

deviations=""
index_unseen=0
index_files=$(grep -E '(^|/)INDEX\.md$' <<< "$files" || true)

while IFS= read -r index; do
    [ -z "$index" ] && continue
    index_dir=$(dirname "$index")
    index_relpath="${index#$KNOWLEDGE_DIR/}"

    while IFS= read -r line; do
        # Extract the target from the first link, `(./path.md)` or `(../dir/path.md)`
        fname=$(echo "$line" | grep -oE '\(\.\.?/[^)]+\.md\)' | head -1 | sed 's|^(||; s|^\./||; s|)$||')
        # Extract estimated count. Accept `~N`, `~N行`, `~N lines`.
        est=$(echo "$line" | grep -oE '~[0-9]+' | head -1 | sed 's/^~//')

        [ -z "$fname" ] && continue
        [ -z "$est" ] && continue

        target_file="$index_dir/$fname"
        if [ ! -f "$target_file" ]; then
            if out_of_sight "$target_file"; then
                deviations="${deviations}- not judged: ${index_relpath}: \`$fname\` (a directory on the way cannot be entered)\n"
                index_unseen=$((index_unseen + 1))
            else
                deviations="${deviations}- ${index_relpath}: \`$fname\` missing from link target\n"
            fi
            continue
        fi

        actual=$(wc -l < "$target_file" | tr -d ' ')
        diff=$(( actual - est ))
        abs_diff=${diff#-}

        if [ "$abs_diff" -gt 50 ]; then
            sign=""
            [ "$diff" -gt 0 ] && sign="+"
            deviations="${deviations}- ${index_relpath}: \`$fname\` listed ~${est} vs actual ${actual} (${sign}${diff})\n"
        fi
    done < "$index"
done <<< "$index_files"

if [ -z "$deviations" ]; then
    say_none
else
    printf '%b' "$deviations"
fi
[ "$index_unseen" -eq 0 ] || mark_incomplete "INDEX.md line counts: $index_unseen target(s) could not be looked up"

# ---- 4b. Changes since the last audit (whole-tree scan only) ----------
# A file added, deleted, renamed or split outside an audit leaves no entry in
# the ledger, and the next audit starts from a wrong picture. Taken from git,
# not from what anybody remembered to write down. A step that could not run
# says "not run" — never "none".
#
# $KAIZEN_KNOWLEDGE_DIR may hold several registries (default/, team/, ...),
# each with its own ledger: every meta/AUDIT_HISTORY.md found is an origin
# for the directory that holds its meta/. A registry without a ledger has
# never been audited and has no origin.

# Latest entry heading before today, outside code fences (the template
# carries an example heading inside a fence). Today's entry is not an origin:
# the script may run again after the entry was written. An entry of the
# cross-project review (target projects/learnings/) is not one either: that
# pass does not look at the files listed here, and taking its date would hide
# every change made before it. The same holds for the entry of a one-file
# audit (target ending in .md): it did not look at the rest of the tree.
#
# What is a heading and what is quoted in a fence is decided by
# kaizen-extract-section.sh --list ("<line>: <heading>"), by the same rules as
# kaizen-check-refs.py, which kaizen-rotate-ledger.py borrows: both scripts
# have to name the same origin.
#
# Prints the date (nothing when there is no such entry). Returns 1 when no
# origin can be told, and prints the reason instead: the headings could not be
# read, or a code fence is never closed — an entry below it looks quoted, and
# an older one would pass for the last audit. kaizen-rotate-ledger.py refuses
# such a ledger too.
# ledger_origin <ledger> <path to print>
ledger_origin() {
    local listing open_line
    if ! listing="$(bash "$EXTRACT_SECTION" --list "$1" 2>&1)"; then
        echo "the headings of \`$2\` could not be read"
        return 1
    fi
    open_line="$(open_fence_line <<< "$listing")"
    if [ -n "$open_line" ]; then
        echo "a code fence opened at line $open_line of \`$2\` is never closed, and the entries below it cannot be told from quoted text; close it, then run again"
        return 1
    fi
    LC_ALL=C awk -v t="$TODAY_YMD" '
        /^[0-9]+: ### +[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/ {
            if (index($0, "projects/")) next
            if ($0 ~ /\.md[ \t`]*$/) next
            match($0, /[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)
            d = substr($0, RSTART, 10)
            if (d < t && d > best) best = d
        }
        END { print best }' <<< "$listing"
}

# changes_since <root> <prefix> <origin> — files added, deleted, renamed
# under <root> since <origin>; paths are printed with <prefix> in front.
changes_since() {
    local root="$1" prefix="$2" origin="$3" rc=0 struct changes="" cur="" line st rest from to item
    struct="$(git -C "$root" log -M --since="${origin} 00:00" --diff-filter=ADR \
        --name-status --relative --date=short --format='@@%cd %h %s' -- . 2>/dev/null)" || rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "not run (git log failed: rc=${rc})"
        mark_incomplete "changes since the last audit: git log failed"
        return 0
    fi
    # A commit subject is somebody else's text: joined with real newlines and
    # printed with %s, so that a backslash stays a backslash.
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        case "$line" in
            @@*) cur="${line#@@}"; continue ;;
        esac
        st="${line%%$'\t'*}"
        rest="${line#*$'\t'}"
        case "$st" in
            R*)
                from="${rest%%$'\t'*}"; to="${rest#*$'\t'}"
                case "/$from" in */projects/*) case "/$to" in */projects/*) continue ;; esac ;; esac
                item="R \`${prefix}${from}\` → \`${prefix}${to}\`" ;;
            *)
                case "/$rest" in */projects/*) continue ;; esac
                item="${st} \`${prefix}${rest}\`" ;;
        esac
        changes="${changes}- ${item} (${cur})"$'\n'
    done <<< "$struct"
    if [ -z "$changes" ]; then
        echo "none"
    else
        printf '%s' "$changes"
    fi
}

# growth_since <root> <origin> — byte growth of the files over 60KB under <root>.
growth_since() {
    local root="$1" origin="$2" rc=0 base growth="" file relpath inroot bytes listed old d sign
    # --first-parent: the state of this branch at the origin, not that of a
    # branch merged in later.
    base="$(git -C "$root" rev-list -1 --first-parent --before="${origin} 00:00" HEAD 2>/dev/null)" || rc=$?
    if [ "$rc" -ne 0 ]; then
        echo "not run (git rev-list failed: rc=${rc})"
        mark_incomplete "growth since the last audit: git rev-list failed"
        return 0
    fi
    while IFS= read -r file; do
        [ -z "$file" ] && continue
        case "$file" in "$root"/*) ;; *) continue ;; esac
        relpath="${file#$KNOWLEDGE_DIR/}"
        inroot="${file#$root/}"
        is_ledger "$relpath" && continue   # the ledger has its own label
        bytes=$(wc -c < "$file" | tr -d ' ')
        [ "$bytes" -gt "$WARN_BYTES" ] || continue
        if [ -z "$base" ]; then
            growth="${growth}- ${relpath}: no commit before the origin → ${bytes}B"$'\n'
            continue
        fi
        # "Absent" is read from an empty ls-tree, not from the exit code of
        # cat-file (it is the same for a missing path and a bad revision).
        rc=0
        listed="$(git -C "$root" ls-tree --name-only "$base" -- "$inroot" 2>/dev/null)" || rc=$?
        if [ "$rc" -ne 0 ]; then
            growth="${growth}- ${relpath}: not determined (git ls-tree rc=${rc}) → ${bytes}B"$'\n'
        elif [ -z "$listed" ]; then
            growth="${growth}- ${relpath}: absent at the origin (see the changes above) → ${bytes}B"$'\n'
        elif old="$(git -C "$root" cat-file -s "${base}:./${inroot}" 2>/dev/null)"; then
            d=$(( bytes - old ))
            sign=""; [ "$d" -ge 0 ] && sign="+"
            growth="${growth}- ${relpath}: ${old}B → ${bytes}B (${sign}${d}B)"$'\n'
        else
            growth="${growth}- ${relpath}: not determined (git cat-file) → ${bytes}B"$'\n'
        fi
    done <<< "$files"
    if [ -z "$growth" ]; then
        say_none
    else
        printf '%s' "$growth"
    fi
}

if [ -z "$TARGET_SUBDIR" ]; then
    ledgers="$(grep -E "(^|/)${LEDGER_REL}\$" <<< "$files" || true)"

    echo ""
    echo "### Changes since the last audit (files added, deleted, renamed)"
    echo ""
    if [ "$USE_GIT" -eq 0 ]; then
        echo "not run ($NO_GIT)"
    elif [ -n "$STRUCT_SINCE" ]; then
        echo "- **origin**: ${STRUCT_SINCE} (given by --since)"
        changes_since "$KNOWLEDGE_DIR" "" "$STRUCT_SINCE"
    elif [ -z "$ledgers" ]; then
        echo "not run (origin unknown: no \`$LEDGER_REL\`)"
    else
        while IFS= read -r ledger; do
            [ -z "$ledger" ] && continue
            ledger_rel="${ledger#$KNOWLEDGE_DIR/}"
            root="${ledger%/$LEDGER_REL}"
            prefix="${ledger_rel%$LEDGER_REL}"
            if ! origin="$(ledger_origin "$ledger" "$ledger_rel")"; then
                echo "not run ($origin)"
                mark_incomplete "changes since the last audit: headings of the ledger not read"
            elif [ -z "$origin" ]; then
                echo "not run (origin unknown: no \`### YYYY-MM-DD\` entry before today in \`$ledger_rel\`)"
            else
                echo "- **origin**: ${origin} (latest entry before today in \`$ledger_rel\`)"
                changes_since "$root" "$prefix" "$origin"
            fi
        done <<< "$ledgers"
    fi

    echo ""
    echo "### Growth of files over 60KB since the last audit (bytes)"
    echo ""
    if [ "$USE_GIT" -eq 0 ]; then
        echo "not run ($NO_GIT)"
    elif [ -z "$ledgers" ]; then
        echo "not run (origin unknown: no \`$LEDGER_REL\`)"
    else
        while IFS= read -r ledger; do
            [ -z "$ledger" ] && continue
            ledger_rel="${ledger#$KNOWLEDGE_DIR/}"
            if ! origin="$(ledger_origin "$ledger" "$ledger_rel")"; then
                echo "not run ($origin)"
                mark_incomplete "growth since the last audit: headings of the ledger not read"
            elif [ -z "$origin" ]; then
                echo "not run (origin unknown: no \`### YYYY-MM-DD\` entry before today in \`$ledger_rel\`)"
            else
                echo "- **origin**: ${origin} (latest entry before today in \`$ledger_rel\`; --since does not move it)"
                growth_since "${ledger%/$LEDGER_REL}" "$origin"
            fi
        done <<< "$ledgers"
    fi
fi

fi  # LINKS_ONLY: sections 1-4b

# ---- 5 + 5b. Broken relative links / links resolving outside ----------

echo ""
echo "### Broken relative links (within knowledge/)"
echo ""

broken_links=""
unseen_links=""
unseen_n=0
outward_links=""
unread_links=""
unread_n=0
while IFS= read -r file; do
    [ -z "$file" ] && continue
    file_dir=$(dirname "$file")
    file_relpath="${file#$KNOWLEDGE_DIR/}"

    # Fenced lines are left out by the reader, inline-code spans below: both
    # hold examples.
    reader_rc=0
    text="$(bash "$EXTRACT_SECTION" --unfenced "$file" 2>&1)" || reader_rc=$?
    if [ "$reader_rc" -ne 0 ]; then
        unread_n=$((unread_n + 1))
        unread_links="${unread_links}- not read: \`${file_relpath}\` (kaizen-extract-section.sh exited $reader_rc)"$'\n'
        continue
    fi
    open_line="$(open_fence_line <<< "$text")"
    if [ -n "$open_line" ]; then
        unread_n=$((unread_n + 1))
        unread_links="${unread_links}- not read: \`${file_relpath}\` below line $open_line (a code fence opened there is never closed, and a link below it cannot be told from a quoted one; close it, then run again)"$'\n'
    fi
    while IFS= read -r line; do
        # Most lines hold no relative link: decide that without starting a
        # process (the pipes below cost three per line).
        case "$line" in *"](."*) ;; *) continue ;; esac

        clean_line=$(echo "$line" | sed 's/`[^`]*`//g')

        # Match relative links: (./foo.md), (../foo/bar.md) — anchors allowed.
        for link in $(echo "$clean_line" | grep -oE '\(\.\.?/[^)]+\.md(#[^)]*)?\)' 2>/dev/null); do
            link_path=$(echo "$link" | sed 's/^(//; s/)$//; s/#.*$//')
            [ -z "$link_path" ] && continue

            target_path="$(normpath "$file_dir/$link_path")"

            case "$target_path" in
                "$KNOWLEDGE_DIR"/*) ;;
                *)
                    outward_links="${outward_links}- ${file_relpath}: \`$link_path\`"$'\n'
                    continue ;;
            esac

            if [ -f "$target_path" ]; then
                :
            elif out_of_sight "$target_path"; then
                unseen_n=$((unseen_n + 1))
                unseen_links="${unseen_links}- not judged: ${file_relpath}: \`$link_path\` (a directory on the way cannot be entered)"$'\n'
            else
                broken_links="${broken_links}- ${file_relpath}: \`$link_path\` not found"$'\n'
            fi
        done
    done <<< "$text"
done <<< "$files"

# print_links <list> — "none" only when every file was read to its end.
print_links() {
    if [ -z "$1$unread_links" ]; then
        say_none
    else
        printf '%s' "$1$unread_links"
    fi
}
print_links "$broken_links$unseen_links"
[ "$unseen_n" -eq 0 ] || mark_incomplete "links: $unseen_n target(s) could not be looked up (listed under \"Broken relative links\")"

# A link that leaves knowledge/ works only where the directory sits in the
# same place relative to its target — on another machine it is broken, and
# nothing above says so. Whether the target exists is not checked.
echo ""
echo "### Relative links resolving outside knowledge/"
echo ""
print_links "$outward_links"
# Section 6 reads fences by the same rules, so it does not see them either.
[ "$unread_n" -eq 0 ] || mark_incomplete "links and references: $unread_n file(s) not read to the end (listed under \"Broken relative links\")"

# ---- 6. Broken anchors / section references ----------------------------
# Validates (a) markdown-link anchors `[text](./path.md#anchor)` and
# (b) plain-text section refs `` `[path/]X.md § Y` `` against the target
# file's headings. The extraction and the heading normalization live in
# kaizen-check-refs.py (python3, standard library only) — bash cannot reliably
# normalize Japanese / emoji headings. Degrades gracefully (prints a note,
# skips the check) when python3 is absent.

echo ""
echo "### Broken anchors / section references (target heading not found)"
echo ""

CHECK_REFS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/kaizen-check-refs.py"

if ! command -v python3 >/dev/null 2>&1; then
    echo "(python3 not found — anchor/section check skipped)"
    mark_incomplete "anchors and section references not checked: python3 not found"
elif [ ! -f "$CHECK_REFS" ]; then
    echo "(kaizen-check-refs.py not found next to this script — anchor/section check skipped)"
    mark_incomplete "anchors and section references not checked: kaizen-check-refs.py not found"
else
    refs_rc=0
    python3 "$CHECK_REFS" --corpus "$KNOWLEDGE_DIR" "$SCAN_PATH" || refs_rc=$?
    # 0 = scanned (findings are in the output above), 2 = some files or
    # directories were unreadable, or a reference may lead into one (listed
    # above). Anything else means the check did not run.
    if [ "$refs_rc" -eq 2 ]; then
        mark_incomplete "anchors and section references: unreadable files or directories (listed above)"
    elif [ "$refs_rc" -ne 0 ]; then
        echo "(anchor/section check did not complete: kaizen-check-refs.py exited $refs_rc)"
        mark_incomplete "anchors and section references: kaizen-check-refs.py exited $refs_rc"
    fi
fi

# ---- Result --------------------------------------------------------------
# The last line says whether every section was judged. "none" in a section
# that did not run would read as "nothing found".

echo ""
if [ -n "$INCOMPLETE" ]; then
    echo "==== result: incomplete ($INCOMPLETE)"
    exit 2
fi
echo "==== result: scanned"
exit 0
