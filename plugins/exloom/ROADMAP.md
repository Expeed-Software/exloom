# exloom roadmap

Where exloom goes after 8.0, and why in this order. Nothing under "Next" or "Off the developer's machine" is built yet.

## Direction

Teams are moving from one developer driving one agent to a developer handing work to a team of agents, with people at the two ends: the request going in and the merge coming out. exloom's part is that team, and the record that lets the rest of the developer's team trust what it built.

## 8.0: the team on the developer's machine

A lead agent that asks only the decisions a request leaves open and shows the spec for one approval; one builder agent that keeps its context and keeps the docs true; reviewer agents that report real situations; and a tester agent that checks every requirement. Nothing to configure. A push needs three facts on record: a person approved what was built, someone other than the author reviewed the final code, the tests pass with a test shown to catch the change.

## Next on the machine

| Step | What | Why it comes here |
|---|---|---|
| 1 | **Numbers from real use.** Time, cost, and the share of reviewer agent problems that were real, per piece of work, on existing repositories. | Says where the team is slow or wrong, before anything is added. |
| 2 | **Candidate: several pieces of work at once.** One lead agent per piece, each in its own folder, for work that does not share files. | Published results agree that agents in parallel help only on independent work; the numbers of step 1 say whether teams have enough of it. |

## Off the developer's machine, in order

| Step | What | Why it comes here |
|---|---|---|
| 1 | **A server-side check.** A pipeline job reads the committed record and refuses the merge unless the three facts hold. | The hooks run in the same session as the agent that wants the push, so they can be stepped around and they see only sessions that have the plugin. A check where the code lands covers every agent and every tool. |
| 2 | **Decisions on the pull request.** Something that could not be settled is decided on the pull request, and work runs in the cloud. | Safe only once the server-side check exists. |
| 3 | **Start from a ticket.** One command takes a ticket and runs `/exloom` to a pull request. | Makes several pieces of work in parallel a matter of starting several runs. |
| 4 | **A combined check before merge.** The tests run on the branch together with the other branches waiting to merge. | Two changes can each pass alone and break together. |

## Not planned

- A work queue or agent scheduler inside exloom.
- Merging with no person deciding.
