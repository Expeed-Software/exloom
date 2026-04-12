# expeed-dev v1.0.0-rc.1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the complete `expeed-dev` Claude Code plugin (v1.0.0-rc.1) — scaffolding, 8 populated references, 3 skeleton references, 8 CLAUDE.md templates, and 16 skills — ready for pilot team installation.

**Architecture:** Standard Claude Code plugin layout at `C:\work\apptor\expeed-claude-plugins\plugins\expeed-dev\`. Flat `skills/` folder with 16 skill directories, each containing a `SKILL.md` (markdown + YAML frontmatter). Shared `skills/references/` directory with 11 reference files loaded on demand by skills. `assets/claude-md-templates/` with 8 stack-specific CLAUDE.md starter templates. Single `.claude-plugin/plugin.json` manifest at the plugin root.

**Tech Stack:** Markdown with YAML frontmatter, JSON for plugin manifest, bash (for validation script), git for version control. No runtime code.

**Spec:** Full design in `docs/specs/2026-04-12-expeed-dev-design.md` (relative to workspace root). This plan implements that spec section-by-section. When this plan says "see spec §X.Y", it means that file.

---

## Setup & Context (read before starting)

### What a Claude Code plugin is

A Claude Code plugin is a directory containing:

- `.claude-plugin/plugin.json` — manifest with `name`, `version`, `description`, `author`
- `skills/<skill-name>/SKILL.md` — one directory per skill
- Optional: `references/`, `assets/`, `commands/`, `agents/`, `hooks/`, `.mcp.json`

When installed, Claude Code reads all `SKILL.md` files at session start and uses their `description` fields to decide when to invoke each skill based on user intent.

### What a SKILL.md looks like

```markdown
---
name: brainstorming
description: Use before any creative work — creating features, building components, adding functionality, or modifying behavior. Explores intent, requirements, and design before implementation.
---

# Brainstorming

## Overview
[instructions to Claude on when and how to use this skill]

## Process
[step-by-step process]

## Examples
[example invocations or outcomes]
```

**Critical details:**
- The `description` is a *trigger description* — it describes the situation in which Claude should invoke this skill, not just what the skill is about. Bad: "A skill for brainstorming." Good: "Use when starting creative work before implementation."
- The folder name must match the `name` in the frontmatter.
- Body is standard Markdown; Claude reads it as instructions.

### How to validate a plugin is well-formed

1. `.claude-plugin/plugin.json` must be valid JSON with `name`, `version`, and `description`.
2. Every `SKILL.md` must have valid YAML frontmatter with `name` and `description`.
3. Every skill folder name must match the `name` in its `SKILL.md` frontmatter.
4. All referenced files (templates, references) must exist at the paths skills reference them by.

A bash validation script (Phase 9) automates these checks.

### Working directory

All work happens in `C:\work\apptor\expeed-claude-plugins\`. The design spec already exists at `docs/specs/2026-04-12-expeed-dev-design.md`. This plan will be at `docs/plans/2026-04-12-expeed-dev-v1-plan.md`. Everything else is new.

### Git setup

The workspace is not yet a git repo. Phase 1 initializes it. Use conventional commits:

- `feat:` — new feature (skill, reference, template)
- `feat(skills):` — scoped to skills group
- `docs:` — documentation changes
- `chore:` — scaffolding, config, non-functional
- `test:` — validation scripts

Commit at the end of each phase (not after every file) to keep history readable.

### Important note on TDD adaptation

This plugin is content (Markdown + YAML), not executable code. Classic TDD ("write failing test → make it pass") doesn't apply. Instead, each task uses:

1. **Structural validation** — can the file be parsed? Does the frontmatter have required fields? Does the folder match the name?
2. **Self-review check** — does the content match the spec's description of what this file should contain?
3. **Smoke test (Phase 9)** — does the plugin load? Do skills appear in Claude's skill list?

These replace failing tests as the "correctness gate" for each task.

---

## Phase 1: Workspace Scaffolding (4 tasks)

Goal: workspace is a valid git repo with plugin skeleton and manifest.

### Task 1: Initialize git workspace

**Files:**
- Create: `C:\work\apptor\expeed-claude-plugins\.gitignore`
- Create: `C:\work\apptor\expeed-claude-plugins\README.md`

- [ ] **Step 1.1: Initialize git repo**

```bash
cd /e/Projects/apptor/expeed-claude-plugins
git init
git branch -M main
```

Expected: `Initialized empty Git repository in ...`

- [ ] **Step 1.2: Create `.gitignore`**

Create `.gitignore` with the following content:

```gitignore
# IDEs
.idea/
.vscode/
*.swp
*.swo

# OS
.DS_Store
Thumbs.db

# Logs
*.log

# Local envs
.env
.env.local

# Node (for any future tooling)
node_modules/

# Python (for any future tooling)
__pycache__/
*.pyc
.venv/
venv/
```

- [ ] **Step 1.3: Create workspace root `README.md`**

Create `README.md` at the workspace root:

```markdown
# expeed-claude-plugins

Workspace for Expeed Software's internal Claude Code plugins.

## Plugins

| Plugin | Status | Description |
|---|---|---|
| [expeed-dev](plugins/expeed-dev/) | v1.0.0-rc.1 (pilot) | Team-oriented development workflow — discipline, handoff, knowledge capture |

## Documentation

- Design specs: [`docs/specs/`](docs/specs/)
- Implementation plans: [`docs/plans/`](docs/plans/)

## About

Built and maintained by Expeed Software for internal use.
```

- [ ] **Step 1.4: Verify structure**

Run:
```bash
ls -la
```

Expected output includes: `.git/`, `.gitignore`, `README.md`, `docs/`.

### Task 2: Scaffold plugin directory structure

**Files:** (directories only; no files yet)

- [ ] **Step 2.1: Create the plugin directory tree**

```bash
mkdir -p plugins/expeed-dev/.claude-plugin
mkdir -p plugins/expeed-dev/skills/references
mkdir -p plugins/expeed-dev/assets/claude-md-templates
```

- [ ] **Step 2.2: Verify structure**

```bash
find plugins -type d
```

Expected output:
```
plugins
plugins/expeed-dev
plugins/expeed-dev/.claude-plugin
plugins/expeed-dev/assets
plugins/expeed-dev/assets/claude-md-templates
plugins/expeed-dev/skills
plugins/expeed-dev/skills/references
```

### Task 3: Create `plugin.json` manifest

**Files:**
- Create: `plugins/expeed-dev/.claude-plugin/plugin.json`

- [ ] **Step 3.1: Write `plugin.json`**

```json
{
  "name": "expeed-dev",
  "version": "1.0.0-rc.1",
  "description": "Expeed Software's team-oriented development workflow plugin — discipline, handoff, knowledge capture for teams of any size",
  "author": {
    "name": "Expeed Software"
  }
}
```

- [ ] **Step 3.2: Validate JSON**

Run:
```bash
python -c "import json; json.load(open('plugins/expeed-dev/.claude-plugin/plugin.json'))" && echo "VALID"
```

Expected: `VALID`

### Task 4: Create plugin README and commit Phase 1

**Files:**
- Create: `plugins/expeed-dev/README.md`

- [ ] **Step 4.1: Write `plugins/expeed-dev/README.md`**

```markdown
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
- `designing-ui` — UI design & development (stub — pending design team input)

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
```

- [ ] **Step 4.2: Commit Phase 1**

```bash
git add .
git commit -m "chore: scaffold expeed-dev plugin workspace and manifest"
```

---

## Phase 2: Populated References (8 tasks, 1 commit)

Goal: 8 reference files fully drafted. Sources: industry best practices, standard conventions, the user's global `CLAUDE.md` rules. Expeed will review before rc.1 tag.

All references live in `plugins/expeed-dev/skills/references/`. Each reference file begins with a top-level `#` title and uses `##` for major sections. Target length per file is **~100-300 lines** — enough to be useful, short enough to be read.

### Task 5: `expeed-plan-template.md`

**This is the most important reference — multiple skills consume it.** It defines the handoff-ready plan structure.

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-plan-template.md`

- [ ] **Step 5.1: Write the file with this structure:**

```markdown
# Expeed Plan Template

This template defines the structure for a **handoff-ready plan** — a plan rigorous enough that someone other than the author can execute it without ambiguity. Use this for any plan where the executor may not be the plan author.

