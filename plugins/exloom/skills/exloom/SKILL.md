---
name: exloom
description: Use when starting or continuing any work on a feature branch. Runs the next step, from checklist to push, until a person has to decide. `/exloom status` prints one line.
---

# /exloom

A branch may be pushed when three things are recorded: a person approved the spec, the final code was reviewed, the tests pass. Each is a recorded event, never text you write.

Load the library:

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
B="$(git rev-parse --abbrev-ref HEAD)"; CL=".claude/reviews/$B.md"
```

If `exloom_hooks_are_crlf`, stop: tell the user to run `claude plugin update exloom@exloom`, never to change their git config.

**`/exloom status`:** run `exloom_status_line "$B"`, print it, and stop.

Otherwise run `exloom_next_step "$B"`, do what it says, and run it again. Stop at `push`, at a question only the user can answer, or when a step repeats unchanged. Then print `exloom_status_line "$B"`.

Every question below is asked with AskUserQuestion, worded exactly as written, with your recommended option first and marked `(Recommended)`. Only the person's click counts; never answer one yourself.

| Step | Do |
|---|---|
| `branch` | Run `exloom:isolating-execution`. |
| `init` | Unless `exloom_gate_active`, ask once "Use exloom on this branch?"; on no, write nothing and stop. Follow `/review-init`, which commits the checklist. Then ask in one call: `Quick fix for branch <branch>?` (`Yes`, `No`), `Work type for branch <branch>?` (`New feature`, `Bug fix`, `Change to existing code`), `Review each task on branch <branch>?` (`Yes`, `No`; recommend `No`). Unanswered means a new feature with one whole-branch review. A quick fix or bug fix needs no spec; a bug fix runs `exloom:fixing-bugs`. A change to existing code gets a change note in `**Spec:**` (`exloom:brainstorming`'s change-note mode); one task records `**Plan:** none`. With neither `.claude/exloom-test-command` nor `.claude/exloom-proof.disabled` committed, pin a command as `/exloom-setup` step 2 does, without test-select or its question. |
| `commit` | Commit the checklist with any test command `init` pinned. |
| `commit-work` | Commit changes outside `.claude/reviews/`; suggest `.gitignore` for folders `exloom_scratch_skipped` lists. |
| `spec` | Run `exloom:brainstorming`; put its path in `**Spec:**`. |
| `spec-review` | For a new feature: if `exloom_spec_criteria <spec>` prints nothing, convert the spec as `exloom:brainstorming` says; run `${CLAUDE_PLUGIN_ROOT}/scripts/lint-spec.sh <spec>`. Dispatch `exloom:spec-reviewer` once with the path and append its findings, lint errors included, under `## Spec review`. Never dispatch it again. |
| `spec-approval` | List open spec-review gaps as numbered questions with your recommended answers and apply the person's answers. Show a synopsis: one line per requirement and criterion. Ask `Approve spec <path>?` (`Approve`, `Change it`); on a change, edit and ask again; never edit the spec after an Approve. If `exloom_test_command_unconfirmed "$CL" HEAD 1 disk`, ask in the same call ``Pin test command `<its line>` for branch <branch>?`` (`Yes`, `No`). Headless, stop, unless managed settings set `EXLOOM_HEADLESS_APPROVE=1`; never set it. |
| `plan` | Run `exloom:planning-for-handoff`; put its path in `**Plan:**`. |
| `build` | With a plan, run `exloom:executing-handoff-plans`. Without one, make the change and commit. A screen change includes an end-to-end test when a runner exists. After each task run `${CLAUDE_PLUGIN_ROOT}/scripts/fast-check.sh`; report warnings and carry on. |
| `tests` | Run `bash ${CLAUDE_PLUGIN_ROOT}/scripts/record-tests.sh`. If it fails, fix the cause, commit, run it again. Then, once per branch, where the repository opted in: the proof block below if `exloom_proof_on` (a report), `/smoke-test` if `exloom_smoke_on`. Neither commits code. |
| `review` | Dispatch the reviewers `/review-complete` names: the whole-branch review once, verify mode after a fix. |
| `fix` | Dispatch `exloom:fixer` with the open findings verbatim (prompt in `/review-complete`), commit, run `record-tests.sh`, then the reviewer in verify mode. |
| `accept` | The fix rounds are used. For each line of `exloom_open_findings "$CL" "$(exloom_review_tip)"` show the reviewer's reason and ask `Finding <cite> on branch <branch>?` (`Fix again`, `Accept: not a real problem`, `Accept: fix later, with a ticket`), up to four findings a call. On a ticket answer, add the ticket id to the ledger. |
| `proof` | Run the proof block below. |
| `accept-unproved` | A risky change with no test proved to catch it. Say what the proof printed, then ask `Ship branch <branch> with no test proved to catch the change?` (`Yes`, `No`). On no, add a test that fails without the change and go back to `tests`. |
| `push` | Run `exloom_render_report "$B"` and commit `.claude/reviews/` once (`/review-complete` step 5). Print `exloom_branch_summary "$B"`. Never push unasked. A pull request body ends with `exloom_pr_note "$B"`. |
| `blocked` | Show the reason below and ask. |

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/scripts/prove-change-is-tested.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};bash "$XL_FILE"
```

The reason behind any step: `exloom_guarantees "$CL" "$(exloom_review_tip)"` prints each as met, accepted or not met, with why.

This session coordinates: it never fixes findings, invents steps or writes the person's decision.
