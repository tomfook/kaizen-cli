# Quickstart

A guide to setting up Kaizen-CLI and experiencing your first Kaizen cycle in 5 minutes.

## Prerequisites

- [Claude Code](https://docs.anthropic.com/en/docs/claude-code) installed
- git installed
- bash available (macOS / Linux)

---

## Step 1: Set Up Kaizen-CLI (First Time Only)

```bash
# Clone
git clone https://github.com/tomfook/kaizen-cli.git

# Run setup
bash kaizen-cli/setup.sh
```

setup.sh does the following:

1. Auto-detects `$KAIZEN_CLI_DIR`, and sets it together with `$KAIZEN_KNOWLEDGE_DIR` (step 2) in the startup file of your shell (`~/.zshrc` for zsh, `~/.bashrc` for bash, `~/.bash_profile` for bash on macOS when that file exists, `~/.profile` otherwise)
2. Confirms/creates the shared knowledge directory path (`$KAIZEN_KNOWLEDGE_DIR`)
3. Selects or creates a knowledge registry (default: `default`)
4. Selects a template language (`en` or `ja`, default: `en`) — stored in `$REGISTRY_DIR/.lang`
5. Expands template files into the selected registry (in the chosen language)
6. Initializes `$KAIZEN_KNOWLEDGE_DIR` as a git repository (skipped if already initialized)
7. Links `kaizen-init-project` skill globally

```bash
# Apply environment variables (setup.sh prints the file it wrote to)
source ~/.bashrc   # or: source ~/.zshrc
```

---

## Upgrading (Existing Users)

After updating kaizen-cli to a newer version, run `setup.sh --force` to apply the latest changes.

```bash
cd kaizen-cli
git pull
bash setup.sh --force
source ~/.bashrc   # or: source ~/.zshrc
```

### What `--force` does

| Action | Detail |
|---|---|
| Update environment variables | Re-writes `$KAIZEN_CLI_DIR` and `$KAIZEN_KNOWLEDGE_DIR` in your shell RC file |
| Re-link symlinks | Re-creates the `kaizen-init-project` skill symlink to point to the latest version |
| Clean up legacy commands | Removes old global kaizen commands that have been replaced by project-local commands |
| Auto-migrate knowledge structure | Detects legacy flat-layout knowledge and migrates it to the registry-based layout. The `knowledge` links of projects under your home directory (up to 4 levels deep) that point at the old layout are changed to the registry `default` |
| Add what is missing | Adds template files that the `default` registry does not have, and makes the knowledge directory a git repository if it is not one |

### What is preserved

- **Knowledge files are never overwritten** — all accumulated user data remains intact
- The language of each registry (`.lang`) and the registry each project is linked to are retained. `--force` itself always works on the registry `default`, and creates it (in English) when you have only registries of other names
- Existing project configurations are not affected

> **When should you run `--force`?** Every time you update kaizen-cli with `git pull`. It is safe to run repeatedly.

> **How do existing projects get new commands?** Commands, skills, and agents are linked into each project one by one, so a project does not pick up items added by `git pull` on its own. Run `/kaizen-init-project` again in the project: when the project is already initialized (`knowledge/` and `docs/PROJECT_SUMMARY.md` both exist), it asks nothing, syncs the links, and changes nothing else. Or sync them from the shell, in the project directory:
>
> ```bash
> bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" sync-links
> ```
>
> Both do the same sync. It is idempotent: it adds links for new items, removes dangling links to items that were renamed or removed, and never touches your own skills, commands, or agents (anything without the `kaizen-` prefix). Start a new Claude Code session afterwards — the list of commands is read at session start.
>
> **How do I know a project is out of sync?** `/kaizen-suggest-next` and `/kaizen-audit-knowledge` check the links first and show the missing or dangling items together with the sync command. To check by hand, run `kaizen-init.sh check-links` (exit code `0` = in sync, `1` = differences found, `3` = could not be determined, e.g. a directory that cannot be read).

> **`/kaizen-reflect-learning` or `/kaizen-update-docs` is not found after an update.** Each of the two moved from a single command file to a skill directory, so that a part of it is read only where it is needed: the two subagents of `/kaizen-reflect-learning` read the judgment criteria without reading the main flow, and the sections of `/kaizen-update-docs` that only some runs need are opened only when their condition holds. A project linked before the move still has a link to the old file, and that link now points nowhere. Run `/kaizen-init-project` or `sync-links` (above) in each project and start a new session: it removes the old link and adds the new one. The way you run them is unchanged. If you had replaced a command with your own copy (`.claude/commands/kaizen-<name>.md` as a file, not a link), `sync-links` leaves the copy in place, but it is no longer what runs: Claude Code gives a skill precedence over a command of the same name. Move your changes into a copy of the skill directory (`.claude/skills/kaizen-<name>/`), then delete the old file.

> **`knowledge/` is missing for people who clone my project. What should an existing project change?** New projects get an explanation in `CLAUDE.md` and `docs/LEARNINGS.md`; a template change does not reach files that already exist. Add this by hand to the "Knowledge Base" section of `CLAUDE.md`:
>
> ```markdown
> `knowledge/` is the developer's own private knowledge (a symlink created by [Kaizen-CLI](https://github.com/tomfook/kaizen-cli)) and is not part of this repository. Where it is missing, skip the references to `knowledge/` and the `/kaizen-*` commands.
> ```
>
> `/kaizen-init-project` in an initialized project also reports links that `.gitignore` does not cover, without changing the file. To append the missing lines, run `bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-init.sh" add-ignore` in the project directory.

> **What about the new `knowledge/projects/learnings/` directory?** It is created automatically at the first registry sync of any registered project after the upgrade: when `/kaizen-update-docs` runs, or when the commit skill commits `docs/PROJECT_SUMMARY.md` or `docs/LEARNINGS.md`. No manual action needed — your existing `docs/LEARNINGS.md` files become input for `/kaizen-audit-knowledge`'s cross-project pass on the next run.

> **What happens to the table in `knowledge/projects/INDEX.md`?** It is now generated from the frontmatter of `knowledge/projects/details/*.md` (the copies of each project's `docs/PROJECT_SUMMARY.md`) instead of being edited row by row. The first registry sync after the upgrade (by `/kaizen-update-docs` or by the commit skill, as above) rebuilds it: rows are ordered by creation date, a row whose project has no details file is kept as it is and reported, and the text around the table is left alone. From then on, change a row by editing that project's `docs/PROJECT_SUMMARY.md` and then running `/kaizen-update-docs` or asking for a commit there — an edit made in the table is overwritten.

> **Hand edits in `knowledge/` are no longer committed for you.** The commands now commit only the files they changed themselves; they used to commit everything that was uncommitted in the knowledge repository, including edits another session had not finished. If you edit a knowledge file by hand, commit it yourself:
>
> ```bash
> bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-knowledge-commit.sh" -m "kaizen: <what changed>" -- knowledge/<path/to/file.md>
> ```
>
> It commits the listed files and nothing else, and stops if a line you added points at a heading or file that does not exist. After the commit it lists the commits you have not pushed (`unpushed=`), including those of other sessions; it never pushes. When you ask Claude for that push, it first looks at the commits that go out, at whether the remote is private, and for secrets in the added lines.

---

## Step 2: Initialize Your Project

Launch Claude Code in an existing project directory and run `/kaizen-init-project`.

```bash
cd ~/my-python-project
claude
```

Inside Claude Code:

```
/kaizen-init-project
```

Answer a few questions:

- **Registry**: `default` (press Enter to accept; type a different name to select another registry). The language of each registry is shown next to its name, for example `default` (en): the project's documents are created in that language
- **Project name**: My Python Project
- **Project ID**: `my-python-project` (auto-suggested from the directory name; press Enter to accept)
- **Project purpose**: A collection of Python scripts to automate daily tasks
- **Summary (one line)**: A collection of Python utility scripts

> **If the project already has documents** (a README, a `CLAUDE.md`, a plan in `docs/`), they are read first, and the name, purpose, and summary are proposed from them for you to confirm or correct. When `docs/PROJECT_SUMMARY.md` does not exist yet, its overview, tech stack, and keywords are proposed too if the documents state them; what they do not state is left blank rather than guessed.

> **If you want the documents in the other language**, choose a registry of that language, or type a new name to create one. To change the language of an existing registry, edit its `.lang` file before you run the command: see [Template Language](./CUSTOMIZATION.md#template-language).

> **If the project was registered before and `docs/PROJECT_SUMMARY.md` is gone**, the registry may still have its copy. When the `knowledge/` link is still there and the copy has the name of the directory, you are asked before these questions, and before anything is written, whether to restore the file from the copy (`docs/LEARNINGS.md` too, if it is missing) or to start new. Starting new replaces the copy. If the project was registered under another ID, the same choice comes after you enter the ID.

> **If the registry's table already has a hand-written row with your project ID**, its values are shown before anything is written, and you choose: carry the name, status, and keywords over into `docs/PROJECT_SUMMARY.md`, let the row be replaced, or enter another ID.

> **If the project already has a `CLAUDE.md`**, you choose between appending the missing sections, overwriting, and skipping. When the sections are all there, nothing is asked and the file is left as it is.

> **If git would commit the links**, you are shown the lines missing from `.gitignore` and asked whether to append them. `knowledge/` and the `kaizen-*` links hold paths of your machine and point at your private knowledge, so they do not belong in the project's repository.

Once complete, the following structure is created:

```
my-python-project/
├── CLAUDE.md              ← Project-specific settings
├── knowledge/             ← symlink to $KAIZEN_KNOWLEDGE_DIR/default
├── .claude/               ← symlinks to each Kaizen-CLI item in
│                            skills/, commands/, and agents/
└── docs/
    ├── PROJECT_SUMMARY.md ← Project overview
    └── LEARNINGS.md       ← Project-specific lessons
```

The key point is that `knowledge/` is a symlink to the shared directory. Knowledge accumulated in other projects is immediately accessible from here.

Someone who clones your project does not get `knowledge/`. The generated `CLAUDE.md` and `docs/LEARNINGS.md` say so; in your own documents and code comments, write the point itself and add the reference to `knowledge/` as a supplement.

---

## Step 3: Run Your First Kaizen Cycle

From here, we walk through a fictional scenario to experience the full Kaizen cycle.

### 3-1: Suggest — Get Next Action Proposals

```
/kaizen-suggest-next
```

Since the project was just initialized, you will see suggestions like these (an excerpt of the output):

```markdown
## Suggested Next Steps

**Current task**: Initial project setup

### Possible Actions

1. [ ] **Fill in the sections of docs/PROJECT_SUMMARY.md**: Recording the tech stack and
   design decisions eliminates the need to re-explain context in future sessions
   → Reason: Documenting the project's purpose and constraints improves work efficiency

2. [ ] **Customize CLAUDE.md**: Add project-specific coding conventions and
   important rules
   → Reason: Since Claude Code reads this file first, anything written here takes effect immediately

Which suggestion would you like to pursue?
```

### 3-2: Execute — Do the Work (= Your Actual Task)

Pick "1. Fill in PROJECT_SUMMARY.md" from the suggestions.

Edit PROJECT_SUMMARY.md together with Claude Code.

```
Fill in the tech stack section.
I'm using Python 3.11. Dependency management is pip.
```

Claude Code proceeds with the edits, but suppose you make a correction:

```
Wait, I'm using uv, not venv. Fix that.
```

This "correction" is the kind of signal that Reflect captures as knowledge. The natural friction that arises during work — that becomes the raw material for knowledge.

### 3-3: Update Docs — Sync Project Documents and Registry

After the work is done, bring your project-side documentation up to date.

```
/kaizen-update-docs
```

Claude Code analyzes CLAUDE.md and docs/, and proposes updates (an excerpt of the output; [Tips](#tips) describes what else a proposal carries):

```markdown
## Documentation Update Proposal

### Updates to docs/

#### PROJECT_SUMMARY.md
- Tech stack: Add uv as the dependency management tool
- status: planning → developing

Do you approve?
```

Once approved, PROJECT_SUMMARY.md is updated. The changes are also automatically synced to the project registry (`knowledge/projects/INDEX.md`). This means that when you run `/kaizen-suggest-next` from another project, the latest status of this project will be available.

### 3-4: Reflect — Turn Friction into Knowledge

Once the documents are up to date, reflect on what you learned.

```
/kaizen-reflect-learning
```

Claude Code analyzes the session and proposes something like this:

```markdown
## Insight Analysis

### Extracted Insights

1. **Making implicit rules explicit**: The user uses uv for Python dependency management.
   Suggestions that assumed venv required correction.
   - Generalization: "Dependency management tools vary by Python project.
     Confirm rather than assume."
   - Why keep it: without this note, the next Python project starts from the same guess
     and needs the same correction.
   - Confidence: stated by the user in this session (seen once)
   - Destination: Add to knowledge/

Do you approve?
```

Once approved, the insight is written to knowledge/. This insight **becomes immediately available across all projects via the symlink**.

The next time you initialize a Python project, Claude Code reads this insight from knowledge/ and will confirm the dependency management tool instead of guessing.

---

## This Is the Kaizen Cycle

1. **Suggest**: Receive proposals for what to do next
2. **Execute**: Do the actual work (= your regular tasks)
3. **Update Docs**: Sync project documents and registry
4. **Reflect**: Turn friction into knowledge

Update Docs and Reflect also work in the other order, because each hands over what belongs to the other: Update Docs marks a lesson that the next Reflect should move to `knowledge/`, and Reflect shows the entries that Update Docs, run in the same session, adds to `docs/`.

With each cycle, knowledge/ grows, and repeated explanations, rework, and known pitfalls decrease over time.

---

## Tips

- **Version-control knowledge/**: `setup.sh` automatically initializes a git repository in `$KAIZEN_KNOWLEDGE_DIR`. To back up remotely, add a remote with `git -C $KAIZEN_KNOWLEDGE_DIR remote add origin <url> && git -C $KAIZEN_KNOWLEDGE_DIR push -u origin HEAD` (`HEAD` pushes the branch that `git init` created, whatever it is named)
- **When work reaches a stopping point**: Make `/kaizen-update-docs` → `/kaizen-reflect-learning` a habit to keep documentation in sync and steadily build up knowledge
- **Removing a project from the registry**: Run `/kaizen-unregister-project <project-id>` to remove the registry entry. Symlinks and project files are not deleted — clean them up manually if needed
- **Auditing knowledge quality**: Run `/kaizen-audit-knowledge` periodically. It runs two passes — one trims redundancy / SSOT violations / stale content inside `knowledge/`, the other scans every project's `docs/LEARNINGS.md` for lessons worth promoting to shared `knowledge/`. Both proposals require your approval before anything is modified. To review one oversized file alone, name it: `/kaizen-audit-knowledge meta/GETTING_STARTED.md`. A proposal you put off is handed to `/kaizen-update-docs` as an item for `docs/NEXT_STEPS.md`, so run that command after the audit. If the audit leaves a correction to a lesson of another project, run `/kaizen-update-docs` in that project: it finds the request in the audit log by its project id. If `knowledge/` is a git repository, file dates and "what changed since the last audit" come from its history, so commit `knowledge/` regularly; without git, the audit falls back to the `**Last updated**:` line at the end of each file. When you approve a split of a large file, or the audit log has grown past 100KB, the move is done by a script (`kaizen-split-section.py`, `kaizen-rotate-ledger.py`): it shows a dry run first and writes only after it has shown that the original can be restored. Old log entries go to `meta/archive/`. Both need python3; without it the audit gives the manual steps
- **Marking promoted lessons**: When a lesson in `docs/LEARNINGS.md` has been moved into `knowledge/`, the next `/kaizen-update-docs` proposes to remove the entry, or to keep it with a trailing `- **Promoted**: → knowledge/<path>.md § <section>` bullet. You can also add the bullet by hand. The cross-project auditor reads this marker and skips the entry on later runs (otherwise the same lesson keeps re-surfacing as a candidate). The line stands for the whole entry: when an entry holds two or more lessons, add it only once all of them are in `knowledge/`, and write a later lesson as a new entry
- **When Kaizen-CLI itself has a defect**: If a `kaizen-` skill, command, or script turns out to be wrong while you work in your own project, `/kaizen-reflect-learning` (and `/kaizen-update-docs` and `/kaizen-audit-knowledge`) offers to report it as a GitHub issue of kaizen-cli instead of filing it in your `docs/NEXT_STEPS.md`. It searches the existing issues first, shows you the full text, and sends nothing until you approve that report. Your project's name, paths, and commits are left out unless you say otherwise. This needs `gh`, signed in to GitHub; without it you get the text to post yourself
- **Lessons waiting to be promoted**: When `/kaizen-update-docs` finds a lesson that belongs in `knowledge/` and is not there yet, it adds a `- **Promotion candidate**: <why>` bullet to the entry. The next `/kaizen-reflect-learning` receives every such line, so the finding is not lost when reflect runs in a later session. To put a candidate off, append `(deferred until: <condition>)`; a candidate without a condition keeps the inventory open
- **The evidence in a proposal**: A proposal from `/kaizen-update-docs` shows, among other things, the files it read in full and their lines, a table with the words searched, the section read and the verdict for each lesson, and the number of memory files it read. The counts are copied from the output of `kaizen-docs-inventory.sh`. For a lesson about to be added, or written in the file earlier in the session, a table compares the sections where the search of `knowledge/` had a hit with the ones that were read; `重複なし（未読 N 節）` means "no duplicate, with N sections unread", and those sections are named with the reason. What is read in full is `CLAUDE.md` and the files directly under `docs/`; a subdirectory is read only when the work touched it. Of a log there that only grows by dated sections, only the section that was added is read, unless an existing line was changed or an update concerns an earlier section. When the files besides `PROJECT_SUMMARY.md`, `LEARNINGS.md`, and `NEXT_STEPS.md` are over 60KB together, a read-only subagent (`kaizen-docs-scanner`) reads them, and the evidence says how many of its findings were confirmed; a project that was set up before needs its links synced and a new session to have it. In a second run of the same session, the subagent is not started again when only `docs/` and `CLAUDE.md` have changed since; a file that the command reads itself is left unread only while its text is still in the conversation. Either is then named under "not read"; when the inventory was narrowed, the table also says how many of the changed knowledge files had their diff read. The row of an entry proposed for removal gives the number of lessons in it and how many of them were confirmed as promoted, stale, or internalized; an entry where the two differ is not removed as a whole. A file named under "not read", or a lesson without a row in the table, was not checked in that run — look there before you approve. In a later run on the same day, a row can also say that the verdict of an earlier run was taken over (`前の回の判定を引き継いだ`); that lesson was not compared again
- **Numbers in `docs/NEXT_STEPS.md`**: Each item has a number (`N12`), so you can say "do N12" or "drop N12". `/kaizen-update-docs` gives the number when it adds an item. A number is never changed, and that of a deleted item is not used again, so gaps are normal; the next number is taken from the file and its git history (in a project that is not under git, from the file alone). For a file from before the numbers, the command proposes once to number all items, as a separate choice
- **Observations in `docs/NEXT_STEPS.md`**: When something happens to an item that is already there, `/kaizen-update-docs` proposes to add `Observed (date, #number, model): …` at its end. An item with five or more observations that are not folded gets a proposal, on the next run, to fold them into counts per model and per result and the latest one. The full text stays readable with the `git show <commit>:./docs/NEXT_STEPS.md` written in the counts; in a project that is not under git nothing is folded. An item that is watched after a fix carries the condition that closes it (how many times in a row without the problem, five by default); once it is met, the command proposes to delete the item and names the occasions it counted. For an item about how Claude behaved, a rule is proposed only when the model you are using now was observed doing it
- **After renaming a heading or moving a file**: `python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project .` starts from what is not committed yet and lists the lines that mention a heading, file, or function that is gone, and the references written by the change whose target does not exist. `/kaizen-update-docs` runs it after its edits and writes one `参照チェック:` (reference check) line in its final report. The same run lists the sections that lost or replaced a line (`rewritten:`) and the other changed files (`other_changed:`); the command re-reads those sections whole (in a list with one item per line, the rewritten items; for one word replaced everywhere, `--replaced '<old>' '<new>'` takes the sections with no other change off the list, once every occurrence was looked at before the replacement) and writes a `読み返した節:` (sections read back) line, which says how many of the listed sections it read and names the ones it did not. Whether a listed line is fixed or left alone is decided line by line (a dated record of the past is not rewritten). Requires python3 and git. In a project that is not a git repository yet, the script judges nothing and prints `status=skipped`; `/kaizen-update-docs` then searches for the names its edit removed with `kaizen-search-knowledge.sh --also .` (the project's files, `CLAUDE.md` among them, and `knowledge/`), and its `参照チェック:` line says that the check did not run
- **When `CLAUDE.md` grows**: `CLAUDE.md` is read in full at the start of every session, so `/kaizen-update-docs` measures it in lines and in bytes. From 200 lines or 12,000 bytes it goes through the rules one by one and proposes to shorten (a test already detects a violation: the rule and a reference stay, the details move to `docs/`), remove (its premise is gone), or keep each of them. A rule is removed only when you name its letter. The marks start a review — they are not a limit, and nothing is deleted for its size
- **When a file under `docs/` grows large**: `/kaizen-update-docs` has every file directly under `docs/` read in full, by itself or partly by a subagent (see "The evidence in a proposal" above). For a file over 60KB it proposes how to make it smaller, or says why it stays. In `docs/PROJECT_SUMMARY.md`, what concerns one deliverable only moves verbatim to a file per deliverable, with a check that no line was lost. A file that collects decisions (`docs/decisions.md`) is split into one file per decision in `docs/decisions/`, each decision checked by itself; one without a written reason or scope stays where it is until you give them. `docs/NEXT_STEPS.md` is not split: its long items are shortened in place to one summary line each, so that all items stay in one file. The full text stays readable with the `git show <commit>:./docs/NEXT_STEPS.md` written in the summary; in a project that is not under git nothing is shortened
- **When `docs/PROJECT_SUMMARY.md` stops being a summary**: a line of 2,000 bytes or more is usually a "current state" that every update added to. `/kaizen-update-docs` proposes to rewrite it as the state of today, and to move the dated progress to a subdirectory of `docs/` or leave it to the git history. When more than 15 numbered decisions are listed, it proposes to cut the lines that do not hold for the whole project; their originals in `docs/decisions/` stay. Nothing is cut only to meet the number
- **What "yes" covers**: A proposal from `/kaizen-update-docs` ends with the range of the approval — the edits, the registry sync, and the commit of the project's changes, with the files and the branch named. A push is never part of it. What was written in `CLAUDE.md` or `docs/` before you ran the command is listed as well, marked `[記述済み]` (already written), so that you approve its text too. To keep the changes uncommitted, choose the answer that leaves the commit out. Deleting an auto memory file, removing a rule from `CLAUDE.md`, bulk rewrites, and updates that do not follow from the work of the session are listed apart under a letter, with the files each adds to the commit, and run only when you name the letter; a memory or a rule you do not choose stays as it is, and any other item you do not choose is filed in `docs/NEXT_STEPS.md` unless you say to drop it. A memory that carries a rule for every session is not offered for deletion until the rule is a line in `CLAUDE.md` (a copy in `docs/` alone is not read in the next session). In the run that sets `status` to `completed`, the proposal also carries the result of a completion checklist (among others, lessons to promote, temporary documents, instructions in `CLAUDE.md` that are no longer needed)
- **What "commit this" covers**: When a commit contains `docs/PROJECT_SUMMARY.md` or `docs/LEARNINGS.md`, the commit skill also updates this project's copies in `knowledge/projects/` and commits them to the knowledge repository. It does not ask first; it tells you afterwards. It stops and asks when text that exists only in a copy would be lost, or when the registry has no project with this id yet. If `knowledge/` is not a git repository, the script cannot tell whether such text would be lost, so the two files are compared before the copy is replaced. A merge you ask for is followed by the same update when it brought in one of the two files. When you ask to merge a pull request, only the commit that was tested is merged, and the result is compared with it. When a check failed, you are told why, and whether to run it again is your decision. Nothing is pushed, and `/kaizen-update-docs` is not started — run it yourself when you want the documents and the lessons reviewed. To leave `knowledge/` alone, say so in the request
- **How a commit is made**: The commit skill calls `kaizen-project-commit.sh` twice. The first call stages the files and shows the diff, the second commits what was shown and refuses when a file changed in between. Two things follow for your setup: a permission rule or a Claude Code hook written for `git commit` does not match this command, so add one for the script if you rely on it (git's own hooks run as usual), and a diff that was shown and never committed stays in `.git/kaizen-project-commit/` until a later first call removes what is older than 7 days.
- **Which decisions are recorded where**: `/kaizen-update-docs` gives a decision a number (`D12`) and writes it to a file of its own, `docs/decisions/D12.md` (the directory is created with the first one). The design decisions of `docs/PROJECT_SUMMARY.md` are a summary: one line for each decision that is in force and holds for the whole project. You may cut a line that has an original at any time, and you may point at `D12` from anywhere, a code comment included. An original is never rewritten: a changed decision gets a new number, and the old file says which one replaced it. A decision gets a number, or a line in `CLAUDE.md`, only with its reason and its scope (where it applies, and until when), because it is read as a rule later, and the summary is read from other projects too. If you cannot give one of the two yet, the decision is provisional: leave it in a code comment, a pull request, or an issue, or, for postponed work, under `## Deferred` in `docs/NEXT_STEPS.md` with what would reopen it. Records you already have are not rewritten, and are not numbered in bulk: one gets its number and its original when it is changed, cited, or cut, or when the file that collects them grows large
- **What `/kaizen-suggest-next` left out**: Its output has a section for what it held back — one line each, with the rule that held it and what would release it — and says "none" when there is nothing, so a proposal that is missing is never ambiguous. It calls something rejected only when a record says so (`docs/NEXT_STEPS.md`, `docs/LEARNINGS.md`, the design decisions in `docs/PROJECT_SUMMARY.md`, their originals in `docs/decisions/`, or an issue); an item you simply did not pick can come back. A rejection also needs a written reason. An item that was only put off is held back until the condition to revisit it occurs; if no condition was written, it may be proposed again, with the earlier record beside it. To settle it, have the reason or the condition recorded with `/kaizen-update-docs`. The speculative ideas are not checked against these records, so an idea you rejected before can show up among them. If the project keeps issues on GitHub and `gh` is installed, the open issues are read as decided work; otherwise that step is skipped with a note
- **What `/kaizen-suggest-next` read, and where it started**: The output ends with a section on what was read: for each search, how many of the sections with a hit were read to the end and which were not, which other projects were read, and what could not be read. A search that hit too many sections to read is followed by one with narrower words, and both get a line. It says "none" when there is nothing to name. The list of other projects is read every time, their summaries only when a proposal touches another project. You can also run the command first thing in a new session: it then takes your uncommitted changes and latest commits as the current work (without any, `docs/NEXT_STEPS.md`, then the open issues) and says which it used. Commits you have not pushed are listed; the command never pushes

---

## Related Documents

- Understand the philosophy behind Kaizen-CLI → [CONCEPT.md](./CONCEPT.md)
- Learn the design principles → [DESIGN_PRINCIPLES.md](./DESIGN_PRINCIPLES.md)
- Customize for your domain → [CUSTOMIZATION.md](./CUSTOMIZATION.md)
