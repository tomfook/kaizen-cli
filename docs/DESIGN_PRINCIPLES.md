# Design Principles

A collection of principles underpinning the design of Kaizen-CLI. This document covers the criteria for system architecture decisions and patterns for knowledge management.

---

## System Architecture

### Separation of Distribution and Accumulation

**The kaizen-cli repository is distribution-only (read-only). User knowledge is accumulated elsewhere.**

```
$KAIZEN_CLI_DIR (= kaizen-cli/)  <- Distribution. Safely updatable via git pull
  framework/
    bin/                           <- Helper shell scripts for mechanical processing
    .claude/commands/              <- Symlinked into each project by kaizen-init-project
    .claude/skills/                <- Symlinked into each project by kaizen-init-project
    .claude/agents/                <- Symlinked into each project by kaizen-init-project
    templates/{en,ja}/             <- Locale-separated templates (selected per registry)

$KAIZEN_KNOWLEDGE_DIR/             <- Where user knowledge is accumulated
  default/                         <- Default registry
    meta/                          <- Operational guidelines
    projects/                      <- Project registry
      INDEX.md                     <- Metadata table (auto-synced)
      details/                     <- Full project summaries (auto-synced)
      learnings/                   <- Copies of each project's LEARNINGS.md (auto-synced)
    (domain-specific files)        <- Destination for reflect-learning output
  work/                            <- Additional registry (user-created)
    meta/
    projects/
```

This separation ensures:
- Running `git pull` to update the framework never conflicts with user knowledge
- Clear distinction between kaizen-cli templates and user-accumulated knowledge
- Environment variables connect the two:
  - `$KAIZEN_CLI_DIR`: Root of the kaizen-cli repository (auto-detected by setup.sh). Used during setup and project initialization to locate templates and skills
  - `$KAIZEN_KNOWLEDGE_DIR`: User's shared knowledge directory. Referenced at runtime via symlinks from each project
- `setup.sh --force` only updates env vars and symlinks — never overwrites knowledge files, preserving accumulated user data
- `kaizen-init-project` is installed as a global skill (`~/.claude/skills/`) by setup.sh, because it must be available before any project is initialized. All other kaizen commands are project-local, created by `kaizen-init-project`
- A workflow step is a single file under `commands/` until it needs a second file that only some readers, or only some runs, should read; then it becomes a directory under `skills/` (`/kaizen-reflect-learning` is one: `SKILL.md` for the main agent, `CRITERIA.md` for its subagents; so is `/kaizen-update-docs`: `SKILL.md` for every run, `CASES.md` and `REF_CHECK.md` for the runs that meet a condition). Either way it is run as `/kaizen-<name>`
- **A supporting file is read only when `SKILL.md` says when.** The reading condition of each supporting file or section is a row of a table in `SKILL.md`; without a row nobody is told to read it, and nothing fails at runtime. For every skill, the lint of this repository reports a supporting file that no such row and no agent definition names. The tests of the commit skill, the editing skill, and `/kaizen-update-docs` compare the rows with the files and sections in both directions, and hold the skeleton of the editing skill under 150 lines and 9,500 bytes (bytes are the axis that counts, since a checklist line is long)
- **What a skill says about a tool is reproduced before it is distributed.** A statement such as "git takes a path given to `commit` from the work tree" or "a merge in progress takes no paths" is run in a throwaway repository first, and the run is kept as a test. One sentence that had been carried over without a run did not reproduce

### Cross-Project Sharing via Symlinks

**knowledge/ uses symlinks so all projects sharing a registry reference the same underlying data.**

```
Project A                       Project B                      Project C
├── knowledge/ ─┐              ├── knowledge/ ─┐              ├── knowledge/ ─┐
│               │              │               │              │               │
│               ▼              │               ▼              │               ▼
│     ┌────────────────┐      │   ┌────────────────┐         │
│     │ default/       │      │   │ work/          │         │
│     │ (shared)       │      │   │ (shared)       │         │
│     └────────────────┘      │   └────────────────┘         │
│     └─────────────── $KAIZEN_KNOWLEDGE_DIR ────────────────┘
```

- **Instant propagation**: Editing knowledge/ in one project is immediately reflected across all projects in the same registry
- **No copying needed**: No file copying or synchronization mechanism required
- **Registry isolation**: Projects sharing a registry share knowledge. Projects on different registries are completely isolated
- **Registries are subdirectories**: A registry is simply a subdirectory of `$KAIZEN_KNOWLEDGE_DIR` — no configuration file is needed. Directory existence defines a registry
- skills/ also uses symlinks (per individual skill, to allow coexistence with user-defined skills)
- **Link drift is detected, not auto-repaired**: Per-item links do not follow items added, renamed, or removed in the distribution, and Claude Code reports neither a missing command nor a dangling agent link. `kaizen-init.sh check-links` reports missing and dangling links (`/kaizen-suggest-next` and `/kaizen-audit-knowledge` run it first); `sync-links` repairs them when the user runs it — directly, or through `/kaizen-init-project`, which in an initialized project asks nothing and writes nothing but these links (it also reports links that `.gitignore` does not cover). That skill is linked globally, so it can be called even where the project's own links are out of date; a sync command distributed per project could not be found until after the sync. A copy placed under a distributed name is a customization and is left untouched
- **Registry selection**: an initialization that starts from the questions prompts for the registry every time (even if only one exists), allowing users to create new registries without leaving Claude Code. A run that only syncs the links, and one that restores the project files from the mirrors, does not ask: the `knowledge/` link already names the registry
- **Initialization does not replace the last copy**: where `docs/PROJECT_SUMMARY.md` is gone and the registry still has its mirror, `/kaizen-init-project` asks before it writes anything — restore the project files from the mirrors (no other questions about the project), or start new and lose them. `register` cannot catch this: by then a file made from the template is there, and a committed mirror is overwritten without a word. The check is the `source_lost=` line of `kaizen-registry.sh status`; it knows only the directory name, so a project registered under another id is asked about once its id is entered. `source_lost=unknown` means that a place could not be read, so whether a mirror is left is not known; initialization ends there instead of going on as if there were none
- **Initialization does not replace a hand-written row without asking**: a registry that was maintained by hand can have a row in `projects/INDEX.md` for a project that has no mirror. The first registration of that id makes the mirror, and the row is rebuilt from it — from the template, that is status `planning` and no keywords. `/kaizen-init-project` therefore shows the row before it writes anything and asks whether to carry it over. The values go through the frontmatter of `docs/PROJECT_SUMMARY.md`, never into the table. The row is read by `kaizen-registry.sh lookup`, with the same table reader as `sync-index`. `sync-index` itself does not warn: by the time it runs the mirror is there, and it cannot tell this row from any other update
- **Initialization asks only where there is something to decide**: an existing `CLAUDE.md` that already has the two sections the skill would append (in either language) is left as it is, without the choice between append, overwrite, and skip
- **A project's repository has to make sense without `knowledge/`**: the links hold machine-specific paths and point at private knowledge, so they are not committed, while the files that mention `knowledge/` are. The templates therefore say what `knowledge/` is and that it is missing on purpose, a committed file states the point itself and adds the reference as a supplement, and a promoted lesson keeps its body or is deleted as a whole. The explanation in `CLAUDE.md` stands in the reference section because that section also reaches an existing `CLAUDE.md` (it is one of the two that initialization appends)
- **git is asked whether the links are ignored**: `kaizen-init.sh check-ignore` does not compare the text of `.gitignore`. `/knowledge/` looks right and does not match a symlink, and one broad line can cover several of ours. `add-ignore` appends only the missing lines, after the user agreed, together with a `!` line for each customized copy the new pattern would hide. In an initialized project the check only reports, because that run promises to ask nothing and to write nothing but links
- **Per-registry language**: Each registry stores its language in `$REGISTRY_DIR/.lang` (`en` or `ja`). Templates under `framework/templates/{en,ja}/` are selected accordingly. Default: `en`

