# expeed-dev Claude Code Plugin — Design Spec

**Date:** 2026-04-12
**Status:** Draft, pending user review
**Owner:** Expeed Software
**Target release:** v1.0.0-rc.1 (pilot) → v1.0.0 (org-wide)

---

## 1. Executive Summary

`expeed-dev` is a Claude Code plugin that encodes Expeed Software's team-oriented development workflow for its 200+ developers. Where obra/superpowers is designed for the individual developer's discipline, `expeed-dev` is designed for a **team and organization** — supporting handoffs between people, consistency across projects, shared knowledge, onboarding, and a feedback loop that keeps the plugin alive as Expeed evolves.

The plugin is standalone (no dependency on superpowers), ships with 16 skills (14 fully authored, 1 depending on skeleton references, 1 stub awaiting design team input) and 11 reference files (8 pre-populated from industry baselines, 3 skeleton for Expeed-specific content), and is organized as a standard Claude Code plugin directory. Rollout is piloted with a single team on one client project before going org-wide.

## 2. Problem Statement

Expeed Software has 200+ developers across many client projects. Three recurring problems erode productivity and quality at this scale:

1. **Inconsistency across teams.** Different teams invent different patterns for the same problems. Reviews diverge. New hires must relearn conventions per project.
2. **Knowledge silos.** Tribal knowledge (gotchas, ops details, internal libraries, security baselines) lives in people's heads or scattered documents. When someone leaves, context is lost.
3. **Handoffs are brittle.** When one person plans work and a teammate executes it, the handoff is informal — plans are imprecise, executors improvise, drift goes unnoticed, and review catches problems late.

Existing tools address pieces of this (CLAUDE.md for per-repo conventions, superpowers for individual discipline), but none are built for **team-level workflows** where plans are contracts between people and conventions are shared at org scale.

## 3. Thesis

> **obra/superpowers is for individuals. `expeed-dev` is for teams and organizations.**

Every skill in `expeed-dev` justifies itself by answering: *"How does this help a team do together what an individual couldn't?"*

The distinguishing dimensions:

| Dimension | Individual (superpowers) | Team (expeed-dev) |
|---|---|---|
| Plans | Personal scratchpad | Contract between people |
| Discipline | Keeps you rigorous | Enforces consistency across teammates |
| Conventions | Yours, discovered ad hoc | Shared, explicit, versioned |
| Handoff | N/A (same person does everything) | First-class — plan author ≠ executor supported |
| Review | Self-review | Gates at plan, execution, and code layers |
| Knowledge | Personal memory | Team references, shared CLAUDE.md, captured learnings |
| Onboarding | N/A | First-class — new hires need a path in |
| Codebase assumption | Familiar | Often brownfield or unfamiliar |

## 4. Goals

1. Provide 200+ Expeed developers with a consistent, opinionated workflow for design → plan → execute → review.
2. Enable plan authors and executors to be **different people** without loss of rigor (the handoff pattern).
3. Encode Expeed's conventions, internal library catalog, error/logging standards, review checklist, and security baseline as shared references that all projects can pull from.
4. Provide a feedback loop (`capturing-learnings`) that turns every team's real-world learnings into durable knowledge updates — the plugin improves itself over time.
5. Respect existing client codebases (brownfield) without forcing them to adopt Expeed conventions where they conflict.
6. Support onboarding new hires and devs switching between projects.
7. Pilot with one team before rolling out org-wide; minimize risk of a bad rollout hitting 200 developers simultaneously.

## 5. Non-Goals

- **Not a general-purpose skill library.** If it's not team- or org-specific, it belongs in superpowers, not here.
- **Not a dependency on superpowers.** Some overlap with superpowers skills (e.g., brainstorming, debugging) is intentional — the plugin must work standalone.
- **Not project-specific accelerators for client work.** Per-client project knowledge lives in that project's `CLAUDE.md`, not in the plugin.
- **Not replacing existing tools.** The plugin writes Markdown to repos; it does not replace ticket systems, chat, or version control workflows.
- **Not a replacement for human code review.** `reviewing-code` and `auditing-plan-fidelity` assist human reviewers; they don't replace them.
- **Hosting, repo choice, and access control are out of scope for this design.** Where the plugin lives in git is Expeed's infrastructure decision and not a design concern.

## 6. Design Principles

