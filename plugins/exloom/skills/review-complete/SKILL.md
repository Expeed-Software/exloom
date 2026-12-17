---
name: review-complete
description: Used by /exloom at its review, fix and push steps; do not start it directly. Names the reviewers the change needs, gives the exact dispatch prompts, and records the result.
---

# /review-complete

A reviewer counts only by the verdict it records itself in `.claude/reviews/<branch>.verdicts/<agent>.json`; never write one by hand. No checklist: refuse and point the user to `/exloom`.

## 1. Who reviews

`exloom_required_reviewers HEAD` prints the list; `exloom_risk HEAD` says why. It is derived from the diff and cannot be lowered.

| Change | Reviewers |
|---|---|
| normal | `l1-reviewer` |
| risky: an API, route or deployment surface, or five or more files | + `adversarial-reviewer` |
| risky security: auth, tenancy, secrets, crypto, a migration, a dependency, exloom's own settings | + `security-auditor` |

`l1-reviewer` must cover the code being pushed; the others are dispatched again only when a later commit changes the risky code.

If the repository has architecture, data-model, DB or API docs, follow `exloom:maintaining-reference-docs`, or note `- Doc impact: none — <reason>` in the checklist. The gate only warns here.

## 2. Dispatch

`l1-reviewer` alone, first, once over the whole branch. Then `adversarial-reviewer` and `security-auditor` in parallel, once, with the L1 findings. Set `model` to `exloom_reviewer_model <agent>`.

**Send exactly this:**

```
Review branch <branch> at <sha>. Diff: git diff <merge-base>...<sha>
<one line naming what the change is for — the ticket title is enough>
Spec: <the path in **Spec:**, or none>
```

For the second-stage reviewers, add only:

```
L1 already reported and these are being handled, so do not re-report them:
  <file:line> — <one line each>
```

After a fix, re-dispatch in verify mode. `<last-reviewed-sha>` is the `"head"` of that reviewer's last verdict line:

```
Verify fixes on branch <branch>. Fix range: <last-reviewed-sha>..<sha>
Previous findings:
<the Critical and Important finding lines of its last report, verbatim: the lines the fixer was given, never a Minor one>
```

Do not steer a reviewer: say nothing about what to look for, what to ignore, a severity, what you changed, or what you verified.

## 3. A rejected review

**The fix is made by `exloom:fixer`, not this session.** Dispatch it with exactly:

```
Fix these review findings on branch <branch>, round <n>. Findings, verbatim:
<the open finding lines: exloom_open_findings prints them>
```

Then commit, run `record-tests.sh`, and verify. A finding stays open until a verify pass marks it addressed or the person accepts it: a fresh review that does not mention it does not close it.

There are `.claude/exloom-max-rounds` review passes (default 3): the review and two fix rounds. After that `/exloom` reaches `accept` and the person decides each open finding by click. Never write that decision into the checklist; text there is not read.

A finding is a defect report, not a work order. A proposed design — a new check, abstraction, helper or class-wide fix — is for a ticket: recommend `Accept: fix later, with a ticket`.

## 4. When the loop is over

When every required reviewer's last verdict is APPROVED with nothing open, ship. No extra round to be thorough.

Minor, out-of-scope and pre-existing findings go to `.claude/reviews/<branch>.ledger.md` automatically: no decision, no round, no fixing during the loop. After the final review, tick each item with the user — fixed, ticket id, or dropped.

## 5. Record it

Verdicts, answers and ledger ticks stay uncommitted until the push step of `/exloom`. There, rebuild the report from the records, never by hand, then commit `.claude/reviews/` in one commit:

```bash
exloom_render_report "$(git rev-parse --abbrev-ref HEAD)"
git add .claude/reviews/
git commit -m "chore(review): record the review of <branch-name>"
```

If the commit fails, stop and show why; never retry with a hook or signature skipped.

**Bypass.** Only the user may set `EXLOOM_REVIEW_SKIP=1` in their `settings.json` `env`; never set it yourself. It writes `.claude/reviews/<branch>.bypass.json`: commit that file.
