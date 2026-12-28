---
paths:
  - "framework/.claude/commands/kaizen-audit-knowledge.md"
  - ".claude/commands/kaizen-audit-knowledge.md"
  - "framework/.claude/agents/kaizen-*-auditor.md"
  - ".claude/agents/kaizen-*-auditor.md"
  - "framework/.claude/skills/kaizen-editing-knowledge/**"
  - ".claude/skills/kaizen-editing-knowledge/**"
  - "framework/bin/kaizen-check-knowledge.sh"
  - "framework/bin/kaizen-split-section.py"
  - "framework/bin/kaizen-rotate-ledger.py"
  - "tests/test_audit_flow.sh"
  - "tests/test_kaizen_check.sh"
  - "tests/test_split_section.sh"
  - "tests/test_rotate_ledger.sh"
  - "tests/test_editing_skill.sh"
---

# Rules for the audit and the mechanical check

- **The mechanical check says whether it judged**: `framework/bin/kaizen-check-knowledge.sh` exits 0 when every section ran, 1 on a bad environment or arguments, and 2 when a section could not be judged; findings are read from the output, never from the exit code. A section that did not run prints "not run", never "none". Dates come from git or from the footer line, never both in one run. `$KAIZEN_KNOWLEDGE_DIR` is the parent of the registries — run the script on a real knowledge directory once, not only on fixtures. Details: `docs/DESIGN_PRINCIPLES.md § Knowledge Quality: Accumulation and Pruning`. Enforced by `tests/test_kaizen_check.sh`.
- **The audit checks before it shows, and does not write `docs/NEXT_STEPS.md`**: `/kaizen-audit-knowledge` checks the claims that decide a choice against the files before it presents a report, and shows an overturned claim as overturned. It hands the filing text of what is not carried out to `/kaizen-update-docs`, the only writer of `docs/NEXT_STEPS.md`. A correction to a lesson of another project is a line in the audit log keyed by ``→ project `<id>` ``; the two commands and the two log templates carry that key in the same form. Details: `docs/DESIGN_PRINCIPLES.md § Knowledge Quality: Accumulation and Pruning`. Enforced by `tests/test_audit_flow.sh`.
- **A verbatim move proves itself, and only `meta/archive/` is frozen**: `framework/bin/kaizen-split-section.py` and `framework/bin/kaizen-rotate-ledger.py` default to a dry run, and write only after the two resulting files give back the original byte for byte. Both borrow the reader of fences and headings (`kaizen-check-refs.py`) instead of writing a second one. The trigger and the origin of a rotation have to be those of `kaizen-check-knowledge.sh`; a test compares them. `meta/archive/` — the directory beside the ledger, not any directory called `archive/` — is left out of the mechanical check, the reference check and the commit gate; the audit still reads the rejection tags from it. Details: `docs/DESIGN_PRINCIPLES.md § Knowledge Quality: Accumulation and Pruning`. Enforced by `tests/lint_framework.sh` (`heading-reader`), `tests/test_split_section.sh`, and `tests/test_rotate_ledger.sh`.
