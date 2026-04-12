---
name: systematic-debugging
description: Use when encountering any bug, test failure, or unexpected behavior before proposing fixes. Root-cause first, never patch symptoms.
---

# Systematic Debugging

## Overview

Debugging is not guessing. Every bug has a root cause, and the job is to find it — not to make the symptom disappear.

Patching symptoms is the fastest way to produce a codebase that nobody can reason about. A retry loop that masks a broken connection, a catch block that swallows a null pointer, a `--force` flag that bypasses a failing check — each one buries the evidence and guarantees the real bug surfaces again, harder to diagnose, at a worse time.

This skill enforces one rule above all: **fix the cause, not the manifestation.** Everything else follows from that.

The process below applies to every class of defect: failing unit tests, integration failures, flaky behavior in production, performance regressions, and data corruption. The steps are the same. The evidence required is the same.

---

## Process

Follow these seven steps in order. Do not skip to step 5 because the fix seems obvious — skipping steps is how wrong fixes get committed.

### Step 1: Reproduce reliably

A bug you cannot reproduce cannot be fixed. Before writing a single line of fix code:

- Run the failing test or reproduce the failing scenario manually.
- Confirm the failure is consistent. If it is intermittent, note the failure rate (e.g., "fails 3 of 5 runs").
- Document the exact repro steps: input, environment, sequence of actions.
- If the bug is in production and cannot be reproduced locally, capture the logs and identify the precise conditions that triggered it (request payload, config values, time of day, load level).

A reliable reproduction is your ground truth. Every hypothesis you form must be tested against it, and your fix must eliminate it.

### Step 2: Isolate to the smallest failing case

Large systems have many moving parts. Reduce the failure to the smallest possible unit:

- Strip the reproduction case down. Remove unrelated services, inputs, and config.
- If a test suite fails, identify the single test that captures the defect. If no test exists yet, write the smallest test that demonstrates the broken behavior — this becomes the regression test in step 7.
- If the failure only manifests in a complex integration scenario, binary-search the call chain: does component A produce correct output? Does the failure first appear in component B?

The smallest failing case is the lens. It strips away everything that is not the bug.

### Step 3: Form a hypothesis

Based on the evidence from steps 1 and 2, state a falsifiable hypothesis:

> "The failure is caused by X, which happens when Y, resulting in Z."

Be specific. "Something is wrong with the database layer" is not a hypothesis. "The connection pool is exhausted because connections are not released when an exception is thrown in the transaction block" is a hypothesis.

Write it down. This disciplines your thinking and lets you recognize when the evidence stops supporting it.

### Step 4: Test the hypothesis

Add targeted instrumentation — a log line, an assertion, a print statement — to confirm or refute your hypothesis. Do not add instrumentation everywhere; add it exactly where the hypothesis predicts the failure point is.

- If the evidence confirms the hypothesis, proceed to step 5.
- If the evidence refutes the hypothesis, return to step 3 with a revised hypothesis. Do not proceed to a fix until the hypothesis is confirmed.

This step prevents the most common debugging failure mode: fixing the thing you guessed was wrong instead of the thing that is actually wrong.

### Step 5: Fix at root cause

With a confirmed hypothesis, write the fix that addresses the root cause:

- Change only what is necessary. Minimal-impact fixes are easier to review and less likely to introduce regressions.
- If the root cause is in a layer you do not own (a library, a shared service, a platform), fix your usage of that layer rather than working around it, and file a bug upstream if appropriate.
- If the fix requires a refactor to apply cleanly, note that in the PR description — but do not let the refactor expand scope. Fix the bug first; refactor as a follow-up.

### Step 6: Verify the fix

The fix must resolve both the original symptom AND the smallest failing case from step 2:

- Re-run the exact repro steps from step 1. Confirm the symptom is gone.
- Run the smallest failing case from step 2. Confirm it passes.
- Run the full test suite. Confirm no regressions.
- If the fix changed any shared code path, manually verify the affected flows.

Do not skip this step. "It should work now" is not verification.

### Step 7: Add a regression test

If step 2 produced a test that did not previously exist, commit it alongside the fix. If the test already existed (i.e., the failing test was how the bug was found), ensure it remains in the suite and continues to pass.

A regression test is the long-term evidence that the root cause stays fixed. Without it, the same bug can be reintroduced silently.

---

## Evidence-Based Investigation

Never guess at the cause of a failure. Read the actual error.

