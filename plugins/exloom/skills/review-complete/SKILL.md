---
name: review-complete
description: Used by /exloom; do not start it directly. Says which reviewers a change needs, how the review and fix rounds run, and what happens to each kind of finding.
---

# /review-complete

The review is run by the `exloom:run` script, which `/exloom` starts. It dispatches the reviewers, hands their findings to the fixer and asks for the verify pass. A reviewer returns its verdict to the script and a hook records it in `.claude/reviews/<branch>.verdicts/<agent>.json`. Nobody records a verdict by hand, and a reviewer dispatched outside the run records nothing.

## 1. Who reviews

`exloom_required_reviewers HEAD` prints the list; `exloom_risk HEAD` says why. It is derived from the diff and cannot be lowered.

| Change | Reviewers |
|---|---|
| normal | `l1-reviewer` |
| risky: an API, route or deployment surface, or five or more files | + `adversarial-reviewer` |
| risky security: auth, tenancy, secrets, crypto, a migration, a dependency, exloom's own settings | + `security-auditor` |

`l1-reviewer` reads the whole branch first. The others follow with its findings, so they do not report them again. A reviewer is told the branch, the commit, the diff and the spec, and nothing about what to look for.

If the repository has architecture, data-model, DB or API docs, follow `exloom:maintaining-reference-docs`, or note `- Doc impact: none — <reason>` in the checklist. The gate only warns here.

## 2. A rejected review

The open findings go to `exloom:fixer`, verbatim. After its commit the tests run again, and the same reviewer verifies the fix range, answering every earlier finding by the reference it was given. A finding stays open until a verify pass marks it addressed or the person accepts it.

There are `max_rounds` fix rounds (`.exloom.yml`, default 3). After that `/exloom` reaches `accept` and the person decides each open finding by click. Never write that decision into the checklist; text there is not read.

A finding is a defect report, not a work order. A proposed design — a new check, abstraction, helper or class-wide fix — is for a ticket: recommend `Accept: fix later, with a ticket`.

## 3. When the loop is over

When every required reviewer's last verdict is APPROVED with nothing open, the branch is ready. No extra round to be thorough.

Minor, out-of-scope and pre-existing findings go to `.claude/reviews/<branch>.ledger.md` automatically: no decision, no round, no fixing during the loop. After the final review, tick each item with the user — fixed, ticket id, or dropped.

The run rebuilds the report from the records and commits `.claude/reviews/` in one commit. If that commit fails, stop and show why; never retry with a hook or signature skipped.

**Bypass.** Only the user may set `EXLOOM_REVIEW_SKIP=1` in their `settings.json` `env`; never set it yourself. It writes `.claude/reviews/<branch>.bypass.json`: commit that file.
