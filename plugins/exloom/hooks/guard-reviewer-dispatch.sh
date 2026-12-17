#!/usr/bin/env bash
# exloom — PreToolUse hook on Task|Agent. Records each reviewer dispatch, so its
# verdict can be bound to the commit the reviewer was shown. Never refuses.

set -u

HOOK_INPUT=""
if [[ -p /dev/stdin || ! -t 0 ]]; then
  IFS= read -r -d '' HOOK_INPUT || true
fi
[[ -n "$HOOK_INPUT" ]] || exit 0

SCRIPT_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$SCRIPT_DIR" == "${BASH_SOURCE[0]}" ]] && SCRIPT_DIR=.
# shellcheck source=/dev/null
. "$SCRIPT_DIR/prefilter.sh"
exloom_may_be_reviewer "$HOOK_INPUT" || exit 0
# shellcheck source=/dev/null
. "$SCRIPT_DIR/lib.sh"

if [[ "${EXLOOM_REVIEW_SKIP:-0}" == "1" ]]; then
  exloom_bypass_receipt "dispatch"
  exit 0
fi

SUB="$(exloom_tool_input "$HOOK_INPUT" subagent_type)"
case "$SUB" in
  exloom:l1-reviewer)          AGENT="l1-reviewer" ;;
  exloom:adversarial-reviewer) AGENT="adversarial-reviewer" ;;
  exloom:security-auditor)     AGENT="security-auditor" ;;
  *) exit 0 ;;
esac

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$REPO_ROOT" || exit 0
exloom_gate_active || exit 0
BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || exit 0
exloom_is_protected_branch "$BRANCH" && exit 0
exloom_is_skip_branch "$BRANCH" && exit 0
HEAD_SHA="$(git rev-parse HEAD 2>/dev/null)" || exit 0

PROMPT="$(exloom_tool_input "$HOOK_INPUT" prompt)"
FIRST="$(printf '%s\n' "$PROMPT" | sed -n '/[^[:space:]]/{p;q;}')"
TUID="$(exloom_json_field "$HOOK_INPUT" tool_use_id | tr -cd 'A-Za-z0-9_-')"
TASK="$(printf '%s' "$FIRST" | sed -nE 's/^(Review|Verify fixes for) task[[:space:]]*([A-Za-z0-9.-]*).*/\2/p')"
KEY="final"; [[ -n "$TASK" ]] && KEY="task:${TASK}"
KIND="review"; [[ "$FIRST" == "Verify fixes"* ]] && KIND="verify"

CHECKLIST=".claude/reviews/${BRANCH}.md"
VDIR="$(exloom_verdict_dir "$CHECKLIST")"
DLOG="${VDIR}/dispatches.jsonl"
mkdir -p "$VDIR" 2>/dev/null || exit 0

# A dispatch counts once it launched (PostToolUse mapped it); a denied or failed one does not.
HASH="$(printf '%s' "$PROMPT" | git hash-object --stdin 2>/dev/null)"
STAMP="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)"
printf '{"agent":"%s","key":"%s","kind":"%s","tool_use_id":"%s","dispatch_head":"%s","prompt_hash":"%s","at":"%s"}\n' \
  "$AGENT" "$KEY" "$KIND" "$TUID" "$HEAD_SHA" "$HASH" "$STAMP" >> "$DLOG" 2>/dev/null
exit 0
