#!/bin/bash
# Tests for tests/lint_framework.sh (static lint of the distributed framework)
# Usage: bash tests/test_static_lint.sh
#
# 1. The real framework/ must be clean (this is the gate run by run_all.sh).
# 2. Each rule has a fixture that violates only that rule and must turn red.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

LINT="$KAIZEN_CLI_DIR/tests/lint_framework.sh"

# --- Fixture ---

# A minimal framework tree that passes every rule. Each test mutates one thing.
setup_lint_env() {
  setup_test_env "$1"
  FX="$TEST_HOME/framework"
  mkdir -p "$FX/.claude/skills/kaizen-alpha" "$FX/.claude/commands" "$FX/.claude/agents" "$FX/bin"

  cat > "$FX/.claude/skills/kaizen-alpha/SKILL.md" <<'EOF'
---
name: kaizen-alpha
description: >-
  Applied when editing files. Usage: "/kaizen-alpha"
  Second line: with a colon, which is fine inside a block scalar.
---

# kaizen-alpha

Run `bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-tool.sh"` and read the output.

| 分冊 | 読む条件 |
|---|---|
| [REFERENCE.md](REFERENCE.md) | When a field is not clear |
| `.claude/skills/kaizen-alpha/GUIDE.md § Steps` | When committing |
| [LONG.md](LONG.md) | When the file is long |
EOF

  # Supporting file: read with the Read tool, so positional variables are allowed.
  # The table above and the agent both name it: a test may write either of them anew.
  cat > "$FX/.claude/skills/kaizen-alpha/REFERENCE.md" <<'EOF'
# Reference

    awk '{print $1}' file
EOF

  # Commands carry no frontmatter in this project.
  cat > "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'
# A command

Target: `knowledge/$ARGUMENTS` (first of `$ARGUMENTS[0]`).
Scripts live in `framework/bin/` and match `framework/bin/kaizen-*.sh`.
EOF

  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name: kaizen-agent
model: sonnet
description: Audits files and reports findings
tools: Read, Grep, Bash
---

# kaizen-agent

Read `.claude/skills/kaizen-alpha/REFERENCE.md` first.
EOF

  echo '#!/bin/bash' > "$FX/bin/kaizen-tool.sh"
}

# run_lint — sets LINT_OUTPUT and LINT_RC
run_lint() {
  LINT_RC=0
  LINT_OUTPUT=$(bash "$LINT" "$FX" 2>&1) || LINT_RC=$?
}

# expect_only <rule> <path fragment> — exit 1, the rule is reported at the path,
# and it is the only violation (so the fixture isolates one rule).
expect_only() {
  local rule="$1" where="$2" ok=0
  run_lint
  if [ "$LINT_RC" -ne 1 ]; then
    echo "  FAIL: exit code should be 1, got $LINT_RC"
    ok=1
  fi
  # Two steps instead of a pipe: under pipefail, `grep | grep -q` can fail
  # spuriously when the reader exits first.
  local rule_lines
  rule_lines=$(grep -F "ERROR [$rule] " <<<"$LINT_OUTPUT" || true)
  if ! grep -qF "$where" <<<"$rule_lines"; then
    echo "  FAIL: expected [$rule] at '$where'"
    ok=1
  fi
  assert_output_contains "$LINT_OUTPUT" "— 1 violation(s)" \
    "exactly one violation expected" || ok=1
  if [ "$ok" -ne 0 ]; then
    echo "$LINT_OUTPUT" | sed 's/^/    | /'
  fi
  return "$ok"
}

expect_clean() {
  local ok=0
  run_lint
  if [ "$LINT_RC" -ne 0 ]; then
    echo "  FAIL: exit code should be 0, got $LINT_RC"
    echo "$LINT_OUTPUT" | sed 's/^/    | /'
    ok=1
  fi
  assert_output_contains "$LINT_OUTPUT" "— 0 violation(s)" "no violations expected" || ok=1
  return "$ok"
}

# run_case <test name> <mutation function> <expectation...>
run_case() {
  local test_name="$1" mutate="$2"
  shift 2
  setup_lint_env "$test_name"
  local ok=0
  "$mutate"
  "$@" || ok=1
  record_result "$test_name" "$ok"
  teardown_test_env
}

no_mutation() { :; }

# --- Real framework ---

