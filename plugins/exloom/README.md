# exloom

**A development team of agents for Claude Code. Say what you need; get back a branch your team can trust.**

## Why exloom exists

An AI coding assistant will write a feature in minutes and tell you it is done. For one person working alone that can be enough: they asked for it, they watched it happen, and they decide whether to trust it.

A team is different. The person who reviews the pull request, the lead who signs it off and the developer who picks the code up next month were not in that conversation. They need to know that a person agreed to what was built, that someone other than the author read the final code, and that the tests pass and would notice if the change broke.

exloom gives a developer a small team that works the way good developers do, and the record those three answers need falls out of the work.

## The team

Every name ending in "agent" is AI. "Developer" and "person" always mean a human.

| Who | What they do |
|---|---|
| **You, the developer** | Say what you need, in your own words. Answer the few decisions it cannot make from your words or the code, and approve the spec written from your answers. That is all. |
| **Lead agent** (`/exloom`) | Reads your request and the code, decides how the work should go, hands it to the team, and reports back. Writes no code. |
| **Builder agent** | Builds the work, test first, one requirement at a time, and keeps what it learns from start to finish. Before each commit it checks everything that reads or depends on what it changed, and it keeps the project's docs true. Fixes what the reviewer agent finds, since it wrote the code. |
| **Reviewer agent** | Did not write the code. Reports what will go wrong for real users: who does what, in which state, and what goes wrong, with evidence. A security reviewer agent joins when the change calls for one. |
| **Tester agent** | Wrote none of the code. Runs the project's tests on the final code, checks that every requirement of the spec has a test that passes, and shows that the new tests fail without the change. |

## Using it

```text
/exloom the total is wrong when a discount applies to a bundle
```

or describe a feature, a change or a fix in any words. There is nothing to configure.

1. **If your words already settle the outcome** (a fault with one right answer, a change you spelled out), the agents start at once.
2. **Otherwise it asks first**, only what your words and the code leave open: each decision as a question with options and its recommendation, a few at a time. It never asks what the code already answers.
3. **It writes the spec from your answers**, in your project's spec format if it has one, else in `docs/exloom/`: what it is for and what is out, numbered requirements with Given / When / Then acceptance criteria, and a short design. You see its path and a summary, and approve it once: `Approve brief <path>?`. Nothing is built before that.
4. **Then the agents work alone.** Large work is built in slices of about half an hour, each committed. A team of reviewer agents, split by area for a large change, plus a security reviewer agent when the change touches sign-in, permissions, secrets or data, reads the result. The tester agent checks every requirement.
5. **You hear back when the branch is ready**, with what was built, the decisions made for you, and anything you should look at. If the agents came across a serious problem that was there before, such as a data leak, you hear that first, with an offer to fix it on a branch of its own. It is fixed on this branch only when your work depends on it or makes it worse.

A later change to the same branch costs what that change needs: the reviewer agent reads only the new commits and the tester agent runs what they touch.

`/exloom status` shows where a branch stands.

## Docs

If your project has database, API, data-model or architecture docs, every branch keeps them true: a new table, endpoint, field or service goes into the doc that describes it, in the same commit, and the reviewer agent treats a doc left wrong as a problem. If the project has none, a branch documents only what it adds or changes. To have the whole project documented from its code, ask for it: "write the database, API and data-model docs". Architecture docs are only ever written by people.

## The promise

A branch exloom worked on can be pushed only when three facts are on its record:

1. A person approved what was built.
2. Someone other than the author reviewed the final code.
3. The tests pass, and a test is shown to catch the change.

The record is one file, `.claude/exloom/<branch>.jsonl`, committed with the branch. exloom's hooks write it from what happened: your own words and clicks, each reviewer agent's closing verdict, the tester agent's report. Nothing an agent says about its own work is recorded, and a session that tries to write the file by hand is refused. Until the three facts hold for the code being pushed, `git push` and `gh pr create` are refused with one line saying what is open.

If something cannot be settled, such as a problem the builder agent and reviewer agent still disagree on, you are asked once at the end: `Push branch <branch> although <what is open>?` Your yes is recorded with your name.

[PRINCIPLES.md](PRINCIPLES.md) is the fixed definition; [HOW-IT-WORKS.md](HOW-IT-WORKS.md) says how each part works.

## What it is not

The promise is kept by hooks in the developer's own Claude Code session. It guards against work being pushed half done or unreviewed by accident; it is not a server-side control, and someone who disables the plugin can push anything. A team that needs enforcement checks the committed record in its pipeline.

## Install

```text
/plugin marketplace add https://github.com/Expeed-Software/exloom
/plugin install exloom@exloom
```

Or from a terminal: `claude plugin marketplace add https://github.com/Expeed-Software/exloom`, then `claude plugin install exloom@exloom`. The hooks need `bash` and `git`, and either `jq` or `python3`.

To update:

```text
claude plugin marketplace update exloom
claude plugin update exloom@exloom
```

## Coming from exloom 7

- Nothing to set up or convert. The settings file and the review files of exloom 7 are no longer read; delete them when you like.
- A branch started on exloom 7 is still held at the push. Run `/exloom` on it: the agents review and test what is there, and the new record is written.
- exloom 7's fixed start questions (what kind of work, quick fix or not, where to build), the checklist, the plan file, the ledger and the bypass variable are gone. The only questions now are the decisions your request leaves open.

## Runs with nobody present

`claude -p "/exloom <request>"` runs the same agents with nobody to ask. It asks nothing: the lead agent decides, marks each decision `[assumed]` in the spec, and the record says the run stood in for the approval. It ends with `exloom: ready, <branch>` or `exloom: needs a decision, <branch>: <what is open>`. Set `CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=0` so the run waits for the builder agent's fixes however long they take.

## What ships

- **6 skills**: `/exloom`, and five that stand apart from it: `starting-a-project`, `authoring-claude-md`, `maintaining-reference-docs`, `defining-a-design-system`, `capturing-learnings`.
- **4 agents**: `builder`, `reviewer`, `security-reviewer`, `tester`.
- **1 scripts**: `exloom.sh`, the lead agent's commands.
- Hooks that record the developer's request and clicks and each agent's report, keep the record from being written by hand, and check the three facts at the push.
