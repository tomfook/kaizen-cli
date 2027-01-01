#!/bin/bash
# kaizen-docs-inventory.sh — Measure what /kaizen-update-docs would otherwise
# count by eye: how much there is to read, how large CLAUDE.md and the files under
# docs/ are, which items of docs/NEXT_STEPS.md have observations to fold or are
# too long, which lines of docs/PROJECT_SUMMARY.md are, which number its next item
# and the next decision get, and whether the auto memory directory and its index
# agree. Then print the inventory of docs/LEARNINGS.md (kaizen-learnings-inventory.sh), so one call is enough.
#
# Usage:
#   kaizen-docs-inventory.sh [--project <dir>] [--memory <dir>] [--knowledge <dir>]
#
#   --project <dir>      Project root. Default: the current directory
#   --memory <dir>       The auto memory directory of this project. It lives
#                        outside the project, and its path is given to each
#                        session; pass that path. Without the option nothing
#                        about memory is counted, and the block says so.
#   --knowledge <dir>    Knowledge directory. Default: <project>/knowledge
#
# Read-only. It returns numbers and lists, never a judgment: whether a lesson
# has graduated, whether a memory is worth keeping, whether two texts say the
# same thing are for the reader to decide after reading.
#
# What is measured here, and what is not:
#   - CLAUDE.md               lines and bytes, each against its own two marks
#                             (200 / 300 lines, 12000 / 18000 bytes); the
#                             heavier of the two axes decides, and is named
#   - docs/*.md               lines and bytes of each file, and the total — the
#                             denominator for "what was read". Subdirectories
#                             are summed per directory, not listed per file.
#                             A file over 60KB / 100KB is named: each run reads
#                             it in full, so its size is paid every time. A
#                             file in a subdirectory is not, and is not judged.
#                             The bytes of the files that are neither the
#                             summary, the lessons, nor the next steps are added
#                             up: over 60KB together, a subagent reads them.
#   - the memory directory    number of files, MEMORY.md against the files
#                             (not indexed / indexed but missing), [[links]]
#                             that no memory answers to, and the references in
#                             the files (kaizen-check-refs.py; needs python3)
#   - docs/NEXT_STEPS.md      the observations that are not folded yet, per item:
#                             the labels 観測（<date> and 直近（<date> (Observed
#                             (<date>, Latest (<date>). An aggregate (観測の集計,
#                             Observations folded) is not one. Listed from
#                             FOLD_FROM observations in one item.
#                             And the numbers of the items (N12): the items
#                             without one, the numbers used twice, and the next
#                             free one. An item is deleted when it is done, so
#                             the highest number in the file is not the highest
#                             one used: the git history of the file (all
#                             branches) is read as well.
#                             And, only when the file is over 60KB, the numbered
#                             items of ITEM_LONG bytes or more: the size of the
#                             file does not say which items hold it.
#   - docs/decisions/         one file per decision, D<number>.md: the next free
#                             number (the files, the numbers the summary names,
#                             and the git history of the directory, because a
#                             branch that is not merged yet may have taken one),
#                             and where the summary in docs/PROJECT_SUMMARY.md
#                             and the files disagree. A file says that it was
#                             replaced in a line that starts with 「D15 で置き換え」
#                             or "Replaced by D15".
#                             And a file directly under docs/ that, by its name,
#                             keeps the decisions together (docs/decisions.md):
#                             its size alone does not say that the decisions in
#                             it have no originals. The name is all that is
#                             looked at; what is in it is for the reader.
#   - docs/PROJECT_SUMMARY.md the lines of SUMMARY_LONG bytes or more, outside the
#                             frontmatter, comments and code fences: a "current
#                             state" that every update adds to grows in one line,
#                             while the file stays far below 60KB. A log that is
#                             spread over several lines is not seen. And more
#                             than SUMMARY_DECISIONS numbered decisions in it.
#   - docs/LEARNINGS.md       left to kaizen-learnings-inventory.sh, whose block
#                             follows this one unchanged
#   Not here: the search of knowledge/ (kaizen-search-knowledge.sh) and the
#   state of the registry (kaizen-registry.sh status). They have their own
#   scripts; a second count of the same thing would drift from the first.
#
# Output: a [kaizen-docs-inventory] block, then the [kaizen-learnings-inventory]
# block.
#   project=<absolute path>
#   claude_md=<n> line(s), <b> byte(s); ok (<detail>)
#   claude_md=<n> line(s), <b> byte(s); <consider | over> by <lines | bytes | lines and bytes> (<detail>)
#   claude_md=absent
#   doc: <n> line(s), <b> byte(s) docs/<file>.md
#   docs=<n> file(s), <m> line(s) directly under docs/ | absent | not-counted (<why>)
#   doc_large: consider docs/<file>.md <b> byte(s) (over 61440, <left> byte(s) left before 102400)
#   doc_large: over docs/<file>.md <b> byte(s) (<past> byte(s) past 102400)
#   docs_scan=<yes | no>; <n> file(s), <b> byte(s) directly under docs/ besides PROJECT_SUMMARY.md, LEARNINGS.md and NEXT_STEPS.md (<over 61440 | 61440 or less>)
#   docs_subdir: docs/<dir>/ <n> file(s), <m> line(s)
#   docs_other=<n> file(s) directly under docs/ that are not .md
#   read_all=<n> file(s), <m> line(s) (CLAUDE.md and the .md files directly under docs/)
#   next_steps=<n> unfolded observation(s), <k> item(s) with 5 or more | no-file | not-counted (<why>)
#   next_steps_fold: L<line> <n> observation(s) [**<title>**]
#   next_steps_ids=<n> numbered, <m> without a number, <d> used twice; next N<x> (<what was looked at>)
#   next_steps_no_id: L<line> [**<title>**]   (the title only when the item starts with it)
#   next_steps_twice: N<x> L<line> L<line>
#   next_steps_long: L<first>[-L<last>] <b> byte(s) <**N<x>. title** | N<x>>
#   summary_long: L<line> <b> byte(s) [## <section>]   a line of docs/PROJECT_SUMMARY.md with 2000 bytes or more
#   decisions=<n> original(s), <k> in the summary; next D<x> (<what was looked at>)
#   decisions=<n> original(s), summary not read; next D<x> (<what was looked at>)
#   decisions=not-counted (<why>)
#   decisions_other=<n> file(s) directly under docs/decisions/ that are not D<number>.md
#   decisions_file: docs/<file>.md <b> byte(s) (by its name: decisions kept in one file)
#   decision_no_original: D<x> <file> L<line>     named there, and there is no such file
#   decision_replaced: D<x> docs/PROJECT_SUMMARY.md L<line> (replaced by D<y>)
#   summary_decisions: <k> line(s) in docs/PROJECT_SUMMARY.md (over 15)
#   memory=<n> file(s) | not-given | no-dir (<path>) | not-counted (<why>)
#                                 none of the last three is zero; no-dir is a path
#                                 to check (attention)
#   memory_dir=<absolute path>
#   memory: <n> line(s) <file>.md
#   memory_index=present | absent
#   memory_unindexed=<n>          files that MEMORY.md does not point to
#   memory_unindexed: <file>.md
#   memory_missing=<n>            files that MEMORY.md points to and that are not there
#   memory_missing: <target>
#   memory_links=<n> (unresolved <m>)   [[name]] links; unresolved is information, not a defect
#   memory_unresolved: [[<name>]] in <file>.md
#   memory_refs=<the totals line of kaizen-check-refs.py> | skipped (<why>) | not-checked (<why>)
#   memory_ref: <a MISS or UNREAD line>
#   unread: <path> [(<why>)]      a file that could not be read; a directory that
#                                 could not be listed, or not in full
#   note=<text>
#   status=ok | attention | incomplete | error
#
# Exit codes (the higher of this block and the learnings block):
#   0 = measured; nothing needs a decision
#   1 = measured; something needs a decision (status=attention in either block)
#   2 = usage error
#   3 = cannot determine. status=incomplete: a file could not be read, a
#       directory could not be listed, or a check did not finish, so the
#       numbers are a lower bound. status=error:
#       nothing was measured. Neither is a result to copy.
#
# Portability: bash 3.2, POSIX awk (no interval expressions), find without
# GNU-only options. python3 is optional (the reference check is skipped
# without it, and the block says so). The script runs in the C locale.

