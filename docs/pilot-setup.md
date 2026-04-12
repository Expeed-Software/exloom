# Pilot Setup — expeed-dev Plugin

Instructions for pilot team members to install and verify the expeed-dev plugin.

## Prerequisites

- Claude Code CLI installed and authenticated
- Access to the plugin marketplace or local plugin path

## Installation

```bash
# Add the marketplace (or local path) — URL provided by Expeed
claude plugin marketplace add <marketplace-url-or-local-path>

# Install the plugin
claude plugin install expeed-dev
```

## Verification

After installation, start a fresh Claude Code session and verify:

1. **Skill discovery:** Claude should list all 16 expeed-dev skills in its available skills. Check that no skill is missing.

2. **Invoke a skill:** Try a brainstorming prompt:
   ```
   > Let's design a health check endpoint for our Spring service.
   ```
   Verify that `expeed-dev:brainstorming` activates and walks through the structured dialogue.

3. **Structural validation:** From the plugin workspace root, run:
   ```bash
   bash scripts/validate-plugin.sh
   ```
   Expected output: `PASSED` with no `FAIL` lines.

## Expected Skills (16 total)

### Core Discipline (8)
- using-expeed-dev, brainstorming, writing-plans, executing-plans
- systematic-debugging, verification-before-completion, requesting-review, reviewing-code

### Handoff (2)
- reviewing-plans, auditing-plan-fidelity

### Supporting (5)
- authoring-claude-md, exploring-codebase, onboarding-new-hire, capturing-learnings, switching-projects

### UI (1)
- designing-ui (stub)

## Reporting Issues

If any skill fails to invoke, produces an error, or behaves unexpectedly during pilot, file an issue in the plugin repository with:
- The skill name
- The prompt that triggered it
- The error or unexpected behavior
- Your Claude Code version
