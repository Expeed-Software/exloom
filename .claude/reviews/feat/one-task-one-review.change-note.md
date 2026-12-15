# Change note: a one-task change is reviewed once

**Now.** With a plan, each task gets an L1 review, and the gate then requires a separate whole-branch L1 review (`l1-reviewer.json`). For a plan with one task both reviews cover the same diff, so the second only repeats the first.

**After.** The plan is the file `**Plan:**` names in the checklist at the shipped tip; a missing file or `none` changes nothing. A task is a line matching `^### Task <n>`, the same rule as the task-progress count. When the plan has exactly one task, the gate merges the L1 task receipt lines for that task number (`"task":"<n>"` in `<vdir>/l1-reviewer.tasks.json`) with the branch receipt, ordered by their `"at"` value; a line without `"at"` sorts first, and on a tie the branch line comes first. If the task receipt names more than one task, it is ignored. The existing rules then apply to the merged lines: the latest verdict decides, a commit already REJECTED cannot be approved by a later line in either file, and the approval must cover the shipped commit. Once code lands after the task approval, `/review-complete` dispatches the whole-branch review as usual. The legacy `<vdir>.tasks.json` is not read.

**Acceptance criteria**
- AC-1: A one-task plan whose task review APPROVED the shipped commit passes the L1 requirement with no `l1-reviewer.json`.
- AC-2: Code landing after that approval blocks, as before.
- AC-3: A later whole-branch REJECTED at the same commit still blocks.
- AC-4: A two-task plan still needs the whole-branch review.
- AC-5: `**Plan:** none` and a receipt for a task the plan no longer has both leave the gate unchanged.
- AC-6: Task receipts naming more than one task are ignored.
