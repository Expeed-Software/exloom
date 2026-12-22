#!/usr/bin/env bash
# exloom — PreToolUse hook on Bash for the agents that only read code: the reviewers and the planner.
# exloom runs and records the build and the tests; a reader that installs or runs them wastes minutes
# and breaks a run in the same folder. The builder and fixer may run them, in the foreground.
set -u
HOOK_INPUT=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' HOOK_INPUT || true; fi
if printf '%s' "$HOOK_INPUT" | grep -Eq '"agent_type"[[:space:]]*:[[:space:]]*"exloom:(builder|fixer)"' && printf '%s' "$HOOK_INPUT" | grep -Eq '"run_in_background"[[:space:]]*:[[:space:]]*true'; then
  echo "exloom: run it in the foreground. A background command is then polled in loops that cost minutes." >&2; exit 2   # measured: 3.4 hours of polling
fi
printf '%s' "$HOOK_INPUT" | grep -Eq '"agent_type"[[:space:]]*:[[:space:]]*"exloom:(l1-reviewer|adversarial-reviewer|security-auditor|spec-reviewer|planner)"' || exit 0
CMD="$(printf '%s' "$HOOK_INPUT" | python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("tool_input",{}).get("command",""))' 2>/dev/null \
  || printf '%s' "$HOOK_INPUT" | jq -r '.tool_input.command // ""' 2>/dev/null)" || CMD="$HOOK_INPUT"   # no parser: the raw payload, which errs towards refusing
[[ -n "$CMD" ]] || CMD="$HOOK_INPUT"
AT='(^|[;&|(`]|\$\()[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*((npx|exec|command|time)[[:space:]]+)*(\./|[^[:space:];&|]*/)?'
END='([[:space:];&|)`]|$)'
RUNS="${AT}((npm|pnpm|yarn)[[:space:]]+(ci|i|install|add|test|t|run[[:space:]]+(test|build))|yarn|(pip3?|bundle|composer)[[:space:]]+install|gradlew|mvnw|mvn|gradle|jest|vitest|pytest|tsc|(dotnet|go|cargo)[[:space:]]+(test|build)|vite[[:space:]]+build)${END}"
WT='(^|[^A-Za-z-])worktree([^A-Za-z-]|$)'; ADD='(^|[^A-Za-z-])add([^A-Za-z-]|$)'   # git takes options before its subcommand, so the two words, not a sequence
printf '%s\n' "$CMD" | tr -d '\r' | grep -Eq "$RUNS" || { printf '%s' "$CMD" | grep -Eq "$WT" && printf '%s' "$CMD" | grep -Eq "$ADD"; } || exit 0
git rev-parse --show-toplevel >/dev/null 2>&1 || exit 0
_XLDIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_XLDIR" == "${BASH_SOURCE[0]}" ]] && _XLDIR=.
# shellcheck source=/dev/null
. "$_XLDIR/lib.sh"
exloom_gate_active || exit 0
echo "exloom: this agent reads code. It may not create a worktree, install packages, or run the build or the tests: exloom runs and records them. Read the change with git diff, git show and the files themselves." >&2
exit 2