## When to use this template

- Plans that will be handed off to a different developer
- Plans for work that may be picked up later (weeks or months away)
- Any plan you want to be bulletproof to drift

For solo in-the-moment work, the lighter `.claude/plans/current.md` convention is fine.

## Required sections

Every plan MUST include these sections in this order:

### 1. Metadata
- Ticket ID / link
- Plan author
- Date written
- Target completion / sprint
- Status: draft / reviewed / in-progress / completed

### 2. Goal
One paragraph: what problem this solves, for whom, why now. No implementation detail.

### 3. Acceptance Criteria
A numbered list of observable, testable outcomes. If an outcome can't be verified without asking the author, rewrite it.

### 4. Files to Touch
Exact paths of every file to be created or modified. Include a one-line reason for each.

### 5. Existing Patterns to Follow
References to existing code the executor should emulate — naming, structure, style. This is the brownfield discipline enforcement mechanism. Never empty for non-greenfield work.

### 6. Edge Cases
Bullet list of edge cases with how each is handled. "Out of scope" is a valid handling — declare it explicitly.

### 7. Non-Goals
Explicit list of things this plan does NOT do. Prevents scope creep during execution.

### 8. Executor FAQ
Anticipated questions the executor will have and their answers. Populate based on known ambiguities in the plan.

### 9. Review Checklist
The list of things the reviewer will verify before approving. Pre-agreed between author and reviewer, so no surprises at review time.

### 10. Deviation Log (initially empty, filled by executor)
Space for the executor to record any plan-vs-reality conflicts encountered during execution.

## Example plan

[Provide a short example plan using this template — ~40-60 lines. Use a plausible Expeed task like "Add health check endpoint to a Spring service."]
```

- [ ] **Step 5.2: Validate file exists and has all required sections**

```bash
grep -c '^## ' plugins/expeed-dev/skills/references/expeed-plan-template.md
```

Expected: `>= 10` (the required sections).

### Task 6: `expeed-coding-conventions.md`

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-coding-conventions.md`

- [ ] **Step 6.1: Write the file with this structure:**

Top-level title: `# Expeed Coding Conventions`.

Introduction paragraph: "These are language-agnostic conventions. Stack-specific conventions live in the repo's own `CLAUDE.md`. When existing code conflicts with these conventions, the existing code wins — Expeed defaults apply to new code only."

Required sections (with brief content guidance):

1. **## Naming** — descriptive names over abbreviations, no Hungarian notation, no single-letter names except loop indices, verbs for functions/methods, nouns for types/variables.
2. **## Error Handling** — prefer explicit errors over exceptions where the language supports it, never swallow errors silently, always log at the point of handling, bubble up or handle — never both.
3. **## Dependency Injection** — prefer constructor injection over field/property injection, explicit over implicit (no magic wire), avoid service locators.
4. **## Immutability** — immutable by default, opt into mutability only when measurable benefit, prefer pure functions for transformations.
5. **## Imports & Organization** — grouped (stdlib → third-party → internal), alphabetized within groups, no wildcard imports.
6. **## Function Length & Complexity** — functions do one thing, if you're reaching for "and" in the name, split it, cyclomatic complexity target <10.
7. **## Comments** — explain *why*, not *what*, delete commented-out code, no TODO comments without a ticket link.
8. **## Don't Do** — list of explicit anti-patterns (Expeed review). Initial entries: don't use field-level `@Autowired` in Spring, don't use global mutable state, don't catch-and-ignore.

Each section should be 5-20 lines of prose + examples. Target total file length: ~200 lines.

- [ ] **Step 6.2: Validate**

```bash
test -f plugins/expeed-dev/skills/references/expeed-coding-conventions.md && grep -c '^## ' plugins/expeed-dev/skills/references/expeed-coding-conventions.md
```

Expected: `>= 8`.

### Task 7: `expeed-error-envelope.md`

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-error-envelope.md`

- [ ] **Step 7.1: Write the file with this structure:**

Top-level title: `# Expeed Error Envelope`.

Required sections:

1. **## Purpose** — why a standardized error shape (uniform client handling, easier observability, cross-service consistency).
2. **## Schema** — JSON schema with required fields: `error.code` (string, machine-readable), `error.message` (string, human-readable, never PII), `error.details` (object, optional, for validation errors and structured context), `error.traceId` (string, for cross-service correlation), `error.timestamp` (ISO 8601).
3. **## HTTP Status Code Mapping** — 400 → validation errors, 401 → auth missing, 403 → auth present but denied, 404 → not found, 409 → conflict, 429 → rate limit, 500 → server error, 503 → downstream unavailable.
4. **## Example Responses** — 3-4 JSON examples (validation error, auth error, internal error, rate limit).
5. **## How to Propagate Errors** — guidelines for error propagation through service layers, preserving cause chains, logging at the handling point.
6. **## Client Expectations** — how clients should interpret the envelope, retry logic for transient errors, when to surface raw message vs generic message to end users.

Target: ~150 lines.

- [ ] **Step 7.2: Validate**

```bash
test -f plugins/expeed-dev/skills/references/expeed-error-envelope.md
```

### Task 8: `expeed-logging-conventions.md`

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-logging-conventions.md`

- [ ] **Step 8.1: Write the file with this structure:**

Top-level title: `# Expeed Logging Conventions`.

Required sections:

1. **## Log Levels** — when to use TRACE / DEBUG / INFO / WARN / ERROR. Rule of thumb: ERROR means someone must be paged, WARN means something is worth investigating, INFO is routine events, DEBUG is developer-only.
2. **## Structured Fields** — always include: `service`, `env`, `traceId`, `tenantId` (if multi-tenant), `userId` (if authenticated and not PII-restricted), `timestamp`, `level`. Never include: passwords, tokens, raw credit cards, SSNs.
3. **## PII Handling** — mask before logging, use consistent redaction tokens (`[REDACTED]`), if in doubt, leave it out.
4. **## Correlation IDs** — every request generates or propagates a `traceId`, passed through HTTP headers (`X-Trace-Id`) and message queues (message metadata), used in every log line for that request.
5. **## What to Log** — service start/stop, config load, incoming request (with params minus PII), outgoing request (with correlation ID), exceptions with full stack, state transitions.
6. **## What NOT to Log** — loops (use metrics), happy-path boilerplate at INFO level, payloads containing PII, debug-only verbosity in production.

Target: ~150 lines.

- [ ] **Step 8.2: Validate**

```bash
test -f plugins/expeed-dev/skills/references/expeed-logging-conventions.md
```

### Task 9: `expeed-review-checklist.md`

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-review-checklist.md`

- [ ] **Step 9.1: Write the file with this structure:**

Top-level title: `# Expeed Code Review Checklist`.

Introduction: "Reviewers use this checklist for every code review. Items are rated by severity (blocker / major / minor / nit)."

Required sections:

1. **## Correctness** — does it do what the plan/ticket says? does it handle the stated edge cases? are the acceptance criteria met?
2. **## Tests** — are there tests? do they cover the new/changed paths? do they test behavior not implementation? any flaky or brittle tests introduced?
3. **## Security** — any user input without validation? secrets in code? auth/authz checks present? refer to `expeed-security-baseline.md`.
4. **## Performance** — obvious N+1 queries? unbounded loops? memory leaks? unnecessary blocking I/O in async contexts?
5. **## Readability** — naming clear? functions focused? comments explain *why*? dead code removed?
6. **## Expeed Conventions** — matches `expeed-coding-conventions.md`? uses `expeed-error-envelope.md`? follows `expeed-logging-conventions.md`? respects existing repo patterns?
7. **## Severity Ratings** — Blocker (must fix before merge), Major (should fix before merge), Minor (fix before merge if easy), Nit (optional — author's call).

Target: ~200 lines.

- [ ] **Step 9.2: Validate**

```bash
test -f plugins/expeed-dev/skills/references/expeed-review-checklist.md
```

### Task 10: `expeed-commit-pr-format.md`

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-commit-pr-format.md`

- [ ] **Step 10.1: Write the file with this structure:**

Top-level title: `# Expeed Commit & PR Format`.

Required sections:

