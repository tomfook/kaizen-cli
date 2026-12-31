#!/bin/bash
# lint_framework.sh — static lint for the distributed framework
# (commands / skills / agents under framework/.claude, scripts under framework/bin)
#
# Usage: bash tests/lint_framework.sh [framework_dir]
#   framework_dir defaults to ../framework relative to this script.
#
# Guards against failures that are silent at runtime: Claude Code does not
# report a broken frontmatter (the skill or agent just stops being picked up),
# and it rewrites "$0", "$1", ... in a command or SKILL.md body when the item is
# invoked with arguments (so `awk '{print $1}'` breaks only on those runs).
#
# Rules (output: "ERROR [rule] <path>[:line]: <message>"):
#   fm-missing                SKILL.md / agent has no frontmatter block
#   fm-unclosed               frontmatter is opened but never closed
#   fm-name-missing           `name` is absent or empty
#   fm-name-mismatch          `name` differs from the skill directory / agent file name
#   fm-description-missing    `description` is absent or empty
#   fm-description-multiline  multi-line `description` not written as a block scalar (>-)
#   fm-description-colon      plain-scalar `description` contains ": " (YAML reads a key)
#   positional-var            "$<digit>" in commands/*.md or skills/*/SKILL.md
#                             (allowed: "\$1" escape, $ARGUMENTS)
#   skill-no-skillmd          skill directory without SKILL.md
#   prefix                    skill / command / agent without the kaizen- prefix
#   max-lines                 Markdown or template longer than 800 lines,
#                             script (*.sh, *.py) longer than 1500 lines
#   bin-ref                   referenced framework/bin/ script does not exist
#   sweeping-commit           inside a code fence of any .md under .claude/:
#                             `git add -A` / `--all` / `.`, or a `git commit`
#                             (`git -C <dir> commit` included) without `-- <paths>`.
#                             A commit without paths takes everything that is staged,
#                             also what another session staged. The knowledge
#                             repository is shared by every project: commit there
#                             through framework/bin/kaizen-knowledge-commit.sh.
#                             (Prose that says not to use them is outside a fence, and a
#                             `#` comment line inside a fence is not a command.)
#   tool-call-markup          a tool call written out as markup (an opening `invoke`,
#                             `parameter`, or `function_calls` tag) in any .md under
#                             .claude/. Name the tool and the skill in prose: the
#                             reader is a model, and markup in its instructions can be
#                             copied into a reply as text, where nothing runs it.
#   pipe-grep-q               in a script under bin/ (*.sh): a pipe into a reader that
#                             stops before the end of its input: `grep -q`, `grep -m`,
#                             awk with an `exit` outside END, sed with `q`. When the
#                             writer has not finished, it dies of SIGPIPE, and under
#                             pipefail the pipe fails now and then: a match comes back
#                             as "no match", or `set -e` stops the script. Feed the
#                             text with a here-string (grep -q … <<<"$text"), or read
#                             to the end (awk: clear a flag instead of `exit`; sed -n 1p).
#                             `head` stops early too but is not reported: the scripts
#                             use it where nobody looks at the exit code. Where one
#                             does (x="$(printf … | head -n 1)" under set -e), it
#                             fails in the same way. A program that comes from a
#                             variable or a file (awk "$PROG", awk -f) is not read.
#   supporting-file           a *.md beside SKILL.md that nobody is told to read: no row
#                             with a condition names it in a table of SKILL.md whose
#                             header says 読む条件, and no agent definition names its
#                             path. (That each section has a row, where the rows name
#                             sections, is checked by the test of that skill.)
#   hand-search               in any .md under .claude/, and in templates/ (*.md and
#                             *.md.template): a search recipe instead of
#                             kaizen-search-knowledge.sh. Inside a code fence: a
#                             recursive grep, rg, find with grep, or `git grep` in
#                             knowledge/. In a code span: the same with knowledge/ as
#                             the place and a word to search for (`grep -r knowledge/`
#                             and `grep -r ... knowledge/` only talk about it).
#   label-grep                in the same files, in a code fence or a code span: grep,
#                             rg, awk or sed for a marker label of
#                             docs/LEARNINGS.md. The one reader is
#                             kaizen-learnings-inventory.sh.
#   heading-reader            in a script under bin/ that is not in HEADING_READERS: a
#                             pattern of its own for a Markdown heading or a code fence.
#                             A second reader drifts from the first; borrow the functions
#                             of kaizen-check-refs.py, or call the script that counts.
#
# The last four see the usual forms, not every form (a recipe in plain prose, a
# search spread over two commands, line[0] == "#" are not seen).
#
# The YAML check is a limited syntax check on purpose (no runtime dependencies):
# it reads top-level `name` / `description` only and does not parse YAML in full.
#
# Supporting files of a skill (anything other than SKILL.md) are not checked for
# positional variables: they are read with the Read tool, not expanded.
# Substitution spec: https://code.claude.com/docs/en/skills ("string substitutions").
#
# Exit codes: 0=clean, 1=violations found, 2=usage error / nothing to lint

