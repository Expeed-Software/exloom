# Change note: a fixed finding closes when its line moved

**Now.** In a verify pass, `scripts/record-verdict.sh` matches a finding the reviewer marks ADDRESSED to the earlier finding only by the exact `file:line`. When the fix shifted the code and the reviewer cites the new line, the earlier finding is carried forward as still open and the pass records REJECTED; the only way out is a user ruling.

**After.** An ADDRESSED cite with no exact match closes the earlier open blocking finding of the same reviewer in the same file within 5 lines, when exactly one such finding exists and the pass does not mention it by its own cite. Otherwise nothing changes.

**Acceptance criteria**
- AC-1: A finding recorded at `src/a.go:10` and answered ADDRESSED at `src/a.go:12` is closed, and the pass records APPROVED.
- AC-2: An ADDRESSED cite more than 5 lines from every open finding closes nothing (`src/c.go:1` is still not answered by `src/c.go:12`).
- AC-3: With two open findings within 5 lines of the ADDRESSED cite, neither is closed.
- AC-4: An exact-cite ADDRESSED behaves as before.
