#!/usr/bin/env bash
# exloom — SessionStart hook (orientation). Says exloom exists, whether the gate
# is on here, and the one command that runs the flow. Never blocks. Kept short:
# it is injected into every session of a repository with the gate on.

set -u

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
_XLDIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_XLDIR" == "${BASH_SOURCE[0]}" ]] && _XLDIR=.
# shellcheck source=/dev/null
. "$_XLDIR/lib.sh"
exloom_gate_active_anywhere || exit 0
GATE="on for every branch with a committed exloom checklist — git push is blocked until a person approved the spec, the final code is reviewed, and the tests pass"

read -r -d '' MSG <<EOF || true
exloom is installed in this session: guided team development, from idea to a
reviewed, tested push. On a feature branch, run /exloom. It takes the work
through brainstorm and spec, plan, build, tests, review and fix, one step at a
time, until the branch can be pushed. /exloom status prints one line. Do not run
the steps yourself, and never answer a question that is the person's to click.

Push gate in this repo: ${GATE}

A one-line fix is a one-line fix: a review finding is a defect report, not a
design brief.
EOF

WT="$(exloom_merged_worktrees 2>/dev/null | awk -F'\t' '{printf "%s%s (%s)", (NR>1?", ":""), $1, $2}')"
[[ -n "$WT" ]] && MSG="$MSG

Merged work is still checked out in a worktree: ${WT}. Tell the person; /review-cleanup removes it."

if command -v jq >/dev/null 2>&1; then
  jq -n --arg c "$MSG" \
    '{hookSpecificOutput:{hookEventName:"SessionStart",additionalContext:$c}}'
elif command -v python3 >/dev/null 2>&1; then
  MSG="$MSG" python3 -I -c 'import json,os
print(json.dumps({"hookSpecificOutput":{"hookEventName":"SessionStart",
  "additionalContext":os.environ["MSG"]}}))'
fi
exit 0
