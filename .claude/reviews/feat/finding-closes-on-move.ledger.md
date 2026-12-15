# Review ledger — feat/finding-closes-on-move

Non-blocking findings. The final review triages each: fix, ticket or drop.

- [x] plugins/exloom/scripts/record-verdict.sh:159 — minor — l1-reviewer, round 1 — exclusion set uses raw TSV column 3 while cites are normalised by regex, so a decorated cite (backticks, trailing text) for the target finding is not excluded — fixed in 1924137
- [x] plugins/exloom/scripts/record-verdict.sh:151 — minor — l1-reviewer, round 1 — new function is inserted between the existing comment and the loop it describes, detaching that comment — fixed in 1924137
