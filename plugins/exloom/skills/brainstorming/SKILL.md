---
name: brainstorming
description: Use when the user asks for a new feature, even one whose requirement is written out, or when what to build is unclear or disputed. Not for bug fixes, refactors or review findings. Explores intent, requirements and design before implementation. Brownfield-aware.
---

# Brainstorming

Explore intent, requirements and design before any code exists, starting from "what already exists, and what is the minimum we need to add?" The output is a written spec for `exloom:planning-for-handoff`.

Depth scales with the work: a CRUD endpoint gets a half-page spec, a new subsystem two to four pages. No step is skipped. Too large for one spec: decompose, and brainstorm the first part.

## Change-note mode

When `/exloom` recorded `**Work type:** change to existing code`, skip the spec and write a change note in its place, in the same location: what the code does now, what it will do instead, and the acceptance criteria, numbered as a spec's are. One or two paragraphs. Record it in the checklist as `**Spec:**`. A single task records `**Plan:** none`; two or more still need a plan. The process below, including the lint, is for a new feature: do not run it on a change note.

## A spec you bring

When `**Spec:**` names a spec exloom did not write and `exloom_spec_criteria` cannot read it, convert it before planning. Leave the original file untouched.

1. Write it on `templates/spec-template.md` at `docs/exloom/specs/F-<nnn>-<slug>.md`, or where the repo keeps specs, with `<nnn>` one past the highest there. Add `Source: <original path>` under the title. A section the original lacks reads `Not in the source spec.`
2. Carry every requirement and acceptance criterion across with its meaning unchanged, numbered `R-1`, `R-2` and `AC-1`, `AC-2` within each. When the numbering changes, add a table from the original ids to the new refs. Never add or drop a behaviour; anything ambiguous becomes a question to the user.
3. Lint it, show the user the converted spec, and on their approval put its path in `**Spec:**` and commit it. Later changes, such as the spec reviewer's findings, go into this copy only when the user approves them.
4. Two specs that disagree mislead the next reader. Ask once: replace the original with the converted spec (recommended), or keep it with a first line `Superseded by <new path>.`

## Process

1. **Read first.** CLAUDE.md, the README, recent commits, similar features and the test patterns. Never ask what the code already answers.
2. **Find the problem under the solution.** "I need a caching layer" may be a slow query. Who has the problem, how do they solve it today, what happens if we do not build this?
3. **Find every gap, then ask before writing.** Go through each of: scope (in and out), what the user sees and does, data, errors, who may do what, other systems, limits. A gap is a point where two readings a careful developer could take give different acceptance criteria. Close one without asking only from the request's own words, or from the code for behaviour that stays as it is: an existing contract, error format, library rule or data shape, read in the code now, not recalled. New behaviour, scope, permissions and how it looks are the person's, however sure you are. Ask with AskUserQuestion, the gaps that change the most first, at most five: a narrow choice with options and your recommendation first, a why or a scope question open. Log each in the spec under `## Clarifications` as `Q<n>: <question> → <answer>`.
4. **Offer two or three approaches**, your recommendation first, each grounded in this codebase. No strawmen. If the user disagrees, they decide; note both views in the spec.
5. **Present the design in sections** and pause after each: overview, components (every endpoint, table and behaviour; which files change is the plan's), data flow, error handling, edge cases, non-goals. Get the overview approved first. A new screen or a significant layout change needs an approved static mock before the spec: [ui-mock.md](ui-mock.md).
6. **Write the spec.** Copy `templates/spec-template.md` to where the repo keeps specs, else `docs/exloom/specs/F-<nnn>-<slug>.md`, with `<nnn>` one past the highest there. Write for someone who was not in the session, citing code by path; which files change is the plan's job.
   - Each requirement (`R-<n> · <type>`) is one behaviour in an EARS shape, with at least one acceptance criterion (`AC-<n> · <level>`) as Given/When/Then. "Works correctly" is not a requirement. A criterion the code already meets, kept so the change cannot break it, is `AC-<n> · <level> · existing`: the proof counts it as kept, not proved.
   - Say what the system does, never how it is built: `SHALL persist the job so it survives a restart`, not `SHALL store the job in Postgres`.
   - Anything touching money, permissions or data loss needs an `unwanted` requirement: `IF <bad thing> THEN THE SYSTEM SHALL <response>`.
   - Each requirement ends with where it came from: `[request]`, `[code]`, `[Q<n>]`, or `[assumed]` when nobody settled it. Each `[assumed]` one is listed alone at the approval.
   - Refs such as `F-012/R-3/AC-2` are permanent once the spec is approved. Changing what one means creates a new one and marks the old `superseded`.
7. **Lint it** and fix the errors. Warnings are heuristics: judge them.

   ```bash
   XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/scripts/lint-spec.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};bash "$XL_FILE" docs/exloom/specs/F-012-slug.md
   ```

8. **Get the user's approval of the whole spec**, then invoke `exloom:planning-for-handoff`. Never go straight to implementation.

## Brownfield discipline

The codebase already has an opinion; find it before forming yours.

- **Search by concept, not only by name.** For notifications, also search "alert", "event", "publish". Prove nothing exists before proposing something new.
- **Match the surrounding code**: its base classes, error handling, logging and DI. Check for an existing library before adding a dependency.
- **Extend before building new.** If an existing feature does most of what is needed, extend it.
- **Justify any deviation in the spec.** The bar: the existing pattern cannot solve the problem. "Simpler" is not a justification.

See [failure-modes.md](failure-modes.md) and [worked-example.md](worked-example.md).
