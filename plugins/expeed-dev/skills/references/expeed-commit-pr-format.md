# Expeed Commit & PR Format

Expeed uses Conventional Commits. Consistent commit and PR format makes changelogs automatable, code review scannable, and release history meaningful. These conventions apply to all repositories under the Expeed organization.

---

## Commit Messages

Commit subjects follow Conventional Commits format:

```
<type>(<scope>): <subject>
```

**Type** — what kind of change this is:

| Type | Use for |
|------|---------|
| `feat` | A new feature or capability |
| `fix` | A bug fix |
| `docs` | Documentation-only changes |
| `style` | Formatting, whitespace, missing semicolons — no logic change |
| `refactor` | Code restructuring that neither fixes a bug nor adds a feature |
| `test` | Adding or correcting tests |
| `chore` | Build process, tooling, dependency updates, CI config |
| `perf` | A change that improves performance |
| `ci` | CI/CD pipeline changes |

**Scope** — optional, in parentheses. Should be a module, package, or domain area: `(billing)`, `(auth)`, `(invoice-api)`. Keep it short and consistent within a repo. If the change is truly cross-cutting, omit the scope rather than using `(all)` or `(global)`.

**Subject** rules:
- Imperative mood: "add", "fix", "remove" — not "added", "fixing", "removes".
- No capital letter at the start.
- No period at the end.
- Maximum 72 characters including type and scope.
- Describe what the commit does, not what you did: "add retry logic to payment gateway" not "I added retry logic".

```
# Good
feat(billing): add retry logic to payment gateway client
fix(auth): correct token expiry calculation for DST transitions
refactor(invoice): extract line-item discount to separate method
chore: upgrade jackson to 2.17.1

# Bad
Fixed a bug                           ← no type, past tense, vague
feat: Added the new payment feature.  ← past tense, capital, period
update stuff                          ← no type, no scope, meaningless
```

---

## Commit Body

If the subject line is not enough to convey the why, add a body.

- Leave exactly one blank line between the subject and the body.
- Wrap at 72 characters per line.
- Explain *why* the change was made, not *what* it does. The diff shows what changed; the body explains the reasoning.
- Reference tickets at the end of the body: `Closes EXP-1234` or `Relates to EXP-5678`.

```
fix(auth): correct token expiry calculation for DST transitions

The previous implementation used wall-clock subtraction which gave
incorrect expiry times during the spring DST transition. Tokens
issued in the hour before the clock change would expire immediately
rather than after the configured TTL.

Switched to Duration arithmetic which is DST-safe.

Closes EXP-4231
```

---

## PR Title

The PR title follows the same format as a commit subject:

```
<type>(<scope>): <subject>
```

Same rules apply: imperative mood, no period, max 72 characters. The PR title becomes the squash merge commit message, so it must stand on its own.

If the PR contains multiple types of changes, use the dominant type. A PR that is 90% `feat` with a small `fix` is a `feat`.

---

## PR Body Structure

Every PR must include a body with the following sections. Omit a section only if it genuinely does not apply — note its omission rather than silently skipping it.

```markdown
## Summary

2–3 sentences describing what this PR does and why. Assume the reader
knows the codebase but not the ticket. This is what someone will read
in 6 months to understand why this change was made.

## Plan link

Link to the implementation plan or ticket: https://linear.app/expeed/EXP-1234

## Deviations from plan

List any deviations from the approved plan or ticket description.
"None" is a valid entry and confirms the implementation matches the plan.

## Test evidence

Commands run and output summary. Paste the relevant portion — do not
paste 500 lines of passing tests. Show that the specific changes in this
PR are covered and working.

```
./gradlew test --tests "*.InvoiceServiceTest"
> Task :test
InvoiceServiceTest > applyDiscount_withValidPercent_returnsDiscountedTotal PASSED
InvoiceServiceTest > applyDiscount_withZeroPercent_returnsOriginalTotal PASSED
BUILD SUCCESSFUL in 4s
```

## Screenshots

(If UI changes) Before/after screenshots or a screen recording.
Delete this section for backend-only PRs.

## Checklist

- [ ] Follows expeed-coding-conventions.md
- [ ] Error paths use expeed-error-envelope.md format
- [ ] Logging follows expeed-logging-conventions.md
- [ ] No secrets or PII in code or test fixtures
```

---

## Examples

### Feature PR

```markdown
## Summary

Adds support for multi-currency invoices in the billing service. Invoices
can now carry line items in different currencies; a conversion rate is
stored at invoice creation time. This unblocks international customer
onboarding tracked in EXP-3100.

## Plan link

https://linear.app/expeed/EXP-3100

## Deviations from plan

The plan specified storing conversion rates in a separate `exchange_rates`
table. After reviewing with the team, rates are stored directly on the
invoice line item to avoid coupling billing reports to the exchange rate
schedule. A comment in the migration notes this decision.

## Test evidence

```
./gradlew test --tests "*.MultiCurrencyInvoiceTest"
MultiCurrencyInvoiceTest > createInvoice_withMixedCurrencies_storesConversionRates PASSED
MultiCurrencyInvoiceTest > totalInBaseCurrency_withMultipleCurrencies_convertsCorrectly PASSED
BUILD SUCCESSFUL in 6s
```

## Checklist

- [x] Follows expeed-coding-conventions.md
- [x] Error paths use expeed-error-envelope.md format
- [x] Logging follows expeed-logging-conventions.md
- [x] No secrets or PII in code or test fixtures
```

---

### Bug fix PR

```markdown
## Summary

Fixes a token expiry calculation bug that caused tokens issued during the
spring DST transition to expire immediately. Affected users saw repeated
401 errors for approximately 1 hour on the night of the clock change.
See incident INC-0821 for full timeline.

## Plan link

https://linear.app/expeed/EXP-4231

## Deviations from plan

None.

## Test evidence

Added regression test `AuthServiceTest.tokenExpiry_duringDSTTransition_usesConfiguredTTL`.

```
./gradlew test --tests "*.AuthServiceTest"
AuthServiceTest > tokenExpiry_duringDSTTransition_usesConfiguredTTL PASSED
AuthServiceTest > tokenExpiry_standardTime_usesConfiguredTTL PASSED
BUILD SUCCESSFUL in 3s
```

## Checklist

- [x] Follows expeed-coding-conventions.md
- [x] Error paths use expeed-error-envelope.md format
- [x] Logging follows expeed-logging-conventions.md
- [x] No secrets or PII in code or test fixtures
```

---

### Refactor PR

```markdown
## Summary

Extracts discount calculation logic from InvoiceService into a dedicated
DiscountCalculator class. No behavior change — this is pure restructuring
to make the upcoming tiered pricing work (EXP-3400) easier to implement
without a 400-line method.

## Plan link

https://linear.app/expeed/EXP-3380

## Deviations from plan

None.

## Test evidence

All existing InvoiceService tests pass unchanged. Added unit tests directly
on DiscountCalculator for the extracted logic.

```
./gradlew test --tests "*InvoiceService*" --tests "*DiscountCalculator*"
BUILD SUCCESSFUL in 5s — 24 tests passed, 0 failed
```

## Checklist

- [x] Follows expeed-coding-conventions.md
- [x] Error paths use expeed-error-envelope.md format
- [x] Logging follows expeed-logging-conventions.md
- [x] No secrets or PII in code or test fixtures
```