1. **Existing code wins.** On brownfield repos, skills respect the conventions already in place. Expeed defaults apply to new code, not retrofits.
2. **Escape hatches everywhere.** Each repo's `CLAUDE.md` can override any shared reference. Without this, the plugin becomes tyrannical on legacy projects.
3. **Role-agnostic skills.** No skill is named for a role (no "junior-execute", no "senior-plan"). Any skill can be used solo or in handoff. Roles are user patterns, not enforced constraints.
4. **Composable, single-purpose skills.** Each skill does one thing. Skills compose through artifacts (specs, plans) committed to git — not through direct invocation chains.
5. **Skeleton-first content.** The plugin ships with reference files as structured skeletons, not complete documents. Content is populated organically via `capturing-learnings` during real use. This is faster than pre-writing docs nobody reads.
6. **Git is the handoff medium.** All artifacts (specs, plans, CLAUDE.md, references) live in git. No external tool integration required for core workflow.
7. **Pilot before scale.** Untested workflow tooling hitting 200 developers at once is how you get 200 critics. One team, four-to-six weeks, then scale.

## 7. Plugin File Layout

The plugin is a standard Claude Code plugin directory — skills, references, and assets. Where it lives in git is Expeed's decision and not part of this design.

```
expeed-dev/
├── .claude-plugin/
│   └── plugin.json                    # name, version, author
├── README.md
├── skills/
│   ├── using-expeed-dev/SKILL.md
│   ├── brainstorming/SKILL.md
│   ├── writing-plans/SKILL.md
│   ├── executing-plans/SKILL.md
│   ├── systematic-debugging/SKILL.md
│   ├── verification-before-completion/SKILL.md
│   ├── requesting-review/SKILL.md
│   ├── reviewing-code/SKILL.md
│   ├── reviewing-plans/SKILL.md
│   ├── auditing-plan-fidelity/SKILL.md
│   ├── authoring-claude-md/SKILL.md
│   ├── exploring-codebase/SKILL.md
│   ├── onboarding-new-hire/SKILL.md
│   ├── capturing-learnings/SKILL.md
│   ├── switching-projects/SKILL.md
│   ├── designing-ui/SKILL.md          # TBD — design team input pending
│   └── references/
│       ├── expeed-coding-conventions.md
│       ├── expeed-error-envelope.md
│       ├── expeed-logging-conventions.md
│       ├── expeed-plan-template.md
│       ├── expeed-review-checklist.md
│       ├── expeed-commit-pr-format.md
│       ├── expeed-security-baseline.md
│       ├── expeed-internal-libs.md
│       ├── expeed-multi-tenant-patterns.md
│       ├── expeed-org-intro.md
│       └── expeed-tools-access.md
└── assets/
    └── claude-md-templates/
        ├── spring.md
        ├── micronaut.md
        ├── react.md
        ├── angular.md
        ├── fastapi.md
        ├── nodejs.md
        ├── strapi.md
        └── default.md
```

## 8. Artifacts in Consuming Repos

When an Expeed developer uses `expeed-dev` on a client project, three categories of artifacts appear in that client's repo:

```
(client-project-repo)/
├── CLAUDE.md                                  # per-repo conventions (from authoring-claude-md)
├── .claude/plans/current.md                   # solo-flow plan (existing convention, preserved)
└── docs/
    └── expeed-dev/
        ├── specs/YYYY-MM-DD-<topic>.md        # from brainstorming
        └── plans/<ticket-id>-<topic>.md       # from writing-plans (handoff-ready)
```

- `CLAUDE.md` — static per-repo conventions.
- `.claude/plans/current.md` — solo flow, matches the user's existing global convention.
- `docs/expeed-dev/` — team flow; specs and handoff plans, committed, visible in PRs.

## 9. Skill Catalog

Sixteen skills, organized into four groups.

**Content readiness at `rc.1`:**

- **14 skills ship fully authored** — drafted based on superpowers patterns, the user's existing global CLAUDE.md rules, and standard software-engineering practice. Expeed reviews each `SKILL.md` before `rc.1` is tagged.
- **`onboarding-new-hire`** ships with complete workflow logic, but its effectiveness depends on the skeleton references (`expeed-org-intro.md`, `expeed-tools-access.md`) which require Expeed input during pilot.
- **`designing-ui`** ships as a stub only — full content follows after design team consultation.

### Group A — Core Discipline (8 skills)

Used whether working solo or in handoff.

**A1. `using-expeed-dev`** — Meta/entry point. Loaded at session start. Tells Claude what the plugin is, lists the other 15 skills with their triggers, and instructs Claude to invoke relevant skills before acting. Analogous to superpowers' `using-superpowers`.