test_real_framework_clean() {
  local test_name="real framework/ passes the lint"
  setup_test_env "$test_name"
  local ok=0

  local output rc=0
  output=$(bash "$LINT" 2>&1) || rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "  FAIL: framework/ has lint violations (exit $rc)"
    echo "$output" | sed 's/^/    | /'
    ok=1
  fi
  # Guard against a vacuous pass: the lint must have found something to check.
  if grep -qE 'lint: 0 skill\(s\)|, 0 command\(s\)|, 0 agent\(s\)' <<<"$output"; then
    echo "  FAIL: lint found no skills, commands, or agents: $output"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Frontmatter mutations ---

mut_fm_missing() {
  printf '# kaizen-alpha\n\nNo frontmatter here.\n' > "$FX/.claude/skills/kaizen-alpha/SKILL.md"
}

mut_fm_unclosed() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name: kaizen-agent
description: Audits files and reports findings

# kaizen-agent
EOF
}

mut_name_missing() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
description: Audits files and reports findings
---
EOF
}

mut_name_empty() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name:
description: Audits files and reports findings
---
EOF
}

mut_name_mismatch_skill() {
  cat > "$FX/.claude/skills/kaizen-alpha/SKILL.md" <<'EOF'
---
name: kaizen-renamed
description: Applied when editing files
---
EOF
}

mut_name_mismatch_agent() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name: kaizen-other
description: Audits files and reports findings
---
EOF
}

mut_desc_missing() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name: kaizen-agent
tools: Read
---
EOF
}

mut_desc_empty_block() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name: kaizen-agent
description: >-
tools: Read
---
EOF
}

mut_desc_multiline_plain() {
  cat > "$FX/.claude/skills/kaizen-alpha/SKILL.md" <<'EOF'
---
name: kaizen-alpha
description: Applied when editing files
  and continued on a second line
---
EOF
}

mut_desc_colon() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name: kaizen-agent
description: Audits files. Usage: run it after edits
---
EOF
}

mut_desc_quoted_colon() {
  cat > "$FX/.claude/agents/kaizen-agent.md" <<'EOF'
---
name: kaizen-agent
description: "Audits files. Usage: run it after edits"
---
EOF
}

mut_command_fm_unclosed() {
  cat > "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'
---
description: A command

# A command
EOF
}

mut_command_fm_colon() {
  cat > "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'
---
description: A command. Usage: /kaizen-cmd
---

# A command
EOF
}

# --- Positional-variable mutations ---

mut_positional_command() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

```bash
git log --oneline | awk '{print $1}'
```
EOF
}

mut_positional_skill() {
  cat >> "$FX/.claude/skills/kaizen-alpha/SKILL.md" <<'EOF'

The first argument is $0 and the price is unrelated.
EOF
}

mut_positional_double_backslash() {
  # A doubled backslash does not escape: "$1" is still expanded.
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

Literal: \\$1
EOF
}

mut_positional_escaped() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

Costs \$1.00 per run. See also $ARGUMENTS, $HOME and ${CLAUDE_SKILL_DIR}.
EOF
}

# --- Sweeping-commit mutations ---

mut_sweep_add_all() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

```bash
git -C "$KAIZEN_KNOWLEDGE_DIR" add -A
```
EOF
}

mut_sweep_add_dot_supporting_file() {
  # Supporting files of a skill are read by the model too.
  cat > "$FX/.claude/skills/kaizen-alpha/GUIDE.md" <<'EOF'
# Guide

```bash
cd knowledge && git add .
```
EOF
}

mut_sweep_bare_commit() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

```bash
git -C "$KAIZEN_KNOWLEDGE_DIR" commit \
  -m "kaizen: everything in the index"
```
EOF
}

mut_sweep_allowed() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

Do not use `git add -A` or `git -C "$KAIZEN_KNOWLEDGE_DIR" commit -m x` here.

```bash
# NG: git add -A
git -C knowledge rm some-topic/OLD.md
git -C knowledge commit -m "kaizen: named" -- some-topic/OLD.md
git add src/app.py
git commit -m "feat: project commit" -- src/app.py
git commit -F - -- src/app.py docs/GUIDE.md <<'MSG'
feat: a message on stdin that talks about git commit

git commit is the first word of this line of the body, and it is text
MSG
git log -1 --format=%B
echo "add -A and git commit are only text here"
```
EOF
}
mut_sweep_project_commit() {
  cat >> "$FX/.claude/skills/kaizen-alpha/GUIDE.md" <<'EOF'

```bash
git add src/app.py
git commit -m "feat: takes whatever is staged"
```
EOF
}
mut_sweep_after_heredoc() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