1. **## Commit Messages** — Conventional Commits: `<type>(<scope>): <subject>`. Types: feat, fix, docs, style, refactor, test, chore, perf, ci. Subject in imperative, no period, max 72 chars.
2. **## Commit Body** — blank line after subject, then wrap at 72 chars, explain *why* not *what*.
3. **## PR Title** — same format as commit subject line. Max 72 chars.
4. **## PR Body Structure** — required sections: Summary (2-3 sentences), Plan link (if applicable), Deviations from plan (if any), Test evidence (commands run, output summary), Screenshots (if UI), Review checklist reference.
5. **## Examples** — 3-4 sample PR bodies in different shapes (feature, bugfix, refactor, docs).

Target: ~150 lines.

- [ ] **Step 10.2: Validate**

```bash
test -f plugins/expeed-dev/skills/references/expeed-commit-pr-format.md
```

### Task 11: `expeed-security-baseline.md`

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-security-baseline.md`

- [ ] **Step 11.1: Write the file with this structure:**

Top-level title: `# Expeed Security Baseline`.

Introduction: "Minimum security practices for every Expeed project. Not a replacement for security review — a floor."

Required sections:

1. **## Secrets Handling** — never in git, always from env or secret manager, rotate on suspicion, never log, never return in responses.
2. **## Authentication** — prefer OAuth2/OIDC (Expeed uses apptorID), JWT validation on every request, short-lived tokens with refresh, revocation supported.
3. **## Authorization** — explicit over implicit, deny-by-default, check at the boundary (controller/handler), not inside business logic.
4. **## Input Validation** — validate at the boundary, use allowlists not denylists, validate types/ranges/formats, reject unknown fields.
5. **## SQL Injection** — parameterized queries only, no string concatenation into SQL, no user input in table/column names without allowlist.
6. **## XSS / CSRF** — escape output (context-aware), CSRF tokens on state-changing requests, SameSite cookies.
7. **## Dependencies** — regular scanning (Snyk/Dependabot/equivalent), patch criticals within 24h, no pinned-and-forgotten versions.
8. **## Audit Logging** — log auth events, authz failures, sensitive data access, config changes. Preserve for minimum retention window.
9. **## OWASP Top 10 Quick Reference** — one-line summary of each with Expeed handling.

Target: ~250 lines.

- [ ] **Step 11.2: Validate**

```bash
test -f plugins/expeed-dev/skills/references/expeed-security-baseline.md
```

### Task 12: `expeed-multi-tenant-patterns.md`

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-multi-tenant-patterns.md`

**Reuse note:** Expeed's `apptorID` plugin already has a `references/multitenant-db.md`. Adapt it; don't duplicate.

- [ ] **Step 12.1: Write the file with this structure:**

Top-level title: `# Expeed Multi-Tenant Patterns`.

Required sections:

1. **## Tenant Identity** — tenant ID in every JWT claim, propagated via HTTP headers, never inferred from user input.
2. **## Database Strategies** — three options with trade-offs: (a) shared schema + tenant column, (b) row-level security (RLS), (c) schema-per-tenant. When to choose each.
3. **## Query Discipline** — every query that touches tenant data MUST filter by tenant, enforce via ORM middleware or repository base class, never rely on caller discipline.
4. **## Cross-Tenant Safeguards** — middleware that rejects requests if tenant context is missing, tests that verify cross-tenant access fails, metrics on cross-tenant access attempts.
5. **## Cache Keys** — always include tenant ID in cache keys to prevent cross-tenant cache pollution.
6. **## Background Jobs** — tenant context must be serialized with the job; background workers re-establish context before running.
7. **## Testing Multi-Tenant Code** — every test that exercises a tenant-scoped query should also verify that a different tenant's data is NOT returned.

Target: ~200 lines.

- [ ] **Step 12.2: Validate**

```bash
test -f plugins/expeed-dev/skills/references/expeed-multi-tenant-patterns.md
```

### Phase 2 Commit

- [ ] **Step P2.C: Commit all populated references**

```bash
git add plugins/expeed-dev/skills/references/
git commit -m "feat(references): add 8 populated reference files

- expeed-plan-template: handoff-ready plan structure
- expeed-coding-conventions: language-agnostic Expeed standards
- expeed-error-envelope: standardized error response schema
- expeed-logging-conventions: structured logging + PII handling
- expeed-review-checklist: code review gate with severity ratings
- expeed-commit-pr-format: conventional commits + PR body structure
- expeed-security-baseline: OWASP baseline + Expeed-specific rules
- expeed-multi-tenant-patterns: tenant isolation patterns"
```

---

## Phase 3: Skeleton References (3 tasks, 1 commit)

These require Expeed-specific knowledge (internal libs, org details, internal tools). Each ships as a well-structured outline with placeholder sections. `capturing-learnings` populates them during pilot.

### Task 13: `expeed-internal-libs.md` (skeleton)

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-internal-libs.md`

- [ ] **Step 13.1: Write skeleton**

```markdown
# Expeed Internal Libraries Catalog

> **Skeleton.** This file is populated during pilot and ongoing use via `capturing-learnings`. It is Expeed-specific and cannot be drafted from generic knowledge.

## How to use this catalog

When starting new work, check here first for a shared internal library that solves your problem. Prefer existing Expeed libraries over third-party alternatives when capability is equivalent.

## Libraries

### [Library name]
- **Purpose:** _TBD_
- **When to use:** _TBD_
- **When NOT to use:** _TBD_
- **Repo:** _TBD_
- **Docs:** _TBD_
- **Owner team:** _TBD_

---

## How to add a library to this catalog

Use the `capturing-learnings` skill. It will propose a PR to this file with the new entry.

## How to retire a library

If a library is deprecated, move it to the "Deprecated" section below and note the replacement. Don't delete — old projects may still reference it.

## Deprecated

_(none yet)_
```

### Task 14: `expeed-org-intro.md` (skeleton)

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-org-intro.md`

- [ ] **Step 14.1: Write skeleton**

```markdown
# Welcome to Expeed Software

> **Skeleton.** This file is populated during pilot via `capturing-learnings`. Organization-specific content cannot be drafted from generic knowledge.

## Who we are

_TBD — Expeed's mission, size, focus areas, client model._

## How we work

_TBD — ways of working, team structure, collaboration norms._

## Who owns what

_TBD — org chart reference, domain ownership, who to ask for what._

## Starter reading

_TBD — list of essential internal docs for new hires._

## Rituals & cadence

_TBD — standups, retros, planning, releases, on-call._
```

### Task 15: `expeed-tools-access.md` (skeleton)

**Files:**
- Create: `plugins/expeed-dev/skills/references/expeed-tools-access.md`

- [ ] **Step 15.1: Write skeleton**

```markdown
# Expeed Tools & Access

> **Skeleton.** This file is populated during pilot via `capturing-learnings`. Internal tooling details cannot be drafted from generic knowledge.

## Tools we use

- **Ticketing:** _TBD (Jira / Linear / Azure DevOps Boards)_
- **Version control:** _TBD (GitHub / Bitbucket / Azure DevOps Repos, and which repos go where)_
- **Chat:** _TBD_
- **CI/CD:** _TBD_
- **Observability:** _TBD_
- **Cloud / Infra:** _TBD_
- **VPN:** _TBD_

## How to get access

For each tool above: where to request access, who approves, rough turnaround time, what to check if access doesn't work.

## Who to ask for what

_TBD — rapid reference for common "I'm stuck getting access to X" situations._
```

### Phase 3 Commit

- [ ] **Step P3.C: Commit skeleton references**

```bash
git add plugins/expeed-dev/skills/references/
git commit -m "feat(references): add 3 skeleton references for Expeed-specific content

- expeed-internal-libs: catalog of internal libraries (populate via pilot)
- expeed-org-intro: org introduction for new hires (populate via pilot)
- expeed-tools-access: internal tooling access guide (populate via pilot)"
```

---

## Phase 4: CLAUDE.md Templates (8 tasks, 1 commit)

Each template is a starter `CLAUDE.md` for a specific stack. Used by `authoring-claude-md` in greenfield mode and as a baseline for brownfield mode.

All templates live in `plugins/expeed-dev/assets/claude-md-templates/`.

### Template structure (applies to all 8)

Every template follows this structure:

