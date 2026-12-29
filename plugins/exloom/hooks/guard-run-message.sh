#!/usr/bin/env bash
# exloom — PreToolUse(SendMessage|Agent|Task). An agent of a run is never messaged, and never started by a
# session: the run starts its own with no tool call, and only what it starts is recorded. Refuses with exit 2.
set -u
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
printf '%s' "$IN" | grep -Eq '"tool_name"[[:space:]]*:[[:space:]]*"(Agent|Task)"' && { printf '%s' "$IN" | grep -Eq '"subagent_type"[[:space:]]*:[[:space:]]*"exloom:(builder|planner|fixer|l1-reviewer|adversarial-reviewer|security-auditor|tester|step-[a-z]+)"' || exit 0
  echo "exloom: refusing to start this agent from a session: only exloom's run starts it, and nothing it does here is recorded. Put what you want done (findings from another review too) as lines under '## Instructions' in the branch's checklist, commit, and run /exloom." >&2; exit 2; }
[[ "$IN" == *SendMessage* ]] || exit 0
_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_DIR" == "${BASH_SOURCE[0]}" ]] && _DIR=.
case "$_DIR" in /*|[A-Za-z]:*) ;; *) _DIR="$PWD/$_DIR" ;; esac
# shellcheck source=/dev/null
. "$_DIR/lib.sh" 2>/dev/null || exit 0
REV='l1-reviewer|adversarial-reviewer|security-auditor|spec-reviewer'
if command -v jq >/dev/null 2>&1 || command -v python3 >/dev/null 2>&1; then
  [[ "$(exloom_json_field "$IN" tool_name)" == SendMessage ]] || exit 0
  to="$(exloom_tool_input "$IN" to)"
else   # no JSON parser: decided on the raw text of the recipient field
  to="$(printf '%s' "$IN" | grep -Eio "\"to\"[[:space:]]*:[[:space:]]*\"[^\"]*(${REV})" | head -1)"
fi
[[ -n "$to" ]] || exit 0
top="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$top" 2>/dev/null || exit 0
exloom_gate_active_anywhere || exit 0
hit=""
printf '%s' "$to" | tr '[:upper:]' '[:lower:]' | grep -Eq "(${REV})" && hit=1
if [[ -z "$hit" ]]; then
  id="$(printf '%s' "$to" | tr -cd 'A-Za-z0-9_-')"; f="$(_exloom_runs_file)"
  if [[ -n "$id" && "$id" == "$to" && -f "$f" ]]; then
    while IFS=$'\t' read -r d _; do [[ -n "$d" && -f "$d/agent-$id.jsonl" ]] && hit=1; done < "$f"
  fi
fi
[[ -n "$hit" ]] || exit 0
printf '%s\n' "exloom: refusing to message ${to}: a reviewer or an agent of a run is dispatched, never messaged." \
  "A message would carry this session's framing into its verdict. Run /exloom: a fix is checked by a fresh reviewer." >&2
exit 2