set -uo pipefail
export LC_ALL=C

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LEARNINGS_INV="$SCRIPT_DIR/kaizen-learnings-inventory.sh"
CHECK_REFS="$SCRIPT_DIR/kaizen-check-refs.py"
GIT_STATE="$SCRIPT_DIR/kaizen-git-state.sh"

# The marks for CLAUDE.md. It is loaded in full at the start of every session, so
# the marks are about what each session pays, not about what fits in one read
# (that is what the 60KB / 100KB of kaizen-check-knowledge.sh are for). The byte
# marks are the line marks at 60 bytes a line, a little above the 42-56 of a
# CLAUDE.md with one short statement per line: a file of a few very long lines
# passes a line count at any size.
CLAUDE_CONSIDER=200
CLAUDE_MUST=300
CLAUDE_CONSIDER_BYTES=12000
CLAUDE_MUST_BYTES=18000

# From this many unfolded observations, an item of docs/NEXT_STEPS.md is listed
# for folding. Folding costs about as much text as three or four short
# observations (the counts, the split readings, the commit), so below this mark it
# does not make the file shorter. After a fold one is left (the latest).
FOLD_FROM=5

# The marks for a file directly under docs/, in bytes. Each run of
# /kaizen-update-docs reads these files in full, as an audit reads those of
# knowledge/, so the marks are the ones of kaizen-check-knowledge.sh (WARN_BYTES,
# RED_BYTES; a test compares the two). There is no lower mark for a single file:
# a docs/PROJECT_SUMMARY.md that had grown to 175KB was 20KB after it was split,
# and other projects hold theirs at up to 22KB, so a mark near 20KB would name
# files with nothing to move.
DOC_CONSIDER_BYTES=61440
DOC_MUST_BYTES=102400

# From this many bytes, an item of a docs/NEXT_STEPS.md over DOC_CONSIDER_BYTES is
# listed for shortening. The summary that takes its place is about 500 bytes, so
# shortening a shorter item saves less than half of it.
ITEM_LONG=1000

# From this many bytes, a line of docs/PROJECT_SUMMARY.md is listed. Over ten
# projects, the two lines that had turned into a log had 5276 and 5788 bytes, one
# in Japanese and one in English, and the longest of the other lines had 1610. So
# one mark serves both, and it is in bytes like every other mark here.
SUMMARY_LONG=2000

# Over this many numbered decisions in the summary, each is held against the
# condition for being listed. Of 30 in one project, 8 met it; the other projects
# list 12 or fewer.
SUMMARY_DECISIONS=15

usage() {
    cat >&2 <<'EOF'
Usage:
  kaizen-docs-inventory.sh [--project <dir>] [--memory <dir>] [--knowledge <dir>]
Exit codes: 0 = nothing to decide, 1 = something needs a decision,
            2 = usage error, 3 = cannot determine (the numbers are a lower bound, or missing)
EOF
}

