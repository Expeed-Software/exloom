---
name: harden
description: Use when a quick fix turned out to matter. Recovers the spec from the diff, has the person approve it, and sends the branch back through /exloom as a full feature; nothing is regenerated.
---

# /harden

A branch started as a quick fix skipped the spec and the plan. When it turns out to matter, do those against the working software. Code, records and history stay. It only raises: never use it to get past a block.

1. **Write the spec that was never written.** Read `git diff <merge-base>...HEAD` and invoke `exloom:brainstorming` to record what was built: the problem, the approach, the edge cases handled and those not. Describe only what the code does, and do not change it: gaps become findings or tickets. Put its path in `**Spec:**` and commit.
2. **Ask the start questions again**, as the `init` step of `/exloom` words them: `Is this a quick fix, on branch <branch>?` and `What kind of work is branch <branch>?`. The person's `No` and `New feature` are what make the spec required; do not answer for them.
3. **Run `/exloom`.** It asks the person to approve the spec and names what is still owed. The spec reviewer does not run on a branch that already has code.
4. **Tell the user** where the spec is and what is now required and missing.

The risk, and so the reviewers, are untouched: they are derived from the diff.
