# Review ledger — feat/first-run-setup

Non-blocking findings. The final review triages each: fix, ticket or drop.

- [x] plugins/exloom/hooks/lib.sh:425 — minor — adversarial-reviewer, round 3 — dotnet branch of the stock matcher accepts absolute, parent and dash-led paths (dotnet test /abs/x.csproj, ../../x.sln, --x.sln) beyond the table entry — fixed
- [x] plugins/exloom/hooks/lib.sh:425 — minor — adversarial-reviewer, round 3 — a CRLF stock command is exempted but prove-change-is-tested.sh:395 runs head -1 without stripping CR, so the exempted pin fails at proof time — fixed
- [x] plugins/exloom/README.md:64 — minor — adversarial-reviewer, round 3 — changing any .claude/exloom-* setting derives Tier 3 is now false for a first stock test command — fixed
- [x] plugins/exloom/skills/exloom/SKILL.md:24 — minor — adversarial-reviewer, round 3 — the note allows carrying on with no command when none passes, but the init row and setup step 2 offer only another command or proof.disabled — fixed
- [x] scripts/test-exloom-gate.sh:4753 — minor — adversarial-reviewer, round 3 — new section does not cover the npm-prefixed, dotnet or CRLF forms, or a stock-to-stock change at the fork point — fixed
