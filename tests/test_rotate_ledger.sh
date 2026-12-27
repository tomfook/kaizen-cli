#!/bin/bash
# Tests for framework/bin/kaizen-rotate-ledger.py
# Usage: bash tests/test_rotate_ledger.sh
#
# Runs in isolated temp directories — does not affect the real environment.
# python3 is an optional dependency of the framework: without it the tests
# are skipped (the callers of the script give the manual steps instead).
#
# The fixtures are the distributed AUDIT_HISTORY templates with entries added
# the two ways a ledger is kept in practice (newest first, oldest first): the
# script must not assume either. What is pinned: nothing is written without
# --apply or under the trigger, the entries move byte for byte, the count adds
# up, the footer and the origin of "changes since the last audit" stay, and
# the new archive passes the commit gate and the mechanical check.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

ROTATE="$KAIZEN_CLI_DIR/framework/bin/kaizen-rotate-ledger.py"
KAIZEN_CHECK="$KAIZEN_CLI_DIR/framework/bin/kaizen-check-knowledge.sh"
KC="$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh"

# Keep the developer's git configuration (signing, hooks path, templates) out.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1

if ! command -v python3 >/dev/null 2>&1; then
  echo "=== kaizen-rotate-ledger.py tests ==="
  echo "(skipped: python3 not available)"
  print_results
  exit 0
fi

# --- Helpers ---

# run_rot <args...> — sets RO_OUT (stdout + stderr) and RO_RC
run_rot() {
  RO_RC=0
  RO_OUT=$(python3 "$ROTATE" "$@" 2>&1) || RO_RC=$?
}

assert_rc() {
  if [ "$RO_RC" -ne "$1" ]; then
    echo "  FAIL: exit code should be $1, got $RO_RC${2:+ ($2)}"
    echo "$RO_OUT" | sed 's/^/    | /'
    return 1
  fi
}

has() { assert_output_contains "$RO_OUT" "$1" "${2:-output should contain '$1'}"; }
hasnt() { assert_output_not_contains "$RO_OUT" "$1" "${2:-output should not contain '$1'}"; }

same_file() {
  if cmp -s "$2" "$3"; then return 0; fi
  echo "  FAIL: $1"
  diff "$3" "$2" | sed 's/^/    | /' | head -30
  return 1
}

tree_sum() {
  (cd "$1" && find . -type f -not -path './.git/*' | LC_ALL=C sort | while IFS= read -r f; do echo "$f"; cksum < "$f"; done) | cksum
}

# entry <date> <target> — one ledger entry on stdout, ending with a blank line
entry() {
  printf '### %s — %s\n\n- **scope**: 3 files / 120 lines\n- **outcome**: [Adopted] trimmed the example of %s\n\n' "$1" "$2" "$1"
}

