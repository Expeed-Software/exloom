# exloom roadmap

Where exloom goes after 7.0, and why in this order. Nothing under "Next" or "Level 2" is built yet.

## Direction

Teams are moving from one developer driving one agent to many agents working on several features at once, with people at the two ends: the spec going in and the merge coming out. exloom's part in that is fixed: it says whether a branch is safe to merge, whoever or whatever produced it. It does not become a queue or an orchestrator; Claude Code already runs agents and worktrees in parallel.

## 7.0 — the gate on the developer's machine

A push needs three guarantees, each read from a recorded event: a person approved the spec, the final code was reviewed, the tests pass. After the approval the rest runs as one scripted job with no click on a clean run, in its own worktree, so several features are built at once from one session. A repository can let a session with nobody present stand in for the approval (`headless_approval`). Every option is in one committed file, `.exloom.yml`.

## Next on the machine (7.x)

These need nothing outside the plugin, so they come first. Steps 1 and 2 are decided; 3 and 4 are candidates, built only if the numbers of step 2 show the need.

| Step | What | Why it comes here |
|---|---|---|
| 1 | **A clear stop where the Workflow tool is off.** `/exloom` says how to switch it on and does nothing else. | The job after the spec approval runs on that tool, and it is not on in every Claude Code. Without this a developer's first run can simply hang. |
| 2 | **Numbers from real use.** Time, cost, clicks and the share of review findings that were real, per feature, on existing repositories. | Says whether 7.x is good enough to hand to every team, and where the next change pays most. |
| 3 | **Candidate: tests locked before the code.** The run writes the failing tests from the spec's acceptance criteria and commits them; the builder may not edit them. | Worth it only if the numbers show weak tests reaching review. It adds a stage to every run, and a change to code whose tests already pass needs its own rule. |
| 4 | **Candidate: a model per step.** Steps that follow a fixed instruction run on a cheaper model. | Worth it only where the numbers show the cost goes. Which steps is still to be decided. |

## Level 2: off the developer's machine, in order

| Step | What | Why it comes here |
|---|---|---|
| 1 | **A server-side check.** A CI job reads the committed records and refuses the merge unless the three guarantees hold. | The hooks run in the same session as the agent that wants the push, so they can be stepped around and they see only sessions that have the plugin. A check where the code lands covers every agent and every tool, and the agent cannot edit it. |
| 2 | **Decisions on the pull request.** A finding still open after the fix rounds is decided on the pull request, and jobs run off the developer's machine, in CI or the cloud. | In 7.0 a job lives in an open session and an open finding waits for a click there. Safe only once the server-side check exists: without it, moving decisions out of the session is how an agent ends up approving its own work. |
| 3 | **Start from a ticket.** One command takes a ticket, creates the branch and its workspace, and runs `/exloom` to a pull request. | Makes several features in parallel a matter of starting several runs. |
| 4 | **A combined check before merge.** The tests run on the branch together with the other branches waiting to merge. | Two features can each pass alone and break together; git merges them cleanly and says nothing. |
| 5 | **Acceptance checks the building agent cannot see.** Scenarios written with the spec, kept out of the agent's reach, run at the end. | The builder cannot shape its work to tests it has not read. |

## What changes for a team

- 7.x stays "install the plugin": nothing in a repository's pipeline changes.
- Level 2 step 1 needs a required check on pull requests. It is set once for an organization where the host allows it (a GitHub ruleset, an Azure DevOps project policy); elsewhere `/exloom-setup` adds a few lines that call one shared pipeline.
- From level 2 step 2, a developer's time moves to writing specs, deciding pull requests, and improving the rules.

## Not planned

- A work queue or agent scheduler inside exloom.
- Merging with no person deciding.