PROJECT="."
MEMORY=""
MEMORY_GIVEN=0
KDIR=""
while [ $# -gt 0 ]; do
    case "$1" in
        --project)
            [ $# -ge 2 ] || { echo "Error: --project needs a directory" >&2; usage; exit 2; }
            PROJECT="$2"; shift 2 ;;
        --memory)
            [ $# -ge 2 ] || { echo "Error: --memory needs a directory" >&2; usage; exit 2; }
            MEMORY="$2"; MEMORY_GIVEN=1; shift 2 ;;
        --knowledge)
            [ $# -ge 2 ] || { echo "Error: --knowledge needs a directory" >&2; usage; exit 2; }
            KDIR="$2"; shift 2 ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Error: unexpected argument: $1" >&2; usage; exit 2 ;;
    esac
done
if [ "$MEMORY_GIVEN" -eq 1 ] && [ -z "$MEMORY" ]; then
    echo "Error: --memory needs a directory (an empty path was given)" >&2; usage; exit 2
fi

# Paths given by the caller are relative to where the caller stands; the rest of
# the script stands in the project.
abs_path() {
    case "$1" in
        /*) printf '%s\n' "$1" ;;
        *) printf '%s/%s\n' "$(pwd -P)" "$1" ;;
    esac
}
[ -n "$MEMORY" ] && MEMORY="$(abs_path "$MEMORY")"
[ -n "$KDIR" ] && KDIR="$(abs_path "$KDIR")"

echo "[kaizen-docs-inventory]"
if [ ! -d "$PROJECT" ] || ! cd "$PROJECT" 2>/dev/null; then
    echo "error=the project directory was not found: $PROJECT"
    echo "status=error"
    exit 3
fi
ROOT="$(pwd -P)"
echo "project=$ROOT"
[ -n "$KDIR" ] || KDIR="knowledge"

ATTENTION=0
INCOMPLETE=0
NOTES=""
add_note() { NOTES="${NOTES}note=$1"$'\n'; }

# count_lines <file> — lines as awk counts them (a last line without a newline
# is a line). Prints nothing and fails when the file cannot be read.
count_lines() {
    [ -f "$1" ] && [ -r "$1" ] || return 1
    awk 'END { print NR + 0 }' "$1" 2>/dev/null
}
count_bytes() { wc -c < "$1" 2>/dev/null | tr -d ' \t'; }

# can_list <dir> — its names can be read (r) and what they name can be opened (x).
# Without either, a glob over it finds nothing, which looks like an empty directory.
can_list() { [ -r "$1" ] && [ -x "$1" ]; }

# md_below <dir> — the .md files below it. The exit code is that of find: a find
# that fails prints less, or nothing, and nothing else says so.
md_below() { find "$1" -type f -name '*.md'; }

# --- CLAUDE.md ----------------------------------------------------------------

READ_FILES=0
READ_LINES=0
if [ ! -e "CLAUDE.md" ]; then
    echo "claude_md=absent"
elif ! n="$(count_lines "CLAUDE.md")" || [ -z "$n" ] \
    || ! b="$(count_bytes "CLAUDE.md")" || [ -z "$b" ]; then
    # Without both numbers the size is not judged: "ok" on one axis is not ok.
    echo "unread: CLAUDE.md"
    INCOMPLETE=1
else
    over_l=0; over_b=0; near_l=0; near_b=0
    [ "$n" -gt "$CLAUDE_MUST" ] && over_l=1
    [ "$b" -gt "$CLAUDE_MUST_BYTES" ] && over_b=1
    [ "$n" -ge "$CLAUDE_CONSIDER" ] && near_l=1
    [ "$b" -ge "$CLAUDE_CONSIDER_BYTES" ] && near_b=1
    past_l="$((n - CLAUDE_MUST)) line(s) past $CLAUDE_MUST"
    past_b="$((b - CLAUDE_MUST_BYTES)) byte(s) past $CLAUDE_MUST_BYTES"
    left_l="$CLAUDE_CONSIDER line(s) or more, $((CLAUDE_MUST - n)) line(s) left before $CLAUDE_MUST"
    left_b="$CLAUDE_CONSIDER_BYTES byte(s) or more, $((CLAUDE_MUST_BYTES - b)) byte(s) left before $CLAUDE_MUST_BYTES"
    case "$over_l$over_b" in
        11) detail="over by lines and bytes ($past_l; $past_b" ;;
        10) detail="over by lines ($past_l" ;;
        01) detail="over by bytes ($past_b" ;;
        *)
            case "$near_l$near_b" in
                11) detail="consider by lines and bytes ($left_l; $left_b" ;;
                10) detail="consider by lines ($left_l" ;;
                01) detail="consider by bytes ($left_b" ;;
                *) detail="ok ($((CLAUDE_CONSIDER - n)) line(s) below $CLAUDE_CONSIDER, $((CLAUDE_CONSIDER_BYTES - b)) byte(s) below $CLAUDE_CONSIDER_BYTES" ;;
            esac ;;
    esac
    case "$detail" in
        over*) detail="$detail — move details to docs/ and keep each rule and a reference here)"; ATTENTION=1 ;;
        consider*) detail="$detail — consider moving details to docs/)" ;;
        *) detail="$detail)" ;;
    esac
    echo "claude_md=$n line(s), $b byte(s); $detail"
    READ_FILES=$((READ_FILES + 1))
    READ_LINES=$((READ_LINES + n))
fi

# --- docs/ --------------------------------------------------------------------

NEXT_STEPS="docs/NEXT_STEPS.md"
LONG_FROM=0       # ITEM_LONG when docs/NEXT_STEPS.md is over the mark
DEC_FILES=""      # the decisions_file: rows, printed with the decisions

# keeps_decisions <path> — is this the name of a file that collects decisions?
# Whole names only: decision-making.md is a guide, not a record.
keeps_decisions() {
    case "$(printf '%s' "${1##*/}" | tr 'A-Z' 'a-z' | tr '_' '-')" in
        decision.md|decisions.md|decision-log.md|decisions-log.md) return 0 ;;
        decision-record.md|decision-records.md|design-decisions.md|adr.md|adrs.md) return 0 ;;
        決定.md|決定記録.md|決定事項.md|意思決定.md|意思決定記録.md|設計判断.md) return 0 ;;
    esac
    return 1
}
if [ ! -d "docs" ]; then
    echo "docs=absent"
