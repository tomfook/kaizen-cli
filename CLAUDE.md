## Instructions for Claude Code

- Respond in the user's language.
- When the user omits the year from a date (e.g., "March 5"), interpret it as the current year, taken from the date given in the session rather than from memory.

# Kaizen-CLI Repository

This is the Kaizen-CLI open source project — a knowledge-accumulating workflow framework for Claude Code.

## Project Structure

- `docs/` — Methodology documentation (CONCEPT, DESIGN_PRINCIPLES, QUICKSTART, CUSTOMIZATION)
- `docs/internal/` — Development-only documents (.gitignore, not published).
- `docs/NEXT_STEPS.md` — Inbox for what is not decided yet (deliberate items from reflect, observations). Work that has been decided on is a GitHub issue (the backlog of planned improvements is tracking issue #42); once an item is filed there, `/kaizen-update-docs` removes it here. Each item has a number (`N12`) that is never changed or used again; `kaizen-docs-inventory.sh` gives the next one.
- `framework/` — Copy-and-use template set (templates/, .claude/commands/, .claude/skills/, .claude/agents/, bin/)
- `.claude/rules/` — Rules for part of the files of this repository, for its development (not distributed)
- `examples/` — Domain-specific examples (data-analysis, web-development)
- `tests/` — Shell tests and the static lint of distributed files (`bash tests/run_all.sh`; also run by CI on Ubuntu and macOS). To see whether the tests notice a broken rule, pass a list of the places to break to `tests/mutation_check.py` (not in CI) instead of writing such a script again

## Language Policy

- Templates (user-facing): English and Japanese (per-registry language selection)
- Commands, skills: Description/heading in English, body in Japanese
- Documentation (docs/): Bilingual (English + Japanese)
- README: English (README.md) + Japanese (README.ja.md)

## Key Constraints

Rules that prevent bugs or design violations. For design rationale, see [DESIGN_PRINCIPLES.md](./docs/DESIGN_PRINCIPLES.md).

- **Read-only repository**: This repo is distribution-only. Never write user data here. Users' knowledge lives in `$KAIZEN_KNOWLEDGE_DIR`.
- **kaizen- prefix**: All commands and skills use `kaizen-` prefix to avoid name collisions with user's existing commands/skills.
- **Knowledge-only accumulation**: `reflect-learning` writes only to `knowledge/` files, and to auto memory for a lesson the user approved for it. Skills are static and not modified by the reflect process. A proposal that is not written at once (a script, a mandatory step, a lesson that recurred although it was already written) is handed to `/kaizen-update-docs` as an entry for `docs/NEXT_STEPS.md`; reflect itself never writes `docs/`. A defect of a distributed file, found in another project, goes to a GitHub issue of kaizen-cli instead, after a search and its own approval, and never to that project's `docs/NEXT_STEPS.md`; the procedure is written once, in `.claude/skills/kaizen-reflect-learning/DEFECT_REPORT.md`. Details: `docs/DESIGN_PRINCIPLES.md § Context Separation for Independent Verification`. Enforced by `tests/test_reflect_structure.sh`.
- **Symlink + Glob workaround**: Claude Code's Glob tool cannot follow symlinks. Use Read/Grep instead of Glob for `knowledge/` access.
- **framework/bin/ for mechanical processing**: Mechanical steps (environment validation, registry listing, etc.) are extracted into shell scripts under `framework/bin/`. Skills call these scripts and parse structured output.
- **Knowledge commits name their files**: A command or skill that commits to `knowledge/` calls `framework/bin/kaizen-knowledge-commit.sh` with the files it changed. Never write `git add -A` or a `git commit` without paths into a command or skill body — the knowledge repository is shared by every project and session. An example that commits to a project's own repository carries `-- <paths>` as well: inside a code fence, a `git commit` without `--` fails `tests/lint_framework.sh` (`sweeping-commit`).
- **No runtime dependencies**: Pure Claude Code skills/commands/knowledge files — no npm, pip, or binary installs. python3 is an optional dependency (standard library only): a script that needs it lives in `framework/bin/`, and its callers print a note and skip the step when python3 is absent. `gh` is optional in the same way: `/kaizen-suggest-next` uses it to read issues, and notes the fact and goes on when `gh` is absent or the project keeps no issues; the commit skill uses it to merge a pull request the user asked for, and leaves the merge to the user when it is absent; a defect of a distributed file is reported with it, and only shown as text when it is absent.
- **Nothing private in what is published**: An issue, a pull request, a commit message, and a file in this repository never carry an absolute path, the name of a company or of a private repository, or a file of the developer's private `knowledge/` or auto memory. Search the diff and the text for those names before publishing, and try the search on a word that is there first — a search that cannot hit proves nothing.
- **No positional variables in command/skill bodies**: Claude Code rewrites `$0`, `$1`, … in a command or `SKILL.md` body when it is invoked with arguments. Receive arguments via `$ARGUMENTS` only, and move shell snippets that need positional variables (e.g. awk field references) into `framework/bin/` scripts. Enforced by `tests/lint_framework.sh` (run from `tests/run_all.sh`), together with frontmatter validity, the `kaizen-` prefix, and the file-size limits.

### Rules for part of the files

The rules that only matter for part of the files are in `.claude/rules/`, one file per area. Claude Code loads a file by itself when Read, Write, or Edit touches a path in its `paths:` list, **but not when a shell command or a script changes the file**: before such an edit, and before planning a change to an area, Read its file. A new rule goes there when it only matters for the files of one area; a rule for every session stays in this file.

| Rules | Read before changing |
|---|---|
| [distributed-files.md](./.claude/rules/distributed-files.md) | every skill, command, agent, template and script |
| [update-docs-and-decisions.md](./.claude/rules/update-docs-and-decisions.md) | `/kaizen-update-docs`, `/kaizen-suggest-next`, and the scripts they count and search with |
| [commit-and-registry.md](./.claude/rules/commit-and-registry.md) | the commit skill, the registry sync, and the steps of `/kaizen-update-docs` that call them |
| [audit-and-knowledge-check.md](./.claude/rules/audit-and-knowledge-check.md) | `/kaizen-audit-knowledge`, the mechanical check, and the verbatim moves |

## Conventions

- Commit messages: Conventional Commits format
- File size: Keep Markdown that Claude reads (knowledge, skills, commands, agents, templates, docs) under 800 lines — it is loaded into context in full. Scripts and tests are executed, not read whole: 1,500 lines is a soft ceiling that flags accretion, not a reason to split a single-file tool.
- SSOT: Each piece of information lives in exactly one place
- Tracking issue: when a merge closes an issue that is listed in tracking issue #42, tick its checkbox in the body of #42 as part of the same request

## Reference Documentation

### Project Information
- **[docs/PROJECT_SUMMARY.md](./docs/PROJECT_SUMMARY.md)** — Project overview, purpose, and tech stack

### Design & Architecture
- **[docs/DESIGN_PRINCIPLES.md](./docs/DESIGN_PRINCIPLES.md)** — Architecture decisions and knowledge management patterns

### Knowledge Base

`knowledge/` is the developer's own private knowledge (a symlink created by Kaizen-CLI) and is not part of this repository. Where it is missing, skip the references to `knowledge/` and the `/kaizen-*` commands.

- **[knowledge/meta/INDEX.md](./knowledge/meta/INDEX.md)** — Find documents by what you want to do

### Kaizen-CLI Workflow
- `/kaizen-suggest-next` — Get suggestions for next steps
- `/kaizen-reflect-learning` — Record learnings to knowledge files
- `/kaizen-update-docs` — Update project documents (including PROJECT_SUMMARY sync)
- `/kaizen-unregister-project` — Remove a project from the registry
- `/kaizen-audit-knowledge` — Audit knowledge files for redundancy/quality and surface cross-project lessons ready for promotion to shared `knowledge/`
