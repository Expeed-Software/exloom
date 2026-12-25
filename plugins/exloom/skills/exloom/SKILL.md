---
name: exloom
description: Use when starting or continuing any work on a feature branch. Asks the person what only a person can decide, then runs the rest until the branch is ready to push. `/exloom status` prints one line.
---

# /exloom

A branch may be pushed when three things are recorded: a person approved the spec, the final code was reviewed, the tests pass.

Load the library:

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
B="$(git rev-parse --abbrev-ref HEAD)"; CL=".claude/reviews/$B.md"; exloom_no_person && echo "exloom: nobody to ask; see Nobody to ask"
```

If `exloom_hooks_are_crlf`, stop: tell the user to run `claude plugin update exloom@exloom`, never to change their git config.

**`/exloom status`:** run `exloom_status_line "$B"; exloom_jobs; exloom_config show`; print them as tables, naming each `ignored` key, and stop.

Otherwise, if `exloom_workflows_off` prints anything or you have no Workflow tool, print `exloom_workflows_help` and stop. Run `exloom_next_step "$B"` and act on it, then run it again. Stop at `push`, at a question only the person can answer, or when a step repeats unchanged. Then print `exloom_status_line "$B"`.

## Steps that belong to this conversation

**Nobody to ask.** When `exloom_no_person`, never call AskUserQuestion. A run started with nobody to ask is headless, chosen by whoever started it. At `init` follow `/review-init`, then answer each start question yourself with `exloom_headless_choose "$B" <work-type|quick-fix|prove|smoke> "<answer>"`, choosing from the request as the table recommends and `smoke` `Waive it` unless a screen changes; at `spec` and `spec-review` take each gap's recommended answer and mark it `[assumed]`; skip `spec-approval`, the test command and open findings: the run stands in for each, on the record. At `accept-unproved` stop: only a person can accept it. After starting a job do not end your turn, or the job is killed: run `exloom_job_wait "<F>"` (Bash timeout 600000) again while it prints `running`, then act on the run's result or the step printed; `stuck: …` is the run's reason, `idle` means the run died. End with one line, `exloom: ready, <branch>` or `exloom: needs a decision, <step>, <branch>`, the open findings under it.

Every question to the person is asked with AskUserQuestion, never as plain text, worded exactly as below, your recommended option first and marked `(Recommended)`. Only the person's click counts; never answer one yourself.

| Step | Do |
|---|---|
| `setup` | Run `exloom_config convert --commit`; say what it moved. |
| `branch` | Run `exloom:isolating-execution`. |
| `init` | Unless `exloom_gate_active` or `exloom_set_up`, ask once "Use exloom on this branch?"; on no, write nothing and stop. Follow `/review-init`, which commits the checklist. Then ask in one call, with these options and descriptions: `What kind of work is branch <branch>?`: `New feature` (spec, your approval, plan, build, review, tests), `Bug fix` (no spec; starts from a failing test), `Change to existing code` (a short note of what changes, then build, review, tests). `Is this a quick fix, on branch <branch>?`: `Yes` (no spec or plan, still tested and reviewed; recommend unless it is a feature of several parts), `No` (the full path). `Review after each task, or once at the end, on branch <branch>?`: `Once at the end` (recommend; faster), `After each task` (slower; problems are caught task by task). `Run the app once before review, on branch <branch>?`: `Skip it` (only the automated tests run; recommend unless a screen changes), `Run it` (started and tried as a user would). `Build in its own folder, for branch <branch>?`: `Its own folder` (recommend; another feature can start here meanwhile), `This folder` (one job at a time). For a bug fix or a quick fix also `Prove a test catches the change, on branch <branch>?`: `Skip it` (a risky change is proved anyway), `Prove it` (slower; recommend for sign-in, permissions, secrets, money or data loss). A bug fix runs `exloom:fixing-bugs`. A change to existing code gets a change note in `**Spec:**` (`exloom:brainstorming`'s change-note mode); one task records `**Plan:** none`. With no `test_command` in the committed `.exloom.yml`, pin one as `/exloom-setup` step 1 does. |
| `commit` | Commit the checklist with any test command `init` pinned. The run commits `.verdicts/`. |
| `commit-work` | Commit the changed files outside `.claude/reviews` that are work, by name. Files a tool generated are neither committed nor ignored by you: with only those left, start the job. |
| `leftover` | Per path `exloom_leftover "$B"` prints, ask `Leave <path> out of git, on branch <branch>?`: `Leave it out` (generated; not part of the branch), `No` (I will commit or delete it). |
| `spec` | Run `exloom:brainstorming`; put its path in `**Spec:**`. |
| `spec-review` | If `exloom_spec_criteria <spec>` prints nothing, convert the spec as `exloom:brainstorming` says; run `${CLAUDE_PLUGIN_ROOT}/scripts/lint-spec.sh <spec>`. Dispatch `exloom:spec-reviewer` once with the path and append its findings, lint errors included, under `## Spec review`. Never dispatch it again. Ask each gap as its own question, up to four a call, its options the possible answers with your recommendation first; apply what the person clicked. |
| `design` | Add a `## Design` section to the spec, from the code, not questions: the files and components to add or change, what is reused, the data flow, error handling, and each alternative rejected in one line. |
| `spec-approval` | Write the spec's path and a synopsis, one line per requirement, criterion and design decision, then each `[assumed]` requirement alone, as your message. Then ask `Approve spec <path>?` with the path exactly as `**Spec:**` has it (`Approve`, `Change it`); on a change, edit and ask again; never edit the spec after an Approve. If `exloom_test_command_unconfirmed "$CL" HEAD 1 disk`, ask in the same call ``Pin test command `<exloom_test_command disk>` for branch <branch>?`` (`Yes`, `No`). Ask in it too `Prove a test catches the change, on branch <branch>?`: `Prove it` (adds minutes), `Skip it` (a risky change is proved anyway), recommending `exloom_prove_recommended <spec>`. |
| `test-command` | Ask the pin question of `spec-approval`, alone. |
| `accept` | For each line of `exloom_open_findings "$CL" "$(exloom_review_tip)"` show the reviewer's reason and ask `Finding <cite> on branch <branch>?` (`Fix again`, `Accept: not a real problem`, `Accept: fix later, with a ticket`), up to four findings a call. |
| `accept-unproved` | Say what the proof printed, then ask `Ship branch <branch> with no test proved to catch the change?` (`Yes`, `No`). |
| `push` | Print `exloom_branch_summary "$B"`. Never push unasked. A pull request body ends with `exloom_pr_note "$B"`. Push, or `gh pr create --head <branch>`, as a command on its own. |
| `blocked` | Show the run's reason, or `exloom_guarantees "$CL" "$(exloom_review_tip)"`, and ask. |

## Every other step is a job

`exloom_job_start` refuses until the steps above are done. Start a job:

```bash
F="$(exloom_job_start "$B")"; echo "folder: ${F:-this folder}"
```

That prints the job's folder, a worktree; this folder is back on the main line. Call the Workflow tool with `name: "exloom:run"` and `args: {"folder": "<F>"}`. With none printed, pass none: the job runs here, so start no other until it ends. Pass nothing else. What was asked that no spec holds (the whole request of a quick fix, a file to update, rules for the plan, findings) goes first, a line each, under `## Instructions` in the checklist, committed: the run does and reports each. Say the job has started; with a person there, end your turn; never wait.

The run returns `branch`, `folder` and `status`:

- `ready`: print its summary.
- `person`: say which branch asks and why, and take the step it names from the table above. Every `exloom_` call for a job runs in its folder: `cd "<folder>"` first, in the same command. Ask every question the branch has open, then start the run again with the same folder.
- `stuck`: show its reason and ask.

On the main line, `exloom_jobs` lists the jobs. `/exloom` there offers to start the run again for a job no run of this session is working on.

Never do a job's work here: no planning, building, testing, reviewing, fixing or recording.
