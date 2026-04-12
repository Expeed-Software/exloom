# Expeed Coding Conventions

These are language-agnostic conventions. Stack-specific conventions live in the repo's own `CLAUDE.md`. When existing code conflicts with these conventions, the existing code wins — Expeed defaults apply to new code only.

---

## Naming

Names should communicate intent without requiring a comment. When you find yourself writing a comment to explain what a variable holds, rename the variable instead.

- Use descriptive names over abbreviations. `userAccountBalance` is always better than `uab` or `bal`.
- No Hungarian notation. Do not encode type information in names (`strName`, `bIsValid`, `lstItems` are all wrong).
- No single-letter names except conventional loop indices (`i`, `j`, `k`) and well-understood mathematical contexts.
- Functions and methods should be named with verbs that describe the action: `fetchUserById`, `validatePayload`, `sendNotification`.
- Types, classes, and variables should be named with nouns: `UserAccount`, `InvoiceRepository`, `paymentResult`.
- Boolean variables and functions should read as true/false statements: `isActive`, `hasPermission`, `canRetry` — not `active`, `permission`, `retry`.
- Avoid noise words that add no meaning: `dataObject`, `infoList`, `managerHelper`. Drop the suffix if it adds nothing.
- Consistent vocabulary: pick one word per concept and stick to it. Don't mix `fetch`/`get`/`retrieve` for the same operation across a codebase.

```
# Good
invoiceTotal = calculateSubtotal(lineItems) + calculateTax(lineItems)
userHasAdminRole = checkUserRole(user, Role.ADMIN)

# Bad
x = calc(li) + tax(li)
adminFlag = roleCheck(u, "admin")
```

---

## Error Handling

Errors are part of your API contract. Handling them is not optional and not boilerplate.

- Prefer explicit errors over exceptions where the language supports it. Languages like Go, Rust, and Kotlin's `Result` type make error paths visible at the call site. Use them.
- Never swallow errors silently. A caught exception that is discarded is a bug waiting to surface in production at the worst possible time.
- Log at the point of handling, not at every layer. If you catch an exception and rethrow it, do not log it — you will produce duplicate entries. Log once, at the layer that makes the final decision.
- Either bubble up or handle — never both. If you catch an error and rethrow it (even wrapped), do not also log the full stack trace at that layer. If you catch and handle it (mark as failed, return a default), do not also rethrow.
- Wrap third-party exceptions at integration boundaries. Your service should throw `PaymentGatewayUnavailableException`, not `StripeNetworkException`. Callers should not need to know your vendor.
- Error messages should be actionable for the operator and safe for the client. Never include stack traces, internal paths, or implementation details in responses surfaced to users.

```
# Good: explicit, visible, handled once
result, err := paymentGateway.Charge(amount)
if err != nil {
    log.Error("charge failed", "amount", amount, "err", err)
    return nil, ErrChargeFailed
}

# Bad: silent swallow
try:
    result = payment_gateway.charge(amount)
except Exception:
    pass  # This is never acceptable
```

---

## Dependency Injection

Explicit dependencies make code testable and honest about what it needs.

- Prefer constructor injection over field or property injection. Constructor injection makes dependencies visible, required, and mockable without reflection magic.
- Explicit over implicit: do not rely on framework magic to wire things up invisibly. If a dependency is required, declare it.
- Avoid service locators. Calling a global `ServiceLocator.get(PaymentGateway.class)` inside a method hides dependencies and makes testing painful. Pass them in.
- Keep constructors simple. A constructor should only assign fields. If construction requires async work, use a factory or initialization method.
- If a class has more than five injected dependencies, treat that as a signal that the class is doing too much and should be split.

```java
// Good: constructor injection
public class InvoiceService {
    private final InvoiceRepository repository;
    private final PaymentGateway gateway;
    private final NotificationService notifications;

    public InvoiceService(InvoiceRepository repository,
                          PaymentGateway gateway,
                          NotificationService notifications) {
        this.repository = repository;
        this.gateway = gateway;
        this.notifications = notifications;
    }
}

// Bad: field injection
public class InvoiceService {
    @Autowired
    private InvoiceRepository repository;  // hidden dependency, hard to test
}
```

---

## Immutability

Mutable shared state is the root of most concurrency bugs and many logic bugs.

- Immutable by default. Declare variables as final/const/val unless you have a specific reason to mutate them.
- Opt into mutability only when there is a measurable benefit (performance-critical code, builders, accumulators). Document why mutability was chosen.
- Prefer pure functions for transformations. A function that takes input and returns output without touching external state is trivially testable and safe to call from anywhere.
- Do not modify parameters. If a function receives a collection, return a new one rather than modifying the input. Callers do not expect their data to change.
- Value objects (money amounts, coordinates, identifiers, dates) should always be immutable.

```kotlin
// Good: immutable by default, transformation returns new value
data class Money(val amount: BigDecimal, val currency: Currency)

fun applyDiscount(price: Money, discountPercent: Int): Money {
    val factor = BigDecimal.ONE - (discountPercent.toBigDecimal() / BigDecimal(100))
    return price.copy(amount = price.amount * factor)
}

// Bad: mutating input
fun applyDiscount(price: Money, discountPercent: Int) {
    price.amount = price.amount * (1 - discountPercent / 100.0)  // mutates caller's data
}
```

