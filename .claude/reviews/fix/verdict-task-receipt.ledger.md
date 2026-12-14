# Review ledger — fix/verdict-task-receipt

Non-blocking findings. The final review triages each: fix, ticket or drop.

- [ ] scripts/test-exloom-gate.sh:4554 — minor — l1-reviewer, round 1 — no test covers a whole-branch dispatch that follows an earlier dispatch for the same task, which is the case the check gets wrong
- [ ] plugins/exloom/scripts/record-verdict.sh:69 — minor — security-auditor, round 3 — receipt routing uses the agent's latest dispatch, so a per-task reviewer still running when a final dispatch of the same agent starts records its verdict to the branch receipt the gate reads (suspected, needs concurrent dispatch)
