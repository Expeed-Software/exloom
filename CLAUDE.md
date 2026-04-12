# expeed-claude-plugins workspace

## What this is

Workspace for building the `expeed-dev` Claude Code plugin — Expeed Software's team-oriented development workflow plugin for 200+ developers.

## Key documents

- **Design spec:** `docs/specs/2026-04-12-expeed-dev-design.md` — the WHAT (approved)
- **Implementation plan:** `docs/plans/2026-04-12-expeed-dev-v1-plan.md` — the HOW (approved)
- **Plugin location:** `plugins/expeed-dev/` — the code

## Rules for this project

### Plugin development
- Use `claude plugin install`, NEVER `claude plugin add`. The existing apptor-claude-plugins README is wrong on this.
- Hosting, git repo choice, and infrastructure are out of scope — the plugin is a standard directory that works with any Claude Code marketplace.
- Don't ask where the repo will be hosted or which git platform to use. That's the user's decision.

### Skill authoring
- Every SKILL.md needs YAML frontmatter with `name` and `description`.
- The `description` is a trigger description — describes WHEN to invoke, not what the skill is.
- Folder name must match frontmatter `name`.
- Reference files via relative paths from the skill's location (e.g., `../references/expeed-plan-template.md`).

### Content standards
- The thesis: "superpowers is for individuals; expeed-dev is for teams and organizations."
- Every skill justifies itself by: "How does this help a team do together what an individual couldn't?"
- Role-agnostic: no skill is named for a role (no "junior-execute", "senior-plan").
- Brownfield is the default: existing code wins, Expeed defaults apply to new code only.
- 8 of 11 references ship populated (industry baselines); 3 are skeletons (need Expeed input).
- 14 of 16 skills ship fully authored; 1 (onboarding-new-hire) depends on skeleton refs; 1 (designing-ui) is a stub.

### Working with the user
- Make technical defaults yourself for plugin structure/layout decisions.
- Only ask about Expeed-specific domain knowledge (workflows, conventions, team details).
- Don't present 3-4 option comparison tables. Give the default answer. Offer alternatives only if the user pushes back.
- Don't commit without explicit user permission.

## Tech stack

Markdown + YAML frontmatter for all plugin content. JSON for plugin.json. Bash for validation script. No runtime code.