```bash
git commit -F - -- src/app.py <<'MSG'
feat: this body is text
MSG
git commit -m "fix: the next command is read again"
```
EOF
}
mut_sweep_project_commit_stdin() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

```bash
git add src/app.py && git commit -q -F - <<'MSG'
feat: the message is on stdin, the paths are missing
MSG
```
EOF
}

# --- Distribution-convention mutations ---

mut_prefix_skill() {
  mkdir -p "$FX/.claude/skills/my-skill"
  cat > "$FX/.claude/skills/my-skill/SKILL.md" <<'EOF'
---
name: my-skill
description: A skill without the prefix
---
EOF
}

mut_prefix_command() {
  echo "# Deploy" > "$FX/.claude/commands/deploy.md"
}

mut_prefix_agent() {
  cat > "$FX/.claude/agents/reviewer.md" <<'EOF'
---
name: reviewer
description: An agent without the prefix
---
EOF
}

mut_skill_no_skillmd() {
  mkdir -p "$FX/.claude/skills/kaizen-empty"
  echo "# notes" > "$FX/.claude/skills/kaizen-empty/NOTES.md"
}

# Markdown (read into context in full): 800 lines. Scripts: 1500 lines.
mut_max_lines() {
  seq 1 801 | sed 's/^/line /' > "$FX/.claude/skills/kaizen-alpha/LONG.md"
}

mut_exactly_max_lines() {
  seq 1 800 | sed 's/^/line /' > "$FX/.claude/skills/kaizen-alpha/LONG.md"
}

mut_max_lines_template() {
  mkdir -p "$FX/templates"
  seq 1 801 | sed 's/^/line /' > "$FX/templates/LONG.md.template"
}

mut_max_script_lines() {
  seq 1 1501 | sed 's/^/# line /' > "$FX/bin/kaizen-long.sh"
}

mut_exactly_max_script_lines() {
  seq 1 1500 | sed 's/^/# line /' > "$FX/bin/kaizen-long.py"
}

mut_bin_ref_missing() {
  cat >> "$FX/.claude/agents/kaizen-agent.md" <<'EOF'

Run `bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-gone.sh" --all`.
EOF
}

mut_bin_ref_sentence_end() {
  # A sentence-final dot is not part of the script name.
  cat >> "$FX/.claude/agents/kaizen-agent.md" <<'EOF'

The check lives in framework/bin/kaizen-tool.sh.
EOF
}

mut_tool_call_markup() {
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

<invoke name="Skill">
EOF
}

mut_tool_call_prose() {
  # Naming the tool, and a placeholder in angle brackets, are not markup.
  cat >> "$FX/.claude/commands/kaizen-cmd.md" <<'EOF'

Run the `kaizen-alpha` skill (Skill tool) before editing `<file>` with `<parameter>`.
EOF
}

mut_pipe_grep_q() {
  cat >> "$FX/bin/kaizen-tool.sh" <<'EOF'
in_list() { printf '%s\n' "$1" | grep -qxF -- "$2"; }
EOF
}

mut_pipe_grep_q_options_first() {
  cat >> "$FX/bin/kaizen-tool.sh" <<'EOF'
if echo "$out" |command grep -F -Eq 'x'; then :; fi
EOF
}

mut_pipe_grep_q_allowed() {
  # A here-string, a file argument, an `||` fallback, a comment, and a pipe into
  # a grep that prints are not the shape.
  cat >> "$FX/bin/kaizen-tool.sh" <<'EOF'
in_list() { grep -qxF -- "$2" <<<"$1"; }
grep -q 'x' "$file" || grep -q 'y' "$file"
# printf '%s\n' "$1" | grep -q x
last="$(printf '%s\n' "$out" | grep -E '^total:' | tail -n 1)"
EOF
}

# Each line of the fixture below is one form; the lines are reported one by one.
mut_pipe_early_grep_sed() {
  cat >> "$FX/bin/kaizen-tool.sh" <<'EOF'
a="$(printf '%s\n' "$1" | grep -m 1 x)"
b="$(printf '%s\n' "$1" | grep -F -m1 -- x | tr -d ' ')"
c="$(printf '%s\n' "$1" | LC_ALL=C grep -E --max-count=1 x)"
d="$(printf '%s\n' "$1" | sed 1q)"
e="$(printf '%s\n' "$1" | sort | sed -n '/^x/{p;q;}' | tr -d ' ')"
f="$(printf '%s\n' "$1" |
  grep -q x)"
