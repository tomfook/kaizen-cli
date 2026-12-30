#!/bin/bash
# Tests for the way /kaizen-update-docs records a decision: a numbered original
# in docs/decisions/, and one line in the summary (docs/PROJECT_SUMMARY.md).
# Usage: bash tests/test_decision_records.sh
#
# The section of CASES.md says what the search, the reference check and git do
# with these files, and rests its rules on it. Each such claim is reproduced
# here in a throwaway project, with the forms copied from the section itself: a
# form that is changed there and not read by the script any more fails here.

source "$(cd "$(dirname "$0")" && pwd)/helper.sh"

BIN="$KAIZEN_CLI_DIR/framework/bin"
SKILL_DIR="$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-update-docs"
CASES="$SKILL_DIR/CASES.md"
CASE_SECTION='決定の原本と要約'

HAVE_PYTHON=0
if command -v python3 >/dev/null 2>&1; then HAVE_PYTHON=1; fi

# --- Helpers ---

section() { bash "$BIN/kaizen-extract-section.sh" "$CASES" "$CASE_SECTION"; }

# fenced <n> — the body of the n-th ```markdown block of the section
fenced() {
  section | awk -v want="$1" '
    $0 == "```markdown" { n++; inside = 1; next }
    $0 == "```" { inside = 0; next }
    inside && n == want { print }'
}

# original <number> <title> [replaced line] — an original in the form of the section
original() {
  fenced 1 | sed "s/^# D12\\. .*/# D$1. $2/" \
    | awk -v line="${3:-}" '{ print } NR == 1 && line != "" { print ""; print line }'
}

# make_project — a project with one decision, in git; sets P
make_project() {
  P="$TEST_HOME/proj"
  mkdir -p "$P/docs/decisions"
  printf '# Summary\n\n## Design Decisions\n\n%s\n' "$(fenced 2 | sed 's/D12\./D1./')" > "$P/docs/PROJECT_SUMMARY.md"
  original 1 "台帳を作らない" > "$P/docs/decisions/D1.md"
  git -C "$P" init -q
  git -C "$P" add docs
  git -C "$P" commit -qm "one"
}

inventory() { bash "$BIN/kaizen-docs-inventory.sh" --project "$P" 2>&1 || true; }

# search <word> — as Step 2.5 of suggest-next and the section call it
search() { (cd "$P" && KAIZEN_CLI_DIR="$KAIZEN_CLI_DIR" bash "$BIN/kaizen-search-knowledge.sh" --also docs "$1" 2>&1) || true; }

has_in() { assert_output_contains "$1" "$2" "${3:-should contain '$2'}"; }
hasnt_in() { assert_output_not_contains "$1" "$2" "${3:-should not contain '$2'}"; }