# make_ledger <lang> <order> <file> <date target>... — the distributed
# template with the entries where its comment line stands. Entries are given
# oldest first; `newest` writes them in reverse.
make_ledger() {
  local lang="$1" order="$2" file="$3" tmp
  shift 3
  tmp="$(mktemp "$TEST_HOME/entries.XXXXXX")"
  : > "$tmp"
  while [ $# -ge 2 ]; do
    if [ "$order" = newest ]; then
      { entry "$1" "$2"; cat "$tmp"; } > "$tmp.new" && mv "$tmp.new" "$tmp"
    else
      entry "$1" "$2" >> "$tmp"
    fi
    shift 2
  done
  # The comment line of the template marks the place; the entries follow it.
  awk -v f="$tmp" '
    { print }
    /^<!-- / && !done { print ""; while ((getline line < f) > 0) print line; skip = 1; done = 1; next }
    ' "$KAIZEN_CLI_DIR/framework/templates/$lang/knowledge/meta/AUDIT_HISTORY.md" \
    | awk 'prev == "" && $0 == "" { next } { print; prev = $0 }' > "$file"
  rm -f "$tmp"
}

setup_ledger() {  # setup_ledger <test name> <lang> <order>
  setup_test_env "$1"
  K="$TEST_HOME/kn"
  mkdir -p "$K/meta"
  L="$K/meta/AUDIT_HISTORY.md"
  make_ledger "$2" "$3" "$L" \
    2026-01-10 "knowledge/" \
    2026-01-10 "projects/learnings/" \
    2026-02-20 "meta/" \
    2026-03-05 "knowledge/" \
    2026-03-05 "projects/learnings/" \
    2026-04-01 "meta/GETTING_STARTED.md"
}

# --- Test 1: under the trigger nothing is cut ---

test_plan_and_trigger() {
  local test_name="rotate-ledger: plan only without --to; under the trigger a cut is refused and nothing is written"
  setup_ledger "$test_name" en newest
  local ok=0 before
  before=$(tree_sum "$K")

  run_rot --file "$L"
  assert_rc 0 || ok=1
  [ "$(printf '%s\n' "$RO_OUT" | sed -n 2p)" = "status=plan" ] || { echo "  FAIL: second line should be status=plan"; ok=1; }
  has "6 entries, newest first)" || ok=1
  has "trigger=not met" || ok=1
  has ": rotation is not needed" || ok=1
  hasnt "suggest=" "no suggestion under the trigger" || ok=1
  has "### 2026-04-01 — meta/GETTING_STARTED.md" "the plan lists the entries" || ok=1

  run_rot --file "$L" --to 2026-02-20
  assert_rc 1 || ok=1
  has "status=refused" || ok=1
  has "refused=the ledger is not over the trigger" || ok=1
  has "written: nothing" || ok=1
  run_rot --file "$L" --to 2026-02-20 --apply
  assert_rc 1 "--apply does not get past the trigger either" || ok=1

  # Over the trigger: the plan suggests a cut that keeps the last audit.
  run_rot --file "$L" --trigger-bytes 2000
  assert_rc 0 || ok=1
  has "trigger=met" || ok=1
  has "suggest=--to 2026-02-20 (cuts 3 entries" "half the trigger cannot be reached; the suggestion stops where the last audit would leave" || ok=1

  [ "$(tree_sum "$K")" = "$before" ] || { echo "  FAIL: the tree changed"; ok=1; }
  [ ! -e "$K/meta/archive" ] || { echo "  FAIL: archive/ was created"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 2: newest first (ja template) — the old side is the bottom ---

test_rotate_newest_first() {
  local test_name="rotate-ledger: newest-first ledger (ja) — dry run writes nothing; --apply moves the bottom entries verbatim"
  setup_ledger "$test_name" ja newest
  local ok=0 before A="$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-02-20.md"
  cp "$L" "$TEST_HOME/orig.md"
  before=$(tree_sum "$K")

  run_rot --file "$L" --to 2026-02-20 --trigger-bytes 0 --date 2026-12-14
  assert_rc 0 || ok=1
  has "status=dry-run" || ok=1
  has "cut: 2026-01-10..2026-02-20 (3 entries," || ok=1
  has "from the bottom of the list)" || ok=1
  has "verify=round trip ok (plan); entries 6 = 3 kept + 3 archived" || ok=1
  has "origin=2026-03-05 (the last audit stays in the active file)" || ok=1
  has "### 2026-02-20 — meta/  [cut]" || ok=1
  [ "$(tree_sum "$K")" = "$before" ] || { echo "  FAIL: a dry run changed the tree"; ok=1; }

  run_rot --file "$L" --to 2026-02-20 --trigger-bytes 0 --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "status=applied" || ok=1
  has "verify=round trip ok (files read back); entries 6 = 3 kept + 3 archived" || ok=1
  has 'list: - [archive/AUDIT_HISTORY_2026-01-10-2026-02-20.md](./archive/AUDIT_HISTORY_2026-01-10-2026-02-20.md) — 2026-01-10〜2026-02-20（3 エントリ） ("## アーカイブ" created)' || ok=1

  # The archive: its header, then the three bottom entries as they stood.
  local first_cut last_line
  first_cut=$(grep -n '^### 2026-02-20' "$TEST_HOME/orig.md" | cut -d: -f1)
  last_line=$(grep -n '^---$' "$TEST_HOME/orig.md" | tail -1 | cut -d: -f1)
  {
    printf '# AUDIT_HISTORY — knowledge/ 精査ログ（archive: 2026-01-10〜2026-02-20）\n\n'
    printf '[AUDIT_HISTORY.md](../AUDIT_HISTORY.md) から 2026-12-14 に切り出したエントリ（逐語・3 エントリ）。このファイルは凍結している: 追記も訂正もしない。訂正は、アクティブ側の新しいエントリとして書く。運用ルールとタグの意味は、アクティブ側の冒頭にある。\n\n---\n\n## ログ\n\n'
    sed -n "${first_cut},$((last_line - 1))p" "$TEST_HOME/orig.md"
  } > "$TEST_HOME/want_archive.md"
  same_file "the archive is its header plus the cut lines" "$A" "$TEST_HOME/want_archive.md" || ok=1

  # The active file: the original without those lines, plus the list above the log.
  local log_line
  log_line=$(grep -n '^## ログ$' "$TEST_HOME/orig.md" | cut -d: -f1)
  {
    sed -n "1,$((log_line - 1))p" "$TEST_HOME/orig.md"
    printf '## アーカイブ\n\n- [archive/AUDIT_HISTORY_2026-01-10-2026-02-20.md](./archive/AUDIT_HISTORY_2026-01-10-2026-02-20.md) — 2026-01-10〜2026-02-20（3 エントリ）\n\n---\n\n'
    sed -n "${log_line},$((first_cut - 1))p" "$TEST_HOME/orig.md"
    sed -n "${last_line},\$p" "$TEST_HOME/orig.md"
  } > "$TEST_HOME/want_active.md"
  same_file "the active file keeps everything else" "$L" "$TEST_HOME/want_active.md" || ok=1
  [ "$(tail -1 "$L")" = "**最終更新**: YYYY-MM-DD" ] || { echo "  FAIL: the footer line is no longer last"; ok=1; }

  # An independent count: entry headings, by grep.
  local n0 n1 n2
  n0=$(grep -c '^### 2026-' "$TEST_HOME/orig.md"); n1=$(grep -c '^### 2026-' "$L"); n2=$(grep -c '^### 2026-' "$A")
  [ "$n0" -eq $((n1 + n2)) ] && [ "$n2" -eq 3 ] || { echo "  FAIL: headings $n0 != $n1 + $n2"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 3: oldest first (en template) — the old side is the top; second rotation ---

test_rotate_oldest_first_twice() {
  local test_name="rotate-ledger: oldest-first ledger (en) — cuts from the top; a second rotation adds to the list"
  setup_ledger "$test_name" en oldest
  local ok=0
  cp "$L" "$TEST_HOME/orig.md"

  run_rot --file "$L" --to 2026-01-10 --trigger-bytes 0 --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "6 entries, oldest first)" || ok=1
  has "cut: 2026-01-10..2026-01-10 (2 entries," || ok=1
  has "from the top of the list)" || ok=1
  has '("## Archives" created)' || ok=1
  assert_file_contains "$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md" "# AUDIT_HISTORY — knowledge/ audit log (archive: 2026-01-10 to 2026-01-10)" || ok=1
  assert_file_contains "$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md" "on 2026-12-14, verbatim (2 entries). This file is frozen" || ok=1
  [ "$(grep -c '^### 2026-01-10' "$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md")" -eq 2 ] || { echo "  FAIL: entries of one date were separated"; ok=1; }
  [ "$(grep -c '^### 2026-01-10' "$L")" -eq 0 ] || { echo "  FAIL: an entry of the cut date stayed"; ok=1; }

  run_rot --file "$L" --to 2026-02-20 --trigger-bytes 0 --date 2026-12-15 --apply
  assert_rc 0 || ok=1
  has '("## Archives" added to)' || ok=1
  [ "$(grep -c '^## Archives$' "$L")" -eq 1 ] || { echo "  FAIL: the list section was created twice"; ok=1; }
  [ "$(grep -c '^- \[archive/' "$L")" -eq 2 ] || { echo "  FAIL: the list should hold two lines"; ok=1; }
  # the two lines stand together, in the order of the rotations
  local l1 l2
  l1=$(grep -n '^- \[archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md\]' "$L" | cut -d: -f1)
  l2=$(grep -n '^- \[archive/AUDIT_HISTORY_2026-02-20-2026-02-20.md\]' "$L" | cut -d: -f1)
  [ -n "$l1" ] && [ -n "$l2" ] && [ "$l2" -eq $((l1 + 1)) ] || { echo "  FAIL: list lines at '$l1' and '$l2'"; ok=1; }

  # Everything is still there: the three files together hold every entry line once.
  local n
  n=$(cat "$L" "$K"/meta/archive/*.md | grep -c '^### 2026-')
  [ "$n" -eq 6 ] || { echo "  FAIL: $n entry headings after two rotations, want 6"; ok=1; }

  # An entry that is already in an archive is not archived again.
  cp "$TEST_HOME/orig.md" "$L"
  run_rot --file "$L" --to 2026-02-20 --trigger-bytes 0 --apply
  assert_rc 1 || ok=1
  has "already holds an entry that would be cut: ### 2026-01-10" || ok=1
  same_file "a refused run leaves the ledger alone" "$L" "$TEST_HOME/orig.md" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 4: what is refused (exit 1), and that nothing is written ---

test_refusals() {
  local test_name="rotate-ledger: mixed order, nothing kept, nothing cut, a lost origin, a foreign heading, an existing archive — refused, nothing written"
  setup_ledger "$test_name" en newest
  local ok=0 before

  before=$(tree_sum "$K")
  run_rot --file "$L" --to 2026-04-01 --trigger-bytes 0 --apply
  assert_rc 1 || ok=1; has "refused=no entry would stay in the ledger" || ok=1
  run_rot --file "$L" --to 2025-12-31 --trigger-bytes 0 --apply
  assert_rc 1 || ok=1; has "refused=no entry dated 2025-12-31 or earlier (the oldest is 2026-01-10)" || ok=1
  # Keeping only the one-file audit of 2026-04-01 would move the origin
  # (2026-03-05, the last whole-tree audit) out of the active file.
  run_rot --file "$L" --to 2026-03-05 --trigger-bytes 0 --apply
  assert_rc 1 || ok=1
  has "refused=the entry of the last audit (2026-03-05) would leave the active file" || ok=1
  has "choose a --to before 2026-03-05" || ok=1
  [ "$(tree_sum "$K")" = "$before" ] || { echo "  FAIL: a refused run changed the tree"; ok=1; }

  # An archive file of that name is in the way.
  mkdir -p "$K/meta/archive"
  echo "# something else" > "$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-02-20.md"
  run_rot --file "$L" --to 2026-02-20 --trigger-bytes 0 --apply
  assert_rc 1 || ok=1; has "refused=the archive file already exists (nothing is overwritten)" || ok=1
  [ "$(cat "$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-02-20.md")" = "# something else" ] || { echo "  FAIL: the existing archive was overwritten"; ok=1; }
  rm -rf "$K/meta/archive"

  # Dates out of order: an old entry between newer ones.
  make_ledger en oldest "$L" 2026-03-05 "knowledge/" 2026-01-10 "meta/" 2026-04-10 "knowledge/" 2026-02-01 "meta/" 2026-05-01 "knowledge/"
  run_rot --file "$L" --to 2026-02-01 --trigger-bytes 0 --apply
  assert_rc 1 || ok=1
  has "are not one run at the top or the bottom of the ledger (dates are out of order)" || ok=1
  [ ! -e "$K/meta/archive" ] || { echo "  FAIL: archive/ was created by a refused run"; ok=1; }

  # A `### ` heading among the entries that is not an entry.
  make_ledger en oldest "$L" 2026-01-10 "knowledge/" 2026-03-05 "knowledge/"
  printf '### Notes to self\n\ntext\n' >> "$L"
  run_rot --file "$L" --to 2026-01-10 --trigger-bytes 0
  assert_rc 1 || ok=1; has 'refused=a `### ` heading that is not a dated entry stands among the entries: ### Notes to self' || ok=1

  # No entry at all: the template as distributed.
  cp "$KAIZEN_CLI_DIR/framework/templates/ja/knowledge/meta/AUDIT_HISTORY.md" "$L"
  run_rot --file "$L"
  assert_rc 1 || ok=1; has 'refused=no `### YYYY-MM-DD` entry outside code fences' "the examples in the template are inside fences" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 5: bad arguments are exit 3 ---

test_bad_arguments() {
  local test_name="rotate-ledger: bad arguments are exit 3"
  setup_ledger "$test_name" en newest
  local ok=0 before
  before=$(tree_sum "$K")

  run_rot
  assert_rc 3 "--file is required" || ok=1
  run_rot --file "$K/meta/NOPE.md"
  assert_rc 3 || ok=1; has "error=--file does not exist" || ok=1
  run_rot --file "$L" --to 2026-02-30
  assert_rc 3 || ok=1; has "error=--to is not YYYY-MM-DD: 2026-02-30" || ok=1
  run_rot --file "$L" --apply
  assert_rc 3 || ok=1; has "error=--apply needs --to" || ok=1
  run_rot --file "$L" --to 2026-02-20 --trigger-bytes -1
  assert_rc 3 || ok=1
  run_rot --file "$L" --bogus
  assert_rc 3 || ok=1
  [ "$(tree_sum "$K")" = "$before" ] || { echo "  FAIL: the tree changed"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 6: the mechanical check agrees: same trigger, same origin, archive left out ---

test_agrees_with_mechanical_check() {
  local test_name="rotate-ledger: the trigger and the origin are those of kaizen-check-knowledge.sh; the archive is left out afterwards"
  setup_ledger "$test_name" en newest
  local ok=0 out before_origin after_origin

  # One constant in two scripts.
  local red trig
  red=$(sed -n 's/^RED_BYTES=\([0-9]*\).*/\1/p' "$KAIZEN_CHECK")
  trig=$(sed -n 's/^DEFAULT_TRIGGER = \([0-9]*\).*/\1/p' "$ROTATE")
  [ -n "$red" ] && [ "$red" = "$trig" ] || { echo "  FAIL: trigger $trig is not RED_BYTES $red"; ok=1; }

  # A ledger over the real trigger: one large old entry.
  { printf '### 2025-11-01 — knowledge/\n\n'; awk 'BEGIN { for (i = 0; i < 1300; i++) print "- a long line of an old entry that nobody reads any more, kept for the trend ............" }'; printf '\n'; } > "$TEST_HOME/big"
  awk -v f="$TEST_HOME/big" '/^---$/ { last = NR } { line[NR] = $0 } END { for (i = 1; i <= NR; i++) { if (i == last) { while ((getline l < f) > 0) print l } print line[i] } }' "$L" > "$L.new" && mv "$L.new" "$L"
  git -C "$K" -c init.defaultBranch=main init -q
  git -C "$K" add -A
  git -C "$K" commit -q -m init

  out=$(KAIZEN_KNOWLEDGE_DIR="$K" bash "$KAIZEN_CHECK" 2>&1) || true
  assert_output_contains "$out" "🔴 ledger >100KB" "the mechanical check asks for the rotation" || ok=1
  assert_output_contains "$out" "kaizen-rotate-ledger.py" "and names the script" || ok=1
  before_origin=$(grep -F -- '- **origin**:' <<<"$out" | head -1)
  assert_output_contains "$before_origin" "2026-03-05" "the origin is the last whole-tree audit" || ok=1

  run_rot --file "$L"
  assert_rc 0 || ok=1
  has "trigger=met" || ok=1
  has "suggest=--to 2025-11-01 (cuts 1 entry," || ok=1
  run_rot --file "$L" --to 2025-11-01 --apply
  assert_rc 0 || ok=1
  has "origin=2026-03-05" "the script names the same origin" || ok=1

  out=$(KAIZEN_KNOWLEDGE_DIR="$K" bash "$KAIZEN_CHECK" 2>&1) || true
  after_origin=$(grep -F -- '- **origin**:' <<<"$out" | head -1)
  [ "$before_origin" = "$after_origin" ] || { echo "  FAIL: the origin moved: '$before_origin' -> '$after_origin'"; ok=1; }
  assert_output_not_contains "$out" "🔴 ledger >100KB" "the ledger is under the line again" || ok=1
  assert_output_contains "$out" "- **archive**: 1 file(s) under \`meta/archive/\` left out" || ok=1
  assert_output_not_contains "$out" "| meta/archive/" "the archive has no inventory row" || ok=1
  assert_output_contains "$out" "==== result: scanned" || ok=1

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 7: the rotation can be committed — the gate does not judge frozen text ---

test_commit_after_rotation() {
  local test_name="rotate-ledger: the archive and the ledger pass kaizen-knowledge-commit.sh although an archived entry cites a heading that is gone"
  setup_test_env "$test_name"
  local ok=0 KN="$TEST_HOME/kn" P="$TEST_HOME/proj" out rc=0
  mkdir -p "$KN/default/meta" "$P"
  L="$KN/default/meta/AUDIT_HISTORY.md"
  make_ledger ja newest "$L" 2026-01-10 "knowledge/" 2026-03-05 "knowledge/" 2026-04-01 "knowledge/"
  # The oldest entry cites a section that was deleted long ago.
  python3 - "$L" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
s = s.replace('trimmed the example of 2026-01-10', 'trimmed `GONE.md § A Heading That Is Gone` and [x](./NOPE.md#nope)', 1)
open(p, 'w', encoding='utf-8').write(s)
PY
  printf '# Guide\n' > "$KN/default/meta/GUIDE.md"
  git -C "$KN" -c init.defaultBranch=main init -q
  git -C "$KN" add -A
  git -C "$KN" commit -q -m init
  ln -s "$KN/default" "$P/knowledge"

  run_rot --file "$P/knowledge/meta/AUDIT_HISTORY.md" --to 2026-01-10 --trigger-bytes 0 --apply
  assert_rc 0 "through the knowledge/ symlink of a project" || ok=1
  has "archive=$P/knowledge/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md" || ok=1
  [ -L "$P/knowledge" ] || { echo "  FAIL: the symlink was replaced"; ok=1; }
  assert_file_exists "$KN/default/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md" || ok=1

  out=$(cd "$P" && bash "$KC" -m "kaizen audit: rotate the audit ledger" -- \
    knowledge/meta/AUDIT_HISTORY.md knowledge/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md 2>&1) || rc=$?
  [ "$rc" -eq 0 ] || { echo "  FAIL: the commit should pass (rc=$rc)"; echo "$out" | sed 's/^/    | /'; ok=1; }
  assert_output_contains "$out" "status=committed" || ok=1
  assert_output_contains "$out" "gate=passed" "frozen text is not judged" || ok=1
  assert_output_contains "$out" "MISS 0" || ok=1
  assert_output_contains "$out" "committed: A	default/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md" || ok=1
  [ -z "$(git -C "$KN" status --short)" ] || { echo "  FAIL: something is left uncommitted"; git -C "$KN" status --short; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 8: CRLF and a ledger without a footer ---

test_bytes_kept() {
  local test_name="rotate-ledger: CRLF line ends and a ledger without a footer keep their bytes"
  setup_test_env "$test_name"
  local ok=0
  K="$TEST_HOME/kn"; mkdir -p "$K/meta"; L="$K/meta/AUDIT_HISTORY.md"

  printf '# Ledger\r\n\r\n## Log\r\n\r\n### 2026-01-10 — knowledge/\r\n\r\n- old\r\n\r\n### 2026-03-05 — knowledge/\r\n\r\n- new\r\n' > "$L"
  run_rot --file "$L" --to 2026-01-10 --trigger-bytes 0 --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  printf '# Ledger\r\n\r\n## Archives\r\n\r\n- [archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md](./archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md) — 2026-01-10 to 2026-01-10 (1 entry)\r\n\r\n## Log\r\n\r\n### 2026-03-05 — knowledge/\r\n\r\n- new\r\n' > "$TEST_HOME/want"
  same_file "the active file is CRLF throughout, without a rule that the ledger does not use" "$L" "$TEST_HOME/want" || ok=1
  [ "$(LC_ALL=C grep -c $'\r$' "$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md")" -eq "$(wc -l < "$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md" | tr -d ' ')" ] \
    || { echo "  FAIL: the archive mixes line ends"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Test 9: fences are read the way kaizen-check-refs.py reads them ---

test_nested_fences() {
  local test_name="rotate-ledger: quoted entries and headings inside a longer fence are text; the entries, the lists and the origin agree with the mechanical check"
  setup_test_env "$test_name"
  local ok=0 out n A
  K="$TEST_HOME/kn"; mkdir -p "$K/meta"; L="$K/meta/AUDIT_HISTORY.md"
  A="$K/meta/archive/AUDIT_HISTORY_2026-01-10-2026-01-10.md"

  # The header quotes, inside four backticks, a fence of three, an H1, a list
  # of archives, a log and an entry; the old entry and the new one quote entries too.
  cat > "$L" <<'EOF'
````markdown
```bash
true
```
# Quoted title
## Archives

- [archive/quoted.md](./archive/quoted.md)

### 2026-05-01 — quoted in the header
````

# Ledger

## Log

### 2026-01-10 — knowledge/

- ```text
  quoted
  ```

~~~~
~~~
### 2026-04-10 — quoted in the old entry
~~~~

### 2026-03-05 — knowledge/

````markdown
```
## Quoted section
### 2026-04-20 — quoted in the new entry
```
### 2026-04-21 — quoted in the new entry
````

- new
EOF
  cp "$L" "$TEST_HOME/orig.md"
  git -C "$K" -c init.defaultBranch=main init -q
  git -C "$K" add -A
  git -C "$K" commit -q -m init

  run_rot --file "$L"
  assert_rc 0 || ok=1
  has "2 entries, oldest first)" || ok=1
  hasnt "quoted in" "a quoted entry is not listed" || ok=1

  run_rot --file "$L" --to 2026-01-10 --trigger-bytes 0 --date 2026-12-14 --apply
  assert_rc 0 || ok=1
  has "entries 2 = 1 kept + 1 archived" || ok=1
  has "origin=2026-03-05" || ok=1
  has '("## Archives" created)' "a quoted list of archives is not the list" || ok=1
  assert_file_contains "$A" "# Ledger (archive: 2026-01-10 to 2026-01-10)" "the title is not the quoted one" || ok=1
  assert_file_contains "$A" "### 2026-04-10 — quoted in the old entry" "the quoted text moves with its entry" || ok=1
  out=$(KAIZEN_KNOWLEDGE_DIR="$K" bash "$KAIZEN_CHECK" 2>&1) || true
  assert_output_contains "$out" "- **origin**: 2026-03-05 (" "the mechanical check names the same origin" || ok=1

  # A quoted entry in an archive is not an archived entry; a real one is.
  cp "$TEST_HOME/orig.md" "$L"
  mkdir -p "$K/meta/archive"
  printf '# Other\n\n````\n```\n### 2026-01-10 — knowledge/\n```\n````\n' > "$K/meta/archive/other.md"
  rm -f "$A"
  run_rot --file "$L" --to 2026-01-10 --trigger-bytes 0
  assert_rc 0 "a quotation in another archive" || ok=1
  printf '\n### 2026-01-10 — knowledge/\n' >> "$K/meta/archive/other.md"
  run_rot --file "$L" --to 2026-01-10 --trigger-bytes 0
  assert_rc 1 || ok=1
  has "the archive other.md already holds an entry that would be cut" || ok=1

  # A fence that a shorter one does not close stays open: refused.
  printf '# Ledger\n\n## Log\n\n### 2026-01-10 — knowledge/\n\n````\n```\n' > "$L"
  run_rot --file "$L"
  assert_rc 1 || ok=1
  has "refused=a code fence is not closed" || ok=1

  # The reader is borrowed: without it nothing is guessed, and none is left behind.
  mkdir -p "$TEST_HOME/bin"
  cp "$ROTATE" "$TEST_HOME/bin/"
  cp "$TEST_HOME/orig.md" "$L"
  RO_RC=0; RO_OUT=$(python3 "$TEST_HOME/bin/kaizen-rotate-ledger.py" --file "$L" 2>&1) || RO_RC=$?
  assert_rc 3 || ok=1
  has "error=kaizen-check-refs.py not found next to this script" || ok=1
  cp "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" "$TEST_HOME/bin/"
  python3 "$TEST_HOME/bin/kaizen-rotate-ledger.py" --file "$L" >/dev/null 2>&1 || { echo "  FAIL: the copy with its reader should run"; ok=1; }
  n=$(find "$TEST_HOME/bin" -name '*.pyc' | wc -l | tr -d ' ')
  [ "$n" -eq 0 ] || { echo "  FAIL: $n bytecode file(s) left in bin/"; ok=1; }

  record_result "$test_name" "$ok"
  teardown_test_env
}

# --- Run all tests ---

echo "=== kaizen-rotate-ledger.py tests ==="
echo ""

test_plan_and_trigger
test_rotate_newest_first
test_rotate_oldest_first_twice
test_refusals
test_bad_arguments
test_agrees_with_mechanical_check
test_commit_after_rotation
test_bytes_kept
test_nested_fences

print_results