**A2. `brainstorming`** — Turns an idea into a design/spec through one-question-at-a-time dialogue. Brownfield-aware: explores existing code before proposing new patterns. Proposes 2-3 approaches with trade-offs. Writes the final spec to `docs/expeed-dev/specs/YYYY-MM-DD-<topic>.md`.

**A3. `writing-plans`** — Turns a spec into a handoff-ready work package. Uses `references/expeed-plan-template.md`. Required sections: ticket link, acceptance criteria, files to touch, existing patterns to follow, edge cases handled, explicit non-goals, executor FAQ, review checklist. Writes to `docs/expeed-dev/plans/<ticket-id>-<topic>.md`.

**A4. `executing-plans`** — Disciplined plan execution. Reads the plan; refuses to start if ambiguous. Creates a task list from plan steps. Reads sibling files to match existing patterns (brownfield). **Flags deviations inline in the plan file rather than improvising** — if reality differs from the plan, pauses and asks.

**A5. `systematic-debugging`** — Root-cause debugging for bugs, test failures, and unexpected behavior. Reproduce → isolate → hypothesize → test → fix → verify. Matches the user's global CLAUDE.md rule on no temporary fixes.

**A6. `verification-before-completion`** — Runs before any "done" or "complete" claim. Re-reads modified files, lists hardcoded values, lists deviations from plan, runs lint/build/tests, rates production readiness 1-10. Blocks completion claims without evidence.

**A7. `requesting-review`** — Generates the PR / review request. Pulls from plan, commits, diff, verification report. Uses `references/expeed-commit-pr-format.md` for structure. Includes: plan link, what deviated from plan and why, test evidence, review checklist.

**A8. `reviewing-code`** — Consistency gate across teams. Uses `references/expeed-review-checklist.md`. Checks code against Expeed conventions, against the plan (if present), against security baselines. Produces a structured review with severity ratings. Flags conflicts between existing repo conventions and Expeed defaults without auto-preferring either.

### Group B — Handoff Capability (2 skills)

Activate when plan author ≠ executor.

**B1. `reviewing-plans`** — Approval gate before a plan is handed to someone else. Checks plan has all required sections, is unambiguous, references existing files correctly, has clear acceptance criteria, has explicit non-goals. Flags anything that could stall an executor. Blocks handoff until approved.

**B2. `auditing-plan-fidelity`** — Post-execution audit. Reads plan + git diff since plan was committed. For each plan step: was it done? How? Was there a deviation? Was the deviation recorded? Produces an audit report that informs the reviewer before they start `reviewing-code`.

### Group C — Supporting: Knowledge, Onboarding, Feedback (5 skills)

**C1. `authoring-claude-md`** — Creates or updates per-repo `CLAUDE.md`. Two modes:
- **Brownfield:** scans existing repo (dependencies, file structure, test patterns, naming, framework) → drafts a `CLAUDE.md` reflecting what's there → annotates with Expeed baselines only where compatible.
- **Greenfield:** uses the matching template from `assets/claude-md-templates/`.

**C2. `exploring-codebase`** — Structured walkthrough for a dev new to a project. Maps entry points, components, data flow, tests, deploy setup. Produces a mental-model document the dev keeps for later reference. Honors existing `CLAUDE.md`.

**C3. `onboarding-new-hire`** — Company-level first-week guide. Walks through accessing tools, ways of working at Expeed, who owns what, starter docs. Reads from `references/expeed-org-intro.md` and `references/expeed-tools-access.md`.

**C4. `capturing-learnings`** — Feedback loop. Takes a learning (incident, gotcha, convention, pattern) and decides its home:
- Repo-specific → edits the repo's `CLAUDE.md`.
- Expeed-wide → proposes a PR to the plugin repo updating `references/*.md`.
- New procedure → proposes a PR creating a new skill.
- Personal → suggests an auto-memory entry.

This skill is the mechanism that keeps the plugin alive over years. Without it, `expeed-dev` ossifies in 6 months.

**C5. `switching-projects`** — Helps a dev moving between client projects get productive fast. Loads the new project's `CLAUDE.md`, summarizes key differences from the previous project, flags gotchas. Lighter than full onboarding; assumes Expeed knowledge.

### Group D — UI / Frontend (1 skill)

**D1. `designing-ui`** — **Placeholder. Details TBD pending input from Expeed's design team.** Will be compliant with the `frontend-design` skill approach (design-first, quality-focused). Will cover UI-specific design and development tasks, Expeed's design system, and the interface between developers and the design team. The plugin will ship with this skill as a stub; full content follows after design team consultation.

