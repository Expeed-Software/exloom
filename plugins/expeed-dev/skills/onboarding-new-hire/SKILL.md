---
name: onboarding-new-hire
description: Use when a developer just joined Expeed and needs a first-week guide — walks through tool access, org introduction, and first project readiness.
---

# Onboarding New Hire

## Overview

This skill runs once per hire, during their first week at Expeed Software. It covers company-level orientation: org structure, tools, first project context, and the moment-to-moment workflow a developer needs to be productive.

This is not a technical deep-dive into a specific codebase — that comes later, via `expeed-dev:exploring-codebase`. This skill gets a developer to the point where they can run that skill.

Effectiveness of this skill improves as the reference files (`../references/expeed-org-intro.md` and `../references/expeed-tools-access.md`) are populated with real Expeed content. Where those files are skeletons, the skill captures gaps via `expeed-dev:capturing-learnings`.

## Day 1 Checklist

Work through these in order. Each item has a clear "done" state.

### Administrative

- [ ] Offer letter signed and returned to HR
- [ ] HR paperwork completed (tax forms, direct deposit, emergency contact)
- [ ] Laptop received and powered on
- [ ] SSO credentials received (email from IT — check spam if not in inbox)
- [ ] SSO login tested: confirm access to Expeed's identity provider

If SSO credentials have not arrived by EOD Day 1, escalate to IT directly (contact in `../references/expeed-tools-access.md`).

### Development Environment

- [ ] Install Claude Code:
  ```bash
  npm install -g @anthropic-ai/claude-code
  ```
  Requires Node.js 18+. If not installed, visit https://nodejs.org.

- [ ] Log in to Claude Code:
  ```bash
  claude login
  ```
  Use your Expeed Google or SSO credentials when prompted.

- [ ] Install the expeed-dev plugin:
  ```bash
  claude plugin install <expeed-marketplace-url>/expeed-dev
  ```
  Note: Replace `<expeed-marketplace-url>` with the URL provided by your team lead. This URL is not in this file — it is set by Expeed's infrastructure team.

- [ ] Verify plugin installation:
  ```bash
  claude plugin list
  ```
  Confirm `expeed-dev` appears in the output.

- [ ] Run the first skill to confirm everything works:
  ```bash
  claude /expeed-dev:using-expeed-dev
  ```

## Tool Access

Each tool Expeed uses requires a separate access request or invitation. Work through the tool list in `../references/expeed-tools-access.md`.

For each tool in the reference:
1. Check whether you already have access (SSO may have provisioned some automatically).
2. If not, follow the request process listed in the reference.
3. Note the expected wait time — some tools require manager approval.

**If `../references/expeed-tools-access.md` is a skeleton (not yet populated):**

Ask your team lead or buddy: "What tools do I need access to?" For each tool they name:
1. Ask: "How do I request access? Who approves it? How long does it take?"
2. Capture that information via `expeed-dev:capturing-learnings` so future hires don't have to ask.

Do not block Day 1 progress on tools that have multi-day approval cycles. Note them as pending and continue.

### Minimum Day 1 Tool Access

These must be working by end of Day 1 to be functional:

| Tool | Why It's Required |
|------|-------------------|
| Email (Google Workspace or equivalent) | Communication and invitations |
| Slack (or team chat) | Day-to-day coordination |
| Code repository access (GitHub / GitLab / Bitbucket) | Clone repos, submit PRs |
| CI/CD access (read-only minimum) | View build status |
| Issue tracker (Jira / Linear / GitHub Issues) | Find and claim tickets |

## Org Introduction

Read `../references/expeed-org-intro.md` to understand:

- Expeed's company structure and the teams you'll interact with
- How client projects are organized and staffed
- The development lifecycle from intake to delivery
- Key people to know and how to reach them
- Communication norms (when to use Slack vs email vs a meeting)

After reading, answer these questions for yourself (no need to write them down unless they help):

1. Who is my direct manager?
2. Which team(s) will I work with most?
3. Who do I go to if I'm blocked?
4. What does "done" look like for work in my role?

**If `../references/expeed-org-intro.md` is a skeleton:**

Ask your buddy or team lead these same four questions. Capture the answers via `expeed-dev:capturing-learnings` for the next hire.

## First Week Goals

These are qualitative goals, not a rigid schedule. Use them as a guide.

### Pair with a Buddy

Every new hire is assigned an onboarding buddy — a developer who has been at Expeed for at least 3 months and is not their direct manager. If you haven't been assigned one, ask your manager.

Pair with your buddy for at least 2 hours in the first week. Goal: get them to narrate how they work. Watch how they use Claude Code, how they run plans through the expeed-dev workflow, what their daily routine looks like.

Ask them to show you one real ticket from start to finish.

### Shadow One Client Team

Attend at least one meeting with a client team. Listen. Don't speak unless introduced. The goal is to hear how Expeed communicates with clients — tone, level of detail, what gets escalated vs handled internally.

### Complete a Starter Ticket

Your team lead will assign a starter ticket: a small, well-scoped change in a production repo. This is not busywork — it is designed to take you through the full Expeed workflow end-to-end:

1. `expeed-dev:writing-plans`
2. `expeed-dev:reviewing-plans` (your buddy reviews your plan)
3. `expeed-dev:executing-plans`
4. `expeed-dev:auditing-plan-fidelity`
5. `expeed-dev:reviewing-code` (your buddy reviews your code)

The content of the ticket matters less than completing the workflow. This is how you internalize how Expeed works before you're working on something higher-stakes.

### Meet Key People

By end of Week 1, have a brief intro (5-10 minutes, async is fine) with:
- Your direct manager
- Your onboarding buddy
- At least one other developer on your team
- The team lead for the first client project you'll join

## Transition: End of Week 1

At the end of Week 1, the onboarding phase is complete. Transition to project work:

1. Get the name and repo location of your first assigned client project from your team lead.
2. Run `expeed-dev:exploring-codebase` on that repo to build your mental model before writing a single line of code.
3. Check whether the repo has a CLAUDE.md. If not, run `expeed-dev:authoring-claude-md` after exploring.
4. Claim your first real ticket and run the full Expeed workflow.

## Related Skills

- `expeed-dev:exploring-codebase` — first-project onboarding; run at the start of Week 2
- `expeed-dev:capturing-learnings` — use throughout onboarding to capture gaps in the reference files
- `expeed-dev:using-expeed-dev` — overview of all available skills; read this first if you haven't already
