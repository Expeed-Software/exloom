# How exloom works

The README's quick start is two commands. This page is what `/exloom` does underneath.

## Up to six questions when a branch starts

`/exloom` asks them in one dialog. Each shows a recommended option, and only the person's click counts.

| Question | What the answer changes |
|---|---|
| **Is this a quick fix?** | Yes skips the spec and the plan. The review and the tests are the same |
| **What kind of work is this?** | **New feature**: the full flow below. **Bug fix**: `exloom:fixing-bugs` — reproduce it, commit the failing test with the fix; no spec, no plan. **Change to existing code**: a short change note instead of a spec; a plan only when there is more than one task |
| **Review after each task, or once at the end?** | Once at the end (recommended): one review of the whole branch. After each task: L1 also reviews each plan task as it lands |
| **Run the app once before review?** | Skip it (recommended unless a screen changes): only the automated tests run, and the record says so. Run it: once the build is done, before the review, the change is started and used once, and the result is recorded |
| **Build in its own folder?** | Its own folder: the job gets a worktree beside the repository, and another feature can start here meanwhile. This folder: one job at a time |
| **Prove a test catches the change?** | Asked here for a bug fix or a quick fix, with the spec approval for a new feature, and not for a change to existing code. Prove it: the tests are rerun without the change to show they catch it. Skip it: only a risky change is proved |

How deep the review goes is not a question. The **risk** is derived from the diff and the request: the spec, or a quick fix's instructions. A normal change gets L1; the rest get more:

| Change | Adds |
|---|---|
| risky: changes an HTTP route or API endpoint; the task guards against a harmful outcome | the adversarial reviewer |
| risky security: a dependency manifest or a deserialization entry point; data migration; changes exloom's own settings; changes how git shows files; the task is about auth, secrets, permissions or crypto; the changed code touches auth, secrets or crypto | the adversarial reviewer and the security auditor |

If a quick fix turns out to matter, `/harden` recovers the spec from the diff and the person approves it. The spec reviewer does not run on a branch that already has code.

## Which branches are checked

The first `/exloom` on a branch counts as a yes once the repository is set up; before that it asks "Use exloom on this branch?" A yes commits the branch's checklist, and that committed checklist is what every hook reads, so the answer holds for every later session on the branch. A branch with no checklist is not checked; in a set-up repository the review records are still guarded on every branch.

This is not enforcement. It is hooks in the developer's own session, and `EXLOOM_REVIEW_SKIP=1` turns off two of them: the push gate (`block-unverified-push.sh`) and the guard on hand-written records (`protect-verdicts.sh`). The other hooks keep running. What actually stops an unreviewed change from merging is CI and branch protection; the gate's job is to produce evidence those checks can read.

## The loop

`/exloom` runs the next step that is not done, then stops when a person has to decide. It is a priority order, not a pipeline — the same command does the right next thing whatever state the branch is in.

The steps up to the approval are a conversation, and `/exloom` holds it. Every step after that belongs to one scripted run, `exloom:run` (`workflows/run.js`), which `/exloom` starts. The script holds the order; agents only plan, build, review and fix. Each bookkeeping result — the next step, the test run, a reviewer's verdict, a finished task, the commit of the records — is written by a hook, never by an agent, and a verdict or a finished task counts only from a run of the script the plugin ships. The run returns when the branch is ready to push or a person has to decide.

