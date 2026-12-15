# AUDIT_HISTORY — knowledge/ audit log

Log of `/kaizen-audit-knowledge` runs. `kaizen-knowledge-auditor` emits a
"log summary" block, and the command adds it to the `## Log` section (the
place is under "Append location" below).

---

## Conventions

### Append location

- Add new entries in the `## Log` section, above the existing entries (newest first). The heading is `### YYYY-MM-DD — target`
- Distinguish multiple runs on the same day by target (e.g., `### 2026-04-20 — meta/`, `### 2026-04-20 — projects/`)
- A single `/kaizen-audit-knowledge` run may append **two entries** with the same date — one from `kaizen-knowledge-auditor` (target = the audited directory) and one from `kaizen-learning-auditor` (target = `projects/learnings/`). Keep both, one right after the other in dispatch order (knowledge above, learning below)

### Entry shape

Paste the auditor's "log summary" block with the labels shown here (the auditors write them in Japanese); leave the values as they are. Two shapes exist depending on which auditor produced it.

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
| `[Out-of-scope]` | Deferred beyond the current audit scope. Carries where it is tracked: `[Out-of-scope] candidate X (→ NEXT_STEPS: <title of the filed item>)`. For a correction to a lesson of another project, write `(→ correction request)` and add the line described under "Operational notes" |
| `[Overreach]` | Candidate itself was over-reaching; rejected |
| `[Re-present]` | A promotion candidate that was not taken, left for the next audit to propose again. Write its name — the count of proposals is taken from it |
| `[Rejected]` | A promotion candidate that kept coming back without being adopted, closed for good (with the reason). It is not shown in later reports |

### Operational notes

- **Repeat-finding detection**: the auditor reads prior entries for the same directory and records a `notes` line when the same issue surfaces again. The goal is to surface structural problems that have been left unresolved.
- **Freshness recording**: freshness warnings are always current via the mechanical check output, so the log only needs counts.
- **A deferral is written together with its tracking place**: an `[Out-of-scope]` without one is a proposal nobody looks at until the next audit. The item is filed through `/kaizen-update-docs` (the project's `docs/NEXT_STEPS.md`)
- **A correction to a lesson of another project is one line with the project id**: the next `/kaizen-update-docs` of that project searches for its id and reads the line. Whether it has been handled shows in that project's `docs/LEARNINGS.md`, so the line is not edited afterwards

  ```markdown
  - **correction request**: → project `<project-id>` — "<heading of the entry>": <what to correct> (basis: <file and section in knowledge/>)
  ```

- **Model**: when an auditor ran on a lower model than usual, add a `- **model**: <model> (<reason>)` line to the entry, so that the verdicts are read with that in mind
- **Do not delete**: keep older entries as material for trend analysis. If the file grows too large (the mechanical check prints `ledger >100KB`), do not split it by section: move the entries of its old side, verbatim, to a file under `archive/` (`kaizen-rotate-ledger.py`; the files are listed under `## Archives`, above `## Log`)
- **An archive file is frozen**: nothing is appended or corrected there. A correction is written as a new entry in this file

---

## Log

<!-- Add new entries right below this comment (newest first) -->

---

**Last updated**: YYYY-MM-DD