g="$(printf '%s\n' "$1" | awk '{ print $1 }' | grep -q x)"
h="$(printf '%s\n' "$1" | awk '
  { print $1 }
' | grep -q x)"
EOF
}

mut_pipe_early_awk() {
  cat >> "$FX/bin/kaizen-tool.sh" <<'EOF'
a="$(printf '%s\n' "$1" | awk '/^x /{ exit } { print }')"
b="$(printf '%s\n' "$1" | awk -F'|' -v want="$2" '
  # the first row
  $1 == want { print $2; exit }
' | tr -d ' ')"
c="$(printf '%s\n' "$1" | awk "{ print \$1; exit 0 }")"
d="$(printf '%s\n' "$1" | awk 'END { if (n) { exit 1 } } /x/ { n++; exit(2) }')"
e="$(printf '%s\n' "$1" | awk '{ n++ } END { exit !n }' | awk '{ exit }')"
EOF
}

mut_pipe_early_allowed() {
  # Read to the end: an exit in END (with a block inside), a flag, a word or a
  # string that only looks like exit, a sed that prints or substitutes a q.
  # Not a pipe: a file as the input, `||`. head is left out on purpose.
  cat >> "$FX/bin/kaizen-tool.sh" <<'EOF'
printf '%s\n' "$1" | awk '/a/ { s = NR } END { if (!s) { exit 2 } exit !(s && s < 9) }'
printf '%s\n' "$1" | awk '
  # no exit here
  on && !/^  / { on = 0 }
  on { exit_code = "exit"; print "exit } " $1 }
  END {
    exit 1
  }'
awk '/^x / { exit } { print }' "$file" || awk '{ exit }' "$file"
sed 1q "$file"
printf '%s\n' "$1" | sed -n 1p | sed 's/q/x/; s/x/q/' | sed '$q'
printf '%s\n' "$1" | grep -c x | grep -E 'm|q' | grep -e -x-m
printf '%s\n' "$1" | head -n 1
EOF
}

# add_doc <path under .claude/> — append stdin
add_doc() { cat >> "$FX/.claude/$1"; }

mut_supporting_no_row() { echo "# Extra" | add_doc skills/kaizen-alpha/EXTRA.md; }

mut_supporting_in_folder() {
  mkdir -p "$FX/.claude/skills/kaizen-alpha/more"
  echo "# Reference" | add_doc skills/kaizen-alpha/more/REFERENCE.md
}

mut_supporting_prose_only() {
  # Named in prose, in a table without conditions, and as the end of another name.
  echo "# Rules" | add_doc skills/kaizen-alpha/RULES.md
  add_doc skills/kaizen-alpha/SKILL.md <<'EOF'

See [RULES.md](RULES.md).

| File | Lines |
|---|---|
| RULES.md | 10 |

| 分冊 | 読む条件 |
|---|---|
| [MORE_RULES.md](MORE_RULES.md) | Always |
EOF
}

mut_supporting_empty_condition() {
  echo "# Extra" | add_doc skills/kaizen-alpha/EXTRA.md
  printf '\n| 分冊 | 読む条件 |\n|---|---|\n| [EXTRA.md](EXTRA.md) | |\n' | add_doc skills/kaizen-alpha/SKILL.md
}

mut_supporting_read_by_agent() {
  echo "# Criteria" | add_doc skills/kaizen-alpha/CRITERIA.md
  echo 'Read `.claude/skills/kaizen-alpha/CRITERIA.md` first.' | add_doc agents/kaizen-agent.md
}

# in_fence <path under .claude/> <command> — append the command inside a code fence
in_fence() { printf '\n```bash\n%s\n```\n' "$2" | add_doc "$1"; }

mut_search_fence() { in_fence commands/kaizen-cmd.md "grep -rn '<word>' knowledge/"; }
mut_search_long_option() { in_fence agents/kaizen-agent.md 'grep -l --recursive "$W" "$KN"'; }
mut_search_option_last() { in_fence agents/kaizen-agent.md 'grep -F "$W" -R "$(readlink -f knowledge)"'; }
mut_search_rg() { in_fence skills/kaizen-alpha/GUIDE.md 'rg -l "$W" "$KN"'; }
mut_search_find() {
  in_fence skills/kaizen-alpha/GUIDE.md 'find "$KN" -name "*.md" \
  -exec grep -l "$W" {} +'
}
mut_search_git_grep() { in_fence commands/kaizen-cmd.md 'git -C knowledge grep -n "$W"'; }
mut_search_span() { echo 'Look for the word with `grep -rln <word> "$(readlink -f knowledge)"`.' | add_doc commands/kaizen-cmd.md; }