| Step | What it means | Run |
|---|---|---|
| `branch` | you are on a protected branch | `exloom:isolating-execution` |
| `init` | no checklist yet | `/review-init`, then the start questions |
| `commit` | the new checklist is uncommitted | commit it |
| `commit-work` | real work is uncommitted. Untracked tool scratch — `node_modules/`, `.gradle/`, `.playwright-mcp/` and a dozen more — is passed over and named, never committed for you | commit it |
| `spec` | a feature or a change needs one | `exloom:brainstorming` |
| `spec-review` | the spec has not been read; one in another format is converted first | the lint and `exloom:spec-reviewer`, once. Its verdict is advice |
| `design` | a new feature's spec has no `## Design` section | the files and components that change, the data flow, error handling and rejected alternatives, written into the spec from the code. It is approved with the spec |
| `spec-approval` | a new feature's spec has no approval from a person | a synopsis, then one click: Approve, or Change it. A headless run stands in for it, on the record |
| `plan` | a multi-task change needs one | the run's `planner` follows `exloom:planning-for-handoff`; a hook records the plan's path |
| `build` | tasks remain | the run's `builder`, one task and one commit at a time; a hook marks the task done for that plan, so a replaced plan starts from its first task. |
| `smoke` | the person did not skip the smoke test, and it has not passed on this branch; a failed run is repeated on the fixed code | `/smoke-test`, once the build is done and before the review. It is recommended only when a screen changes, and skipped when only tests or docs changed. A failure is fixed and committed, and the review then covers that commit; three tries at most, after which it is reported, not a stop |
| `review` | a required reviewer has not covered this code | the run dispatches every required reviewer at once, the others alongside L1; they are asked again when a later commit changes risky code. Past 2000 changed lines L1 reads the branch in parts, in parallel, and its review counts only when every part has a verdict. Each returns its verdict and a hook records it |
| `fix` | a reviewer rejected, and fix rounds remain | `exloom:fixer`, on the open findings verbatim; then the same reviewer in verify mode, before the full suite |
| `tests` | the branch's tests have not passed on this code | the run's `tester` runs the tests the project runs for a branch, the way it says, with the person's instructions, and a hook records the result; on a failure the builder fixes the cause, three times at most |
| `proof` | a risky change, or one where the person answered `Prove it`, has no proof on this code | the `tester` runs the changed tests on the old code, then on the branch, and a hook records the result |
| `accept` | findings are still open after three fix rounds (a fixer pass that changed nothing still counts), and no other work is owed | one click per finding: fix again, accept as not a real problem, or accept to fix later with a ticket. A HIGH pre-existing finding of the security auditor is asked of the person here too |
| `accept-unproved` | a proof is owed and no test is proved to catch the change | one click: ship it anyway, or add a test. A headless run stands in for it, on the record |
| `leftover` | the tests ran with an untracked file the builder called generated, and no person has left it out | one click per path, bound to its contents: leave it out of git, or commit or delete it |
| `push` | the three guarantees hold | the gate lets it through |
| `blocked` | a plan task could not be built (the rest is), or the gate cannot name a next step | read the reason it gives |

Work comes before questions: `accept`, `accept-unproved` and `leftover` are reached only when no review, fix, proof or task is still owed, so a person is asked everything at once, at the end.

Running the tests, the smoke test or the proof commits no code. The smoke test comes before the review so that a fix it leads to is reviewed with the rest. After a fix the reviewer checks it first and the branch's tests run at the end, so the tests record is always of the pushed commit.

## What a push needs

| | Guarantee | Read from |
|---|---|---|
| G1 | A person approved the spec | their click, for the spec as it is now |
| G2 | The final code was reviewed | each required reviewer's own verdict; an open finding needs a verify pass or the person's click |
| G3 | The tests pass | the tester's full run on the committed code, recorded by a hook |

`exloom_guarantees` prints each as met, accepted or not met; `/exloom status` shows the same in one line. Nothing written in the checklist is read.

## The proof, and what it costs

It runs on every risky change, whatever was answered at the start, and on any change where the person answered `Prove it`.

The tester puts the old code back under the tests the branch changed and runs them, then restores the branch and runs them again. If your tests pass without your change, they do not test it.

It runs **only the tests your diff touches**. A branch that changed no test is `NOT_PROVED`; one that changed only tests, documentation or comments is `NOT_TESTABLE`.

Tests that cannot be compiled or loaded on the old code show nothing either way: `NOT_RUNNABLE`, reported and not asked about.

It is a report: `PROVED`, `NOT_PROVED`, `NOT_TESTABLE` or `NOT_RUNNABLE`, in the checklist and the summary. It holds a push only where it is owed and the result is `NOT_PROVED`, and then only until a person says to ship it.

The **branch's tests** are guarantee 3: the project's whole suite unless its CLAUDE.md or README says a branch runs fewer. The tester runs them once in the folder the work is in, the way the project itself says (its CLAUDE.md, README and build files), and edits and commits nothing. `hooks/run-step.sh` records the result in `<branch>.verdicts/tests.json` and `tests.out`, and refuses it while tracked files differ from the commit. When a run fails and a second run of the same code passes, the record, the report, the branch summary and the pull request note say the tests passed on a second run after a failure.

## What it relies on in Claude Code

exloom is tested on Claude Code 2.1.353. The run depends on parts of Claude Code that are not a documented contract, so a Claude Code update can stop it:

- the Workflow tool, which runs `workflows/run.js`;
- a `PreToolUse` hook on `StructuredOutput` replacing a step agent's answer through `updatedInput` (`hooks/run-step.sh`);
- `agent_type` and `agent_id` in a hook's input, which say which agent is calling;
- the transcript layout `<transcript>/subagents/workflows/`, with `wf_*` and `agent-*.jsonl` names, which tie an agent to its run.

When one changes, every run stops with "exloom's hooks did not answer". Nothing is pushed or recorded wrongly; the run stops until exloom is updated for that Claude Code version.
