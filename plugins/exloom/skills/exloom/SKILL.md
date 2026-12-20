---
name: exloom
description: Use when starting or continuing any work on a feature branch. Asks the person what only a person can decide, then runs the rest until the branch is ready to push. `/exloom status` prints one line.
---

# /exloom

A branch may be pushed when three things are recorded: a person approved the spec, the final code was reviewed, the tests pass. The person decides at the start; one scripted run, `exloom:run`, does the rest.

Load the library:

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
B="$(git rev-parse --abbrev-ref HEAD)"; CL=".claude/reviews/$B.md"
```

If `exloom_hooks_are_crlf`, stop: tell the user to run `claude plugin update exloom@exloom`, never to change their git config.

**`/exloom status`:** run `exloom_status_line "$B"; exloom_jobs; exloom_config show`; print them as tables and stop.

Otherwise, if `exloom_workflows_off` prints anything or you have no Workflow tool, print `exloom_workflows_help` and stop. Run `exloom_next_step "$B"` and act on it, then run it again. Stop at `push`, at a question only the person can answer, or when a step repeats unchanged. Then print `exloom_status_line "$B"`.

## Steps that belong to this conversation

**Nobody to ask.** When `exloom_no_person`, never call AskUserQuestion. If `exloom_unattended` too, the repository allows it: at `init` use exloom and ask nothing, so the work runs as a new feature, whatever was asked; at `spec-review` decide a gap with no recommendation yourself and list it too; skip `spec-approval`, the run stands in. Stop at `accept` and `accept-unproved`. Otherwise stop at the first question and name it. Never set `headless_approval` or `EXLOOM_HEADLESS_APPROVE`. After starting a job do not end your turn, or the job is killed: run `exloom_job_wait "<F>"` (Bash timeout 600000) again while it prints `running`, then act on the run's result or the step printed; `stuck: …` is the run's reason, `idle` means the run died. End with one line, `exloom: ready, <branch>` or `exloom: needs a decision, <step>, <branch>`, the open findings under it.

Every question to the person is asked with AskUserQuestion, never as plain text, with your recommended option first and marked `(Recommended)`. The questions below are worded exactly as written, nothing added. Only the person's click counts; never answer one yourself.

| Step | Do |
|---|---|
| `setup` | Run `exloom_config convert --commit`; say what it moved. Exit 3: ask "Drop <options>?"; on yes add `--drop-gone`. |
| `branch` | Run `exloom:isolating-execution`. |
| `init` | Unless `exloom_gate_active` or `exloom_set_up`, ask once "Use exloom on this branch?"; on no, write nothing and stop. Follow `/review-init`, which commits the checklist. Then ask in one call, each worded exactly, with these options and descriptions: `What kind of work is branch <branch>?`: `New feature` (spec, your approval, then plan, build, tests, review), `Bug fix` (no spec; starts from a test that fails because of the bug), `Change to existing code` (a short note of what changes, then build, tests, review). `Is this a quick fix, on branch <branch>?`: `No` (recommend; the full path for that kind of work), `Yes` (small and low risk: no spec or plan, still tested and reviewed). `Review after each task, or once at the end, on branch <branch>?`: `Once at the end` (recommend; faster), `After each task` (slower; problems are caught task by task). `Run the app once before review, on branch <branch>?`: `Run it` (the change is started and tried as a user would; recommend when it can be run), `Skip it` (only the automated tests run). `Build in its own folder, for branch <branch>?`: `Its own folder` (another feature can start here meanwhile), `This folder` (one job at a time; recommend when `jobs_in_place` is true). A bug fix runs `exloom:fixing-bugs`. A change to existing code gets a change note in `**Spec:**` (`exloom:brainstorming`'s change-note mode); one task records `**Plan:** none`. With neither `test_command` nor `no_tests` in the committed `.exloom.yml`, pin a command as `/exloom-setup` step 2 does. |
| `commit` | Commit the checklist with any test command `init` pinned. The run commits `.verdicts/`. |
| `commit-work` | Commit the changed files outside `.claude/reviews` that are work, by name. Files a tool generated are neither committed nor ignored by you: with only those left, start the job. |
| `leftover` | Per path `exloom_leftover "$B"` prints, ask `Leave <path> out of git, on branch <branch>?`: `Leave it out` (generated here; not part of the branch), `No` (I will commit or delete it). |
| `spec` | Run `exloom:brainstorming`; put its path in `**Spec:**`. |
| `spec-review` | If `exloom_spec_criteria <spec>` prints nothing, convert the spec as `exloom:brainstorming` says; run `${CLAUDE_PLUGIN_ROOT}/scripts/lint-spec.sh <spec>`. Dispatch `exloom:spec-reviewer` once with the path and append its findings, lint errors included, under `## Spec review`. Never dispatch it again. Apply each gap's recommended answer to the spec and list it under `## Assumptions`, one line each: the gap and the answer taken. Ask only a gap with no recommendation, as its own question, up to four a call, its options the possible answers; apply what the person clicked. |
| `design` | Add a `## Design` section to the spec, from the code, not questions: the files and components to add or change, what is reused, the data flow, error handling, and each alternative rejected in one line. |
| `spec-approval` | Write the spec's path and a synopsis, one line per requirement, criterion, design decision and assumption, as your message. Then ask `Approve spec <path>?` with the path exactly as `**Spec:**` has it (`Approve`, `Change it`); on a change, edit and ask again; never edit the spec after an Approve. If `exloom_test_command_unconfirmed "$CL" HEAD 1 disk`, ask in the same call ``Pin test command `<its line>` for branch <branch>?`` (`Yes`, `No`). |
| `test-command` | Ask the pin question of `spec-approval`, alone. |
| `accept` | For each line of `exloom_open_findings "$CL" "$(exloom_review_tip)"` show the reviewer's reason and ask `Finding <cite> on branch <branch>?` (`Fix again`, `Accept: not a real problem`, `Accept: fix later, with a ticket`), up to four findings a call. On a ticket answer, add the ticket id to the ledger. |
| `accept-unproved` | Say what the proof printed, then ask `Ship branch <branch> with no test proved to catch the change?` (`Yes`, `No`). |
| `push` | Print `exloom_branch_summary "$B"`. Never push unasked. A pull request body ends with `exloom_pr_note "$B"`. Push, or `gh pr create --head <branch>`, as a command on its own. |
| `blocked` | Lines `exloom_stray "$CL"` prints sit below the report, where nothing reads them: re-add each with `exloom_instruct`, delete them there, commit. Otherwise show `exloom_guarantees "$CL" "$(exloom_review_tip)"` and ask. |

