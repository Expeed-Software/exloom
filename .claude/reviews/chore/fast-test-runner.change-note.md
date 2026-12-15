# Change note: run the gate suite through test-all.sh

**Now:** `.claude/exloom-test-command` is `bash scripts/test-exloom-gate.sh`, the serial suite, which takes about 12 minutes on Windows. Every proof runs it three times and every fix round once, so one exloom branch in this repo costs an hour or more of test time. The RUN-05 routing tests in the "a reviewer records its own verdict" section call `disp`, a helper defined in a different section, so they fail when `scripts/test-all.sh` runs sections apart.

**After:** the pinned command is `bash scripts/test-all.sh`, which runs every suite (gate, policy, QA gate, plugin validator) with the gate suite split by section, in parallel, in a Linux container when Docker is available, in about 20 seconds. The wider scope is intended: the proof now covers all of them. Without Docker it falls back to the native run, 8-12 minutes, as before; speeding that up is a non-goal here. A branch whose receipts were made under the old command is reported as stale and re-runs once. Bases older than `0b78c46` lack `test-all.sh`; every open branch is newer. The RUN-05 tests define their own dispatch helper inside their section. exloom's behaviour is unchanged.

- AC-1: `bash scripts/test-all.sh` exits 0 with no failed job, on this branch, in the container.
- AC-2: `bash scripts/test-all.sh --only "reviewer records its own verdict"` exits 0 and counts the same assertions for that section as the serial run.
- AC-3: `.claude/exloom-test-command` holds `bash scripts/test-all.sh`, and the proof script runs it.