# in_template <path under templates/> <command> — the same, in a template
in_template() {
  mkdir -p "$(dirname "$FX/templates/$1")"
  printf '# T\n\n```bash\n%s\n```\n' "$2" > "$FX/templates/$1"
}
mut_search_template() { in_template en/knowledge/meta/GUIDE.md 'grep -r "FILENAME.md" knowledge/'; }
mut_search_claude_template() { in_template ja/CLAUDE.md.template 'grep -r "FILENAME.md" knowledge/'; }
mut_search_template_allowed() {
  in_template en/knowledge/meta/GUIDE.md 'bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-tool.sh" --also docs "FILENAME.md"'
}

mut_search_allowed() {
  add_doc commands/kaizen-cmd.md <<'EOF'

Never use `grep -r`: a zero of `grep -r knowledge/` or `grep -r ... knowledge/` proves nothing.
In the project itself: `grep -rn '<old name>' .`

```bash
# grep -rn word knowledge/
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-tool.sh" --recursive knowledge
git diff --cached | grep -iE '^\+.*token' | sort -r
find knowledge/ -name '*.md' | sort
git -C knowledge log -p | grep '^+' | grep -oiE 'token'
git grep -n -F -e '<old>'
```
EOF
}

mut_label_fence() { in_fence commands/kaizen-cmd.md "grep -n '昇格候補' docs/LEARNINGS.md"; }
mut_label_awk() { in_fence agents/kaizen-agent.md "awk '/Promotion candidate/' docs/LEARNINGS.md"; }
mut_label_span() { echo '- `grep -c "棚卸し" docs/LEARNINGS.md` gives the number.' | add_doc skills/kaizen-alpha/GUIDE.md; }

mut_label_allowed() {
  add_doc commands/kaizen-cmd.md <<'EOF'

Write `- **昇格候補**: <reason>`; do not look for the label with `grep`.

```markdown
- **棚卸し**: 2026-01-01 — 昇格候補 2
```
EOF
}

mut_reader_py() { echo "HEAD = re.compile(r'^(#{1,6})\s+(.+)')" > "$FX/bin/kaizen-new.py"; }
mut_reader_py_fence() { echo "    if line.lstrip().startswith('\`\`\`'):" > "$FX/bin/kaizen-new.py"; }
mut_reader_py_startswith() { echo "    if line.startswith('#'):" > "$FX/bin/kaizen-new.py"; }
mut_reader_sh_grep() { echo "n=\$(grep -c '^### ' \"\$f\")" >> "$FX/bin/kaizen-tool.sh"; }
mut_reader_sh_awk() { echo "awk '/^[ \t]*(\`\`\`|~~~)/ { f = !f } !f && /^#+ / { n++ }' x" >> "$FX/bin/kaizen-tool.sh"; }

mut_reader_sh_escaped() { printf '%s\n' 'if [[ "$line" =~ ^[[:space:]]*\`\`\` ]]; then f=$((1 - f)); fi' >> "$FX/bin/kaizen-tool.sh"; }

