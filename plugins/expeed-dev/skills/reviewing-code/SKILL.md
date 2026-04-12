---
name: reviewing-code
description: Use when reviewing a pull request or someone else's code — applies Expeed's consistency checklist with severity ratings and flags conflicts with existing repo conventions.
---

# Reviewing Code

## Overview

Code review is a consistency gate. Its job is not just to catch bugs — it is to ensure that every merged change is aligned with the team's standards, coherent with the existing codebase, and safe to maintain by people who were not present when it was written.

The problem with unstructured review is that it is personality-dependent. Some reviewers focus on style. Some focus on architecture. Some focus on tests. Some leave only compliments. The result is that the same change gets different levels of scrutiny depending on who reviews it, which means consistency is an accident rather than a guarantee.

At Expeed, every reviewer uses this checklist. Feedback is severity-rated so that authors know which comments are blockers and which are suggestions. The goal is calibrated, predictable review — not a gatekeeping exercise and not a rubber stamp.

---

## Before Reviewing

**If a plan existed for this work, invoke `expeed-dev:auditing-plan-fidelity` before starting the code review.**

Plan fidelity audit answers the question: "Did the implementation do what was planned?" Code review answers the question: "Is the implementation correct and consistent?" These are different questions and they should not be conflated.

Running the plan fidelity audit first means that when you get to code review, you already know whether any deviations are documented and whether the scope is what was agreed. This lets you focus the code review on correctness and conventions rather than rediscovering what was and was not planned.

If no plan existed (as is common for smaller changes and bug fixes), proceed directly to the checklist.

---

## The Checklist

The authoritative Expeed review checklist is in `../references/expeed-review-checklist.md`. Run every category. Do not skip categories because the change seems unrelated — a performance-focused change can still have a security issue; a UI change can still break a contract.

The categories are:

### Correctness

- Does the code do what the PR description says it does?
- Are the logical conditions correct? (Off-by-one errors, inverted predicates, short-circuit evaluation assumptions.)
- Are all code paths handled? (null returns, empty collections, error branches, timeout paths.)
- Does the code handle concurrent access correctly if more than one thread or process can reach it?
- Are there any obvious race conditions or TOCTOU (time-of-check/time-of-use) issues?
- Does the code behave correctly at the edges of its input range?

### Tests

- Is there a test for the new or changed behavior?
- Does the test actually test what it claims to test? (Read the assertion, not just the test name.)
- Does the test cover the failure path, not just the happy path?
- Is there a regression test if this change was prompted by a bug?
- Are tests isolated? (Do they depend on execution order, shared state, or specific external conditions?)
- Would these tests catch a naive regression — e.g., if the implementation were reverted?

### Security

- Is user-supplied input validated and sanitized before use?
- Are there any SQL injection, command injection, or XSS vectors introduced?
- Are secrets, credentials, or PII handled correctly? (Not logged, not returned to clients, not stored in plain text.)
- Are authentication and authorization checks in the right place?
- Does the change expose any new attack surface?

### Performance

- Are there any obvious O(n²) or worse algorithms on data sets that could be large?
- Are there any N+1 query patterns introduced?
- Is anything done synchronously that should be done asynchronously?
- Are any unbounded collections being loaded into memory?
- Are external service calls appropriately bounded (timeouts, circuit breakers)?

### Readability

- Can an engineer unfamiliar with this code understand what it does without reading surrounding files?
- Are variable and method names accurate and meaningful?
- Is complex logic commented? (Not what the code does — why it does it that way.)
- Is the code structured so that the happy path is easy to follow and error handling does not obscure it?
- Are there any code smells: deeply nested conditions, methods longer than they need to be, classes with too many responsibilities?

### Expeed Conventions

- Does the code follow Expeed's naming, structure, and style conventions for this language and layer?
- Does it use established abstractions (shared utilities, base classes, platform libraries) rather than reinventing them?
- Does error handling follow the project's established patterns?
- Does logging follow `../references/expeed-logging-conventions.md` — structured fields, correct levels, correlation IDs?
- Are any new dependencies introduced? If so, do they overlap with existing dependencies?

---

## Severity Ratings

Every comment must include a severity tag. This is not optional. Untagged comments force authors to infer severity, which leads to either over-reacting to suggestions or under-reacting to blockers.

### Blocker

