---
name: exploring-codebase
description: Use when joining an unfamiliar repo or before making non-trivial changes in one — produces a structured mental model of entry points, components, data flow, and tests.
---

# Exploring Codebase

## Overview

Jumping into an unfamiliar repo without a mental model is how developers introduce bugs in the wrong layer, duplicate logic that already exists, or violate conventions they didn't know about. This skill produces a structured mental model before any code changes begin.

The output is a Markdown document — saved to `.claude/project-notes.md` — that gives Claude and the developer a shared map of the repo. Every future session in this repo can start by reading that file instead of re-exploring from scratch.

This skill is not about reading every file. It is about tracing the shape of the system: where things start, where they go, how they are tested, and what the gotchas are.

## Process

Work through these steps in order. Each step builds on the previous.

### Step 1: Read README and CLAUDE.md First

Before looking at any source code:

1. Read `README.md` — understand the project's stated purpose, setup instructions, and any known caveats.
2. Read `CLAUDE.md` — this is the fastest path to conventions. If it's thorough, steps 3-5 may be quick confirmations rather than discoveries.
3. Note any sections marked as "Overrides" in CLAUDE.md — these are intentional departures from defaults that you'll need to respect.

If CLAUDE.md doesn't exist, note this as a gap and suggest running `expeed-dev:authoring-claude-md` after the exploration is complete.

### Step 2: Identify Entry Points

Find where the system starts. Entry points vary by type:

| Application Type | Where to Look |
|-----------------|---------------|
| Spring Boot | `@SpringBootApplication` class, `main()` method |
| Micronaut | `Application.main()`, `Application.run()` |
| Express / Node.js | `index.ts`, `server.ts`, `app.ts` |
| FastAPI | `main.py`, `app = FastAPI()` |
| React | `index.tsx`, `App.tsx` |
| Angular | `main.ts`, `app.module.ts`, `app.component.ts` |
| CLI tool | `main()`, `cli.py`, `bin/` directory |
| Background job | Scheduler configuration, cron setup, queue consumer |

For each entry point found:
- Note its file path
- Note what it initializes or wires up
- Note what it hands off to

### Step 3: Map Top-Level Structure

Do not read every directory. Map the shape:

```
src/
  controllers/    — HTTP layer, routing
  services/       — business logic
  repositories/   — data access
  models/         — domain entities
  config/         — wiring and configuration
  util/           — shared utilities
```

For each top-level directory, write one sentence: what lives here and what it's responsible for. If a directory's purpose is unclear from its name alone, sample 2-3 files to infer it.

Flag any directories that look like tech debt: `legacy/`, `deprecated/`, `old/`, or directories that seem to duplicate another.

### Step 4: Trace One Representative Operation End-to-End

Pick one representative operation — a common API endpoint, a page load, a background job — and trace it from entry to exit through every layer it touches.

For a web API, trace: HTTP request → controller → service → repository → database → response.
For a background job, trace: trigger → handler → business logic → side effects → completion.
For a UI component, trace: user action → event handler → state change → render.

Document the full path with file names at each hop. This trace reveals:
- How layers communicate (interfaces, direct calls, events)
- Where cross-cutting concerns live (auth, logging, error handling)
- Whether the architecture matches what the README claims

### Step 5: Locate Tests and Note Conventions

Find the test root(s) and characterize the test suite:

- **Test framework:** JUnit 5, Jest, pytest, Jasmine, etc.
- **Test locations:** Same directory as source? Separate `test/` tree? Both?
- **Test naming:** `*Test.java`, `*.spec.ts`, `test_*.py`?
- **Integration vs unit split:** Are they separated by directory, annotation, or file name prefix?
- **How to run:** The exact command (e.g., `./gradlew test`, `npm test`, `pytest`)
- **Test coverage:** Is a threshold configured? Where?

Sample 2-3 test files to understand what "a good test" looks like in this codebase. Note any unusual helpers, fixtures, or base classes that tests rely on.

### Step 6: Locate Configuration and Environment Setup

Find how the application is configured:

- **Local config:** `application.yml`, `.env`, `config.js`, etc.
- **Secrets management:** Environment variables, vault, config server?
- **Profile/environment switching:** How does local differ from staging/production?
- **Required env vars:** What must be set for the app to start?

Note any `*.example` or `*.template` config files — these are the documented baseline for local setup.

### Step 7: Locate Deploy Configuration

Find how the application gets to production:

- **CI/CD:** `.github/workflows/`, `Jenkinsfile`, `gitlab-ci.yml`, `bitbucket-pipelines.yml`
- **Containerization:** `Dockerfile`, `docker-compose.yml`
- **Infrastructure:** Kubernetes manifests (`k8s/`, `helm/`), Terraform, CloudFormation
- **Deploy scripts:** `Makefile`, shell scripts in `scripts/`

Note what triggers a deployment, what environments exist, and whether there are manual steps.

### Step 8: Produce Mental Model Document

Compile everything into `.claude/project-notes.md`. Use this structure:

```markdown
# [Project Name] — Mental Model

_Last updated: [date] | Explored by: [author]_

## Overview
[1-2 sentences: what this system does and why it exists]

## Stack
- Language: [language and version]
- Framework: [framework and version]
- Database: [database type and how it's accessed]
- Key dependencies: [3-5 most significant libraries]

## Entry Points
- [file path]: [what it does]
- [file path]: [what it does]

## Core Components
| Component | Path | Responsibility |
|-----------|------|----------------|
| [name] | [path] | [one sentence] |

## Data Flow
[Trace from Step 4, written as prose or a numbered sequence]

## Tests
- Framework: [name]
- Location: [path]
- Run with: `[command]`
- Coverage threshold: [N%] or "none configured"
- Conventions: [key observations]

## Configuration
- Local config: [path]
- Required env vars: [list or "see .env.example"]
- Profile switching: [how]

## Deploy
- CI/CD: [system and trigger]
- Environments: [list]
- Containerized: [yes/no, tool]

## Gotchas Discovered
- [Anything surprising, inconsistent, or worth warning a new developer about]
```

## Save Location

Write the document to `.claude/project-notes.md` in the repo root. Create the `.claude/` directory if it doesn't exist.

Add `.claude/project-notes.md` to `.gitignore` if the repo has one — project notes are a developer's local working memory, not shared documentation. If the team wants shared documentation, they should write it into `CLAUDE.md` instead.

Exception: if the team explicitly wants shared notes, save to `docs/project-notes.md` and commit it.

## When to Re-Run

Re-run this skill (or update the notes manually) when:

- A major refactor changes the layer structure or entry points
- The team has been away from the repo for 3+ months
- A framework upgrade changes where things live
- A new team member joins who hasn't explored the repo yet

Stale project notes are worse than no notes — they mislead. If notes are more than 6 months old and the repo is active, re-run.

## Related Skills

- `expeed-dev:authoring-claude-md` — run after this skill if CLAUDE.md is missing or thin; exploration findings directly populate it
- `expeed-dev:switching-projects` — uses this skill for deep walkthroughs when switching to a very different stack
- `expeed-dev:onboarding-new-hire` — hands off to this skill at the end of the first week
