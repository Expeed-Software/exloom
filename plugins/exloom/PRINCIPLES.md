# exloom principles

exloom lets a team trust code an AI wrote without every developer watching every step. Superpowers is for one person; exloom is for a team. Every part answers one question: how does this help a team do together what one person could not?

## The promise

A branch can be pushed only when three facts are on record:

1. A person approved what is being built.
2. Someone other than the author reviewed the final code.
3. The tests pass, and a test is shown to catch the change.

## How the promise is kept

- **Evidence, not claims.** A fact counts only when exloom recorded it from what happened: a person's click, a reviewer's verdict, a command's exit code. An agent saying it is done counts for nothing.
- **Nobody marks their own work.** The builder does not review, the reviewer does not fix, nothing writes its own record.
- **The person is needed twice.** At the start, to say what to build and approve it. At the end, only for a decision that is theirs. In between exloom works alone.
- **Existing code wins.** exloom follows the project's conventions and never rewrites what was there before the branch.
- **Nothing to configure but the test command.** Anything skipped is skipped by a person, on that branch, with their name in the record.
- **A run stops for a person only** for the spec approval, a criterion that cannot pass, a serious security bug, or a finding still open after the fix rounds.
- **A defect is fixed at its cause.** Never by a new setting, question, stop or check.

## Every change to exloom

A change names which of the three facts it makes more true, with less for the developer to do or know. A change that cannot name one does not go in. The lists below are the most exloom may have; `scripts/test-exloom-gate.sh` fails the build when the code has anything not listed. An entry is removed when the code no longer needs it. Only the repository owner adds one.

### Settings

```text
version
mandatory
test_command
no_tests
ci
max_rounds
smoke_test
headless_approval
jobs_in_place
pr_note
protected_branches
skip_branches
docs
doc_types
proof.enabled
proof.test_select
proof.test_report
proof.mutation_command
proof.test_patterns
proof.not_testable_patterns
risk.security.paths
risk.risky.paths
reviewers.require.<agent>.paths
```

### Steps that stop for a person

```text
setup
branch
init
spec
spec-review
design
spec-approval
test-command
leftover
accept
accept-unproved
blocked
```

### Questions

```text
Use exloom on this branch?
What kind of work is branch <branch>?
Is this a quick fix, on branch <branch>?
Review after each task, or once at the end, on branch <branch>?
Run the app once before review, on branch <branch>?
Build in its own folder, for branch <branch>?
Leave <path> out of git, on branch <branch>?
Approve spec <path>?
Pin test command `<exloom_test_command disk>` for branch <branch>?
Pin test command `<the command>` for branch <branch>?
Finding <cite> on branch <branch>?
Ship branch <branch> with no test proved to catch the change?
Optional or mandatory here?
Switch any of these on?
Drop <the options it names> and convert?
Drop <options>?
```

### Ways a guarantee is met

```text
met	quick fix: no spec is needed
met	%s: no spec approval is needed
met	a person approved %s
accepted	headless stand-in for %s (%s), not a person
accepted	a person accepted each finding the review left open
met	the review approved this code
met	%s
accepted	%s
the pinned test command passed at ${sha:0:12}
the tests run in CI (${ci})
this repository runs no tests (no_tests in .exloom.yml)
${how}; a person accepted that no test is proved to catch the change
```