**Caveats**:
- Run `git rm` in the actual directory (`git -C knowledge rm <path>`), not through symlinks
- **Commits name their files**: the knowledge repository is shared by every project and every session, so a commit there must not take along what another session left unfinished. The commands commit through `kaizen-knowledge-commit.sh`, which stages and commits only the paths it is given, lists the other uncommitted changes without touching them, and checks the references in the lines being committed. After the commit it lists every commit that is not pushed yet, those of other sessions included, because a push sends all of them. It compares with the last fetch or push, and where there is nothing to compare with it says so instead of printing zero. `git add -A` and a commit without paths are not used in the knowledge repository. The commit skill (`kaizen-committing-project`) holds a project's own repository to the same rule: another session of the same project may have staged something, so the commit carries `-- <paths>`, what was staged is listed and read before the message is written, and the subject is read back after the commit. Secrets are looked for twice: by file name before anything is staged, and after staging by a search of the added lines for example words. The search does not replace reading the staged diff — a value under a shortened name or inside a URL is not found, and a binary file does not appear in its output at all. A file with long lines is read as a diff by character, because a line diff shows a whole Japanese paragraph as old and new for one changed word. Reading the section in full instead would hide what was left in the file from before. A change of line breaks alone has no mark in that diff, so a hunk without one is read in the ordinary diff. What only some changes need (a rename, a file taken out of tracking, a commit that is split) is in the skill's supporting file `COMMIT_CASES.md`, and a table in `SKILL.md` says when to read which section. A merge commit is the one commit the checklist is not applied to: the checklist belongs to the commits it brings in, each at the time it is made, and its message is the one git writes. Its section in the supporting file is there for the merge that stops on a conflict — git refuses a commit with paths while a merge is in progress, so the commit that concludes it takes everything that is staged, and what is staged is compared with what the other branch changed first. A staged file that came neither from the other branch nor from the resolution is reported, and the merge is neither concluded nor aborted: `git merge --abort` would erase that change. Two things can be checked only on the merge itself. The result of a resolved conflict has passed the tests of neither branch, so they run before the merge is concluded; and documents that came in leave the registry copies stale, so the drift is looked at, and synced, after the merge. A pull request is merged on GitHub, out of sight of the working tree, so its steps tie the merge to what was tested: `gh pr merge` is given the tested commit and refuses any other head, and the tree of the result is compared with the tree of that commit. They differ when the base had moved on, and then the tests run once more. "No checks reported" is not read as a pass
- **One way to ask "is it already written?"**: a search of `knowledge/` returns nothing when it does not follow the symlink, when it looks at `knowledge/` alone, and when the search itself fails. All three look the same as "not written", and the learning is then added a second time. Every step that asks the question (reflect, update-docs, suggest-next, the learning audit) calls `kaizen-search-knowledge.sh`. It walks the real paths of the knowledge directory (without the registry mirror `projects/`) and of the framework's skills, commands, and agents, names what it could not scan, and exits non-zero when the search did not run. The paths it prints open as they are, a framework file through the project's own link (`.claude/...`) where there is one: a list of what to read is of no use when its paths have to be translated first. Zero hits is still not proof of absence; the other causes are listed in the reflect criteria (`CRITERIA.md`). A hit is not an answer either: the script lists every section with a hit under `[R]`, with a count that no limit cuts, and `/kaizen-update-docs` holds what it read against that count
- Do not create backup files inside knowledge/ (it affects all projects in the same registry)

### Separation of Project-Specific and Cross-Project Knowledge

**Project-specific information and knowledge useful across projects belong in different places.**

| Nature of Information | Location | Examples |
|----------------------|----------|----------|
| Project-specific | CLAUDE.md, docs/ | Project purpose, tech stack, design decisions |
| Cross-project | knowledge/ | Technical insights, pitfall records, domain knowledge |

Do not write project-specific information in knowledge/. When in doubt, apply these three tests:

1. Would this be useful in other projects?
2. Will this still be valid a year from now?
3. Can this be generalized by removing the project name?

If all three are Yes → add it to knowledge/.

### Separation of Suggestion and Decision

**Kaizen-CLI suggests. The user decides.**

