---
name: exloom
description: Use when starting or continuing any work on a feature branch. Runs the next step, from checklist to push, until a person has to decide. `/exloom status` prints one line.
---

# /exloom

Load the library:

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
B="$(git rev-parse --abbrev-ref HEAD)"
```

If `exloom_hooks_are_crlf`, stop: tell the user to run `claude plugin update exloom@exloom`, never to change their git config.

**`/exloom status`:** run `exloom_status_line "$B"`, print it, and stop.

Otherwise run `exloom_next_step "$B"`, do what it says, and run it again. Stop at `push`, at a question only the user can answer, or when a step repeats unchanged. Then print `exloom_status_line "$B"`.

| Step | Do |
|---|---|
| `branch` | Run `exloom:isolating-execution`. |
| `init` | Unless `exloom_gate_active` is already true, ask once: "Use exloom on this branch?" On no, write nothing and stop. If `exloom_receipt_mirror "$B"` is a folder, ask exactly `Start over on branch <branch>?` (`Yes`, `No`). Then follow `/review-init`. With AskUserQuestion ask exactly `Quick fix for branch <branch>?` (`Yes`, `No`; yes means `**Lane:** sprint`, never at tier 3), then `Work type for branch <branch>?` (`New feature`, `Bug fix`, `Change to existing code`); record them as `**Lane:**` and `**Work type:**`. Only the person's answers count; unanswered means standard lane, new feature. A bug fix runs `exloom:fixing-bugs`. A change to existing code gets a change note in `**Spec:**` (`exloom:brainstorming`'s change-note mode); one task records `**Plan:** none`. With neither `.claude/exloom-test-command` nor `.claude/exloom-proof.disabled` committed, pin a command as `/exloom-setup` step 2 does, without test-select or its question; `commit` commits it. |
| `commit` | Commit the new checklist with any test command `init` pinned. Later review files stay uncommitted until `push`. |
| `commit-work` | Commit changes outside `.claude/reviews/` first; suggest `.gitignore` for folders `exloom_scratch_skipped` lists. |
| `spec` | Run `exloom:brainstorming`; put its path in `**Spec:**`. On Standard and Certified, dispatch `exloom:spec-reviewer` once with that path: append its findings under `## Spec review`. Never dispatch it again; its gaps go to the person at `spec-approval`. |
| `spec-review` | An unread spec. For a new feature: if `exloom_spec_criteria <spec>` prints nothing, convert it as `exloom:brainstorming` says; run `${CLAUDE_PLUGIN_ROOT}/scripts/lint-spec.sh <spec>`; then the `spec` step's spec-reviewer dispatch, lint errors included. |
| `spec-approval` | List open spec-review gaps as numbered questions with your recommended answers, and apply the person's answers. Show a synopsis: one line per requirement and criterion. Then ask with AskUserQuestion exactly `Approve spec <path>?` (they read that file itself), options `Approve` and `Change it`. Only their Approve counts; never edit the spec after. On a change, edit and ask again. If `exloom_test_command_unconfirmed ".claude/reviews/$B.md" HEAD 1 disk`, ask in the same call ``Pin test command `<its line>` for branch <branch>?`` (`Yes`, `No`). Ask only what is open. Headless, stop, unless managed settings set `EXLOOM_HEADLESS_APPROVE=1`; never set it. |
| `plan` | Run `exloom:planning-for-handoff`; put its path in `**Plan:**`. |
| `build` | With a plan, run `exloom:executing-handoff-plans`, one reviewed task at a time. Without one, make the change and commit. A screen change includes an end-to-end test when a runner exists. After each task run `${CLAUDE_PLUGIN_ROOT}/scripts/fast-check.sh`; report warnings and carry on. |
| `report` | Run `exloom_render_report "$B"`. |
| `review` | Dispatch the reviewers `/review-complete` names: the whole-branch review once, verify mode after a fix. |
| `fix` | Dispatch `exloom:fixer` with the findings verbatim (prompt in `/review-complete`), then the reviewer in verify mode. |
| `rulings` | Per finding left NOT ADDRESSED, one AskUserQuestion with the reviewer's reason: "Fix again" (go to `fix`), "Not a real problem, ignore (PARKED)" (`PARKED: <why>`), "Fix later, with a ticket (DEFERRED)" (`DEFERRED <ticket>: <why>`). For a proof ruling, ask whether the change is a refactor; record `- Proof: refactor — <their reason>`. Write it under the section the message names (`## Rulings` by default); never one they did not give. |
| `proof` | Run the block below. NOT PROVED needs a test that fails without the change. NO_TEST_CHANGED goes to `rulings`. |
| `smoke` | Follow `/smoke-test`. If the user cannot run it, ask once: "Proceed without a smoke result?" On yes, write `- Smoke test waived: <their reason> — <git user.name> at <short sha>` under `## Escape hatches used` and carry on. Never ask under Certified or in strict mode. |
| `push` | When committed `.claude/exloom-ci` says `none`, run `${CLAUDE_PLUGIN_ROOT}/scripts/record-full-suite.sh` once. Run `exloom_render_report "$B"` and commit `.claude/reviews/` once (`/review-complete` step 6); on failure, stop and show why. Then print `exloom_branch_summary "$B"`; the branch is ready. Never push unasked. |
| `blocked` | Show the verbose line below and ask. |

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/scripts/prove-change-is-tested.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};bash "$XL_FILE"
```

The full reason behind any step: `EXLOOM_VERBOSE=1 exloom_validate_checklist ".claude/reviews/$B.md" "$(exloom_review_tip)" 0 check`.

This session coordinates: it neither fixes findings nor invents steps.
