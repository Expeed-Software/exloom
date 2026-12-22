#!/usr/bin/env bash
# exloom — PreToolUse hook on Bash for exloom's own agents; any other agent or session is untouched.
# exloom runs and records the full suite. A reader (reviewer, planner) never installs or runs it; the
# builder and fixer run only the tests they name, in the foreground. A job works in its own folder,
# so this never asks which branch the session's folder is on.
set -u
HOOK_INPUT=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' HOOK_INPUT || true; fi
WHO="$(printf '%s' "$HOOK_INPUT" | grep -Eo '"agent_type"[[:space:]]*:[[:space:]]*"exloom:[a-z0-9-]+"' | head -1 | sed 's/.*"exloom:\([a-z0-9-]*\)"/\1/')"
[[ -n "$WHO" ]] || exit 0
CMD="$(printf '%s' "$HOOK_INPUT" | python3 -I -c 'import json,sys; print(json.load(sys.stdin).get("tool_input",{}).get("command",""))' 2>/dev/null \
  || printf '%s' "$HOOK_INPUT" | jq -r '.tool_input.command // ""' 2>/dev/null)" || CMD="$HOOK_INPUT"   # no parser: the raw payload, which errs towards refusing
[[ -n "$CMD" ]] || CMD="$HOOK_INPUT"
CMD="$(printf '%s\n' "$CMD" | tr -d '\r')"
AT='(^|[;&|(`]|\$\()[[:space:]]*([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*((npx|exec|command|time)[[:space:]]+)*(\./|[^[:space:];&|]*/)?'
END='([[:space:];&|)`]|$)'
TESTS="${AT}((npm|pnpm|yarn)([[:space:]]+--prefix[[:space:]]+[^[:space:]]+)?[[:space:]]+(test|t|run[[:space:]]+test)|jest|vitest|pytest|(dotnet|go|cargo)[[:space:]]+test|(gradlew|mvnw|mvn|gradle)([[:space:]]+[^;&|[:space:]]+)*[[:space:]]+test)${END}"
case "$WHO" in
  builder|fixer)
    printf '%s' "$HOOK_INPUT" | grep -Eq '"run_in_background"[[:space:]]*:[[:space:]]*true' \
      && { echo "exloom: run it in the foreground. A background command is then polled in loops that cost minutes." >&2; exit 2; }
    printf '%s' "$CMD" | grep -Eq "$TESTS" || exit 0
    printf '%s' "$CMD" | grep -Eq '[^[:space:]]+(\.(test|spec)\.[A-Za-z]+|Tests?\.(java|kt|cs)|_test\.(go|py)|_spec\.rb)([[:space:]:]|$)|(^|[[:space:]/])test_[^[:space:]/]*\.py|--tests[[:space:]=]|-Dtest=|[[:space:]]-run[[:space:]]|--filter[[:space:]]' && exit 0
    echo "exloom: run only the tests you added or changed, by naming their files. exloom runs and records the full suite." >&2; exit 2 ;;
  l1-reviewer|adversarial-reviewer|security-auditor|spec-reviewer|planner) ;;
  *) exit 0 ;;
esac
RUNS="${AT}((npm|pnpm|yarn)[[:space:]]+(ci|i|install|add|test|t|run[[:space:]]+(test|build))|yarn|(pip3?|bundle|composer)[[:space:]]+install|gradlew|mvnw|mvn|gradle|jest|vitest|pytest|tsc|(dotnet|go|cargo)[[:space:]]+(test|build)|vite[[:space:]]+build)${END}"
WT='(^|[^A-Za-z-])worktree([^A-Za-z-]|$)'; ADD='(^|[^A-Za-z-])add([^A-Za-z-]|$)'   # git takes options before its subcommand, so the two words, not a sequence
printf '%s\n' "$CMD" | grep -Eq "$RUNS|$TESTS" || { printf '%s' "$CMD" | grep -Eq "$WT" && printf '%s' "$CMD" | grep -Eq "$ADD"; } || exit 0
echo "exloom: this agent reads code. It may not create a worktree, install packages, or run the build or the tests: exloom runs and records them. Read the change with git diff, git show and the files themselves." >&2
exit 2
