# Change note: review evidence is committed once, at the push step

**Now:** `exloom_next_step` returns `commit` whenever `.claude/reviews` has an uncommitted change (`hooks/lib.sh`, the `git status --porcelain -- .claude/reviews` line), and it validates the checklist against `HEAD`. Every recorded receipt, report render and proof therefore needs its own `chore(review)` commit before the next step: a small branch carries 8 or more of them, and a long review over 20.

**After:** the step machine validates a temporary commit, built from `HEAD` plus the working copy of `.claude/reviews` with a private index and `git commit-tree`. No ref or index moves, so the steps run without commits between them. At the push step, `/exloom` records the full suite and then commits `.claude/reviews` once, signed where the lane or the repo requires it. A failure that only a real commit can clear, such as signed provenance, maps to the push step.

What stays committed-only, unchanged: the push gate still validates `HEAD`. An `Extra round` grant still counts only from the commit that added it. The dispatch budget reads `dispatches.jsonl` as it already does.

Protection until the push commit: with uncommitted changes under `.claude/reviews`, `protect-verdicts.sh` refuses `git reset --hard`, and `git checkout` or `git restore` of `.` or `--`, all of which would discard them without naming the path. `git clean -d`/`-x` and any `rm`, `mv`, `checkout` or `restore` naming `.claude/reviews` are already refused. A push with uncommitted review evidence is blocked with a message saying to commit it. The fixer stages only the files it changed, so a fix commit never carries receipts.

Non-goals: no change to what the gate requires, to receipt formats, or to who may write a receipt.

- AC-1: with an approved receipt, a proof receipt and a smoke receipt all uncommitted, `exloom_next_step` returns `push`, never `commit`.
- AC-2: with the same receipts uncommitted, `exloom_validate_checklist` against `HEAD` still blocks, and a `git push` is refused with a message naming the uncommitted review evidence.
- AC-3: after the single commit of `.claude/reviews`, the push gate passes at `HEAD`.
- AC-4: with uncommitted review evidence, `git reset --hard`, `git checkout -- .`, `git checkout .` and `git restore .` are refused; with none, they are allowed.
- AC-5: building the temporary commit moves no ref, leaves `git status` unchanged, and leaves the real index untouched.
