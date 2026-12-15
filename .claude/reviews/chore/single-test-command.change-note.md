# Change note: a direct run of the gate test file hands off to the parallel runner

**Now:** `bash scripts/test-exloom-gate.sh` runs every section serially, over ten minutes on Windows. Agents, including the fixer, start it instead of the pinned `bash scripts/test-all.sh` (about 20 seconds).

**Instead:** run directly under its own name, the file execs `scripts/test-all.sh` with the same arguments. `test-all.sh` runs sections from copies under other names, so the hand-off never loops.

- AC-1: `bash scripts/test-exloom-gate.sh <args>` runs `scripts/test-all.sh <args>` beside it.
- AC-2: a copy of the file under another name (how `test-all.sh` runs each section) does not hand off.
- AC-3: the full suite through `scripts/test-all.sh` still passes.
