---
name: review-gate
description: Used by /exloom when closing work (done, ready, shipping, pushing, opening a PR); do not start it directly. Describes the push gate and the three guarantees it checks.
---

# Review Gate

When exloom is on, a `PreToolUse` hook blocks `git push` and PR creation (shell and GitHub MCP) until three guarantees hold for the branch. That is the only gate: nothing blocks a completion claim, freezes the working tree, or gates a source edit.

Matching is text-based and binds this session only. exloom judges a push before it runs, so the push must be the whole command: `git push origin <branch>`, and `gh pr create --head <branch> --title … --body …` with literal text. Anything else that holds a push — a `cd` or a commit in front, a second command after, a variable, a command that only mentions one — is refused; a commit whose message mentions a push is not. See [failure-modes.md](failure-modes.md) and [rationale.md](rationale.md).

## The three guarantees

| | Guarantee | Met by | A person may accept instead |
|---|---|---|---|
| G1 | A person approved the spec | their click on `Approve spec <path>?`, for the spec as it is now | no, except by a headless run, shown as accepted: a quick fix, bug fix or change to existing code needs none |
| G2 | The final code was reviewed | every required reviewer's APPROVED, recorded by the run's hook; `l1-reviewer`'s must cover the pushed code, the others the risky code | yes: one click per open finding |
| G3 | The tests pass | the tests the project runs for a branch, run by `exloom:tester` on the pushed code and recorded by the run's hook | only "no test is proved to catch the change", by click |

`exloom_guarantees <checklist> <tip>` prints each as `met`, `accepted` or `not met`, with the reason. The report in `.claude/reviews/<branch>.md` shows the same lines, so a reader of the pull request sees which were accepted and by which click.

Every one is read from a recorded event: a person's click, a reviewer's verdict returned to the run, a test run. Nothing you write in the checklist is read. Records only grow: one removed or cut back blocks the push.

## Risk — derived from the diff and the request, never declared or lowered

| Change | Reviewers |
|---|---|
| normal | L1 |
| risky: changes an HTTP route or API endpoint; the task guards against a harmful outcome | L1 + adversarial |
| risky security: a dependency manifest or a deserialization entry point; data migration; changes exloom's own settings; changes how git shows files; the task is about auth, secrets, permissions or crypto; the changed code touches auth, secrets or crypto | L1 + adversarial + security |

## The proof and the smoke test

The proof runs on a risky change, or when the person chose `Prove it`. The smoke test is recommended only when a screen changes, and skipped when only tests or docs changed or the person chose `Skip it`.

- **The proof**: `exloom:tester` runs the tests the branch changed on the old code (they must fail because the changed behaviour is missing) and on the branch (they must pass), and the run's hook records `PROVED`, `NOT_PROVED`, `NOT_TESTABLE` or `NOT_RUNNABLE` (the tests cannot be compiled or loaded without the change). On `NOT_PROVED` the push waits until a person accepts that.
- **The smoke test**: the command run and what it printed, recorded by `record-smoke.sh`. A failure is fixed and committed, and the review then covers that commit.

The gate proves a reviewer ran, never that the review was good.

## Bypass

`EXLOOM_REVIEW_SKIP=1` in the user's `settings.json` `env` is the user's choice; never set it yourself. The hook writes `.claude/reviews/<branch>.bypass.json`: commit it with the change.

## Entry points

`/exloom` is the only one to start: `/review-init`, `/smoke-test` and `/review-complete` are its steps, and doing them by hand produces no records: a verdict counts only from the `exloom:run` script that `/exloom` starts. `/exloom-setup` sets a repository up once.