## 10. Workflows & Data Flow

### 10.1 Solo flow (same person plans and executes)

```
Idea → brainstorming → spec (docs/expeed-dev/specs/)
     → writing-plans → plan (docs/expeed-dev/plans/)
     → executing-plans → code changes + deviation notes
        ↳ systematic-debugging (on failure) → back to executing-plans
     → verification-before-completion → evidence
     → requesting-review → PR
```

### 10.2 Handoff flow (plan author ≠ executor)

```
AUTHOR                                      EXECUTOR (may be any other dev)
────────                                    ───────────────────────────────
brainstorming → spec
writing-plans → plan
reviewing-plans (self or peer review)
commit + push + assign ticket
        │
        └────── HANDOFF ──────────────────► picks up ticket
                                            executing-plans
                                            (logs deviations inline)
                                            verification-before-completion
                                            requesting-review → PR
                                                                   │
REVIEWER (may or may not be author)  ◄─────────────────────────────┘
auditing-plan-fidelity
reviewing-code
approve / request changes
```

Three extra gates vs. solo: `reviewing-plans` before handoff, `auditing-plan-fidelity` + `reviewing-code` after execution.

**Role-agnostic note:** AUTHOR, EXECUTOR, and REVIEWER can each be different people OR the same person OR overlap. The plugin doesn't enforce role assignment.

### 10.3 Onboarding & project-switching flow

```
New hire day 1          Existing dev, new project
─────────────────       ─────────────────────────
onboarding-new-hire     switching-projects
        │                       │
        └────── then ──────────►┤
                                ▼
                       exploring-codebase
                                │
                                ▼
                       ready for Flow 10.1 or 10.2
```

### 10.4 Feedback loop (continuous, cross-cutting)

```
Any learning during any flow
         │
         ▼
capturing-learnings
         │
         ├──► repo CLAUDE.md
         ├──► PR to plugin references/
         ├──► PR proposing new skill
         └──► auto-memory suggestion
```

### 10.5 Artifact summary

| Artifact | Written by | Consumed by | Location |
|---|---|---|---|
| Spec | `brainstorming` | `writing-plans` | `docs/expeed-dev/specs/` (consuming repo) |
| Plan | `writing-plans` | `executing-plans`, `reviewing-plans`, `auditing-plan-fidelity` | `docs/expeed-dev/plans/` (consuming repo) |
| Deviation notes | `executing-plans` | `auditing-plan-fidelity` | inline in plan file |
| Verification report | `verification-before-completion` | `requesting-review` | commit / PR body |
| Audit report | `auditing-plan-fidelity` | `reviewing-code` | PR comment |
| PR body | `requesting-review` | reviewer | project's version control system |
| Repo `CLAUDE.md` | `authoring-claude-md`, `capturing-learnings` | every skill | consuming repo root |
| `references/*.md` updates | `capturing-learnings` (via PR) | every skill | plugin repo |

## 11. Shared References & Templates

### 11.1 References (`skills/references/`)

Eleven skeleton reference files, each loaded on demand.

| File | Consumers |
|---|---|
| `expeed-coding-conventions.md` | `brainstorming`, `writing-plans`, `executing-plans`, `exploring-codebase`, `reviewing-code` |
| `expeed-error-envelope.md` | `executing-plans`, `reviewing-code`, `authoring-claude-md` |
| `expeed-logging-conventions.md` | `executing-plans`, `systematic-debugging`, `reviewing-code` |
| `expeed-plan-template.md` | `writing-plans`, `reviewing-plans`, `auditing-plan-fidelity` |
| `expeed-review-checklist.md` | `reviewing-code`, `requesting-review` |
| `expeed-commit-pr-format.md` | `requesting-review` |
| `expeed-security-baseline.md` | `reviewing-code`, `executing-plans` |
| `expeed-internal-libs.md` | `brainstorming`, `writing-plans`, `authoring-claude-md` |
| `expeed-multi-tenant-patterns.md` | `brainstorming`, `executing-plans`, `authoring-claude-md` |
| `expeed-org-intro.md` | `onboarding-new-hire` |
| `expeed-tools-access.md` | `onboarding-new-hire` |

**Hybrid content approach at `rc.1`:**