set -uo pipefail

# Markdown is read into the model's context in full, so its size is a hard
# limit. A script is executed, not read whole: its limit only flags accretion,
# and splitting a single-file tool to satisfy a number costs more than it buys.
readonly MAX_LINES=800
readonly MAX_SCRIPT_LINES=1500

# The scripts that read headings or fences themselves. Adding a name here is a
# decision: say what it reads that none of the others does.
#   kaizen-check-refs.py            the reader the Python scripts borrow
#   kaizen-extract-section.sh       one section, by its heading
#   kaizen-learnings-inventory.sh   the entries of docs/LEARNINGS.md
#   kaizen-docs-inventory.sh        the items of docs/NEXT_STEPS.md, and the decisions listed in
#                                   docs/PROJECT_SUMMARY.md
#   test-kaizen-check-knowledge.sh  the output of kaizen-check-knowledge.sh
readonly HEADING_READERS=" kaizen-check-refs.py kaizen-extract-section.sh kaizen-learnings-inventory.sh kaizen-docs-inventory.sh test-kaizen-check-knowledge.sh "

if [ "$#" -gt 1 ]; then
  echo "Usage: lint_framework.sh [framework_dir]" >&2
  exit 2
fi

ROOT="${1:-$(cd "$(dirname "$0")/.." && pwd)/framework}"
if [ ! -d "$ROOT/.claude" ]; then
  echo "Error: not a framework directory (no .claude/): $ROOT" >&2
  exit 2
fi
ROOT="$(cd "$ROOT" && pwd)"

VIOLATIONS=0
N_SKILLS=0
N_COMMANDS=0
N_AGENTS=0

err() {  # <rule> <location> <message>
  VIOLATIONS=$((VIOLATIONS + 1))
  echo "ERROR [$1] $2: $3"
}

