# Documentation Guidelines

Quality maintenance guidelines for `knowledge/` files and project-specific documents (`docs/`, `CLAUDE.md`).

**Important**: Cross-project files only. Do not add project-specific content.

---

## File Size Management

Keep `knowledge/` files under approximately 800 lines.

**Rationale**: Efficient use of Claude Code's context window, fast access, and maintainability.

**Thresholds**:
- Per file: 800 lines maximum
- Warning sign: Consider improvement when exceeding 600 lines
- Bytes are a second axis: a warning at 60KB, the limit at 100KB. Lines measure how much was written; bytes measure what a reader has to load. A dense file (long lines, Japanese text) stops fitting into one read well before it reaches 600 lines, so a file inside the line limits can still be too large. `/kaizen-audit-knowledge` reports both. For an `INDEX.md` the warning comes at 50KB
- The audit log (`meta/AUDIT_HISTORY.md`) is the exception: it only grows by appending, so it is never split — past 100KB, move its oldest entries, verbatim, to a file under `meta/archive/` (`kaizen-rotate-ledger.py`)
- `meta/archive/` holds frozen files. Nothing is appended or corrected there, so they are left out of the checks of size, freshness, and references (an `archive/` anywhere else is checked as usual)
- Improvement priority: **1st: Review and reduce content** → **2nd: Split files**

### Content Review

**Pre-Deletion Transfer Check (Highest Priority Rule)**

1. Determine whether the information to be deleted should be placed in another file
2. Check whether equivalent information already exists at the transfer destination
3. If transfer is needed, **always transfer before deleting**
4. Preventing information loss is the top priority

**Prohibited**: Deleting information without confirming transfer.

### Review Criteria

1. **Remove duplicates**: Check for identical information across files, merge similar procedures
2. **Reduce redundant examples**: Limit to 1-2 examples, omit output that can be verified by running commands
3. **Simplify long scripts**: Condense scripts over 25 lines to key points only
4. **Merge sections**: Consolidate similar sections, clean up ambiguous boundaries
5. **Layer information**: Detail for frequent operations, summary only for rare ones

### Line Reduction Priorities

1. **Highest**: Accuracy and completeness (never delete needed information)
2. **Second**: Document usability
3. **Third**: Line count reduction

**Decision test**: "If I delete this information, will a developer be stuck?"

### Splitting Guidelines

Consider splitting only if a file still exceeds 600 lines after content review:
- Separate into independent files by topic
- Navigate the overall structure through INDEX.md
- Connect related files with cross-reference links

**Which section to split off** is decided by whether its reader and purpose are independent, not by its line count or its share of the file:
- Split off: the section is read by someone else, or in another kind of work, than the rest. After the split, reading one of the two files is enough
- Do not split off: a section that is the main line of the file and merely large. Both files would still be read, with one more hop
- Classify by reading the text, not by the heading (a section of another domain hides under a generic heading)

**Required after a split** (none of these fails with an error when skipped):
- Leave a heading stub at the old place (the heading line and one `→` line that points at the new place). Existing `§` references and anchors keep resolving
- Repoint the reverse-lookup rows of INDEX.md to the new file, and add its row to the file list
- Fix the references that change direction: moved text that names the parent, and remaining text that names a moved section (a `§ Heading` without a file name and a `#anchor` now point into another file)
- Repoint the references that land on a stub to the new file (they are not broken, so they are not in the list of broken references; the mechanical check of `/kaizen-audit-knowledge` shows them in a list of their own)
- Check that the same concept is not left in both files

Do not move a section by cut and paste: use `kaizen-split-section.py` (it moves the text verbatim, leaves the stub, repoints the INDEX, and writes only after it has shown that the original can be restored).

---

## INDEX.md Design Guidelines

Place an INDEX.md as a **task dispatcher** in each subdirectory of `knowledge/`. `meta/INDEX.md` is the entry point: it holds the rows for the files in `meta/`, and one or a few pointer rows for each other directory.

### Role of INDEX.md

INDEX.md is a "reverse lookup reference by task" — **the first file Claude Code should read**.

**Purpose**:
- Instantly navigate from "what you want to do" to "which file/section to read"
- Understand the location of related information by reading a single file
- Efficient use of context window

