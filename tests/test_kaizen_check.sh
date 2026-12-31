#!/bin/bash
# Tests for framework/bin/kaizen-check-knowledge.sh
# Usage: bash tests/test_kaizen_check.sh
#
# Covers: knowledge/projects/ is excluded from every scan (registry sync
# data, not knowledge content), while a projects/ in the path above the
# knowledge directory does not count — for the script and for the file list
# of the knowledge-auditor definition; size in bytes beside the line count; the
# ledger label; long lines; freshness from git log, with the footer line as
# the fallback outside git; the INDEX deviation; changes since the last audit;
# broken and outward links; --links-only; exit codes and arguments.
# Runs in isolated temp directories — does not affect the real environment.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

KAIZEN_CHECK="$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh"

# --- Helper: seed a fake knowledge dir with files inside and outside projects/ ---

create_test_knowledge() {
  local kn="$1"
  mkdir -p "$kn/meta" "$kn/projects/details" "$kn/projects/learnings"

  # A normal knowledge file with last-updated metadata. Pad with lines so it's
  # easy to spot in the inventory output.
  {
    echo "# Meta doc"
    echo ""
    for i in $(seq 1 50); do echo "filler line $i"; done
    echo ""
    echo "**Last updated**: 2026-05-14"
  } > "$kn/meta/SOME.md"

  # Registry copies that must NOT be audited as knowledge content.
  echo "# Registry detail copy of PROJECT_SUMMARY" > "$kn/projects/details/foo.md"
  echo "# Registry learnings copy of LEARNINGS" > "$kn/projects/learnings/bar.md"

  # A minimal INDEX.md with a plausible row + last-updated.
  {
    echo "# INDEX"
    echo ""
    echo "| File | Lines |"
    echo "|---|---|"
    echo "| SOME.md | ~50 |"
    echo ""
    echo "**Last updated**: 2026-05-14"
  } > "$kn/meta/INDEX.md"
}

# --- Test 1: projects/details/ files are excluded from output ---

