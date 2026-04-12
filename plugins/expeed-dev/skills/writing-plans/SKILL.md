---
name: writing-plans
description: Use when you have a spec or requirements for a multi-step task — produces a handoff-ready plan that someone other than the author can execute without ambiguity.
---

# Writing Plans (Handoff-Ready)

## Overview

A plan is a contract between people. Rigorous enough that an executor other than the author can run it without asking clarifying questions mid-execution. Clear enough that a reviewer can approve it without guessing at intent. Specific enough that deviations from it are detectable.

Even solo plans benefit from this rigor: future-you is a different person. The version of you who executes tomorrow does not have the context of today's design session. Write the plan as if handing it to a capable colleague who was not in the room when the spec was written.

The team benefit is explicit: plans are how Expeed coordinates work across 200+ developers. An ambiguous plan produces inconsistent execution. A plan with "TBD" file paths produces an executor who has to guess. A plan without acceptance criteria produces disagreement about whether the work is done.

## Required Plan Sections

See `../references/expeed-plan-template.md` for the authoritative template. Every plan must include the following sections:

**Goal** — one to two sentences. What will be true after this plan is executed that isn't true now?

**Background** — why is this work happening? What spec or ticket does it trace to? Link to the spec document.

**Acceptance Criteria** — a numbered list of verifiable conditions. Each criterion can be checked as true or false after execution. Avoid subjective criteria ("looks good", "feels fast"). Prefer objective ones ("all existing tests pass", "endpoint returns 200 for valid input", "migration runs without errors").

**Non-Goals** — what this plan explicitly does not do. If it's not here, it's in scope.

**Files to Touch** — a complete list of every file that will be created or modified. Every entry is an exact path. No "the appropriate controller" or "the relevant test file". If you don't know the exact path, find it before writing the plan.

**Existing Patterns to Follow** — reference the brownfield patterns the executor must match. Name the specific files or functions that represent the canonical pattern. The executor reads these before starting.

**Tasks** — a numbered, ordered list of atomic steps. Each task is 2-5 minutes of work. Each task has a validation step the executor can run immediately after completing it.

**Edge Cases** — a list of non-obvious conditions the executor may encounter, and how to handle each. "What if X is null?" "What if the table already exists?"

**Executor FAQ** — anticipated questions and their answers, written before the question is asked. This is where you document the non-obvious decisions.

**Review Checklist** — what a reviewer should check when the plan is complete. Used by `expeed-dev:reviewing-code` and `expeed-dev:auditing-plan-fidelity`.

**Deviation Log** — a section the executor fills in during execution. Starts empty. The executor appends entries here when reality diverges from the plan.

## Process

Execute these steps in order:

- [ ] **1. Start from the spec.** Do not write a plan from a verbal description. The input to a plan is a written spec from `expeed-dev:brainstorming` or a documented ticket. If neither exists, stop and produce the spec first.
- [ ] **2. Identify acceptance criteria and non-goals first.** Before writing any tasks, define what "done" means and what is out of scope. Tasks that don't serve the acceptance criteria are out of scope.
- [ ] **3. Identify all files to touch.** Search the codebase. Find the exact paths. List every file that will be created, modified, or deleted. No ambiguity.
- [ ] **4. Identify existing patterns to follow.** Read the brownfield. Find the canonical implementations of the patterns the plan will use. Document them in the "Existing Patterns to Follow" section.
- [ ] **5. Enumerate edge cases.** For each task, ask: what could go wrong? What inputs might be unusual? What environmental conditions might differ? Document how each is handled — or explicitly mark it out of scope.
- [ ] **6. Write the executor FAQ.** Put yourself in the executor's position. What question will they have when they reach step 4? Answer it now, not during execution.
- [ ] **7. Write the review checklist.** What should the reviewer look for? This becomes the input to `expeed-dev:reviewing-code`.
- [ ] **8. Save to `docs/expeed-dev/plans/<ticket-id>-<topic>.md`.** Use the ticket ID if one exists. Use a descriptive kebab-case topic slug. Include the date in the filename: `YYYY-MM-DD-<ticket-id>-<topic>.md`.
- [ ] **9. Transition.** If this plan will be handed off to another person, invoke `expeed-dev:reviewing-plans` before handing it off. If executing yourself, move directly to `expeed-dev:executing-plans`.

## File Paths Always Exact

Every file path in a plan must be a full, unambiguous path resolvable from the repository root.

**Wrong:**
- "the service file"
- "an appropriate controller"
- "TBD — find the right place"
- "somewhere in the auth module"

**Right:**
- `src/auth/services/token-refresh.service.ts`
- `src/auth/controllers/auth.controller.ts`
- `tests/auth/token-refresh.service.test.ts`

If you write "TBD" in a file path, the plan is not ready. Find the path. If you genuinely cannot determine it before writing the plan, write a specific task whose only job is to find and record the path — and make all subsequent tasks depend on that finding.

## Tasks Must Be Bite-Sized

Each task in the plan should take 2-5 minutes to complete. If a task would take longer, break it into subtasks.

Each task must have:
- A clear, specific action ("Add `refreshToken()` method to `TokenService`")
- A validation step the executor can run immediately ("Run `npm test -- --grep 'TokenService'` and confirm it passes")

Do not write tasks like:
- "Implement the feature"
- "Write tests"
- "Update the relevant files"

These are ambiguous. An executor cannot check them off with confidence.

A correctly sized task list for a medium feature might have 8-15 steps. If you have fewer than 5, you probably combined steps. If you have more than 20, consider whether the feature needs to be split into multiple plans.

## Self-Review Before Handing Off

Before submitting the plan for review or beginning execution, run this self-review:

**Placeholder scan** — search the plan for "TBD", "TODO", "appropriate", "relevant", "find the right". Every occurrence is a defect. Fix it before proceeding.

**Consistency check** — do the tasks cover everything in the acceptance criteria? Is there an acceptance criterion with no corresponding task? Is there a task that doesn't map to any criterion (scope creep)? Resolve both.

**Spec coverage check** — read the spec. Does every requirement in the spec appear somewhere in the plan? If a spec requirement has no corresponding task, it's either missing from the plan or it should have been a non-goal.

**Brownfield alignment** — for each file to touch, confirm the plan respects existing patterns. If the plan deviates, the justification is explicit.

**Ambiguity check** — give the plan to your internal model of a competent developer who was not in the design session. Would they have questions? If yes, add them to the executor FAQ.

## Transition

Once the plan passes self-review:

**If executing yourself:**
Move directly to `expeed-dev:executing-plans`. The plan is your execution contract.

**If handing off to another person:**
Invoke `expeed-dev:reviewing-plans` first. Do not assign execution until the plan has been reviewed. An unreviewed plan is an unreliable contract — the executor may discover problems mid-execution that a reviewer would have caught upfront.
