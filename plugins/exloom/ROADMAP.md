# exloom roadmap

Where exloom goes after 7.0, and why in this order. Nothing under "Next" is built yet.

## Direction

Teams are moving from one developer driving one agent to many agents working on several features at once, with people at the two ends: the spec going in and the merge coming out. exloom's part in that is fixed: it says whether a branch is safe to merge, whoever or whatever produced it. It does not become a queue or an orchestrator; Claude Code already runs agents and worktrees in parallel.

## 7.0 — the gate on the developer's machine

A push needs three guarantees, each read from a recorded event: a person approved the spec, the final code was reviewed, the tests pass. After the approval the rest runs as one scripted job with no click on a clean run, in its own worktree, so several features are built at once from one session. A repository can let a session with nobody present stand in for the approval (`headless_approval`). Every option is in one committed file, `.exloom.yml`.

## Next, in order

| Step | What | Why it comes here |
|---|---|---|
| 1 (7.1) | **A server-side check.** A CI job reads the committed records and refuses the merge unless the three guarantees hold. | The hooks run in the same session as the agent that wants the push, so they can be stepped around and they see only sessions that have the plugin. A check where the code lands covers every agent and every tool, and the agent cannot edit it. |
| 2 | **Decisions on the pull request.** A finding still open after the fix rounds is decided on the pull request, and jobs run off the developer's machine, in CI or the cloud. | In 7.0 a job lives in an open session and an open finding waits for a click there. Safe only once step 1 exists: without it, moving decisions out of the session is how an agent ends up approving its own work. |
| 3 | **Start from a ticket.** One command takes a ticket, creates the branch and its workspace, and runs `/exloom` to a pull request. | Makes several features in parallel a matter of starting several runs. |
| 4 | **A combined check before merge.** The tests run on the branch together with the other branches waiting to merge. | Two features can each pass alone and break together; git merges them cleanly and says nothing. |
| 5 | **Acceptance checks the building agent cannot see.** Scenarios written with the spec, kept out of the agent's reach, run at the end. | The builder cannot shape its work to tests it has not read. |

## What changes for a team

- Step 1 needs a pipeline and branch protection in each repository; it is no longer only "install the plugin".
- From step 2, a developer's time moves to writing specs, deciding pull requests, and improving the rules.

## Not planned

- A work queue or agent scheduler inside exloom.
- Merging with no person deciding.