```markdown
# CLAUDE.md — [Stack Name]

## Project Overview
[TBD on scaffold; filled in per-project]

## Stack
[Stack-specific defaults]

## Conventions
[Stack-specific + reference to expeed-coding-conventions.md]

## Testing
[Stack-specific test patterns]

## Running Locally
[Stack-specific commands]

## Common Commands
[Build, test, lint, format]

## Expeed Baselines
This project follows Expeed baselines from the expeed-dev plugin:
- Error envelope: see references/expeed-error-envelope.md
- Logging: see references/expeed-logging-conventions.md
- Security: see references/expeed-security-baseline.md
- Review checklist: see references/expeed-review-checklist.md

## Overrides
_(Empty by default — use this section to explicitly override any Expeed baseline with a justification)_
```

Each stack-specific template fills in the sections above with defaults for that stack. Target length per template: ~80-150 lines.

### Task 16: `default.md` (base template)

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/default.md`

- [ ] **Step 16.1: Write the default template**

Use the template structure above. For `default.md`, the stack-specific sections say "Detect on use — this template is the fallback when the stack isn't recognized." Include a note: "If you're using this template, consider writing a stack-specific template for your stack and contributing it back via `capturing-learnings`."

### Task 17: `spring.md`

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/spring.md`

- [ ] **Step 17.1: Write the Spring template**

