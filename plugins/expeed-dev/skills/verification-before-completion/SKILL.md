---
name: verification-before-completion
description: Use when about to claim work is complete, fixed, or passing, before committing or creating PRs — requires running verification commands and confirming output before success claims.
---

# Verification Before Completion

## Overview

"Done" is a claim that requires evidence, not a feeling.

The most common failure mode in software delivery is announcing completion before the work is actually complete. This happens when success is measured by whether the code was written rather than whether the code works. It produces false confidence, broken deployments, and rework that costs more than the original task.

This skill defines what "done" means at Expeed and what evidence is required before the word can be used. No PR gets opened, no task gets closed, and no ticket gets moved to Done without this checklist having been run.

The checklist is not bureaucracy. Each item exists because skipping it has caused production incidents.

---

## The Checklist

Run all eight items before claiming completion. For trivial changes, see the abbreviated process at the end of this skill.

### 1. Re-read every file created or modified in this session

Open each file and read it from top to bottom. Look for:
- Leftover TODO comments or placeholder values you intended to replace.
- Dead code from an earlier approach that was superseded.
- Logic that made sense when you wrote it but does not hold up on re-read.
- Missing error handling in code paths that were added quickly.

This step catches the errors that code review would catch, before the reviewer has to.

### 2. List every hardcoded value and declare its disposition

A hardcoded value is any literal that is not a named constant: numbers, strings, URLs, hostnames, port numbers, counts, sizes, timeouts, magic strings, file paths.

For each one found, state explicitly: **should this be configurable, or is it a genuine constant?**

A timeout of `30_000` milliseconds buried in a service client is not a constant — it is a configuration value that belongs in application config. A buffer size of `4096` for a specific protocol message format may be a genuine constant because it is defined by the protocol.

Make the declaration, then act on it. Configurable values that belong in config must be moved before the work is considered done.

### 3. List every assumption about the runtime environment

State every assumption the code makes that is not enforced by the code itself:

- Single instance vs. multiple instances (does this code work correctly if two instances run concurrently?)
- Operating system (does this use OS-specific paths, signals, or file system behavior?)
- Local filesystem (does this write to disk in a way that breaks in a containerized or serverless environment?)
- Specific JVM/runtime version features
- Network topology (does this assume a service is always reachable at a fixed address?)
- Clock behavior (does this assume the system clock is accurate or monotonic?)

Once listed, decide for each: is the assumption valid for Expeed's deployment environment? If not, fix the code before claiming done.

### 4. List every deviation from the plan

If a plan existed for this work, every step that was modified, skipped, or replaced must be listed explicitly with its reason:

- "Step 3 called for X; I implemented Y instead because Z."
- "Step 5 was skipped because the dependency was already in place."
- "The plan assumed database schema A; the actual schema was B, so the query was changed."

If there was no plan, state that. This section is for traceability — it allows a reviewer to verify that deviations were intentional and not accidental scope changes.

### 5. List every edge case you did NOT handle

No implementation handles every edge case. Listing the unhandled ones is not an admission of failure — it is an accurate statement of scope.

State them explicitly:
- "Does not handle empty input arrays — callers are expected to validate before calling."
- "Does not handle concurrent modification of the same entity — no locking implemented."
- "Does not handle clock skew between services — assumed NTP synchronization."

If an unhandled edge case represents a production risk that is not acceptable, it must be handled before the work is done. If it is acceptable to defer, document it as a known limitation in a comment or follow-up ticket.

### 6. Run the project's lint, format, and build commands and fix all violations

Every project has a canonical command that verifies the code compiles, passes style checks, and is correctly formatted. Run it. Fix all violations before proceeding.

"It works in my editor" is not a substitute for running the build. CI will run the build. If the build fails in CI, the work is not done.

If no canonical command is established for the project, run at minimum:
- Compilation (or equivalent for the language)
- The full test suite
- Any linter or static analysis tool configured for the project

Do not merge failing lints or formatting violations as "I'll fix them later." They get merged, then forgotten, then normalized, then the codebase is inconsistent and nobody knows what the standards are.

### 7. Ask: "Would a staff engineer approve this?"

Read the implementation one more time with fresh eyes and ask the question honestly.

A staff engineer would not approve:
- Code that works but is inexplicably complex when a simpler solution exists.
- Missing error handling on paths that will definitely be exercised in production.
- Undocumented assumptions that the next engineer will have to rediscover.
- Tests that pass because they test the happy path only.
- Configuration or infrastructure changes that were not coordinated with the team.
- Changes to shared contracts (APIs, schemas, events) without versioning or migration strategy.

If the answer is "probably not," fix the specific issue before claiming completion. This is not about perfection — it is about not shipping code you would be embarrassed to defend in a code review.

### 8. Rate production readiness 1-10 and report it

Assign a production readiness score:

| Score | Meaning |
|-------|---------|
| 9-10 | Shippable immediately. No known gaps. |
| 8 | Shippable. Minor items noted but do not block production use. |
| 7 | Probably works but has notable gaps — document them, get explicit approval to ship. |
| 5-6 | Significant gaps. Should not go to production without a follow-up plan. |
| 1-4 | Not shippable. Work is incomplete. |

**Blocking threshold: if the score is below 8, do not claim completion.** Report the score and the specific items dragging it below 8. The user decides whether to ship anyway, fix the gaps, or defer — but they decide with accurate information.

---

## Evidence Format

Evidence is specific. Prose claims are not evidence.

**Not evidence:**
- "Tests passed."
- "I ran the build and it worked."
- "Looks good."
- "No errors."

**Evidence:**
- "`./gradlew test` exited 0. 142 tests passed, 0 failed, 0 skipped."
- "`npm run lint` exited 0. 0 errors, 3 warnings (all pre-existing, not introduced by this change)."
- "`cargo build --release` exited 0. Compilation time: 14.2s."
- "`pytest -v tests/unit/` exited 0. 67 passed in 4.31s."

The format is: **command run + exit code + quantitative summary of output.**

Include the command so reviewers can reproduce it. Include the exit code so there is no ambiguity. Include the quantitative summary so reviewers can see that the output is not just "passed" but specifically how many things passed.

When attaching this evidence to a PR, paste the command and output directly into the PR description. Do not summarize it in prose.

---

## Trivial Changes: Abbreviated Checklist

For changes that are genuinely trivial — a config value update, a typo fix, a single-line constant change — the full eight-item checklist is disproportionate.

A trivial change satisfies all of the following:
- No logic was added or modified.
- No new code paths were introduced.
- The change is isolated to one or two lines in one file.
- The change has no effect on runtime behavior other than the specific value being corrected.

For these changes, the abbreviated checklist is:

1. Re-read the file to confirm the change is correct and nothing adjacent was accidentally modified.
6. Run the build command and confirm it exits cleanly.

The abbreviated checklist is the minimum, not a shortcut for changes that feel simple but are not. If the change touches logic, tests, configuration that affects runtime behavior, or more than two files, use the full checklist.

When in doubt, use the full checklist. The cost of running it is minutes. The cost of skipping it and shipping a defect is hours.
