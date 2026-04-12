# Skill Depth Rewrite — Core Discipline Skills to 9/10 Quality

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Rewrite 8 core discipline skills and create 1 new TDD skill to production-grade depth — 300-450 lines each, with worked examples, decision trees, failure modes, and integration guidance.

**Architecture:** Each skill is a standalone SKILL.md file in `plugins/expeed-dev/skills/<name>/`. Skills are rewritten in-place. The new TDD skill gets a new directory. All content is Markdown with YAML frontmatter. No code, no runtime.

**Approach:** Each skill rewrite follows a common structure: Overview (why + what goes wrong without), Process (step-by-step with technique/bad-pattern/example per step), Decision Points, Failure Modes, Worked Example (end-to-end), Integration (connects to adjacent skills). Research draws from real engineering methodology, not from other plugins.

**Tone:** Senior dev pair-programming. Direct, evidence-demanding, brownfield-aware. Not a textbook.

---

## Setup & Context

### Common skill structure (applies to all 9 tasks)

Every rewritten skill MUST have these sections in this order:

```
---
name: <skill-name>
description: <trigger description — when to invoke>
---

# <Skill Title>

## Overview
Why this discipline exists. What specific team failures happen without it.
Not abstract — concrete scenarios the developer will recognize.
3-5 paragraphs.

## Process
Step-by-step. Each step has:
- **What to do** (the instruction, 1-2 lines)
- **How to do it well** (the technique, 3-5 lines)  
- **What bad looks like** (common mistake at THIS step, 2-3 lines)
Numbered steps, each a ### subsection.

## Decision Points
Where judgment calls happen during this skill.
Table or decision tree format. Not "use your judgment."
2-4 decision points per skill.

## Failure Modes
The 5-6 most common ways this discipline breaks down.
Each failure mode has:
- The thought pattern that causes it ("I'll just...")
- Why it feels right in the moment
- What actually happens
- The correction

## Worked Example
One complete end-to-end scenario showing the skill applied.
Realistic task, specific stack (varies across skills).
Shows the messy middle — not just the happy path.
Should be 40-80 lines.

## Integration
How this skill connects to the skills before and after it.
"You arrive here from X. You leave here toward Y."
When to loop back. When to escalate.
```

### What NOT to include

