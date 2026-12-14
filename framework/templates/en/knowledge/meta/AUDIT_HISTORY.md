# AUDIT_HISTORY — knowledge/ audit log

Log of `/kaizen-audit-knowledge` runs. `kaizen-knowledge-auditor` emits a
"log summary" block, and the command appends it to this file right before
the `**Last updated**:` line.

---

## Conventions

### Append location

- Add new entries under the `## Log` section as `### YYYY-MM-DD — target`
- Order entries newest-first
- Distinguish multiple runs on the same day by target (e.g., `### 2026-04-20 — meta/`, `### 2026-04-20 — projects/`)
- A single `/kaizen-audit-knowledge` run may append **two entries** with the same date — one from `kaizen-knowledge-auditor` (target = the audited directory) and one from `kaizen-learning-auditor` (target = `projects/learnings/`). Keep both, in dispatch order (knowledge first, learning second)

### Entry shape

Paste the auditor's "log summary" block verbatim. Two shapes exist depending on which auditor produced it.

**`kaizen-knowledge-auditor` shape** (audits files inside `knowledge/`):

```markdown
### YYYY-MM-DD — target

- **scope**: X files / Y lines
- **freshness warnings**: X (file: days, ...)
- **reduction proposals**: X (high X, medium X) / est. -Y lines
- **SSOT violations**: X (duplicates X / contradictions X / cross-boundary X)
- **consolidation candidates**: X
- **structural integrity**: [INDEX deviation X, broken links X]
- **notes**: [if a repeated finding: "Repeat: XXX (prev: YYYY-MM-DD)"; otherwise omit]
- **outcome**: [Adopted] A / [Protected] B / [Supplemented] C / ...
```

**`kaizen-learning-auditor` shape** (audits `projects/learnings/`):

```markdown
### YYYY-MM-DD — projects/learnings/

- **scope**: X files / Y entries
- **cross-project patterns**: N
- **promotion candidates**: M (high X, medium Y)
- **covered**: K (already marked `→ knowledge/`)
- **notes**: [if a repeated pattern: "Repeat: XXX (prev: YYYY-MM-DD)"; otherwise omit]
- **outcome**: [Adopted] A / [Protected] B / ...
```

### Outcome tags

Tag each candidate after user review:

| Tag | Meaning |
|-----|---------|
| `[Adopted]` | Reduction applied |
| `[Protected]` | Excluded from reduction (operationally needed) |
| `[Supplemented]` | Addressed by addition rather than reduction (INDEX link, merge, etc.) |
| `[Out-of-scope]` | Deferred beyond the current audit scope. Carries where it is tracked: `[Out-of-scope] candidate X (→ NEXT_STEPS: <title of the filed item>)` |
| `[Overreach]` | Candidate itself was over-reaching; rejected |
| `[Re-present]` | A promotion candidate that was not taken, left for the next audit to propose again. Write its name — the count of proposals is taken from it |
| `[Rejected]` | A promotion candidate that kept coming back without being adopted, closed for good (with the reason). It is not shown in later reports |

### Operational notes

- **Repeat-finding detection**: the auditor reads prior entries for the same directory and records a `notes` line when the same issue surfaces again. The goal is to surface structural problems that have been left unresolved.
- **Freshness recording**: freshness warnings are always current via the mechanical check output, so the log only needs counts.
- **A deferral is written together with its tracking place**: an `[Out-of-scope]` without one is a proposal nobody looks at until the next audit. The item is filed through `/kaizen-update-docs` (the project's `docs/NEXT_STEPS.md`)
- **Model**: when an auditor ran on a lower model than usual, add a `- **model**: <model> (<reason>)` line to the entry, so that the verdicts are read with that in mind
- **Do not delete**: keep older entries as material for trend analysis. If the file grows too large (the mechanical check prints `ledger >100KB`), do not split it by section: move the entries of its old side, verbatim, to a file under `archive/` (`kaizen-rotate-ledger.py`; the files are listed under `## Archives`, above `## Log`)
- **An archive file is frozen**: nothing is appended or corrected there. A correction is written as a new entry in this file

---

## Log

<!-- Add new entries above -->

---

**Last updated**: YYYY-MM-DD