elif ! can_list "docs"; then
    echo "unread: docs/"
    echo "docs=not-counted (docs/ could not be listed)"
    INCOMPLETE=1
else
    DOC_FILES=0
    DOC_LINES=0
    DOC_LARGE=""
    SCAN_FILES=0
    SCAN_BYTES=0
    OTHER=0
    for f in docs/*; do
        # A link that points nowhere fails -e; it is still a file somebody expected to read.
        [ -e "$f" ] || [ -L "$f" ] || continue
        [ -d "$f" ] && continue
        case "$f" in
            *.md)
                if n="$(count_lines "$f")" && [ -n "$n" ] \
                    && b="$(count_bytes "$f")" && [ -n "$b" ]; then
                    echo "doc: $n line(s), $b byte(s) $f"
                    DOC_FILES=$((DOC_FILES + 1))
                    DOC_LINES=$((DOC_LINES + n))
                    case "$f" in
                        docs/PROJECT_SUMMARY.md|docs/LEARNINGS.md|"$NEXT_STEPS") ;;
                        *) SCAN_FILES=$((SCAN_FILES + 1))
                           SCAN_BYTES=$((SCAN_BYTES + b)) ;;
                    esac
                    if [ "$b" -gt "$DOC_MUST_BYTES" ]; then
                        DOC_LARGE="${DOC_LARGE}doc_large: over $f $b byte(s) ($((b - DOC_MUST_BYTES)) byte(s) past $DOC_MUST_BYTES)"$'\n'
                        ATTENTION=1
                    elif [ "$b" -gt "$DOC_CONSIDER_BYTES" ]; then
                        DOC_LARGE="${DOC_LARGE}doc_large: consider $f $b byte(s) (over $DOC_CONSIDER_BYTES, $((DOC_MUST_BYTES - b)) byte(s) left before $DOC_MUST_BYTES)"$'\n'
                    fi
                    keeps_decisions "$f" \
                        && DEC_FILES="${DEC_FILES}decisions_file: $f $b byte(s) (by its name: decisions kept in one file)"$'\n'
                    [ "$f" = "$NEXT_STEPS" ] && [ "$b" -gt "$DOC_CONSIDER_BYTES" ] && LONG_FROM="$ITEM_LONG"
                else
                    echo "unread: $f"
                    INCOMPLETE=1
                fi ;;
            *) OTHER=$((OTHER + 1)) ;;
        esac
    done
    echo "docs=$DOC_FILES file(s), $DOC_LINES line(s) directly under docs/"
    printf '%s' "$DOC_LARGE"
    if [ "$SCAN_BYTES" -gt "$DOC_CONSIDER_BYTES" ]; then
        scan="yes"; why="over $DOC_CONSIDER_BYTES"
    else
        scan="no"; why="$DOC_CONSIDER_BYTES or less"
    fi
    echo "docs_scan=$scan; $SCAN_FILES file(s), $SCAN_BYTES byte(s) directly under docs/ besides PROJECT_SUMMARY.md, LEARNINGS.md and NEXT_STEPS.md ($why)"
    for d in docs/*/; do
        [ -d "$d" ] || continue
        SUB_FILES=0
        SUB_LINES=0
        SUB_RC=0
        SUB_LIST="$(md_below "$d" 2>/dev/null | sort)" || SUB_RC=$?
        if [ "$SUB_RC" -ne 0 ]; then
            # Once more for the messages alone: mixed into the list, they would be paths.
            why="$(md_below "$d" 2>&1 >/dev/null | tr '\n' ';')"
            why="${why%;}"
            echo "unread: $d (not listed in full: ${why:-find exited $SUB_RC})"
            INCOMPLETE=1
        fi
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            if n="$(count_lines "$f")" && [ -n "$n" ]; then
                SUB_FILES=$((SUB_FILES + 1))
                SUB_LINES=$((SUB_LINES + n))
            else
                echo "unread: $f"
                INCOMPLETE=1
            fi
        done <<EOF
$SUB_LIST
EOF
        [ "$SUB_FILES" -gt 0 ] && echo "docs_subdir: $d $SUB_FILES file(s), $SUB_LINES line(s)"
    done
    [ "$OTHER" -gt 0 ] && echo "docs_other=$OTHER file(s) directly under docs/ that are not .md"
    READ_FILES=$((READ_FILES + DOC_FILES))
    READ_LINES=$((READ_LINES + DOC_LINES))
fi
echo "read_all=$READ_FILES file(s), $READ_LINES line(s) (CLAUDE.md and the .md files directly under docs/)"

# --- docs/NEXT_STEPS.md: observations that are not folded yet ------------------

# An item starts at a heading or at a bullet in the first column. A bullet that
# starts with the label of an observation belongs to the item above it. A label
# counts only with a year after the parenthesis, so the format in a template
# (YYYY-MM-DD) is not an observation. A file that cannot be read is already in
# an unread: line above.
NEXT_STEPS_READ=1
OBSERVATION='
    BEGIN {
        label = "(観測|直近|Observed|Latest)([*][*])?(（| ?[(])[0-9][0-9][0-9][0-9]-"
        starts = "^[-*+] +([*][*])?" label
    }'
