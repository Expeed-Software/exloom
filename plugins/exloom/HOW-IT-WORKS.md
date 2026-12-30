# How exloom works

exloom has two halves: a team that does the work, and a record that lets others trust it. The team is instructions (`skills/exloom/SKILL.md` and `agents/`). The record is kept by hooks (`hooks/`), which no instruction can talk round.

## The work

| Step | Who | What happens |
|---|---|---|
| Understand | Lead | Reads the request and the code it touches. Puts the work on its own branch. Asks nothing the code or the request answers. |
| Approve | Developer | Only when the lead decided something the developer did not state: one brief, one question. Otherwise the request itself is the approval. |
| Build | Builder | One builder for the whole work. Lists the situations, writes a test for each, makes it pass, checks its own diff, commits in pieces that each work. |
| Review | Reviewer | Reads the whole change and the code around it. Reports problems as real situations with evidence. More reviewers for a large change, one per area; a security reviewer when the change calls for it. |
| Fix | Builder | The same builder gets the problems word for word, shows each with a test, and fixes the cause. Each reviewer then reads only the fix. |
| Test | Tester | Runs what the project checks a branch with, once the code has settled. Puts the old code under the new tests to show they fail without the change. |
| Finish | Lead | Records the team's decisions, commits the record, and tells the developer what was built. |

The lead decides the rest by judgment and says why in a line: whether a brief is needed, who reviews, how much a later change needs.

## The record

One file per branch: `.claude/exloom/<branch>.jsonl`, a JSON object per line, committed with the branch.

| Line | Written when | By |
|---|---|---|
| `request` | The lead starts work | `scripts/exloom.sh start`, from the developer's last message as `hooks/on-prompt.sh` kept it |
| `brief` | The lead names a brief | `scripts/exloom.sh brief` |
| `approval` | The developer clicks Approve on `Approve brief <path>?` | `hooks/on-answer.sh`, with the brief's content hash |
| `stand-in` | A run with nobody present stands in for the approval | `scripts/exloom.sh stand-in` |
| `review` | A reviewer finishes | `hooks/on-agent-stop.sh`, from the closing lines of its report |
| `tests` | The tester finishes | `hooks/on-agent-stop.sh`, from the closing lines of its report |
| `decision` | The lead notes a decision the team made | `scripts/exloom.sh note` |
| `accepted` | The developer clicks Yes on `Push branch <branch> although <what is open>?` | `hooks/on-answer.sh`, for that code only |

`hooks/guard.sh` refuses any other write to that folder, and refuses a reviewer or the tester any change to the code or to git.

## The three facts

`hooks/lib.sh` reads them from the committed record, for the code at the tip of the branch.

| Fact | Met when |
|---|---|
| A person approved | The brief the branch names was approved and has not changed since; or no brief is named and the developer's request is on record. |
| Reviewed | Reviews of the whole change run without a gap from where the branch left the main line to its tip, the last one approves, and no reviewer's last word is that problems are open. |
| Tested | The tester's last report is for this code, the tests passed, and the proof is one of: proved, carried from earlier on the branch, nothing a test could notice, or new tests that cannot be built without the change. |

Two commits that differ only in the record are the same code, so committing the record changes nothing. A commit after a review or a test opens that fact again until the new commits are read and tested, which costs only what they need.

`hooks/guard-push.sh` checks the facts before `git push`, `gh pr create` and the GitHub tools that publish, for each branch being pushed. A branch exloom never worked on is not held.

## Limits

- The hooks run in the developer's session. They prevent accidents, not a determined person.
- A reviewer's verdict is recorded from its own closing lines. The lead is told to send it nothing but the range and the request, and nothing checks that.
- A run with nobody present waits for the builder's fixes only as long as Claude Code's own limit for background agents allows.
