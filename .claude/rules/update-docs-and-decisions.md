---
paths:
  - "framework/.claude/skills/kaizen-update-docs/**"
  - ".claude/skills/kaizen-update-docs/**"
  - "framework/.claude/commands/kaizen-suggest-next.md"
  - ".claude/commands/kaizen-suggest-next.md"
  - "framework/.claude/agents/kaizen-docs-scanner.md"
  - ".claude/agents/kaizen-docs-scanner.md"
  - "framework/bin/kaizen-docs-inventory.sh"
  - "framework/bin/kaizen-ref-grep.py"
  - "framework/bin/kaizen-check-refs.py"
  - "tests/test_update_docs_*.sh"
  - "tests/test_docs_*.sh"
  - "tests/test_ref_grep.sh"
  - "tests/test_suggest_next.sh"
  - "tests/test_decision_records.sh"
---

# Rules for /kaizen-update-docs and /kaizen-suggest-next

- **One count per thing**: `/kaizen-update-docs` takes its numbers from one run of `framework/bin/kaizen-docs-inventory.sh`, and that script does not count again what another script counts (the entries of `docs/LEARNINGS.md`, `knowledge/`, the registry). What `read_all=` counts is what Step 1 of the command reads in full, itself or through `kaizen-docs-scanner` — change the script and the command together. "Not counted" is never printed as zero. Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/test_docs_inventory.sh`.
- **The reference check after an edit borrows its readers**: `framework/bin/kaizen-ref-grep.py` has no second reader of something a script already reads (headings, code fences, pointer lines: `kaizen-check-refs.py`; `knowledge/`: `kaizen-search-knowledge.sh`; the marker labels: not read), and a new direction follows the same rule. It returns hits, never a verdict: the rules for reading them live in one place, `.claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方`. What every run does after an edit (re-reading each section in the `rewritten:` rows, what stands in where the script cannot run) is not one of those rules but a step, in Step 4, with a line in the final report. Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/lint_framework.sh` (`heading-reader`), `tests/test_ref_grep.sh`, and `tests/test_update_docs_flow.sh`.
- **An approval names what it covers, and the commit comes last**: A proposal of `/kaizen-update-docs` ends with the range of the approval, with the files to commit and the branch named; memory deletions, bulk rewrites, and the removal of a rule from `CLAUDE.md` are listed apart. A push is in no approval. The commit is Step 7, after the registry sync. Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/test_update_docs_flow.sh`.
- **A memory is deleted only after its rule is read at the start**: In the memory inventory of `/kaizen-update-docs`, a rule or instruction that has to hold in every session gets one line in `CLAUDE.md` that states the rule itself, and its memory is deleted only after that line is written; without the line the memory stays. Cutting `CLAUDE.md` down never moves such a line out. The branch is written in full in the command: a change to a template does not reach an existing knowledge directory. Details: `docs/DESIGN_PRINCIPLES.md § Auto Memory Boundary`. Enforced by `tests/test_update_docs_flow.sh`.
- **A rejection rests on a record, and on the reason in it**: `/kaizen-suggest-next` says "rejected" or "deferred" only of what a record shows (the design decisions in `docs/PROJECT_SUMMARY.md`, `docs/decisions/`, `docs/LEARNINGS.md`, `docs/NEXT_STEPS.md`, an issue), never of what the conversation suggests; a record with no reason, or with a condition to revisit, is a deferral. The sections for what was held back and for what was read are written even when they are empty. `/kaizen-update-docs` numbers a decision (`D12`), or proposes it for `CLAUDE.md`, only with its reason and scope. The original is `docs/decisions/D12.md` and is never rewritten; the design decisions are a summary of it, so "not listed there" is never read as "not decided". Details: `docs/DESIGN_PRINCIPLES.md § Separation of Suggestion and Decision`. Enforced by `tests/test_suggest_next.sh`, `tests/test_update_docs_flow.sh`, and `tests/test_decision_records.sh`.
