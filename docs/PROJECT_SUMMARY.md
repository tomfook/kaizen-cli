---
project:
  id: "kaizen-cli"
  name: "Kaizen-CLI"
  status: released          # planning | developing | released | completed | on-hold
  keywords: [claude-code, knowledge, workflow, framework, kaizen, registry, i18n, templates, symlink, idempotent, git-init, project-registry, testing, subagent, verification, unregister, audit, auto-memory, cross-project-learning, promotion-marker, next-steps, link-sync, static-lint, section-extract, reference-check, pathspec-commit, commit-cases, reference-gate, derived-index, criteria-split, fact-payload, payload-file, knowledge-search, purpose-criteria, deliberate-lane, promotion-candidate, inventory-log, off-script-steps, docs-inventory, evidence, ref-grep, stale-reference, approval-range, completion-checklist, reading-scope, held-back-section, reading-range, issue-source, byte-size, audit-flow, skill-skeleton, verbatim-split, ledger-rotation, merge-commit, correction-request, reread-list, rule-review, decision-sorting, registry-sync, commit-range, secret-search, mirror-restore, observation-fold, pull-request-merge, mutation-check, item-number, decision-record, doc-size, item-shortening, defect-report, two-call-commit, docs-scan, path-scoped-rules, decision-split, per-directory-index, summary-line-marks]
  created: "2026-02-18"
  updated: "2027-01-01"
---

# Kaizen-CLI

## Purpose

Development and distribution of a knowledge-accumulating workflow framework for Claude Code.

## Overview

A framework that embeds a knowledge-accumulation loop into everyday Claude Code work: what one project learns is written once and is available in every project of the same registry.

This section names the parts, and changes when a part is added, removed, or renamed. How a part behaves is not repeated here: the design and its reasons are in [DESIGN_PRINCIPLES.md](./DESIGN_PRINCIPLES.md), what a user sees is in [QUICKSTART.md](./QUICKSTART.md), the steps are in each skill or command, and the options of a script are in its header.

- **Shared knowledge**: `knowledge/` in each project is a symlink to a registry under `$KAIZEN_KNOWLEDGE_DIR`. Projects of one registry share it; registries are isolated from each other
- **The cycle**: `/kaizen-init-project` sets a project up (and later syncs its links), `/kaizen-suggest-next` proposes, the user works, `/kaizen-update-docs` updates `CLAUDE.md` and `docs/` and inventories lessons and auto memory, `/kaizen-reflect-learning` writes what is worth keeping to `knowledge/`. The last two show a proposal before they edit
- **Independent verification**: reflect delegates to a reflector and a verifier that does not see the reflector's reasons
- **Reading `docs/`**: when there is much of it, `/kaizen-update-docs` has a read-only agent (`kaizen-docs-scanner`) read it and return the places that no longer hold
- **Curation**: `/kaizen-audit-knowledge` trims `knowledge/` and finds lessons of several projects that are ready to be shared, with one auditor agent for each
- **Project registry**: `knowledge/projects/` holds a copy of each project's summary and lessons and a table generated from them; `/kaizen-unregister-project` removes a project
- **Guardrail skills**: `kaizen-editing-knowledge` for edits of `knowledge/` and skills, `kaizen-committing-project` for commits
- **Scripts** (`framework/bin/`): what can be counted, searched, compared, or moved mechanically is done by a script, and the skills read its output. A check that did not run is never reported as "nothing found"
- **Tests** (`tests/`): shell tests and a static lint of the distributed files, and a mutation check that shows which broken rules the tests do not notice (`mutation_check.py`, run by hand, not in CI)
- **Development rules** (`.claude/rules/`): the rules of this repository that matter only for part of its files; not distributed

## Tech Stack

- Pure Claude Code skills/commands/knowledge files (no runtime dependencies)
- Bash (setup.sh, framework/bin/, tests/) with POSIX awk (restricted frontmatter reader and INDEX generator in `kaizen-registry.sh`)
- Python 3 (optional, standard library only; reference checking, the reference check after edits, the verbatim split and the ledger rotation — when absent, skipped with a note, replaced by a named search (the reference check after edits) or by manual steps)
- GitHub CLI `gh` (optional; `suggest-next` reads issues with it — skipped with a note when absent; the commit skill merges a pull request the user asked for with it — left to the user when absent; a defect of a distributed file is reported as an issue with it — shown as text when absent)
- GitHub Actions (link-check CI; shell tests on Ubuntu and macOS)

## Design Decisions

See [DESIGN_PRINCIPLES.md](./DESIGN_PRINCIPLES.md) for architecture decisions and knowledge management patterns.

- **D1. The design of what is distributed is recorded in `DESIGN_PRINCIPLES`, not copied to `docs/decisions/`** — Reason: users read it in both languages and the rules in `CLAUDE.md` point there; a second copy goes stale / Scope: this repository, the design of the distributed files
- **D2. Rules that only matter for part of the files live in `.claude/rules/`, not in `CLAUDE.md`** — Reason: `CLAUDE.md` is read in full in every session / Scope: the development rules of this repository, not what is distributed

## Notes

- This repo is distribution-only (read-only). User knowledge lives in `$KAIZEN_KNOWLEDGE_DIR`.
- `git pull` never conflicts with user data by design.
- Kaizen commands are project-local (created by `kaizen-init-project`), not global. This includes the ones distributed as a skill directory (`/kaizen-reflect-learning`, `/kaizen-update-docs`).

## Project Documentation

- `PROJECT_SUMMARY.md` - Project overview (this file)
- [LEARNINGS.md](./LEARNINGS.md) - Project-specific lessons
- [NEXT_STEPS.md](./NEXT_STEPS.md) - Open items and deferred work
- [decisions/](./decisions/) - Decision records (`D<number>.md`, one file per decision)
- [CONCEPT.md](./CONCEPT.md) - Methodology concept
- [CONCEPT.ja.md](./CONCEPT.ja.md) - Methodology concept (Japanese)
- [CUSTOMIZATION.md](./CUSTOMIZATION.md) - Customization guide
- [CUSTOMIZATION.ja.md](./CUSTOMIZATION.ja.md) - Customization guide (Japanese)
- [DESIGN_PRINCIPLES.md](./DESIGN_PRINCIPLES.md) - Design principles
- [DESIGN_PRINCIPLES.ja.md](./DESIGN_PRINCIPLES.ja.md) - Design principles (Japanese)
- [QUICKSTART.md](./QUICKSTART.md) - Quickstart guide
- [QUICKSTART.ja.md](./QUICKSTART.ja.md) - Quickstart guide (Japanese)
