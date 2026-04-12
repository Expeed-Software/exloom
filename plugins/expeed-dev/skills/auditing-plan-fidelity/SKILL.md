---
name: auditing-plan-fidelity
description: Use after plan execution and before code review — compares the actual diff to the plan and produces a drift audit report.
---

# Auditing Plan Fidelity

## Overview

Given a plan and a git diff, this skill answers three questions:

1. Was the plan followed?
2. Where did it deviate, and was the deviation recorded and justified?
3. Are the acceptance criteria met?

Expeed's workflow assumes plans are the source of truth for what work was supposed to happen. Code review (`expeed-dev:reviewing-code`) focuses on quality and correctness. Fidelity auditing focuses on scope — did the executor do what was agreed?

Separating these two concerns means reviewers spend time on code quality rather than reconstructing intent from the diff.

## When to Use

- **Required:** Before any `expeed-dev:reviewing-code` on work that had a written plan.
- **Run by:** The PR author before requesting review, or the reviewer as their first step if the author didn't run it.
- **Skip when:** No written plan existed (e.g., hotfix with no plan). In that case, go directly to code review.

The audit report is posted as the first comment on the PR before the review begins. This gives the reviewer full context before they read a single line of code.

## Inputs

Two inputs are required before running this skill:

**1. Plan file path**
The `.md` plan file as approved by `expeed-dev:reviewing-plans`. Usually in `.claude/plans/` or similar. If the path is unknown, check recent commits for the plan file or ask the PR author.

**2. Diff range**
The git range covering the entire branch:
```bash
git diff main...HEAD
```

For a specific PR, use:
```bash
gh pr diff <PR-number>
```

If neither is available, ask the author to provide the branch name and run the diff locally.

## Process

### Step 1: Read the Plan's "Files to Touch" Section

Extract every file listed in the plan's "Files to Touch" section. Categorize each entry:
- Modifications (no marker)
- New files (marked `[new]`)
- Deletions (marked `[delete]`)

This is your expected change set.

### Step 2: Compare to Files Actually Changed

From the diff, extract the set of files actually modified, added, or deleted.

Produce three lists:

- **In plan, not changed:** Files the plan said to modify but the diff does not touch.
- **Changed, not in plan:** Files the diff touches but the plan does not mention.
- **Changed as planned:** Files present in both.

Files in the "In plan, not changed" category may be acceptable (e.g., a planned change turned out to be unnecessary). Each must have an explanation in the Deviation Log.

Files in the "Changed, not in plan" category are always flagged. If they are in the Deviation Log with justification, they pass. If not, they are an unrecorded deviation.

### Step 3: Verify Acceptance Criteria

Read each acceptance criterion from the plan. For each one, determine:

- **Verified:** The diff and/or test output confirms the criterion is met.
- **Unverified:** Cannot determine from the diff alone — needs manual check (note what to check and where).
- **Deviated:** The criterion is not met, and the Deviation Log either records why or omits it.

Do not mark a criterion "Unverified" as a failure — some criteria require runtime verification. List what needs to be manually checked and by whom.

### Step 4: Review the Deviation Log

Read the plan's "Deviation Log" section. For each entry:

- Does it describe what changed and why?
- Was it a justified simplification, a scope discovery, or a necessity?
- Was it significant enough that the reviewer needs to know?

Entries without a "why" are flagged as incomplete. Entries that describe scope additions (not simplifications) require explicit approval — the reviewer must confirm whether they are in scope.

### Step 5: Produce Audit Report

Compile the results into the structured format below.

## Audit Report Format

Post this as a PR comment before requesting review. Do not inline it in the PR description — it belongs as a separate comment so it's distinguishable from author context.

```markdown
## Plan Fidelity Audit

**Plan:** [path to plan file] (commit: [sha])
**Diff range:** `git diff main...HEAD` ([N files changed, +X/-Y])
**Audit verdict:** [PASS | PASS WITH NOTES | FAIL]

---

### Files: In Plan, Not Changed
| File | Status |
|------|--------|
| `src/foo.ts` | Deviation Log entry present — [reason] |
| `src/bar.ts` | NOT in Deviation Log — requires explanation |

_Empty if all planned files were changed._

---

### Files: Changed, Not in Plan
| File | Status |
|------|--------|
| `src/baz.ts` | Deviation Log entry present — [reason] |
| `src/qux.ts` | NOT in Deviation Log — unrecorded deviation |

_Empty if no out-of-plan files were changed._

---

### Acceptance Criteria
| Criterion | Status | Notes |
|-----------|--------|-------|
| POST /api/sessions returns 200 | Verified | Covered by AuthControllerTest |
| Page load < 2s at P95 | Unverified | Needs manual check in staging |
| All existing tests pass | Verified | CI green |

---

### Deviation Log Review
| Entry | Completeness | Reviewer Action |
|-------|-------------|-----------------|
| "Skipped Redis — used in-memory cache instead" | Complete | Note for reviewer: verify this is acceptable for scope |
| "Added error handling for null user" | Incomplete (no why) | Author must add justification |

---

### Verdict

**PASS** — All planned files changed, no unrecorded deviations, all verifiable criteria confirmed.

**PASS WITH NOTES** — Minor items for reviewer awareness, no blockers. Notes: [list].

**FAIL** — Audit cannot proceed to code review. Blockers:
- [specific issue 1]
- [specific issue 2]
```

## Verdict Definitions

**PASS:** All items verified. No unrecorded deviations. All verifiable acceptance criteria met. Reviewer can proceed to code review immediately.

**PASS WITH NOTES:** One or more acceptance criteria are "Unverified" (requiring manual check), or deviation log entries exist that the reviewer should be aware of, but no blockers. Reviewer proceeds with notes in hand.

**FAIL:** One or more of the following:
- Files changed but not in plan AND not in Deviation Log
- Acceptance criteria are deviated from AND not in Deviation Log
- Deviation Log entries incomplete (no justification)
- Files in plan not changed AND not in Deviation Log

A FAIL means the PR author must update the Deviation Log (or revert the unplanned changes) before code review begins.

## Handoff to Reviewing Code

Once the audit report is posted:

1. If verdict is FAIL: comment on the PR tagging the author with the blockers. Do not begin code review.
2. If verdict is PASS or PASS WITH NOTES: comment "Fidelity audit complete — proceeding to code review." Then invoke `expeed-dev:reviewing-code`.

The code reviewer reads the audit report first. This tells them:
- What the plan intended
- What actually changed
- What deviations exist and whether they are justified
- What acceptance criteria still need manual verification

They do not need to reverse-engineer intent from the diff.

## Related Skills

- `expeed-dev:reviewing-plans` — the upstream gate; plan must be approved before execution begins
- `expeed-dev:executing-plans` — execution produces the Deviation Log this skill reviews
- `expeed-dev:reviewing-code` — the downstream gate; runs after this skill