The change must not be merged as-is. The issue is a defect, a security vulnerability, a correctness problem, or a violation of a non-negotiable convention.

> Example: Missing authentication check on a state-modifying endpoint. Incorrect transaction boundary that can leave data in an inconsistent state. Hardcoded production credential.

### Major

The change should not be merged without addressing this, but the issue does not rise to a security or correctness defect. Significant design problems, missing tests for a non-trivial behavior change, or clear violations of established patterns.

> Example: No test for the error path of a complex operation. A new N+1 query pattern in a high-traffic code path. A public API method that lacks sufficient documentation for callers.

### Minor

The change can be merged, but addressing this would meaningfully improve the code. The author should address it or explicitly acknowledge the tradeoff.

> Example: A method name that is technically accurate but misleading. A missed opportunity to use a shared utility. A comment that would clarify non-obvious logic.

### Nit

Purely stylistic or preference-level feedback. The author can take it or leave it. Do not request changes for nit-level feedback.

> Example: Preferred formatting within the space allowed by the style guide. Synonym preference in a variable name. Removing a blank line.

---

## Handling Conventions Conflicts

The most common source of reviewer/author friction is conventions conflicts: the reviewer applies Expeed's standard convention, but the existing code in the repository uses a different pattern established before the convention was written.

The rule is: **brownfield code wins by default.** Existing conventions in the repository take precedence over the Expeed default unless there is a specific reason to migrate.

When you encounter a conflict between an Expeed convention and an existing repo pattern:

1. **Flag it explicitly.** Do not silently apply either standard. Note the conflict: "Expeed standard is X; this repo uses Y. This PR is consistent with the repo pattern."

2. **Do not auto-prefer either.** It is not your call as a reviewer to decide that this PR should be the migration point. That decision affects the whole repo and everyone working in it.

3. **Ask the author which convention should win for this repo.** If the author is the person who established the repo pattern, they own this decision. If neither of you established the pattern, escalate to the person who did.

4. **Document the decision in the repo's CLAUDE.md.** Once a decision is made about which convention applies in a given repo, record it in that repo's `CLAUDE.md` under a conventions section. This prevents the same conflict from being re-litigated in every future PR.

This process is especially important for:
- Error handling patterns (checked vs. unchecked exceptions, Result types vs. exceptions, etc.)
- Logging patterns (field names, log levels, structured vs. unstructured)
- Test structure (setup/teardown patterns, assertion styles, naming conventions)
- API response formats (envelope vs. naked, error shape, pagination)

---

## Review Output Format

Each comment must follow this structure:

```
[SEVERITY] [CATEGORY] — Line <N> (or "overall")

<Observation>

<Specific suggestion or question>
```

Example:

```
[BLOCKER] [SECURITY] — Line 47

The `userId` parameter is concatenated directly into the SQL string without sanitization. This is a SQL injection vulnerability.

Replace with a parameterized query: `jdbcTemplate.queryForObject("SELECT * FROM users WHERE id = ?", userId, User.class)`.
```

Example:

```
[MINOR] [READABILITY] — Line 112

The condition on line 112 reads as a double negative (`!isNotExpired()`). This is easy to misread.

Consider renaming to `isExpired()` and inverting the condition to `if (isExpired())`.
```

**Line references are required for all line-level comments.** "There's a SQL injection somewhere" is not a useful review comment. "Line 47, SQL injection" is.

**Suggestions or questions are required for all Blocker and Major comments.** Do not tell the author there is a problem without giving them at least a direction for resolving it.

---

## When to Request Changes vs. Comment

Use the platform's "Request Changes" mechanism only when there are Blocker or Major comments. For Minor and Nit comments, use the plain "Comment" mechanism.

This is important for two reasons:

First, it signals urgency accurately. If every PR has changes requested over a nit, the "request changes" state loses its meaning and authors start dismissing it.

Second, it respects the author's time. A PR blocked on a nit comment is a PR that cannot be merged while someone waits for a reviewer to re-approve a one-word variable rename. That is unnecessary process friction.

When all Blocker and Major items are resolved:
- If the author addressed the items with changes, re-review those specific sections.
- Do not re-review the entire PR unless the fixes introduced new concerns.
- Approve once blockers and majors are resolved; outstanding Minor and Nit items do not block approval.

Do not use the approval to signal agreement with every line of code. Use it to signal that the change is safe to merge. Those are different things.
