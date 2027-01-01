# How exloom works

exloom has two halves: a team that does the work, and a record that lets others trust it. The team is instructions (`skills/exloom/SKILL.md` and `agents/`). The record is kept by hooks (`hooks/`), which no instruction can talk round.

## The work

| Step | Who | What happens |
|---|---|---|
| Understand | Lead agent | Reads the request and the code it touches. Puts the work on its own branch, and asks once whether to build it in this folder or in a folder of its own, so that other work can go on here; it does not ask when the developer said, or when this folder holds other work. Asks nothing the code or the request answers. |
| Ask | Lead agent, developer | When the request leaves decisions open that change what is built, the lead agent asks them first, each with options and its recommendation, a few at a time. It never asks what the code answers. A request that settles the outcome needs no questions and is the approval. |
| Brief | Lead agent | The spec, written from the request and the answers, in the project's own format, else at `docs/exloom/`: what it is for and what is out, numbered requirements with Given / When / Then acceptance criteria, and a short design. A spec the developer gave is the brief. |
| Approve | Developer | The path and a summary on screen, the developer's answers first, and one question: `Approve brief <path>?`. Nothing is built before it. With nobody present, the lead agent decides, marks each decision `[assumed]`, and the record says the run stood in. |
| Build | Builder agent | One builder agent for the whole work, so what it learns stays with it. Work larger than half an hour goes to it in slices of about half an hour; each slice names the situations it builds, works on its own, and is committed before the next. Every situation is in a slice. While it builds the next slice, a reviewer agent reads the one just committed, and its problems are fixed before the slice after that. For each situation it writes the test that shows it, named with the situation's number, sees it fail, then makes it pass. Before each commit it finds everything that reads, shows, deletes or relies on what it touched, the release still running during a rollout among them, and shows each still works. It builds as if nobody will check after it, builds the situations and nothing else, never rewrites working code, and keeps the project's docs true; in a project with none, it documents only what the branch adds or changes. |
| Review | Reviewer agent | When the work is built, reads the whole change and the code around it, for what goes wrong for the people who use it. Reports each problem as a real situation with evidence; a doc the change left untrue is one. A change too large for one careful read gets more reviewer agents, one per area; a security reviewer agent when the change touches sign-in, permissions, tenancy, secrets, queries, outside calls, dependencies or migrations. |
| Fix | Builder agent | The same builder agent gets the problems word for word, shows each with a test, and fixes the cause. Each reviewer agent then reads only the fix. A problem still open after two answers goes to the developer at the end. A problem older than the branch is fixed here only when the work depends on it or makes it worse; a serious one that is not is told to the developer first at the end, with an offer to fix it on its own branch. |
| Test | Tester agent | Wrote none of the code. Runs what the project checks a branch with, once the code has settled. Checks every situation of the brief, in every case it names, against a test that sets it up and passes; one without is reported `MISSING` and the tests fail. Puts the old code under the new tests to show they fail without the change. |
| Finish | Lead agent | Records the agents' decisions, commits the record, and tells the developer what was built. |

A situation that is missing goes back to the builder agent like any problem, so a branch cannot be ready with part of the brief left out. The lead agent decides the rest by judgment and says why in a line.

## The record

One file per branch: `.claude/exloom/<branch>.jsonl`, a JSON object per line, committed with the branch.

| Line | Written when | By |
|---|---|---|
| `request` | The lead agent starts work | `scripts/exloom.sh start`, from the developer's last message in that session, as `hooks/on-prompt.sh` kept it |
| `brief` | The lead agent names a brief | `scripts/exloom.sh brief` |
| `approval` | The developer clicks Approve on `Approve brief <path>?` | `hooks/on-answer.sh`, with the brief's content hash |
| `stand-in` | A run with nobody present stands in for the approval | `scripts/exloom.sh stand-in` |
| `review` | A reviewer agent finishes | `hooks/on-agent-stop.sh`, from the closing lines of its report |
| `tests` | The tester agent finishes | `hooks/on-agent-stop.sh`, from the closing lines of its report |
| `decision` | The lead agent notes a decision the agents made | `scripts/exloom.sh note` |
| `accepted` | The developer clicks Yes on `Push branch <branch> although <what is open>?` | `hooks/on-answer.sh`, for that code only |

`hooks/on-permission.sh` keeps the work from waiting for a click. In bypass permissions mode Claude Code still asks about a delete it cannot be sure of; on exloom's work that command is refused at once, and the agent writes it clearly or leaves it and reports it. In every other mode Claude Code asks you as usual.

`hooks/guard.sh` refuses any other write to that folder, and refuses a reviewer agent or the tester agent any change to the code or to git.

## The three facts

`hooks/lib.sh` reads them from the committed record, for the code at the tip of the branch.

| Fact | Met when |
|---|---|
| A person approved | The brief the branch names was approved and has not changed since; or no brief is named and the developer's request is on record. |
| Reviewed | Reviews of the whole change run without a gap from where the branch left the main line to its tip, the last one approves, and no reviewer agent's last word is that problems are open. |
| Tested | The tester agent's last report is for this code, the tests passed, and the proof is one of: proved, carried from earlier on the branch, nothing a test could notice, or new tests that cannot be built without the change. |

Two commits that differ only in the record are the same code, so committing the record changes nothing. A commit after a review or a test opens that fact again until the new commits are read and tested, which costs only what they need.

`hooks/guard-push.sh` checks the facts before `git push`, `gh pr create` and the GitHub tools that publish, for each branch being pushed. A branch exloom never worked on is not held.

## Limits

- The hooks run in the developer's session. They prevent accidents, not a determined person.
- A reviewer agent's verdict is recorded from its own closing lines. The lead agent is told to send it nothing but the range and the request, and nothing checks that.
- Whether a test really shows a situation is the tester agent's reading of it, not a proof.
- A run with nobody present waits for the builder agent's fixes only as long as Claude Code's own limit for background agents allows.
