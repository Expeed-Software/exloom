---
name: executing-plans
description: Use when you have a written plan to execute — runs tasks in order, flags any deviation inline, and refuses to improvise.
---

# Executing Plans

## Overview

Executing plans is disciplined execution of a written plan. The plan is the contract. The executor's job is to fulfill the contract — not to improve it, reinterpret it, or take shortcuts through it.

This skill works whether you wrote the plan or are picking it up from someone else. The rules are the same in both cases. The defining rule: **flag deviations, don't improvise.**

When reality diverges from what the plan says — a file has moved, a test fails in an unexpected way, a dependency is missing — the correct response is to log the deviation and pause. Not to figure it out and keep going. Unlogged improvisation during execution is the primary source of plan-reality gaps that `expeed-dev:auditing-plan-fidelity` exists to catch.

The team benefit: when execution is disciplined and deviations are logged, the plan document becomes a history of what was decided vs. what actually happened. Future developers can read it to understand why the code is the way it is. That context is otherwise lost.

## Before Starting

Do not begin execution until all of these are true:

- [ ] **Read the plan in full.** Do not start at step 1 without reading to the end. Step 8 may constrain how you do step 2. An edge case at the bottom may be relevant to a decision you'll make in the first task.
- [ ] **Confirm the plan is unambiguous.** If any task is unclear, has a "TBD" in a file path, or uses language like "appropriate" or "relevant" without specifics — the plan is not ready for execution. Stop. Return it to the author with the specific ambiguities listed.
- [ ] **Confirm environment readiness.** Does the development environment match what the plan assumes? Required tools installed, dependencies present, database accessible, test suite passing before any changes? Establish a clean baseline before touching anything.
- [ ] **Refuse to start on an ambiguous plan.** It is not the executor's job to resolve author-level ambiguity. If the plan has gaps, the author needs to close them. Starting anyway produces improvised execution that cannot be audited or reproduced.

## During Execution

- **One step at a time.** Complete and validate each task before starting the next. Do not parallelize tasks unless the plan explicitly says they can run in parallel.
- **Mark checkboxes as complete.** Update the plan document as you go. Each completed task gets a checkbox. This makes it possible to resume a partially executed plan and to audit what was done.
- **Read sibling files before writing new code.** Before implementing a task that creates or modifies a file, read the surrounding files in the same module. Match naming conventions, error handling patterns, logging patterns, and code organization. Brownfield discipline applies during execution, not just during planning.
- **Run the validation step after each task.** Every task in a well-written plan has a validation step. Run it. If it fails, do not proceed to the next task. Log a deviation and pause.
- **When reality diverges from the plan, log a deviation and pause.** Do not work around it silently. Do not decide that what you found is close enough. Log it (see format below) and get guidance before continuing.

## Deviation Log Format

Append to the plan's Deviation Log section using this format:

```
### Deviation [N] — [Date] [Time]

**Step:** Task [number] — [task title]
**Expected:** [What the plan said would be true]
**Found:** [What was actually found]
**Action taken:** [What was done, if anything, before pausing]
**Resolution needed:** [The specific question or decision the author needs to make]
**Status:** [Paused | Resolved — [brief resolution summary]]
```

Every field is required. A deviation log entry with "it was different so I fixed it" in the Action taken field is not acceptable — that means improvisation happened, which is exactly what the log exists to prevent.

If the deviation is minor and the resolution is obvious, the executor may resolve it immediately but must still log it. A resolved deviation is still a deviation. The author should know.

## When to Stop and Ask

Stop execution and seek guidance when any of the following are true:

**Ambiguity you cannot resolve from the plan.**
The task says "update the existing query" but there are three queries in the file. The plan does not specify which. This is not the executor's decision to make. Log it and ask.

**Missing context.**
A task references a file or function that doesn't exist. A dependency is not installed. An environment variable is not set. Do not invent a substitute. Log it and ask.

**Test failure not addressed in the plan.**
If running the validation step fails in a way the plan does not anticipate, do not proceed. The plan may need updating, or there may be a pre-existing failure that should be diagnosed first.

**Scope expansion temptation.**
You notice something nearby that seems like it should also be changed. This is scope creep. Do not do it. Note it in the deviation log as "out of scope observation" and keep executing the plan as written. Scope changes belong in a new plan.

**Conflicting signals in the codebase.**
You found two different patterns for the same thing. The plan doesn't specify which to follow. Log it and ask — do not pick one arbitrarily.

## Completion

The plan is complete when all of the following are true:

- [ ] Every task in the plan has a checked checkbox.
- [ ] Every deviation has an entry in the Deviation Log with a status of Resolved.
- [ ] The validation step for the final task has been run and passed.
- [ ] No out-of-scope changes were made.

Once these are true, transition to `expeed-dev:verification-before-completion`. Do not claim the work is done before running that skill. Execution completing is not the same as the work being correct.
