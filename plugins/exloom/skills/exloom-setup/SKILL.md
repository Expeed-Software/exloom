---
name: exloom-setup
description: Set up exloom in this repository, or move option files from exloom 6 into .exloom.yml. Commits only after the user confirms.
---

# /exloom-setup

exloom's settings live in one committed file, `.exloom.yml`, and exloom reads only the committed file, so what is written here reaches main through a pull request, never a direct commit. `exloom_config` is the only writer of that file: never edit it by hand. Load the library before each call.

```bash
XL_ROOT='${CLAUDE_PLUGIN_ROOT}';XL_FILE="$XL_ROOT/hooks/lib.sh";[[ $XL_ROOT =~ ^(/|[A-Za-z]:/) && -f $XL_FILE ]]||{ echo "exloom: $XL_FILE missing; reinstall exloom or update Claude Code">&2;exit 1;};. "$XL_FILE"
exloom_hooks_are_crlf && echo CRLF || echo LF
exloom_legacy_options; exloom_config show
```

On CRLF, say this and stop: exloom's hooks have Windows line endings, so `bash` outside Git Bash stops at the first `\r`. Tell the user to run `claude plugin marketplace update exloom` and `claude plugin update exloom@exloom`; never suggest changing their git config.

If `exloom_legacy_options` printed anything, the repository has exloom 6 option files. On a protected branch, first `git checkout -b chore/exloom-setup`. Run `exloom_config convert --commit`, say what it did, and stop.

Otherwise run `exloom_config init` if there is no `.exloom.yml`.

## 1. Reference docs

If the repository has migrations, an API or ORM models but no matching docs under `docs/db/`, `docs/api/` or `docs/data-model/`, ask once whether to create them from the code now; `exloom:maintaining-reference-docs` says how.

## 2. Review files must be committable

Run `exloom_ignored_settings "$(git rev-parse --abbrev-ref HEAD)"`. Each path it prints is git-ignored, and exloom reads only committed files: propose the `.gitignore` change and apply it only when the user agrees.

## 3. Show the configuration

```bash
exloom_config show; exloom_policy_load; echo "rc=$?"; exloom_policy_error
```

A non-zero rc means `.exloom.yml` is invalid and the gate blocks every push: print the error and stop. Otherwise name each `ignored` key: this exloom does not read it.

## 4. Commit after the user confirms

List the files changed, ask for confirmation, then commit only those as `chore(exloom): set up exloom`. Commit on a branch of its own (`chore/exloom-setup`) when the main line is protected; that branch is not checked by the file it adds, so push it and open a pull request. The file takes effect once it is merged: start features from the main line after that, never from the setup branch.
