#!/bin/bash
# Tests for .claude/rules/: the rules of this repository that load only when a
# matching file is touched.
# Usage: bash tests/test_project_rules.sh
#
# Nothing fails at runtime when these files break: a pattern that matches
# nothing never loads its rules, a file without "paths:" loads in every session,
# and a file that CLAUDE.md does not name is not found before a shell edit
# (Claude Code loads the rules on Read, Write and Edit, and when a file is viewed
# with cat; not when "sed -i" changes it). That a rule loads on Read, through the
# links in .claude/ as well, and on cat, and not on "sed -i", was seen with an
# InstructionsLoaded hook (2026-12-28); no test starts Claude Code.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

ROOT="$KAIZEN_CLI_DIR"
RULES="$ROOT/.claude/rules"
EXTRACT="$ROOT/framework/bin/kaizen-extract-section.sh"

# patterns <file> — the entries of "paths:" in the frontmatter, one per line
patterns() {
  awk '/^---$/ { n++; next } n == 1 && /^  - "/ { sub(/^  - "/, ""); sub(/"$/, ""); print }' "$1"
}

# matches <pattern> — whether something in the repository matches it
matches() {
  (cd "$ROOT" && compgen -G "${1%/\*\*}" >/dev/null)
}

test_paths() {
  local test_name="project rules: each file has paths, and each path matches something in the repository"
  setup_test_env "$test_name"
  local ok=0 f p n files=0
  for f in "$RULES"/*.md; do
    [ -f "$f" ] || continue
    files=$((files + 1))
    [ "$(sed -n 1,2p "$f")" = "$(printf -- '---\npaths:')" ] || { echo "  FAIL: $(basename "$f") should start with a paths: frontmatter"; ok=1; }
    n=0
    while IFS= read -r p; do
      n=$((n + 1))
      case "$p" in
        # The links are not in the repository: what they lead to has to be there, and listed as well.
        .claude/*)
          matches "framework/$p" || { echo "  FAIL: $(basename "$f"): framework/$p matches nothing"; ok=1; }
          if ! patterns "$f" | grep -xF -e "framework/$p" -e 'framework/**' >/dev/null; then
            echo "  FAIL: $(basename "$f"): $p is listed without its framework/ path"
            ok=1
          fi ;;
        *) matches "$p" || { echo "  FAIL: $(basename "$f"): $p matches nothing"; ok=1; } ;;
      esac
    done < <(patterns "$f")
    [ "$n" -gt 0 ] || { echo "  FAIL: $(basename "$f") has no path"; ok=1; }
  done
  [ "$files" -gt 0 ] || { echo "  FAIL: no rule file found"; ok=1; }
  if matches "framework/bin/no-such-file.sh" || matches "framework/no-such-dir/**"; then
    echo "  FAIL: the check should see a path that matches nothing"
    ok=1
  fi
  teardown_test_env
  record_result "$test_name" "$ok"
}

test_named_in_claude_md() {
  local test_name="project rules: CLAUDE.md names each file, and says that a shell edit does not load it"
  setup_test_env "$test_name"
  local ok=0 f name
  for f in "$RULES"/*.md; do
    name="$(basename "$f")"
    assert_file_contains "$ROOT/CLAUDE.md" "| [$name](./.claude/rules/$name) | " || ok=1
  done
  while IFS= read -r name; do
    assert_file_exists "$RULES/$name" || ok=1
  done < <(sed -n 's/^| \[[^]]*\](\.\/\.claude\/rules\/\([^)]*\)) | .*/\1/p' "$ROOT/CLAUDE.md")
  assert_file_contains "$ROOT/CLAUDE.md" "**but not when a shell command or a script changes the file**" || ok=1
  teardown_test_env
  record_result "$test_name" "$ok"
}

test_references() {
  local test_name="project rules: the sections and the tests they refer to exist"
  setup_test_env "$test_name"
  local ok=0 ref file n=0
  while IFS= read -r ref; do
    n=$((n + 1))
    file="${ref%% § *}"
    case "$file" in .claude/*) file="framework/$file" ;; esac
    if ! bash "$EXTRACT" "$ROOT/$file" "${ref#* § }" >/dev/null 2>&1; then
      echo "  FAIL: '$ref' is referred to, and there is no such section"
      ok=1
    fi
  done < <(cat "$RULES"/*.md | tr '`' '\n' | grep -E '^[A-Za-z._/-]+/[A-Za-z_-]+\.md § ' | sort -u)
  [ "$n" -ge 5 ] || { echo "  FAIL: $n references found (want at least 5)"; ok=1; }
  while IFS= read -r file; do
    assert_file_exists "$ROOT/$file" || ok=1
  done < <(cat "$RULES"/*.md | tr '`' '\n' | grep -E '^(tests|framework/bin)/[a-z_-]+\.(sh|py)$' | sort -u)
  teardown_test_env
  record_result "$test_name" "$ok"
}

echo "=== project rules tests ==="
echo ""
test_paths
test_named_in_claude_md
test_references

print_results
