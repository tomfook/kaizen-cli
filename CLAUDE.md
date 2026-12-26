## Instructions for Claude Code

- Respond in the user's language.
- When the user omits the year from a date (e.g., "March 5"), interpret it as the current year. Determine the year dynamically at runtime and always verify when writing dates.

# Kaizen-CLI Repository

This is the Kaizen-CLI open source project — a knowledge-accumulating workflow framework for Claude Code.

## Project Structure

- `docs/` — Methodology documentation (CONCEPT, DESIGN_PRINCIPLES, QUICKSTART, CUSTOMIZATION)
- `docs/internal/` — Development-only documents (.gitignore, not published).
- `docs/NEXT_STEPS.md` — Inbox for what is not decided yet (deliberate items from reflect, observations). Work that has been decided on is a GitHub issue (the backlog of planned improvements is tracking issue #42); once an item is filed there, `/kaizen-update-docs` removes it here. Each item has a number (`N12`) that is never changed or used again; `kaizen-docs-inventory.sh` gives the next one.
- `framework/` — Copy-and-use template set (templates/, .claude/commands/, .claude/skills/, .claude/agents/, bin/)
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
- **Knowledge-only accumulation**: `reflect-learning` writes only to `knowledge/` files. Skills are static and not modified by the reflect process. A proposal that is not written at once (a script, a mandatory step, a lesson that recurred although it was already written) is handed to `/kaizen-update-docs` as an entry for `docs/NEXT_STEPS.md`; reflect itself never writes `docs/`.
- **Symlink + Glob workaround**: Claude Code's Glob tool cannot follow symlinks. Use Read/Grep instead of Glob for `knowledge/` access.
- **framework/bin/ for mechanical processing**: Mechanical steps (environment validation, registry listing, etc.) are extracted into shell scripts under `framework/bin/`. Skills call these scripts and parse structured output.
- **Knowledge commits name their files**: A command or skill that commits to `knowledge/` calls `framework/bin/kaizen-knowledge-commit.sh` with the files it changed. Never write `git add -A` or a `git commit` without paths into a command or skill body — the knowledge repository is shared by every project and session. An example that commits to a project's own repository carries `-- <paths>` as well: inside a code fence, a `git commit` without `--` fails `tests/lint_framework.sh` (`sweeping-commit`).
- **A supporting file is read only when `SKILL.md` says when**: A step that only some changes need goes into a supporting file of the skill, with its reading condition as a row of a table in `SKILL.md` — a section without a condition there is never read. A rule that says what a tool does is reproduced by a test in a throwaway repository before it is distributed. Both hold for every skill; no test sees an untested claim about a tool. Details: `docs/DESIGN_PRINCIPLES.md § Separation of Distribution and Accumulation`. Enforced by `tests/lint_framework.sh` (`supporting-file`: a file that nobody is told to read), and by `tests/test_commit_skill.sh`, `tests/test_update_docs_structure.sh`, and `tests/test_editing_skill.sh` (which also limits the size of the skeleton).
- **`knowledge/projects/` is derived**: Only `framework/bin/kaizen-registry.sh` writes there (`register` copies a project's docs, `sync-index` regenerates `INDEX.md`, `sync` runs both and commits the result). Never instruct a hand edit of an INDEX row or a manual copy of a mirror.
- **One search for "is it already written"**: A step that asks whether something is already in `knowledge/` calls `framework/bin/kaizen-search-knowledge.sh` and points at `.claude/skills/kaizen-reflect-learning/CRITERIA.md` for how to read a zero. Never write a `grep -r` recipe for `knowledge/` into a command, skill, or agent body (the lint sees code fences and code spans, not a recipe in plain prose). Details: `docs/DESIGN_PRINCIPLES.md § Cross-Project Sharing via Symlinks`. Enforced by `tests/lint_framework.sh` (`hand-search`) and `tests/test_search_knowledge.sh`.
- **One reader for the `docs/LEARNINGS.md` markers**: The promotion candidate lines, the inventory lines, and the number of entries are read by `framework/bin/kaizen-learnings-inventory.sh` only; a count that could not be had is not zero. Never write a `grep` recipe for a label into a command, skill, or agent body (the lint sees code fences and code spans, not plain prose), nor a second count into a script. An entry is a `### ` heading outside code fences — for the registry and the learning auditor too — so do not add an H3 heading that is not an entry to the LEARNINGS templates. Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/lint_framework.sh` (`label-grep`; `heading-reader`: only the scripts listed there read headings), `tests/test_learnings_inventory.sh`, `tests/test_registry.sh`, and `tests/test_reflect_structure.sh`.
- **One count per thing**: `/kaizen-update-docs` takes its numbers from one run of `framework/bin/kaizen-docs-inventory.sh`, and that script does not count again what another script counts (the entries of `docs/LEARNINGS.md`, `knowledge/`, the registry). What `read_all=` counts is what Step 1 of the command reads in full — change the script and the command together. "Not counted" is never printed as zero. Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/test_docs_inventory.sh`.
- **The reference check after an edit borrows its readers**: `framework/bin/kaizen-ref-grep.py` has no second reader of something a script already reads (headings, code fences, pointer lines: `kaizen-check-refs.py`; `knowledge/`: `kaizen-search-knowledge.sh`; the marker labels: not read), and a new direction follows the same rule. It returns hits, never a verdict: the rules for reading them live in one place, `.claude/skills/kaizen-update-docs/REF_CHECK.md § 参照チェックの読み方`. What every run does after an edit (re-reading each section in the `rewritten:` rows, what stands in where the script cannot run) is not one of those rules but a step, in Step 4, with a line in the final report. Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/lint_framework.sh` (`heading-reader`), `tests/test_ref_grep.sh`, and `tests/test_update_docs_flow.sh`.
- **An approval names what it covers, and the commit comes last**: A proposal of `/kaizen-update-docs` ends with the range of the approval, with the files to commit named; memory deletions, bulk rewrites, and the removal of a rule from `CLAUDE.md` are listed apart. A push is in no approval. The commit is Step 7, after the registry sync. Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/test_update_docs_flow.sh`.
- **A commit request covers the registry sync, and nothing else in `knowledge/`**: The commit skill syncs the project's own copies through `kaizen-registry.sh sync` without asking first, reports it, and never starts `/kaizen-update-docs`. A merge the user asked for covers the same sync, after the merge. Where `sync` stops by itself, an option that goes on is passed only after the user answered. Never write `register`, `sync-index` and the commit as separate steps into the commit skill or `/kaizen-update-docs`. The range is written once, in the skill's section "コミットの依頼が覆う範囲". Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/test_registry.sh`, `tests/test_commit_skill.sh`, and `tests/test_update_docs_flow.sh`.
- **A memory is deleted only after its rule is read at the start**: In the memory inventory of `/kaizen-update-docs`, a rule or instruction that has to hold in every session gets one line in `CLAUDE.md` that states the rule itself, and its memory is deleted only after that line is written; without the line the memory stays. Cutting `CLAUDE.md` down never moves such a line out. The branch is written in full in the command: a change to a template does not reach an existing knowledge directory. Details: `docs/DESIGN_PRINCIPLES.md § Auto Memory Boundary`. Enforced by `tests/test_update_docs_flow.sh`.
- **The mechanical check says whether it judged**: `framework/bin/kaizen-check-knowledge.sh` exits 0 when every section ran, 1 on a bad environment or arguments, and 2 when a section could not be judged; findings are read from the output, never from the exit code. A section that did not run prints "not run", never "none". Dates come from git or from the footer line, never both in one run. `$KAIZEN_KNOWLEDGE_DIR` is the parent of the registries — run the script on a real knowledge directory once, not only on fixtures. Details: `docs/DESIGN_PRINCIPLES.md § Knowledge Quality: Accumulation and Pruning`. Enforced by `tests/test_kaizen_check.sh`.
- **The audit checks before it shows, and does not write `docs/NEXT_STEPS.md`**: `/kaizen-audit-knowledge` checks the claims that decide a choice against the files before it presents a report, and shows an overturned claim as overturned. It hands the filing text of what is not carried out to `/kaizen-update-docs`, the only writer of `docs/NEXT_STEPS.md`. A correction to a lesson of another project is a line in the audit log keyed by ``→ project `<id>` ``; the two commands and the two log templates carry that key in the same form. Details: `docs/DESIGN_PRINCIPLES.md § Knowledge Quality: Accumulation and Pruning`. Enforced by `tests/test_audit_flow.sh`.
- **A verbatim move proves itself, and only `meta/archive/` is frozen**: `framework/bin/kaizen-split-section.py` and `framework/bin/kaizen-rotate-ledger.py` default to a dry run, and write only after the two resulting files give back the original byte for byte. Both borrow the reader of fences and headings (`kaizen-check-refs.py`) instead of writing a second one. The trigger and the origin of a rotation have to be those of `kaizen-check-knowledge.sh`; a test compares them. `meta/archive/` — the directory beside the ledger, not any directory called `archive/` — is left out of the mechanical check, the reference check and the commit gate; the audit still reads the rejection tags from it. Details: `docs/DESIGN_PRINCIPLES.md § Knowledge Quality: Accumulation and Pruning`. Enforced by `tests/lint_framework.sh` (`heading-reader`), `tests/test_split_section.sh`, and `tests/test_rotate_ledger.sh`.
- **A rejection rests on a record, and on the reason in it**: `/kaizen-suggest-next` says "rejected" or "deferred" only of what a record shows (the design decisions in `docs/PROJECT_SUMMARY.md`, `docs/LEARNINGS.md`, `docs/NEXT_STEPS.md`, an issue), never of what the conversation suggests; a record with no reason, or with a condition to revisit, is a deferral. The sections for what was held back and for what was read are written even when they are empty. `/kaizen-update-docs` proposes a decision for the design decisions or `CLAUDE.md` only with its reason and scope. Details: `docs/DESIGN_PRINCIPLES.md § Separation of Suggestion and Decision`. Enforced by `tests/test_suggest_next.sh` and `tests/test_update_docs_flow.sh`.
- **Subagents do not read the main flow**: Never point an agent definition at `SKILL.md` (the main agent's flow): what subagents read goes into a supporting file such as `CRITERIA.md`, with section references written as `` `path § Heading` `` so they can be checked. The words for where a finding goes (要熟考, NEXT_STEPS) stay out of `CRITERIA.md`, the agent definitions, and the sections of `SKILL.md` from the preparation to Step 3, because a subagent that reads the routing judges toward it. The one exception — a payload that names a step of the flow itself — is written once, in `CRITERIA.md`. Details: `docs/DESIGN_PRINCIPLES.md § Context Separation for Independent Verification`. Enforced for reflect-learning by `tests/test_reflect_structure.sh`.
- **No runtime dependencies**: Pure Claude Code skills/commands/knowledge files — no npm, pip, or binary installs. python3 is an optional dependency (standard library only): a script that needs it lives in `framework/bin/`, and its callers print a note and skip the step when python3 is absent. `gh` is optional in the same way: `/kaizen-suggest-next` uses it to read issues, and notes the fact and goes on when `gh` is absent or the project keeps no issues; the commit skill uses it to merge a pull request the user asked for, and leaves the merge to the user when it is absent.
- **Nothing private in what is published**: An issue, a pull request, a commit message, and a file in this repository never carry an absolute path, the name of a company or of a private repository, or a file of the developer's private `knowledge/` or auto memory. Search the diff and the text for those names before publishing, and try the search on a word that is there first — a search that cannot hit proves nothing.
- **No positional variables in command/skill bodies**: Claude Code rewrites `$0`, `$1`, … in a command or `SKILL.md` body when it is invoked with arguments. Receive arguments via `$ARGUMENTS` only, and move shell snippets that need positional variables (e.g. awk field references) into `framework/bin/` scripts. Enforced by `tests/lint_framework.sh` (run from `tests/run_all.sh`), together with frontmatter validity, the `kaizen-` prefix, and the file-size limits.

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
