---
name: requesting-review
description: Use when opening a pull request or marking work ready for review — produces an Expeed-format PR body with plan link, deviations, and test evidence.
---

# Requesting Review

## Overview

A pull request is a communication artifact, not just a code delivery mechanism. The goal of the PR body is to give reviewers everything they need to review the change effectively, without making them read the code twice to understand what they are looking at.

The most common review delays at Expeed are caused by PRs that do not explain context — reviewers have to ask why the change was made, what the plan was, what was tested, and what was not. Every round of clarifying questions adds a review cycle.

This skill produces an Expeed-format PR body that answers those questions upfront. A good PR body does not describe what the diff shows — reviewers can see the diff. It explains what, why, and how; where the implementation deviated from the plan; and what evidence exists that the change works.

---

## Prerequisites

Before opening a PR or marking work ready for review, the following must be true:

1. **`expeed-dev:verification-before-completion` has been run.** The full checklist (or abbreviated checklist for trivial changes) must have been completed. The test evidence from that checklist is the test evidence in the PR body — do not re-run or reconstruct it.

2. **All tests pass.** The test suite must be green. A PR with known failing tests is not ready for review. If tests are failing for reasons unrelated to this change, that context must be included in the PR body explicitly.

3. **If a plan existed, it has been updated with any deviations.** The plan file reflects what was actually built, not what was originally intended. The PR body links to the plan and lists deviations — but the plan file is the canonical record.

4. **The branch is up to date with the target branch.** Conflicts that reviewers discover during review are unnecessary friction. Resolve them before requesting review.

If any of these prerequisites are not met, do not open the PR. Fix the gap first.

---

## PR Body Structure

Follow the structure defined in `../references/expeed-commit-pr-format.md`. The required sections are:

1. Summary
2. Plan link (if a plan existed)
3. Deviations from plan
4. Test evidence
5. Screenshots (if the change affects UI)
6. Review checklist

Each section is described in detail below. Do not omit sections — if a section is not applicable (e.g., no plan existed), write "N/A" rather than deleting the heading. This makes it visually clear the section was considered, not forgotten.

---

## How to Write a Summary

The summary answers three questions: **what** was changed, **why** it was changed, and **how** it was implemented. Two to three sentences per question. Not more.

**What:** Describe the change at the level of behavior, not code. "Adds retry logic to the payment gateway client" not "adds a for loop in PaymentGatewayClient.java."

**Why:** State the business or technical reason. "The payment gateway returns transient 503 errors under load that were causing order failures" not "to handle errors." The why is the context a reviewer needs to evaluate whether the change is reasonable.

**How:** Describe the approach taken at a high level. "Uses exponential backoff with jitter, capped at 3 retries and 5 seconds total. Retries are only triggered for 5xx responses; 4xx responses are not retried." This tells reviewers what to look for and lets them flag if the approach has problems without having to reverse-engineer it from the code.

Do not write what the diff shows. The reviewer can see that the method signature changed. They cannot see that the reason it changed was because the existing signature made the new behavior impossible to test — write that.

Bad summary:
> Updated PaymentGatewayClient to add retry handling. Modified the request method and added retry configuration.

Good summary:
> **What:** Adds exponential-backoff retry logic to the payment gateway client for transient server errors.
> **Why:** The gateway returns 503 under peak load, causing order failures for customers. This was identified as the root cause of the elevated error rate in the checkout flow over the past two weeks.
> **How:** Retries 5xx responses up to 3 times with exponential backoff (100ms, 200ms, 400ms) with jitter. 4xx responses are not retried. Total retry window is capped at 5 seconds. Configuration is externalized to `application.yml` under `payment.gateway.retry`.

---

## Deviations Section

If a plan existed for this work, this section lists every place the implementation differed from the plan.

Format each deviation as:
> **Plan step [N]:** [What the plan specified] → [What was actually implemented] — [Reason for deviation]

If there were no deviations, write: "No deviations. Implementation matches the plan."

If there was no plan, write: "No plan existed for this change."

Do not omit this section. A reviewer who knows a plan existed will go looking for it — and if they find deviations that are not documented, they will wonder what else is undocumented.

Examples of deviations that belong here:
- A different data structure was used than the plan specified, because the planned structure had a concurrency issue discovered during implementation.
- An additional migration was added that was not in the plan, because a schema constraint was discovered that blocked the planned approach.
- A planned step was skipped because the functionality it would have implemented was already present.

Deviations are not failures. They are normal. Document them so reviewers can evaluate whether they are appropriate.

---

## Test Evidence

Paste the exact output from the verification step. Do not paraphrase.

Format:
```
Command: <exact command run>
Exit code: <exit code>
Output summary: <key lines from output>
```

For test suites, include the line that shows pass/fail counts. For linters, include the exit code and the count of errors/warnings. For build commands, include the compilation success line.

If multiple commands were run, include all of them.

This section is not optional and cannot be filled with prose. "All tests pass" is not test evidence. The command, exit code, and output are the evidence.

---

## Screenshots

Required if the change affects any user-visible UI — including admin interfaces, dashboards, and developer-facing web tools.

Include:
- Before screenshot (if the UI existed before the change)
- After screenshot
- Annotations if the change is subtle or the screenshot alone does not convey what changed

If the change does not affect any UI, write "N/A."

---

## Review Checklist

Include the standard Expeed review checklist as checkboxes in the PR body. This gives reviewers a structured starting point and makes it clear which items the author has already considered.

The checklist is defined in `../references/expeed-review-checklist.md`. Embed the checklist in the PR body with each item as an unchecked box — the reviewer checks them off as they work through the review.

Do not pre-check items on behalf of the reviewer. The review checklist is for the reviewer, not the author. The author's self-verification is covered by `expeed-dev:verification-before-completion`.

---

## After Opening the PR

Opening the PR is not the end of the task. The following must happen after the PR is opened:

**Assign reviewers.** Every PR needs at least one assigned reviewer before it can be merged. For changes to shared services or shared infrastructure, include the relevant team lead. Do not rely on passive notification (e.g., tagging in a comment) — use the reviewer assignment mechanism of the platform so the reviewer knows they are responsible.

**Link in the ticket system.** The PR must be linked to the ticket or issue it addresses. If the ticket tracking system does not auto-link based on branch name or PR title, add the link manually. This traceability is required for sprint tracking and for post-incident analysis.

**Respond to comments within the team's SLA.** Expeed's review SLA is defined in the team agreements. Unanswered review comments are the most common cause of PRs that stall in review. If a comment requires more than a trivial response, acknowledge it ("Looking into this, will reply by EOD") so the reviewer knows it is not being ignored.

**Do not merge without approval.** Bypassing the review process because the change seems obviously correct is not acceptable. The review process exists for reasons beyond catching bugs — it maintains team awareness and prevents knowledge silos. If a review is taking too long, escalate through the team, not around the process.