test_projects_details_excluded() {
  local test_name="check-knowledge: projects/details/ files are excluded"
  setup_test_env "$test_name"
  local ok=0

  create_test_knowledge "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(run_check "$TEST_KNOWLEDGE_DIR") || ok=1

  assert_output_not_contains "$output" "projects/details/foo.md" \
    "projects/details/foo.md should not appear in inventory" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: projects/learnings/ files are excluded from output ---

test_projects_learnings_excluded() {
  local test_name="check-knowledge: projects/learnings/ files are excluded"
  setup_test_env "$test_name"
  local ok=0

  create_test_knowledge "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(run_check "$TEST_KNOWLEDGE_DIR") || ok=1

  assert_output_not_contains "$output" "projects/learnings/bar.md" \
    "projects/learnings/bar.md should not appear in inventory" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: meta/ files are still included (exclusion must not overshoot) ---

test_meta_files_included() {
  local test_name="check-knowledge: meta/ files are still included"
  setup_test_env "$test_name"
  local ok=0

  create_test_knowledge "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(run_check "$TEST_KNOWLEDGE_DIR") || ok=1

  assert_output_contains "$output" "meta/SOME.md" \
    "meta/SOME.md should appear in inventory (exclusion should not overshoot)" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: subdir=projects/ explicit target yields empty inventory ---

test_target_subdir_projects_yields_empty_inventory() {
  local test_name="check-knowledge: subdir=projects/ explicit target excludes everything"
  setup_test_env "$test_name"
  local ok=0

  create_test_knowledge "$TEST_KNOWLEDGE_DIR"
  local output
  output=$(run_check "$TEST_KNOWLEDGE_DIR" "projects") || ok=1

  # Neither registry file should appear even when projects/ is explicitly targeted —
  # the exclusion is intentional and unconditional (registry data is auto-managed).
  assert_output_not_contains "$output" "details/foo.md" \
    "details/foo.md should not appear when explicitly targeting projects/" || ok=1
  assert_output_not_contains "$output" "learnings/bar.md" \
    "learnings/bar.md should not appear when explicitly targeting projects/" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Helpers for the size / git / since-last-audit tests ---

# days_ago <n> — YYYY-MM-DD, n days before today (GNU date, then BSD date).
# The dates are relative to the day the test runs: the origin of "since the
# last audit" must lie before today, whatever the clock says.
days_ago() {
  date -d "-$1 days" +%Y-%m-%d 2>/dev/null || date -v-"$1"d +%Y-%m-%d
}

# pad_lines <lines> <width> — <lines> lines of <width> bytes plus newline, on stdout.
pad_lines() {
  awk -v n="$1" -v w="$2" 'BEGIN { s = ""; for (i = 0; i < w; i++) s = s "x"; for (i = 0; i < n; i++) print s }'
}

# pad_file <path> <lines> <width> — the same, written to a new file.
pad_file() {
  pad_lines "$2" "$3" > "$1"
}

# commit_at <repo> <YYYY-MM-DD> <subject> — commit what is staged, at noon of that day.
commit_at() {
  GIT_AUTHOR_DATE="$2T12:00:00" GIT_COMMITTER_DATE="$2T12:00:00" git -C "$1" commit -q -m "$3"
}

# run_check <knowledge_dir> [args...] — prints the output, returns the exit code.
# Without python3 the anchor check is skipped and every scan is "incomplete"
# (exit 2): that is what the script should do there, so it is not a failure
# of the test. Test 12 looks at the raw exit code.
run_check() {
  local kn="$1" rc=0; shift
  KAIZEN_KNOWLEDGE_DIR="$kn" bash "$KAIZEN_CHECK" "$@" 2>&1 || rc=$?
  if [ "$rc" -eq 2 ] && ! command -v python3 >/dev/null 2>&1; then rc=0; fi
  return "$rc"
}

run_check_raw() {
  local kn="$1"; shift
  KAIZEN_KNOWLEDGE_DIR="$kn" bash "$KAIZEN_CHECK" "$@" 2>&1
}

row_of() {  # row_of <output> <relpath> — the inventory row of one file
  grep -F -- "| $2 |" <<<"$1" || true
}

section_of() {  # section_of <output> <heading prefix> — one "### " section
  awk -v h="$2" 'index($0, "### ") == 1 { on = (index($0, h) == 1) } on' <<<"$1"
}

# --- Test 4b: projects/ counts below the knowledge directory only ---

# seed_below_projects <knowledge_dir> — a knowledge directory with registry
# copies at its top and inside a registry, a frozen file, and one live file
# that carries a broken link and a broken section reference.
seed_below_projects() {
  local kn="$1"
  create_test_knowledge "$kn"
  mkdir -p "$kn/team/meta/archive" "$kn/team/projects/details"
  printf '# Registry copy\n\n- [gone](./REG_GONE.md)\n' > "$kn/team/projects/details/p.md"
  printf '# Frozen\n' > "$kn/team/meta/archive/AUDIT_HISTORY_2025-01-01-2025-06-30.md"
  printf '# Team note\n\n- [gone](./LIVE_GONE.md)\n- `SOME.md § No Such Heading`\n' > "$kn/team/meta/NOTE.md"
}

test_projects_above_knowledge_dir() {
  local test_name="check-knowledge: a knowledge directory below a path called projects/ is scanned; projects/ inside it is still left out"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_HOME/projects/kn" out

  mkdir -p "$TEST_HOME/projects"
  seed_below_projects "$kn"
  out=$(run_check "$kn") || ok=1
  assert_output_contains "$out" "| meta/SOME.md |" "files are listed although the path above holds projects/" || ok=1
  assert_output_contains "$out" "| team/meta/NOTE.md |" "the file of a registry is listed" || ok=1
  assert_output_not_contains "$out" "projects/details/foo.md" "projects/ at the top is left out" || ok=1
  assert_output_not_contains "$out" "team/projects/details/p.md" "projects/ of a registry is left out" || ok=1
  assert_output_not_contains "$out" "REG_GONE.md" "the links of a registry copy are not judged" || ok=1
  assert_output_contains "$out" "- **archive**: 1 file(s)" "the archive count sees the frozen file" || ok=1
  assert_output_contains "$out" '`./LIVE_GONE.md` not found' "the link check sees the listed files" || ok=1
  if command -v python3 >/dev/null 2>&1; then
    assert_output_contains "$out" "No Such Heading" "the section references of a listed file are judged" || ok=1
  fi
  assert_output_contains "$out" "==== result: scanned" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4c: the file list of the auditor follows the same rule ---

# The auditor collects its files with a recipe written in its definition. The
# block is taken from the definition and run as it stands: what counts is what
# the line does, in a project whose knowledge link points below projects/.
test_auditor_recipe_below_projects() {
  local test_name="knowledge-auditor: the file list of the definition keeps its files when the knowledge directory sits below projects/"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_HOME/projects/kn" def recipe out
  def="$KAIZEN_CLI_DIR/framework/.claude/agents/kaizen-knowledge-auditor.md"

  recipe="$(awk '
    index($0, "### 2. ") == 1 { on = 1; next }
    on && /^```/ { if (infence) exit; infence = 1; next }
    on && infence { print }' "$def")"
  if [ -z "$recipe" ]; then
    echo "  FAIL: no code block under the heading '### 2. ' of the auditor definition"
    ok=1
  elif ! readlink -f "$TEST_HOME" >/dev/null 2>&1; then
    echo "  NOTE: readlink -f is not available here — the recipe of the auditor was not run"
  else
    mkdir -p "$TEST_HOME/projects" "$TEST_HOME/work"
    seed_below_projects "$kn"
    mkdir -p "$kn/meta/archive" "$kn/notes/archive"
    printf '# Frozen\n' > "$kn/meta/archive/AUDIT_HISTORY_2025-01-01-2025-06-30.md"
    printf '# Old notes\n' > "$kn/notes/archive/OLD.md"
    ln -s "$kn" "$TEST_HOME/work/knowledge"
    out="$(cd "$TEST_HOME/work" && bash -c "$recipe" 2>&1)" || ok=1
    assert_output_contains "$out" "/meta/SOME.md" "files are listed although the path above holds projects/" || ok=1
    assert_output_contains "$out" "/team/meta/NOTE.md" || ok=1
    assert_output_contains "$out" "/notes/archive/OLD.md" "another archive/ is listed" || ok=1
    assert_output_not_contains "$out" "/projects/details/foo.md" "projects/ at the top is left out" || ok=1
    assert_output_not_contains "$out" "/team/projects/details/p.md" "projects/ of a registry is left out" || ok=1
    assert_output_not_contains "$out" "/meta/archive/AUDIT_HISTORY" "meta/archive/ is left out, at the top and in a registry" || ok=1

    # The same for the other pattern: a knowledge directory below .../meta/archive/.
    mkdir -p "$TEST_HOME/meta/archive"
    mv "$kn" "$TEST_HOME/meta/archive/kn"
    rm "$TEST_HOME/work/knowledge"
    ln -s "$TEST_HOME/meta/archive/kn" "$TEST_HOME/work/knowledge"
    out="$(cd "$TEST_HOME/work" && bash -c "$recipe" 2>&1)" || ok=1
    assert_output_contains "$out" "/kn/meta/SOME.md" "files are listed although the path above holds meta/archive/" || ok=1
    assert_output_not_contains "$out" "/kn/meta/archive/" "its own meta/archive/ is still left out" || ok=1
    assert_output_not_contains "$out" "/projects/details/" || ok=1
  fi

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: size is shown in KB; the byte warning stands beside the line warning ---

test_size_bytes_and_lines() {
  local test_name="check-knowledge: KB is always shown, byte and line warnings side by side"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out row

  create_test_knowledge "$kn"
  pad_file "$kn/meta/DENSE60.md" 130 500    # 65,130B, 130 lines: bytes only
  pad_file "$kn/meta/DENSE100.md" 210 500   # 105,210B, 210 lines: bytes only
  pad_file "$kn/meta/LONG600.md" 601 5      # 3,606B, 601 lines: lines only
  pad_file "$kn/meta/BOTH.md" 801 130       # 104,931B, 801 lines: both
  out=$(run_check "$kn") || ok=1

  row=$(row_of "$out" "meta/SOME.md")
  assert_output_contains "$row" "KB |" "a small file shows its size in KB without a warning" || ok=1
  row=$(row_of "$out" "meta/DENSE60.md")
  assert_output_contains "$row" "63.6KB ⚠️ >60KB" "bytes over 60KB warn although the lines are few" || ok=1
  assert_output_not_contains "$row" "lines" "no line warning on a 130-line file" || ok=1
  row=$(row_of "$out" "meta/DENSE100.md")
  assert_output_contains "$row" "🔴 >100KB" "bytes over 100KB are red" || ok=1
  row=$(row_of "$out" "meta/LONG600.md")
  assert_output_contains "$row" "3.5KB ⚠️ >600 lines" "the line warning stays for a low-density file" || ok=1
  assert_output_not_contains "$row" "KB," "no byte warning on a 3.5KB file" || ok=1
  row=$(row_of "$out" "meta/BOTH.md")
  assert_output_contains "$row" "🔴 >800 lines, >100KB" "both reasons are printed" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5b: an INDEX.md is warned about earlier than other files ---

test_index_size() {
  local test_name="check-knowledge: an INDEX.md over 50KB warns, another file of that size does not"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out row

  create_test_knowledge "$kn"
  mkdir -p "$kn/at" "$kn/over" "$kn/red"
  pad_file "$kn/at/INDEX.md" 100 511        # 51,200B: at the mark, not over it
  pad_file "$kn/over/INDEX.md" 100 512      # 51,300B
  pad_file "$kn/over/NOTES.md" 100 512      # the same size under another name
  pad_file "$kn/over/MY_INDEX.md" 100 512   # not an INDEX.md
  pad_file "$kn/red/INDEX.md" 210 500       # 105,210B
  out=$(run_check "$kn") || ok=1

  row=$(row_of "$out" "at/INDEX.md")
  assert_output_contains "$row" "| 50.0KB |" "50KB exactly is not over the mark" || ok=1
  row=$(row_of "$out" "over/INDEX.md")
  assert_output_contains "$row" "⚠️ INDEX >50KB (move rows to the INDEX.md of the directory" "an INDEX.md over 50KB warns, with what to do" || ok=1
  row=$(row_of "$out" "over/NOTES.md")
  assert_output_contains "$row" "| 50.1KB |" "another file of the same size has no warning" || ok=1
  row=$(row_of "$out" "over/MY_INDEX.md")
  assert_output_contains "$row" "| 50.1KB |" "a name that only ends in INDEX.md is another file" || ok=1
  row=$(row_of "$out" "red/INDEX.md")
  assert_output_contains "$row" "🔴 >100KB" "the red limit is the same for an INDEX.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: the audit ledger gets its own label, never a split warning ---

test_ledger_label() {
  local test_name="check-knowledge: meta/AUDIT_HISTORY.md over 100KB is told to archive, not to split"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out row

  create_test_knowledge "$kn"
  pad_file "$kn/meta/AUDIT_HISTORY.md" 900 130   # 117,900B, 900 lines
  out=$(run_check "$kn") || ok=1

  row=$(row_of "$out" "meta/AUDIT_HISTORY.md")
  assert_output_contains "$row" "🔴 ledger >100KB" "the ledger label is printed" || ok=1
  assert_output_contains "$row" "archive" "the label names the remedy" || ok=1
  assert_output_not_contains "$row" ">800 lines" "no split warning on the ledger" || ok=1

  # The ledger of a registry below the directory given is a ledger too.
  mkdir -p "$kn/team/meta"
  pad_file "$kn/team/meta/AUDIT_HISTORY.md" 900 130
  out=$(run_check "$kn") || ok=1
  assert_output_contains "$(row_of "$out" "team/meta/AUDIT_HISTORY.md")" "🔴 ledger >100KB" "a registry's ledger gets the label" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6b: archive/ holds frozen files; they are counted, not judged ---

test_archive_left_out() {
  local test_name="check-knowledge: files under meta/archive/ are left out of every section and counted in the header; another archive/ is not"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out

  create_test_knowledge "$kn"
  # An INDEX row that is off by more than 50 lines: the INDEX files are taken
  # from the same list as the inventory, so this section must still see them.
  pad_file "$kn/meta/BIG.md" 100 10
  printf '| [BIG.md](./BIG.md) | big | ~10 |\n' >> "$kn/meta/INDEX.md"
  out=$(run_check "$kn") || ok=1
  assert_output_not_contains "$out" "**archive**" "no archive line when there is no archive file" || ok=1
  assert_output_contains "$out" '- meta/INDEX.md: `BIG.md` listed ~10 vs actual 100 (+90)' "the INDEX deviation is still found" || ok=1

  # A frozen file: large, with a broken link, a broken section reference and
  # an INDEX.md of its own. None of it is ours to fix.
  mkdir -p "$kn/meta/archive"
  pad_file "$kn/meta/archive/AUDIT_HISTORY_2025-01-01-2025-06-30.md" 900 130
  printf -- '- [gone](./GONE.md)\n- `SOME.md § No Such Heading`\n' >> "$kn/meta/archive/AUDIT_HISTORY_2025-01-01-2025-06-30.md"
  printf '# INDEX\n\n| [x](./GONE.md) | ~10 |\n' > "$kn/meta/archive/INDEX.md"
  out=$(run_check "$kn") || ok=1
  assert_output_contains "$out" "- **archive**: 2 file(s) under \`meta/archive/\` left out" "the header counts what was left out" || ok=1
  assert_output_not_contains "$out" "| meta/archive/" "an archive file has no inventory row" || ok=1
  assert_output_not_contains "$out" "GONE.md" "its links are not judged" || ok=1
  assert_output_not_contains "$out" "No Such Heading" "its section references are not judged" || ok=1
  assert_output_contains "$out" "==== result: scanned" || ok=1

  out=$(run_check "$kn" --links-only) || ok=1
  assert_output_contains "$out" "- **archive**: 2 file(s)" "links-only says it too" || ok=1
  assert_output_not_contains "$out" "GONE.md" || ok=1

  # Only the directory beside the ledger: a directory that is merely called
  # archive/ holds live files and is scanned as usual. A registry's own
  # meta/archive/ is left out as well.
  mkdir -p "$kn/notes/archive" "$kn/team/meta/archive"
  printf '# Old notes\n\n- [gone](./ALSO_GONE.md)\n' > "$kn/notes/archive/OLD.md"
  printf '# Frozen\n\n- [gone](./GONE_TOO.md)\n' > "$kn/team/meta/archive/AUDIT_HISTORY_2025-01-01-2025-06-30.md"
  out=$(run_check "$kn") || ok=1
  assert_output_contains "$out" "| notes/archive/OLD.md |" "another archive/ has its inventory row" || ok=1
  assert_output_contains "$out" "ALSO_GONE.md" "and its links are judged" || ok=1
  assert_output_contains "$out" "- **archive**: 3 file(s)" "the archive of a registry is counted" || ok=1
  assert_output_not_contains "$out" "GONE_TOO.md" || ok=1

  # A knowledge directory that itself sits below .../meta/archive/ is still
  # scanned: the path counts below the knowledge directory only.
  mkdir -p "$TEST_HOME/meta/archive"
  mv "$kn" "$TEST_HOME/meta/archive/kn"
  out=$(run_check "$TEST_HOME/meta/archive/kn") || ok=1
  assert_output_contains "$out" "| meta/SOME.md |" "files are still listed" || ok=1
  assert_output_contains "$out" "- **archive**: 3 file(s)" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test: the INDEX deviation reads links to other directories too ---

test_index_deviation_parent_links() {
  local test_name="check-knowledge: the INDEX deviation reads ./ and ../ links"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out sec
  mkdir -p "$kn/meta" "$kn/debugging"
  seq 1 100 > "$kn/debugging/FAR.md"
  seq 1 100 > "$kn/debugging/NEAR.md"
  seq 1 100 > "$kn/meta/HERE.md"
  {
    echo "# INDEX"
    echo ""
    echo "| [../debugging/FAR.md](../debugging/FAR.md) | off by more than 50 | ~49 |"
    echo "| [../debugging/NEAR.md](../debugging/NEAR.md) | off by exactly 50 | ~50 |"
    echo "| [../debugging/GONE.md](../debugging/GONE.md) | no such file | ~10 |"
    echo "| [HERE.md](./HERE.md) | same directory | ~10 |"
    echo "| [HERE.md](./HERE.md), [FAR.md](../debugging/FAR.md) | first link counts | ~200 |"
  } > "$kn/meta/INDEX.md"

  out=$(run_check "$kn") || ok=1
  sec=$(section_of "$out" "### INDEX.md line-count deviation")
  assert_output_contains "$sec" '- meta/INDEX.md: `../debugging/FAR.md` listed ~49 vs actual 100 (+51)' "a ../ row is judged" || ok=1
  assert_output_not_contains "$sec" 'NEAR.md' "a ../ row within 50 lines is not reported" || ok=1
  assert_output_contains "$sec" '- meta/INDEX.md: `../debugging/GONE.md` missing from link target' "a ../ row without its file is reported" || ok=1
  assert_output_contains "$sec" '- meta/INDEX.md: `HERE.md` listed ~10 vs actual 100 (+90)' "a ./ row reads as before" || ok=1
  assert_output_contains "$sec" '- meta/INDEX.md: `HERE.md` listed ~200 vs actual 100 (-100)' "the first link of a row counts" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: long lines are listed (information only) ---

test_long_lines() {
  local test_name="check-knowledge: a line over 3000 bytes is listed with its line number"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out sect

  create_test_knowledge "$kn"
  { echo "# Long"; pad_lines 1 3000; pad_lines 1 3001; } > "$kn/meta/LONGLINE.md"
  # Bytes, not characters: 1001 three-byte characters are one line of 3003 bytes.
  { echo "# 長い行"; printf 'あ%.0s' $(seq 1 1001); echo; printf 'あ%.0s' $(seq 1 999); echo; } > "$kn/meta/DENSE.md"
  out=$(run_check "$kn") || ok=1
  sect=$(section_of "$out" "### Long lines")

  assert_output_contains "$sect" '- `meta/LONGLINE.md`:3 (3001B)' "the 3001-byte line is listed" || ok=1
  assert_output_not_contains "$sect" 'LONGLINE.md`:2 ' "a line of exactly 3000 bytes is not listed" || ok=1
  assert_output_not_contains "$sect" "SOME.md" "short lines are not listed" || ok=1
  assert_output_contains "$sect" '- `meta/DENSE.md`:2 (3003B)' "a line is measured in bytes, not characters" || ok=1
  assert_output_not_contains "$sect" 'DENSE.md`:3 ' "999 three-byte characters stay under the limit" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: outside a git repository the footer line gives the date (en and ja) ---

test_freshness_footer_without_git() {
  local test_name="check-knowledge: without git, freshness comes from the footer line (en / ja)"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out

  create_test_knowledge "$kn"
  printf '# JA\n\n本文\n\n**最終更新**: 2026-05-20\n' > "$kn/meta/JA.md"
  printf '# No footer\n' > "$kn/meta/NOFOOT.md"
  out=$(run_check "$kn") || ok=1

  assert_output_contains "$out" "**freshness source**: footer line" "the header names the source" || ok=1
  assert_output_contains "$(row_of "$out" "meta/SOME.md")" "| 2026-05-14 |" "English footer is read" || ok=1
  assert_output_contains "$(row_of "$out" "meta/JA.md")" "| 2026-05-20 |" "Japanese footer is read" || ok=1
  assert_output_contains "$(section_of "$out" "### No last-updated date")" "- meta/NOFOOT.md (no last-updated line)" \
    "a file without the line is listed" || ok=1
  assert_output_contains "$(section_of "$out" "### Changes since the last audit")" "not run (not a git repository)" \
    "the changes section says it did not run" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: git repository — dates from git log, changes since the last audit ---
# The knowledge directory is a subdirectory of its repository (one repository,
# several registries), as in a real setup.

test_git_freshness_and_changes_since_audit() {
  local test_name="check-knowledge: with git, dates come from git log and changes since the last audit are listed"
  setup_test_env "$test_name"
  local ok=0 repo="$TEST_HOME/repo" kn out sect row
  local today d3 d5 d10 d20 d30 d40
  today=$(days_ago 0); d3=$(days_ago 3); d5=$(days_ago 5); d10=$(days_ago 10); d20=$(days_ago 20); d30=$(days_ago 30); d40=$(days_ago 40)
  kn="$repo/default"

  mkdir -p "$kn/meta" "$kn/projects/details" "$repo/other"
  git -C "$repo" init -q
  # The footer says 2020: with git, the footer must not be what is printed.
  printf '# Old\n\nbody\n\n**Last updated**: 2020-01-01\n' > "$kn/meta/OLD.md"
  printf '# Gone\n\nbody\n' > "$kn/meta/GONE.md"
  pad_file "$kn/meta/BIG.md" 130 500
  {
    echo "# AUDIT_HISTORY"
    echo ""
    echo '```markdown'
    echo "### $d3 — target"          # an example inside a fence is not an entry
    echo '```'
    echo ""
    echo "## Log"
    echo ""
    echo "### $today — meta/"        # today's entry is not the origin
    echo ""
    echo "### $d5 — projects/learnings/"   # the cross-project review is not an origin
    echo ""
    echo "### $d3 — meta/BIG.md"           # neither is the audit of one file
    echo ""
    echo "### $d20 — meta/"
    echo ""
    echo "### $d40 — meta/"
  } > "$kn/meta/AUDIT_HISTORY.md"
  echo "# sibling" > "$repo/other/X.md"
  git -C "$repo" add default other
  commit_at "$repo" "$d30" "first import"

  printf '# New\n' > "$kn/meta/NEW.md"
  git -C "$repo" mv default/meta/OLD.md default/meta/RENAMED.md
  git -C "$repo" rm -q default/meta/GONE.md
  pad_lines 10 500 >> "$kn/meta/BIG.md"
  echo "# sibling 2" > "$repo/other/SIB.md"
  echo "# registry copy" > "$kn/projects/details/p.md"
  git -C "$repo" add default other
  commit_at "$repo" "$d10" 'restructure \n meta'
  printf '# Untracked\n' > "$kn/meta/UNTRACKED.md"

  out=$(run_check "$kn") || ok=1

  assert_output_contains "$out" "**freshness source**: git log" "the header names the source" || ok=1
  row=$(row_of "$out" "meta/RENAMED.md")
  assert_output_contains "$row" "| $d10 | 10 | ✅ |" "the date is that of the last commit, not the footer" || ok=1
  assert_output_not_contains "$row" "2020-01-01" "the footer date is not printed" || ok=1
  sect=$(section_of "$out" "### No last-updated date")
  assert_output_contains "$sect" "- meta/UNTRACKED.md (no commit yet)" "an untracked file is listed" || ok=1
  assert_output_not_contains "$sect" "NEW.md" "a committed file without a footer is not listed" || ok=1

  sect=$(section_of "$out" "### Changes since the last audit")
  assert_output_contains "$sect" "- **origin**: $d20 (" "the origin is the latest entry before today, outside fences" || ok=1
  assert_output_contains "$sect" 'A `meta/NEW.md`' "an added file is listed" || ok=1
  assert_output_contains "$sect" 'R `meta/OLD.md` → `meta/RENAMED.md`' "a rename is listed with both names" || ok=1
  assert_output_contains "$sect" 'D `meta/GONE.md`' "a deleted file is listed" || ok=1
  assert_output_contains "$sect" 'restructure \n meta' "the commit subject is printed as written" || ok=1
  assert_output_not_contains "$sect" "SIB.md" "a sibling directory of the repository is not ours" || ok=1
  assert_output_not_contains "$sect" "projects/" "projects/ stays out" || ok=1
  assert_output_not_contains "$sect" "BIG.md" "a file added before the origin is not listed" || ok=1

  sect=$(section_of "$out" "### Growth of files over 60KB")
  assert_output_contains "$sect" "- meta/BIG.md: 65130B → 70140B (+5010B)" "growth is the byte difference from the origin" || ok=1

  # --since moves the origin of the structural changes only.
  out=$(run_check "$kn" --since "$d40") || ok=1
  sect=$(section_of "$out" "### Changes since the last audit")
  assert_output_contains "$sect" "- **origin**: $d40 (given by --since)" "--since is the origin" || ok=1
  assert_output_contains "$sect" 'A `meta/BIG.md`' "the first import is now inside the range" || ok=1
  sect=$(section_of "$out" "### Growth of files over 60KB")
  assert_output_contains "$sect" "- **origin**: $d20 (" "the growth origin does not follow --since" || ok=1

  # The directory given may hold several registries, each with its own
  # ledger (here: default/ has one, other/ has none).
  out=$(run_check "$repo") || ok=1
  sect=$(section_of "$out" "### Changes since the last audit")
  assert_output_contains "$sect" "in \`default/meta/AUDIT_HISTORY.md\`)" "the ledger of a registry is found" || ok=1
  assert_output_contains "$sect" 'A `default/meta/NEW.md`' "paths start at the directory given" || ok=1
  assert_output_not_contains "$sect" "SIB.md" "a registry without a ledger has no origin" || ok=1
  sect=$(section_of "$out" "### Growth of files over 60KB")
  assert_output_contains "$sect" "- default/meta/BIG.md: 65130B → 70140B (+5010B)" "growth inside a registry" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10: a ledger that holds only the template is "origin unknown", never "none" ---

test_origin_unknown_on_template_ledger() {
  local test_name="check-knowledge: the unfilled AUDIT_HISTORY template (en / ja) gives no origin"
  setup_test_env "$test_name"
  local ok=0 lang kn out sect

  for lang in en ja; do
    kn="$TEST_HOME/kn-$lang"
    mkdir -p "$kn/meta"
    git -C "$kn" init -q
    cp "$KAIZEN_CLI_DIR/framework/templates/$lang/knowledge/meta/AUDIT_HISTORY.md" "$kn/meta/AUDIT_HISTORY.md"
    git -C "$kn" add meta
    commit_at "$kn" "$(days_ago 3)" "init"
    out=$(run_check "$kn") || ok=1
    sect=$(section_of "$out" "### Changes since the last audit")
    assert_output_contains "$sect" "not run (origin unknown" "$lang: the fenced example is not an origin" || ok=1
    assert_output_not_contains "$sect" "none" "$lang: not run is not printed as none" || ok=1
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10b: the ledger's headings are read like everywhere else ---

test_origin_with_nested_fences() {
  local test_name="check-knowledge: a quoted entry inside a longer fence, a fence in a list item and CRLF do not move the origin"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_HOME/kn" bin="$TEST_HOME/bin" out rc sect title f d3 d5 d20 d40
  d3=$(days_ago 3); d5=$(days_ago 5); d20=$(days_ago 20); d40=$(days_ago 40)
  mkdir -p "$kn/meta" "$bin"

  # Four backticks quote an example that holds a fence of three: the inner
  # lines do not close the outer fence.
  cat > "$TEST_HOME/nested" <<EOF
# AUDIT_HISTORY

## Log

### $d40 — meta/

\`\`\`\`markdown
\`\`\`bash
true
### $d3 — quoted example
\`\`\`
### $d5 — quoted example
\`\`\`\`

### $d20 — meta/
EOF
  # A fence opened right after a list marker: its closing line opens nothing,
  # and the entry below it is an entry.
  cat > "$TEST_HOME/list" <<EOF
# AUDIT_HISTORY

## Log

### $d40 — meta/

- \`\`\`text
  quoted
  \`\`\`

### $d20 — meta/
EOF
  # CRLF: the audit of one file is recognized by the end of its heading.
  printf '# AUDIT_HISTORY\r\n\r\n## Log\r\n\r\n### %s — meta/BIG.md\r\n\r\n### %s — meta/\r\n' "$d3" "$d20" > "$TEST_HOME/crlf"

  git -C "$kn" init -q
  for f in nested list crlf; do
    cp "$TEST_HOME/$f" "$kn/meta/AUDIT_HISTORY.md"
    git -C "$kn" add meta
    commit_at "$kn" "$(days_ago 2)" "$f"
    out=$(run_check "$kn") || ok=1
    for title in "### Changes since the last audit" "### Growth of files over 60KB"; do
      sect=$(section_of "$out" "$title")
      assert_output_contains "$sect" "- **origin**: $d20 (" "$f: the origin is the latest real entry ($title)" || ok=1
    done
  done

  # The reader is missing: that is not "no entry".
  cp "$KAIZEN_CHECK" "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" "$KAIZEN_CLI_DIR/framework/bin/kaizen-git-state.sh" "$bin/"
  rc=0; out=$(KAIZEN_KNOWLEDGE_DIR="$kn" bash "$bin/$(basename "$KAIZEN_CHECK")" 2>&1) || rc=$?
  [ "$rc" -eq 2 ] || { echo "  FAIL: headings not read: exit $rc, expected 2"; ok=1; }
  for title in "### Changes since the last audit" "### Growth of files over 60KB"; do
    sect=$(section_of "$out" "$title")
    assert_output_contains "$sect" 'not run (the headings of `meta/AUDIT_HISTORY.md` could not be read)' "$title" || ok=1
  done
  assert_output_not_contains "$out" "origin unknown" "an unread ledger is not a ledger without entries" || ok=1
  sect=$(tail -n 1 <<<"$out")
  assert_output_contains "$sect" "changes since the last audit: headings of the ledger not read" || ok=1
  assert_output_contains "$sect" "growth since the last audit: headings of the ledger not read" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 10c: a ledger whose code fence is never closed has no origin that can be told ---

test_origin_with_unclosed_fence() {
  local test_name="check-knowledge: a code fence left open in the ledger gives no origin, and the run is incomplete"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_HOME/kn" out rc sect title d3 d20 d40
  d3=$(days_ago 3); d20=$(days_ago 20); d40=$(days_ago 40)
  mkdir -p "$kn/meta"
  # The entry of $d20 is below the open fence: taking $d40 for the last audit
  # would be a wrong origin, stated as a fact.
  cat > "$kn/meta/AUDIT_HISTORY.md" <<EOF
# AUDIT_HISTORY

## Log

### $d40 — meta/

\`\`\`text
quoted

### $d20 — meta/
EOF
  git -C "$kn" init -q
  git -C "$kn" add meta
  commit_at "$kn" "$(days_ago 2)" "ledger"

  rc=0; out=$(run_check "$kn") || rc=$?
  [ "$rc" -eq 2 ] || { echo "  FAIL: an open fence: exit $rc, expected 2"; ok=1; }
  for title in "### Changes since the last audit" "### Growth of files over 60KB"; do
    sect=$(section_of "$out" "$title")
    assert_output_contains "$sect" 'not run (a code fence opened at line 7 of `meta/AUDIT_HISTORY.md` is never closed' "$title" || ok=1
    assert_output_not_contains "$sect" "**origin**" "no origin is stated ($title)" || ok=1
  done
  sect=$(tail -n 1 <<<"$out")
  assert_output_contains "$sect" "changes since the last audit: headings of the ledger not read" || ok=1
  assert_output_contains "$sect" "growth since the last audit: headings of the ledger not read" || ok=1

  # --since gives the origin of the changes; only the growth needs the ledger.
  rc=0; out=$(run_check "$kn" --since "$d3") || rc=$?
  [ "$rc" -eq 2 ] || { echo "  FAIL: an open fence with --since: exit $rc, expected 2"; ok=1; }
  sect=$(section_of "$out" "### Changes since the last audit")
  assert_output_contains "$sect" "- **origin**: $d3 (given by --since)" || ok=1
  sect=$(section_of "$out" "### Growth of files over 60KB")
  assert_output_contains "$sect" "is never closed" || ok=1

  # Closed, the same ledger has its origin back.
  printf '%s\n' '```' >> "$kn/meta/AUDIT_HISTORY.md"
  printf '\n### %s — meta/\n' "$d20" >> "$kn/meta/AUDIT_HISTORY.md"
  rc=0; out=$(run_check "$kn") || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: a closed fence: exit $rc, expected 0"; ok=1; }
  assert_output_contains "$out" "- **origin**: $d20 (" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11: links — a missing target, a target outside knowledge/, --links-only ---

test_links_and_links_only() {
  local test_name="check-knowledge: broken and outward links are listed; --links-only runs the link sections alone"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out sect

  create_test_knowledge "$kn"
  mkdir -p "$kn/guides"
  {
    echo "# Links"
    echo ""
    echo "- [ok](../meta/SOME.md)"
    echo "- [missing](./MISSING.md)"
    echo "- [outward](../../elsewhere/NOTE.md)"
    echo '- `[in code](./CODE.md)`'
  } > "$kn/guides/LINKS.md"

  out=$(run_check "$kn") || ok=1
  sect=$(section_of "$out" "### Broken relative links")
  assert_output_contains "$sect" '- guides/LINKS.md: `./MISSING.md` not found' "a missing target is listed" || ok=1
  assert_output_not_contains "$sect" "SOME.md" "an existing target is not listed" || ok=1
  assert_output_not_contains "$sect" "CODE.md" "a link inside inline code is not read" || ok=1
  sect=$(section_of "$out" "### Relative links resolving outside knowledge/")
  assert_output_contains "$sect" '- guides/LINKS.md: `../../elsewhere/NOTE.md`' "an outward link is listed" || ok=1
  assert_output_not_contains "$sect" "MISSING.md" "an inward link is not listed here" || ok=1

  out=$(run_check "$kn" --links-only) || ok=1
  assert_output_contains "$out" "**mode**: links-only" "the header names the mode" || ok=1
  assert_output_contains "$out" '`./MISSING.md` not found' "--links-only still checks links" || ok=1
  assert_output_contains "$out" "### Broken anchors / section references" "--links-only still checks anchors" || ok=1
  assert_output_not_contains "$out" "### File inventory" "--links-only skips the inventory" || ok=1
  assert_output_not_contains "$out" "### INDEX.md line-count deviation" "--links-only skips the INDEX deviation" || ok=1
  assert_output_not_contains "$out" "### Long lines" "--links-only skips the long lines" || ok=1

  # Order of the arguments does not matter.
  out=$(run_check "$kn" guides --links-only) || ok=1
  assert_output_contains "$out" '`./MISSING.md` not found' "subdir before the option" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11b: links in a file with quoted examples ---

test_links_and_fences() {
  local test_name="check-knowledge: a link is read outside code fences only, whatever the fence looks like"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out sect n
  mkdir -p "$kn/guides"

  # One file per kind of fence: a fence read wrongly in one of them would be
  # evened out by the next one. A QUOTED link is in the example, a REAL one below.
  printf '%s\n' '# F' '````text' '```' '[x](./QUOTED1.md)' '````' '[x](./REAL1.md)' > "$kn/guides/nested.md"
  printf '%s\n' '# F' '~~~' '[x](./QUOTED2.md)' '~~~' '[x](./REAL2.md)' > "$kn/guides/tilde.md"
  printf '%s\n' '# F' '- ```' '  [x](./QUOTED3.md)' '  ```' '[x](./REAL3.md)' > "$kn/guides/list.md"
  printf '%s\r\n' '# F' '```' '[x](./QUOTED4.md)' '```' '[x](./REAL4.md)' > "$kn/guides/crlf.md"
  printf '%s\n' '# F' '```x``` [x](../../out/REAL5.md)' '[x](./REAL6.md)' > "$kn/guides/inline.md"

  out=$(run_check "$kn" --links-only) || ok=1
  sect=$(section_of "$out" "### Broken relative links")
  assert_output_not_contains "$out" "QUOTED" "an example inside a fence is not a link" || ok=1
  for n in 1 2 3 4 6; do
    assert_output_contains "$sect" "\`./REAL$n.md\` not found" "a link below the fence is read" || ok=1
  done
  sect=$(section_of "$out" "### Relative links resolving outside knowledge/")
  assert_output_contains "$sect" 'guides/inline.md: `../../out/REAL5.md`' "a line that opens with inline code is read" || ok=1
  assert_output_not_contains "$out" "not read" "every file was read to its end" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 11c: a fence that is never closed hides the links below it ---

test_links_below_unclosed_fence() {
  local test_name="check-knowledge: links below a code fence left open are 'not read', and the run is incomplete"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out rc sect title last
  mkdir -p "$kn/guides"
  printf '# Open\n\n```text\nquoted\n\n[x](./HIDDEN.md)\n' > "$kn/guides/open.md"

  # Nothing broken is found: that is not "none".
  rc=0; out=$(run_check_raw "$kn" --links-only) || rc=$?
  [ "$rc" -eq 2 ] || { echo "  FAIL: an open fence: exit $rc, expected 2"; ok=1; }
  for title in "### Broken relative links" "### Relative links resolving outside"; do
    sect=$(section_of "$out" "$title")
    assert_output_contains "$sect" '- not read: `guides/open.md` below line 3 (a code fence opened there is never closed' "$title" || ok=1
    if grep -qx "none" <<<"$sect"; then echo "  FAIL: '$title' says none"; ok=1; fi
  done
  last=$(tail -n 1 <<<"$out")
  assert_output_contains "$last" "==== result: incomplete" || ok=1
  assert_output_contains "$last" "links and references: 1 file(s) not read to the end" || ok=1

  # What is above the open fence, and the other files, are still read.
  # (The missing target is not the file's own name in capitals: on macOS that
  # is the same file.)
  printf '# Above\n[x](./GONE.md)\n~~~\n[x](./HIDDEN2.md)\n' > "$kn/guides/above.md"
  printf '# Other\n[x](./OTHER.md)\n' > "$kn/guides/zother.md"
  rc=0; out=$(run_check_raw "$kn" --links-only) || rc=$?
  [ "$rc" -eq 2 ] || { echo "  FAIL: two open fences: exit $rc, expected 2"; ok=1; }
  sect=$(section_of "$out" "### Broken relative links")
  assert_output_contains "$sect" '- guides/above.md: `./GONE.md` not found' || ok=1
  assert_output_contains "$sect" '- guides/zother.md: `./OTHER.md` not found' || ok=1
  assert_output_contains "$sect" '- not read: `guides/above.md` below line 3' || ok=1
  assert_output_contains "$(tail -n 1 <<<"$out")" "links and references: 2 file(s) not read to the end" || ok=1

  # Closed, the links below are read again and nothing is held back.
  printf '~~~\n' >> "$kn/guides/above.md"
  printf '```\n[x](./HIDDEN.md)\n' >> "$kn/guides/open.md"
  rc=0; out=$(run_check "$kn" --links-only) || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: closed fences: exit $rc, expected 0"; ok=1; }
  assert_output_contains "$out" '- guides/open.md: `./HIDDEN.md` not found' || ok=1
  assert_output_not_contains "$out" "not read" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 12: exit codes and arguments ---

test_exit_codes_and_arguments() {
  local test_name="check-knowledge: exit 0 = scanned, 1 = bad environment or arguments; the last line says which"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out rc

  create_test_knowledge "$kn"

  rc=0; out=$(run_check_raw "$kn") || rc=$?
  if command -v python3 >/dev/null 2>&1; then
    [ "$rc" -eq 0 ] || { echo "  FAIL: a complete scan should exit 0 (got $rc)"; ok=1; }
    assert_output_contains "$(tail -n 1 <<<"$out")" "==== result: scanned" "the last line says scanned" || ok=1
  else
    [ "$rc" -eq 2 ] || { echo "  FAIL: without python3 the scan is incomplete, exit 2 (got $rc)"; ok=1; }
    assert_output_contains "$(tail -n 1 <<<"$out")" "==== result: incomplete" "the last line says incomplete" || ok=1
  fi

  rc=0; out=$(run_check_raw "$kn" --no-such-option) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: an unknown option should exit 1 (got $rc)"; ok=1; }
  assert_output_not_contains "$out" "### File inventory" "an unknown option does not run the default mode" || ok=1

  rc=0; out=$(run_check_raw "$kn" meta guides) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: two directories should exit 1 (got $rc)"; ok=1; }

  rc=0; out=$(run_check_raw "$kn" no-such-dir) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: a missing directory should exit 1 (got $rc)"; ok=1; }

  rc=0; out=$(run_check_raw "$kn" --since) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: --since without a date should exit 1 (got $rc)"; ok=1; }
  rc=0; out=$(run_check_raw "$kn" --since 2026-02-31) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: --since with a date that does not exist should exit 1 (got $rc)"; ok=1; }
  rc=0; out=$(run_check_raw "$kn" --since "$(days_ago 0)") || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: --since today should exit 1 (got $rc)"; ok=1; }
  rc=0; out=$(run_check_raw "$kn" --since "$(days_ago 9)" meta) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: --since with a directory should exit 1 (got $rc)"; ok=1; }
  rc=0; out=$(run_check_raw "$kn" --since "$(days_ago 9)" --links-only) || rc=$?
  [ "$rc" -eq 1 ] || { echo "  FAIL: --since with --links-only should exit 1 (got $rc)"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 12b: a file list that is not complete is not an empty one ---

# says_none <output> <heading prefix> — true when that section answers "none"
says_none() { grep -qx "none" <<<"$(section_of "$1" "$2")"; }

test_unreadable_directory() {
  local test_name="check-knowledge: a directory that cannot be listed makes the run incomplete, and what lies in it is not called missing"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out rc mode sect title last
  create_test_knowledge "$kn"
  mkdir -p "$kn/locked/sub" "$kn/guides"
  printf '# Hidden\n\n- [x](./NOPE.md)\n' > "$kn/locked/hidden.md"
  printf '# Deep\n' > "$kn/locked/sub/deep.md"
  printf '# Ref\n\n- [a](../locked/hidden.md)\n- [b](../locked/sub/deep.md)\n- [c](./GONE.md)\n' > "$kn/guides/ref.md"
  printf '| [hidden](../locked/hidden.md) | x | ~900 |\n' >> "$kn/meta/INDEX.md"
  chmod 000 "$kn/locked"
  if [ -r "$kn/locked" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
  else
    for mode in "" --links-only; do
      rc=0; out=$(run_check_raw "$kn" $mode) || rc=$?
      [ "$rc" -eq 2 ] || { echo "  FAIL: unreadable directory $mode: exit $rc, expected 2"; ok=1; }
      last=$(tail -n 1 <<<"$out")
      assert_output_contains "$last" "==== result: incomplete" || ok=1
      assert_output_contains "$last" "file list: find exited 1" "the last line names the list" || ok=1
      assert_output_contains "$out" "- **not listed**: " "the header says that files are missing from the list" || ok=1
      assert_output_contains "$(grep '^  - ' <<<"$out")" "locked" "and names the directory" || ok=1
      assert_output_not_contains "$(grep '^  - ' <<<"$out")" "$kn" "below the knowledge directory, not as an absolute path" || ok=1
      sect=$(section_of "$out" "### Broken relative links")
      assert_output_contains "$sect" '- guides/ref.md: `./GONE.md` not found' "a link that can be judged is judged" || ok=1
      assert_output_contains "$sect" '- not judged: guides/ref.md: `../locked/hidden.md`' || ok=1
      assert_output_contains "$sect" '- not judged: guides/ref.md: `../locked/sub/deep.md`' "the nearest directory that exists decides" || ok=1
      assert_output_not_contains "$sect" 'hidden.md` not found' "a file that may be there is not reported as missing" || ok=1
      if says_none "$out" "### Relative links resolving outside"; then echo "  FAIL: $mode: the outward links say none"; ok=1; fi
    done
    out=$(run_check_raw "$kn") || true
    assert_output_contains "$out" "| meta/SOME.md |" "the files that were listed are still measured" || ok=1
    for title in "### Long lines" "### No last-updated date" "### INDEX.md line-count"; do
      if says_none "$out" "$title"; then echo "  FAIL: '$title' says none"; ok=1; fi
    done
    assert_output_contains "$(section_of "$out" "### INDEX.md line-count")" 'not judged: meta/INDEX.md: `../locked/hidden.md`' || ok=1
    assert_output_not_contains "$out" "missing from link target" || ok=1

    # The list of this subdirectory is complete; two of its links still lead into the closed one.
    rc=0; out=$(run_check_raw "$kn" guides) || rc=$?
    [ "$rc" -eq 2 ] || { echo "  FAIL: links into an unreadable directory: exit $rc, expected 2"; ok=1; }
    assert_output_not_contains "$out" "not listed" "the scanned directory was listed in full" || ok=1
    assert_output_contains "$(tail -n 1 <<<"$out")" "links: 2 target(s) could not be looked up" || ok=1

    # A knowledge directory that cannot be listed itself.
    chmod 755 "$kn/locked"; chmod 311 "$kn"
    rc=0; out=$(run_check_raw "$kn") || rc=$?
    chmod 755 "$kn"; chmod 000 "$kn/locked"
    [ "$rc" -eq 2 ] || { echo "  FAIL: unreadable knowledge directory: exit $rc, expected 2"; ok=1; }
    assert_output_contains "$(tail -n 1 <<<"$out")" "file list: find exited 1" || ok=1
    assert_output_not_contains "$out" "Traceback" || ok=1
  fi
  chmod 755 "$kn/locked"

  # Readable again: judged in full, and the link into it is fine.
  rc=0; out=$(run_check "$kn") || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: readable again: exit $rc, expected 0"; ok=1; }
  assert_output_not_contains "$out" "not listed" || ok=1
  assert_output_not_contains "$out" "not judged" || ok=1
  assert_output_contains "$out" '- locked/hidden.md: `./NOPE.md` not found' || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# What is never scanned cannot make the scan incomplete.
test_unreadable_left_out() {
  local test_name="check-knowledge: an unreadable projects/, .git or meta/archive/ does not make the run incomplete; the archive is 'not counted', not 0"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out rc d closed
  create_test_knowledge "$kn"
  mkdir -p "$kn/meta/archive" "$kn/team/projects/details" "$kn/team/meta/archive" "$kn/team/.git/refs"
  printf '# Frozen\n' > "$kn/meta/archive/OLD.md"
  printf '# Live\n' > "$kn/team/meta/LIVE.md"
  # A branch called fix.md is a file of git, not a knowledge file.
  printf 'abc\n' > "$kn/team/.git/refs/fix.md"
  rc=0; out=$(run_check "$kn") || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: everything readable: exit $rc, expected 0"; ok=1; }
  assert_output_not_contains "$out" "fix.md" ".git is not scanned" || ok=1

  closed="$kn/projects $kn/team/projects $kn/team/.git"
  for d in $closed; do chmod 000 "$d"; done
  if [ -r "$kn/projects" ]; then
    echo "  (skipped: cannot create an unreadable directory here, e.g. running as root)"
  else
    rc=0; out=$(run_check "$kn") || rc=$?
    [ "$rc" -eq 0 ] || { echo "  FAIL: unreadable projects/ and .git: exit $rc, expected 0"; ok=1; }
    assert_output_contains "$out" "| team/meta/LIVE.md |" || ok=1
    assert_output_contains "$out" "- **archive**: 1 file(s) under" || ok=1
    assert_output_contains "$out" "==== result: scanned" || ok=1

    chmod 000 "$kn/meta/archive"
    rc=0; out=$(run_check "$kn") || rc=$?
    chmod 755 "$kn/meta/archive"
    [ "$rc" -eq 0 ] || { echo "  FAIL: unreadable meta/archive/: exit $rc, expected 0"; ok=1; }
    assert_output_contains "$out" "- **archive**: not counted" "the number is not known, and not 0" || ok=1
    assert_output_not_contains "$out" "not listed" || ok=1
  fi
  for d in $closed; do chmod 755 "$d"; done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# BSD find puts "//" into every path when the starting point ends with a slash,
# and the patterns that leave meta/archive/ out do not match any more. GNU find
# does not, so the shim refuses such a starting point.
test_subdir_trailing_slash() {
  local test_name="check-knowledge: a subdirectory with a trailing slash is the same subdirectory"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" shim="$TEST_HOME/shim" plain arg out rc
  create_test_knowledge "$kn"
  mkdir -p "$kn/meta/archive" "$shim"
  printf '# Frozen\n\n[x](./NOPE.md)\n' > "$kn/meta/archive/OLD.md"
  cat > "$shim/find" <<EOF
#!/bin/bash
for a in "\$@"; do
  case "\$a" in -*|\\() ;; */) echo "find: the starting point ends with a slash: \$a" >&2; exit 1 ;; esac
done
exec "$(type -P find)" "\$@"
EOF
  chmod +x "$shim/find"
  rc=0; plain=$(run_check "$kn" meta) || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: meta: exit $rc, expected 0"; ok=1; }
  assert_output_contains "$plain" "| meta/SOME.md |" || ok=1
  for arg in meta meta/ meta//; do
    rc=0; out=$(PATH="$shim:$PATH" run_check "$kn" "$arg") || rc=$?
    [ "$rc" -eq 0 ] || { echo "  FAIL: $arg: exit $rc, expected 0"; ok=1; }
    if [ "$out" != "$plain" ]; then
      echo "  FAIL: '$arg' gives another output than 'meta'"
      diff <(echo "$plain") <(echo "$out") | sed 's/^/    | /' || true
      ok=1
    fi
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# A find that fails, whatever the reason: with a message or without one, after
# it printed a part of the list or before it printed anything.
test_find_fails() {
  local test_name="check-knowledge: a find that fails is not an empty knowledge directory"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" shim="$TEST_HOME/shim" out rc how mode title real
  create_test_knowledge "$kn"
  mkdir -p "$shim"
  real="$(type -P find)"
  for how in silent message partial; do
    case "$how" in
      silent)  printf '#!/bin/sh\nexit 1\n' > "$shim/find" ;;
      message) printf '#!/bin/sh\necho "find: cannot start" >&2\nexit 127\n' > "$shim/find" ;;
      partial) printf '#!/bin/sh\n"%s" "$@"\nexit 1\n' "$real" > "$shim/find" ;;
    esac
    chmod +x "$shim/find"
    for mode in "" --links-only; do
      rc=0; out=$(PATH="$shim:$PATH" run_check_raw "$kn" $mode) || rc=$?
      [ "$rc" -eq 2 ] || { echo "  FAIL: find ($how) $mode: exit $rc, expected 2"; ok=1; }
      assert_output_contains "$(tail -n 1 <<<"$out")" "file list: find exited" "$how $mode" || ok=1
      assert_output_contains "$out" "- **not listed**: " "$how $mode" || ok=1
      for title in "### Long lines" "### No last-updated date" "### INDEX.md line-count" \
                   "### Broken relative links" "### Relative links resolving outside"; do
        if says_none "$out" "$title"; then echo "  FAIL: find ($how) $mode: '$title' says none"; ok=1; fi
      done
      [ "$how" != message ] || assert_output_contains "$out" "  - find: cannot start" "the message is passed on" || ok=1
    done
  done
  assert_output_not_contains "$out" "| meta/SOME.md |" "links-only has no inventory" || ok=1
  out=$(PATH="$shim:$PATH" run_check_raw "$kn") || true
  assert_output_contains "$out" "| meta/SOME.md |" "a part of the list is still used" || ok=1

  # The growth list is made from the same files (in git, with an origin).
  printf '# AUDIT_HISTORY\n\n## Log\n\n### %s — meta/\n' "$(days_ago 9)" > "$kn/meta/AUDIT_HISTORY.md"
  git -C "$kn" init -q
  git -C "$kn" add meta
  commit_at "$kn" "$(days_ago 20)" "first import"
  out=$(run_check "$kn") || ok=1
  says_none "$out" "### Growth of files" || { echo "  FAIL: a complete list without growth should say none"; ok=1; }
  out=$(PATH="$shim:$PATH" run_check_raw "$kn") || true
  assert_output_contains "$(section_of "$out" "### Growth of files")" "not judged in full" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# find does not follow a link it is given as its starting point: the list came
# out empty, with exit 0.
test_knowledge_dir_is_a_link() {
  local test_name="check-knowledge: a knowledge directory, or a subdirectory, given as a symbolic link is scanned"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" out
  create_test_knowledge "$kn"
  mkdir -p "$TEST_HOME/elsewhere"
  printf '# Out\n' > "$TEST_HOME/elsewhere/OUT.md"
  ln -s "$kn" "$TEST_HOME/link"
  out=$(run_check "$TEST_HOME/link") || ok=1
  assert_output_contains "$out" "| meta/SOME.md |" || ok=1
  assert_output_not_contains "$out" "projects/details/foo.md" "projects/ is still left out" || ok=1
  out=$(run_check "$TEST_HOME/link" meta) || ok=1
  assert_output_contains "$out" "| meta/SOME.md |" || ok=1
  # Only the starting point: a link inside the tree is not followed.
  ln -s "$TEST_HOME/elsewhere" "$kn/meta/out"
  out=$(run_check "$TEST_HOME/link") || ok=1
  assert_output_not_contains "$out" "OUT.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 13: a section that was not judged is in the exit code ---

test_incomplete_exits_2() {
  local test_name="check-knowledge: exit 2 and 'incomplete' when a section could not be judged"
  setup_test_env "$test_name"
  local ok=0 kn="$TEST_KNOWLEDGE_DIR" bin="$TEST_HOME/bin" out rc want stub mode

  create_test_knowledge "$kn"
  mkdir -p "$bin"
  cp "$KAIZEN_CHECK" "$KAIZEN_CLI_DIR/framework/bin/kaizen-extract-section.sh" "$bin/"

  # A stand-in for the reference check: missing, files it could not read (2), broken (5).
  for stub in missing 2 5; do
    rm -f "$bin/kaizen-check-refs.py"
    [ "$stub" = missing ] || echo "raise SystemExit($stub)" > "$bin/kaizen-check-refs.py"
    case "$stub" in
      missing) want="kaizen-check-refs.py not found" ;;
      2)       want="unreadable files" ;;
      *)       want="kaizen-check-refs.py exited 5" ;;
    esac
    command -v python3 >/dev/null 2>&1 || want="python3 not found"
    for mode in "" --links-only; do
      rc=0; out=$(KAIZEN_KNOWLEDGE_DIR="$kn" bash "$bin/$(basename "$KAIZEN_CHECK")" $mode 2>&1) || rc=$?
      [ "$rc" -eq 2 ] || { echo "  FAIL: reference check '$stub' $mode: exit $rc, expected 2"; ok=1; }
      assert_output_contains "$(tail -n 1 <<<"$out")" "==== result: incomplete" "the last line says incomplete" || ok=1
      assert_output_contains "$(tail -n 1 <<<"$out")" "$want" "the last line names the section" || ok=1
    done
  done

  # The reader of the lines fails: no link of any file was looked at. The
  # reference check answers, so nothing else makes this run incomplete.
  echo "raise SystemExit(0)" > "$bin/kaizen-check-refs.py"
  echo "exit 3" > "$bin/kaizen-extract-section.sh"
  rc=0; out=$(KAIZEN_KNOWLEDGE_DIR="$kn" bash "$bin/$(basename "$KAIZEN_CHECK")" --links-only 2>&1) || rc=$?
  [ "$rc" -eq 2 ] || { echo "  FAIL: no reader of the lines: exit $rc, expected 2"; ok=1; }
  assert_output_contains "$out" '- not read: `meta/SOME.md` (kaizen-extract-section.sh exited 3)' || ok=1
  assert_output_contains "$(tail -n 1 <<<"$out")" "links and references: 2 file(s) not read to the end" || ok=1

  # git answers, except for one command: the section that needs it was not judged.
  printf '# AUDIT_HISTORY\n\n## Log\n\n### %s — meta/\n' "$(days_ago 9)" > "$kn/meta/AUDIT_HISTORY.md"
  git -C "$kn" init -q
  git -C "$kn" add meta
  commit_at "$kn" "$(days_ago 20)" "first import"
  mkdir -p "$TEST_HOME/shim"
  for stub in "log -M" "rev-list"; do
    cat > "$TEST_HOME/shim/git" <<EOF
#!/bin/bash
case " \$* " in *" $stub "*) exit 128 ;; esac
exec "$(command -v git)" "\$@"
EOF
    chmod +x "$TEST_HOME/shim/git"
    rc=0; out=$(PATH="$TEST_HOME/shim:$PATH" run_check_raw "$kn") || rc=$?
    [ "$rc" -eq 2 ] || { echo "  FAIL: git $stub fails: exit $rc, expected 2"; ok=1; }
    assert_output_contains "$(tail -n 1 <<<"$out")" "since the last audit: git ${stub%% *} failed" "the last line names the section" || ok=1
    assert_output_contains "$out" "not run (git ${stub%% *} failed: rc=128)" || ok=1
  done

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run all tests ---

echo "=== kaizen-check-knowledge.sh tests ==="
echo ""

test_projects_details_excluded
test_projects_learnings_excluded
test_meta_files_included
test_target_subdir_projects_yields_empty_inventory
test_projects_above_knowledge_dir
test_auditor_recipe_below_projects
test_size_bytes_and_lines
test_index_size
test_ledger_label
test_archive_left_out
test_index_deviation_parent_links
test_long_lines
test_freshness_footer_without_git
test_git_freshness_and_changes_since_audit
test_origin_unknown_on_template_ledger
test_origin_with_nested_fences
test_origin_with_unclosed_fence
test_links_and_links_only
test_links_and_fences
test_links_below_unclosed_fence
test_exit_codes_and_arguments
test_unreadable_directory
test_unreadable_left_out
test_find_fails
test_subdir_trailing_slash
test_knowledge_dir_is_a_link
test_incomplete_exits_2

print_results
