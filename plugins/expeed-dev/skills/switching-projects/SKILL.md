---
name: switching-projects
description: Use when a developer is moving from one Expeed client project to another — loads the new project's conventions, summarizes differences from the previous project.
---

# Switching Projects

## Overview

Expeed developers move between client projects regularly. Context switching is expensive — not because the skills don't transfer, but because every project has its own conventions, stack quirks, and gotchas. Applying the wrong project's conventions is a common source of avoidable review comments.

This skill is lighter than full onboarding. It assumes you already know how Expeed works. It focuses on the delta: what's different about this new project compared to the last one you were on?

The output is a delta report — a table that puts old and new side by side, with explicit "watch out for" notes for the gaps most likely to trip you up.

## Process

### Step 1: Load the New Project's CLAUDE.md

Navigate to the new project's repository and read `CLAUDE.md`.

If `CLAUDE.md` exists:
- Note the Stack section
- Note the Conventions section
- Note the Overrides section (these are the project-specific departures from Expeed defaults)
- Note the Test Approach section (coverage threshold, framework, how to run)
- Note the Build and Run commands

If `CLAUDE.md` does not exist:
- Stop and suggest: "This project doesn't have a CLAUDE.md. Run `expeed-dev:authoring-claude-md` before switching to it. Working without a CLAUDE.md means Claude will invent conventions — that's a risk on a shared codebase."
- If the developer wants to proceed anyway, continue to Step 2 using the README and build files as fallback sources. Note in the delta report that CLAUDE.md is missing.

### Step 2: Read the Project README

