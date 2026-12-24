---
name: smoke-test
description: Used by /exloom's run once the build is done, before the review, when the person chose the smoke test; do not start it directly. Boot the system, perform the user action, record what was observed. Nothing is committed for it.
---

# /smoke-test

A smoke test is the system booted, the user action performed, and the result observed. Passing unit tests or a clean compile is not one. It is recommended only when a screen changes, and skipped when only tests or docs changed. It runs before the review: a failure is fixed and committed, and the review then covers that commit. It is recorded and shown in the report; it does not block the push.

Run it yourself. Ask the person only for what you cannot know or cannot reach.

## 1. The boot command and the action

Take `smoke_test_boot_command` from `.claude/exloom.local.md` if set; otherwise infer it (`./gradlew bootRun`, `npm start`, `docker compose up -d`). Take the action and the expected result from the spec's criteria: "the Widgets list includes a row named foo with status active", not "the widget appears". Ask the person only when a prerequisite is missing (a database, a credential, an env var).

A library, SDK, CLI or parser still gets a smoke test: call the public entry point an adopter calls and show the returned value, the message, or stdout, stderr and the exit code.

## 2. Run it through the recorder

**A CLI or API change** — run the commands that exercise it:

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/scripts/record-smoke.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};bash "$XL_FILE" -- <the command or curl call that exercises the change>
```

Write any helper script in the session's scratch folder, never in the repository: nothing is committed for a smoke test. The recorder writes `smoke.json` (the command, exit code and commit) and `smoke.out` (the output) under `<branch>.verdicts/`. Use commands that work on the person's platform.

**A UI change in a project with an end-to-end runner** (Playwright, Cypress, or the framework's own) — the end-to-end test of the user action was written at the build step. Run it through the recorder with `--method e2e` before the `--`.

**A UI change with no end-to-end test that can run, and a browser tool in this session** — perform the action in the browser yourself. Prefer a tool that opens its own browser; use Claude in Chrome only when the check needs the person's signed-in session, and tell them first. At each step read the page: the URL you landed on and the text that shows the expected result. Write a file with a `Tool:` line, then a `URL:` and an `Observed:` line for each step, and record it with `--method browser --observed <file>` in place of `-- <command>`. This is your own observation, weaker than a test: say so when you hand over.

**A UI change you cannot reach** — ask the person to perform the action and paste what they saw; record it the same way, with `Tool: the person`.

If the spec has an approved UI mock, compare the result with it and list each difference for the person.

## 3. Read the result

A non-zero exit, or a step that does not show the expected result, is a failed smoke test: fix the change and commit; the run tests the new code and smoke-tests it again. Otherwise say it passed; the run commits the record.