| File | Status at `rc.1` | Source |
|---|---|---|
| `expeed-coding-conventions.md` | **Populated** | Industry baseline + user's global CLAUDE.md rules; Expeed reviews before release |
| `expeed-error-envelope.md` | **Populated** | Standard JSON error envelope schema |
| `expeed-logging-conventions.md` | **Populated** | Structured logging baseline (levels, fields, PII handling) |
| `expeed-plan-template.md` | **Populated** | The handoff plan structure agreed in design (Section 9, A3) |
| `expeed-review-checklist.md` | **Populated** | Standard code review checklist with severity ratings |
| `expeed-commit-pr-format.md` | **Populated** | Conventional commits + PR body format |
| `expeed-security-baseline.md` | **Populated** | OWASP basics + secrets/auth/authz baselines |
| `expeed-multi-tenant-patterns.md` | **Populated** | RLS + tenant ID patterns (adapts the existing `apptorID` reference) |
| `expeed-internal-libs.md` | **Skeleton** | Requires Expeed input — no generic baseline possible |
| `expeed-org-intro.md` | **Skeleton** | Requires Expeed input — org-specific |
| `expeed-tools-access.md` | **Skeleton** | Requires Expeed input — internal tooling |

**Populated** files are drafted during implementation and reviewed by Expeed before `rc.1` tags. Skeleton files ship as structured outlines only; `capturing-learnings` populates them during the pilot period based on real use.

### 11.2 CLAUDE.md templates (`assets/claude-md-templates/`)

Eight stack-specific templates used by `authoring-claude-md`:

- `spring.md` — Java/Spring Boot
- `micronaut.md` — Java/Micronaut
- `react.md` — React
- `angular.md` — Angular
- `fastapi.md` — Python/FastAPI
- `nodejs.md` — Node.js services (Express, Nest, Fastify, etc.)
- `strapi.md` — Strapi headless CMS
- `default.md` — Fallback for unrecognized stacks

Templates pull from `references/*.md` via includes, so updates to shared conventions propagate automatically.

## 12. Distribution, Versioning & Updates

### 12.1 Installation

The plugin is installed from whatever Claude Code marketplace Expeed chooses to host it on:

```bash
claude plugin marketplace add <marketplace-url>
claude plugin install expeed-dev
```

`onboarding-new-hire` walks new hires through these commands using the actual marketplace URL configured at deployment time.

### 12.2 Versioning

Standard semver in `plugin.json`:

- `v1.0.0-rc.1` — first pilot release, **all 16 skills present**, skeleton references, all templates
- `v1.0.0-rc.2`, `rc.3`, ... — pilot-feedback fixes
- `v1.0.0` — pilot-validated, org-wide rollout
- `v1.x.y` — incremental backward-compatible improvements
- `v2.0.0` — breaking workflow changes

### 12.3 Updates

Devs update on their own schedule:

```bash
claude plugin update expeed-dev
```

No auto-update. Updates announced via Slack/email/newsletter on each version bump.

### 12.4 Governance

All changes flow through PRs in the plugin repo, reviewed per code-ownership rules configured at the hosting layer. Recommended ownership pattern:

- Core workflow skills (`writing-plans`, `reviewing-plans`, `executing-plans`) → senior developers
- `designing-ui` → design team
- `references/*.md` → dev leads
- Everything else → dev leads

`capturing-learnings` uses the appropriate CLI for the hosting system to auto-open PRs against the plugin repo when it detects Expeed-wide learnings. PRs go through the same review gate — nothing auto-merges.

## 13. Brownfield Handling

**Principle:** existing code wins. Skills respect what's already in a repo; Expeed defaults apply to new code, never override existing patterns silently.

Per-skill mechanics:

- `brainstorming` — reads existing structure first; proposals match existing patterns unless explicitly deviating.
- `writing-plans` — plan template has a required "Existing patterns to follow" section; deviations must be justified.
- `executing-plans` — reads sibling files before implementing; flags conflicts between plan and discovered patterns.
- `authoring-claude-md` — brownfield mode infers conventions from the existing repo before merging with Expeed baselines.
- `exploring-codebase` — maps what's there before recommending anything.
- `reviewing-code` — checks against both Expeed standards and existing repo conventions; flags conflicts without auto-preferring either.

**Escape hatch:** any repo's `CLAUDE.md` can override any shared reference with "don't apply Expeed default X here; we use Y because Z." All skills respect these overrides. This is what makes the plugin safe to use on a 10-year-old legacy client project without forcing a rewrite.

## 14. Validation & Pilot Plan

### 14.1 Pre-pilot quality gate

Before tagging `v1.0.0-rc.1`:

