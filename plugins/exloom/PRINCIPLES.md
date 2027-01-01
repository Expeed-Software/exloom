# exloom principles

exloom is a development team made of agents. A developer says what they need; the team builds it properly, so that it works for the people who will use it, and hands back a branch the rest of the developer's team can trust without having watched it being written. Superpowers is for one person; exloom is for a team. Every part answers one question: how does this help a team do together what one person could not?

exloom is not a process. Nothing in it exists to satisfy a step. A part earns its place by making the work better or faster, or by being something the team needs in order to trust the result.

## The promise

A branch can be pushed only when three facts are on record:

1. A person approved what was built.
2. Someone other than the author reviewed the final code.
3. The tests pass, and a test is shown to catch the change.

## How the promise is kept

- **The work comes first.** The builder agent's aim is that the thing works for real people in real situations. A checklist is a reminder of easy mistakes, never the goal.
- **Evidence, not claims.** A fact counts only when exloom recorded it from what happened: the developer's own words or click, a reviewer agent's verdict, the report of the tester agent, who wrote none of the code. The builder agent saying it is done counts for nothing.
- **Nobody marks their own work.** The builder agent does not review. The reviewer agent does not fix: a problem goes back to the builder agent that wrote the code. Nothing writes its own record.
- **Judgment, not fixed rules.** The lead agent reads the request and the code and decides how the work should go: whether the developer has anything to approve, who reviews, what a later change needs. It says what it decided and why. Only the promise is fixed.
- **A problem is a real situation.** A reviewer agent reports who does what, in which state, and what goes wrong for them, with the evidence. What cannot be said that way is not reported, stored or fixed.
- **The developer is needed twice at most.** At the start, for the decisions the request leaves open and to approve the brief written from their answers. At the end, only for something that could not be settled. In between the team works alone and asks nothing it can decide.
- **Existing code wins.** exloom follows the project's conventions and never rewrites what was there before the branch.
- **Nothing to configure.** Anything accepted is accepted by a person, on that branch, with their name on the record.
- **A defect is fixed at its cause.** Never by a new setting, question, stop or check.

## Every change to exloom

A change names which of the three facts it makes more true, or how it makes the work better or faster, with less for the developer to do or know. A change that can name neither does not go in. The lists below are the most exloom may have; `scripts/test-exloom.sh` fails when the code has anything not listed. An entry is removed when the code no longer needs it. An entry is added only with the repository owner's approval.

### Settings

```text
```

### Questions

```text
<a decision the request and the code leave open>?
Where should this be built?
Approve brief <path>?
Push branch <branch> although <what is open>?
```

### Ways a fact is met

```text
met	%s approved %s
accepted	nobody was there to approve %s; the run stood in
met	the request is the approval: the developer stated the outcome
met	the reviewer agent approved this code
met	the tester agent ran the tests and they passed at %s, and a new test fails without the change
met	the tester agent ran the tests and they passed at %s; the proof from earlier on the branch still holds
met	the tester agent ran the tests and they passed at %s; the change has nothing a test could notice
met	the tester agent ran the tests and they passed at %s; the new tests cannot be built without the change
accepted	a person accepted that %s
```
