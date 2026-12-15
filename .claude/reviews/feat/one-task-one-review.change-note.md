# Change note: a one-task change is reviewed once

**Now.** With a plan, each task gets an L1 review, and the gate then requires a separate whole-branch L1 review (`l1-reviewer.json`). For a plan with one task both reviews cover the same diff, so the second only repeats the first.

**After.** When the committed `**Plan:**` file has exactly one `### Task <n>` heading, the gate reads the L1 task receipt (`l1-reviewer.tasks.json`) together with the branch receipt, ordered by time. The latest verdict still decides, and it must still cover the shipped commit. Plans with two or more tasks, or no plan, are unchanged.

**Acceptance criteria**
- AC-1: A one-task plan whose task review APPROVED the shipped commit passes the L1 requirement with no `l1-reviewer.json`.
- AC-2: Code landing after that approval blocks, as before.
- AC-3: A later whole-branch REJECTED at the same commit still blocks.
- AC-4: A two-task plan still needs the whole-branch review.
