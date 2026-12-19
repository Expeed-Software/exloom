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
| G1 | A person approved the spec | their click on `Approve spec <path>?`, for the spec as it is now | no: a quick fix, bug fix or change to existing code needs none |
| G2 | The final code was reviewed | every required reviewer's APPROVED, recorded by the run's hook; `l1-reviewer`'s must cover the pushed code, the others the risky code | yes: one click per open finding |
| G3 | The tests pass | `record-tests.sh` running the pinned command on the pushed code, exit 0; or the repository hands tests to CI (`ci` in `.exloom.yml`) | only "no test is proved to catch this risky change", by click |

`exloom_guarantees <checklist> <tip>` prints each as `met`, `accepted` or `not met`, with the reason. The report in `.claude/reviews/<branch>.md` shows the same lines, so a reader of the pull request sees which were accepted and by which click.

Every one is read from a recorded event: a person's click, a reviewer's verdict returned to the run, a test run. Nothing you write in the checklist is read. Records only grow: one removed or cut back blocks the push.

## Risk — derived from the diff, never declared or lowered

| Change | Reviewers |
|---|---|
| normal | L1 |
| risky: an API, route or deployment surface, or five or more files | L1 + adversarial |
| risky security: auth, tenancy, secrets, crypto, a migration, a dependency manifest, a deserialization entry point, exloom's own settings | L1 + adversarial + security |

A repository can teach the rule its own vocabulary in `.exloom.yml`: [repository-policy.md](repository-policy.md).

## Optional checks, off by default

The smoke test runs when the person chose it at the start of the branch, or `smoke_test` in `.exloom.yml` makes it the default. The proof is switched on by `proof.enabled`.

- **The proof**: `scripts/prove-change-is-tested.sh` runs the tests at the base (must pass), at the base with your tests (must fail), and with both (must pass), and reports `n of m criteria proved`. It blocks only a risky change with nothing proved, until a person accepts that.
- **The smoke test**: the command run and what it printed, recorded by `record-smoke.sh`. Nothing is committed for it.

The gate proves a reviewer ran, never that the review was good.

## Bypass

`EXLOOM_REVIEW_SKIP=1` in the user's `settings.json` `env` is the user's choice; never set it yourself. The hook writes `.claude/reviews/<branch>.bypass.json`: commit it with the change.

## Entry points

`/exloom` is the only one to start: `/review-init`, `/smoke-test` and `/review-complete` are its steps, and doing them by hand produces no records: a verdict counts only from the `exloom:run` script that `/exloom` starts. `/exloom-setup` sets a repository up once.