# parse_frontmatter <file> — prints one token per line:
#   nofm | unclosed | name-missing | name=<value> | desc=<missing|empty|ok|multiline|colon>
parse_frontmatter() {
  awk -v SQ="'" '
    function trim(s) { sub(/^[ \t]+/, "", s); sub(/[ \t]+$/, "", s); return s }
    function is_quote(c) { return c == "\"" || c == SQ }
    function unquote(s,   first) {
      first = substr(s, 1, 1)
      if (length(s) >= 2 && is_quote(first) && substr(s, length(s), 1) == first)
        return substr(s, 2, length(s) - 2)
      return s
    }
    function desc_state() {
      if (desc_kind == "block") return (desc_cont > 0) ? "ok" : "empty"
      if (desc_val == "") return (desc_cont > 0) ? "multiline" : "empty"
      if (desc_cont > 0) return "multiline"
      if (is_quote(substr(desc_val, 1, 1))) return (trim(unquote(desc_val)) == "") ? "empty" : "ok"
      if (index(desc_val, ": ") > 0) return "colon"
      return "ok"
    }
    { sub(/\r$/, "") }
    NR == 1 {
      if ($0 != "---") { nofm = 1; exit }
      next
    }
    $0 == "---" { closed = 1; exit }
    /^[A-Za-z_][A-Za-z0-9_-]*:/ {
      key = $0; sub(/:.*/, "", key)
      val = $0; sub(/^[^:]*:/, "", val); val = trim(val)
      cur = key
      if (key == "name") { have_name = 1; name_val = trim(unquote(val)) }
      if (key == "description") {
        have_desc = 1; desc_val = val; desc_cont = 0
        desc_kind = (val ~ /^[>|][-+0-9]*[ \t]*(#.*)?$/) ? "block" : "plain"
      }
      next
    }
    /^[ \t]+[^ \t]/ { if (cur == "description") desc_cont++ }
    END {
      if (NR == 0 || nofm) { print "nofm"; exit }
      if (!closed) { print "unclosed"; exit }
      if (have_name && name_val != "") print "name=" name_val; else print "name-missing"
      print "desc=" (have_desc ? desc_state() : "missing")
    }
  ' "$1"
}

# check_frontmatter <file> <rel> <expected_name> <required|optional>
#   optional: a missing block is fine (commands), and so are missing keys;
#             what is present must still be well-formed.
check_frontmatter() {
  local file="$1" rel="$2" expected="$3" mode="$4"
  local token

  while IFS= read -r token; do
    case "$token" in
      nofm)
        [ "$mode" = "required" ] && err fm-missing "$rel" "no frontmatter block (first line must be ---)" ;;
      unclosed)
        err fm-unclosed "$rel" "frontmatter is not closed with ---" ;;
      name-missing)
        [ "$mode" = "required" ] && err fm-name-missing "$rel" "frontmatter has no non-empty 'name'" ;;
      name=*)
        if [ "$mode" = "required" ] && [ "${token#name=}" != "$expected" ]; then
          err fm-name-mismatch "$rel" "name '${token#name=}' should be '$expected'"
        fi ;;
      desc=missing|desc=empty)
        [ "$mode" = "required" ] && err fm-description-missing "$rel" "frontmatter has no non-empty 'description'" ;;
      desc=multiline)
        err fm-description-multiline "$rel" "multi-line description must be a block scalar (description: >-)" ;;
      desc=colon)
        err fm-description-colon "$rel" "plain description contains ': ' — use a block scalar (description: >-)" ;;
    esac
  done < <(parse_frontmatter "$file")
  return 0
}

# check_positional <file> <rel> — "$<digit>" not escaped by exactly one backslash
# ("\\$1" still expands, so only a single backslash counts as an escape).
check_positional() {
  local file="$1" rel="$2" hit
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    err positional-var "$rel:${hit%%:*}" "positional variable in body: ${hit#*:}"
  done < <(awk '
    {
      rest = $0; pos = 0
      while ((i = index(rest, "$")) > 0) {
        pos += i
        if (substr(rest, i + 1, 1) ~ /[0-9]/) {
          n = 0
          for (j = pos - 1; j >= 1 && substr($0, j, 1) == "\\"; j--) n++
          if (n != 1) { printf "%d:%s\n", NR, $0; break }
        }
        rest = substr(rest, i + 1)
      }
    }
  ' "$file")
  return 0
}

check_prefix() {  # <name> <rel>
  case "$1" in
    kaizen-*) ;;
    *) err prefix "$2" "name must start with 'kaizen-'" ;;
  esac
}

# has_reading_condition <SKILL.md> <file name> — is there a row for the file, with
# no empty cell, in a table whose header says 読む条件?
has_reading_condition() {
  LC_ALL=C awk -v name="$2" '
    !/^[ \t]*\|/ { rows = 0; next }
    { rows++ }
    rows == 1 { cond = index($0, "読む条件"); next }
    cond && !/\|[ \t]*\|/ {
      rest = $0; before = ""
      while ((i = index(rest, name)) > 0) {
        if (i > 1) before = substr(rest, i - 1, 1)
        if (before !~ /[A-Za-z0-9_-]/) { found = 1; exit }
        rest = substr(rest, i + length(name))
        before = "x"
      }
    }
    END { exit !found }
  ' "$1"
}