- Generic software engineering advice ("write clean code")
- Content that repeats what the reference files already cover
- Stack-specific implementation details (that's what templates/references are for)
- Role-specific framing ("for juniors", "for seniors")
- Copied structure or language from superpowers or other plugins

### Research sources to draw from (NOT other plugins)

- **Debugging:** Andreas Zeller's "Why Programs Fail", scientific method applied to software, delta debugging
- **TDD:** Kent Beck's "Test-Driven Development By Example", London vs Chicago school, transformation priority premise
- **Planning:** Alistair Cockburn's "Writing Effective Use Cases", military mission planning (5-paragraph order), NASA pre-flight checklists
- **Code review:** Google's engineering practices documentation, Microsoft Research on code review effectiveness, Michaela Greiler's research
- **Verification:** NASA's verification and validation practices, pre-flight checklist methodology

### Validation

After each skill is written, run:
```bash
skill="<skill-name>"
path="plugins/expeed-dev/skills/$skill/SKILL.md"
lines=$(wc -l < "$path")
sections=$(grep -c '^## ' "$path")
echo "$skill: $lines lines, $sections sections"
# Expect: 300-450 lines, >= 6 sections
```

After all 9 skills are done, run the full validation:
```bash
bash scripts/validate-plugin.sh
```

---

## Task 1: Rewrite `systematic-debugging`

**File:** `plugins/expeed-dev/skills/systematic-debugging/SKILL.md`

Current state: 178 lines, covers the right steps but each step is 2-3 lines with no technique depth.

**What to deepen:**

### Overview (expand from 1 paragraph to 3-4)
- The cost of guess-and-patch: 3 hours spent randomly changing things vs 30 minutes of systematic isolation
- Why teams tolerate it: the first guess sometimes works, reinforcing the habit
- The team failure: one person's guess-fix masks the root cause, which bites the next developer

### Process — expand each of the 7 steps:

**Step 1: Reproduce reliably**
- Technique: write down the exact reproduction steps before doing anything else. If you can't reproduce, you can't verify your fix.
- Bad pattern: "it happened once in production, let me just read the code and guess"
- Decision point: if reproduction requires production data → replicate the data shape, never debug against production directly

**Step 2: Isolate to smallest failing case**
- Technique: binary search — remove half the system, does it still fail? Halve again. 
- Bad pattern: staring at the full request flow trying to spot the problem
- Example: 500 error on /api/orders → is it the controller? Remove business logic, return hardcoded response. Still fails? It's routing/middleware. Doesn't fail? Add logic back piece by piece.

**Step 3: Form a hypothesis**
- Technique: write it down as a falsifiable statement. "The bug occurs because X. If I'm right, then when I do Y, I should see Z."
- Bad pattern: vague mental model ("something's wrong with the database")
- Decision point: if you can't form a hypothesis after reading the error + surrounding code twice → stop and ask for help

**Step 4: Test the hypothesis**
- Technique: change ONE thing. Run the reproduction case. Did the predicted outcome happen?
- Bad pattern: changing 3 things at once ("I'll fix the query AND add a null check AND update the config")
- If hypothesis is wrong: that's valuable data. What does the actual result tell you? Form a new hypothesis.

**Step 5: Fix at root cause**
- Technique: the fix should make the hypothesis impossible, not just handle the symptom
- Bad pattern: adding a null check instead of fixing why the value is null
- Decision point: if the root cause is in code you don't own → document, file an issue, add a defensive check WITH a comment explaining the upstream bug

**Step 6: Verify the fix**
- Technique: run the original reproduction case AND the isolated case. Both must pass.
- Bad pattern: "the unit test passes" (but you never re-ran the original scenario)

**Step 7: Add a regression test**
- Technique: the test should fail without your fix and pass with it. Name it after the bug, not the fix.
- Bad pattern: testing the fix mechanism instead of the original failure

### Decision Points (new section)
Table format:

| Situation | Decision |
|---|---|
| Can't reproduce | Don't guess. Instrument with logging (cite logging conventions), wait for recurrence |
| Hypothesis wrong 3 times | Stop. You're missing context. Read wider, ask a colleague, or trace from a different entry point |
| Root cause is in shared code | Fix it if you own it. If not, document + defensive check + upstream issue |
| Fix works but you don't understand why | Not done. A fix you can't explain is a fix you can't trust. Keep investigating. |
| Performance bug vs logic bug | Different process: profile first (flame graph / query plan), THEN hypothesize. Don't guess at perf. |

### Failure Modes (new section)
6 failure modes:

1. **"Let me just try this"** — changing code without a hypothesis. Feels productive, wastes hours.
2. **"Works on my machine"** — reproduction succeeded locally but the bug is environment-specific. Always check: what's different about where it fails?
3. **"I fixed it!" (but didn't verify)** — the null check stopped the exception but the data is still wrong downstream.
4. **"The test passes so it's fixed"** — unit test passes but the original user-facing scenario was never re-run.
5. **"It's probably a race condition"** — the most abused guess in software. If you think it's a race condition, prove it. Add logging with timestamps. Show the interleaving.
6. **"I'll add a retry"** — masking a bug with retry logic. The bug is still there; you've just made it intermittent.

### Worked Example
Scenario: A Spring Boot API returns 200 with correct data for single-item orders but returns incorrect totals for multi-item orders. Trace through all 7 steps showing the messy middle — wrong first hypothesis (thought it was rounding), actual root cause (BigDecimal vs double arithmetic in a stream reduction).

Stack: Spring Boot (backend API) — relevant to Expeed's Java teams.
Length: ~60 lines.

### Integration
- "You arrive here from: a bug report, a failing test, unexpected behavior during `expeed-dev:executing-plans`"
- "You leave here toward: `expeed-dev:verification-before-completion` (to verify the fix is complete) or back to `expeed-dev:executing-plans` (if the bug was a plan deviation)"
- "If the bug reveals a systemic issue, route it through `expeed-dev:capturing-learnings`"

Target: **350-400 lines.**

---

## Task 2: Rewrite `brainstorming`

**File:** `plugins/expeed-dev/skills/brainstorming/SKILL.md`

Current state: 117 lines. Has the right structure but the process section is a list of headings with 2-3 lines each.

**What to deepen:**

### Overview (expand to 3-4 paragraphs)
- The cost of skipping brainstorming: rework. The first idea is rarely the best idea, and code is expensive to change.
- Why developers skip it: it feels like delay. "I already know what to build." That certainty is the smell.
- The team failure: developer builds Feature A without brainstorming. Works great. But if they'd explored alternatives, they'd have found the existing Feature B does 80% of what they need. Now there are two features doing similar things.

### Process — expand to 8 numbered steps:

**Step 1: Explore project context**
- Technique: read CLAUDE.md, README, scan recent git history, identify the tech stack, find similar existing features
- Bad pattern: asking questions before understanding what already exists
- Brownfield emphasis: always assume something similar already exists until proven otherwise

**Step 2: Understand the problem (not the solution)**
- Technique: ask "what problem does this solve?" before "what should we build?" The user often arrives with a solution; your job is to find the problem.
- Bad pattern: accepting the first solution description and designing around it
- Key questions: Who has this problem? How do they solve it today? What happens if we don't build this?

**Step 3: Ask clarifying questions one at a time**
- Technique: one question per message. Prefer multiple choice. Focus on constraints, not preferences.
- Bad pattern: sending 5 questions at once (user answers the easy ones, skips the hard ones)
- Decision point: when to stop asking — when you can predict the user's answer to the next question, you have enough context

**Step 4: Explore the solution space**
- Technique: propose 2-3 approaches with trade-offs. Lead with your recommendation and say why.
- Bad pattern: presenting 3 equally weighted options and asking "which do you prefer?" — the user hired you for your judgment
- Each approach: summary (2 sentences), trade-offs (1-2 bullet pros, 1-2 bullet cons), recommended when (1 sentence)

**Step 5: Present the design in sections**
- Technique: scale depth to complexity. Simple section = 2-3 sentences. Complex section = detailed breakdown with data flow.
- Sections: overview, components, data flow, error handling, edge cases, non-goals
- Bad pattern: presenting the entire design as a wall of text. Break it up. Get approval section by section.

**Step 6: Write the spec**
- Save to `docs/expeed-dev/specs/YYYY-MM-DD-<topic>.md`
- Commit if user permits

**Step 7: Self-review the spec**
- Placeholder scan, internal consistency, scope check, ambiguity check
- Fix inline, don't announce

**Step 8: User reviews, then transition**
- Ask user to review the written spec
- Once approved → invoke `expeed-dev:writing-plans`

### Decision Points
| Situation | Decision |
|---|---|
| User arrives with a solution, not a problem | Ask "what problem does this solve?" Explore the problem before evaluating the solution |
| Scope too large for one spec | Decompose into sub-projects. Brainstorm the first one. Each gets its own spec → plan → implementation |
| User wants to skip brainstorming | Acknowledge their expertise, but explain: "If you already know, this goes fast. If you're wrong, this catches it cheaply." |
| Existing feature does 80% of what's needed | Propose extending instead of building new. Brownfield wins. |
| User disagrees with your recommendation | You're not the decision maker. Present your reasoning, accept their choice, note it in the spec. |

### Failure Modes
5 failure modes:

1. **"This is too simple for brainstorming"** — simple projects are where unexamined assumptions cause the most wasted work
2. **"I already know the best approach"** — that certainty is the smell. The skill runs fast if you're right.
3. **"Let me just explore the code first"** — exploration without questions leads to rabbit holes. Brainstorming structures the exploration.
4. **"The user seems impatient, I'll skip questions"** — 5 minutes of questions saves 5 hours of rework. Don't rush.
5. **"I'll design as I code"** — design decisions made under implementation pressure are worse than decisions made in advance.

### Worked Example
Scenario: A developer says "I need to add real-time notifications to our dashboard." Trace through all 8 steps: discover the dashboard is Angular with a REST API, ask what events trigger notifications (turns out only 3 types), explore SSE vs WebSocket vs polling (recommend SSE for this simple case), design the event flow, discover an existing notification service that does email — propose extending it rather than building new.

Stack: Angular + Node.js backend — full-stack scenario.
Length: ~70 lines.

### Integration
- "You arrive here from: a user request, a ticket, an idea"
- "You leave here toward: `expeed-dev:writing-plans` (always). Never directly to implementation."
- "If the project is an unfamiliar codebase, invoke `expeed-dev:exploring-codebase` during Step 1"

Target: **350-400 lines.**

---

## Task 3: Rewrite `writing-plans`

**File:** `plugins/expeed-dev/skills/writing-plans/SKILL.md`

Current state: 112 lines. Good structure but process steps are thin.

**What to deepen:**

### Overview
- Plans are contracts. A plan that only the author can execute is a note to self, not a plan.
- The test of a good plan: hand it to a skilled developer who has never seen this codebase. Can they execute it without asking the author a single question?
- Team failure: author writes plan, goes on vacation, executor spends 2 days figuring out what they meant

### Process — expand to 9 steps with technique per step:

**Step 1: Start from a spec** — if no spec exists, invoke brainstorming first. Don't plan without a design.

**Step 2: Write acceptance criteria first** — observable, testable. "Users can log in" is not testable. "POST /auth/login with valid credentials returns 200 with a JWT in the response body" is testable.

**Step 3: Write non-goals explicitly** — prevents scope creep during execution. "This plan does NOT add email notifications" is clearer than silence.

**Step 4: Identify files to touch** — exact paths, one-line reason per file. Bad: "update the relevant service file." Good: "Modify `src/services/order-service.ts:45-60` — add discount calculation to the total."

**Step 5: Identify existing patterns** — read existing code. Show the executor what to emulate. "See `src/services/user-service.ts` for the pattern — constructor injection, repository interface, service interface."

**Step 6: Enumerate edge cases** — what if the input is null? empty? huge? concurrent? What if the external service is down? For each: handle it or explicitly mark as out of scope.

**Step 7: Write the executor FAQ** — anticipate questions. "Q: Should I use the existing database migration tool or create a new one? A: Use Flyway, same as the auth service."

**Step 8: Write tasks** — bite-sized (2-5 minutes each), each with validation. Show code where code is needed. Show commands with expected output.

**Step 9: Self-review** — placeholder scan, type consistency, spec coverage. Fix inline.

### Decision Points
| Situation | Decision |
|---|---|
| Task is too large to fit in 2-5 minutes | Break it down further. If you can't, the design may be too coupled. |
| You don't know the exact file path | Stop and find it. "TBD" in a file path is a plan failure. |
| Edge case handling is complex | Add it as its own task, not a bullet in another task. |
| Plan is for yourself (solo path) | Same rigor. Future-you is a different person. |

### Failure Modes
5 failure modes:

1. **"They'll figure it out"** — the executor will figure out something, but probably not what you intended
2. **"TBD — I'll fill this in later"** — you won't. The plan ships with TBDs and the executor guesses.
3. **"Similar to Task 3"** — the executor may read tasks out of order. Repeat the content.
4. **"Add appropriate error handling"** — what error handling? Which errors? What response? This is not a plan step.
5. **"The plan is too long"** — a long, precise plan is better than a short, ambiguous one. Cut scope, not precision.

### Worked Example
Scenario: Write a plan for "Add CSV export to the orders page" in an Angular app with a FastAPI backend. Show the full plan structure: acceptance criteria, file paths, existing patterns to follow, edge cases (empty results, 100k rows, special characters), non-goals (no PDF export), executor FAQ, tasks.

Stack: Angular + FastAPI — cross-stack to show backend + frontend planning.
Length: ~80 lines.

### Integration
- "You arrive here from: `expeed-dev:brainstorming` (with an approved spec)"
- "You leave here toward: `expeed-dev:reviewing-plans` (if handoff) or `expeed-dev:executing-plans` (if solo)"

Target: **350-400 lines.**

---

## Task 4: Rewrite `executing-plans`

**File:** `plugins/expeed-dev/skills/executing-plans/SKILL.md`

Current state: 82 lines. The deviation log format is strong but the "during execution" section is thin.

**What to deepen:**

### Overview
- Execution is not implementation. Implementation is writing code. Execution is following a plan while writing code. The difference is discipline.
- The defining rule: flag deviations, don't improvise.
- Team failure: executor changes the approach mid-task, doesn't log it, reviewer can't understand why the code doesn't match the plan.

### Process — expand each phase:

**Before starting:** Read full plan, check for ambiguity, verify environment, refuse to start if plan is unclear.

**During execution — per task:**
1. Read the task and its validation step before writing any code
2. Read sibling files in the same module — match patterns (brownfield)
3. Implement the task as specified
4. Run the validation step. If it fails, stop.
5. If reality diverges from plan → log deviation, pause
6. Mark checkbox, commit

**After execution:** Verify all checkboxes, all deviations resolved, hand to verification.

### Decision Points
| Situation | Decision |
|---|---|
| Plan step is ambiguous | Stop. Log deviation as "ambiguity." Don't interpret. |
| Plan step seems wrong | Stop. Log deviation. The plan may need updating — that's for the author to decide. |
| You see a better way | Note it as "out of scope observation" in deviation log. Execute the plan as written. |
| Test fails unexpectedly | Stop. This is a `systematic-debugging` trigger, not something to work around. |
| You finished early / the plan was easier than expected | Suspicious. Re-read the plan — did you miss something? Check acceptance criteria. |

### Failure Modes
5 failure modes:

1. **"The plan says X but Y is obviously better"** — maybe. But unlogged changes create drift that auditing-plan-fidelity catches.
2. **"I'll log the deviation later"** — you won't. Log it when it happens.
3. **"This is close enough"** — close enough is how bugs hide.
4. **"I'll just do this one extra thing"** — scope creep. Note it, don't do it.
5. **"The tests pass, I'm done"** — tests pass is necessary, not sufficient. Run the full validation from the plan step.

### Worked Example
Scenario: Executing a plan for "Add rate limiting to the payments API" in a Node.js Express service. Show: reading the plan, discovering the middleware pattern in the codebase is different from what the plan assumed (deviation #1), a test failing because the plan's expected error code was 429 but the existing error envelope returns 503 for rate limits (deviation #2), logging both, resolving with author.

Stack: Node.js Express — relevant to the user's multi-stack team.
Length: ~60 lines.

### Integration
- "You arrive here from: `expeed-dev:writing-plans` (solo) or `expeed-dev:reviewing-plans` (handoff)"
- "You leave here toward: `expeed-dev:verification-before-completion`"
- "If you hit a bug during execution: invoke `expeed-dev:systematic-debugging`"
- "After completion: `expeed-dev:auditing-plan-fidelity` checks your work against the plan"

Target: **300-350 lines.**

---

## Task 5: Rewrite `verification-before-completion`

**File:** `plugins/expeed-dev/skills/verification-before-completion/SKILL.md`

Current state: 162 lines. The checklist is there but the "how to actually do each check" is thin.

**What to deepen:**

### Overview
- "Done" is a claim that requires evidence. Not a feeling, not a hunch, not "the tests pass."
- The cost of premature "done": reviewer finds issues, sends back, developer context-switches, fixes, sends again. That round-trip costs 10x more than catching it yourself.
- Why developers skip verification: they're tired after implementing. Verification feels like bureaucracy. But the tired developer is exactly who needs the checklist most.

### The Checklist — expand each of 8 items with HOW:

**1. Re-read every modified file**
- Technique: read with fresh eyes. Pretend you're reviewing someone else's code.
- What to look for: leftover debug code, commented-out experiments, inconsistent naming, copy-paste errors

**2. Hardcoded values audit**
- Technique: grep for magic numbers, URLs, ports, timeouts. For each: is this a constant? Should it come from config?
- Decision point: if it's used in exactly one place and unlikely to change → constant is fine. If it could vary by environment → externalize.

**3. Runtime environment assumptions**
- Technique: list what this code assumes. Single instance? Specific OS? Local filesystem? Database available?
- Check: would this work in a container? In CI? With 3 replicas?

**4. Plan deviations**
- Technique: diff your changes against the plan's "Files to Touch" section. Any surprises?
- Every deviation, no matter how small, gets documented.

**5. Unhandled edge cases**
- Technique: for each function you touched, ask: what if the input is null? empty? huge? concurrent? What if the external call fails?
- It's OK to leave edge cases unhandled — but declare them explicitly.

**6. Run lint/build/test**
- Technique: run the FULL suite, not just the tests you wrote. Your change may have broken something else.
- Evidence format: command + exit code + quantitative output. "`npm test` exited 0, 47 passed, 0 failed" — not "tests passed."

**7. Staff engineer test**
- Technique: ask yourself: "Would the most senior person on my team approve this?" If the answer is "probably, with some comments" — fix the comments now.

**8. Production readiness rating**
- Rate 1-10. If below 8, list what's missing. Report to user BEFORE claiming done.

### Decision Points
| Situation | Decision |
|---|---|
| Rating is 6-7 | List what's missing. Ask user if they want to fix now or accept the debt. |
| Rating is below 6 | Not done. Fix before reporting. |
| Trivial change (typo, config) | Abbreviated: re-read + run lint/test. Skip items 2-5. |
| Tests pass but you're uneasy | Trust the unease. Something is off. Read through once more. |

### Failure Modes
5 failure modes:

1. **"Tests pass, ship it"** — tests verify code correctness, not feature correctness
2. **"I checked everything in my head"** — the checklist exists because heads forget things
3. **"It's just a small change"** — small changes that skip verification cause production incidents
4. **"The reviewer will catch it"** — the reviewer's job is to find things you couldn't, not things you didn't bother to check
5. **"I'm too tired to re-read all this"** — that's when the checklist matters most. Tired brains skip things.

### Worked Example
Scenario: Verifying completion of a "user profile update" feature in a Spring Boot service. Walk through all 8 checks: find a hardcoded timeout of 5000ms (should be configurable), find an assumption about single-instance (session stored in memory — won't work with 3 replicas), find an unhandled edge case (concurrent updates to the same profile), run the full test suite (2 unrelated tests break — traced to a shared test fixture). Rate: 7/10 initially, 9/10 after fixes.

Stack: Spring Boot.
Length: ~60 lines.

### Integration
- "You arrive here from: `expeed-dev:executing-plans` (after plan completion) or any implementation work"
- "You leave here toward: `expeed-dev:requesting-review`"
- "If verification reveals a bug: invoke `expeed-dev:systematic-debugging`"

Target: **300-350 lines.**

---

## Task 6: Create `test-driven-development` (NEW)

**File:** `plugins/expeed-dev/skills/test-driven-development/SKILL.md` (new directory + file)

**Frontmatter:**
```yaml
---
name: test-driven-development
description: Use when implementing any feature or bugfix — write the failing test first, then the minimal code to pass it, then refactor. Enforces design-through-testing discipline.
---
```

### Overview
- TDD is a design technique, not a testing technique. The test forces you to think about the interface before the implementation.
- Why teams resist it: it feels slower. And it IS slower for the first 30 minutes. Then it's faster for the next 30 hours — because you're not debugging, you're not reworking, and you're not guessing.
- The inconsistency problem: some Expeed teams do TDD, some don't. This creates a gap — TDD teams produce code that's testable by design. Non-TDD teams produce code that's hard to test after the fact.
- This skill makes the case AND teaches the practice. It's not dogmatic — there are situations where TDD doesn't apply (see Decision Points).

### The Cycle
Red → Green → Refactor. Each cycle is 2-5 minutes.

**Red: Write a failing test**
- The test describes WHAT, not HOW. Test behavior, not implementation.
- Name the test after the behavior: `test_order_total_includes_tax()`, not `test_calculate()`
- The test should fail for the RIGHT reason (missing function, not syntax error)
- Technique: write the test as if the ideal API already exists. The test tells you what the interface should look like.
- Bad pattern: writing a test that calls implementation details, or testing mock behavior instead of real behavior

**Green: Write minimal code to pass**
- Minimal means minimal. If the test expects `return 42`, write `return 42`. Don't implement the general solution yet.
- Why: each test should force one new behavior. If you implement more than the test requires, you're guessing about future needs.
- Bad pattern: writing the full implementation on the first green step
- The "fake it till you make it" progression: constant → variable → computation → abstraction

**Refactor: Clean up without changing behavior**
- All tests must still pass after refactoring.
- Look for: duplication, unclear names, functions doing more than one thing
- This is where design emerges. Don't skip it.
- Bad pattern: skipping refactor because "it works." Technical debt accumulates here.

### What to test and what not to test
- **Test:** business logic, data transformations, state transitions, error handling, edge cases
- **Don't test:** framework code, library internals, trivial getters/setters, configuration
- **Decision point:** if you're testing that a framework function works correctly, you're testing the framework, not your code

### TDD in brownfield codebases
- Existing code may not be testable. That's OK — write a characterization test first (test that documents current behavior), then refactor to make it testable, then TDD the new behavior.
- Don't rewrite untested code to add tests. Add tests to the code you're changing.
- Legacy code strategy: test the boundary (API, service interface), not the internals.

### Decision Points
| Situation | Decision |
|---|---|
| Prototyping / exploring | Skip TDD. Spike first, throw away the spike, then TDD the real implementation. |
| UI layout / CSS | TDD doesn't apply to visual layout. Use visual review instead. |
| Simple CRUD with no business logic | Light testing (integration test for the happy path). Don't TDD boilerplate. |
| Complex business rules | TDD shines here. The tests document the rules. |
| Bug fix | Write the failing test FIRST (proves the bug exists), then fix, then verify. |

### Failure Modes
5 failure modes:

1. **"I'll write tests after"** — tests written after implementation test the implementation, not the behavior. They pass by definition and catch nothing.
2. **"TDD is too slow for this"** — it's too slow for the first test. By the third test, you're faster because you're not debugging.
3. **"My code is too hard to test"** — that means the design is too coupled. TDD forces testable design. That's the point.
4. **"I'm testing implementation details"** — if your test breaks when you refactor, you tested the HOW, not the WHAT. Test the behavior through the public interface.
5. **"100% coverage means quality"** — coverage measures what was executed, not what was verified. A test that calls a function without asserting anything adds coverage but no quality.

### Worked Example
Scenario: TDD a discount calculation service in FastAPI. Start with the simplest case (no discount), add flat discount, add percentage discount, add combined discounts, add edge case (negative total after discount → floor at 0). Show each Red→Green→Refactor cycle. Then show the same approach for a React component: TDD the calculation hook, visual-test the display component.

Stack: FastAPI (backend) + React (frontend) — showing TDD works across stacks.
Length: ~80 lines.

### Integration
- "Use TDD during: `expeed-dev:executing-plans` (for each implementation step)"
- "Use TDD for bug fixes: `expeed-dev:systematic-debugging` identifies the root cause, TDD verifies the fix"
- "Tests from TDD feed into: `expeed-dev:verification-before-completion` (evidence of correctness)"

Target: **350-400 lines.**

---

## Task 7: Rewrite `requesting-review`

**File:** `plugins/expeed-dev/skills/requesting-review/SKILL.md`

Current state: 145 lines. Structure is good but the "how to write a good summary" and "test evidence" sections need depth.

**What to deepen:**

### Overview (expand)
- A PR is a communication artifact, not a code dump
- The reviewer's time is a finite resource. A well-prepared PR respects that.
- Team failure: PR body says "fixed the bug" with no context. Reviewer spends 30 minutes understanding what changed before they can evaluate whether it's correct.

### Process — expand with technique per step:

**Prerequisites gate** — verification-before-completion must have run. Evidence must exist.

**Writing the summary** — what changed + why it changed + how it works. Not what the diff shows.
- Technique: write for someone who knows the codebase but doesn't know this ticket. They should understand the PR without reading the diff.
- Bad pattern: "Updated order service" — what about the order service? Why?
- Good pattern: "Orders with multiple discount codes were applying only the first code. Root cause: the discount loop broke after the first iteration. Fix: changed `break` to `continue` and accumulate discounts."

**Deviations section** — any plan-vs-reality differences.
- If no deviations: say "No deviations from plan." Don't omit the section.
- If deviations: explain what changed and why. The reviewer needs to know whether the deviation was justified.

**Test evidence** — copy from verification-before-completion output.
- Format: command → exit code → summary. Not "tests pass."
- Include: build output, lint output, test output with counts.

**Screenshots** — if UI changed, before/after. If API changed, request/response examples.

### Failure Modes
4 failure modes:

1. **"The diff speaks for itself"** — it doesn't. Code shows what changed, not why.
2. **"Tests pass"** — that's not evidence. Show the command and output.
3. **"I deviated but it's obviously better"** — obvious to you. The reviewer needs to evaluate it.
4. **"I'll fill in the PR body later"** — the PR body IS the review request. An empty body says "I don't respect your time."

### Worked Example
Scenario: Writing a PR for the CSV export feature (from writing-plans worked example). Show: summary that explains the feature + architecture decision (streaming vs buffering), plan link, one deviation (added a progress indicator not in the plan), test evidence (backend + frontend tests), screenshots of the export UI.

Stack: Angular + FastAPI (continuing from writing-plans example).
Length: ~50 lines.

### Integration
- "You arrive here from: `expeed-dev:verification-before-completion`"
- "You leave here toward: the reviewer uses `expeed-dev:reviewing-code`"

Target: **300-350 lines.**

---

## Task 8: Rewrite `reviewing-code`

**File:** `plugins/expeed-dev/skills/reviewing-code/SKILL.md`

Current state: 195 lines. Good structure but the checklist execution and the severity calibration need depth.

**What to deepen:**

### Overview (expand)
- A review is not a gate — it's a collaboration. The reviewer's job is to catch what the author couldn't, not to prove they're smarter.
- The consistency problem: without a checklist, reviews are personality-dependent. Some focus on style, some on architecture, some on tests. Structured reviews cover everything.
- The severity problem: without calibration, every comment feels like a "must fix." Severity ratings prevent this.

### Process — pre-review + review + post-review:

**Pre-review:**
- If there's a plan → invoke `expeed-dev:auditing-plan-fidelity` first
- Read the PR body. If it's empty or says "fixed the thing" → request a proper body before reviewing code
- Understand the context: what ticket, what plan, what's the goal

**During review — run each checklist category:**
- Correctness: does it do what the plan/ticket says?
- Tests: do they test behavior? Any new paths untested?
- Security: cite `../references/expeed-security-baseline.md`
- Performance: N+1 queries, unbounded loops, blocking I/O
- Readability: naming, function focus, comments explain why
- Expeed conventions: cite `../references/expeed-coding-conventions.md`

For each finding:
- Category (which checklist section)
- Severity (Blocker / Major / Minor / Nit)
- Specific line reference
- What's wrong (observation, not judgment)
- Suggested fix or question

**Post-review:**
- Blocker or Major → Request Changes
- Only Minor/Nit → Approve with comments
- No findings → Approve

### Severity Calibration (expanded)
This is the most important section for consistency.

**Blocker:** Merge will cause a production issue. Examples: SQL injection, authentication bypass, data loss, infinite loop, breaks existing functionality.

**Major:** Significant quality issue that should be fixed. Examples: missing error handling for a likely failure, untested critical path, performance issue under realistic load, convention violation that will confuse future developers.

**Minor:** Worth fixing if it's easy, not worth blocking the PR. Examples: slightly unclear variable name, missing edge case test for an unlikely scenario, style inconsistency.

**Nit:** Optional — author's call. Examples: formatting preference, alternative approach that's equally valid, comment wording.

### Handling disagreements
- Author pushes back on a Major finding → discuss. If you can't agree, get a third opinion. Don't escalate to Blocker out of frustration.
- Author pushes back on a Minor/Nit → accept. These are optional by definition.
- Convention conflict (Expeed vs existing repo) → flag it, ask which wins for this repo, document the decision in CLAUDE.md.

### Failure Modes
5 failure modes:

1. **"Looks good to me" (LGTM without reading)** — the review that catches nothing prevents nothing
2. **"Every comment is a blocker"** — if everything is critical, nothing is. Calibrate severity.
3. **"I would have done it differently"** — different is not wrong. Only flag if it's actually a problem.
4. **"I'll review the tests later"** — tests are the most important part. Review them first.
5. **"The PR is too big to review carefully"** — request a split. A 2000-line PR gets a worse review than five 400-line PRs.

### Worked Example
Scenario: Reviewing a PR that adds rate limiting to a Node.js Express API. Find: one Blocker (rate limit counter stored in process memory — won't work with multiple instances, should use Redis), one Major (no test for the rate limit response format), two Minors (inconsistent error code with the error envelope, magic number for the rate limit threshold), one Nit (function name `checkLimit` could be `enforceRateLimit`). Show the structured comment format for each.

Stack: Node.js Express.
Length: ~60 lines.

### Integration
- "You arrive here from: a PR is assigned to you for review"
- "Before starting: if a plan exists, run `expeed-dev:auditing-plan-fidelity`"
- "Findings that reveal systemic issues → `expeed-dev:capturing-learnings`"

Target: **350-400 lines.**

---

## Task 9: Update `using-expeed-dev`

**File:** `plugins/expeed-dev/skills/using-expeed-dev/SKILL.md`

Current state: 124 lines. Needs update to reflect the new TDD skill and any structural changes.

**What to update:**

1. Add `test-driven-development` to the Skill Catalog under Core Discipline
2. Update the priority order to include TDD
3. Update the Solo vs Team flow to show where TDD fits
4. Update skill count from 15 to 16 other skills (16 + using-expeed-dev = 17 total)
5. No other structural changes needed — the meta-skill's depth comes from routing correctly, not from process guidance

Wait — adding a new skill changes the plugin README and validation script too.

### Additional files to update:
- `plugins/expeed-dev/README.md` — add `test-driven-development` to the skills list
- `plugins/expeed-dev/.claude-plugin/plugin.json` — no change needed (skills are auto-discovered)
- `scripts/validate-plugin.sh` — no change needed (validates all skills/ directories automatically)
- Workspace `README.md` — update "16 skills" count if mentioned

Target: **150-200 lines** (meta-skill doesn't need the full 300-400 depth).

---

## Phase Commit

After all 9 tasks are done:

```bash
git add plugins/expeed-dev/skills/ plugins/expeed-dev/README.md
git commit -m "feat(skills): rewrite core discipline skills to production depth

- systematic-debugging: 7-step process with decision trees and worked example
- brainstorming: 8-step brownfield-aware process with failure modes
- writing-plans: handoff-ready planning with worked CSV export example
- executing-plans: deviation discipline with worked rate limiting example
- verification-before-completion: 8-item checklist with HOW per item
- test-driven-development: NEW — Red/Green/Refactor with brownfield TDD
- requesting-review: evidence-based PR format with worked example
- reviewing-code: severity-calibrated review with worked example
- using-expeed-dev: updated catalog with TDD skill"
```

Then run validation:
```bash
bash scripts/validate-plugin.sh
```

Then move the rc.1 tag:
```bash
git tag -d v1.0.0-rc.1
git tag -a v1.0.0-rc.1 -m "expeed-dev v1.0.0-rc.1 — pilot release (skills deepened)"
```

---

## Self-Review Checklist

- [ ] Every skill has all 6 required sections (Overview, Process, Decision Points, Failure Modes, Worked Example, Integration)
- [ ] No skill copies language or structure from superpowers
- [ ] Worked examples use different stacks across skills (Spring, Angular, Node.js, FastAPI, React)
- [ ] No stack is used more than twice in worked examples
- [ ] Every failure mode has: thought pattern, why it feels right, what happens, correction
- [ ] Every process step has: what to do, how to do it well, what bad looks like
- [ ] Decision points use table format, not "use your judgment"
- [ ] Line counts are 300-450 per skill (except using-expeed-dev at 150-200)
- [ ] All frontmatter names match folder names
- [ ] TDD skill folder created and validates correctly

---

**End of plan.**