# --- Test 1: the forms of the section are the ones the script reads ---
test_forms() {
  local test_name="decisions: the original stands without the summary, and the forms of the section are read by the script"
  setup_test_env "$test_name"
  local ok=0 form line out replaced_ja replaced_en
  form="$(fenced 1)"
  line="$(fenced 2)"

  # What was decided, why, where it applies, and what was dropped: all in the
  # original, so a line that is cut from the summary loses nothing.
  for out in '# D12. [決めたこと]' '- **日付**: ' '- **理由**: ' '- **範囲**: ' '- **比べた案**: [案 — やめた理由 / なし]'; do
    has_in "$form" "$out" || ok=1
  done
  has_in "$line" '- **D12. [決めたこと]** — 理由: [なぜ] / 範囲: [どこに、いつまで効くか]' || ok=1

  make_project
  out="$(inventory)"
  has_in "$out" "decisions=1 original(s), 1 in the summary; next D2 (the files and their git history)" || ok=1
  hasnt_in "$out" "decision_no_original:" || ok=1

  # Changing a decision, step by step: the old number leads to the new one, and
  # the script asks for the old line of the summary to go.
  replaced_ja="$(section | sed -n 's/^.*`\(> \*\*D15 で置き換え\*\*[^`]*\)`.*$/\1/p')"
  replaced_en="$(section | sed -n 's/^.*`\(> \*\*Replaced by D15\*\*[^`]*\)`.*$/\1/p')"
  for line in "$replaced_ja" "$replaced_en"; do
    if [ -z "$line" ]; then echo "  FAIL: the section should give the line that marks a replaced decision, in both languages"; ok=1; continue; fi
    original 1 "台帳を作らない" "$(sed 's/D15/D2/' <<<"$line")" > "$P/docs/decisions/D1.md"
    out="$(inventory)"
    has_in "$out" "decision_no_original: D2 docs/decisions/D1.md L3" "the new original has to be there" || ok=1
    original 2 "台帳を作る" > "$P/docs/decisions/D2.md"
    out="$(inventory)"
    hasnt_in "$out" "decision_no_original:" || ok=1
    has_in "$out" "decision_replaced: D1 docs/PROJECT_SUMMARY.md L5 (replaced by D2)" || ok=1
    rm "$P/docs/decisions/D2.md"
  done

  original 2 "台帳を作る" > "$P/docs/decisions/D2.md"
  sed 's/D1\./D2./' "$P/docs/PROJECT_SUMMARY.md" > "$P/s.tmp" && mv "$P/s.tmp" "$P/docs/PROJECT_SUMMARY.md"
  out="$(inventory)"
  has_in "$out" "decisions=2 original(s), 1 in the summary; next D3 " || ok=1
  hasnt_in "$out" "decision_" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 2: the search finds an original the summary does not list ---
test_search() {
  local test_name="decisions: the search finds an original that is not in the summary, and shows that it was replaced"
  setup_test_env "$test_name"
  local ok=0 out title='D1. 月次の集計を採らない'
  make_project
  printf '# Summary\n\n## Design Decisions\n' > "$P/docs/PROJECT_SUMMARY.md"
  original 1 "月次の集計を採らない" '> **D2 で置き換え**（2027-01-05）' > "$P/docs/decisions/D1.md"

  # The word is on the last line; the section that is hit is the whole file.
  sed 's/^- \*\*比べた案\*\*: .*/- **比べた案**: 週次のためこみ — 手間が合わない/' "$P/docs/decisions/D1.md" > "$P/d.tmp"
  mv "$P/d.tmp" "$P/docs/decisions/D1.md"
  out="$(search 'ためこみ')"
  has_in "$out" "docs/decisions/D1.md § $title" "the hit should be in the one section of the file" || ok=1
  has_in "$(bash "$BIN/kaizen-extract-section.sh" "$P/docs/decisions/D1.md" "$title")" "D2 で置き換え" \
    "reading the section that was hit should show that the decision was replaced" || ok=1

  # With a subheading it does not, which is why the section forbids one.
  printf '\n## 詳しい比較\n\n- 日次のためこみも見た\n' >> "$P/docs/decisions/D1.md"
  out="$(search '日次のためこみ')"
  has_in "$out" "docs/decisions/D1.md § 詳しい比較" || ok=1
  hasnt_in "$(bash "$BIN/kaizen-extract-section.sh" "$P/docs/decisions/D1.md" '詳しい比較')" "置き換え" || ok=1
  has_in "$(section)" "**小見出し（\`##\`）を足さない**" || ok=1
  if grep '^#' <<<"$(fenced 1)" | grep -v '^# D12\. ' >/dev/null; then
    echo "  FAIL: the form of an original should have one heading"; ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 3: a heading that is renamed later ---
test_references() {
  local test_name="decisions: a quoted heading leaves no MISS when it is renamed later, a § reference does"
  setup_test_env "$test_name"
  local ok=0 out
  has_in "$(section)" "- **ほかの文書の節は、ファイル名と、鉤括弧で引用した見出しで指す**" || ok=1
  has_in "$(section)" "\`§\` の形で書いてしまった参照を鉤括弧の引用に直す（名前は、当時のまま変えない）" || ok=1
  # The rules for reading the hits say the same.
  assert_file_contains "$SKILL_DIR/REF_CHECK.md" "\`docs/decisions/\` の原本（\`D12.md\`）は、すべてこれに当たる" || ok=1
  assert_file_contains "$SKILL_DIR/REF_CHECK.md" "\`docs/decisions/\` の原本に残った \`MISS\` も、いまの名前に張り替えず、同じように直す" || ok=1

  if [ "$HAVE_PYTHON" -eq 1 ]; then
    make_project
    printf '# Guide\n\n## 配置\n\ntext\n' > "$P/docs/GUIDE.md"
    # As the section writes it, and as it says not to.
    printf '\n- `docs/GUIDE.md` の「配置」に従う\n' >> "$P/docs/decisions/D1.md"
    original 2 "b" > "$P/docs/decisions/D2.md"
    printf '\n- `docs/GUIDE.md § 配置` に従う\n' >> "$P/docs/decisions/D2.md"
    # A number is not a heading, and is not read as one.
    printf '\nD1 と `docs/decisions/D1.md` に従う。\n' >> "$P/docs/GUIDE.md"
    out="$(python3 "$BIN/kaizen-check-refs.py" --project "$P" 2>&1)" || { echo "  FAIL: nothing should be broken yet"; ok=1; }
    has_in "$out" "references OK 1 / OK~ 0 / MISS 0" || ok=1

    sed 's/^## 配置$/## 置き場所/' "$P/docs/GUIDE.md" > "$P/g.tmp" && mv "$P/g.tmp" "$P/docs/GUIDE.md"
    out="$(python3 "$BIN/kaizen-check-refs.py" --project "$P" 2>&1)" || true
    has_in "$out" "MISS docs/decisions/D2.md" || ok=1
    hasnt_in "$out" "MISS docs/decisions/D1.md" || ok=1
    # The repair keeps the old name, and the check is quiet again.
    sed 's/`docs\/GUIDE.md § 配置`/`docs\/GUIDE.md` の「配置」/' "$P/docs/decisions/D2.md" > "$P/d.tmp" && mv "$P/d.tmp" "$P/docs/decisions/D2.md"
    out="$(python3 "$BIN/kaizen-check-refs.py" --project "$P" 2>&1)" || { echo "  FAIL: the quoted name should not be judged"; ok=1; }
    has_in "$out" "MISS 0" || ok=1
  fi

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 4: two branches take the same number ---
test_same_number() {
  local test_name="decisions: a number taken on another branch is not offered, and one taken twice stops the merge"
  setup_test_env "$test_name"
  local ok=0 out rc=0 first
  make_project
  first="$(git -C "$P" symbolic-ref --short HEAD)"

  git -C "$P" checkout -qb other
  original 2 "A を採る" > "$P/docs/decisions/D2.md"
  git -C "$P" add docs && git -C "$P" commit -qm "other"
  git -C "$P" checkout -q "$first"
  # The number that is taken over there is not offered here.
  has_in "$(inventory)" "decisions=1 original(s), 1 in the summary; next D3 " || ok=1

  # Taken anyway (another clone that has not been fetched).
  original 2 "B を採る" > "$P/docs/decisions/D2.md"
  git -C "$P" add docs && git -C "$P" commit -qm "here"
  out="$(LC_ALL=C git -C "$P" merge other 2>&1)" || rc=$?
  [ "$rc" -ne 0 ] || { echo "  FAIL: the merge should stop"; ok=1; }
  has_in "$out" "CONFLICT (add/add): Merge conflict in docs/decisions/D2.md" || ok=1
  has_in "$(section)" "マージが、\`docs/decisions/D15.md\` の衝突（add/add）で止まる。2 つを 1 つのファイルにまとめない。" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 5: the rules a reader has to follow, and the places that repeat them ---
test_rules() {
  local test_name="decisions: the section says what is numbered, what is listed, and how a decision is changed"
  setup_test_env "$test_name"
  local ok=0 s skill step4 lang f d="$KAIZEN_CLI_DIR/docs" t="$KAIZEN_CLI_DIR/framework/templates"
  s="$(section)"
  skill="$SKILL_DIR/SKILL.md"
  step4="$(bash "$BIN/kaizen-extract-section.sh" "$skill" 'Step 4: 承認後に更新実行')"

  has_in "$s" "食い違ったら、原本が正しい。要約だけを見て「決定が無い」と判断しない。" || ok=1
  has_in "$s" "**1. 同じ論点の決定が無いかを、先に探す**" || ok=1
  has_in "$s" "Step 1 の出力の \`decisions=\` の行の \`next\` から、順に採る。" || ok=1
  has_in "$s" "一度付けた番号は、変えず、詰めず、使い回さない。" || ok=1
  has_in "$s" "載せるのは、**いま有効で、プロジェクト全体に効く**決定だけである。" || ok=1
  has_in "$s" "番号の無い行には原本が無い。削ると、決めたことと理由が消える" || ok=1
  has_in "$s" "残す部分を含めて全体を書く" "a decision is never half in force" || ok=1
  has_in "$s" "3. 要約から古い行を消す。新しい決定が 4 の条件に当たれば、その行を足す" || ok=1
  has_in "$s" "一部だけに関わる決定も、原本は \`docs/decisions/\` に置く。" || ok=1
  has_in "$s" "ほかのプロジェクトの決定は \`<project-id> D12\` と書く" || ok=1
  has_in "$s" "一括で付けない（番号を付けると、理由の無い判断まで前例に見える）" || ok=1
  has_in "$s" "理由か範囲が書かれていないなら、番号を付けない。" || ok=1

  # One line in the list of documents, however many decisions there are.
  has_in "$step4" "\`docs/\` のサブディレクトリは、ファイルを並べず、下の形の 1 行にまとめる" || ok=1
  has_in "$step4" "- [decisions/](./decisions/) - Decision records" || ok=1
  has_in "$step4" "- 決定を書いた・改めた回は、\`decisions=\` の行" "the last measurement looks at it" || ok=1

  # New projects start with the form, and without the directory.
  for lang in en ja; do
    f="$t/$lang/docs/PROJECT_SUMMARY.md.template"
    assert_file_contains "$f" "docs/decisions/" || ok=1
    assert_file_contains "$t/$lang/docs/NEXT_STEPS.md.template" "docs/decisions/" || ok=1
    if [ -e "$t/$lang/docs/decisions" ]; then echo "  FAIL: the $lang templates should not bring docs/decisions/"; ok=1; fi
  done
  assert_file_contains "$t/ja/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "原本は消さず、書いた内容も書き換えない" || ok=1
  assert_file_contains "$t/en/knowledge/meta/DOCUMENTATION_GUIDELINES.md" "An original is not deleted, and what it says is not rewritten" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/framework/.claude/skills/kaizen-init-project/SKILL.md" "\`docs/decisions/\` も作らない" || ok=1

  # The documentation, in both languages.
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "**A decision has an original and a line in the summary, and is named by its number.**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "**決定は、原本と要約に分け、番号で指す。**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.md" "**An original is not rewritten.**" || ok=1
  assert_file_contains "$d/DESIGN_PRINCIPLES.ja.md" "**原本は、書き換えない。**" || ok=1
  assert_file_contains "$d/QUICKSTART.md" "An original is never rewritten: a changed decision gets a new number" || ok=1
  assert_file_contains "$d/QUICKSTART.ja.md" "原本は書き換えません。決定を改めると新しい番号が付き" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Test 6: decisions that were collected in one file ---
test_one_file() {
  local test_name="decisions: a large docs/decisions.md is split into originals, one decision at a time, over several runs"
  setup_test_env "$test_name"
  local ok=0 out s split table skill="$SKILL_DIR/SKILL.md"
  s="$(section)"
  split="$(bash "$BIN/kaizen-extract-section.sh" "$CASES" 'docs/ の大きいファイルを分ける')"
  table="$(bash "$BIN/kaizen-extract-section.sh" "$skill" '分冊と読む条件')"

  # The way there: from the row of the script to both sections.
  has_in "$table" "\`decisions_file:\` のファイルを分ける | \`.claude/skills/kaizen-update-docs/CASES.md § $CASE_SECTION\` |" || ok=1
  assert_file_contains "$skill" "新しい決定をそこに書き足さない。\`doc_large:\` にも出た回は、「\`docs/\` の大きさ」で分ける。" || ok=1
  has_in "$split" "| 決定を書きためたファイル（\`docs/decisions.md\` など、\`decisions_file:\` の行のファイル。" || ok=1
  has_in "$split" "古い節を、番号の無いまま別のファイルへ移すだけにしない。" || ok=1
  has_in "$split" "**決定を書きためたファイルを分ける**" || ok=1
  has_in "$s" "決定を書きためたファイルが大きくなって分ける回" "the occasions of rule 7 include this one" || ok=1
  has_in "$split" "これは、成果物別のファイルへ移すときだけの扱いである" "the other rule does not reach here" || ok=1
  has_in "$s" "新しい決定から \`docs/decisions/\` に書くことを、提案で聞く" || ok=1

  # One at a time, and nothing is lost or made up.
  has_in "$split" "**1 件ずつ読んで、行き先を決める**。サイズを理由に、まとめて番号を付けない" || ok=1
  has_in "$split" "| 理由と範囲が書かれていて、いまも成り立つ決定 | 番号を付けて、" || ok=1
  has_in "$split" "無ければ、番号を付けず、元のファイルにそのまま残す |" || ok=1
  has_in "$split" "| 経緯、実測、未確定の案、もう成り立たない決定 | 番号を付けず、逐語で、別のサブディレクトリ" || ok=1
  # What the first real proposal got wrong (a file of 63 KB, 16 decisions).
  has_in "$split" "**ファイルにある決定を、番号を付けないものも含めてすべて挙げ**" "a decision that is not listed is lost in the history" || ok=1
  has_in "$split" "前に経緯を移したディレクトリ（\`docs/history/\` など）があれば、そこに置く。" || ok=1
  has_in "$split" "| そのうち、保留にした案 |" "what is on hold stays in what every run reads" || ok=1
  has_in "$split" "**あとの節が改めた決定は、いまの形で 1 件にする**" || ok=1
  has_in "$split" "**範囲は、決定が効く期間と場所を書く**" || ok=1
  has_in "$split" "要約の行を足さずに、その行を置き換える" || ok=1
  has_in "$split" "番号を付けずに残す決定があれば、ファイルも残す" "a decision without a number is not deleted with the file" || ok=1
  has_in "$split" "元のファイル自身の冒頭（「新しい決定は下に追記する」など）" "the file that stays must not ask for new decisions" || ok=1
  has_in "$split" "**「比べた案」に「なし」と書くのは、元のファイルに、採らなかった案が無いと確かめたときだけである**" || ok=1
  has_in "$split" "日付の次に \`- **決定**: \` の項目を足して、元の文を写す" || ok=1
  has_in "$split" "（言い換えない。足りない理由を補わない）" || ok=1
  has_in "$split" "**「上記」「前述」「このファイルの」を、原本に残さない**" || ok=1
  has_in "$split" "**移した決定は、同じ回に元のファイルから消す**" || ok=1
  has_in "$split" "**件数が多ければ、数回に分けてよい**" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.md" "Decisions already collected in one file (\`docs/decisions.md\`) move when that file grows large" || ok=1
  assert_file_contains "$KAIZEN_CLI_DIR/docs/DESIGN_PRINCIPLES.ja.md" "既に 1 ファイル（\`docs/decisions.md\`）に書きためた決定は" || ok=1

  # The state between two runs: one decision has moved, one is still in the
  # file, and the history is in a directory of its own.
  make_project
  printf '# Decisions\n\n## 週次で集計する\n\nのこりもの\n' > "$P/docs/decisions.md"
  original 2 "日次で集計しない" > "$P/docs/decisions/D2.md"
  mkdir "$P/docs/decision-notes"
  printf '# Notes\n\n## 実測\n\nはかったもの\n' > "$P/docs/decision-notes/history.md"
  out="$(inventory)"
  has_in "$out" "decisions=2 original(s), 1 in the summary; next D3 " || ok=1
  has_in "$out" "decisions_file: docs/decisions.md " || ok=1
  hasnt_in "$out" "decisions_other=" "the history is not among the originals" || ok=1
  # Every part is still found by the search for an earlier decision.
  has_in "$(search 'のこりもの')" "docs/decisions.md § 週次で集計する" || ok=1
  has_in "$(search 'はかったもの')" "docs/decision-notes/history.md § 実測" || ok=1
  rm "$P/docs/decisions.md"
  hasnt_in "$(inventory)" "decisions_file:" || ok=1

  teardown_test_env
  record_result "$test_name" "$ok"
}

# --- Run ---
echo "=== decision record tests ==="
echo ""
test_forms
test_search
test_references
test_same_number
test_rules
test_one_file

print_results
