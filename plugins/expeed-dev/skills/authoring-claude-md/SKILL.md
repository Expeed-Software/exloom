---
name: authoring-claude-md
description: Use when scaffolding or updating a repo's CLAUDE.md — auto-detects stack, infers existing conventions for brownfield repos, merges with Expeed baselines.
---

# Authoring CLAUDE.md

## Overview

A repo's CLAUDE.md is Claude Code's working constitution for that project. It tells Claude what patterns to follow, what to avoid, how the codebase is organized, and what team conventions apply. A missing or vague CLAUDE.md means Claude invents conventions on every session — inconsistently.

This skill operates in three modes:

- **Brownfield mode:** Repo already has code. Infer what's there; don't overwrite conventions.
- **Greenfield mode:** New repo. Apply Expeed baselines from a matching template.
- **Update mode:** CLAUDE.md already exists. Merge proposed changes without replacing it.

The rule for brownfield: existing code wins. Expeed defaults apply only where the codebase is silent.

## Brownfield Mode

Use this mode when the repo has existing code and no CLAUDE.md (or a thin one that needs expansion).

### Step 1: Detect the Stack

Scan for build/config files at the repo root and in common subdirectories:

| File | Stack |
|------|-------|
| `pom.xml` | Java / Maven |
| `build.gradle` or `build.gradle.kts` | Java / Gradle |
| `package.json` | Node.js / JavaScript / TypeScript |
| `pyproject.toml` or `setup.py` | Python |
| `Cargo.toml` | Rust |
| `go.mod` | Go |
| `composer.json` | PHP |

Read the content of each found file to determine:
- Primary language and version
- Framework (Spring Boot, Micronaut, Express, FastAPI, React, Angular, etc.)
- Test framework
- Build tooling

### Step 2: Scan File Structure

Map the top-level directory structure. Identify:
- Source roots (e.g., `src/main/java`, `src/`, `app/`)
- Test roots (e.g., `src/test/java`, `__tests__/`, `tests/`)
- Configuration directories (`config/`, `resources/`, `.env*`)
- Generated or vendor directories to ignore
- Any monorepo structure (multiple modules/packages)

### Step 3: Infer Naming Conventions from Sample Files

Sample 5-10 existing source files. Note:
- Class/file naming patterns (PascalCase, kebab-case, snake_case)
- Package/module structure
- Test file naming (e.g., `*Test.java`, `*.spec.ts`, `test_*.py`)
- Any custom patterns not matching the framework default

Do not invent conventions that aren't present. If the codebase is inconsistent, note the inconsistency rather than picking one.

### Step 4: Choose Matching Template

Select from `../../assets/claude-md-templates/`:

| Template | Use When |
|----------|----------|
| `default.md` | No specific framework detected |
| `spring.md` | Spring Boot (Java) |
| `micronaut.md` | Micronaut (Java/Kotlin) |
| `nodejs.md` | Node.js (Express, Koa, plain) |
| `strapi.md` | Strapi CMS (Node.js) |
| `fastapi.md` | FastAPI (Python) |
| `react.md` | React frontend |
| `angular.md` | Angular frontend |

If the repo is a full-stack monorepo (e.g., Spring Boot + React), use the backend template as the base and append a frontend section.

### Step 5: Draft CLAUDE.md

Fill the template with what was discovered in steps 1-3. Structure:

```markdown
# [Project Name]

## Stack
[Detected stack details]

## Project Structure
[Mapped directories with one-line descriptions]

## Conventions
[Inferred naming, structure, and coding conventions]

## Test Approach
[Test framework, test locations, how to run tests]

## Build and Run
[Commands to build, run locally, run tests]

## Expeed Baselines
[Expeed defaults that apply where the codebase is silent]

## Overrides
[Anything where Expeed defaults don't fit this project — explain why]
```

### Step 6: Annotate with Expeed Baselines

After capturing what exists, add the "Expeed Baselines" section. These apply only where the codebase doesn't already have a convention:

- Planning: use `expeed-dev:writing-plans` for non-trivial changes
- Review: run `expeed-dev:auditing-plan-fidelity` before `expeed-dev:reviewing-code`
- New code follows Expeed naming standards; existing code is not refactored to match
- Test coverage expectation for new code (default: 80% line coverage)
- Secrets in environment variables only, never committed

### Step 7: Present for Review

Do not write the file without showing it first. Present the draft and ask:

1. "Does this accurately reflect [project name]'s conventions?"
2. "Any Expeed baselines that don't fit this project and should go in the Overrides section?"

Apply feedback, then write the file.

## Greenfield Mode

Use this mode when the repo has no code yet (or only scaffolding).

1. Ask the user: "What's the stack for this project?" (One question, not a form.)
2. Pick the matching template from `../../assets/claude-md-templates/`.
3. Fill in project name and description.
4. Apply all Expeed baselines (no existing conventions to conflict).
5. Add an empty "Overrides" section with a comment: `# Add project-specific exceptions to Expeed baselines here`.
6. Commit: `docs: add CLAUDE.md for [project name]`.

Greenfield mode requires no user review before committing — the user asked to scaffold, and the template is the agreed output. If they want to adjust, Update mode applies.

## Update Mode

If a CLAUDE.md already exists, do not overwrite it. Instead:

1. Read the existing file fully.
2. Identify which sections the proposed change touches.
3. Produce an annotated diff showing what would change and why.
4. Present the diff to the user for review before applying.
5. Apply only approved changes, section by section.

Example update scenarios:
- "We switched from Maven to Gradle" → update Stack and Build and Run sections
- "We now require 90% coverage instead of 80%" → update Expeed Baselines
- "We added a frontend — add React conventions" → append new section

Never remove an "Overrides" entry without explicit user confirmation. Overrides exist for a reason.

## Templates Reference

Templates live at `../../assets/claude-md-templates/`. Available templates:

- `default.md` — stack-agnostic baseline
- `spring.md` — Spring Boot (Maven or Gradle, Java)
- `micronaut.md` — Micronaut (Gradle, Java or Kotlin)
- `nodejs.md` — Node.js (any framework)
- `strapi.md` — Strapi CMS
- `fastapi.md` — FastAPI (Python, Poetry or pip)
- `react.md` — React (CRA, Vite, or Next.js)
- `angular.md` — Angular CLI

If no template matches, start from `default.md` and add detected conventions manually. Do not invent a new template file — extend the default.

## Escape Hatches

Every generated CLAUDE.md includes an "Overrides" section. This section is where project teams record intentional departures from Expeed baselines:

```markdown
## Overrides

- **Coverage threshold:** 60% (legacy module with no test infrastructure — tracked in #123)
- **Naming convention:** snake_case for DB models (existing ORM convention, not refactoring)
```

Overrides are not failures. They are explicit, documented decisions. An undocumented override discovered during review is a finding. A documented override is a known tradeoff.

## Related Skills

- `expeed-dev:exploring-codebase` — use alongside this skill when joining an unfamiliar repo; the mental model from exploring informs what to put in CLAUDE.md
- `expeed-dev:capturing-learnings` — use to update CLAUDE.md with new findings after working in the repo
- `expeed-dev:switching-projects` — reads CLAUDE.md as its primary input; a well-authored CLAUDE.md directly improves the switching experience
