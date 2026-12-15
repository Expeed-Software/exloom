# Change note: a spec brought in is read like one written here

**Now.** The spec lint and `exloom:spec-reviewer` run only inside the `spec` step, when `exloom:brainstorming` writes the spec. A spec the user brings and names in `**Spec:**` skips that step, so nobody checks it before planning.

**After.** On the Standard and Certified lanes, for any work type but a bug fix, `exloom_next_step` returns `spec-review` when `**Spec:**` names an existing file, the checklist has no line exactly `## Spec review`, and the branch has no code yet beyond the checklist, spec and plan. A branch already under way is never sent back. A missing `**Work type:**` counts as a feature, as it does for `spec`. The `/exloom` skill's `spec-review` row runs the spec lint for a new feature, then the spec-reviewer dispatch the `spec` step already makes, and records both under `## Spec review`, writing the heading even when the lint is clean, not run, or the dispatch failed, so the step ends. A change note gets no lint because it has no EARS requirements. The `spec` step already writes that heading, so a spec written here is not reviewed twice. It never blocks. Sprint lane and bug fixes are unchanged.

**Acceptance criteria**
- AC-1: With a committed spec and no `## Spec review`, the next step is `spec-review`.
- AC-2: Once `## Spec review` is present, the next step is what it was before (`plan` for a feature without a plan).
- AC-3: A bug fix and the Sprint lane never get `spec-review`.
- AC-4: A branch with code and no `## Spec review` does not get `spec-review`.
- AC-5: A heading that only starts the same (`## Spec reviewer notes`) does not end the step.
