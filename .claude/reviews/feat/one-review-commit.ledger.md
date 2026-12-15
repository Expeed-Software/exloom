# Review ledger — feat/one-review-commit

Non-blocking findings. The final review triages each: fix, ticket or drop.

- [ ] plugins/exloom/hooks/lib.sh:1820 — minor — l1-reviewer, round 1 — exloom_review_tip silently falls back to HEAD when commit-tree fails (e.g. no user identity), so next_step loops back to review/report with no message instead of reporting the failure.
- [ ] plugins/exloom/hooks/protect-verdicts.sh:117 — minor — l1-reviewer, round 1 — the -f alternative matches any argument ending in -f (git checkout feat/x-f), refusing a non-forced checkout while reviews are dirty.
- [ ] plugins/exloom/hooks/lib.sh:1906 — minor — adversarial-reviewer, round 2 — exloom_status_line reads proof and rulings at HEAD, so during the whole review it prints proof x and 0 rulings next to next: push.
- [ ] plugins/exloom/hooks/protect-verdicts.sh:117 — minor — adversarial-reviewer, round 2 — Discard arm misses git restore :/, git restore .claude, git checkout .claude and git -C . reset --hard while tracked review evidence is dirty.
- [ ] plugins/exloom/hooks/lib.sh:2084 — minor — adversarial-reviewer, round 2 — Validator and guard messages (lib.sh:2084, lib.sh:2386, guard-fix-loop.sh:55) still tell the session to commit review files on their own, contradicting the one-commit flow.
- [ ] plugins/exloom/hooks/lib.sh:1906 — out-of-scope — adversarial-reviewer, round 2 — Status line reads proof and rulings at HEAD; untouched by the fix range.
- [ ] plugins/exloom/hooks/protect-verdicts.sh:117 — out-of-scope — adversarial-reviewer, round 2 — Discard arm misses git restore variants; untouched by the fix range.
- [ ] plugins/exloom/hooks/lib.sh:2084 — out-of-scope — adversarial-reviewer, round 2 — Validator and guard messages still name HEAD; untouched by the fix range.
- [ ] plugins/exloom/hooks/lib.sh:1818 — out-of-scope — adversarial-reviewer, round 2 — exloom_review_tip silently falls back to HEAD when git commit-tree fails (e.g. no user.email), which reopens the guard bypass with no warning.
- [ ] scripts/test-exloom-gate.sh:3645 — out-of-scope — adversarial-reviewer, round 5 — no-git-identity test passes with the GIT_AUTHOR/COMMITTER env fix reverted on hosts where git auto-detects an identity (commit-tree rc=0 here with GIT_CONFIG_GLOBAL=/dev/null)
- [ ] plugins/exloom/hooks/protect-verdicts.sh:117 — out-of-scope — adversarial-reviewer, round 5 — git --no-pager reset --hard and git -C a b reset --hard slip past the discard guard
- [ ] plugins/exloom/hooks/protect-verdicts.sh:119 — minor — adversarial-reviewer, round 6 — glob pathspec git restore '*.jsonl' or '*' discards review evidence without matching; ./src/a.js and --staged -- file still refused
- [ ] plugins/exloom/hooks/protect-verdicts.sh:94 — out-of-scope — adversarial-reviewer, round 7 — any uncaught Python exception exits 1 and fails open, and a python3 that exists but fails (Windows Store stub) also fails open
- [ ] plugins/exloom/hooks/protect-verdicts.sh:193 — pre-existing — adversarial-reviewer, round 7 — git stash -u, git clean -fdx, env/{ }/bash -c wrapped git reset --hard all still discard receipts unchecked
- [ ] plugins/exloom/hooks/protect-verdicts.sh:131 — pre-existing — l1-reviewer, round 7 — bundled force flags (git switch -fq, git checkout -qf main) and command/sudo-prefixed git are not detected as discards
- [ ] plugins/exloom/hooks/protect-verdicts.sh:198 — out-of-scope — adversarial-reviewer, round 8 — parsing RAW_CMD instead of SCAN_CMD means heredoc bodies with an unbalanced quote or a git checkout line now block, contradicting the stripping comment at line 182
- [ ] plugins/exloom/hooks/protect-verdicts.sh:97 — pre-existing — adversarial-reviewer, round 10 — shlex comment handling swallows the newline after a # comment so echo x # c<NL>git reset --hard is not detected
- [ ] plugins/exloom/hooks/protect-verdicts.sh:171 — out-of-scope — adversarial-reviewer, round 11 — nested scan() of a bash -c string does not inherit moved, so cd .claude/reviews && bash -c git restore feat is allowed
- [ ] plugins/exloom/hooks/protect-verdicts.sh:178 — out-of-scope — adversarial-reviewer, round 11 — env -C/--chdir before git is not treated as a directory change, so env -C .claude/reviews git restore feat is allowed
- [ ] plugins/exloom/hooks/protect-verdicts.sh:178 — pre-existing — adversarial-reviewer, round 11 — git reached through a variable or alias is not recognised
- [ ] plugins/exloom/hooks/protect-verdicts.sh:105 — pre-existing — adversarial-reviewer, round 12 — stash is on the SAFE list, so git stash -- .claude/reviews followed by git stash drop discards uncommitted review evidence in two allowed steps