Stack section: Java 21+, Spring Boot 3.x, Maven or Gradle (detect), Spring Data JPA, Spring Security.
Conventions: constructor injection only (no `@Autowired`), no field injection, prefer records for DTOs, use Spring's `RestControllerAdvice` for the Expeed error envelope.
Testing: JUnit 5 + Mockito + Testcontainers for integration (note the Testcontainers 1.21.3+ requirement from user's global CLAUDE.md).
Running Locally: `./mvnw spring-boot:run` or `./gradlew bootRun`.
Common Commands: `./mvnw test`, `./mvnw verify`, `./mvnw spotless:apply` (or equivalent).

### Task 18: `micronaut.md`

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/micronaut.md`

- [ ] **Step 18.1: Write the Micronaut template**

Stack section: Java 21+, Micronaut 4.x, Gradle, Micronaut Data.
Conventions: Micronaut DI (compile-time), use `@Controller` and `@Client`, records for DTOs, Micronaut `@Error` handlers for the Expeed error envelope.
Testing: JUnit 5 + Testcontainers (note the 1.21.3+ requirement).
Running: `./gradlew run`.
Common Commands: `./gradlew test`, `./gradlew check`.

### Task 19: `nodejs.md`

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/nodejs.md`

- [ ] **Step 19.1: Write the Node.js template**

Stack section: Node.js 20+ LTS, TypeScript (default), framework neutral (Express / Nest / Fastify — note which in project overview).
Conventions: strict TypeScript, no `any` without justification, ESM modules, async/await only (no callbacks), error-first via explicit `Result<T, E>` or thrown domain errors.
Testing: Vitest or Jest + Supertest for HTTP + Testcontainers for DB.
Running: `npm run dev` or `pnpm dev`.
Common Commands: `npm test`, `npm run lint`, `npm run typecheck`.

### Task 20: `strapi.md`

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/strapi.md`

- [ ] **Step 20.1: Write the Strapi template**

Stack section: Strapi 4.x or 5.x, Node.js 20+, typically PostgreSQL.
Conventions: content types go through the admin UI first, then schema committed to git; custom controllers/services extend generated ones; plugin architecture for reusable features.
Testing: Jest for custom services; note that testing Strapi controllers is brittle — focus tests on services and policies.
Running: `npm run develop` (admin UI accessible).
Common Commands: `npm run build`, `npm run start`, `npm run strapi`.

### Task 21: `fastapi.md`

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/fastapi.md`

- [ ] **Step 21.1: Write the FastAPI template**

Stack section: Python 3.12+, FastAPI + Pydantic v2, SQLAlchemy 2.x (if DB), uv or poetry (detect).
Conventions: type hints everywhere, Pydantic models for all requests/responses, FastAPI exception handlers for the Expeed error envelope, dependency injection via FastAPI's `Depends`.
Testing: pytest + httpx + Testcontainers (Python flavor).
Running: `uvicorn app.main:app --reload`.
Common Commands: `pytest`, `ruff check`, `ruff format`, `mypy app`.

### Task 22: `react.md`

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/react.md`

- [ ] **Step 22.1: Write the React template**

Stack section: React 18+, TypeScript, Vite or Next.js (detect), React Query or SWR for data fetching, Zustand or Redux Toolkit for state (note which).
Conventions: functional components only, hooks for state/effects, no inline styles (use design system), strict TypeScript, components in PascalCase folders.
Testing: Vitest + React Testing Library, no Enzyme, test behavior not implementation, Playwright for E2E.
Running: `npm run dev`.
Common Commands: `npm test`, `npm run build`, `npm run lint`, `npm run typecheck`.

### Task 23: `angular.md`

**Files:**
- Create: `plugins/expeed-dev/assets/claude-md-templates/angular.md`

- [ ] **Step 23.1: Write the Angular template**

Stack section: Angular 17+ (standalone components default), TypeScript strict, RxJS for async, NgRx or signals for state.
Conventions: standalone components preferred, OnPush change detection, typed forms, no `any`, services injected via `inject()`.
Testing: Jasmine/Karma (or Jest if configured) + TestBed, Cypress or Playwright for E2E.
Running: `ng serve`.
Common Commands: `ng test`, `ng build`, `ng lint`.

### Phase 4 Commit

- [ ] **Step P4.C: Commit all templates**

```bash
git add plugins/expeed-dev/assets/claude-md-templates/
git commit -m "feat(templates): add 8 CLAUDE.md templates for major stacks

- default, spring, micronaut, nodejs, strapi, fastapi, react, angular"
```

---

## Phase 5: Core Discipline Skills (8 tasks, 1 commit)

Every skill task follows this sub-step pattern:

1. Create the `SKILL.md` file with exact frontmatter
2. Write the body sections per spec guidance
3. Validate frontmatter (YAML parse, name matches folder)

Skills live at `plugins/expeed-dev/skills/<skill-name>/SKILL.md`.

**Global skill authoring guidelines:**
- Frontmatter `description` describes the *trigger situation*, not the purpose. Good: "Use when starting creative work before implementation." Bad: "A skill for brainstorming."
- Body starts with `# <Skill Title>` and `## Overview`.
- Keep skills focused. Target 150-400 lines per skill.
- Reference other skills by their full plugin:skill name (e.g., `expeed-dev:writing-plans`).
- Reference files load via relative path from the skill's location (e.g., `../references/expeed-plan-template.md`).

### Task 24: `using-expeed-dev`

**Files:**
- Create: `plugins/expeed-dev/skills/using-expeed-dev/SKILL.md`

- [ ] **Step 24.1: Write frontmatter**

```yaml
---
name: using-expeed-dev
description: Use when starting any conversation — establishes how to find and use expeed-dev skills, requires invoking the right skill before any action.
---
```

- [ ] **Step 24.2: Write body**

Body sections:

- `# Using expeed-dev`
- `## Overview` — one paragraph explaining this is the entry/meta skill, analogous to using-superpowers but tuned for teams and organizations.
- `## When skills apply` — simple rule: if a skill might apply (even 1% chance), invoke it first before acting.
- `## Skill catalog` — list all 15 other skills grouped by category (Core Discipline, Handoff, Supporting, UI) with one-line triggers for each. This is the routing table.
- `## Priority order` — when multiple skills could apply, follow this order: (1) process skills (brainstorming, debugging) → (2) workflow skills (writing-plans, executing-plans) → (3) review skills (reviewing-plans, reviewing-code) → (4) supporting skills.
- `## Solo vs. team flow` — how to decide whether to use the team/handoff skills or the solo path.
- `## Red flags` — thoughts that indicate I'm rationalizing not using a skill ("this is simple", "I'll just do it first") with the correct response.

Target length: ~200 lines.

Reference point: look at obra/superpowers' `using-superpowers/SKILL.md` as a structural template.

- [ ] **Step 24.3: Validate**

```bash
python -c "
import yaml
with open('plugins/expeed-dev/skills/using-expeed-dev/SKILL.md') as f:
    content = f.read()
    fm = content.split('---')[1]
    data = yaml.safe_load(fm)
    assert data['name'] == 'using-expeed-dev', f'Name mismatch: {data[\"name\"]}'
    assert 'description' in data
    print('VALID')
"
```

Expected: `VALID`.

### Task 25: `brainstorming`

**Files:**
- Create: `plugins/expeed-dev/skills/brainstorming/SKILL.md`

- [ ] **Step 25.1: Write frontmatter**

```yaml
---
name: brainstorming
description: Use before any creative work — creating features, building components, adding functionality, or modifying behavior. Explores intent, requirements, and design before implementation. Brownfield-aware.
---
```

- [ ] **Step 25.2: Write body**

Body sections:

- `# Brainstorming`
- `## Overview` — turns ideas into specs through collaborative dialogue. Key distinction from superpowers' brainstorming: brownfield-aware, explores existing code before proposing approaches.
- `## Checklist` — ordered steps: (1) explore project context, (2) ask clarifying questions one at a time, (3) propose 2-3 approaches with trade-offs, (4) present design in sections, (5) write spec to `docs/expeed-dev/specs/YYYY-MM-DD-<topic>.md`, (6) self-review, (7) user reviews spec, (8) transition to `writing-plans`.
- `## The process` — detailed guidance on understanding the idea, exploring approaches, presenting the design.
- `## Brownfield discipline` — before proposing, read existing code, match patterns, justify deviations.
- `## Key principles` — one question at a time, multiple choice preferred, YAGNI ruthlessly, explore alternatives, incremental validation.
- `## Red flags` — "this is simple, no brainstorm needed" etc.
- `## After the design` — write spec, commit (if user allows), transition to writing-plans.

Target length: ~300 lines.

Reference point: obra/superpowers' `brainstorming/SKILL.md` — adapt its structure but add the brownfield discipline section.

- [ ] **Step 25.3: Validate**

```bash
python -c "
import yaml
with open('plugins/expeed-dev/skills/brainstorming/SKILL.md') as f:
    content = f.read()
    fm = content.split('---')[1]
    data = yaml.safe_load(fm)
    assert data['name'] == 'brainstorming'
    print('VALID')
"
```

### Task 26: `writing-plans`

**Files:**
- Create: `plugins/expeed-dev/skills/writing-plans/SKILL.md`

- [ ] **Step 26.1: Write frontmatter**

```yaml
---
name: writing-plans
description: Use when you have a spec or requirements for a multi-step task — produces a handoff-ready plan that someone other than the author can execute without ambiguity.
---
```

- [ ] **Step 26.2: Write body**

Body sections:

- `# Writing Plans (Handoff-Ready)`
- `## Overview` — plans are contracts between people. They must be rigorous enough that an executor other than the author can run them. Even solo plans benefit from this discipline (future-you is a different person).
- `## Required plan sections` — cites `../references/expeed-plan-template.md` as the authoritative source of required sections.
- `## Process` — (1) start from a spec (from brainstorming), (2) identify acceptance criteria and non-goals first, (3) identify files to touch, (4) identify existing patterns to follow (brownfield), (5) enumerate edge cases, (6) write executor FAQ anticipating questions, (7) write review checklist, (8) save to `docs/expeed-dev/plans/<ticket-id>-<topic>.md`, (9) transition to `reviewing-plans` if handoff-bound.
- `## File paths always exact` — no "TBD" files, no "appropriate file" language.
- `## Tasks must be bite-sized` — 2-5 minute atomic steps, each with validation.
- `## Self-review before handing off` — placeholder scan, consistency check, spec coverage check.
- `## Transition` — once approved, either: (a) self-executes via `executing-plans`, (b) hands off via `reviewing-plans` + assignment.

Target length: ~300 lines.

Reference point: obra/superpowers' `writing-plans/SKILL.md` — adapt for handoff rigor.

- [ ] **Step 26.3: Validate** — same pattern as above.

### Task 27: `executing-plans`

**Files:**
- Create: `plugins/expeed-dev/skills/executing-plans/SKILL.md`

- [ ] **Step 27.1: Write frontmatter**

```yaml
---
name: executing-plans
description: Use when you have a written plan to execute — runs tasks in order, flags any deviation inline, and refuses to improvise.
---
```

- [ ] **Step 27.2: Write body**

Body sections:

- `# Executing Plans`
- `## Overview` — disciplined execution of a plan. Works whether you wrote the plan yourself or are picking it up from someone else. The defining rule: **flag deviations, don't improvise**.
- `## Before starting` — read the plan in full, confirm it's unambiguous, confirm environment readiness, refuse to start if the plan is ambiguous (ask the author).
- `## During execution` — one step at a time, mark checkboxes as complete, read sibling files to match existing patterns (brownfield), when reality differs from plan → log a deviation in the plan's Deviation Log section and pause.
- `## Deviation log format` — timestamp, step number, what was expected, what was found, what you did, whether you asked for guidance.
- `## When to stop and ask` — ambiguity you can't resolve, missing context, test failure not addressed in plan, scope expansion temptation.
- `## Completion` — every plan step checked, no deviations unaddressed, ready to hand to `verification-before-completion`.

Target length: ~250 lines.

- [ ] **Step 27.3: Validate** — YAML parse pattern.

### Task 28: `systematic-debugging`

**Files:**
- Create: `plugins/expeed-dev/skills/systematic-debugging/SKILL.md`

- [ ] **Step 28.1: Write frontmatter**

```yaml
---
name: systematic-debugging
description: Use when encountering any bug, test failure, or unexpected behavior before proposing fixes. Root-cause first, never patch symptoms.
---
```

- [ ] **Step 28.2: Write body**

Body sections:

- `# Systematic Debugging`
- `## Overview` — root-cause debugging. Never patch symptoms, never use temporary fixes, never bypass safety checks.
- `## Process` — (1) reproduce reliably, (2) isolate to smallest failing case, (3) form a hypothesis, (4) test the hypothesis, (5) fix at root cause, (6) verify the fix resolves the original symptom AND the smallest case, (7) add a regression test.
- `## Evidence-based` — read the actual error / logs / stack, don't guess.
- `## Log inspection` — cites `../references/expeed-logging-conventions.md` for log format, look for correlation IDs, trace across services.
- `## Anti-patterns` — random retries, catch-and-ignore, --force flags, bypassing tests, "works on my machine" as an explanation.
- `## When to ask for help` — after N hypotheses that don't fit, after reading the surrounding code twice without progress.

Target length: ~200 lines.

- [ ] **Step 28.3: Validate**

### Task 29: `verification-before-completion`

**Files:**
- Create: `plugins/expeed-dev/skills/verification-before-completion/SKILL.md`

- [ ] **Step 29.1: Write frontmatter**

```yaml
---
name: verification-before-completion
description: Use when about to claim work is complete, fixed, or passing, before committing or creating PRs — requires running verification commands and confirming output before success claims.
---
```

- [ ] **Step 29.2: Write body**

Body sections:

- `# Verification Before Completion`
- `## Overview` — evidence before assertions. No "done" claims without proof.
- `## The checklist` — maps directly to the user's global CLAUDE.md "Before Claiming Done" rule. Each check is a step: re-read modified files, list hardcoded values and decide if they should be configurable, list runtime environment assumptions, list deviations from plan, list edge cases not handled, run lint/build/tests, ask "would a staff engineer approve this?", rate production readiness 1-10.
- `## Blocking threshold` — if production readiness < 8, report what's missing to the user BEFORE claiming completion.
- `## Evidence format` — command run + exit code + summary of output. "Tests passed" is not evidence. "`pytest -v` exited 0, 142 passed, 0 failed" is evidence.
- `## Trivial changes` — config updates, typos, single-line fixes — abbreviated checklist (re-read + run). Full checklist applies to anything with logic.

Target length: ~200 lines.

- [ ] **Step 29.3: Validate**

### Task 30: `requesting-review`

**Files:**
- Create: `plugins/expeed-dev/skills/requesting-review/SKILL.md`

- [ ] **Step 30.1: Write frontmatter**

```yaml
---
name: requesting-review
description: Use when opening a pull request or marking work ready for review — produces an Expeed-format PR body with plan link, deviations, and test evidence.
---
```

- [ ] **Step 30.2: Write body**

Body sections:

- `# Requesting Review`
- `## Overview` — generate the review request in Expeed's format. Everything a reviewer needs, nothing they don't.
- `## Prerequisites` — `verification-before-completion` has run, all tests pass, plan (if one) is updated with any deviations.
- `## PR body structure` — cites `../references/expeed-commit-pr-format.md` for structure. Required: Summary, Plan link (if applicable), Deviations from plan, Test evidence, Screenshots (if UI), Review checklist.
- `## How to write a summary` — what, why, how — 2-3 sentences per. Not what the diff shows — readers can see the diff.
- `## Deviations section` — if any plan step was deviated from, say what and why. If no plan existed, skip this section.
- `## Test evidence` — commands + outputs (from `verification-before-completion`), not prose claims.
- `## After opening the PR` — assign reviewers, link in ticket system, respond to comments within SLA.

Target length: ~200 lines.

- [ ] **Step 30.3: Validate**

### Task 31: `reviewing-code`

**Files:**
- Create: `plugins/expeed-dev/skills/reviewing-code/SKILL.md`

- [ ] **Step 31.1: Write frontmatter**

```yaml
---
name: reviewing-code
description: Use when reviewing a pull request or someone else's code — applies Expeed's consistency checklist with severity ratings and flags conflicts with existing repo conventions.
---
```

- [ ] **Step 31.2: Write body**

Body sections:

- `# Reviewing Code`
- `## Overview` — consistency gate. Every reviewer uses this checklist. Severity-rated, so feedback is calibrated.
- `## Before reviewing` — if there's a plan, invoke `auditing-plan-fidelity` first.
- `## The checklist` — cites `../references/expeed-review-checklist.md` as the authoritative list. Run each category: correctness, tests, security, performance, readability, Expeed conventions.
- `## Severity ratings` — Blocker / Major / Minor / Nit with definitions. Every comment gets a severity tag.
- `## Handling conventions conflicts` — when Expeed conventions conflict with existing repo patterns: flag it explicitly, don't auto-prefer either, ask the author which wins for this repo and document in the repo's CLAUDE.md.
- `## Review output format` — structured comment: category, severity, specific line reference, suggestion or question.
- `## When to request changes vs. comment` — Blocker or Major → request changes. Minor or Nit → comment.

Target length: ~250 lines.

- [ ] **Step 31.3: Validate**

### Phase 5 Commit

- [ ] **Step P5.C: Commit core discipline skills**

```bash
git add plugins/expeed-dev/skills/
git commit -m "feat(skills): add 8 core discipline skills

- using-expeed-dev: entry/meta skill
- brainstorming: idea to spec, brownfield-aware
- writing-plans: handoff-ready plans
- executing-plans: disciplined execution with deviation flagging
- systematic-debugging: root-cause only
- verification-before-completion: evidence-based done claims
- requesting-review: Expeed PR format
- reviewing-code: consistency gate with severity ratings"
```

---

## Phase 6: Handoff Skills (2 tasks, 1 commit)

### Task 32: `reviewing-plans`

**Files:**
- Create: `plugins/expeed-dev/skills/reviewing-plans/SKILL.md`

- [ ] **Step 32.1: Write frontmatter**

```yaml
---
name: reviewing-plans
description: Use before handing off a plan to someone else — verifies the plan is unambiguous, complete, and executable by a non-author.
---
```

- [ ] **Step 32.2: Write body**

Body sections:

- `# Reviewing Plans`
- `## Overview` — the approval gate before a plan is handed off. The question the reviewer answers: "If I give this to someone who doesn't know what the author was thinking, can they execute it without ambiguity?"
- `## When to use` — anytime a plan author ≠ executor, OR a self-review pass before solo execution of a complex plan.
- `## Checklist` — (1) all required sections present per `../references/expeed-plan-template.md`, (2) acceptance criteria are observable and testable, (3) files to touch are exact paths (not "appropriate file"), (4) existing patterns referenced (brownfield), (5) edge cases enumerated, (6) non-goals explicit, (7) executor FAQ anticipates known ambiguities, (8) review checklist agreed, (9) no TBDs or placeholders.
- `## Rejection criteria` — any checklist item failing → reject with specific feedback.
- `## Outcomes` — (a) approved: commit with "plan reviewed and approved" note, assign executor, (b) rejected: specific feedback, author revises, re-review.

Target length: ~200 lines.

- [ ] **Step 32.3: Validate**

### Task 33: `auditing-plan-fidelity`

**Files:**
- Create: `plugins/expeed-dev/skills/auditing-plan-fidelity/SKILL.md`

- [ ] **Step 33.1: Write frontmatter**

```yaml
---
name: auditing-plan-fidelity
description: Use after plan execution and before code review — compares the actual diff to the plan and produces a drift audit report.
---
```

- [ ] **Step 33.2: Write body**

Body sections:

- `# Auditing Plan Fidelity`
- `## Overview` — given a plan and the git diff since the plan was committed, determine: was the plan followed? What deviated? Was the deviation justified and recorded?
- `## When to use` — before `reviewing-code`, on any work that had a plan.
- `## Inputs` — (1) plan file path, (2) diff range (usually `git diff main...HEAD`).
- `## Process` — (1) read the plan's "Files to Touch" section, (2) compare to files actually changed in diff, (3) for each file: changed as planned? missed from plan? changed unexpectedly?, (4) read plan's Acceptance Criteria, verify each, (5) read Deviation Log, check each entry has justification, (6) produce audit report.
- `## Audit report format` — structured: files in plan but not changed, files changed but not in plan, acceptance criteria verified / unverified / deviated, deviation log entries with lead approval status, overall verdict (pass / pass-with-notes / fail).
- `## Handoff to `reviewing-code`` — audit report gets posted as the first comment on the PR; reviewer then starts their code review.

Target length: ~200 lines.

- [ ] **Step 33.3: Validate**

### Phase 6 Commit

- [ ] **Step P6.C: Commit handoff skills**

```bash
git add plugins/expeed-dev/skills/
git commit -m "feat(skills): add 2 handoff skills

- reviewing-plans: approval gate before handoff
- auditing-plan-fidelity: post-execution drift audit"
```

---

## Phase 7: Supporting Skills (5 tasks, 1 commit)

### Task 34: `authoring-claude-md`

**Files:**
- Create: `plugins/expeed-dev/skills/authoring-claude-md/SKILL.md`

- [ ] **Step 34.1: Write frontmatter**

```yaml
---
name: authoring-claude-md
description: Use when scaffolding or updating a repo's CLAUDE.md — auto-detects stack, infers existing conventions for brownfield repos, merges with Expeed baselines.
---
```

- [ ] **Step 34.2: Write body**

Body sections:

- `# Authoring CLAUDE.md`
- `## Overview` — two modes: greenfield (template-based) and brownfield (inference-based). In both, Expeed baselines are applied only where compatible with existing code.
- `## Brownfield mode` — (1) scan `package.json` / `pom.xml` / `build.gradle` / `pyproject.toml` / etc. to detect stack, (2) scan file structure (folder names, test locations), (3) scan a sample of existing files for naming conventions, (4) choose matching template from `../../assets/claude-md-templates/`, (5) draft CLAUDE.md reflecting what's there, (6) annotate with Expeed baselines, (7) present to user for review.
- `## Greenfield mode` — (1) ask user for stack, (2) pick matching template, (3) fill in project name and description, (4) commit.
- `## Escape hatches` — every generated CLAUDE.md has an "Overrides" section. User fills in when a baseline doesn't fit.
- `## Templates reference` — cites `../../assets/claude-md-templates/` and lists available templates.
- `## Update mode` — if a CLAUDE.md already exists, don't overwrite — merge proposed changes into an annotated diff the user reviews.

Target length: ~250 lines.

- [ ] **Step 34.3: Validate**

### Task 35: `exploring-codebase`

**Files:**
- Create: `plugins/expeed-dev/skills/exploring-codebase/SKILL.md`

- [ ] **Step 35.1: Write frontmatter**

```yaml
---
name: exploring-codebase
description: Use when joining an unfamiliar repo or before making non-trivial changes in one — produces a structured mental model of entry points, components, data flow, and tests.
---
```

- [ ] **Step 35.2: Write body**

Body sections:

- `# Exploring Codebase`
- `## Overview` — structured walkthrough of an unfamiliar repo. Produces a mental model document the dev can reference later.
- `## Process` — (1) read README and CLAUDE.md first, (2) identify entry points (main, app, index), (3) map top-level structure, (4) trace one representative request/operation end-to-end, (5) locate tests and note conventions, (6) locate configuration and env setup, (7) locate deploy config, (8) produce mental model doc.
- `## Mental model doc format` — structured Markdown with sections: Overview, Stack, Entry Points, Core Components, Data Flow, Tests, Configuration, Deploy, Gotchas Discovered.
- `## Save location` — `.claude/project-notes.md` or similar local-to-repo spot.
- `## When to re-run` — after a major refactor, after 3+ months away, after a framework upgrade.

Target length: ~200 lines.

- [ ] **Step 35.3: Validate**

### Task 36: `onboarding-new-hire`

**Files:**
- Create: `plugins/expeed-dev/skills/onboarding-new-hire/SKILL.md`

**Note:** This skill's workflow is complete, but it depends on skeleton references (`expeed-org-intro.md`, `expeed-tools-access.md`). The skill itself is fully authored; effectiveness grows as the references populate.

- [ ] **Step 36.1: Write frontmatter**

```yaml
---
name: onboarding-new-hire
description: Use when a developer just joined Expeed and needs a first-week guide — walks through tool access, org introduction, and first project readiness.
---
```

- [ ] **Step 36.2: Write body**

Body sections:

- `# Onboarding New Hire`
- `## Overview` — company-level first-week guide for a new Expeed developer. Runs once per hire.
- `## Day 1 checklist` — accept offer, fill HR docs, receive laptop, get SSO credentials, install Claude Code, install expeed-dev plugin (show the commands — note that the marketplace URL is filled in by Expeed).
- `## Tool access` — walk through request process for each tool in `../references/expeed-tools-access.md`. If a tool isn't in the references yet (skeleton), ask the user what tool they need and capture it via `capturing-learnings` for the next hire.
- `## Org introduction` — read `../references/expeed-org-intro.md`, answer the new hire's questions, capture any gaps.
- `## First week goals` — pair with a buddy, shadow one client team, complete starter ticket, introduce to key people.
- `## Transition` — after first week, hand off to `exploring-codebase` for the first project.

Target length: ~200 lines.

- [ ] **Step 36.3: Validate**

### Task 37: `capturing-learnings`

**Files:**
- Create: `plugins/expeed-dev/skills/capturing-learnings/SKILL.md`

- [ ] **Step 37.1: Write frontmatter**

```yaml
---
name: capturing-learnings
description: Use whenever a team learns something new — a gotcha, a convention, an incident, a pattern — and route it to the right durable location automatically.
---
```

- [ ] **Step 37.2: Write body**

Body sections:

- `# Capturing Learnings`
- `## Overview` — the feedback loop that keeps expeed-dev alive. Every real-world learning becomes durable knowledge in the right place.
- `## When to use` — after an incident, after discovering a gotcha, after establishing a new convention, after a team retro, whenever you think "I wish someone had told me that."
- `## Decision tree` — given a learning, route to:
  - **Repo-specific** (only this one repo cares) → edit the repo's `CLAUDE.md`, commit.
  - **Expeed-wide** (all projects benefit) → propose a PR to `plugins/expeed-dev/skills/references/*.md`.
  - **New procedure** (recurring workflow Claude should know) → propose a PR creating a new skill.
  - **Personal** (just for me) → suggest an auto-memory entry.
- `## PR generation` — use `gh pr create` (or equivalent for the host) with a clear title and body describing the learning and why it belongs here.
- `## Review expectations` — PRs from this skill go through normal code review. No auto-merge.
- `## Anti-patterns` — don't capture generic best practices (Claude already knows them), don't capture ephemeral state, don't capture things already in CLAUDE.md.

Target length: ~250 lines.

- [ ] **Step 37.3: Validate**

### Task 38: `switching-projects`

**Files:**
- Create: `plugins/expeed-dev/skills/switching-projects/SKILL.md`

- [ ] **Step 38.1: Write frontmatter**

```yaml
---
name: switching-projects
description: Use when a developer is moving from one Expeed client project to another — loads the new project's conventions, summarizes differences from the previous project.
---
```

- [ ] **Step 38.2: Write body**

Body sections:

- `# Switching Projects`
- `## Overview` — lighter than full onboarding. Assumes Expeed knowledge. Focuses on deltas between the previous project and the new one.
- `## Process` — (1) read the new project's `CLAUDE.md`, (2) if no CLAUDE.md, suggest running `authoring-claude-md`, (3) read project README, (4) compare stack/conventions to the previous project (which the user names), (5) flag differences in tabular form, (6) identify 3-5 gotchas most likely to trip up a dev coming from the previous project, (7) hand off to `exploring-codebase` if deeper walk-through is needed.
- `## Delta report format` — table with columns: Concern, Previous Project, New Project, Watch Out For.
- `## When not to use` — if the new project uses a totally different stack, use `exploring-codebase` from scratch instead.

Target length: ~150 lines.

- [ ] **Step 38.3: Validate**

### Phase 7 Commit

- [ ] **Step P7.C: Commit supporting skills**

```bash
git add plugins/expeed-dev/skills/
git commit -m "feat(skills): add 5 supporting skills

- authoring-claude-md: scaffold/infer per-repo CLAUDE.md
- exploring-codebase: structured walkthrough for unfamiliar repos
- onboarding-new-hire: first-week guide (depends on skeleton refs)
- capturing-learnings: feedback loop into durable knowledge
- switching-projects: cross-project context switch helper"
```

---

## Phase 8: UI Stub Skill (1 task, 1 commit)

### Task 39: `designing-ui` (stub)

**Files:**
- Create: `plugins/expeed-dev/skills/designing-ui/SKILL.md`

- [ ] **Step 39.1: Write frontmatter**

```yaml
---
name: designing-ui
description: Use for UI design and development tasks — guides design-first UI work. STUB — full content pending Expeed design team input.
---
```

- [ ] **Step 39.2: Write body**

Body sections:

- `# Designing UI`
- `## Status` — explicit callout: "This skill is a stub in `v1.0.0-rc.1`. Full content is pending input from Expeed's design team and will be delivered before `v1.0.0` ships org-wide. Using this skill in its current form will produce limited guidance."
- `## Provisional guidance` — until the design team input arrives, fall back to: (a) respect the project's existing design system, (b) prefer accessibility-first (WCAG 2.1 AA), (c) design-first workflow (low-fi → high-fi → code), (d) invoke superpowers' `frontend-design` skill if installed alongside expeed-dev.
- `## What's coming` — sections that will be filled in: Expeed's design system reference, design tokens, component library catalog, design review workflow, handoff from design team to developers.
- `## Contribute` — if a developer has design-team-approved content to contribute, use `capturing-learnings` with the "Expeed-wide" path.

Target length: ~80 lines (stub, kept short intentionally).

- [ ] **Step 39.3: Validate**

### Phase 8 Commit

- [ ] **Step P8.C: Commit UI stub**

```bash
git add plugins/expeed-dev/skills/designing-ui/
git commit -m "feat(skills): add designing-ui stub (full content pending design team)"
```

---

## Phase 9: Validation Script & Smoke Test (3 tasks, 1 commit)

### Task 40: Create plugin validation script

**Files:**
- Create: `scripts/validate-plugin.sh`

- [ ] **Step 40.1: Write the validation script**

```bash
#!/usr/bin/env bash
# validate-plugin.sh — structural validation of the expeed-dev plugin
# Usage: bash scripts/validate-plugin.sh
# Exits 0 if valid, 1 if any issues found.

set -e

PLUGIN_ROOT="plugins/expeed-dev"
ERRORS=0

echo "== Validating $PLUGIN_ROOT =="

# 1. plugin.json exists and is valid JSON
if [ ! -f "$PLUGIN_ROOT/.claude-plugin/plugin.json" ]; then
  echo "FAIL: plugin.json not found"
  ERRORS=$((ERRORS + 1))
else
  if ! python -c "import json; json.load(open('$PLUGIN_ROOT/.claude-plugin/plugin.json'))" 2>/dev/null; then
    echo "FAIL: plugin.json is not valid JSON"
    ERRORS=$((ERRORS + 1))
  else
    echo "OK: plugin.json is valid JSON"
  fi
fi

# 2. Every SKILL.md has valid frontmatter with name + description
for skill_dir in "$PLUGIN_ROOT"/skills/*/; do
  skill_name=$(basename "$skill_dir")
  # Skip references (it's not a skill)
  if [ "$skill_name" = "references" ]; then
    continue
  fi
  skill_file="$skill_dir/SKILL.md"
  if [ ! -f "$skill_file" ]; then
    echo "FAIL: $skill_dir has no SKILL.md"
    ERRORS=$((ERRORS + 1))
    continue
  fi
  # Parse frontmatter via python
  result=$(python -c "
import sys, yaml
try:
    content = open('$skill_file').read()
    parts = content.split('---')
    if len(parts) < 3:
        print('FAIL:no_frontmatter')
        sys.exit(0)
    fm = yaml.safe_load(parts[1])
    if 'name' not in fm:
        print('FAIL:no_name')
        sys.exit(0)
    if 'description' not in fm:
        print('FAIL:no_description')
        sys.exit(0)
    if fm['name'] != '$skill_name':
        print(f'FAIL:name_mismatch:{fm[\"name\"]}')
        sys.exit(0)
    print('OK')
except Exception as e:
    print(f'FAIL:parse_error:{e}')
")
  if [[ "$result" == OK* ]]; then
    echo "OK: $skill_name"
  else
    echo "FAIL: $skill_name -> $result"
    ERRORS=$((ERRORS + 1))
  fi
done

# 3. All references exist
REFS_DIR="$PLUGIN_ROOT/skills/references"
EXPECTED_REFS=(
  expeed-coding-conventions.md
  expeed-error-envelope.md
  expeed-logging-conventions.md
  expeed-plan-template.md
  expeed-review-checklist.md
  expeed-commit-pr-format.md
  expeed-security-baseline.md
  expeed-internal-libs.md
  expeed-multi-tenant-patterns.md
  expeed-org-intro.md
  expeed-tools-access.md
)
for ref in "${EXPECTED_REFS[@]}"; do
  if [ ! -f "$REFS_DIR/$ref" ]; then
    echo "FAIL: reference $ref missing"
    ERRORS=$((ERRORS + 1))
  fi
done

# 4. All templates exist
TEMPLATES_DIR="$PLUGIN_ROOT/assets/claude-md-templates"
EXPECTED_TEMPLATES=(
  default.md spring.md micronaut.md nodejs.md strapi.md fastapi.md react.md angular.md
)
for tpl in "${EXPECTED_TEMPLATES[@]}"; do
  if [ ! -f "$TEMPLATES_DIR/$tpl" ]; then
    echo "FAIL: template $tpl missing"
    ERRORS=$((ERRORS + 1))
  fi
done

# Summary
echo "== Validation complete =="
if [ "$ERRORS" -gt 0 ]; then
  echo "FAILED: $ERRORS issue(s) found"
  exit 1
fi
echo "PASSED"
```

- [ ] **Step 40.2: Make the script executable (Unix-style; optional on Windows)**

```bash
chmod +x scripts/validate-plugin.sh 2>/dev/null || true
```

### Task 41: Run validation

- [ ] **Step 41.1: Run the validation script**

```bash
bash scripts/validate-plugin.sh
```

Expected: `PASSED` at the end, exit code 0.

If any `FAIL` lines appear, fix the specific issue before proceeding:
- Missing file → go back to the relevant task, create it
- Invalid frontmatter → fix the `SKILL.md`, re-run
- Name mismatch → either rename the folder or fix the frontmatter

Do NOT proceed to smoke test until validation is clean.

### Task 42: Smoke test (manual)

- [ ] **Step 42.1: Local install check**

Document (in a final `docs/pilot-setup.md` file) how a pilot team member would install the plugin from a local path during pilot:

```bash
# From the plugin's workspace root
claude plugin marketplace add <marketplace-url-or-local-path>
claude plugin install expeed-dev
```

- [ ] **Step 42.2: Enumerate skill discovery**

Start a fresh Claude Code session with the plugin installed. Verify Claude lists all 16 expeed-dev skills in its available skills. Check that no skill is missing and no skill has a broken frontmatter.

- [ ] **Step 42.3: Invoke one skill end-to-end**

Pick `brainstorming` and run it on a throwaway idea (e.g., "let's add a health check endpoint"). Verify:
- Skill invokes without error
- Writes a spec file to `docs/expeed-dev/specs/YYYY-MM-DD-<topic>.md`
- Commits cleanly (if user permits commit)

If any part of this smoke test fails, file an issue in the plugin repo and fix before tagging rc.1.

### Phase 9 Commit

- [ ] **Step P9.C: Commit validation script and pilot setup doc**

```bash
git add scripts/ docs/pilot-setup.md
git commit -m "chore: add plugin validation script and pilot setup doc"
```

---

## Phase 10: Finalize v1.0.0-rc.1 (2 tasks, 1 commit, 1 tag)

### Task 43: Finalize workspace README

**Files:**
- Modify: `README.md` (workspace root)
- Modify: `plugins/expeed-dev/README.md`

- [ ] **Step 43.1: Update workspace README**

Ensure the workspace README reflects the `v1.0.0-rc.1` status. Add a "Contents" section linking to the plugin, spec, and plan.

- [ ] **Step 43.2: Update plugin README**

Ensure the plugin README lists all 16 skills with one-liner triggers (should already be done in Task 4; verify it's current).

### Task 44: Tag v1.0.0-rc.1

- [ ] **Step 44.1: Final commit**

```bash
git add .
git commit -m "chore: finalize v1.0.0-rc.1 pilot release" --allow-empty
```

- [ ] **Step 44.2: Tag**

```bash
git tag -a v1.0.0-rc.1 -m "expeed-dev v1.0.0-rc.1 — pilot release

All 16 skills, 8 populated references, 3 skeleton references,
8 CLAUDE.md templates. Ready for pilot team installation."
```

- [ ] **Step 44.3: Confirm tag**

```bash
git tag -l
git log --oneline -20
```

Expected: `v1.0.0-rc.1` listed. Last ~20 commits visible.

---

## Self-Review Checklist (run after plan is complete, not after each task)

### Spec coverage
- [ ] Every skill in spec §9 has a task that creates it
- [ ] Every reference in spec §11.1 has a task that creates it
- [ ] Every template in spec §11.2 has a task that creates it
- [ ] plugin.json + README + validation covered

### Placeholder scan
- [ ] No "TBD" in task steps (TBDs in reference skeletons are intentional — those are spec-approved)
- [ ] No "implement later" or "appropriate error handling" language
- [ ] No "similar to Task N" without inline repetition

### Type consistency
- [ ] Skill names in frontmatter match folder names (validated by script)
- [ ] Reference file paths referenced in skills match actual reference file paths
- [ ] Template paths referenced by authoring-claude-md match actual template paths

### Scope
- [ ] Plan covers v1.0.0-rc.1 only (not v1.0.0 rollout — that's operational, not implementation)
- [ ] No skill is built more than once
- [ ] No extra skills beyond the 16 in spec

---

## Execution Notes for the Implementer

1. **Content authoring over code authoring.** Most tasks are writing Markdown, not code. Focus on clarity, concrete examples, and following existing patterns (superpowers skills are a good reference point for structure).

2. **Reference the spec.** When in doubt about what to put in a skill, open `docs/specs/2026-04-12-expeed-dev-design.md` and find the relevant section (mostly §9 for skills, §11 for references).

3. **Commit at phase boundaries.** Don't commit after every file — commits per task become noisy. Commit at the end of each phase as shown.

4. **Validate frequently.** Run `bash scripts/validate-plugin.sh` after Phase 5 onwards to catch structural issues early. Don't wait for Phase 9.

5. **Skeleton references are not "empty".** They have a clear outline and TBD markers. Don't leave them literally blank — ship the structure even if the content is placeholder.

6. **Length guidance is a target, not a limit.** If a section genuinely needs more words, write them. If fewer suffice, fewer is better. YAGNI over padding.

7. **If stuck on a skill's content, consult superpowers.** obra/superpowers has well-regarded versions of brainstorming, writing-plans, executing-plans, systematic-debugging, verification-before-completion. Adapt their structures but change the framing to match expeed-dev's team thesis (see spec §3).

8. **Stop and ask.** If the spec is ambiguous on any detail, stop and ask the user — don't improvise. This is the same rule that `executing-plans` enforces; practice what the plugin preaches.

---

**End of implementation plan.**
