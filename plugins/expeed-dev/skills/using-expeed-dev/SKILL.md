---
name: using-expeed-dev
description: Use when starting any conversation — establishes how to find and use expeed-dev skills, requires invoking the right skill before any action.
---

# Using expeed-dev

## Overview

expeed-dev is Expeed Software's team-oriented development workflow plugin for Claude Code. Where superpowers supercharges individual developers, expeed-dev is built for teams and organizations — it enforces the handoff discipline, brownfield awareness, and review culture that makes 200+ developers productive together. The thesis: "superpowers is for individuals; expeed-dev is for teams and organizations."

This skill is the meta-skill. Load it at the start of any conversation to understand which skills apply and in what order. Every other skill in expeed-dev encodes a team process — finding the right one before acting is the first and most important discipline.

## When Skills Apply

Simple rule: if a skill might apply — even a 1% chance — invoke it before acting.

Do not pre-screen with "is this complex enough?" That question is the rationalization. The cost of invoking a skill that didn't strictly apply is near zero. The cost of skipping a skill that did apply is a poorly executed task, a missed handoff, or a plan that nobody else can follow.

**The rule:** skill first, then action. No exceptions for perceived simplicity.

## Skill Catalog

### Core Discipline

These skills cover the primary development loop — the work itself.

| Skill | Trigger |
|---|---|
| `expeed-dev:brainstorming` | Any creative work: new features, components, behavior changes. Explores intent before implementation. |
| `expeed-dev:writing-plans` | When you have a spec or requirements and need a handoff-ready execution plan. |
| `expeed-dev:executing-plans` | When you have a written plan to run — step-by-step, no improvising. |
| `expeed-dev:systematic-debugging` | Any bug, test failure, or unexpected behavior. Diagnose before fixing. |
| `expeed-dev:verification-before-completion` | Before claiming any work is done, fixed, or passing. |
| `expeed-dev:requesting-review` | When implementation is complete and needs a human reviewer. |
| `expeed-dev:reviewing-code` | When reviewing someone else's code — PR review, pairing, or audit. |
| `expeed-dev:test-driven-development` | When implementing any feature or bugfix — write failing test first, minimal code, refactor. |

### Handoff

These skills manage the transition of work between people.

| Skill | Trigger |
|---|---|
| `expeed-dev:reviewing-plans` | When a plan needs review before execution — especially cross-person handoffs. |
| `expeed-dev:auditing-plan-fidelity` | After execution completes — verifies what was built matches what was planned. |

### Supporting

These skills handle setup, context, and organizational knowledge.

| Skill | Trigger |
|---|---|
| `expeed-dev:authoring-claude-md` | When creating or updating a CLAUDE.md for a repo or team. |
| `expeed-dev:exploring-codebase` | When starting work on an unfamiliar codebase or module. |
| `expeed-dev:onboarding-new-hire` | When onboarding a new developer to a project or team. |
| `expeed-dev:capturing-learnings` | After a significant bug, incident, or successful pattern — document it. |
| `expeed-dev:switching-projects` | When context-switching between projects — save and restore mental state. |

### UI

| Skill | Trigger |
|---|---|
| `expeed-dev:designing-ui` | When designing or building UI components — visual, accessible, on-brand. |

## Priority Order

When multiple skills could apply, use this priority:

1. **Process skills** — if there is a bug or open-ended creative problem, start here.
   - `systematic-debugging` (bug present) → `brainstorming` (creative problem)
2. **Workflow skills** — if the work is defined, plan it or execute the plan.
   - `writing-plans` (need a plan) → `executing-plans` (plan exists) → `test-driven-development` (during implementation)
3. **Review skills** — whenever work crosses a boundary (person-to-person, stage-to-stage).
   - `reviewing-plans` → `reviewing-code` → `auditing-plan-fidelity`
4. **Supporting skills** — context, setup, and organizational hygiene.
   - Any of the supporting skills as needed.

If two skills at the same priority level both apply, invoke the one that gates the other. Example: you have a plan to review AND code to write — review the plan first; don't write code against an unreviewed plan.

## Solo vs. Team Flow

### Solo path (one person owns the full cycle)

```
brainstorming → writing-plans → executing-plans (with TDD) → verification-before-completion → requesting-review
```

Even solo work produces handoff-ready plans. Future-you is a different person. Use `test-driven-development` during execution for any task with business logic. Code review still happens at the end — the reviewer is the team.

### Team path (work crosses person boundaries)

```
brainstorming → writing-plans → reviewing-plans → [assign to executor] → executing-plans (with TDD) → auditing-plan-fidelity → reviewing-code
```

The handoff point is between `reviewing-plans` and `executing-plans`. The plan is the contract. The executor does not modify the plan without logging a deviation and getting approval from the author.

### How to decide which path

- Is execution happening in the same session by the same person who wrote the plan? → Solo path.
- Will the plan be picked up by a different person, or in a future session? → Team path. Use `reviewing-plans` before any handoff.
- Is the task exploratory with no spec yet? → Start with `brainstorming` regardless of path.

## Red Flags

These are thoughts that indicate rationalizing away a skill. Recognize them and respond correctly.

**"This is simple, no skill needed."**
Simplicity is not an exemption. Simple tasks go wrong in simple ways. Invoke the skill and move fast — it does not slow you down.

**"I'll just do it first and document later."**
This is how plans that nobody can follow get created, and how brownfield context gets lost. Write the plan before executing, not after.

**"I need more context first before I can use a skill."**
`exploring-codebase` is a skill. `brainstorming` starts with exploration. Context-gathering is itself a structured activity.

**"This doesn't need a formal skill — it's just a quick fix."**
Quick fixes that skip `systematic-debugging` produce fixes that mask root causes. Quick fixes that skip `verification-before-completion` introduce regressions. No fix is too small for the checklist.

**"The skill will slow me down."**
Skills encode exactly the steps an experienced engineer would take anyway. Invoking a skill does not add overhead — it prevents the expensive rework that comes from skipping steps.

**"I already know the best approach."**
That certainty is the smell. If you already know, the skill runs quickly. If you're wrong, the skill catches it cheaply. Invoke it.