1. **Structural checks** — CI validates every `SKILL.md` has valid frontmatter, every reference file has expected sections, every template is valid Markdown.
2. **Smoke test** — install the plugin on one sample Expeed project, invoke each skill once, confirm none crash.
3. **Peer review** — each `SKILL.md` reviewed by at least one senior dev before `rc.1` is tagged.

### 14.2 Pilot phase

- **Team:** 5-10 devs on one client project. Mix of seniority — at least 2 seniors (plan authors), some mid-level, some juniors (executors). Named pilot lead owns the plugin's success.
- **Duration:** 4-6 weeks.
- **Rhythm:** daily real use, weekly 30-min retro, continuous issue filing, `capturing-learnings` PRs, rc.2/rc.3/... releases as needed.
- **Kickoff:** 30-min session to install the plugin, walk through each skill, set expectations.

### 14.3 Metrics tracked during pilot

| Metric | Meaning |
|---|---|
| Plans written via `writing-plans` | Core adoption |
| Plans executed by someone other than the author | Handoff mechanic usage |
| Deviations logged in plan files | Drift-flagging effectiveness |
| Learnings captured via `capturing-learnings` | Feedback loop health — **most important metric** |
| PRs referencing plan files | Tool reaches all the way to PR |
| Weekly pulse survey (1-5) | Qualitative sentiment |

### 14.4 Go / no-go

`v1.0.0` ships org-wide when **all** are true:

- No critical bugs open for >1 week
- References populated enough that new users don't hit too many empty sections (pilot lead's judgment)
- Pilot team's pulse survey ≥3.5/5 for the last 2 weeks
- Pilot team actively wants the rest of the org to have it

If any criterion fails → extend pilot, fix, re-check.

### 14.5 Rollout sequence

```
Week 0:   v1.0.0-rc.1 shipped, pilot team installs
Week 1-6: pilot team uses, issues filed, references populated, rc.2/rc.3/... released
Week 6-8: readiness review, go/no-go decision
Week 8:   v1.0.0 tagged, org-wide rollout (first wave — volunteer teams)
Week 10:  second wave
Week 12:  full 200-dev rollout complete
```

Total: ~3 months from pilot start to full adoption.

## 15. Open Questions / TBD

1. **`designing-ui` content** — full skill details pending design team input. Shipped as a stub in `rc.1`; populated before `v1.0.0`.
2. **Pilot team identification** — a specific team and client project to pilot with is not yet chosen.
3. **Pilot lead identification** — named owner for the pilot period.
4. **README fix in existing `apptor-claude-plugins`** — that repo's READMEs use `claude plugin add` which is incorrect; should say `claude plugin install`. Out of scope for this plugin but worth noting.

## 16. Decisions Log

Key decisions locked during brainstorming:

1. **Name:** `expeed-dev` — leaves namespace for future Expeed plugins.
2. **Scope thesis:** team/org workflow, not individual discipline. Differentiates from superpowers.
3. **Standalone:** no dependency on superpowers.
4. **One plugin, many skills** — not multiple plugins.
5. **Role-agnostic skills** — no skill is named for a role. Handoff is an optional capability.
6. **Flat `skills/` layout** — no subfolder grouping.
7. **Stacks → CLAUDE.md templates, not per-stack skills.** Generic framework knowledge is already in Claude; Expeed-specific goes in templates.
8. **Plans location** — `docs/expeed-dev/plans/<ticket-id>-<topic>.md` for team flow; `.claude/plans/current.md` preserved for solo flow.
9. **Big-bang v1.0 scope** — all 16 skills present in `rc.1`. Pilot tests the full thing, not a subset.
10. **Hybrid reference population.** 8 of 11 references ship fully populated at `rc.1` (drafted from industry best practices + user's global CLAUDE.md rules, reviewed by Expeed before release). The remaining 3 (`expeed-internal-libs.md`, `expeed-org-intro.md`, `expeed-tools-access.md`) ship as skeletons because they require Expeed-specific knowledge; `capturing-learnings` populates them during pilot. Same hybrid principle applies to skills: 14 ship fully authored, 1 depends on skeleton references (`onboarding-new-hire`), 1 is a stub (`designing-ui`).
11. **Install command is `claude plugin install`, never `claude plugin add`.**
12. **Brownfield is default.** Existing code wins; CLAUDE.md overrides shared references.
13. **16 skills** — 8 core + 2 handoff + 5 supporting + 1 UI placeholder.
14. **Hosting is out of scope for this design.** Where the plugin lives in git is Expeed's infrastructure decision, not a design concern.

---

**End of design spec.** Next step: user review, then transition to implementation plan via `writing-plans`.
