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

Find the command the project already runs, in this order, and note where it came from:

1. The test step of its CI: `.github/workflows/*.yml`, `azure-pipelines.yml`, `.gitlab-ci.yml`, `Jenkinsfile`. Take the step that runs the tests on a pull request, with the install or build steps it needs before it, and leave out CI-only parts (caches, uploads, secrets).
2. The `test` script in `package.json`, or the test task the build file defines.
3. Only when neither names one, the stack:

| Found | Command |
|---|---|
| `angular.json` | `./node_modules/.bin/ng test --watch=false --browsers=ChromeHeadless` |
| `package.json` with `vitest` | `./node_modules/.bin/vitest run --reporter=default --reporter=junit --outputFile.junit=test-results/junit.xml` |
| `package.json` with `jest` or `react-scripts` | `CI=true npm test` |
| one `*.sln` or `*.csproj` | `dotnet test <that file>` |
| `pubspec.yaml` | `flutter test` |
| `gradlew` / `mvnw` | `./gradlew test` / `./mvnw -q test` |
| `pyproject.toml` / `pytest.ini` | `pytest -q --junitxml=test-results/junit.xml` |
| `package.json` whose tests use `node:test` | `mkdir -p test-results && node --test --test-reporter=spec --test-reporter-destination=stdout --test-reporter=junit --test-reporter-destination=test-results/junit.xml` |
| `go.mod` / `Cargo.toml` | `go test ./... -count=1` / `cargo test` |

exloom reads a JUnit report to tie tests to criteria: Gradle and Maven write one; for the others keep the report option these forms carry, adding it to a command taken from CI, and with the user's agreement add `test-results/` to `.gitignore`. A job runs it in a fresh checkout with nothing installed, so it installs what it needs first, from the package manager's local cache: for npm, `npm ci --prefer-offline --no-audit --no-fund && npm test`.

Before running anything, write the command and where it came from (for example `.github/workflows/pr.yml`, step `Test`), then ask with AskUserQuestion exactly ``Pin test command `<the command>` for branch <branch>?``, options `Yes` and `No`. On No, ask for the right one and ask again. Nothing runs before a Yes.

On Yes, run it once, non-interactively, in the background (`run_in_background`), and wait for it to end, up to 60 minutes. It must exit 0 without waiting for input or a browser. If it passes, pin it with `exloom_config set test_command '<command>'`. If it fails or hangs, show the last lines and ask for the right one; never pin a command that has not passed. If the project's own script fails while another command passes, pin the one that passes, tell the user their script is broken, with its last lines, and ask once: fix it as the plan's first task (recommended)? Never fix it unasked. A first command does not raise the review; a changed one does, and is asked again.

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

A non-zero rc means `.exloom.yml` is invalid and the gate blocks every push: print the error and stop. Otherwise show both options, and name each `ignored` key: this exloom does not read it.

## 6. Commit after the user confirms

List the files changed, ask for confirmation, then commit only those as `chore(exloom): set up exloom`. Commit on a branch of its own (`chore/exloom-setup`) when the main line is protected; that branch is not checked by the options it adds, so push it and open a pull request. The options take effect once it is merged: start features from the main line after that, never from the setup branch.