When a test fails or an exception is thrown:
- Read the full stack trace from top to bottom. The topmost frame is where the exception was thrown; the frames below show how execution got there.
- Quote the specific error message and the specific file/line where the exception originates. This is the starting point for step 2.
- If the stack trace points into library code, read the frame just above it — that is your code calling the library incorrectly.

When behavior is wrong but no exception is thrown:
- Identify what the code actually produced versus what it should have produced. State both explicitly: "expected `[A, B]`, got `[A]`."
- Trace backward from the wrong output to the code that produced it.

When the failure is nondeterministic:
- Look for shared mutable state, missing synchronization, or time-dependent logic.
- Check whether the failure correlates with concurrency (test parallelism, thread count, load level).

The evidence is in the logs, the stack trace, and the actual output. Start there.

---

## Log Inspection

Logs are structured evidence. Read them before forming any hypothesis.

Expeed logging conventions are defined in `../references/expeed-logging-conventions.md`. Key points for debugging:

- **Correlation IDs:** Every request in Expeed services carries a correlation ID. When debugging a failure that spans services, find the correlation ID in the entry-point log line and trace it through all downstream services. Do not look at log lines in isolation.
- **Log levels:** `ERROR` means the system detected a definite failure. `WARN` means something unexpected but recoverable happened. A sequence of `WARN` lines before an `ERROR` often tells the story of the failure.
- **Structured fields:** Expeed log entries include structured fields (service, component, traceId, userId, etc.). Use these to filter. Do not scroll through unfiltered logs looking for the problem.
- **Timestamps:** When multiple services are involved, ensure timestamps are compared in the same timezone. Log timestamps in Expeed services are UTC.

When a failure spans service boundaries:
1. Find the correlation ID at the point the user-visible failure occurred.
2. Search all relevant service logs for that correlation ID.
3. Reconstruct the timeline from the earliest log entry to the last.
4. The root cause is almost always in the first service that logged an `ERROR` or the first place a `WARN` appears without a matching recovery log.

---

## Anti-Patterns

The following approaches produce codebases that cannot be maintained. Do not use them.

**Random retries without understanding why the operation failed.**
A retry that fixes the symptom without understanding the cause means the cause is still there, still happening, just being papered over. If retry logic is genuinely appropriate (transient network failure, for example), the decision to retry must be explicit, documented, and bounded. Infinite retry loops are never appropriate.

**Catch-and-ignore.**
```java
try {
    doSomething();
} catch (Exception e) {
    // ignore
}
```
This is not error handling. This is evidence destruction. If you do not know what to do with an exception, let it propagate or log it at ERROR level and re-throw.

**`--force` flags and safety bypass.**
If a check is failing, the check exists for a reason. Bypassing it to make progress is not progress — it is deferred failure. Read why the check exists before deciding whether to modify or bypass it.

**Bypassing tests to make CI green.**
A skipped or deleted test is a bug that was declared not to exist. If a test is failing, fix the code or fix the test. Deleting a test because it is inconvenient is a firing offense on production systems.

**"Works on my machine" as an explanation.**
This is the starting point of an investigation, not the conclusion of one. "Works on my machine" means there is an environment difference. Find it. Document it. Fix it so it works everywhere.

**Fixing the symptom instead of the cause.**
Adding a null check where a null pointer exception is thrown, without asking why the value is null, is a symptom fix. The null value came from somewhere. Find where.

---

## When to Ask for Help

Systematic debugging is not solo heroism. There are clear signals that you should bring in another engineer.

**After three hypotheses that the evidence does not support.**
If you have formed and tested three distinct hypotheses and none of them explain the observed behavior, you are missing information. A second set of eyes will often spot what you cannot see because you have been staring at the same code.

**After reading the surrounding code twice without making progress.**
If you have read the relevant code twice and still cannot form a plausible hypothesis, you need context you do not have — about the design intent, the history, or a domain constraint that is not visible in the code.

**When the bug crosses service boundaries you do not own.**
If the root cause appears to be in a service or component owned by another team, loop in that team before making assumptions about their internals. Do not guess at how their system works; ask.

**When fixing the bug would require changes to a shared contract.**
If the root cause is in a shared interface, API contract, or data schema, that change affects other teams. Raise it before writing the fix.

When asking for help: bring your evidence. State the repro steps, the smallest failing case, and the hypotheses you have already tested. "It's broken and I don't know why" is not a useful request for help. "Here's the failing test, here's the stack trace, here are the three hypotheses I've ruled out" is.
