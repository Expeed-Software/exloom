---
name: isolating-execution
description: Use before executing a plan — moves the work onto a feature branch so the review gate applies, or into a worktree for heavier isolation. Run it first, before executing-handoff-plans.
---

# Isolating Execution

Work committed on a protected branch (`main`, `master`, `dev`, `develop`) ships unreviewed, because the review-gate hooks skip those branches. Isolate before writing a line, and pick the lightest level that works.

## Level 0 — already isolated?

```bash
git rev-parse --abbrev-ref HEAD
git rev-parse --git-dir --git-common-dir
```

On a feature branch: stop, build. If the two git dirs differ you are in a linked worktree (unless `git rev-parse --show-superproject-working-tree` prints a path, which means a submodule): on a feature branch there, stop and build. On a protected branch or a detached HEAD: Level 1, without asking. `/exloom` gives the work its own worktree once the spec is approved, so several features can be built at once from this session. Level 2 is only for a person who asks for a worktree to open another session in.

## Level 1 — a feature branch (the default)

```bash
git checkout -b feature/<topic>
```

Take `<topic>` from the plan or spec, in kebab-case. **Never carry a dirty base into the new branch**: if the working tree has unrelated uncommitted changes, stop and ask the user to commit or stash them. An empty project with no git: `git init`, then branch. A folder with code but no git: stop and ask first.

## Level 2 — a worktree (only when the person asked for it)

For a second session working alongside this one, or a change you may abandon. Prefer the harness's own worktree mechanism; otherwise:

```bash
git worktree add ../<repo>-<topic> -b feature/<topic>
```

Put it beside the repo, not inside it, and open the session from inside it: exloom's hooks resolve the repository from the session's directory, so work started from elsewhere is recorded elsewhere. Never nest worktrees. A new worktree has no installed dependencies or build output: install them before the tests run, and give each worktree its own port and database where the tests need one. Once the branch is merged, `/review-cleanup` removes the worktree; a new session says so when one is left over. Parallel implementers who may touch the same files each get their own.

## Gated, or just isolated?

A feature branch is necessary for the gate, not sufficient. The hooks enforce where the branch's checklist is committed, or everywhere when `.exloom.yml` says `mandatory: true`. After isolating, run `/exloom`: it asks once whether to use exloom on this branch. Say plainly when a branch is not gated, and never set `mandatory` yourself.