---

## Imports & Organization

Clean imports signal a disciplined codebase. Chaotic imports signal debt.

- Group imports in three blocks, separated by a blank line: (1) standard library, (2) third-party dependencies, (3) internal project modules.
- Alphabetize within each group. This makes diffs clean and conflicts rare.
- No wildcard imports (`import com.example.*`, `from utils import *`). Wildcard imports hide where symbols come from and break when packages change.
- Remove unused imports. They are noise that misleads readers about what a class actually depends on.
- Keep imports at the top of the file. Inline imports (Python's `import x` inside a function) are acceptable only when necessary to avoid circular dependencies — document why when you do it.

```python
# Good
import os
import sys

import requests
from pydantic import BaseModel

from expeed.billing.models import Invoice
from expeed.billing.repository import InvoiceRepository

# Bad
from expeed.billing import *
import requests, os, sys
```

---

## Function Length & Complexity

Short, focused functions are easier to test, review, name, and reuse.

- Functions should do one thing. If you need "and" in the name (`fetchAndValidateUser`, `parseAndNormalizeAddress`), split the function.
- Target functions under 30 lines of meaningful code. This is a guideline, not a hard limit — some functions are legitimately longer. If a function exceeds 50 lines, question it.
- Cyclomatic complexity target is below 10. High cyclomatic complexity means many paths to test and many ways to be wrong. Refactor deeply nested conditionals into early returns, extracted functions, or data-driven dispatch.
- Prefer early returns over deeply nested conditionals. Guard clauses at the top of a function flatten the nesting and make the happy path clear.
- Avoid flag parameters. A boolean argument that switches behavior (`process(user, isAdmin=true)`) is a sign the function should be two functions.

```
# Good: early returns, single responsibility
def find_invoice(invoice_id: str, tenant_id: str) -> Invoice:
    if not invoice_id:
        raise ValueError("invoice_id is required")
    invoice = repository.find(invoice_id)
    if invoice is None:
        raise InvoiceNotFoundError(invoice_id)
    if invoice.tenant_id != tenant_id:
        raise AccessDeniedError()
    return invoice

# Bad: deeply nested, multiple concerns
def process(data, flag):
    if data:
        if flag:
            # ... 40 lines of interleaved logic
```

---

## Comments

Code should be as self-explanatory as possible. Comments fill in what the code cannot say.

- Explain *why*, not *what*. The code already shows what it does. Comments should explain the reasoning, constraints, and intent that the code cannot express: why a particular algorithm was chosen, why an edge case is handled a certain way, why a seemingly wrong thing is actually correct.
- Delete commented-out code. Use version control for history. Commented-out code creates confusion about whether something is intentionally disabled or accidentally left behind.
- No TODO comments without a ticket link. `// TODO: handle this edge case` is a promise with no accountability. `// TODO(EXP-1234): handle null tenant on legacy data` is actionable.
- Do not comment every line. A one-line comment above every statement is noise that makes real explanatory comments harder to find.
- Prefer doc comments on public APIs. Public functions, classes, and interfaces should have a brief doc comment explaining the contract, not the implementation.

```java
// Good: explains the why
// Legacy tenants created before 2023-01 may have null accountType.
// Treat null as STANDARD until migration EXP-4421 completes.
AccountType effectiveType = tenant.getAccountType() != null
    ? tenant.getAccountType()
    : AccountType.STANDARD;

// Bad: explains the what (the code already says this)
// Set effective type to tenant account type if not null, else STANDARD
AccountType effectiveType = tenant.getAccountType() != null
    ? tenant.getAccountType()
    : AccountType.STANDARD;
```

---

## Don't Do

These anti-patterns are explicitly prohibited in Expeed code. Reviewers treat these as blockers.

**Do not use field-level `@Autowired` in Spring.** It hides dependencies, requires reflection to inject, and makes unit testing without a Spring context painful. Use constructor injection. If the IDE generates field injection, change it.

**Do not use global mutable state.** Singletons that hold mutable data, static fields that accumulate values, and module-level variables that change at runtime all create hidden coupling and concurrency bugs. Pass state as parameters or inject it.

**Do not catch-and-ignore exceptions.** An empty catch block or a catch that only logs and swallows is almost always wrong. If you genuinely cannot handle an exception, let it propagate. If the exception cannot propagate (top-level handlers, background threads), log it at ERROR and ensure monitoring will alert.

**Do not return null to represent absence.** Use `Optional`, `Result`, or a sentinel pattern explicit in your type system. Returning null makes every caller responsible for null checks they may forget.

**Do not build SQL by string concatenation.** See `expeed-security-baseline.md`. This is both a convention violation and a security vulnerability.

**Do not commit secrets or configuration.** API keys, passwords, connection strings, and environment-specific URLs do not belong in code. Use environment variables or a secrets manager.
