---
name: exloom-setup
description: Set up exloom in this repository, change one of its options, or move option files from exloom 6 into .exloom.yml. Commits only after the user confirms.
---

# /exloom-setup

Every option lives in one committed file, `.exloom.yml`, and exloom reads only the committed file, so what is written here reaches main through a pull request, never a direct commit. `exloom_config` is the only writer of that file: never edit it by hand. Load the library before each call.

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
exloom_hooks_are_crlf && echo CRLF || echo LF
exloom_legacy_options; exloom_config show
```

On CRLF, say this and stop: exloom's hooks have Windows line endings, so `bash` outside Git Bash stops at the first `\r`. Tell the user to run `claude plugin marketplace update exloom` and `claude plugin update exloom@exloom`; never suggest changing their git config.

If `exloom_legacy_options` printed anything, the repository has exloom 6 option files. On a protected branch, first `git checkout -b chore/exloom-setup`. Run `exloom_config convert --commit`, say what it moved, and stop: only the test command moves, and exloom's other checks are fixed.

Otherwise run `exloom_config init` if there is no `.exloom.yml`. To change an option later, the user names it: run `exloom_config set <key> <value>` and go to step 5.

## 1. The test command

Detect the stack and propose:

| Found | Command |
|---|---|
| `angular.json` | `./node_modules/.bin/ng test --watch=false --browsers=ChromeHeadless` |
| `package.json` with `vitest` | `./node_modules/.bin/vitest run --reporter=default --reporter=junit --outputFile.junit=test-results/junit.xml` |
| `package.json` with `jest` or `react-scripts` | `CI=true npm test` |
| `package.json` with `@strapi/strapi` | `npm test`, if a `test` script exists; else ask |
| one `*.sln` or `*.csproj` | `dotnet test <that file>` |
| `pubspec.yaml` | `flutter test` |
| `gradlew` / `mvnw` | `./gradlew test --rerun-tasks` / `./mvnw -q test` |
| `pyproject.toml` / `pytest.ini` | `pytest -q --junitxml=test-results/junit.xml` |
| `package.json` whose tests use `node:test` | `mkdir -p test-results && node --test --test-reporter=spec --test-reporter-destination=stdout --test-reporter=junit --test-reporter-destination=test-results/junit.xml` |
| `go.mod` / `Cargo.toml` | `go test ./... -count=1` / `cargo test` |

These forms write a JUnit report; with the user's agreement, add `test-results/` to `.gitignore`. Dry-run it once, non-interactively, with a 10-minute timeout. It must exit 0 without waiting for input or a browser. If it hangs or fails, show the last lines and ask for the right one; never pin a command that has not passed. A job runs it in a fresh worktree with nothing installed, so it must install what it needs first: for npm, `{ [ -d node_modules ] || npm ci; } && npm test`. Pin it with `exloom_config set test_command '<command>'`, then ask with AskUserQuestion exactly ``Pin test command `<the command>` for branch <branch>?``, options `Yes` and `No`; on No, ask for the right one. A first command does not raise the review; a changed one does, and is asked again. If the project's own test script, such as `npm test`, fails while another command passes, pin the one that passes and tell the user their script is broken, with its last lines, and ask once: fix it as the plan's first task (recommended)? Never fix it unasked.

## 2. Approval without a person

Only when the user asks for runs with no person present (CI, a script): `exloom_config set headless_approval true`. Such a run may then stand in for the spec approval, and the report says "accepted", not approved. It is read from the main line only, and never applies in a normal session.

## 3. Reference docs

If the repository has migrations, an API or ORM models but no matching docs under `docs/db/`, `docs/api/` or `docs/data-model/`, ask once whether to create them from the code now; `exloom:maintaining-reference-docs` says how.

## 4. Review files must be committable

Run `exloom_ignored_settings "$(git rev-parse --abbrev-ref HEAD)"`. Each path it prints is git-ignored, and exloom reads only committed files: propose the `.gitignore` change and apply it only when the user agrees.

## 5. Show the configuration

```bash
exloom_config show; exloom_policy_load; echo "rc=$?"; exloom_policy_error
```

A non-zero rc means `.exloom.yml` is invalid and the gate blocks every push: print the error and stop. Otherwise show both options and their values.

## 6. Commit after the user confirms

List the files changed, ask for confirmation, then commit only those as `chore(exloom): set up exloom`. Commit on a branch of its own (`chore/exloom-setup`) when the main line is protected; that branch is not checked by the options it adds, so push it and open a pull request. The options take effect once it is merged: start features from the main line after that, never from the setup branch.
