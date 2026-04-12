---
name: capturing-learnings
description: Use whenever a team learns something new — a gotcha, a convention, an incident, a pattern — and route it to the right durable location automatically.
---

# Capturing Learnings

## Overview

Knowledge that lives only in people's heads leaves when people leave. Knowledge captured in the right place becomes part of how the whole team works — surfaced automatically by Claude Code in future sessions, applied consistently across 200+ developers.

This skill is the feedback loop that keeps expeed-dev alive and relevant. Every real-world learning — a gotcha in a specific framework, an incident that revealed a missing convention, a pattern that turned out to work well — gets routed to the right durable location automatically.

The skill's job is not to write documentation. It is to ask: "Where does this belong so that it helps the right people at the right time?"

## When to Use

Run this skill when you encounter:

- **A gotcha:** "I wasted 3 hours because I didn't know X" — this should never happen to the next developer.
- **A new convention:** The team agreed on a pattern that isn't written down anywhere yet.
- **An incident post-mortem:** Root cause identified — the fix is code, but the learning is knowledge.
- **A retro output:** "We should always do X" or "never do Y" emerged from a retrospective.
- **A workflow improvement:** A step was missing from a skill or reference that would have saved time.
- **A false positive in a reference:** Something in the reference files turned out to be wrong for this project.

The trigger phrase: "I wish someone had told me that."

## Decision Tree

Given a learning, route it to one of four destinations. Work through the questions in order.

### Question 1: Is this specific to one repo?

If the learning only applies to a single codebase and would confuse or mislead developers on other projects:

**Route to: Repo's CLAUDE.md**

Edit the repo's `CLAUDE.md` directly. Add it to the most specific applicable section. If no section fits, add a "Gotchas" section at the bottom.

```markdown
## Gotchas

- **[Topic]:** [Concise description of the gotcha and how to avoid it]
```

Commit the change: `docs: add [topic] gotcha to CLAUDE.md`.

No PR required for CLAUDE.md updates to a repo you own. If it's a shared or client repo, PR it with a one-line description.

---

### Question 2: Would every Expeed project benefit from this?

If the learning applies across multiple projects — regardless of stack or client:

**Route to: expeed-dev plugin references**

Propose a PR to the expeed-dev plugin repository modifying the appropriate file in `plugins/expeed-dev/skills/references/`:

- **Workflow or process learning** → `expeed-coding-standards.md` or the most relevant reference
- **New tool or access process** → `expeed-tools-access.md`
- **Org-level process change** → `expeed-org-intro.md`
- **Stack-specific baseline** → the matching template in `assets/claude-md-templates/`

Generate the PR using:
```bash
gh pr create \
  --title "learning: [concise title]" \
  --body "$(cat <<'EOF'
## What was learned
[1-2 sentences describing the learning]

## Where it was discovered
[Project name, date, context]

## Proposed change
[What you're adding or changing in the reference file]

## Impact
[Which teams / projects / developers this will help]
EOF
)"
```

---

### Question 3: Is this a recurring workflow that needs its own skill?

If the learning describes a multi-step process that Claude should be able to run on demand — and that process doesn't exist yet:

**Route to: New skill proposal**

A new skill is warranted when:
- The workflow has 4+ distinct steps
- It will be run multiple times per week across the team
- It can be described as "Use when [trigger]..."

Propose a PR creating `plugins/expeed-dev/skills/<new-skill-name>/SKILL.md`. The PR body should include:
- The trigger description (what situation invokes this skill)
- A sketch of the steps
- Which existing skill (if any) this extends or replaces

Tag the plugin maintainer for review. New skills require approval before merging.

---

### Question 4: Is this personal only?

If the learning is about your own workflow, preferences, or setup — and would not apply to other Expeed developers:

**Route to: Auto-memory**

Suggest an auto-memory entry for the developer to add via Claude Code:
```
/memory add: [concise instruction for Claude about this learning]
```

Example:
```
/memory add: In this developer's environment, always use tcp://localhost:2375 for Docker connections.
```

Auto-memory entries are personal and do not affect other developers' sessions.

---

### If none of the above fit:

The learning may not be ready to capture. Ask: "Is this a one-time edge case, or a pattern?" If one-time, note it in a PR description or commit message. Do not capture ephemeral facts as durable knowledge.

## PR Generation

When routing to a PR (destination 2 or 3 above), use the template provided in the decision tree. Key principles:

- **Title format:** `learning: [topic]` for reference updates, `feat: new skill [skill-name]` for new skills
- **Body must include:** what was learned, where it was discovered, what the proposed change is, who it helps
- **Single learning per PR** — don't batch multiple unrelated learnings into one PR

Use `gh pr create` — do not draft PRs manually in the web UI. The command-line version is faster and easier to review.

## Review Expectations

PRs to the expeed-dev plugin follow normal code review:

- At least one other developer must review and approve
- No auto-merge
- The plugin maintainer (or their delegate) has final say on new skills
- Reference file updates are lighter-weight; one approval from any team member is sufficient

Expected turnaround: 1-2 business days for reference updates, 3-5 business days for new skills.

## Anti-Patterns

Do not capture these as learnings — they create noise:

- **Generic best practices** already covered by well-known resources: "Use meaningful variable names", "Don't commit secrets". These belong in external references, not Expeed-specific files.
- **Ephemeral state:** "The staging environment was down on March 3rd." This is an incident, not a learning, unless the root cause reveals a missing convention.
- **Things already in CLAUDE.md** for the current repo. Duplicate captures create drift. Check before adding.
- **Speculation:** "I think maybe we should use X instead of Y." This is a proposal, not a learning. Take it to a team discussion first.
- **Too-specific procedure:** "How to reset my laptop." This belongs in an IT knowledge base, not a developer workflow skill.

## Related Skills

- `expeed-dev:authoring-claude-md` — the primary destination for repo-specific learnings
- `expeed-dev:onboarding-new-hire` — references this skill for capturing gaps during onboarding
- `expeed-dev:systematic-debugging` — debugging sessions often produce learnings worth capturing