**What to include in INDEX.md**:
1. **Find by Task** (required): Reverse lookup table by task
2. **File List** (required): Overview and line count for each file
3. **Related Guides** (required): Links to other directories (in `meta/INDEX.md`, the pointer rows take its place)

**What not to include in INDEX.md**:
- Detailed content descriptions (place at the top of each file)
- Learning paths or recommended reading order
- Target audience or prerequisites

### Standard INDEX.md Structure

```markdown
# [Directory Name] - Reverse Lookup Reference

[One-line description]

**Important**: Cross-project files only. Do not add project-specific content.

## Find by Task

| What you want to do | Reference |
|---------------------|-----------|
| [Specific task] | [Filename § Section](./filename.md#anchor) |

## File List

| File | Description | Lines |
|------|-------------|-------|
| [Filename](./filename.md) | [One-line description] | ~XXX |

## Related Guides

- **[Category]**: [Link](./path) - [One-line description]
```

### Adding Rows

An INDEX.md is read whole to find one row, and it gains a row with almost every new section. Keep its growth in check:

- **Put the row in the INDEX.md of the directory that holds the file.** Do not add a row for a file in another directory to `meta/INDEX.md`
- **A directory without an INDEX.md gets one with its first new section**: create it, move the rows of that directory out of `meta/INDEX.md`, and leave a pointer row there that names the symptoms and tasks to be found in the new INDEX.md
- **Same target, same row**: when a row already points at the same file and section, add the missing symptom words to it instead of a second row
- **The first column is one sentence**: what you want to do, or the symptom (error text, command name). Leave the cause and the remedy to the section it points at

### INDEX.md Design Checklist

- [ ] Is there a "Find by Task" table?
- [ ] Does each entry link to a specific section?
- [ ] Does the File List include line counts?
- [ ] Are there links to Related Guides?
- [ ] Does each row sit in the INDEX.md of the directory that holds its file?
- [ ] Can INDEX.md be read in one go (about 50KB at most)? `/kaizen-audit-knowledge` reports a larger one. Lines do not measure this: the rows get longer, not only more

---

## Single Source of Truth (SSOT)

Each topic's detailed explanation should exist in only one place. Other files should link to it.

**Principles**:
- Do not write the same information in multiple files
- Consolidate detailed explanations in the authoritative file
- In other files, include only key points and link to the authoritative source

### Reference Format

