# exloom roadmap

Where exloom goes after 7.0, and why in this order. Nothing below is built yet.

## Direction

Teams are moving from one developer driving one agent to many agents working on several features at once, with people at the two ends: the spec going in and the merge coming out. exloom's part in that is fixed: it says whether a branch is safe to merge, whoever or whatever produced it. It does not become a queue or an orchestrator; Claude Code already runs agents and worktrees in parallel.

## 7.0 — one branch, done properly

A push needs three guarantees, each read from a recorded event: a person approved the spec, the final code was reviewed, the tests pass. This is the base everything else multiplies, so it ships and is proven on real projects first.

## Next, in order

| Step | What | Why it comes here |
|---|---|---|
| 1 | **A server-side check.** A CI job reads the committed records and refuses the merge unless the three guarantees hold. | The hooks run in the same session as the agent that wants the push, so they can be stepped around and they see only sessions that have the plugin. A check where the code lands covers every agent and every tool, and the agent cannot edit it. |
| 2 | **Unattended runs after the spec.** The person approves the spec up front and decides open findings on the pull request; the run does not wait mid-way. | Agents working overnight cannot stop for a click. Safe only once step 1 exists: without it, moving decisions out of the session is how an agent ends up approving its own work. |
| 3 | **Start from a ticket.** One command takes a ticket, creates the branch and its workspace, and runs `/exloom` to a pull request. | Makes several features in parallel a matter of starting several runs. |
| 4 | **A combined check before merge.** The tests run on the branch together with the other branches waiting to merge. | Two features can each pass alone and break together; git merges them cleanly and says nothing. |
| 5 | **Acceptance checks the building agent cannot see.** Scenarios written with the spec, kept out of the agent's reach, run at the end. | The builder cannot shape its work to tests it has not read. |

## What changes for a team

- Step 1 needs a pipeline and branch protection in each repository; it is no longer only "install the plugin".
- From step 2, a developer's time moves to writing specs, deciding pull requests, and improving the rules.

## Not planned

- A work queue or agent scheduler inside exloom.
- Merging with no person deciding.
