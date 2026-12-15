# Change note: a fixed finding closes when its line moved

**Now.** In a verify pass, `scripts/record-verdict.sh` matches a finding the reviewer marks ADDRESSED to the earlier finding only by the exact `file:line`. When the fix shifted the code and the reviewer cites the new line, the earlier finding is carried forward as still open and the pass records REJECTED; the only way out is a user ruling.

**After.** Only in a verify pass with `--from`: an ADDRESSED cite with no exact match is resolved against the reviewer's open blocking findings at `--from` (its own findings file, IN-SCOPE, not Minor). If exactly one of them is in the same file at most 5 lines away, inclusive, and the pass's findings file does not name it under any scope, the ADDRESSED record takes that finding's cite and severity. Otherwise nothing changes. Two ADDRESSED cites resolving to one finding both close it.

**Acceptance criteria**
- AC-1: A finding recorded at `src/a.go:10` and answered ADDRESSED at `src/a.go:12` is closed, and the pass records APPROVED.
- AC-2: An ADDRESSED cite more than 5 lines from every open finding closes nothing (`src/c.go:1` is still not answered by `src/c.go:12`).
- AC-3: With two open findings within 5 lines of the ADDRESSED cite, neither is closed.
- AC-4: An exact-cite ADDRESSED behaves as before.
- AC-5: A distance of exactly 5 matches; 6 does not.
