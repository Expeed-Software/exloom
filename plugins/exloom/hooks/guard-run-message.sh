#!/usr/bin/env bash
# exloom — PreToolUse(SendMessage). A reviewer, and any agent of a run, is dispatched and never
# messaged: a message carries the session's framing into the verdict. Refuses with exit 2.
set -u
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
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
printf '%s' "$to" | tr '[:upper:]' '[:lower:]' | grep -Eq "(^|[^a-z-])(${REV})([^a-z-]|\$)" && hit=1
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