**Between files within knowledge/**:
```markdown
> Details: [Filename § Section](./filename.md#anchor)
```

**From skill files (.claude/skills/) or a project's docs/ to knowledge/**:
```markdown
> Details: `knowledge/path/to/FILE.md § Section Name`
```

Put the path, the `§`, and the heading inside **one pair of backticks**. If only the path is in backticks and the `§` and the heading are outside, nothing marks where the heading ends, and the reference cannot be checked.

**Rationale**: Relative paths (`../../../`) may break in symlink environments. Use project-root-relative paths.

**A committed file has to make sense without `knowledge/`**: `knowledge/` is a private symlink and is not in the project's repository. Someone who cloned it, or Claude running elsewhere, cannot open what a reference points at.

- In a project's `docs/`, `CLAUDE.md`, and code comments, write the point on the spot and add the reference as a supplement
- Do not write only "read `knowledge/...` first": what has to be read is then missing for exactly the reader who needs it

### Checkable References

A reference to a section can be correct when written and still break **without any error** when the target heading is renamed or merged. References written in the two formats above, and promotion markers (see "Learning Promotion Marker"), are checked by `kaizen-check-refs.py` down to the existence of the heading. Anything else is not checked.

**How to write them**:

- **Write the path**: start from `knowledge/...` or `docs/...`. A bare file name cannot be resolved when several files share it
- **Write the whole heading**: do not drop a parenthesized suffix. A prefix of a heading does not match. A reference without a file name ("the same § X", "§ X above") is not checked
- **When the heading contains inline code, drop only the inner backticks**: inline code cannot be nested, so the reference would end at the inner backtick. Keep every word
- **`§` can point only at a heading or at a list label of the form `- **Label**:`**: bold text at the start of a plain line cannot be a target. Point at the enclosing heading instead
- **Keep counts, dates, and version numbers out of a heading that is referenced**: every reference to it breaks each time the value changes. Put the changing value in the text right below the heading
- **Do not quote a broken reference, or a heading's former name, in reference format**: the quoted string is detected as a new broken reference. Record the correction in plain quotation marks ("File name § Heading")
- **Do not continue the sentence after a promotion marker**: a reference that starts with `→` is matched up to the end of the line

**How to check**:

```bash
# Check every reference in the project's docs/ and CLAUDE.md
python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" --project .

# Before a commit: only the lines added or changed by `git add` (existing broken references do not interfere)
python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" --project . --staged

# List what was extracted, including the § lines that were not (SKIP)
python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-check-refs.py" --project . --list

# After editing docs/: starting from what is not committed yet, list the references the edit broke or left behind
python3 "$KAIZEN_CLI_DIR/framework/bin/kaizen-ref-grep.py" --project .
```

- References inside `knowledge/` are checked by the mechanical check of `/kaizen-audit-knowledge`, with the same extractor
- Read the number of scanned files on the last line, `total: scanned N file(s) / ...`. **A run that scanned nothing and a run that found nothing broken are different results**
- `MISS` means the target file or heading does not exist. `NUM` is a number-only reference (the `§ 3` form): rewrite it with the whole heading. `OK~` differs from the heading only in spaces or symbols
- The check confirms **only that the heading exists**. Whether the referring sentence agrees with what the section says is for you to confirm by reading the section
- The check looks at **the references written in the files it is given**. When a heading is renamed or removed, another file that mentions it in plain text does not show up. `kaizen-ref-grep.py` looks for those, starting from the headings, file names, and function names that the change removed (`/kaizen-update-docs` runs it after an update)
- Requires python3 (standard library only). Without it, skip the check

---

## Document Quality

### Pre-Deletion Reference Check

Before deleting or migrating a document, search for references from other files, from the project root:

```bash
bash "$KAIZEN_CLI_DIR/framework/bin/kaizen-search-knowledge.sh" --also . "FILENAME.md"
```

- A search of `knowledge/` alone misses the references from skills, commands, and the project's `CLAUDE.md` and `docs/`
- Zero hits does not prove that nothing refers to it. How to read the result, the search by heading, and the check after the deletion are in `.claude/skills/kaizen-editing-knowledge/DELETION_MOVE.md`

### Quality Checklist

When editing or adding `knowledge/` files:

- [ ] **SSOT**: Is the same information duplicated across files?
- [ ] **References**: Do references use the standard format?
- [ ] **Reference targets**: Do referenced sections actually exist?

---

## Project-Specific Documents (docs/, CLAUDE.md)

`knowledge/` is for cross-project files. Project-specific information goes in `docs/` and `CLAUDE.md`.

### File Placement

| Location | Content | Purpose |
|----------|---------|---------|
| **knowledge/** | Cross-project knowledge | Shared across all projects |
| **CLAUDE.md** | Project-specific essentials | Terminology, data sources, deliverables |
| **docs/** | Project-specific details | Plans, decision logs, specifications |

### CLAUDE.md Size Rules

Both lines and bytes count, and the heavier one decides (a line count does not show the size of a file of a few very long lines).

| Threshold | Action |
|-----------|--------|
| **Under 200 lines and under 12,000 bytes** | Normal |
| **200-300 lines or 12,000-18,000 bytes** | Review the rules one by one (shorten, remove, keep) and consider moving details to docs/ |
| **Over 300 lines or over 18,000 bytes** | Must move details to docs/. CLAUDE.md should contain references only (the lines that state a rule for every session stay — a file in docs/ is not read at the start of a session just because it is there) |

### Document Role Boundaries

Project-specific `docs/` files have distinct, non-overlapping roles. Keep each fact in exactly one (SSOT):

| File | Role | Question it answers |
|------|------|---------------------|
| `docs/NEXT_STEPS.md` | Upcoming and deferred work | "What should we do next / what did we defer?" |
| `docs/decisions/D<number>.md` | The originals of the decisions (ADR-style, one file each) | "Why did we decide this?" |
| `docs/PROJECT_SUMMARY.md` § Design Decisions | A summary of the decisions (in force, and for the whole project) | "Which decisions do we follow now?" |
| `docs/LEARNINGS.md` | Failures, constraints, pitfalls | "What went wrong, and what to avoid?" |

**`docs/NEXT_STEPS.md`** is optional and **created on demand** (not scaffolded at `init`). It has two sections: `## Open items` (actionable, not-yet-done items with status) and `## Deferred` (postponed items with reason/condition and date). Each item has a number, `N<number>` (one sequence for both sections; never renumbered, and the number of a deleted item is not used again). An item is deleted when it is done, so do not point at `N<number>` from another document. What happened to an existing item is added at its end as `Observed (date, #number, model):`; from five of them, `/kaizen-update-docs` folds them into counts and the latest one. An item that is watched after a fix carries the condition that closes it (how many times in a row without the problem). When the file passes 60KB, its long items are shortened in place to one summary line each, which names the commit that has the full text (the file is not split). Keep it short — prune completed/obsolete items during `/kaizen-update-docs`. An unmaintained NEXT_STEPS is worse than none.

**`docs/decisions/`** is optional too, and is created with the first decision. Only a decision whose reason and scope can be written, and that the user approved, gets a number (`D<number>`). A number is never changed and never used again. An original is not deleted, and what it says is not rewritten: a changed decision is written under a new number, and `> **Replaced by D<number>** (date)` is added right below the heading of the old one. The lines in `docs/PROJECT_SUMMARY.md` are a summary, so a line that has an original may be cut at any time; where the two differ, the original is right. Unlike `N<number>`, a `D<number>` does not go away, so other documents and code comments may point at it (a decision of another project: `<project-id> D<number>`). `/kaizen-update-docs` writes them.

**Size**: `/kaizen-update-docs` reads the files directly under `docs/` in full on every run. The marks are those of `knowledge/`: a warning at 60KB, the limit at 100KB. Past them, move what does not have to be read every time, verbatim, into a subdirectory of `docs/` (what concerns one deliverable only: one file per deliverable; `docs/NEXT_STEPS.md` alone is shortened, not split, as above). Size alone is no reason to delete what is written.

**The current state in `docs/PROJECT_SUMMARY.md`**: rewrite it, do not add to it. Dated progress does not go there: keep it in a subdirectory of `docs/`, or leave it to the git history.

---

## Auto Memory (~/.claude/projects/)

Claude Code's auto memory is a local storage where the AI accumulates observations across conversations.

### Memory Characteristics

| Characteristic | Implication |
|---------------|-------------|
| **Per-project** | Isolated by working directory |
| **Outside git** | No history, diffs, or reviews |
| **Machine-local** | Lost on environment migration |
| **AI-only** | Not regularly viewed or managed by humans |

### Document vs Memory Decision Criteria

When recording information, if **any one** of the following applies, use a document (`docs/`, `CLAUDE.md`, `knowledge/`):

| Criterion | Use document if... |
|-----------|-------------------|
| **Restoration cost** | Losing it would be costly to reconstruct |
| **Reader existence** | Teammates or your future self may reference it |
| **Decision basis** | Tracing "why we did this" is needed |

**Only when none of the above apply** should information go to memory. Memory is particularly suited for short-term, temporary information.

### Specific Placement Examples

| Information | Location | Reason |
|------------|----------|--------|
| "Use pytest for testing" | CLAUDE.md | Team rule — loss would hurt |
| "This approach works because X" | docs/ | Operational insight, decision basis |
| "We chose this design because X" | docs/ | Decision basis |
| "Keep explanations brief" | memory | Personal preference — just ask again |
| "Release freeze this week" | memory | Temporary — meaningless next week |
| "I'm a data scientist" | memory | Personal profile |

### Promotion from Memory to Documents

Use memory as a low-cost recording mechanism, and promote to documents once value is confirmed.

**Promotion signals**:
- Referenced repeatedly across multiple sessions
- Managed in relation to other documentation or rules
- Feels like "I'd be in trouble if this were lost"

**Promotion destinations**:
- Project-specific knowledge → `docs/LEARNINGS.md`, `CLAUDE.md`
- Cross-project knowledge → the appropriate `knowledge/` file
- A rule or instruction that has to hold in every session → in addition to the destination above, one line in `CLAUDE.md` that states the rule itself (a line that can be followed on its own; the background and the details go to the destination above, with a reference to them)

What is read at the start of a session is the body of `CLAUDE.md` and the memory index (`MEMORY.md`). A file in `docs/` or `knowledge/` is not read at the start just because it is there.

**After promotion**: Delete the original memory file and its `MEMORY.md` entry (SSOT maintenance). For a rule or instruction that has to hold in every session, delete its memory only after the rule itself is written in `CLAUDE.md`. When the only destination is `docs/` or `knowledge/`, do not delete it (from the next session on the rule is not read, and nothing reports it).

### Instructions for Claude

- When writing to memory, follow the criteria above — **do not write document-worthy information to memory**
- If the information qualifies as a document, propose adding it to the appropriate document instead of memory
- If you notice a memory entry matches a promotion signal, propose promoting it to a document

---

## Backup File Management

**Important**: Do not create backup files (`*.backup`, `*.tmp`, etc.) inside the `knowledge/` directory.

**Rationale**: `knowledge/` is a symlink to a shared repository. Creating backup files affects all projects.

**Correct approach**: Place them in a project-local `backups/` directory.

---

## Learning Promotion Marker

When a project-specific lesson in `docs/LEARNINGS.md` is promoted to a cross-project file under `knowledge/`, mark the original entry with a trailing bullet so cross-project audits (`kaizen-learning-auditor` via `/kaizen-audit-knowledge`) skip it as already covered.

**Syntax**:

```markdown
- **Promoted**: → knowledge/<path>.md § <section>
```

**Placement**: Last bullet of the entry, after `- **Lesson**:`. Keep the body of the entry, or delete the whole entry; do not leave the marker alone (see "Reference Format": `knowledge/` is not in the repository).

**Example**:

```markdown
### S3 prefix listing pitfall (2026-05-10)

- **Situation**: Bulk listing of analytics prefixes
- **Problem**: List API returned partial keys without continuation tokens
- **Lesson**: Always paginate with `ContinuationToken`
- **Promoted**: → knowledge/aws/s3.md § Prefix listing semantics
```

**Why**: The auditor detects promoted entries by this marker and excludes them from promotion-candidate ranking, while still using their keywords for cross-project pattern detection. Without a marker the same lesson keeps surfacing as a new candidate every audit.

**Multiple markers**: An entry may carry more than one `- **Promoted**:` line if it was split across several knowledge files. Each is treated as a covered target.

**The line stands for the whole entry**: Add it to an entry with two or more lessons only when all of them are in `knowledge/`. If only some are, move the others to an entry of their own. Do not add a lesson later to an entry that has the line; write a new entry. The marker is read per entry, so a lesson that was never promoted would be treated as promoted.

### Promotion Candidate Marker (waiting)

A lesson that was judged to belong in `knowledge/` and is not there yet carries a promotion candidate marker. The inventory of `/kaizen-update-docs` writes it, and the next `/kaizen-reflect-learning` receives it. Without the marker, a candidate found by the inventory is gone by the end of that run (reflect reads the conversation of its own run only).

```markdown
- **Promotion candidate**: <one line on why it belongs in knowledge/>
- **Promotion candidate**: <why> (deferred until: <condition>)
```

- **Placement**: Last bullet of the entry. Once promoted, the line becomes the `- **Promoted**:` line. A candidate that has no entry (one that comes from auto memory, for example) goes into the "Inventory Log" section
- **Deferral**: A candidate that is not handed over now names the event that should bring it back. A candidate without a condition counts as open, and the inventory is not finished
- **No `→` and no `§`**: reflect decides the destination. A reference that starts with `→` is checked as a promotion marker
- **How it is read**: `kaizen-learnings-inventory.sh` reads the label at the start of the line (an example inside a code fence, or a sentence that only mentions the label, is not counted). Do not change the labels

### Inventory Log

The "Inventory Log" section of `docs/LEARNINGS.md` keeps one line per day an inventory was made.

```markdown
- **Inventory**: YYYY-MM-DD (knowledge@<commit>) — <scope. graduated N / candidates N / deferred N>
```

- **`knowledge@<commit>`**: the commit of the knowledge repository the lessons were compared with. The next inventory narrows the entries it judges again by the changes since that commit (whether a lesson has graduated is a comparison with `knowledge/`, so the answer changes when `knowledge/` changes). Copy the value of `record=` from the script; do not edit it by hand
- **Newest first, three days at most.** One line per day (a rerun on the same day rewrites that day's line: graduated is the total of the day, written as `graduated 3 (1 + 2)`; candidates and deferred are what is left). Only the newest line keeps the detail; older lines are cut down to the date and a one-line result (the history is in git)

---

**Last updated**: 2026-12-27