if [ -d "docs" ] && [ ! -x "docs" ]; then
    echo "next_steps=not-counted (docs/ could not be listed)"
    NEXT_STEPS_READ=0
elif [ ! -e "$NEXT_STEPS" ] && [ ! -L "$NEXT_STEPS" ]; then
    echo "next_steps=no-file"
elif [ ! -f "$NEXT_STEPS" ] || ! rows="$(awk -v from="$FOLD_FROM" "$OBSERVATION"'
        function flush() {
            if (n >= from) { k++; list = list "next_steps_fold: L" line " " n " observation(s)" title "\n" }
            total += n; n = 0
        }
        /^#+ / || (/^[-*+] / && $0 !~ starts) {
            flush(); line = NR; title = ""
            if (match($0, /[*][*][^*]+[*][*]/)) title = " " substr($0, RSTART, RLENGTH)
        }
        {
            s = $0
            while (match(s, label)) { n++; if (!line) line = NR; s = substr(s, RSTART + RLENGTH) }
        }
        END {
            flush()
            printf "next_steps=%d unfolded observation(s), %d item(s) with %d or more\n%s", total, k, from, list
        }' "$NEXT_STEPS" 2>/dev/null)"; then
    echo "next_steps=not-counted (the file could not be read)"
    NEXT_STEPS_READ=0
    INCOMPLETE=1
else
    printf '%s\n' "$rows"
fi

# --- docs/NEXT_STEPS.md: the numbers of the items ------------------------------

# An item carries its number at its start: `- **N12. title**`, with or without a
# checkbox, or the same in a heading. Only a bullet in the first column below a
# `## ` heading can be an item without a number: not an observation, not a bullet
# inside a numbered heading item, not the format in a comment or a code fence.
# item_id(s) returns the number, or "" — for the file and for its history alike,
# and with letter=D for the decisions in docs/PROJECT_SUMMARY.md.
ITEM_ID='
    function item_id(s) {
        if (s !~ ("^(#+|[-*+]) +(\\[[ xX]\\] +)?([*][*])?(~~)?([*][*])?" letter "[0-9]+[.]([^0-9]|$)")) return ""
        sub("^[^" letter "]*" letter, "", s); sub(/[.].*$/, "", s)
        return s + 0
    }'