check_supporting_files() {  # <skill dir> <rel>
  local file name
  while IFS= read -r file; do
    name="${file#"$1"/}"
    has_reading_condition "$1/SKILL.md" "$name" && continue
    grep -rqF -- "$2/$name" "$ROOT/.claude/agents" 2>/dev/null && continue
    err supporting-file "$2/$name" "nobody is told when to read it — add a row to the table of reading conditions (読む条件) in SKILL.md"
  done < <(find "$1" -type f -name '*.md' ! -path "$1/SKILL.md" | sort)
}

# --- skills ---

for dir in "$ROOT"/.claude/skills/*/; do
  [ -d "$dir" ] || continue
  N_SKILLS=$((N_SKILLS + 1))
  name="$(basename "$dir")"
  rel=".claude/skills/$name"
  check_prefix "$name" "$rel"
  if [ ! -f "$dir/SKILL.md" ]; then
    err skill-no-skillmd "$rel" "skill directory has no SKILL.md"
    continue
  fi
  check_frontmatter "$dir/SKILL.md" "$rel/SKILL.md" "$name" required
  check_positional "$dir/SKILL.md" "$rel/SKILL.md"
  check_supporting_files "${dir%/}" "$rel"
done

# --- commands ---

for file in "$ROOT"/.claude/commands/*.md; do
  [ -f "$file" ] || continue
  N_COMMANDS=$((N_COMMANDS + 1))
  name="$(basename "$file")"
  rel=".claude/commands/$name"
  check_prefix "$name" "$rel"
  check_frontmatter "$file" "$rel" "${name%.md}" optional
  check_positional "$file" "$rel"
done

# --- agents ---

for file in "$ROOT"/.claude/agents/*.md; do
  [ -f "$file" ] || continue
  N_AGENTS=$((N_AGENTS + 1))
  name="$(basename "$file")"
  rel=".claude/agents/$name"
  check_prefix "$name" "$rel"
  check_frontmatter "$file" "$rel" "${name%.md}" required
done

# Zero targets means the directory layout was not understood — not "clean".
if [ $((N_SKILLS + N_COMMANDS + N_AGENTS)) -eq 0 ]; then
  echo "Error: no skills, commands, or agents found under $ROOT/.claude" >&2
  exit 2
fi

# --- file length (every file under the framework directory) ---

N_FILES=0
while IFS= read -r file; do
  N_FILES=$((N_FILES + 1))
  lines="$(wc -l < "$file")"
  case "$file" in
    *.sh|*.py) limit="$MAX_SCRIPT_LINES" ;;
    *)         limit="$MAX_LINES" ;;
  esac
  if [ "$lines" -gt "$limit" ]; then
    err max-lines "${file#"$ROOT"/}" "$((lines)) lines (limit $limit) — split the file"
  fi
done < <(find "$ROOT" -type f | sort)

# --- referenced framework/bin/ scripts exist ---

while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  file="${hit%%:*}"
  rest="${hit#*:}"
  lineno="${rest%%:*}"
  ref="${rest#*:}"
  script="${ref#framework/bin/}"
  # Globs (kaizen-*.sh) and sentence-final dots are not script names.
  case "$script" in *'*'*) continue ;; esac
  while [ "${script%.}" != "$script" ]; do script="${script%.}"; done
  [ -n "$script" ] || continue
  if [ ! -f "$ROOT/bin/$script" ]; then
    err bin-ref "${file#"$ROOT"/}:$lineno" "framework/bin/$script does not exist"
  fi
done < <(find "$ROOT/.claude" -type f -name '*.md' -exec grep -HnoE 'framework/bin/[A-Za-z0-9._*-]+' {} + | sort -u)

# --- no sweeping git add / pathless commit in a code fence ---

while IFS= read -r file; do
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    err sweeping-commit "${file#"$ROOT"/}:${hit%%:*}" "${hit#*:}"
  done < <(awk -v q="'" '
    # The word that ends a here-document opened on this line ("" when none).
    # Its body is text, not commands: a commit message may say "git commit".
    function heredoc_word(cmd,   t) {
      if (match(cmd, "(^|[^<])<<-?[ \t]*[" q "\"]?[A-Za-z_][A-Za-z0-9_]*") == 0) return ""
      t = substr(cmd, RSTART, RLENGTH)
      sub("^[^<]?<<-?[ \t]*[" q "\"]?", "", t)
      return t
    }
    function check(cmd, n) {
      if (cmd ~ /^[ \t]*#/) return
      if (cmd !~ /git[ \t]/) return
      if (cmd ~ /[ \t]add[ \t]+-A/ || cmd ~ /[ \t]add[ \t]+--all/ || cmd ~ /[ \t]add[ \t]+\.[ \t]*$/ || cmd ~ /[ \t]add[ \t]+\.[ \t]/) {
        printf "%d:git add that stages everything — pass the files to kaizen-knowledge-commit.sh\n", n
        return
      }
      if (cmd ~ /(^|[;&|(])[ \t]*git([ \t]+-C[ \t]+("[^"]*"|[^ \t]+))?[ \t]+commit([ \t]|$)/ && cmd !~ /[ \t]--([ \t]|$)/) {
        printf "%d:git commit without -- <paths> — name the files (in knowledge/: kaizen-knowledge-commit.sh)\n", n
      }
    }
    /^[ \t]*(```|~~~)/ { in_fence = !in_fence; buf = ""; until = ""; next }
    !in_fence { next }
    until != "" {
      line = $0
      sub(/^[ \t]+/, "", line)
      if (line == until) until = ""
      next
    }
    {
      line = $0
      if (buf == "") start = NR
      if (line ~ /\\[ \t]*$/) { sub(/\\[ \t]*$/, " ", line); buf = buf line; next }
      check(buf line, start)
      until = heredoc_word(buf line)
      buf = ""
    }
  ' "$file")
done < <(find "$ROOT/.claude" -type f -name '*.md' | sort)

# --- no hand-made search of knowledge/, no grep for a marker label ---

while IFS= read -r file; do
  while IFS= read -r hit; do
    [ -n "$hit" ] || continue
    rest="${hit#*:}"
    err "${rest%%:*}" "${file#"$ROOT"/}:${hit%%:*}" "${rest#*:}"
  done < <(LC_ALL=C awk '
    BEGIN {
      START = "(^|[^A-Za-z0-9_.-])"
      GREP = START "[ef]?grep[ \t]"
      RECURSIVE = GREP "([^|;&]*[ \t])?(-[A-Za-z]*[rR][A-Za-z]*|--recursive|--dereference-recursive)([ \t]|$)"
      LABEL = START "([ef]?grep|rg|awk|sed)[ \t].*(昇格候補|昇格先|棚卸し|Promotion candidate|Promoted|Inventory)"
      PLACE = "knowledge|KAIZEN_KNOWLEDGE_DIR"
    }
    function searches(cmd) {
      return cmd ~ RECURSIVE || cmd ~ (START "rg[ \t]") || cmd ~ (START "find[ \t].*[ \t]([ef]?grep|rg)[ \t]") || (cmd ~ (START "git[ \t]([^|;&]*[ \t])?grep[ \t]") && cmd ~ PLACE)
    }
    # Is there a word to search for before the place? "grep -r knowledge/" names the command only.
    function has_word(cmd,   n, i, w) {
      n = split(cmd, w, /[ \t]+/)
      for (i = 1; i <= n; i++) if (w[i] ~ /grep$|^rg$/) break
      for (i++; i <= n; i++) {
        if (w[i] ~ /^-/) continue
        return w[i] != "..." && w[i] != "…" && w[i] !~ PLACE
      }
      return 0
    }
    function report(rule, n) {
      if (rule == "hand-search")
        printf "%d:hand-search:a search recipe — call kaizen-search-knowledge.sh (it follows the links, and says when nothing was searched)\n", n
      else
        printf "%d:label-grep:a search for a marker label — kaizen-learnings-inventory.sh reads the markers\n", n
    }
    function check(cmd, n) {
      if (cmd ~ /^[ \t]*#/) return
      if (searches(cmd)) report("hand-search", n)
      if (cmd ~ LABEL) report("label-grep", n)
    }
    /^[ \t]*(```|~~~)/ { in_fence = !in_fence; buf = ""; next }
    !in_fence {
      n = split($0, span, "`")
      for (i = 2; i <= n; i += 2) {
        if (span[i] ~ PLACE && searches(span[i]) && has_word(span[i])) report("hand-search", NR)
        if (span[i] ~ LABEL) report("label-grep", NR)
      }
      next
    }
    {
      line = $0
      if (buf == "") start = NR
      if (line ~ /\\[ \t]*$/) { sub(/\\[ \t]*$/, " ", line); buf = buf line; next }
      check(buf line, start)
      buf = ""
    }
  ' "$file")
done < <({ find "$ROOT/.claude" -type f -name '*.md'
           [ ! -d "$ROOT/templates" ] || find "$ROOT/templates" -type f \( -name '*.md' -o -name '*.md.template' \); } | sort)

# --- no tool call written out as markup ---

while IFS= read -r hit; do
  [ -n "$hit" ] || continue
  file="${hit%%:*}"
  rest="${hit#*:}"
  err tool-call-markup "${file#"$ROOT"/}:${rest%%:*}" "tool call written as markup — name the tool in prose (e.g. \"with the Skill tool\")"
done < <(find "$ROOT/.claude" -type f -name '*.md' \
  -exec grep -HnE '<([a-z]+:)?(invoke|parameter)[[:space:]]+name=|<([a-z]+:)?function_calls>' {} + | sort)

# --- no pipe into a reader that stops early, in a script ---

if [ -d "$ROOT/bin" ]; then
  while IFS= read -r file; do
    while IFS=$'\t' read -r hit reader; do
      [ -n "$hit" ] || continue
      err pipe-grep-q "${file#"$ROOT"/}:$hit" "pipe into $reader — it stops before the end, and under pipefail the pipe can fail although nothing is wrong; feed the text with a here-string, or read to the end"
    done < <(awk -v SQ="'" '
      # walk(s): s is shell text after the name of a command. Adds what the command is
      # given to arg, the quotes taken off, with a newline between two words. Returns
      # the place of the character that ends the command, 0 when it goes on in the
      # next line (an open quote, or a backslash at the end).
      function walk(s,   i, c, n) {
        n = length(s)
        for (i = 1; i <= n; i++) {
          c = substr(s, i, 1)
          if (quote != "") {
            if (c == quote) { quote = ""; continue }
            if (c == "\\" && quote == "\"") c = substr(s, ++i, 1)
            arg = arg c
          } else if (c == "\\") {
            if (i == n) return 0
            arg = arg substr(s, ++i, 1)
          } else if (c == SQ || c == "\"") quote = c
          else if (c ~ /[|;&)]/) return i
          else arg = arg (c ~ /[ \t]/ ? "\n" : c)
        }
        if (quote != "") { arg = arg "\n"; return 0 }
        return n + 1
      }
      # t without its END blocks: an exit in there comes after the last line was read.
      function without_end(t,   i, c, depth, head) {
        while (match(t, /(^|[^A-Za-z0-9_])END[ \t\n]*\{/)) {
          head = substr(t, 1, RSTART - 1)
          depth = 1
          for (i = RSTART + RLENGTH; i <= length(t) && depth > 0; i++) {
            c = substr(t, i, 1)
            depth += (c == "{") - (c == "}")
          }
          t = head "\n" substr(t, i)
        }
        return t
      }
      function judge() {
        if (command == "awk") {
          gsub(/"([^"\\]|\\.)*"/, "\"\"", arg)
          if (without_end(arg) ~ /(^|[^A-Za-z0-9_\/])exit([^A-Za-z0-9_]|$)/) print from "\tawk with an exit outside END"
        } else if (arg ~ /(^|[0-9\/{;!I \t\n])[qQ][ \t]*[0-9]*[ \t]*([;}\n]|$)/) print from "\tsed with q"
        command = ""
      }

      command == "" && /^[ \t]*#/ { next }
      {
        # A pipe at the end of the line before belongs to the command of this line.
        rest = (piped ? "|" : "") $0
        piped = (rest ~ /(^|[^|])\|[ \t]*\\?$/)
        if (command == "" && rest ~ GREP) print NR "\tgrep -q or -m"
        while (1) {
          if (command == "") {
            if (!match(rest, AWK_SED)) break
            command = (substr(rest, RSTART, RLENGTH) ~ /awk[ \t]*$/) ? "awk" : "sed"
            from = NR; arg = ""; quote = ""
            rest = substr(rest, RSTART + RLENGTH)
          } else if ($0 ~ /^[ \t]*#/ && quote != "") break   # a comment in the program
          at = walk(rest)
          if (at == 0) break
          judge()
          rest = substr(rest, at)
          if (rest ~ GREP) print NR "\tgrep -q or -m"
        }
      }
      BEGIN {
        PIPE = "(^|[^|])[|][ \t]*(command[ \t]+|[A-Za-z_][A-Za-z0-9_]*=[^ \t]*[ \t]+)*"
        GREP = PIPE "[ef]?grep([ \t]+-[A-Za-z][^ \t]*|[ \t]+--[a-z][^ \t]*)*[ \t]+(-[A-Za-z]*[qm]|--quiet|--silent|--max-count)"
        AWK_SED = PIPE "([gmn]?awk|sed)([ \t]|$)"
      }
      END { if (command != "") judge() }
    ' "$file" | sort -n -u)
  done < <(find "$ROOT/bin" -type f -name '*.sh' | sort)
fi

# --- one reader of headings and code fences ---

if [ -d "$ROOT/bin" ]; then
  # "^" (after a quote, a slash or a bracket, with room for spaces and groups), then the marks
  # (backticks also as \`\`\`, the way they are written in a bash pattern).
  marks='(#[#+*{ []|(\\?`)(\\?`)(\\?`)|~~~|`\{3|~\{3|`\+|~\+)'
  anchored='\^(\\?\(|\?:|\[\[?[^]]*\]\]?[*+?]?|\\[st][*+?]?| |\*)*'"$marks"
  starts='startswith\(\(?["'"'"'](#["'"'"']\)|##|# |```|~~~)'
  while IFS= read -r file; do
    case "$HEADING_READERS" in *" $(basename "$file") "*) continue ;; esac
    # Left out: a comment, and sub(/^#+ */, "", t), which takes the marks off a
    # heading that another script found.
    while IFS= read -r hit; do
      [ -n "$hit" ] || continue
      err heading-reader "bin/$(basename "$file"):${hit%%:*}" "a pattern of its own for headings or code fences — borrow it (HEADING_READERS in the lint lists who reads them)"
    done < <(grep -nE "$anchored|$starts" "$file" | grep -vE '^[0-9]+:[[:space:]]*(#|g?sub\(/)')
  done < <(find "$ROOT/bin" -type f \( -name '*.sh' -o -name '*.py' \) | sort)
fi

# --- summary ---

echo "lint: $N_SKILLS skill(s), $N_COMMANDS command(s), $N_AGENTS agent(s), $N_FILES file(s) checked — $VIOLATIONS violation(s)"
if [ "$VIOLATIONS" -gt 0 ]; then
  exit 1
fi
exit 0
