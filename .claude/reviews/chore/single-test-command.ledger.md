# Review ledger — chore/single-test-command

Non-blocking findings. The final review triages each: fix, ticket or drop.

- [ ] scripts/test-exloom-gate.sh:1599 — minor — l1-reviewer, round 1 — the no-loop case builds its own sed prefix instead of using test-all.sh section naming, so a rename in test-all.sh to test-exloom-gate.sh would not be caught
