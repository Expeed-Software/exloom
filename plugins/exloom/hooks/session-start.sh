#!/usr/bin/env bash
# exloom: SessionStart hook. Two sentences of orientation, only where a branch here has exloom work. Never blocks.
set -u
git rev-parse --show-toplevel >/dev/null 2>&1 || exit 0
_d="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d=.
# shellcheck source=/dev/null
. "$_d/lib.sh" 2>/dev/null || exit 0
b="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
[[ -f "$(xl_file "$b")" ]] || xl_gate_active "$b" || exit 0
MSG="exloom has work on record for branch ${b}. To continue or finish it, run /exloom; a push of this branch waits until a person approved it, it is reviewed, and its tests pass. Never write under .claude/exloom yourself."
xl_line hookEventName SessionStart additionalContext "$MSG" | sed 's/^/{"hookSpecificOutput":/; s/$/}/'
exit 0
