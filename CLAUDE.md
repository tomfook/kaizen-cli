## Instructions for Claude Code

- Respond in the user's language.
- When the user omits the year from a date (e.g., "March 5"), interpret it as the current year. Determine the year dynamically at runtime and always verify when writing dates.

# Kaizen-CLI Repository

This is the Kaizen-CLI open source project — a knowledge-accumulating workflow framework for Claude Code.

## Project Structure

- `docs/` — Methodology documentation (CONCEPT, DESIGN_PRINCIPLES, QUICKSTART, CUSTOMIZATION)
- `docs/internal/` — Development-only documents (.gitignore, not published).
- `docs/NEXT_STEPS.md` — Inbox for what is not decided yet (deliberate items from reflect, observations). Work that has been decided on is a GitHub issue (the backlog of planned improvements is tracking issue #42); once an item is filed there, `/kaizen-update-docs` removes it here.
- `framework/` — Copy-and-use template set (templates/, .claude/commands/, .claude/skills/, .claude/agents/, bin/)
- `examples/` — Domain-specific examples (data-analysis, web-development)
- `tests/` — Shell tests and the static lint of distributed files (`bash tests/run_all.sh`; also run by CI on Ubuntu and macOS)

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
- **A supporting file is read only when `SKILL.md` says when**: A step that only some changes need goes into a supporting file of the skill, and its reading condition goes into a table in `SKILL.md` — a section without a condition there is never read. A rule that says what a tool does (git takes a path given to `commit` from the work tree, a rename needs both paths, a merge in progress takes no paths) is reproduced by a test in a throwaway repository before it is distributed; one sentence carried over without a test did not reproduce. Enforced for the commit skill by `tests/test_commit_skill.sh`, and for the editing skill by `tests/test_editing_skill.sh` (every supporting file has a row in the table and every row a file, every pointer to `RATIONALE.md` lands on a section, and the skeleton stays under 150 lines and 9,500 bytes — bytes are the axis that counts, since a checklist line is long).
- **`knowledge/projects/` is derived**: Only `framework/bin/kaizen-registry.sh` writes there (`register` copies a project's docs, `sync-index` regenerates `INDEX.md`). Never instruct a hand edit of an INDEX row or a manual copy of a mirror.
- **One search for "is it already written"**: A step that asks whether something is already in `knowledge/` calls `framework/bin/kaizen-search-knowledge.sh` and points at `.claude/skills/kaizen-reflect-learning/CRITERIA.md` for how to read a zero. Never write a `grep -r` recipe for `knowledge/` into a command, skill, or agent body — a search that does not follow the symlink and a search that failed both print nothing, the same as "not written". Enforced by `tests/test_search_knowledge.sh`.
- **One reader for the `docs/LEARNINGS.md` markers**: The promotion candidate lines and the inventory lines are read by `framework/bin/kaizen-learnings-inventory.sh`, by the label at the start of a list item outside code fences. Never write a `grep` recipe for a label into a command, skill, or agent body — it also hits the example in the entry format and every sentence that mentions the word. Do not add an H3 heading that is not an entry to the LEARNINGS templates: an entry is a `### ` heading outside code fences. The registry does not count by itself (it takes the `entries=` line of that script, and a count that could not be had is not zero), and the auditor splits a mirror by the same headings. Enforced by `tests/test_learnings_inventory.sh`, `tests/test_registry.sh`, and `tests/test_reflect_structure.sh`.
- **One count per thing**: `/kaizen-update-docs` takes its numbers from one run of `framework/bin/kaizen-docs-inventory.sh`. That script does not count the entries of `docs/LEARNINGS.md` itself (it prints the block of `kaizen-learnings-inventory.sh` unchanged), does not search `knowledge/`, and does not read the registry — each has its own script, and a second count drifts from the first. What `read_all=` counts (`CLAUDE.md` and the files directly under `docs/`) is what Step 1 of the command reads in full; a subdirectory (`docs_subdir:`) is outside it and is read only when the work touched it — change the script and the command together. "Not counted" (`not-given`, `no-dir`, `unknown`, `incomplete`) is never printed as zero. Enforced by `tests/test_docs_inventory.sh`.
- **The reference check after an edit borrows its readers**: `framework/bin/kaizen-ref-grep.py` (run by `/kaizen-update-docs` after its edits and by the commit checklist) reads headings, code fences, and pointer lines with the functions of `kaizen-check-refs.py`, leaves the search of `knowledge/` to `kaizen-search-knowledge.sh`, and does not read the marker labels of `docs/LEARNINGS.md`. A new direction follows the same rule: no second reader of something a script already reads. It returns hits, never a verdict — the rules for reading them live in one place, the section "参照チェックの読み方" of the command. What every run does after an edit is a step, not one of those rules: re-reading a section that was partly rewritten is in Step 4, with a line in the final report, because the section with the rules is opened only when the script prints hits. Where the script cannot run (outside git, no python3), Step 4 names what stands in for it (`kaizen-search-knowledge.sh --also .` for the names the edit removed — `--also docs` leaves out `CLAUDE.md`) and the report line says the check did not run; the `note=` of the script names the same command. Enforced by `tests/test_ref_grep.sh` and `tests/test_update_docs_flow.sh`.
- **An approval names what it covers, and the commit comes last**: A proposal of `/kaizen-update-docs` ends with the range of the approval (the edits, the registry sync, the commit of the project's changes with its files named) and lists memory deletions and bulk rewrites apart. A push is in no approval. The commit is Step 7, after the registry sync: the commit checklist asks `kaizen-registry.sh status` whether what is committed has been mirrored, so a commit placed before the sync reports drift every time. Enforced by `tests/test_update_docs_flow.sh`.
- **A memory is deleted only after its rule is read at the start**: In the memory inventory of `/kaizen-update-docs`, a rule or instruction that has to hold in every session gets one line in `CLAUDE.md` that states the rule itself, and its memory is deleted only after that line is written; without the line the memory stays. A file in `docs/` or `knowledge/` is not read at the start of a session, so a rule moved only there stops being in force and nothing reports it. The branch is written in full in the command (a change to a template does not reach an existing knowledge directory), and cutting `CLAUDE.md` down never moves such a line out. Enforced by `tests/test_update_docs_flow.sh`.
- **The mechanical check says whether it judged**: `framework/bin/kaizen-check-knowledge.sh` exits 0 when every section ran, 1 on a bad environment or arguments, and 2 when a section could not be judged; its last line says the same, and findings are read from the output, never from the exit code. A section that did not run prints "not run", never "none". Dates come from git or from the footer line, never both in one run. `$KAIZEN_KNOWLEDGE_DIR` is the parent of the registries, so the audit ledger is looked for per registry (`<registry>/meta/AUDIT_HISTORY.md`) and paths are printed from that parent — run the script on a real knowledge directory once, not only on fixtures. Enforced by `tests/test_kaizen_check.sh`.
- **The audit checks before it shows, and does not write `docs/NEXT_STEPS.md`**: `/kaizen-audit-knowledge` checks the claims that decide a choice against the files before it presents a report, and shows an overturned claim as overturned. A proposal that is not carried out is recorded with its tracking place, and the filing text is handed to `/kaizen-update-docs` — the only writer of `docs/NEXT_STEPS.md`. Enforced by `tests/test_audit_flow.sh`.
- **A verbatim move proves itself, and only `meta/archive/` is frozen**: `framework/bin/kaizen-split-section.py` (sections into a new file) and `framework/bin/kaizen-rotate-ledger.py` (old entries of the audit ledger into `meta/archive/`) write only after the two resulting files give back the original byte for byte, and with `--apply` they check again on what was read back; the default is a dry run. The split borrows fences, headings and normalization from `kaizen-check-refs.py`; the rotation uses the trigger and the origin of `kaizen-check-knowledge.sh` (one constant in two scripts, pinned by a test) and does not assume the order of the entries. `meta/archive/` — the directory beside the ledger, not any directory called `archive/` — is left out of the mechanical check, the reference check and the commit gate; the audit still reads the rejection tags from it. Enforced by `tests/test_split_section.sh` and `tests/test_rotate_ledger.sh`.
- **A rejection rests on a record**: The re-proposal guard of `/kaizen-suggest-next` says "rejected or deferred" only of what a record shows (the design decisions in `docs/PROJECT_SUMMARY.md`, `docs/LEARNINGS.md`, `docs/NEXT_STEPS.md`, an issue), never of what the conversation suggests — an item nobody picked is not a rejection. Step 1 and Step 2.5 of the command name the records with the same words, and the section for what was held back is written even when it is empty. Enforced by `tests/test_suggest_next.sh`.
- **Subagents do not read the main flow**: A workflow that needs a file only its subagents read is a skill directory (`SKILL.md` = main agent's flow, a supporting file such as `CRITERIA.md` = what the subagents read). Never point an agent definition at `SKILL.md`, and write section references into the supporting file as `` `path § Heading` `` so they can be checked. Routing belongs to the main flow as well: the words for where a finding goes (要熟考, NEXT_STEPS) stay out of `CRITERIA.md` and the agent definitions, because a subagent that reads the routing judges toward it. Enforced for reflect-learning by `tests/test_reflect_structure.sh`.
- **No runtime dependencies**: Pure Claude Code skills/commands/knowledge files — no npm, pip, or binary installs. python3 is an optional dependency (standard library only): a script that needs it lives in `framework/bin/`, and its callers print a note and skip the step when python3 is absent. `gh` is optional in the same way: only `/kaizen-suggest-next` uses it, to read issues, and it notes the fact and goes on when `gh` is absent or the project keeps no issues.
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
- **[knowledge/meta/INDEX.md](./knowledge/meta/INDEX.md)** — Find documents by what you want to do

### Kaizen-CLI Workflow
- `/kaizen-suggest-next` — Get suggestions for next steps
- `/kaizen-reflect-learning` — Record learnings to knowledge files
- `/kaizen-update-docs` — Update project documents (including PROJECT_SUMMARY sync)
- `/kaizen-unregister-project` — Remove a project from the registry
- `/kaizen-audit-knowledge` — Audit knowledge files for redundancy/quality and surface cross-project lessons ready for promotion to shared `knowledge/`
