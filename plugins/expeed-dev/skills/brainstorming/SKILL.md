---
name: brainstorming
description: Use before any creative work — creating features, building components, adding functionality, or modifying behavior. Explores intent, requirements, and design before implementation. Brownfield-aware.
---

# Brainstorming

## Overview

Brainstorming turns an idea into a spec through collaborative dialogue. It runs before any implementation — the output is a written spec document that `expeed-dev:writing-plans` can consume to produce an execution plan.

The key distinction from generic brainstorming: this skill is brownfield-aware. Before proposing any approach, it explores the existing codebase to understand what patterns are already in use, what similar problems have already been solved, and what constraints the existing system imposes. New code earns its place by fitting into the system — not by introducing a second way to do something that already has a way.

The team benefit: a spec that comes out of this process is readable by every team member, grounded in the actual codebase, and traceable to requirements. It is not a personal notebook — it is a shared artifact.

## Checklist

Execute these steps in order. Do not skip steps based on perceived simplicity.

- [ ] **1. Explore project context.** Before asking the user anything, read the relevant parts of the codebase. Understand the domain, the existing patterns, and any prior attempts at the same problem. Use `expeed-dev:exploring-codebase` if the codebase is unfamiliar.
- [ ] **2. Ask clarifying questions one at a time.** Do not dump a list of ten questions. Ask the single most important question first. Wait for the answer. Then ask the next. Prefer multiple-choice questions where options represent real trade-offs.
- [ ] **3. Propose 2-3 approaches.** Present realistic options, not a correct answer and two strawmen. Each option gets: what it is, why you'd choose it, what it costs, what existing patterns it aligns with.
- [ ] **4. Present design in sections.** Do not present the full design as a wall of text. Walk through: overview, components, data flow, edge cases, non-goals. Pause after each for feedback.
- [ ] **5. Write spec to `docs/expeed-dev/specs/YYYY-MM-DD-<topic>.md`.** Capture the agreed design in the canonical spec format. The file name encodes the date and the topic in kebab-case.
- [ ] **6. Self-review the spec.** Before handing to the user: check for gaps, ambiguities, missing edge cases, and unstated assumptions. Fix them.
- [ ] **7. User reviews spec.** Do not proceed until the user has read and approved the spec. Changes at this stage are cheap; changes during execution are expensive.
- [ ] **8. Transition to `expeed-dev:writing-plans`.** Once the spec is approved, the next step is always a plan. Do not start implementing directly from a spec.

## The Process

### Understanding the Idea

Start with four questions (asked one at a time, not as a list):

- **What** — what exactly should be built or changed? Avoid accepting vague answers; push for specificity.
- **Why** — what problem does this solve? What happens if it isn't built?
- **Who** — who uses this, and in what context? Other developers? End users? A specific team?
- **Constraints** — what can't change? Performance requirements, backwards compatibility, deployment model, team conventions.

Do not propose solutions until you have satisfactory answers to all four.

### Exploring Approaches

Present 2-3 realistic approaches. Each should include:

- A short label ("Option A: Extend the existing X pattern")
- What it involves technically
- Why it fits the codebase (or why it doesn't and what the cost is)
- Trade-offs: complexity, performance, maintainability, team familiarity
- Which existing patterns it aligns with or diverges from

Avoid "Option C: Don't do it" unless that is genuinely a viable option the user should consider.

### Presenting the Design

Once an approach is chosen, present the design in sections:

**Overview** — one paragraph. What is being built, why, and how it fits into the system.

**Components** — list the new or modified units of code: files, classes, functions, database tables, API endpoints. Be specific. No "an appropriate service layer" — name the service.

**Data flow** — how does data move through the system for the main use case? Describe the path: input → processing → output. Include the happy path and the most common failure path.

**Edge cases** — what happens when input is null, empty, or malformed? What if a dependent service is down? What if two requests arrive concurrently? List edge cases and how each is handled (or explicitly marked out of scope).

**Non-goals** — what this explicitly does not do. This is as important as what it does. Non-goals prevent scope creep during execution.

## Brownfield Discipline

Before proposing any approach, do the following — without being asked:

1. **Read the relevant existing code.** Find the part of the codebase most similar to what is being built. Read it well enough to understand its patterns, its naming conventions, its error handling style.
2. **Scan for prior implementations.** Search for existing implementations of the same concept. If a pattern for "handling async jobs" or "validating incoming requests" already exists, the new feature should follow it.
3. **Match patterns, justify deviations.** Every deviation from existing patterns requires a written justification in the spec. "The existing pattern doesn't support X" is a valid justification. "I prefer Y" is not.
4. **Do not assume greenfield.** The default is that the codebase has opinions. Respect them until there is a concrete reason not to.

Red flags in the codebase that change the brainstorm:

- Duplicate implementations of the same concept — pick one and note the duplication.
- Dead code near the area of change — call it out, consider whether it should be cleaned up as part of this work.
- Existing tests that cover the area — the design must keep those tests green.

## Key Principles

**One question at a time.** Multiple questions in a single message overwhelm and lead to partial answers. Ask the most important question. Get the answer. Ask the next.

**Multiple-choice preferred.** When exploring trade-offs, give the user concrete options to react to rather than asking open-ended questions. "Would you prefer A or B, and here's what each means?" beats "What do you think we should do?"

**YAGNI ruthlessly.** Do not design for requirements that haven't been stated. If it's not in scope now, put it in non-goals. It can always be revisited.

**Explore alternatives before committing.** Even if the first approach seems obvious, explore at least one alternative. Stating why you rejected an approach is part of the spec.

**Incremental validation.** Present the design in stages. Don't wait until you have the entire design to share it. A wrong overview caught early saves significant rework.

## Red Flags

**"This is simple, no brainstorm needed."**
If it's truly simple, brainstorming takes five minutes. If it isn't, you'll find out in the brainstorm instead of mid-execution.

**"I already know the best approach."**
Your confidence is about your knowledge. The brainstorm checks whether the codebase agrees with you. These are different questions.

**"Let me just start coding and we'll see what happens."**
This is a plan to discover requirements in the most expensive way possible. Start with brainstorming. Commit to an approach. Then execute.

**"The existing pattern is wrong, I'll do it the right way."**
That opinion belongs in the spec as a justified deviation. If you can't write the justification in one paragraph, the deviation isn't justified.

## After the Design

Once the spec is approved:

1. Save to `docs/expeed-dev/specs/YYYY-MM-DD-<topic>.md`.
2. Commit if the user permits (follow project commit conventions).
3. Transition immediately to `expeed-dev:writing-plans`. The spec is an input to a plan — it is not an execution artifact itself.

Do not start implementing from the spec directly. Plans exist so that execution can be audited, handed off, and deviated from explicitly. Skipping the plan step breaks the handoff chain.
