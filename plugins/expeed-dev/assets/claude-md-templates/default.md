# CLAUDE.md — Default (Stack-Agnostic)

> **Note:** You are using the default fallback template because no stack-specific template
> matched this project. Consider writing a stack-specific template and contributing it back
> to the team via the `capturing-learnings` skill.

## Project Overview

[TBD — fill in: what this service does, who uses it, and where it fits in the system.]

- **Service name:** [TBD]
- **Team owner:** [TBD]
- **Primary language/runtime:** [Detect on use]
- **Repo type:** service | library | frontend | monorepo | other

## Stack

Detect on use — inspect `package.json`, `pom.xml`, `build.gradle`, `pyproject.toml`,
`Cargo.toml`, `go.mod`, or equivalent to determine the actual stack, then fill in:

- **Language:** [Detect on use]
- **Framework:** [Detect on use]
- **Build tool:** [Detect on use]
- **Test framework:** [Detect on use]
- **Database/persistence:** [Detect on use]

## Conventions

- Follow existing patterns in the codebase first — brownfield wins.
- For new code, apply Expeed coding conventions (see `expeed-coding-conventions.md` in the
  expeed-dev plugin references).
- Naming: match the dominant style already present in the codebase.
- File layout: match the existing module/package structure.
- No new dependencies without checking whether an existing library covers the need.

## Testing

- [Detect on use — identify the existing test framework and document it here.]
- Minimum: unit tests for all business logic.
- Integration tests for external I/O (database, HTTP, message queues).
- Test file naming convention: [match project convention on use].

## Running Locally

- [Detect on use — document the actual dev run command here after inspecting the project.]
- Environment variables required: see `.env.example` if present.

## Common Commands

```bash
# Build
[Detect on use]

# Test
[Detect on use]

# Lint / format
[Detect on use]
```

## Expeed Baselines

This project follows Expeed baselines from the expeed-dev plugin:

- Error envelope: see `references/expeed-error-envelope.md`
- Logging: see `references/expeed-logging-conventions.md`
- Security: see `references/expeed-security-baseline.md`
- Review checklist: see `references/expeed-review-checklist.md`

## Overrides

_(Empty by default — use this section to explicitly override any Expeed baseline with a justification)_
