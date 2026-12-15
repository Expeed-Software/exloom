# Change note: an honest criteria count

**Now.** `exloom_branch_summary` prints `<proved>/<total> criteria proved`. With no spec, or a spec with no `F-nnn/R-n/AC-n` refs (a change note, a spec in another format), it prints `0/0 criteria proved`, which reads as a failure, and `<proved>` counts every proved matrix entry, so it can exceed the total.

**After.** No `**Spec:**` line, or `**Spec:** none` exactly, reads `no spec`. A path with no file behind it reads `spec <path> not found`. A spec `exloom_spec_criteria` cannot count, because its file name has no `F-nnn` prefix or it has no `R-n`/`AC-n` lines, reads `no countable criteria (needs an F-nnn spec with R-n/AC-n lines)`. Otherwise `<proved>/<total> criteria proved`, where `<proved>` counts only the spec's own refs the latest PROVED matrix marks `=yes`.

**Acceptance criteria**
- AC-1: No spec prints `no spec`.
- AC-2: A spec with no countable refs prints `no countable criteria (needs an F-nnn spec with R-n/AC-n lines)`.
- AC-4: A missing spec file prints `spec <path> not found`.
- AC-5: A matrix entry for a ref the spec does not have is not counted.
- AC-3: A spec `F-001-x.md` with two criteria prints `<n>/2 criteria proved`.