## Every other step is a job

`exloom_job_start` refuses until the steps above are done. Start a job:

```bash
F="$(exloom_job_start "$B")"; echo "folder: ${F:-this folder}"
```

That prints the job's folder: a worktree beside the repository, with this folder back on the main line. Call the Workflow tool with `name: "exloom:run"` and `args: {"folder": "<F>"}`. With no folder printed, pass none: the job runs here, so start no other until it ends. Pass nothing else. What the person or the calling skill asked for beyond the spec (a file to update, rules for the plan) goes first, a line each, with `exloom_instruct "$B" "<line>"`, committed: the run does and reports each. Say the job has started and another feature can be started, then, with a person there, end your turn; never wait.

The run reports back with its `branch`, `folder` and a `status`:

- `ready`: print its summary; the branch may be pushed with `git push origin <branch>`.
- `person`: say which branch asks, and take the step it names from the table above. Every `exloom_` call for a job runs in its folder: `cd "<folder>"` first, in the same command. After the answer, start the run again with the same folder.
- `stuck`: show its reason and ask the person.

On the main line, `exloom_jobs` lists each job's branch, folder and next step. `/exloom` there offers to start the run again for a job no run of this session is working on.

Never do a job's work here: no planning, building, testing, dispatching a reviewer or fixer, or recording.
