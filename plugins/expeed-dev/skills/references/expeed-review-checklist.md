# Expeed Code Review Checklist

Reviewers use this checklist for every code review. Items are rated by severity (blocker / major / minor / nit). Use your judgment — not every item applies to every PR, and context matters. The goal is to ship correct, maintainable, secure code, not to fail PRs on process.

---

## Correctness

These checks confirm the code does what it claims to do.

**Blocker**
- [ ] Does the implementation match what the ticket/plan describes? If there are deviations, are they documented in the PR body?
- [ ] Are there logic errors in the core paths (off-by-one, wrong operator, incorrect branching)?
- [ ] Does the code break any existing functionality that is not covered by tests in this PR?

**Major**
- [ ] Are the stated acceptance criteria from the ticket demonstrably met?
- [ ] Are edge cases mentioned in the plan or ticket handled? (null inputs, empty collections, boundary values, concurrent access)
- [ ] If the code is async or concurrent, is there a race condition or ordering issue?

**Minor**
- [ ] Does the code behave correctly for empty/zero/minimum inputs even if not explicitly required?
- [ ] Are there any unreachable code paths or dead branches?

---

## Tests

Code without tests is a promise with no verification.

**Blocker**
- [ ] Is there test coverage for the new or changed behavior? A PR that adds logic without tests should not merge unless there is a documented, approved reason.
- [ ] Do the tests actually assert the behavior described in the ticket, or do they only test the implementation path?

**Major**
- [ ] Are new code paths (branches, error handlers, edge cases) covered?
- [ ] Are tests testing behavior rather than implementation details? Tests that assert internal state or call order are brittle.
- [ ] Would the tests catch a regression if this code were quietly reverted?

**Minor**
- [ ] Are test names descriptive enough to explain what scenario is being tested?
- [ ] Are there flaky tests — tests that pass non-deterministically due to timing, ordering, or random data?
- [ ] Are there tests that will fail if an unrelated piece of code changes (excessive coupling in test setup)?

**Nit**
- [ ] Are test helper methods and shared fixtures clearly named and scoped?
- [ ] Is test data meaningful rather than `foo`, `bar`, `test123`?

---

## Security

Security issues found in review are the cheapest security issues to fix. Refer to `expeed-security-baseline.md` for full details.

**Blocker**
- [ ] Is user-supplied input validated at the boundary before being used in queries, commands, or file paths?
- [ ] Are there any secrets (API keys, passwords, tokens) hardcoded or checked in?
- [ ] Are authentication checks present on all new endpoints or message handlers?
- [ ] Is authorization enforced (does the caller have the right to do this to this resource)?
- [ ] Is SQL constructed by string concatenation at any point?

**Major**
- [ ] Is output escaped appropriately to prevent XSS in rendered content?
- [ ] Is there a CSRF exposure on new state-changing endpoints (POST/PUT/DELETE/PATCH)?
- [ ] Does the code log or return PII or secrets that it should not?
- [ ] Are new dependencies free from known critical vulnerabilities (check Snyk/Dependabot output)?

**Minor**
- [ ] Are error messages safe to return to clients (no stack traces, internal paths, or implementation details)?
- [ ] Are rate limits or resource consumption limits in place where user-controlled input drives processing?

---

## Performance

Performance bugs are often invisible in tests and devastating in production.

**Major**
- [ ] Are there N+1 query patterns? (a query inside a loop that iterates over query results)
- [ ] Are there unbounded loops that could process an attacker-controlled or unexpectedly large number of items?
- [ ] Are there large in-memory collections built from database queries that could exhaust heap under realistic load?

**Minor**
- [ ] Is there unnecessary blocking I/O in an async or non-blocking context?
- [ ] Are database queries indexed for the access pattern being used?
- [ ] Is there unnecessary work repeated on every request that could be cached or precomputed?

**Nit**
- [ ] Are there micro-optimizations that add complexity without demonstrable benefit? (Premature optimization is a code quality problem too)

---

## Readability

Code is read far more often than it is written.

**Major**
- [ ] Are names (variables, functions, classes) clear enough that the code explains itself without a comment?
- [ ] Would a developer unfamiliar with this area understand the intent within a few minutes of reading?

**Minor**
- [ ] Are functions focused on one responsibility, or are multiple concerns mixed together?
- [ ] Are comments explaining *why* rather than *what*? Is there commented-out code that should be deleted?
- [ ] Is there dead code (unreachable branches, unused variables, disabled functionality)?
- [ ] Is the code's level of abstraction consistent? (Mixing high-level orchestration with low-level implementation details in the same function)

**Nit**
- [ ] Are there long functions that could be meaningfully extracted?
- [ ] Is there duplicated logic that could be extracted into a shared function?
- [ ] Are magic numbers or strings named as constants?

---

## Expeed Conventions

These checks verify alignment with Expeed standards. Reviewers apply these to new code only — do not block PRs for pre-existing convention violations unless the PR touches that code directly.

**Major**
- [ ] Does the code follow `expeed-coding-conventions.md`? Specifically: no field-level `@Autowired`, no global mutable state, no catch-and-ignore.
- [ ] Are errors returned using the `expeed-error-envelope.md` format for any new or changed HTTP error paths?
- [ ] Does logging follow `expeed-logging-conventions.md`? Correct levels, structured fields, no PII, traceId propagated?

**Minor**
- [ ] Does the code follow the existing patterns in the repo (naming, layering, error handling) rather than introducing a new pattern without discussion?
- [ ] Are new dependencies consistent with the existing stack or explicitly justified?

**Nit**
- [ ] Are imports organized per `expeed-coding-conventions.md`?
- [ ] Are function and variable names consistent with the terminology used in the rest of the codebase?

---

## Severity Ratings

**Blocker — must fix before merge.**
The PR introduces a security vulnerability, data loss risk, correctness defect that will fail acceptance criteria, or missing tests for critical paths. The reviewer requests changes and expects a revision before the PR is approved.

**Major — should fix before merge.**
The issue is significant enough that it will likely surface as a bug, a performance problem, or a maintainability headache. The reviewer requests changes. Exceptions require explicit discussion and agreement between reviewer and author.

**Minor — fix if easy, otherwise track.**
The issue is real but low-impact. The reviewer leaves a comment. The author may fix in this PR, create a follow-up ticket, or explain why the suggestion does not apply. No revision required.

**Nit — author's call.**
Style, naming, or organization preference. The reviewer flags it. The author is free to accept or decline. Reviewers should not pile on nit comments — if there are more than five nits on a PR, consider whether the team should update a linter rule or convention document instead of leaving repeated manual feedback.

---

## Reviewing Etiquette

These are not checklist items but matter for a healthy review culture.

- Comment on the code, not the author. "This function is hard to follow" not "you made this confusing."
- Distinguish between required changes and suggestions. Use severity ratings or explicit language ("blocking concern" vs "optional suggestion").
- Approve with confidence or request changes — "approved, but..." messages create ambiguity about whether the author should re-request review.
- Respond to all comments before re-requesting review. If you disagree, say so explicitly rather than ignoring the comment.
- Timebox reviews: aim to complete review within one business day of being requested.
