# Change note: an honest criteria count

**Now.** `exloom_branch_summary` prints `<proved>/<total> criteria proved`. With no spec, or a spec with no `F-nnn/R-n/AC-n` refs (a change note, a spec in another format), it prints `0/0 criteria proved` or a bare number, which reads as a failure.

**After.** With no spec file (`**Spec:** none` or missing), the segment reads `no spec`. With a spec whose refs `exloom_spec_criteria` cannot count, it reads `spec has no F-nnn/R-n/AC-n refs to count`. Otherwise it stays `<proved>/<total> criteria proved`.

**Acceptance criteria**
- AC-1: No spec prints `no spec`.
- AC-2: A spec with no countable refs prints `spec has no F-nnn/R-n/AC-n refs to count`.
- AC-3: A spec with two criteria prints `<n>/2 criteria proved`.