mut_reader_allowed() {
  # The listed reader; a comment, a filter for comment lines, a printed heading,
  # the marks taken off a heading that was found, an anchor in a link.
  echo "HEADING = re.compile(r'^(#{1,6})\s+(.+?)\s*\$')" > "$FX/bin/kaizen-check-refs.py"
  echo "if href.startswith(('#', '/')): pass" > "$FX/bin/kaizen-new.py"
  cat >> "$FX/bin/kaizen-tool.sh" <<'EOF'
# grep -c '^### ' would be a second count
grep -v '^[[:space:]]*#' "$f"
echo "### Results"
awk '
  sub(/^#+[ \t]+/, "", t)
' "$f"
EOF
}

# expect_lines <rule> <line>... — exactly these lines of bin/kaizen-tool.sh are reported
expect_lines() {
  local rule="$1" got; shift
  run_lint
  got="$(sed -n "s|^ERROR \\[$rule\\] bin/kaizen-tool.sh:\\([0-9]*\\):.*|\\1|p" <<<"$LINT_OUTPUT" | tr '\n' ' ')"
  [ "$got" = "$* " ] && return 0
  echo "  FAIL: [$rule] should be reported on the lines '$* ', got '$got'"
  echo "$LINT_OUTPUT" | sed 's/^/    | /'
  return 1
}

# The tests source helper.sh (set -euo pipefail), so the same shape in a test is
# a test that fails now and then. The rule has one reader: the scripts under
# tests/ are copied into the fixture's bin/ and linted there. This file is left
# out — its fixtures above contain the shape on purpose.
test_tests_have_no_pipe_grep_q() {
  local test_name="tests/*.sh have no pipe into a reader that stops early"
  setup_lint_env "$test_name"
  local ok=0 f n=0
  for f in "$KAIZEN_CLI_DIR"/tests/*.sh; do
    [ "$(basename "$f")" = "test_static_lint.sh" ] && continue
    cp "$f" "$FX/bin/"
    n=$((n + 1))
  done
  if [ "$n" -lt 5 ]; then
    echo "  FAIL: only $n script(s) found under tests/ — the copy did not work"
    ok=1
  fi
  run_lint
  if grep -qF "ERROR [pipe-grep-q]" <<<"$LINT_OUTPUT"; then
    echo "  FAIL: a test script pipes into a reader that stops early"
    grep -F "ERROR [pipe-grep-q]" <<<"$LINT_OUTPUT" | sed 's/^/    | /'
    ok=1
  fi
  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Usage / cannot determine ---

test_lint_nothing_to_lint() {
  local test_name="exit 2 when there is nothing to lint"
  setup_lint_env "$test_name"
  local ok=0

  # Not a framework directory at all
  LINT_RC=0
  LINT_OUTPUT=$(bash "$LINT" "$TEST_HOME/nowhere" 2>&1) || LINT_RC=$?
  if [ "$LINT_RC" -ne 2 ]; then
    echo "  FAIL: missing directory should exit 2, got $LINT_RC"
    ok=1
  fi

  # A .claude/ with no skills, commands, or agents must not read as clean
  rm -r "$FX/.claude/skills" "$FX/.claude/commands" "$FX/.claude/agents"
  run_lint
  if [ "$LINT_RC" -ne 2 ]; then
    echo "  FAIL: empty .claude/ should exit 2, got $LINT_RC"
    ok=1
  fi
  assert_output_not_contains "$LINT_OUTPUT" "0 violation(s)" \
    "an empty tree must not report a clean result" || ok=1

  # Extra arguments
  LINT_RC=0
  LINT_OUTPUT=$(bash "$LINT" "$FX" extra 2>&1) || LINT_RC=$?
  if [ "$LINT_RC" -ne 2 ]; then
    echo "  FAIL: extra arguments should exit 2, got $LINT_RC"
    ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run all tests ---

echo "=== lint_framework.sh tests ==="
echo ""

test_real_framework_clean
run_case "fixture: valid tree is clean" no_mutation expect_clean

run_case "fm-missing: SKILL.md without frontmatter" \
  mut_fm_missing expect_only fm-missing "skills/kaizen-alpha/SKILL.md"
run_case "fm-unclosed: agent frontmatter never closed" \
  mut_fm_unclosed expect_only fm-unclosed "agents/kaizen-agent.md"
run_case "fm-name-missing: no name key" \
  mut_name_missing expect_only fm-name-missing "agents/kaizen-agent.md"
run_case "fm-name-missing: empty name" \
  mut_name_empty expect_only fm-name-missing "agents/kaizen-agent.md"
run_case "fm-name-mismatch: skill name differs from directory" \
  mut_name_mismatch_skill expect_only fm-name-mismatch "skills/kaizen-alpha/SKILL.md"
run_case "fm-name-mismatch: agent name differs from file" \
  mut_name_mismatch_agent expect_only fm-name-mismatch "agents/kaizen-agent.md"
run_case "fm-description-missing: no description key" \
  mut_desc_missing expect_only fm-description-missing "agents/kaizen-agent.md"
run_case "fm-description-missing: block scalar with no content" \
  mut_desc_empty_block expect_only fm-description-missing "agents/kaizen-agent.md"
run_case "fm-description-multiline: plain scalar spans lines" \
  mut_desc_multiline_plain expect_only fm-description-multiline "skills/kaizen-alpha/SKILL.md"
run_case "fm-description-colon: plain scalar contains ': '" \
  mut_desc_colon expect_only fm-description-colon "agents/kaizen-agent.md"
run_case "fm-description-colon: quoted scalar with ': ' is allowed" \
  mut_desc_quoted_colon expect_clean
run_case "fm-unclosed: command frontmatter never closed" \
  mut_command_fm_unclosed expect_only fm-unclosed "commands/kaizen-cmd.md"
run_case "fm-description-colon: applies to a command that has frontmatter" \
  mut_command_fm_colon expect_only fm-description-colon "commands/kaizen-cmd.md"

run_case "positional-var: \$1 inside a code fence of a command" \
  mut_positional_command expect_only positional-var "commands/kaizen-cmd.md:"
run_case "positional-var: \$0 in SKILL.md prose" \
  mut_positional_skill expect_only positional-var "skills/kaizen-alpha/SKILL.md:"
run_case "positional-var: doubled backslash does not escape" \
  mut_positional_double_backslash expect_only positional-var "commands/kaizen-cmd.md:"
run_case "positional-var: \\\$1 escape, \$ARGUMENTS and \${VAR} are allowed" \
  mut_positional_escaped expect_clean

run_case "sweeping-commit: git add -A in a code fence" \
  mut_sweep_add_all expect_only sweeping-commit "commands/kaizen-cmd.md:"
run_case "sweeping-commit: git add . in a skill's supporting file" \
  mut_sweep_add_dot_supporting_file expect_only sweeping-commit "skills/kaizen-alpha/GUIDE.md:4"
run_case "sweeping-commit: git -C commit without paths, across a continued line" \
  mut_sweep_bare_commit expect_only sweeping-commit "commands/kaizen-cmd.md:"
run_case "sweeping-commit: a project commit without paths in a skill's supporting file" \
  mut_sweep_project_commit expect_only sweeping-commit "skills/kaizen-alpha/GUIDE.md:"
run_case "sweeping-commit: a commit that reads its message from stdin, without paths" \
  mut_sweep_project_commit_stdin expect_only sweeping-commit "commands/kaizen-cmd.md:"
run_case "sweeping-commit: the command after a here-document is read again" \
  mut_sweep_after_heredoc expect_only sweeping-commit "commands/kaizen-cmd.md:"
run_case "sweeping-commit: prose, comments and commits that name their paths are allowed" \
  mut_sweep_allowed expect_clean

run_case "prefix: skill without kaizen-" \
  mut_prefix_skill expect_only prefix "skills/my-skill"
run_case "prefix: command without kaizen-" \
  mut_prefix_command expect_only prefix "commands/deploy.md"
run_case "prefix: agent without kaizen-" \
  mut_prefix_agent expect_only prefix "agents/reviewer.md"
run_case "skill-no-skillmd: skill directory without SKILL.md" \
  mut_skill_no_skillmd expect_only skill-no-skillmd "skills/kaizen-empty"
run_case "max-lines: 801-line Markdown file" \
  mut_max_lines expect_only max-lines "skills/kaizen-alpha/LONG.md"
run_case "max-lines: exactly 800 lines of Markdown is allowed" \
  mut_exactly_max_lines expect_clean
run_case "max-lines: 801-line template counts as Markdown" \
  mut_max_lines_template expect_only max-lines "templates/LONG.md.template"
run_case "max-lines: 1501-line script" \
  mut_max_script_lines expect_only max-lines "bin/kaizen-long.sh"
run_case "max-lines: a script up to 1500 lines is allowed" \
  mut_exactly_max_script_lines expect_clean
run_case "bin-ref: referenced script does not exist" \
  mut_bin_ref_missing expect_only bin-ref "agents/kaizen-agent.md:"
run_case "bin-ref: sentence-final dot is not part of the name" \
  mut_bin_ref_sentence_end expect_clean

run_case "tool-call-markup: a tool call written out as markup" \
  mut_tool_call_markup expect_only tool-call-markup "commands/kaizen-cmd.md:6"
run_case "tool-call-markup: naming the tool in prose is allowed" \
  mut_tool_call_prose expect_clean

run_case "pipe-grep-q: a pipe into grep -q in a script" \
  mut_pipe_grep_q expect_only pipe-grep-q "bin/kaizen-tool.sh:2"
run_case "pipe-grep-q: options before -q, and command grep" \
  mut_pipe_grep_q_options_first expect_only pipe-grep-q "bin/kaizen-tool.sh:2"
run_case "pipe-grep-q: here-string, file argument, || and comments are allowed" \
  mut_pipe_grep_q_allowed expect_clean
run_case "pipe-grep-q: grep -m, sed with q, a pipe at the end of a line, a second pipe" \
  mut_pipe_early_grep_sed expect_lines pipe-grep-q 2 3 4 5 6 8 9 12
run_case "pipe-grep-q: awk with an exit outside END, also over several lines" \
  mut_pipe_early_awk expect_lines pipe-grep-q 2 3 7 8 9
run_case "pipe-grep-q: readers that read to the end, a file as the input, and head are allowed" \
  mut_pipe_early_allowed expect_clean
test_tests_have_no_pipe_grep_q

run_case "supporting-file: a file without a row" \
  mut_supporting_no_row expect_only supporting-file "skills/kaizen-alpha/EXTRA.md"
run_case "supporting-file: a file in a folder is not the one of the same name beside SKILL.md" \
  mut_supporting_in_folder expect_only supporting-file "skills/kaizen-alpha/more/REFERENCE.md"
run_case "supporting-file: prose, a table without conditions, and a longer name do not count" \
  mut_supporting_prose_only expect_only supporting-file "skills/kaizen-alpha/RULES.md"
run_case "supporting-file: a row with an empty condition does not count" \
  mut_supporting_empty_condition expect_only supporting-file "skills/kaizen-alpha/EXTRA.md"
run_case "supporting-file: a file that an agent definition names is allowed" \
  mut_supporting_read_by_agent expect_clean

run_case "hand-search: grep -rn in a code fence" \
  mut_search_fence expect_only hand-search "commands/kaizen-cmd.md:7"
run_case "hand-search: --recursive after another option, in an agent" \
  mut_search_long_option expect_only hand-search "agents/kaizen-agent.md:"
run_case "hand-search: the option after the word" \
  mut_search_option_last expect_only hand-search "agents/kaizen-agent.md:"
run_case "hand-search: rg, in a supporting file" \
  mut_search_rg expect_only hand-search "skills/kaizen-alpha/GUIDE.md:"
run_case "hand-search: find with grep, across a continued line" \
  mut_search_find expect_only hand-search "skills/kaizen-alpha/GUIDE.md:3"
run_case "hand-search: git grep in knowledge/" \
  mut_search_git_grep expect_only hand-search "commands/kaizen-cmd.md:"
run_case "hand-search: a recipe in a code span" \
  mut_search_span expect_only hand-search "commands/kaizen-cmd.md:"
run_case "hand-search: a template that is copied into a knowledge directory" \
  mut_search_template expect_only hand-search "templates/en/knowledge/meta/GUIDE.md:4"
run_case "hand-search: a *.md.template" \
  mut_search_claude_template expect_only hand-search "templates/ja/CLAUDE.md.template:4"
run_case "hand-search: a template that calls the script is allowed" \
  mut_search_template_allowed expect_clean
run_case "hand-search: naming the command, a search of the project, comments and other commands are allowed" \
  mut_search_allowed expect_clean

run_case "label-grep: a marker label in a code fence" \
  mut_label_fence expect_only label-grep "commands/kaizen-cmd.md:7"
run_case "label-grep: awk with the English label" \
  mut_label_awk expect_only label-grep "agents/kaizen-agent.md:"
run_case "label-grep: a recipe in a code span" \
  mut_label_span expect_only label-grep "skills/kaizen-alpha/GUIDE.md:"
run_case "label-grep: the format of a marker, and the label beside the word grep, are allowed" \
  mut_label_allowed expect_clean

run_case "heading-reader: a heading pattern in a Python script" \
  mut_reader_py expect_only heading-reader "bin/kaizen-new.py:1"
run_case "heading-reader: a code fence in a Python script" \
  mut_reader_py_fence expect_only heading-reader "bin/kaizen-new.py:1"
run_case "heading-reader: startswith('#')" \
  mut_reader_py_startswith expect_only heading-reader "bin/kaizen-new.py:1"
run_case "heading-reader: grep -c for headings in a shell script" \
  mut_reader_sh_grep expect_only heading-reader "bin/kaizen-tool.sh:2"
run_case "heading-reader: awk with fences and headings" \
  mut_reader_sh_awk expect_only heading-reader "bin/kaizen-tool.sh:2"
run_case "heading-reader: a code fence with escaped backticks" \
  mut_reader_sh_escaped expect_only heading-reader "bin/kaizen-tool.sh:2"
run_case "heading-reader: a listed reader, comments, printed headings and stripped marks are allowed" \
  mut_reader_allowed expect_clean

test_lint_nothing_to_lint

print_results