Read `README.md` for:
- Project purpose and scope (this context helps interpret conventions)
- Local setup instructions (diff these against what you're used to)
- Known issues or caveats the team has documented

If the README contradicts CLAUDE.md on any point, flag it in the delta report. Contradiction usually means one file is stale — ask the team which is current, then run `expeed-dev:capturing-learnings` to resolve it.

### Step 3: Ask the Developer: What Was Your Previous Project?

Ask: "What's the project you're switching from?" You need the previous project's name to produce a meaningful delta. If the developer can't name one (e.g., this is their first project), redirect to `expeed-dev:onboarding-new-hire` or `expeed-dev:exploring-codebase` instead.

If the previous project's CLAUDE.md is available (e.g., in another local checkout), read it. If not, ask the developer to describe the key characteristics of the previous project:
- Language and framework
- Build tool
- Test approach
- Any notable conventions or overrides

### Step 4: Produce the Delta Report

Compare the previous and new projects across these concern areas and produce a table.

Concerns to compare:

| Concern | Why It Matters |
|---------|---------------|
| Language | Syntax, typing, idioms differ |
| Framework | Routing, DI, lifecycle differ |
| Build tool | Commands, dependency management |
| Test framework | Test syntax, assertions, mocking |
| Coverage threshold | What's expected of you |
| Naming conventions | Class names, file names, variable style |
| Package/module structure | Where to put new code |
| Database / ORM | Query patterns, migration tools |
| Code review norms | PR size expectations, review SLA |
| Deployment | How code gets to production |
| Overrides / gotchas | Project-specific departures from Expeed defaults |

### Delta Report Format

```markdown
## Project Switch: [Previous Project] → [New Project]

| Concern | Previous Project | New Project | Watch Out For |
|---------|-----------------|-------------|---------------|
| Language | Java 17 | TypeScript 5 | No null safety by default in TS — use strict mode |
| Framework | Spring Boot 3 | Express 4 | No DI container — wiring is manual, see src/container.ts |
| Build | Gradle | npm | Lockfile is package-lock.json, not yarn.lock |
| Tests | JUnit 5 + Mockito | Jest + Testing Library | Mock syntax is different — see existing tests before writing new ones |
| Coverage threshold | 80% | 70% (legacy exemption) | CLAUDE.md Overrides section explains why |
| Naming | PascalCase classes, camelCase methods | Same | No change |
| Structure | src/main/java layered architecture | src/ flat with feature folders | Don't create new layers — put new code in the matching feature folder |
| Database | JPA / Hibernate | Prisma ORM | Migration workflow is different — read prisma/README.md first |
| Deployment | Jenkins pipeline | GitHub Actions | Triggers on merge to main, not on PR |
| Gotchas | — | Stripe webhooks must be tested via stripe-cli locally (see CLAUDE.md) | Don't try to mock Stripe — the team tried, it doesn't work |
```

Populate only the rows where there is an actual difference. Rows where nothing changes can be omitted or marked "Same."

### Step 5: Flag Top 3-5 Gotchas

After the table, write a short "Most Likely Trip-ups" list. These are the 3-5 things most likely to cause a review comment or a broken build for someone coming from the previous project:

```markdown
## Most Likely Trip-ups

1. **Test mocking syntax:** Jest mocks are very different from Mockito. Before writing a new mock, find an existing one in this codebase and copy the pattern.
2. **No Spring DI:** This project wires dependencies manually. Don't add @Autowired or Spring annotations — they won't work.
3. **Database migrations:** Prisma migrations must be run manually in local dev. There is no auto-run on startup (unlike Flyway on the previous project).
```

### Step 6: Offer Deeper Walkthrough

After presenting the delta report, ask:

"Do you want a deeper walkthrough of the new codebase, or is the delta enough to get started?"

If deeper walkthrough is needed → invoke `expeed-dev:exploring-codebase` on the new project's repo.

If the delta is sufficient → hand the developer the report and suggest claiming a starter ticket to apply the new conventions under low pressure before tackling complex changes.

## First Day on the New Project

After receiving the delta report, before writing any code:

1. **Clone the repo** if you haven't already. Run the build locally end-to-end: `[build command from CLAUDE.md]`. If the build fails, stop and fix it — do not write code in a broken environment.

2. **Run the tests.** A passing test suite is your baseline. If tests are already failing when you arrive, note which ones and why before touching anything. You want to be certain that any failures you introduce are yours.

3. **Find one existing implementation** similar to what you'll be working on. Read it. Don't write a new file in a style you inferred from the delta report — read actual code in this project first.

4. **Check open PRs.** Scan the currently open PRs to understand what the team is working on. This prevents collisions and gives you context on active conventions debates.

5. **Read the most recent closed PR.** This shows you the quality and style of review comments the team gives each other — a fast read on what's valued here.

### Handoff Checklist Before First Commit

Before making any commits to the new project:

- [ ] Local build passes
- [ ] All existing tests pass locally
- [ ] CLAUDE.md read and understood
- [ ] At least one existing implementation read as a pattern reference
- [ ] Test for new code written or test file located (to understand the expected test style)

## Common Context-Switching Mistakes

These are the most frequent sources of review comments when switching projects. Use the delta report to predict which apply to your switch.

**Importing from the wrong layer.** On your previous project the controller called the repository directly; on this one there's a mandatory service layer. Or the reverse. Read the architecture section of CLAUDE.md carefully.

**Wrong test isolation level.** Your previous project used full integration tests with a real database; this project uses unit tests with mocks. Writing the wrong kind of test wastes time and gets rejected in review.

**Dependency management style.** Adding a dependency via `npm install` vs updating `package.json` manually vs using a bill-of-materials pattern. Check how existing dependencies were added before adding a new one.

**Commit message format.** Some projects use Conventional Commits, some use Jira ticket prefixes, some use plain prose. Check recent commit history before your first commit: `git log --oneline -10`.

**Branch naming.** Some teams use `feature/ticket-123-description`, some use `username/topic`, some use the Jira ticket number directly. Check active branches: `git branch -r | head -20`.



Do not use this skill when:

- **The new project is a totally different stack** (e.g., switching from Java to Python for the first time) — the delta is too large to be useful. Run `expeed-dev:exploring-codebase` from scratch instead.
- **The developer has never worked in any Expeed project** — run `expeed-dev:onboarding-new-hire` first.
- **The project has no CLAUDE.md and no README** — the skill can't produce a meaningful delta. Run `expeed-dev:authoring-claude-md` first.

## Related Skills

- `expeed-dev:exploring-codebase` — deeper walkthrough when the delta isn't enough; also use when the new stack is unfamiliar
- `expeed-dev:authoring-claude-md` — use if the new project's CLAUDE.md is missing or thin
- `expeed-dev:capturing-learnings` — use when the delta report reveals a gotcha worth documenting for future developers