# Lines that are not text of the document: a comment, a code fence.
NOT_TEXT='
    comment { if (/-->/) comment = 0; next }
    /^(```|~~~)/ { fence = !fence; next }
    fence { next }
    /^<!--/ { if (!/-->/) comment = 1; next }'

GIT_RC=0
GIT_WHY="$(bash "$GIT_STATE" . 2>&1)" || GIT_RC=$?

# look_back <reader> <path> <subject> <possessive> <lost> — sets USED, the highest
# number <reader> finds in the git history (0 = none, or not known), and BASIS,
# what the next number rests on.
look_back() {
    USED=0
    case "$GIT_RC" in
        0)
            if USED="$("$1")" && [ -n "$USED" ]; then
                BASIS="$3 and $4 git history"
                if [ "$(git rev-parse --is-shallow-repository 2>/dev/null)" = true ]; then
                    BASIS="$3 and a shallow git history, so $5 may not be known"
                fi
            else
                USED=0
                BASIS="$3 only: git could not read $4 history, so $5 is not known"
                ATTENTION=1
            fi ;;
        1) BASIS="$3 only: not in a git repository, so $5 is not known" ;;
        *)
            BASIS="$3 only: git cannot read the repository, so $5 is not known"
            add_note "the git history of $2 was not read: ${GIT_WHY:-kaizen-git-state.sh exited $GIT_RC}"
            ATTENTION=1 ;;
    esac
}

# used_before — the highest number an item ever had in a commit (0 = none).
used_before() {
    git log --all --full-history -m -p --no-color --no-ext-diff --no-textconv --format= -- "./$NEXT_STEPS" 2>/dev/null \
        | awk -v letter=N "$ITEM_ID"'
            /^[-+ ]/ { id = item_id(substr($0, 2)); if (id != "" && id > max) max = id }
            END { print max + 0 }'
}

if [ "$NEXT_STEPS_READ" -eq 0 ]; then
    echo "next_steps_ids=not-counted (the file could not be read)"
else
    ids="$(
        { [ ! -f "$NEXT_STEPS" ] || cat "$NEXT_STEPS"; } | awk -v letter=N -v long="$LONG_FROM" "$ITEM_ID$OBSERVATION"'
            # An item runs to the line before the next bullet in the first column
            # that is not an observation, or the next heading; for an item in a
            # heading, to the next heading. A paragraph after a blank line is not in
            # an item in a bullet. Blank lines at its end are not in it.
            function close_item(   i, e, b) {
                if (!first) return
                e = NR - (at_end ? 0 : 1)
                while (e > first && blank[e]) e--
                for (i = first; i <= e; i++) b += size[i]
                if (long && b >= long)
                    list = list "next_steps_long: L" first (e > first ? "-L" e : "") " " b " byte(s)" name "\n"
                first = 0
            }
            { size[NR] = length($0) + 1; blank[NR] = ($0 ~ /^[ \t\r]*$/) }'"$NOT_TEXT"'
            /^## / { body = 1 }
            /^#+ / { inside = 0; close_item() }
            !inside && /^[-*+] / && $0 !~ starts { close_item() }
            !inside && blank[NR - 1] && /^[^ \t]/ && !/^[-*+] / { close_item() }
            {
                id = item_id($0)
                if (id != "") {
                    close_item()
                    first = NR; name = " N" id
                    if (match($0, /[*][*][^*]+[*][*]/) && index(substr($0, RSTART, RLENGTH), "N" id "."))
                        name = " " substr($0, RSTART, RLENGTH)
                    n++
                    if (id > max) max = id
                    if (!(id in lines)) order[++k] = id
                    lines[id] = lines[id] " L" NR
                    seen[id]++
                    if (/^#/) inside = 1
                } else if (body && !inside && /^[-*+] / && $0 !~ starts) {
                    m++
                    # Only a title the item starts with: bold text further on is not one.
                    title = ""
                    if (match($0, /^[-*+] +(\[[ xX]\] +)?(~~)?[*][*][^*]+[*][*]/)) {
                        title = substr($0, 1, RLENGTH)
                        sub(/^[-*+] +(\[[ xX]\] +)?(~~)?/, "", title)
                        title = " " title
                    }
                    none = none "next_steps_no_id: L" NR title "\n"
                }
            }
            END {
                at_end = 1; close_item()
                for (i = 1; i <= k; i++) if (seen[order[i]] > 1) { d++; twice = twice "next_steps_twice: N" order[i] lines[order[i]] "\n" }
                printf "%d %d %d %d\n%s%s%s", n, m, d, max, none, twice, list
            }' 2>/dev/null)"
    read -r IDS_N IDS_M IDS_D IDS_MAX <<<"$ids"
    look_back used_before "$NEXT_STEPS" "the file" "its" "a deleted number"
    [ "$USED" -gt "$IDS_MAX" ] && IDS_MAX="$USED"
    echo "next_steps_ids=$IDS_N numbered, $IDS_M without a number, $IDS_D used twice; next N$((IDS_MAX + 1)) ($BASIS)"
    printf '%s\n' "$ids" | sed 1d
    if [ "$IDS_D" -gt 0 ]; then
        ATTENTION=1
        add_note "a number in $NEXT_STEPS names two items, so a reference to it does not say which one is meant — the later item takes the next free number"
    fi
fi

# --- docs/decisions/: the originals of the decisions, and their summary ---------

# A decision that later work follows has a number and a file of its own; the
# lines of docs/PROJECT_SUMMARY.md are a summary, which may be cut. So a line
# without a file is the one to report, and a file without a line is not.
DECISIONS="docs/decisions"
SUMMARY="docs/PROJECT_SUMMARY.md"

# A file that cannot be read has its unread: line above. A frontmatter that is
# never closed is text: its rows are kept until the closing line is seen.
if [ -f "$SUMMARY" ] && [ -r "$SUMMARY" ]; then
    awk -v long="$SUMMARY_LONG" '
        NR == 1 && /^---[ \t\r]*$/ { front = 1; next }
        front && /^---[ \t\r]*$/ { front = 0; list = ""; section = ""; next }'"$NOT_TEXT"'
        /^## / { section = " " $0; sub(/[ \t\r]+$/, "", section) }
        length($0) + 1 >= long { list = list "summary_long: L" NR " " length($0) + 1 " byte(s)" section "\n" }
        END { printf "%s", list }' "$SUMMARY" 2>/dev/null
fi

# highest_name — the highest number among the file names on stdin (0 = none).
# D12-title.md is not an original, but its number is taken.
highest_name() {
    awk '
        { sub(/^.*\//, "") }
        /^D[0-9]+([^0-9].*)?[.]md$/ { sub(/^D/, ""); sub(/[^0-9].*$/, ""); if ($0 + 0 > max) max = $0 + 0 }
        END { print max + 0 }'
}
decisions_used() {
    git -c core.quotepath=off log --all --full-history -m --no-color --format= --name-only -- "./$DECISIONS" 2>/dev/null \
        | highest_name
}

if [ -d "docs" ] && [ ! -x "docs" ]; then
    echo "decisions=not-counted (docs/ could not be listed)"
elif [ -d "$DECISIONS" ] && ! can_list "$DECISIONS"; then
    # The docs/ part above has the unread: line.
    echo "decisions=not-counted ($DECISIONS/ could not be listed)"
    INCOMPLETE=1
else
    DEC_N=0
    DEC_OTHER=0
    DEC_NAMES=""
    DEC_ROWS=""       # <number> <file> L<line>: every place that names a decision
    DEC_REPLACED=""   # <number> <the number that replaced it>
    for f in "$DECISIONS"/*; do
        [ -e "$f" ] || [ -L "$f" ] || continue
        [ -d "$f" ] && continue
        DEC_NAMES="${DEC_NAMES}${f}"$'\n'
        name="${f##*/}"
        id="${name#D}"
        id="${id%.md}"
        case "$id" in ''|0*|*[!0-9]*) id="" ;; esac
        if [ -z "$id" ] || [ "$name" != "D$id.md" ]; then
            DEC_OTHER=$((DEC_OTHER + 1))
            continue
        fi
        DEC_N=$((DEC_N + 1))
        if ! rows="$(awk "$NOT_TEXT"'
                /^(> *|[-*+] +)?([*][*])?(D[0-9]+ ?で置き換え([*( ]|（|。|$)|Replaced by D[0-9]+)/ {
                    sub(/^[^D]*D/, ""); sub(/[^0-9].*$/, ""); print $0 + 0, NR
                }' "$f" 2>/dev/null)"; then
            # An unreadable file has its unread: line above; a link to nowhere has not.
            [ -f "$f" ] || echo "unread: $f"
            INCOMPLETE=1
            continue
        fi
        while read -r by line; do
            [ -n "$by" ] || continue
            DEC_ROWS="${DEC_ROWS}${by} ${f} L${line}"$'\n'
            DEC_REPLACED="${DEC_REPLACED}${id} ${by}"$'\n'
        done <<<"$rows"
    done

    IN_SUMMARY=0
    SUMMARY_SAYS="0 in the summary"
    if [ -e "$SUMMARY" ] || [ -L "$SUMMARY" ]; then
        if [ -f "$SUMMARY" ] && rows="$(awk -v letter=D "$ITEM_ID$NOT_TEXT"'
                { id = item_id($0); if (id != "") print id, NR }' "$SUMMARY" 2>/dev/null)"; then
            while read -r id line; do
                [ -n "$id" ] || continue
                IN_SUMMARY=$((IN_SUMMARY + 1))
                DEC_ROWS="${DEC_ROWS}${id} ${SUMMARY} L${line}"$'\n'
            done <<<"$rows"
            SUMMARY_SAYS="$IN_SUMMARY in the summary"
        else
            SUMMARY_SAYS="summary not read"
            INCOMPLETE=1
        fi
    fi

    DEC_MAX="$(printf '%s' "$DEC_NAMES" | highest_name)"
    DEC_LIST=""
    while read -r id where line; do
        [ -n "$id" ] || continue
        [ "$id" -gt "$DEC_MAX" ] && DEC_MAX="$id"
        if [ ! -e "$DECISIONS/D$id.md" ] && [ ! -L "$DECISIONS/D$id.md" ]; then
            DEC_LIST="${DEC_LIST}decision_no_original: D$id $where $line"$'\n'
            ATTENTION=1
        fi
        [ "$where" = "$SUMMARY" ] || continue
        while read -r old by; do
            [ "$old" = "$id" ] || continue
            DEC_LIST="${DEC_LIST}decision_replaced: D$id $where $line (replaced by D$by)"$'\n'
            ATTENTION=1
        done <<<"$DEC_REPLACED"
    done <<<"$DEC_ROWS"
    look_back decisions_used "$DECISIONS/" "the files" "their" "a number taken on another branch"
    [ "$USED" -gt "$DEC_MAX" ] && DEC_MAX="$USED"
    echo "decisions=$DEC_N original(s), $SUMMARY_SAYS; next D$((DEC_MAX + 1)) ($BASIS)"
    [ "$DEC_OTHER" -gt 0 ] && echo "decisions_other=$DEC_OTHER file(s) directly under $DECISIONS/ that are not D<number>.md"
    printf '%s' "$DEC_LIST"
    [ "$IN_SUMMARY" -gt "$SUMMARY_DECISIONS" ] \
        && echo "summary_decisions: $IN_SUMMARY line(s) in $SUMMARY (over $SUMMARY_DECISIONS)"
fi
printf '%s' "$DEC_FILES"

# --- The auto memory directory --------------------------------------------------

# in_list <newline-separated list> <item> — exact, whole-line match
in_list() { grep -qxF -- "$2" <<<"$1"; }

if [ "$MEMORY_GIVEN" -eq 0 ]; then
    echo "memory=not-given"
    add_note "no memory directory was passed (--memory <dir>), so nothing about memory was counted — this is not zero files"
elif [ ! -d "$MEMORY" ]; then
    echo "memory=no-dir ($MEMORY)"
    add_note "the memory directory does not exist — check the path given to this session before reading it as zero files"
    ATTENTION=1
elif ! can_list "$MEMORY"; then
    echo "unread: $MEMORY"
    echo "memory=not-counted (the directory could not be listed)"
    INCOMPLETE=1
else
    MROOT="$(cd "$MEMORY" 2>/dev/null && pwd -P)" || MROOT="$MEMORY"
    MFILES=""
    MCOUNT=0
    for f in "$MROOT"/*.md; do
        [ -f "$f" ] || continue
        name="$(basename "$f")"
        [ "$name" = "MEMORY.md" ] && continue
        MFILES="${MFILES}${name}"$'\n'
        MCOUNT=$((MCOUNT + 1))
    done
    echo "memory=$MCOUNT file(s)"
    echo "memory_dir=$MROOT"
    MNAMES=""
    MLINKS=""
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        f="$MROOT/$name"
        if n="$(count_lines "$f")" && [ -n "$n" ]; then
            echo "memory: $n line(s) $name"
        else
            echo "unread: $f"
            INCOMPLETE=1
            continue
        fi
        # What a [[link]] can answer to: the name in the frontmatter, and the file name.
        fm="$(awk '
            NR == 1 { sub(/\r$/, ""); if ($0 != "---") exit; next }
            { sub(/\r$/, "") }
            $0 == "---" { exit }
            /^name:/ {
                v = $0; sub(/^name:[ \t]*/, "", v); sub(/[ \t]+$/, "", v)
                if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v) - 2)
                print v; exit
            }' "$f" 2>/dev/null)"
        [ -n "$fm" ] && MNAMES="${MNAMES}${fm}"$'\n'
        MNAMES="${MNAMES}${name%.md}"$'\n'
        links="$(awk -v file="$name" '
            {
                s = $0
                while (match(s, /\[\[[^]]+\]\]/)) {
                    print substr(s, RSTART + 2, RLENGTH - 4) "\t" file
                    s = substr(s, RSTART + RLENGTH)
                }
            }' "$f" 2>/dev/null)"
        [ -n "$links" ] && MLINKS="${MLINKS}${links}"$'\n'
    done <<EOF
$MFILES
EOF

    # MEMORY.md against the files. Without an index, every file is unindexed.
    INDEXED=""
    if [ -f "$MROOT/MEMORY.md" ]; then
        echo "memory_index=present"
        INDEXED="$(awk '
            {
                s = $0
                while (match(s, /\]\([^)]*\.md\)/)) {
                    t = substr(s, RSTART + 2, RLENGTH - 3)
                    s = substr(s, RSTART + RLENGTH)
                    if (index(t, "://") > 0) continue
                    sub(/^\.\//, "", t)
                    print t
                }
            }' "$MROOT/MEMORY.md" 2>/dev/null | sort -u)"
    else
        echo "memory_index=absent"
    fi
    UNINDEXED=""
    NUNINDEXED=0
    while IFS= read -r name; do
        [ -n "$name" ] || continue
        if ! in_list "$INDEXED" "$name"; then
            UNINDEXED="${UNINDEXED}memory_unindexed: ${name}"$'\n'
            NUNINDEXED=$((NUNINDEXED + 1))
        fi
    done <<EOF
$MFILES
EOF
    MISSING=""
    NMISSING=0
    while IFS= read -r target; do
        [ -n "$target" ] || continue
        if [ ! -e "$MROOT/$target" ]; then
            MISSING="${MISSING}memory_missing: ${target}"$'\n'
            NMISSING=$((NMISSING + 1))
        fi
    done <<EOF
$INDEXED
EOF
    echo "memory_unindexed=$NUNINDEXED"
    [ -n "$UNINDEXED" ] && printf '%s' "$UNINDEXED"
    echo "memory_missing=$NMISSING"
    [ -n "$MISSING" ] && printf '%s' "$MISSING"
    if [ "$NUNINDEXED" -gt 0 ] || [ "$NMISSING" -gt 0 ]; then
        ATTENTION=1
        add_note "MEMORY.md and the memory files disagree — the index is what each session loads, so a file it does not point to is not found, and a pointer to a missing file leads nowhere"
    fi

    # [[links]] between memories. A link to a memory that is not written yet is
    # allowed, so an unresolved link is listed and does not change the status.
    NLINKS=0
    NUNRES=0
    UNRES=""
    TAB="$(printf '\t')"
    while IFS= read -r row; do
        [ -n "$row" ] || continue
        NLINKS=$((NLINKS + 1))
        target="${row%%"$TAB"*}"
        from="${row#*"$TAB"}"
        if ! in_list "$MNAMES" "$target"; then
            UNRES="${UNRES}memory_unresolved: [[${target}]] in ${from}"$'\n'
            NUNRES=$((NUNRES + 1))
        fi
    done <<EOF
$MLINKS
EOF
    echo "memory_links=$NLINKS (unresolved $NUNRES)"
    [ -n "$UNRES" ] && printf '%s' "$UNRES"

    # References in the memory files (a path and a heading that are no longer
    # there). The extractor is kaizen-check-refs.py; no second one is written here.
    if [ "$MCOUNT" -eq 0 ]; then
        echo "memory_refs=skipped (no memory file)"
    elif ! command -v python3 >/dev/null 2>&1; then
        echo "memory_refs=skipped (python3 not found — check by hand the paths and headings the memory files point to)"
    elif [ ! -f "$CHECK_REFS" ]; then
        echo "memory_refs=skipped (kaizen-check-refs.py not found next to this script)"
    else
        refs_rc=0
        if [ -d "$KDIR" ]; then
            refs_out="$(python3 "$CHECK_REFS" --project "$ROOT" --knowledge "$KDIR" "$MROOT" 2>&1)" || refs_rc=$?
        else
            refs_out="$(python3 "$CHECK_REFS" --project "$ROOT" "$MROOT" 2>&1)" || refs_rc=$?
        fi
        totals="$(printf '%s\n' "$refs_out" | sed -n 's/^total: //p' | tail -n 1)"
        if [ "$refs_rc" -ge 2 ] || [ -z "$totals" ]; then
            echo "memory_refs=not-checked (kaizen-check-refs.py exited $refs_rc)"
            printf '%s\n' "$refs_out" | grep -E '^(UNREAD|====) ' | sed 's/^/memory_ref: /' || true
            INCOMPLETE=1
        else
            echo "memory_refs=$totals"
            printf '%s\n' "$refs_out" | grep -E '^(MISS|NUM|UNREAD) ' | sed 's/^/memory_ref: /' || true
            [ "$refs_rc" -eq 1 ] && ATTENTION=1
        fi
    fi
fi

[ -n "$NOTES" ] && printf '%s' "$NOTES"
OWN_RC=0
if [ "$INCOMPLETE" -eq 1 ]; then
    echo "note=a file could not be read, a directory could not be listed, or a check did not finish: the numbers above are a lower bound"
    echo "status=incomplete"
    OWN_RC=3
elif [ "$ATTENTION" -eq 1 ]; then
    echo "status=attention"
    OWN_RC=1
else
    echo "status=ok"
fi

# --- docs/LEARNINGS.md: the block of kaizen-learnings-inventory.sh, unchanged ---

echo ""
if [ ! -f "$LEARNINGS_INV" ]; then
    echo "[kaizen-learnings-inventory]"
    echo "error=kaizen-learnings-inventory.sh not found next to this script"
    echo "status=error"
    exit 3
fi
INV_RC=0
bash "$LEARNINGS_INV" --file "docs/LEARNINGS.md" --knowledge "$KDIR" || INV_RC=$?

if [ "$OWN_RC" -eq 3 ] || [ "$INV_RC" -ge 2 ]; then
    exit 3
elif [ "$OWN_RC" -eq 1 ] || [ "$INV_RC" -eq 1 ]; then
    exit 1
fi
exit 0