- suggest-next **suggests** next actions. The user chooses what to execute. What it held back is shown as well, each with the rule that held it and what would release it, so that "considered and left out" can be told from "never considered". It calls something rejected only when a record says so and gives the reason (the project's docs or an issue) — an item nobody picked is not a rejection, and neither is one that was put off. A list of issues that is as long as its limit was cut, and is asked again with a higher one: an issue that was cut off looks the same as one that does not exist. Closed issues are listed together with the reason they were closed, in one call, and not filtered by it: a filter with a misspelled value answers zero without an error, and a reason that took one more call per issue was skipped. The step that collects the context and the step that checks a candidate name the same records in the same words, so that neither rests on something the other does not count
- **What was not read is part of the output.** A verdict of "nothing is written about this" holds only for the sections that were read, and a skipped one leaves no trace. So suggest-next ends with the range it read: the sections with a hit against the count the search printed, the other projects read in full, in part, or not at all, and the sources it could not read. The summaries of other projects are read on one condition — a proposal touches another project — and in full: a run that quietly read a part of them looked like one that had read them all
- **A run without a conversation starts from what was changed last.** In a new session suggest-next takes the uncommitted changes and the latest commits as the work of the session, and says so. The rule for choosing is not loosened with it: being listed in `docs/NEXT_STEPS.md` or in an issue is not a reason to propose an item, or the same items would come up on every run
- **The two tracks are guarded differently.** Every candidate for an action is checked against the records, whatever kind it is. A speculative idea is not, not even against the rejections: it is recorded nowhere and costs nothing to ignore. The price is that a rejected idea can come back as a speculative one; it meets the check when the user picks it up
- reflect-learning **extracts and presents** insights. Updates to knowledge/ require user approval
- Skills provide **checklists and guidelines**. They do not auto-execute tasks

**A decision is provisional until its reason and its scope are written and the user has approved it.** A record is read more often than it is written, and each reader sees the sentence, not the circumstances. Without its reason, a one-time choice cannot be told from a rule; without its scope, it is applied wherever it seems to fit. This repository had a case: "800 lines per file" was meant for the Markdown that Claude reads, the scope was not written, and it was applied to scripts as well until it was corrected. So the two kinds are kept apart:

| | Provisional (the default) | Precedent |
|---|---|---|
| **What is written** | Scope, and what would reopen it | Reason and scope |
| **Where** | Where it was made (a code comment, a pull request, an issue); postponed work goes to `## Deferred` in `docs/NEXT_STEPS.md` | `docs/decisions/` (the original; the design decisions in `docs/PROJECT_SUMMARY.md` are a summary of it), `CLAUDE.md`, `knowledge/` |
| **How it is read** | Decided again on the spot, not cited as a ground | Followed; a deviation states why |

- **Kept apart by place, not by label.** A label is lost when the sentence is copied, and `docs/PROJECT_SUMMARY.md` is copied to the registry, where other projects read it. `/kaizen-update-docs` therefore gives no number to a decision whose reason or scope cannot be written, does not propose it for the design decisions or `CLAUDE.md`, and names the place for a provisional one instead. A standing instruction from the user is a reason in itself; its scope is what the user said, no wider
- **A decision has an original and a line in the summary, and is named by its number.** A summary that is also the original cannot be cut: every line taken out is information lost, so it only grows (the `docs/PROJECT_SUMMARY.md` of one project reached 175,748 bytes, 70% of it decisions). So the original is a file of its own, `docs/decisions/D12.md`, and `docs/PROJECT_SUMMARY.md` has one line for each decision that is in force and holds for the whole project. A line that has an original may be cut at any time. A decision that is not listed there may still exist, so `/kaizen-suggest-next` searches the originals as well. `docs/decisions/` is a subdirectory, which keeps it out of what every run reads in full
- **An original is not rewritten.** A changed decision is written in full under a new number, and one line, "Replaced by D15", is added right below the heading of the old one, so that the old number leads to what holds now. An original has no subheadings: a search has its reader open only the section that was hit, and a hit below a subheading does not show that line. A section of another document is named by its heading in quotation marks, not as a `§` reference, so that a later rename leaves no `MISS` that nobody may fix. Leaving `docs/decisions/` out of the reference check was not taken: a slip made while writing would not show either
- **The number of a decision does not go away, so anything may point at it.** An `N12` of `docs/NEXT_STEPS.md` leads nowhere once the item is done; a `D12` may stand in `CLAUDE.md`, in other docs, and in a code comment. `kaizen-docs-inventory.sh` takes the next number from the file names and from the git history of all branches, because a number taken on a branch that is not merged yet is in no file here. If two branches take the same one anyway, the files have the same name, and the merge stops on the conflict. The script also lists where the summary and the originals disagree: a number without an original, and a replaced decision that is still in the summary
- **Being cited often, or having always been done that way, does not make a precedent.** The same holds for a rejection: however many times an item was passed over, it becomes a rejection when the user decides so with a reason. The audit works the same way: from the third time a candidate is shown, the user may confirm its rejection, and the reason is recorded
- **An item that was put off can come back.** `/kaizen-suggest-next` holds it back while the condition to revisit it has not occurred. Once it has, or when none was written, the item may be proposed with the earlier record beside it — if it ties in with the work of the session, as for any other proposal, so that the same items do not fill every run
- **Existing records are not sorted or numbered in bulk.** A number looks like authority, also on a decision that never had a reason. When one is read, its reason decides: with a reason, check that it still holds and follow it; without one, treat it as provisional. The rules in `CLAUDE.md` are the exception: they are followed either way, and leave only through the review below ("Rules in CLAUDE.md")

### Context Separation for Independent Verification

**Self-check within the same LLM context does not work. Use subagent separation for verification.**

When an LLM verifies its own judgment in the same context, confirmation bias prevents it from overturning its original conclusion — the result is "I checked again and my answer is still correct." This is not a prompt engineering problem; it is an inherent limitation of in-context self-review.

The solution is **context separation**: delegate verification to a separate subagent that receives only facts and verdicts, not the original reasoning process.

```
[Main agent]  writes the fact payload from the conversation
      │        (subagents cannot see the conversation)
      │
      ├── payload, verbatim ──────────────────────┐
      ▼                                           ▼
[Reflector Agent]                          [Verifier Agent]
  Reads CRITERIA.md                          Reads CRITERIA.md
  Applies the criteria                       Receives ONLY:
  Returns proposals,                         - The payload, as the main
  verdicts, and reasons                        agent wrote it
      │                                      - Verdicts (pass/fail, no reasons)
      ▼                                      Does NOT receive:
[Main agent]  keeps the reasons,             - Reflector's reasoning
  passes the verdicts on ─────────────────▶  - Rejection rationales
                                             - A summary of the facts
                                               in the reflector's words
```

- **reflect-learning** uses this pattern: `kaizen-learning-reflector` (analysis) + `kaizen-learning-verifier` (independent re-judgment)
- The verifier runs on a different model (`model: sonnet`) to provide model diversity for Opus users while keeping costs lower
- The main agent is responsible for **information separation** — stripping the reflector's reasoning before passing to the verifier
- **The facts do not pass through the reflector.** Both subagents get the payload the main agent wrote. If the verifier were given the reflector's summary instead, a fact the reflector dropped would be invisible to the verifier too, and the two would share the same blind spot. A fact found after the reflector was started is appended to the payload; the original text is not rewritten. A long payload is written to a file outside the project and both subagents get its path, so that a second call receives the same input; the file holds the payload only, because the verifier reads all of it, and the verdicts go into the prompt
- **The subagents read the criteria, not the flow.** The skill is two files: `SKILL.md` holds the main agent's steps and its table for routing a disputed finding, and `CRITERIA.md` holds what the judgment is made on (what a record is for, the extraction categories, where and how to write). Both subagents read `CRITERIA.md` only. A verifier that reads how the main agent will route a disagreement tends to judge toward that routing, which is not an independent verdict. One exception: when the step that was not followed belongs to this flow, the subagent has to see it to judge it, so it extracts that one section. The steps from the routing on stay closed even then; the main agent reads those itself and says that the reading was not checked independently
- When reflector and verifier disagree, both views are presented to the user for final judgment
- **The criteria state a purpose, not a rule keyed on failure.** A record is kept when having it written will save time or prevent a mistake next time. "Every failure is recorded" was the earlier rule; it also passed lessons that were already written and had simply not reached the work, and those are not fixed by writing more. What the rule protected is kept in another form: the reflector must place each failure and each correction under "keep" or "set aside, with a reason", and the verifier sends back any "already written, so nothing to do"
- **Not every proposal is written at once.** A lesson that recurred although it was already written, or a proposal that adds a script or makes a step mandatory, is not written to `knowledge/` on the spot. The main agent drafts an entry for the project's `docs/NEXT_STEPS.md` and `/kaizen-update-docs` files it, so that existing implementations and earlier decisions are checked first. When in doubt, a proposal goes to this lane: a wrong call here costs a delay, while a wrong call the other way is a wrong record in the knowledge every project reads
- **A cause is written only after it is isolated.** "Changing X fixed it" is a derived claim whenever more than one thing changed. Without one rerun that changes X alone, the record states the symptom and everything that changed, and no cause
- **Steps that were not followed are part of the payload.** The main agent lists where it left the procedure of a skill or command it invoked — an item it skipped, a check it added, a step it rewrote, a guard it went around — one kind at a time, because a deviation that is not asked for is not reported. Each one says that either the procedure or the work needs fixing. A fault in a procedure is not written to `knowledge/` (skills are static, and a note there does not change the step): it goes to the same lane as above, as a report to the kaizen-cli repository for a distributed file or as a proposed fix for the project's own skill

---

## Knowledge Management Patterns

Patterns for maintaining the structure and quality of knowledge/ files. For operational details, see `knowledge/meta/DOCUMENTATION_GUIDELINES.md`.

### SSOT (Single Source of Truth)

**Write the same information in only one place. Link to it from everywhere else.**

Since knowledge/ is shared across all projects, duplicated information leads to confusion.

- Write detailed explanations in only one file
- From other files, use reference links: `> Details: [filename § Section](./filename.md#anchor)`
- When referencing knowledge/ from skills/, use project-root-relative paths (relative paths break in symlinked environments)

### INDEX Reverse-Lookup Pattern

**Navigate instantly from "what you want to do" to "which file to read."**

Place an INDEX.md in each subdirectory of knowledge/. An INDEX.md is not a table of contents — it is a **task dispatcher**.

- The "find by what you want to do" table is the most important element. Look up by task, not by filename
- Each entry links to a specific section (not an entire file)
- File listings include line counts
- Keep INDEX.md itself under 100 lines

> Standard structure template: `knowledge/meta/INDEX.md`

### File Size Management (800-Line Rule)

**Keep each file under 800 lines. Consider review when a file exceeds 600 lines.**

Bytes are a second axis (a warning at 60KB, the limit at 100KB): a dense file is too large to read in one go while its line count is still inside these limits. The audit reports both — see "Knowledge Quality: Accumulation and Pruning" below.

Improvement priorities:
1. **First priority**: Review and reduce content (remove duplicates, trim redundant examples)
2. **Second priority**: Split files (only if still over 600 lines after review)

**Prohibited**: Deleting information without confirming it has been relocated. Always relocate before deleting.

Keep CLAUDE.md under 200 lines and 12,000 bytes as a guideline. If it exceeds 300 lines or 18,000 bytes, move details to docs/. The heavier of the two axes decides. The byte marks are not those of `knowledge/`, which say what fits in one read: CLAUDE.md is loaded in full at the start of every session, so its marks are the line marks converted at 60 bytes a line (a CLAUDE.md with one short statement per line measured 42 to 56). See "Rules in CLAUDE.md: Shorten, Remove, Keep" below for what to do with the rules.

> Detailed rules: `knowledge/meta/DOCUMENTATION_GUIDELINES.md`

### Lesson Lifecycle

**Lessons are not permanent. They graduate, go stale, or get internalized.**

`docs/LEARNINGS.md` captures project-specific lessons (failures, constraints, pitfalls). `/kaizen-update-docs` periodically reviews them:

| State | Criteria | Action |
|-------|----------|--------|
| **Graduated** | The lesson has been promoted to `knowledge/` | Remove entry |
| **Stale** | The constraint no longer applies (library update, spec change, etc.) | Remove entry |
| **Internalized** | The lesson is already embedded in the design/code | Remove entry |

This lifecycle prevents lessons from accumulating indefinitely and ensures each entry remains actionable. General patterns flow upward to `knowledge/` via `/kaizen-reflect-learning`, while project-specific lessons stay in `docs/LEARNINGS.md` until they are no longer relevant.

**What the inventory finds has to outlive the run that found it.** Reflect reads the conversation of its own run, so a lesson the inventory judged to be cross-project used to be lost unless reflect happened to follow in the same session. `/kaizen-update-docs` now writes a `- **Promotion candidate**:` line on the entry, and `/kaizen-reflect-learning` puts every such line into its payload. An inventory with an open candidate is not finished: each candidate is handed to reflect, deferred with the condition that brings it back, or withdrawn. Reflect still writes only `knowledge/`; the marker is rewritten by the next inventory, which finds the lesson in `knowledge/` and turns the line into the `- **Promoted**:` marker.

**How far an inventory looks is decided by what changed, not by how recently it ran.** Whether a lesson has graduated is a comparison with `knowledge/`, so the verdict is stale as soon as `knowledge/` changes — which is nearly every session — and "nothing last time, so nothing now" is never a valid shortcut. Each inventory leaves one line with the commit of the knowledge repository it compared against. The next one re-judges graduation only for the entries that the files changed since that commit could cover, and judges everything when the commit is missing, the directory is not a git repository, or half of the files have changed. Which entries those are is decided from the diff of each changed file since that commit, read by the heading the changed lines stand under, not from the file names, which do not say what changed; a listed file whose diff is empty is a new file that git does not track yet, and it is read whole. If the knowledge repository moves while the command runs (another session commits to it), the line keeps the commit the comparison started from: a commit that nobody compared, written there, would take its changes out of the next scope. A second inventory on the same day rewrites the line, and the line then stands for the day: the graduated entries of each run are added up, with the count of each run beside the total, because an entry that graduated is gone from the file and nothing else in it would show the first run. Candidates and deferrals are not added, because the ones still open are counted again by every run. A commit is recorded rather than a date because a date-based diff starts at the current time of day unless a time is given, and a commit pulled from another machine can be older than the day it arrived. Both markers are read by `kaizen-learnings-inventory.sh` by the label at the start of the line, not by a search for the word, so the example in the entry format and a sentence that mentions a candidate are not counted.

**The script counts, the reader judges, and what was done shows in the output.** `/kaizen-update-docs` starts with one run of `kaizen-docs-inventory.sh`. It returns how much there is to read (the lines of `CLAUDE.md` and of each file under `docs/`), how far `CLAUDE.md` is from its line and byte marks, where the auto memory files and their index disagree, and the number of real entries in `docs/LEARNINGS.md` with the state of the bloat trigger — never a judgment (has it graduated, is it worth keeping, is it a duplicate). What is read in full is `CLAUDE.md` and the files directly under `docs/`, including the ones the work did not touch: a stale statement left in another file is not found by reading around the edit (two full reads of this repository found three; larger sets of docs have not been measured). A second run in the same session leaves a file unread only while its text is still in the conversation and the file has not changed since it was read: once the conversation has been compacted, what is left is a summary and the note that the file was read. A search for words does not stand in for the read — it returns the lines with the words that were looked for, and the read is there to find what nobody looked for. A subdirectory of `docs/` is read only when the work touched it, and one that was not read is named in the evidence. The proposal must carry the evidence of what was done: the files read in full and their lines, a table with the words searched, the section read and the verdict for each entry, what a rephrased search returned for every word that found nothing, and how many memory files were read. It is written even when the result is "nothing", and an item that cannot be written sends the run back to the step it skipped. A check that exists only as a step is skipped in a long session, and nothing in the output shows it — an inventory once recorded "graduated 0" for entries it had never compared. Evidence is not a substitute for doing the work, but copying the numbers from the script and filling the table row by row turns a skipped step into a visible blank.

**"I read it" is made checkable against a count, not proved.** A duplicate check once read some of the sections that a search had hit and reported "nothing similar"; the rule to read them was in the text, and the proposal did not say that sections had been left out. The proposal therefore gives, for each lesson, the number of sections with a hit (copied from `[R]` of `kaizen-search-knowledge.sh`), the ones read, and the ones not read with the reason, and a verdict of "no duplicate" with sections left over is written `重複なし（未読 N 節）` (no duplicate, N sections unread). It stops there on purpose. A script knows that it printed a section, not that anyone read it: the output can be cut or piped into a counter. Printing the sections inside the search result, keeping a receipt of what was extracted, or asking for the last line of each section all prove the printing, and a receipt would look like more than it is. What is left is the record of the session, whose format is not guaranteed, and a hook that reads it would also change the user's settings. So a false "read" is still possible; what is no longer possible is a partial read that follows the format and leaves no trace. This is worth reopening when a documented way to see what a session displayed appears.

**An item has a number that is never given twice.** An item of `docs/NEXT_STEPS.md` used to be named by its title, and a title here is a whole sentence: too long to say in a conversation, and easy to shorten into something that fits two items. Each item now starts with `N<number>`. The number is not its place in the list. Items are deleted when they are done, and with places every deletion would move the rest up, so that an `N12` written earlier would point at another item without any error. A number that stays with its item leaves a gap instead, and a reference to a gap is seen to lead nowhere. For the same reason the next number is not "the highest in the file plus one": the highest item may be the one that was deleted. `kaizen-docs-inventory.sh` also reads the git history of the file, on all branches, and says what it looked at; outside git a deleted number cannot be known, and the line says that. Two branches that add an item before they are merged can still take the same number; the script lists a number used twice, and the later item gets a new one. Other documents do not cite these numbers, because the item they name is meant to disappear. The audit log keeps pointing at an item by its title: the entry is written before the item has a number.

**An observation names its model, and a pile of them is folded into counts.** An item in `docs/NEXT_STEPS.md` gets an observation each time the same thing happens again. With a date alone, that failed in two ways. It did not say which model was observed: skipping a step that is written down, for one, changes with the model, and a rule added on what an older model did is text the current one does not need. So an observation carries the name of the model, and a rule is added only when the model in use was observed doing it (and removed only when that model was observed not to need it). The other was the amount to read: the file is read in full on every run, and in this repository it went from 1,791 to 63,293 bytes in a little over three weeks. `kaizen-docs-inventory.sh` lists the items with five or more observations that are not folded, and `/kaizen-update-docs` replaces them with the counts (per model and per result), the readings that were split, the condition to resume, and the latest one. The full text is read from the commit named in the counts; an item whose text is not in a commit is not folded. The mark is five because of what the folds of this repository measured: with three to five observations the size hardly changed, and from eight it went down by 800 bytes or more. A fold shortens an item; it does not remove one. When five items of this repository were folded in one day, with new observations added as well, the file went from 70,899 to 70,933 bytes and still had 56 items, because an item that is watched after a fix is never finished. So a fix is written down with the condition that closes the item: how many times in a row the problem must stay away, counting only the occasions on which it could have occurred, with the model in use. The default is five (a problem that occurred every other time stays away five times in a row in about 3% of cases without any fix); a rarer problem needs more. The full text of a closed item is in the git history, and if the problem returns, the new item points there. The name of the model is what the session says of itself, and no script checks it.

**A broken reference is not where the edit was; it is where the reference is.** Renaming a heading, replacing an entry with a one-line pointer, or correcting a claim in one place raises no error. What breaks is a line in another file that pointed at it, and re-reading the edited spot does not find it. `/kaizen-update-docs` runs `kaizen-ref-grep.py` once after its edits. Starting from the change (`git diff`), it looks in seven directions: mentions of a heading, file, or function that is gone; mentions of a section whose text was replaced while its heading stayed; a heading swallowed into the middle of a line; whether the references written by this change resolve; what is left of a corrected word (`--term`); waiting-state wording after a point was settled (`--pending`); and the references that were already broken in the edited files, with line-number references. It borrows the reading of headings and code fences from `kaizen-check-refs.py` and leaves the search of `knowledge/` to `kaizen-search-knowledge.sh`, so nothing is read by two implementations. It returns the list of hits and stops there. A line that guides today's reader is repointed, and a dated record of the past is left as it was — that distinction is made by the reader, one hit at a time. Outside a git work tree there is no change to start from, and the script judges nothing (`status=skipped`); without python3 it does not run at all. The command names what stands in for it rather than leaving a search to be assembled on the spot: the names the edit removed go to `kaizen-search-knowledge.sh --also .`, which reads the project's files and `knowledge/` (`--also docs` would leave out `CLAUDE.md`, one of the two things the command edits), and whether the references resolve is asked of `kaizen-check-refs.py`, which needs no git. The report line then says that the check did not run and which words were searched for — never "nothing found". What the check cannot see is what an edit left behind inside the section it changed: when part of a section is replaced, an old paragraph outside the replaced range stays, and it is neither a heading nor a reference. So the command extracts each section it partly rewrote and reads it whole (a view by line range ends where the reader guessed the section ends). Which sections those are is not left to memory: a list made from memory leaves out what its author forgot, and a report built on it says "none left out". The same script prints every section that lost or replaced a line, with its size, and the changed files that have no section to read back (code, new files), and the final report holds what was read against that count, naming what was not read and why. One kind of section is read by the item: a list of independent records with one item per line, where every rewrite stayed inside its item. There the end of the item is the end of the line, so the reader does not guess it, and asking for the whole list after each one-word fix had produced a rule that was not followed. The items read this way are counted apart from the sections read whole. When an item was deleted, moved, or given another title, the whole section is read, because a line in another item that relied on it is in no diff; and a list of steps or rules is never read by the item, because its items rely on each other. The other exception is one word replaced everywhere. Replacing one word in 20 files once put 51 sections on the list, and they were not read as the rule asked. A section counts as read back when every occurrence was looked at in its context before the replacement, and the script (`--replaced`) made the same replacement in the old text again and got the text as it stands now. Both are needed: the comparison shows that nothing else changed, not that the new word is right there. It is in the script because a comparison put together on the spot can be wrong without anyone noticing. These rows are work to do, not findings, so they do not change the result of the check. The list makes a skipped re-read visible; it does not prevent one, because a script cannot tell whether its output was read. The commit checklist uses the same rows, for a commit that does not go through the command. The re-read used to be written only at the end of the rules for reading the hits — a section that is opened when the script prints some — and a run that skipped it left nothing in its report to show it. The editing skill (`kaizen-editing-knowledge`) asks for the same re-read of `knowledge/` files and skills, whether the section was rewritten by Edit, by a script, or by Bash: a diff shows what changed, the re-read shows whether what stayed still agrees with it, and neither stands in for the other.

**What an approval covers is written before it is asked for.** A proposal used to end with "approve?" and three answers. The same "yes" then covered deleting an auto memory file (which lives outside git and cannot be restored), a mechanical rewrite of many lines, and whatever followed the edits — and how far it reached was decided while executing. A proposal from `/kaizen-update-docs` now ends with the range of the approval: the edits, the registry sync with its commit to the knowledge repository, and the commit of the project's changes, with the files named. A push is in no approval. Deleting a memory file, removing a rule from `CLAUDE.md`, a bulk rewrite, and an update that does not follow from the work of the session are listed apart under a letter, each with where it goes when it is not chosen — an entry in `docs/NEXT_STEPS.md` by default — and with the files it adds to the commit when it is, so one answer settles all of it. The commit comes last, after the sync: the commit checklist asks `kaizen-registry.sh status` whether what is being committed has been mirrored, and a commit made before the sync would fail that question every time. In a session that cannot ask (a scheduled or headless run), only the direct record of the work is written, and the rest is left in the final report as a proposal.

**A commit request covers the sync of the project's own registry copies.** A commit that contains `docs/PROJECT_SUMMARY.md` or `docs/LEARNINGS.md` is followed into the registry by the commit skill: it runs `kaizen-registry.sh sync`, which copies the two files, rebuilds the table, and commits the result to the knowledge repository, and it reports this afterwards instead of asking first. The reason is that there is nothing to decide. The copy has the text of the files the user asked to commit, it can be taken back from the history, and a question that is always answered "yes" is soon answered without being read. An instruction to ask was not a safeguard either: the skill used to send every such commit through `/kaizen-update-docs`, whose approval was skipped in favor of the three commands at its end. What does need an answer is found by the script, not by a sentence: `sync` stops before it writes anything when a copy would erase uncommitted text that only the mirror has, or when the registry has no copy under this id (a project that was never registered, or one whose id was changed), and it goes on only with an option that names what was agreed to. A script cannot tell who passed the option; it makes the stop visible and the default safe. A merge the user asked for is treated the same way, because it changes the same two files. The scope is narrow: the project's own copies and the table, in a commit that contains one of the two files or a merge that brought one in. Any other file in `knowledge/`, the edits that `/kaizen-update-docs` proposes, and a push are not part of a commit request, and the commit skill does not start that command. The price is that a commit no longer leads to the inventory of lessons, so the report of such a commit says that none was made.

### Rules in CLAUDE.md: Shorten, Remove, Keep

**A rule in `CLAUDE.md` needs a way out, as a lesson does — and the sentence that states it is the last thing to go.**

Rules are added to `CLAUDE.md` one at a time, each for a good reason, and nothing asks about them again. The file grows without anyone deciding that it should, and every session reads all of it. Where a rule is one long line, a line count does not show the growth: the `CLAUDE.md` of this repository went from 3,165 to 16,092 bytes while it stayed under 80 lines. So when the file passes a mark on either axis, `/kaizen-update-docs` goes through its rules one by one:

| State | Condition | Action |
|-------|-----------|--------|
| **Shorten** | A test, a lint, or a script detects a violation of the rule | Keep the sentence that states the rule, with its scope, and a reference. Move the history, the reasons, and the details to `docs/` |
| **Remove** | Its premise is gone (the feature or file no longer exists, another rule contains it) | Propose the removal, listed apart from what "yes" covers |
| **Keep** | Neither | Leave it as it is |

- **"Detected" means that a violation makes the test fail, not that the rule names a test.** We put 40 violations into copies of this repository and ran the tests. Of 20 that *added* something a rule forbids (a search recipe written into another command), 8 were not detected; of 20 that removed, reversed, or changed something, 1 was not. Whether the direction is the cause was not isolated, but a test that looks for a sentence has nothing to say about a text added somewhere else, so both directions are tried. A part that is not detected stays in the sentence that is kept.
- **The marks start a review; they are not a limit.** A rule is not removed because of its size, and a new one is not turned away. A rule that came from a failure is protected for the same reason as failure-based knowledge (see the next section).

### Knowledge Quality: Accumulation and Pruning

`/kaizen-reflect-learning` adds knowledge; `/kaizen-audit-knowledge` trims it. These two commands form a complementary pair that keeps `knowledge/` both comprehensive and maintainable.

The auditor applies six review criteria (five from `DOCUMENTATION_GUIDELINES.md`, and one of its own: content that is self-evident to an AI model) to detect redundancy, SSOT violations, and stale content. Crucially, it also applies **protection criteria** — failure-based knowledge, domain-specific context, and "why" explanations are never removed, even if they appear obvious. This ensures that hard-won operational insights survive pruning.

The auditor proposes changes; users approve before anything is modified. This human-in-the-loop design prevents automated over-deletion.

What can be measured is measured by a script before the auditor reads anything (`kaizen-check-knowledge.sh`), and the auditor takes those numbers as given:

- **Size has two axes.** Lines (600 / 800) say how much was written; bytes (60KB / 100KB) say what a reader has to load. A dense file stops fitting into one read long before it reaches the line limit, so a line count alone can miss an oversized file. Both warnings are printed side by side — neither replaces the other. The audit log is the exception: it only grows by appending, so it is told to archive its oldest entries, never to split.
- **Freshness comes from git when there is git.** A date line at the end of a file is wrong as soon as someone forgets it, and a mechanical edit never moves it. Inside a git work tree the date is that of the last commit, and the footer line is not read; outside git the footer line is the fallback. The footer line also stands in where there is a `.git` that git cannot open (or no git command to open it with), but the output says that git was not read instead of "outside git", and the run counts as incomplete. The two are never mixed in one run. A commit date moves with any edit, so it ranks files for review — it does not say when the content was last reviewed.
- **Changes made outside an audit are taken from history.** A file added, deleted, renamed or split between two audits leaves no entry in the audit log, and the next audit starts from a wrong picture. The script lists them from `git log`, starting at the most recent entry of the log. `$KAIZEN_KNOWLEDGE_DIR` can hold several registries, so the log is looked for in each of them (`<registry>/meta/AUDIT_HISTORY.md`), and paths are printed from the directory that holds the registries.
- **The report is checked before it is shown.** An auditor's mistake becomes a choice the user is asked to make: "this is no longer written anywhere", a contradiction that is in fact an annotated difference, a merge proposed in the wrong direction. The main agent checks those claims against the files first, and shows an overturned claim as overturned rather than dropping it quietly.
- **What is not carried out gets a place to be tracked, in the same turn.** A proposal that stays only in the audit log is seen by nobody until the next audit. A deferred proposal is written with its tracking place and filed in the project's `docs/NEXT_STEPS.md` through `/kaizen-update-docs` — the audit itself does not write that file. In the other direction, the audit starts by reading which open items are waiting for it. A correction to a lesson of another project has no place in the project that ran the audit, and the mirror in `knowledge/` is overwritten by the next sync: it is written in the audit log as one line with the project id, and the next `/kaizen-update-docs` of that project searches for its id. That project decides, and its own `docs/LEARNINGS.md` shows whether the request was handled (corrected, or declined with a reason), so the log is never edited for it. A promotion candidate that keeps coming back without being adopted can be closed for good, so that the report stops carrying it.
- **One file can be audited alone.** When the size warning already names the file, the knowledge auditor runs on that file only; approval and the log entry stay as they are.
- **A reference that lands on a stub is shown apart from the broken ones.** After a section moved to another file, its heading stays with one pointer line, so old references keep resolving — and nothing would ever report them. The check lists them in a block of their own, as lines to repoint.
- **A split and a rotation write only what they can undo.** An approved split goes through `kaizen-split-section.py`, the rotation of an audit log over 100KB through `kaizen-rotate-ledger.py`. Both default to a dry run, rebuild the original from the two resulting files before writing, and repeat that on the files read back. They read headings and code fences the way the mechanical check does: an example quoted in the log and taken for an entry would give the rotation and the mechanical check two different "last audits". The old entries go to `meta/archive/`, which is frozen and left out of the checks (only that directory; another `archive/` is checked as usual). Without python3 the steps are done by hand, with the count checked by the person.
- **"Not judged" is not "nothing found".** The last line of the output says whether every section ran (`scanned` / `incomplete`), and the exit code says the same; findings are read from the output. A section that could not run says "not run", never "none". The same holds for a file that can be read only in part: a code fence that is never closed makes everything below it look quoted, so the check names the line instead of taking an older entry of the audit log for the last audit, or of saying that no link is broken. And it holds for a file that never got onto the list: a directory that cannot be listed, or a `find` that fails, leaves a shorter list that looks like any other, so the exit code of the listing decides whether "none" may be said, and a link into such a directory is "not judged" instead of "not found" — a file that is there must not be reported as missing. The reference checker and the counts of `/kaizen-update-docs` follow the same rule. What is never scanned (`projects/`, `.git`, `meta/archive/`) is not entered, so it cannot make a scan incomplete. The check of relative links needs no python3; only the check of anchors and section references does.

### Registry Auto-Management Invariant

**`knowledge/projects/` is registry data. It is written only by `kaizen-registry.sh` — called from `/kaizen-update-docs`, the commit skill, `/kaizen-init-project`, and `/kaizen-unregister-project`; it is never edited by hand or by other automation.**

Three kinds of files live here: `projects/details/{id}.md` (a copy of each project's `PROJECT_SUMMARY.md`), `projects/learnings/{id}.md` (a copy of each project's `docs/LEARNINGS.md`), and `projects/INDEX.md`, whose table is regenerated from the frontmatter of `details/*.md`. The copies are synced by `/kaizen-update-docs` Step 5 and by the commit skill, both through `sync`: it makes the copies (`register`), rebuilds the table (`sync-index`), and commits the project's files in the registry. The source of truth is the project-side file, not the registry copy, and never the table.

The table is generated rather than edited because it is the one file that every project writes to. Rows edited by hand drift from the details files without anyone noticing, and two sessions that each add a row leave a table that has to be merged by hand. A table rebuilt in a fixed order from the files gives the same result no matter which session runs last. A registry that was maintained by hand loses nothing in the switch: a row whose project has no details file is carried over as it is and reported, until that project is initialized — and then the user is asked first.

Four consequences follow:

1. **Auditors skip `projects/`** — both `kaizen-check-knowledge.sh` and `kaizen-knowledge-auditor` exclude `projects/` below the knowledge directory from their `find` calls (and `meta/archive/`, the frozen old side of the audit log). The patterns start at the knowledge directory: `*/projects/*` also matches the path above it, and a knowledge directory kept under `~/projects/` gives an empty list without an error. Without this, registry copies would surface as freshness-warning or reduction candidates even though the upstream project file is the editing surface.
2. **Reflect-learning never writes there** — `kaizen-learning-reflector` Step 5 excludes `knowledge/projects/` from output-destination search, so Tier 1 (session-to-knowledge) cannot stray into Tier 2's (project-to-knowledge) sync territory.
3. **Manual edits are lost** — if a user hand-edits a registry copy or a row of the table, the next sync overwrites it. This is by design; project-side files are the only editing surface. An edit of a copy that was never committed could not be brought back, so it stops the sync instead (without git in the knowledge directory this cannot be judged, and the copy is overwritten; `/kaizen-update-docs` and the commit skill therefore run `status` first and compare the two files when it says so).
4. **Drift is checked, not assumed away** — a copy goes stale when the project file is edited after the sync, and nothing fails when it does. `kaizen-registry.sh status` compares the project's files with its copies, tells whether the table is current, and lists copies that were never committed; the commit skill runs it before a commit that touches `docs/PROJECT_SUMMARY.md` or `docs/LEARNINGS.md`, and after a merge the user asked for, and syncs when it reports drift. A place that cannot be read is an error, not drift: for a directory without the permission, "is the file there?" is answered with no, the same as for a file that is not there. `kaizen-registry.sh` and `kaizen-unregister.sh` therefore name such a directory and stop before they write or remove anything — a copy that cannot be seen would otherwise be reported as missing, its project offered for registration again, or half of it left behind by an unregistration. The lesson inventory and the link check of `kaizen-init.sh` answer in the same way. A `.git` that git does not open is such a place too. git says "not a git repository" in the same words as where there is no `.git`, and when a directory further up is a repository, it answers for that one. Taken at its word, a copy that was never committed is reported as committed, and a commit that did not happen as one that was not needed. The same happens where the git command is missing. `GIT_DIR` does worse: with it, git looks for no `.git` and says yes for any directory. The hooks of a worktree have it set to the project's repository, and a commit of `knowledge/` made there went into the project. `kaizen-git-state.sh` therefore looks for the `.git` first and tells three answers apart: in git, not in git, cannot be told. With `GIT_DIR`, "in git" is given only when git answers as it would without it. A script that has to know whether it is in a repository calls it instead of asking git, or asking whether git is installed, and never reports the third answer as the second. `GIT_INDEX_FILE` misleads git after that question: in the hooks of `git commit -- <paths>` and `git commit -a` it names an index of the project, and `git -C knowledge` reads and writes that one. A commit of `knowledge/` made there was right, but the index of `knowledge/` was not, the reference check did not run, and the commit of the project failed, or left files of `knowledge/` in its index without an error. Every script that runs git in `knowledge/` therefore unsets it first, and only it: `GIT_DIR` and `GIT_WORK_TREE` may name `knowledge/` on purpose.

This invariant is what makes the three-tier promotion model below tractable.

### Three-Tier Learning Promotion

**Learnings travel from session, through project, to shared knowledge — each tier has a dedicated agent with non-overlapping responsibilities.**

| Tier | Source | Destination | Agent | Trigger |
|------|--------|-------------|-------|---------|
| 1. Session capture | Current session history | `knowledge/` (direct) — generalizable patterns only | `kaizen-learning-reflector` (+ verifier) | `/kaizen-reflect-learning` |
| 2. Cross-project audit | All projects' `docs/LEARNINGS.md` (synced into `knowledge/projects/learnings/{id}.md`) | `knowledge/` — promotion candidates | `kaizen-learning-auditor` | `/kaizen-audit-knowledge` (second pass) |
| 3. Knowledge curation | `knowledge/` itself | `knowledge/` (trimmed) — redundancy / SSOT / freshness | `kaizen-knowledge-auditor` | `/kaizen-audit-knowledge` (first pass) |

Tier 1 catches patterns *as they emerge*. Tier 2 catches patterns that **only become visible across projects** (a constraint that bit two unrelated projects on different days is hard to spot from inside any single one). Tier 3 keeps the destination clean so promotions don't bloat it.

The tiers are deliberately separate because they answer different questions:

- **Tier 1** asks "is this session's friction worth generalizing?" — needs the live conversational context
- **Tier 2** asks "have we now seen the same thing in N projects?" — needs the registry as input
- **Tier 3** asks "is the destination still maintainable?" — needs the destination as input

To prevent the Tier 2 auditor from re-proposing already-promoted lessons every run, project `docs/LEARNINGS.md` entries adopt an explicit `- **Promoted**: → knowledge/<path>.md § <section>` marker (see `knowledge/meta/DOCUMENTATION_GUIDELINES.md` § Learning Promotion Marker). The auditor treats marker-bearing entries as covered, while still using their keywords for cross-project pattern detection — so a recurring lesson stays visible as a pattern even after promotion.

### Auto Memory Boundary

**Auto memory is a session-level scratch pad — not a knowledge store.**

Claude Code's auto memory (`~/.claude/projects/`) records personal preferences, temporary context, and one-time notes. It is not version-controlled, not shared, and not reviewed. The boundary between memory and documents is defined by three criteria: if information has **high restoration cost**, **future readers**, or **needs decision tracing**, it belongs in documents, not memory.

`/kaizen-update-docs` enforces this boundary through periodic inventory: checking each memory file against the three criteria, verifying no duplicates exist at the destination (by actually reading the target file), and proposing promotion or deletion. This prevents three failure modes:
- **Valuable information trapped in memory** — observations that should be permanent but remain in an unversioned, machine-local store
- **SSOT violations** — the same information existing in both memory and documents
- **A promoted rule that is no longer read** — what is read at the start of a session is the body of `CLAUDE.md` and the memory index; a file in `docs/` or `knowledge/` is not read just because it is there. A rule or instruction that has to hold in every session, copied only to `docs/` and then deleted from memory, stops being in force from the next session on, and nothing reports it. So the rule itself is written as one line in `CLAUDE.md` before its memory is deleted, and without that line the memory stays

> Detailed criteria and examples: `knowledge/meta/DOCUMENTATION_GUIDELINES.md` § Auto Memory

---

## Related Documents

- Understand the philosophy behind Kaizen-CLI → [CONCEPT.md](./CONCEPT.md)
- Get started → [QUICKSTART.md](./QUICKSTART.md)
- Adapt to your own domain → [CUSTOMIZATION.md](./CUSTOMIZATION.md)
