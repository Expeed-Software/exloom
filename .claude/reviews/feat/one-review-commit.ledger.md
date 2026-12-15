# Review ledger — feat/one-review-commit

Non-blocking findings. The final review triages each: fix, ticket or drop.

- [ ] plugins/exloom/hooks/lib.sh:1820 — minor — l1-reviewer, round 1 — exloom_review_tip silently falls back to HEAD when commit-tree fails (e.g. no user identity), so next_step loops back to review/report with no message instead of reporting the failure.
- [ ] plugins/exloom/hooks/protect-verdicts.sh:117 — minor — l1-reviewer, round 1 — the -f alternative matches any argument ending in -f (git checkout feat/x-f), refusing a non-forced checkout while reviews are dirty.
