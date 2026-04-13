# expeed-dev — Claude Code Plugin

Expeed Software's team-oriented development workflow. Designed for teams of any size, with first-class support for plan/execute handoff between developers.

## Status

v1.0.0-rc.1 (pilot release)

## Skills

### Core Discipline
- `using-expeed-dev` — meta/entry skill, loaded at session start
- `brainstorming` — idea → spec dialogue
- `writing-plans` — spec → handoff-ready plan
- `executing-plans` — disciplined plan execution with deviation flagging
- `systematic-debugging` — root-cause debugging
- `verification-before-completion` — evidence-based "done" claims
- `requesting-review` — Expeed PR prep
- `reviewing-code` — consistency gate
- `test-driven-development` — Red/Green/Refactor discipline for features and bugfixes

### Handoff Capability
- `reviewing-plans` — approval gate before handoff
- `auditing-plan-fidelity` — post-execution drift audit

### Supporting
- `authoring-claude-md` — scaffold/infer per-repo CLAUDE.md
- `exploring-codebase` — structured walkthrough for new-to-project devs
- `onboarding-new-hire` — company-level first-week guide
- `capturing-learnings` — feedback loop into references/CLAUDE.md/new skills
- `switching-projects` — cross-project context switch helper

### UI
- `designing-ui` — design-first, accessible UI development (Expeed design system sections pending)

## Install

```bash
claude plugin marketplace add <marketplace-url>
claude plugin install expeed-dev
```

The specific marketplace URL is configured at deployment.

## Usage

Skills auto-invoke based on user intent. Just start working:

```
> Let's design a new feature for the multi-tenant dashboard.

> Write a plan for EXP-1234 that someone else on my team can pick up.

> I need to onboard a new developer who just joined Expeed.

> We had an incident yesterday — I learned that our caching layer doesn't handle tenant isolation correctly. Capture this.
```

## About

Built and maintained by Expeed Software for internal use.
