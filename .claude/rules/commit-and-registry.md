---
paths:
  - "framework/.claude/skills/kaizen-committing-project/**"
  - ".claude/skills/kaizen-committing-project/**"
  - "framework/.claude/skills/kaizen-update-docs/**"
  - ".claude/skills/kaizen-update-docs/**"
  - "framework/bin/kaizen-project-commit.sh"
  - "framework/bin/kaizen-registry.sh"
  - "tests/test_project_commit.sh"
  - "tests/test_commit_skill.sh"
  - "tests/test_registry.sh"
---

# Rules for the commit skill and the registry sync

- **A project commit is two calls**: The commit skill commits through `framework/bin/kaizen-project-commit.sh`: `stage` prints the staged diff and ends with an id, and `commit` needs that id and refuses content that changed. The id says what was printed; never call it proof that the diff was read. Two calls in one response are chained as well: checks may stand beside `stage`, and `commit` stands alone. Never write the two calls as one command into a skill, and keep the form without the script in one place (`.claude/skills/kaizen-committing-project/COMMIT_CASES.md § スクリプトを使えない回`). Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/test_project_commit.sh` and `tests/test_commit_skill.sh`.
- **A commit request covers the registry sync, and nothing else in `knowledge/`**: The commit skill syncs the project's own copies through `kaizen-registry.sh sync` without asking first, reports it, and never starts `/kaizen-update-docs`. A merge the user asked for covers the same sync, after the merge. Where `sync` stops by itself, an option that goes on is passed only after the user answered. Never write `register`, `sync-index` and the commit as separate steps into the commit skill or `/kaizen-update-docs`. The range is written once, in the skill's section "コミットの依頼が覆う範囲". Details: `docs/DESIGN_PRINCIPLES.md § Lesson Lifecycle`. Enforced by `tests/test_registry.sh`, `tests/test_commit_skill.sh`, and `tests/test_update_docs_flow.sh`.
