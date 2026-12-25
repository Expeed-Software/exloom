---
name: review-complete
description: Used by /exloom; do not start it directly. Says which reviewers a change needs, how the review and fix rounds run, and what happens to each kind of finding.
---

# /review-complete

The review is run by the `exloom:run` script, which `/exloom` starts. It dispatches the reviewers, hands their findings to the fixer and asks for the verify pass. A reviewer returns its verdict to the script and a hook records it in `.claude/reviews/<branch>.verdicts/<agent>.json`. Nobody records a verdict by hand, and a reviewer dispatched outside the run records nothing.

## 1. Who reviews

`exloom_required_reviewers HEAD` prints the list; `exloom_risk HEAD` says why. It is derived from the diff and the request, and cannot be lowered.

| Change | Reviewers |
|---|---|
| normal | `l1-reviewer` |
| risky: changes an HTTP route or API endpoint; the task guards against a harmful outcome | + `adversarial-reviewer` |
| risky security: a dependency manifest or a deserialization entry point; data migration; changes exloom's own settings; changes how git shows files; the task is about auth, secrets, permissions or crypto; the changed code touches auth, secrets or crypto | + `security-auditor` |

The others run alongside `l1-reviewer`, and are asked again when a later commit changes risky code. A reviewer is told the branch, the commit, the diff and the spec, and nothing about what to look for.

## 2. A rejected review

The open findings go to `exloom:fixer`, verbatim. After its commit the tests it touched run, and the same reviewer verifies the fix range, answering every earlier finding by the reference it was given. A finding stays open until a verify pass marks it addressed or the person accepts it.

There are three fix rounds. After that, or sooner when the fixer says a finding needs a decision or changes nothing, `/exloom` reaches `accept` and the person decides each open finding by click. Never write that decision into the checklist; text there is not read.

A finding is a defect report, not a work order. A proposed design — a new check, abstraction, helper or class-wide fix — is for a ticket: recommend `Accept: fix later, with a ticket`.

## 3. When the loop is over

When every required reviewer's last verdict is APPROVED with nothing open, the branch is ready. No extra round to be thorough.

Advisory and pre-existing findings are listed in the pull request note under "Found, not changed here", with no decision or fix. Only a HIGH pre-existing finding of the security auditor is asked of the person.

The run rebuilds the report from the records and commits `.claude/reviews/` in one commit. If that commit fails, stop and show why; never retry with a hook or signature skipped.

**Bypass.** Only the user may set `EXLOOM_REVIEW_SKIP=1` in their `settings.json` `env`; never set it yourself. It writes `.claude/reviews/<branch>.bypass.json`: commit that file.
