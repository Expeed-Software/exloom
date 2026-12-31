#!/usr/bin/env bash
set -u
XL_IN=""; if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' XL_IN || true; fi
[[ "$XL_IN" == *bypassPermissions* ]] || exit 0
_d="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d=.
. "$_d/lib.sh" 2>/dev/null || exit 0
[[ "$(xl_in permission_mode)" == bypassPermissions ]] || exit 0
[[ "$(xl_in agent_type)" == exloom:* ]] || xl_gate_active || exit 0
printf '%s' '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"deny","message":"exloom: Claude Code would stop here to ask a person, and the work never waits for one. If this deletes something you made, run it again with each whole path written out from the drive or root down, with no variable and no short path after a cd. If it is anything else, leave it undone, go on with the work, and report it at the end."}}}'
