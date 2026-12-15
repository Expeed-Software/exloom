# Change note: a spec brought in is read like one written here

**Now.** The spec lint and `exloom:spec-reviewer` run only inside the `spec` step, when `exloom:brainstorming` writes the spec. A spec the user brings and names in `**Spec:**` skips that step, so nobody checks it before planning.

**After.** On the Standard and Certified lanes, for any work type but a bug fix, `exloom_next_step` returns `spec-review` when `**Spec:**` names an existing file and the checklist has no `## Spec review` heading. The `/exloom` skill's `spec-review` row runs the spec lint for a new feature, then the spec-reviewer dispatch the `spec` step already makes, and records both under `## Spec review`. It never blocks; the heading's presence ends the step. Sprint lane and bug fixes are unchanged.

**Acceptance criteria**
- AC-1: With a committed spec and no `## Spec review`, the next step is `spec-review`.
- AC-2: Once `## Spec review` is present, the next step is what it was before (`plan` for a feature without a plan).
- AC-3: A bug fix and the Sprint lane never get `spec-review`.
