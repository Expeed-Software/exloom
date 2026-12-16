#!/usr/bin/env bash
# exloom — PostToolUse(AskUserQuestion) hook. When a person answers "Approve" to exactly
# "Approve spec <path>?", records the fingerprint of the spec on disk, never anything they typed.
# The push gate accepts a spec approval only against such a record. Never blocks; always exits 0.
set -u
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) exit 0 ;; esac
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
[[ -n "$IN" ]] || exit 0
_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_DIR" == "${BASH_SOURCE[0]}" ]] && _DIR=.
case "$_DIR" in /*|[A-Za-z]:*) ;; *) _DIR="$PWD/$_DIR" ;; esac
# shellcheck source=/dev/null
. "$_DIR/lib.sh" 2>/dev/null || exit 0
top="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$top" 2>/dev/null || exit 0
b="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || exit 0
[[ -f ".claude/reviews/$b.md" ]] || exit 0
spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' ".claude/reviews/$b.md" | head -1 | tr -d '\r[:space:]')"
[[ -n "$spec" && "$spec" != none && -f "$spec" ]] || exit 0
q="Approve spec ${spec}?"
if command -v jq >/dev/null 2>&1; then
  a="$(printf '%s' "$IN" | jq -r --arg q "$q" '.tool_response.answers[$q] // empty' 2>/dev/null)"
else
  a="$(printf '%s' "$IN" | EXLOOM_Q="$q" python3 -c 'import json,os,sys
try: print(json.load(sys.stdin)["tool_response"]["answers"].get(os.environ["EXLOOM_Q"], ""))
except Exception: pass' 2>/dev/null)"
fi
[[ "$(printf '%s' "$a" | tr -d '\r')" == "Approve" ]] || exit 0
h="$(exloom_spec_fingerprint < "$spec")" || exit 0
v=".claude/reviews/$b.verdicts"
mkdir -p "$v" 2>/dev/null || exit 0
printf '{"check":"person-input","spec":"%s","at":"%s"}\n' "$h" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/person-input.jsonl" 2>/dev/null
exit 0
