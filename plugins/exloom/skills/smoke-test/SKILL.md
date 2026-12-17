---
name: smoke-test
description: Used by /exloom at its smoke step; do not start it directly. Boot the system, perform the user action, capture the observed result; fills the Smoke Test section of .claude/reviews/<branch>.md with evidence, not assertions.
---

# /smoke-test

A smoke test is the system booted, the user action performed, and the result observed. Passing unit tests or a clean compile is not one. No checklist at `.claude/reviews/<branch>.md`: point the user to `/exloom` and stop.

## 1. The boot command

Propose `smoke_test_boot_command` from `.claude/exloom.local.md` if set; otherwise infer it (`./gradlew bootRun`, `npm start`, `docker compose up -d`). Ask the user to confirm it and to name the prerequisites: database, dependencies, env vars.

A library, SDK, CLI or parser still gets a smoke test; `N/A — library` is not one. Call the public entry point an adopter calls, from a scratch file outside the test sources, and show the returned value, the message, or stdout, stderr and the exit code.

## 2. The action and the expected result

Ask what user-facing action exercises the change, as clicks, API calls or commands, and what the user should observe. Require specifics: "the Widgets list includes a row named foo with status active", not "the widget appears".

## 3. Capture the evidence

**A CLI or API change at Tier 0–2 with no UI files in the diff** — run it through the recorder, which writes the gate's receipt:

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/scripts/record-smoke.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};bash "$XL_FILE" -- <the command or curl call that exercises the change>
```

A script it runs lives in the repository and is committed, so a reviewer can run it again; the recorder refuses one outside it. It writes `smoke.json` and `smoke.out` under `<branch>.verdicts/`. Read the output: a non-zero exit is a failed smoke test. The push step of `/exloom` commits both files.

**A UI change at any tier, in a project with an end-to-end runner** (Playwright, Cypress, or the framework's own) — the end-to-end test of the user action is part of the change, written at the build step so the review covers it. Run it through the same recorder with `--method e2e` before the `--`. A failing run is a failed smoke test; fix the change, not the test. If the test does not exist yet, write and commit it now; the reviewer then verifies that commit. With no runner, or one that cannot run here (no test login, no reachable backend), use the next path.

**A UI change with no end-to-end test that can run, and a browser tool in this session** (the Playwright plugin, Claude in Chrome, Chrome DevTools) — perform the action in the browser yourself. Prefer a tool that opens its own browser. Use Claude in Chrome when the check needs the user's signed-in session, and tell the user first that it will open pages in their Chrome. At each step read the page: the URL you landed on and the text that shows the expected result. A step that does not show it is a failed smoke test. Write a file with a `Tool:` line, then a `URL:` and an `Observed:` line for each step, and record it through the same recorder: `--method browser --observed <file>` in place of `-- <command>`. This is your own observation, weaker than a test: say so when you hand over. With no browser tool, or a page it cannot reach, use the pasted path below.

**A Tier 3 change with no UI** — run the check through the recorder as above, then show the person the command, its exit code and `smoke.out`, and ask with AskUserQuestion exactly `Smoke result for branch <branch> shows the expected result?` (`Yes`, `No`). Only their Yes counts; a No means the change is not ready. Never ask with an answer filled in.

**A UI change with neither a test nor a browser tool, or a person who would rather run it** — ask the user to boot the system, perform the action, and paste back the log lines or response showing it completed and the evidence of the visible result (screenshot link, log excerpt, DB row, response body). "It worked" with nothing pasted is refused: help them get the output from the network tab, the logs, `psql` or `curl`.

If the spec has an approved UI mock, compare the result with it, list each difference, and ask the user to accept or reject each one. A rejected difference means the change is not ready.

## 4. Record it

For a pasted result, add a `## Smoke test` section above `## Rulings`, outside the generated evidence block: the boot command with prerequisites, the action as a numbered list, the expected result, the pasted evidence, and "Test passed" ticked only if the evidence shows it.

Leave it uncommitted, for the push step's one commit, and hand back to `/exloom`.

If the smoke test failed, record nothing as passed: the change is fixed first, then `/exloom` runs this step again.
