---
name: review-init
description: Used by /exloom at its init step; do not start it directly. Creates .claude/reviews/<branch>.md, confirms the base branch, and commits it so it is visible in the PR.
---

# /review-init

Refuse on `main`, `master`, `dev` or `develop`, and if `.claude/reviews/<branch>.md` already exists: continue in it, or delete it explicitly to start over.

## 1. Load the library and check the files can be committed

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
exloom_ignored_settings "$(git rev-parse --abbrev-ref HEAD)"
```

Each path printed is git-ignored, so the gate could never pass. If any, stop and show the list with the minimum fix:

```
.claude/*
!.claude/reviews/
!.claude/exloom-*
```

## 2. The risk

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
exloom_fork_point HEAD
exloom_risk HEAD; echo " ${_EXLOOM_RISK_REASONS}"
```

Show the risk, its reason and `git diff --stat <fork-point>...HEAD`. Nothing is recorded: the push gate derives it again, so it cannot be lowered. No base found (return 1): step 3 must set `**Base branch:**`.

## 3. Confirm the base branch

With one candidate, a single main-line branch (`main`, `master`, `dev`, `develop`) local or remote, use it and do not ask. Record it as `origin/<name>` when the repository has a remote: with a remote, a local branch is never accepted as the base. Otherwise exloom guesses the base from a fixed list of names, often wrongly. Show the distance to the nearest remote branches:

```bash
for r in $(git for-each-ref --format='%(refname:short)' refs/remotes/origin); do
  mb=$(git merge-base HEAD "$r" 2>/dev/null) || continue
  echo "$(git rev-list --count "$mb..HEAD") $r"
done | sort -n | head -6
```

Offer the nearest few with their counts and mark the one currently used. Where the repository has a main line (`main`, `master`, `dev`, `develop`), a base can only be one of those, as an `origin/` branch when there is a remote; any other name is ignored and the base is derived. Do not pick the nearest yourself: a colleague's branch forked from this one is nearer. This field can lower the risk, so if the choice shrinks the change a lot, ask once whether the work really forked there.

## 4. Create and commit the checklist

Generate it; never hand-fill a template:

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
exloom_render_report "$(git rev-parse --abbrev-ref HEAD)"
```

In `.claude/reviews/<branch>.md` set `**Base branch:**` (the confirmed branch, or leave `auto`), and `**Spec:**` and `**Plan:**` when the branch has them, else `none`. Stage only that file and commit `chore(review): initialize review report for <branch-name>`.

Tell the user the checklist is committed and that `/exloom` asks the start questions next.
