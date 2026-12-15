# Review ledger — chore/fast-test-runner

Non-blocking findings. The final review triages each: fix, ticket or drop.

- [ ] scripts/test-exloom-gate.sh:4551 — minor — adversarial-reviewer, round 2 — srdisp sends PostToolUse even when the guard refuses, unlike disp at :3153, so a future guard refusal in this section would be masked rather than surfaced (guard returns 0 for srb1-3 today).
- [ ] .claude/reviews/chore/fast-test-runner.verdicts/proof.json:1 — minor — adversarial-reviewer, round 2 — AC-3 says the proof runs the new command, but the only proof receipt is TESTS_ONLY with cmd none, so no proof has run bash scripts/test-all.sh.
- [ ] scripts/test-all.sh:1 — minor — adversarial-reviewer, round 2 — Nothing guards against a gate section calling a helper defined in another section, so the RUN-05 class of split-run failure can recur unnoticed until someone runs --only.
