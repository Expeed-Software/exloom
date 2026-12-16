#!/usr/bin/env bash
# exloom — Pre/PostToolUse(AskUserQuestion) hook. When a person answers "Approve" to exactly
# "Approve spec <path>?" and the spec did not change while it was open, records its fingerprint.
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
v=".claude/reviews/$b.verdicts"
mkdir -p "$v" 2>/dev/null || exit 0
py='import json,os,sys
d=json.load(sys.stdin); q=os.environ["EXLOOM_Q"]
asked=[x for x in d.get("tool_input",{}).get("questions",[]) if x.get("question")==q and not x.get("multiSelect")
       and "Approve" in [o.get("label") for o in x.get("options",[])]]
if not asked: sys.exit(0)
ev=d.get("hook_event_name","")
if ev=="PreToolUse" and d.get("tool_input",{}).get("answers"): ev="PrefilledByAgent"
print(ev)
r=d.get("tool_response") or {}
print(r.get("answers",{}).get(q,"") if isinstance(r,dict) else "")'
out="$(printf '%s' "$IN" | EXLOOM_Q="$q" python3 -c "$py" 2>/dev/null)" || exit 0
ev="$(printf '%s\n' "$out" | sed -n 1p | tr -d '\r')"; a="$(printf '%s\n' "$out" | sed -n 2p | tr -d '\r')"
h="$(exloom_spec_fingerprint < "$spec")" || exit 0
[[ "$ev" == PrefilledByAgent ]] && { rm -f "$v/person-input.pending"; exit 0; }
if [[ "$ev" == PreToolUse ]]; then printf '%s\n' "$h" > "$v/person-input.pending" 2>/dev/null; exit 0; fi
[[ "$ev" == PostToolUse ]] || exit 0
pend="$(tr -d '\r' < "$v/person-input.pending" 2>/dev/null)"; rm -f "$v/person-input.pending"
[[ "$a" == Approve && "$pend" == "$h" ]] || exit 0
printf '{"check":"person-input","spec":"%s","at":"%s"}\n' "$h" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/person-input.jsonl" 2>/dev/null
exit 0
