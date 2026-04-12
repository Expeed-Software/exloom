---
name: reviewing-plans
description: Use before handing off a plan to someone else — verifies the plan is unambiguous, complete, and executable by a non-author.
---

# Reviewing Plans

## Overview

This skill is the approval gate between plan authorship and plan execution. Its central question: "Can someone who doesn't know what the author was thinking execute this plan without ambiguity?"

Plans that skip review create execution drift — the executor fills gaps with their own assumptions, which may contradict the author's intent. By the time the mismatch surfaces in code review, rework is expensive. Reviewing a plan takes minutes. Reworking code takes hours.

This skill applies both when plan author and executor are different people (the default Expeed workflow) and when a developer is self-reviewing before solo execution of any complex plan.

## When to Use

- **Required:** Any plan where author and executor are different people — run this before assigning the executor.
- **Strongly recommended:** Solo execution of any plan with 5+ steps, external dependencies, or architectural decisions.
- **Skip when:** The change is trivial (single file, single function, no behavior impact) and has no written plan.

If a plan exists and work is about to start, this skill runs first.

## Checklist

Work through each item in order. Every item must pass for the plan to be approved.

### 1. Required Sections Present

Open `../references/expeed-plan-template.md` and verify the plan has every required section:

- `## Goal` — one sentence, problem not solution
- `## Context` — why now, what triggered this
- `## Approach` — the chosen solution, not all alternatives
- `## Files to Touch` — explicit list (see item 3)
- `## Acceptance Criteria` — observable outcomes (see item 2)
- `## Non-Goals` — explicit scope exclusions (see item 5)
- `## Edge Cases` — enumerated, each with a disposition (see item 5)
- `## Deviation Log` — empty at plan time, filled during execution
- `## Review Checklist` — agreed items the reviewer will check (see item 8)
- `## Executor FAQ` — anticipated ambiguities pre-answered (see item 7)

Missing section = automatic rejection. Do not score other items if sections are absent.

### 2. Acceptance Criteria Are Observable and Testable

Each criterion must be independently verifiable by someone other than the author. Check each criterion against this test: "Can I determine pass/fail without asking the author?"

Failing patterns:
- "The feature works correctly" — not testable
- "Performance is acceptable" — no threshold
- "Code is clean" — subjective
- "Users can log in" — acceptable if paired with a specific test path

Passing patterns:
- "Endpoint `POST /api/sessions` returns 200 with a valid JWT for valid credentials"
- "Page load time under 2s at P95 on the staging environment"
- "All existing tests pass, zero new failures"
- "Migration runs without error on a copy of production data"

### 3. Files to Touch Are Exact Paths

The "Files to Touch" section must list exact relative paths from the repo root, not directory names or glob patterns.

Failing:
- "the auth module"
- "service layer files"
- `src/services/**`

Passing:
- `src/services/AuthService.java`
- `src/controllers/SessionController.java`
- `src/test/services/AuthServiceTest.java`

New files must be clearly marked as `[new]`. Deleted files marked as `[delete]`. Everything else is a modification.

### 4. Existing Patterns Referenced (Brownfield Check)

For each file listed as modified, verify the plan acknowledges the existing pattern in that file and explains how the change fits it. The plan must not propose a different pattern just because the author prefers it.

Ask: "Does this plan respect what's already there?"

If the plan introduces a new pattern, it must explicitly justify the deviation and note that it applies only to new code.

### 5. Edge Cases Enumerated with Dispositions

Every non-happy-path scenario the executor might encounter must be listed. For each edge case, the plan must state one of:
- **Handled:** description of how
- **Out of scope:** explicit reason
- **Caller's responsibility:** which upstream system handles it

Minimum edge cases to check for (prompt the reviewer; not all apply to every plan):
- Null / empty inputs
- Concurrent execution
- External service unavailability
- Large data sets or rate limits
- Permission / auth failures
- Partial failure (some records succeed, some fail)
- Rollback or undo path

### 6. Non-Goals Are Explicit

The plan must say what it will NOT do. Non-goals prevent scope creep during execution and clarify review scope.

Vague non-goals are insufficient: "out of scope" without specifics fails.

Passing:
- "This plan does not address password reset flows — tracked in issue #214"
- "Performance optimization of existing queries is out of scope"
- "Mobile UI is not included; desktop only"

### 7. Executor FAQ Anticipates Ambiguities

Read the plan as if you were the executor seeing it for the first time with no prior context. Write down every question that comes to mind. Then check whether the FAQ section answers them.

Common questions to probe:
- "What do I do if X file doesn't exist yet?"
- "Which environment does this target first?"
- "What's the expected behavior when Y condition occurs?"
- "Is Z a blocker or can I proceed without it?"

If the FAQ misses obvious questions, flag them in the rejection with suggested answers for the author to provide.

### 8. Review Checklist Agreed

The "Review Checklist" section is what the code reviewer will use in `expeed-dev:reviewing-code`. Verify it:
- Is specific to this change (not just generic "check for bugs")
- Covers the acceptance criteria from item 2
- Names any security, performance, or migration concerns
- Is short enough to actually be used (5-10 items max)

### 9. No TBDs or Placeholders

Search the plan for: `TBD`, `TODO`, `FIXME`, `???`, `fill in later`, `to be determined`. Each occurrence is an automatic rejection item.

The author must resolve every placeholder before the plan is approved. If a decision genuinely cannot be made yet, that is a blocker — execution should not start.

## Rejection Criteria

Any single checklist item failing is grounds for rejection. Do not give a "partial approval" — a plan is either ready or it isn't.

When rejecting:

1. State clearly: "Plan rejected — cannot proceed to execution."
2. List each failing item by section name and checklist number.
3. For each failure, provide specific feedback: quote the offending text and explain what is missing or wrong.
4. Suggest the correction where possible (e.g., rewrite a vague acceptance criterion into a passing one).
5. Do not rewrite the plan yourself. Return it to the author with the feedback.

Example rejection output:

```
Plan rejected — 3 items require attention before execution can begin.

Item 2 (Acceptance Criteria): "API responds correctly" is not testable.
Suggest: "POST /api/users returns 201 with a user ID in the body for valid input."

Item 3 (Files to Touch): "auth module" is not an exact path.
Suggest: List specific files — e.g., src/auth/AuthService.ts, src/auth/AuthController.ts.

Item 9 (No TBDs): "Approach: TBD on whether to use Redis or Memcached" must be resolved before execution.
```

## Outcomes

### Approved

When all 9 checklist items pass:

1. Add an approval note at the top of the plan file:
   ```
   <!-- Reviewed: [date] by [reviewer] — APPROVED -->
   ```
2. Assign the executor and share the plan file path with them directly.
3. Executor should confirm receipt and ask any remaining questions before starting — this is the last opportunity to catch ambiguity without touching code.

### Rejected

1. Return the plan to the author with structured rejection feedback (see Rejection Criteria above).
2. Author revises and re-submits.
3. Re-review covers only the items that failed — no need to re-check items that passed.
4. If a plan requires more than two review cycles, escalate: the underlying issue is usually under-specified requirements, not a writing problem.

## Related Skills

- `expeed-dev:writing-plans` — use before this skill to produce a plan worth reviewing
- `expeed-dev:executing-plans` — use after this skill once the plan is approved
- `expeed-dev:auditing-plan-fidelity` — use after execution to verify the plan was followed
