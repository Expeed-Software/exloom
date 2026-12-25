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

With no test command committed, the first `/exloom` on a branch pins one and asks the person to confirm it, in the same dialog as the spec approval. A repository that wants one command for everyone has its lead commit it once through `/exloom-setup`.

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
| `build` | tasks remain | the run's `builder`, one task and one commit at a time; a hook marks the task done for that plan, so a replaced plan starts from its first task. The tests the task changed then run, and a failure goes back to the builder |
| `smoke` | the person did not skip the smoke test, and it has not run on this code | `/smoke-test`, once the build is done and before the review. It is recommended only when a screen changes, and skipped when only tests or docs changed. A failure is fixed and committed, and the review then covers that commit; three tries at most, after which it is reported, not a stop |
| `review` | a required reviewer has not covered this code | the run dispatches every required reviewer at once, the others alongside L1; they are asked again when a later commit changes risky code. Past 2000 changed lines L1 reads the branch in parts, in parallel, and its review counts only when every part has a verdict. Each returns its verdict and a hook records it |
| `fix` | a reviewer rejected, and fix rounds remain | `exloom:fixer`, on the open findings verbatim; the tests the fix touched run, then the same reviewer in verify mode, before the full suite |
| `tests` | the pinned test command has not passed on this code | a hook runs `scripts/record-tests.sh`; on a failure the builder fixes the cause, three times at most |
| `proof` | a risky change, or one where the person answered `Prove it`, has no proof run on this code | `scripts/prove-change-is-tested.sh` |
| `accept` | findings are still open after three fix rounds (a fixer pass that changed nothing still counts), and no other work is owed | one click per finding: fix again, accept as not a real problem, or accept to fix later with a ticket. A HIGH pre-existing finding of the security auditor is asked of the person here too |
| `accept-unproved` | a proof is owed and no test is proved to catch the change | one click: ship it anyway, or add a test. A headless run stands in for it, on the record |
| `leftover` | the tests ran with an untracked file the builder called generated, and no person has left it out | one click per path, bound to its contents: leave it out of git, or commit or delete it |
| `test-command` | the branch's test command differs from the main line's (in `.exloom.yml`, or its exloom 6 file), nobody has confirmed it, and it was not answered with the spec approval | one click, at the end with the other decisions: pin it, or not. The question must show the exact command; any other wording is refused before it is asked |
| `push` | the three guarantees hold | the gate lets it through |
| `blocked` | a plan task could not be built (the rest is), or the gate cannot name a next step | read the reason it gives |

Work comes before questions: `accept`, `accept-unproved`, `leftover` and `test-command` are reached only when no review, fix, proof or task is still owed, so a person is asked everything at once, at the end.

Running the tests, the smoke test or the proof commits no code. The smoke test comes before the review so that a fix it leads to is reviewed with the rest. After a fix the reviewer checks it first and the full suite runs at the end, so the tests record is always the whole suite at the pushed commit.

## What a push needs

| | Guarantee | Read from |
|---|---|---|
| G1 | A person approved the spec | their click, for the spec as it is now |
| G2 | The final code was reviewed | each required reviewer's own verdict; an open finding needs a verify pass or the person's click |
| G3 | The tests pass | `record-tests.sh` on the committed code |

`exloom_guarantees` prints each as met, accepted or not met; `/exloom status` shows the same in one line. Nothing written in the checklist is read.

## The proof, and what it costs

It runs on every risky change, whatever was answered at the start, and on any change where the person answered `Prove it`.

`prove-change-is-tested.sh` runs your tests at the base commit, then at the base with your tests added, then with change and tests together. If your tests pass without your change, they do not test it.

It runs **only the tests your diff touches**, which is why it takes seconds. When the diff touches no test, it runs the tests named after the changed files (`PaymentService.java` → `PaymentServiceTest.java`). The selection comes from the diff; on Gradle each test runs in its own module's and source set's task. If a narrowed command will not run — a layout the built-in adapters guessed wrong — the whole suite is retried before anything is concluded, and the record says `selection_source: fallback`. When there is nothing to narrow to, the whole suite is all the proof has; each run of it is stopped after 120 seconds and the result is then `NOT_RUN`.

When your tests need code the change adds, they cannot build at the base. The proof then puts back one changed file at a time, largest first, keeping the rest: if the tests build and their report shows an assertion failing, the change is proved (`put-back`). Only when no file does that is it recorded as not applicable.

It is a report: `n of m criteria proved`, in the checklist and the summary. It holds a push only where it is owed and nothing is proved, and then only until a person says to ship it.

The **whole suite** is guarantee 3: `record-tests.sh` runs the pinned command on the committed code. It runs here on every branch, with a time limit of twice its last passing run and at least an hour; a run cut off by the limit is recorded as out of time, not failed. A failed run is tried once more; when the second run passes, the record, the report and the branch summary say the tests passed on a second run after a failure. A plain Gradle 7.6+ test command runs with `--build-cache`, so a fresh job folder reuses compiled classes, and with `--rerun` after each test task, so no test result is ever taken from the cache.

## What it relies on in Claude Code

exloom is tested on Claude Code 2.1.353. The run depends on parts of Claude Code that are not a documented contract, so a Claude Code update can stop it:

- the Workflow tool, which runs `workflows/run.js`;
- a `PreToolUse` hook on `StructuredOutput` replacing a step agent's answer through `updatedInput` (`hooks/run-step.sh`);
- `agent_type` and `agent_id` in a hook's input, which say which agent is calling;
- the transcript layout `<transcript>/subagents/workflows/`, with `wf_*` and `agent-*.jsonl` names, which tie an agent to its run.

When one changes, every run stops with "exloom's hooks did not answer". Nothing is pushed or recorded wrongly; the run stops until exloom is updated for that Claude Code version.
