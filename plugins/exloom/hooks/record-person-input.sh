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
[[ -n "$spec" && "$spec" != none && "$spec" != /* && "$spec" != *..* && -f "$spec" && ! -L "$spec" ]] || exit 0
q="Approve spec ${spec}?"
v=".claude/reviews/$b.verdicts"
mkdir -p "$v" 2>/dev/null || exit 0
py='import json,os,sys
d=json.load(sys.stdin); q=os.environ["EXLOOM_Q"]; ti=d.get("tool_input") or {}
asked=[o for x in ti.get("questions") or [] if x.get("question")==q and not x.get("multiSelect")
       for o in x.get("options") or [] if o.get("label")=="Approve"]
if not asked: sys.exit(0)
ev=d.get("hook_event_name","")
if ev=="PreToolUse" and ti.get("answers"): ev="PrefilledByAgent"
r=d.get("tool_response") or {}
print(ev); print(r.get("answers",{}).get(q,"") if isinstance(r,dict) else "")'
jqf='[.tool_input.questions[]? | select(.question==$q and ((.multiSelect // false)|not)) | .options[]? | select(.label=="Approve")] as $a
| if ($a|length)==0 then empty else
  (if .hook_event_name=="PreToolUse" and ((.tool_input.answers // {})|length>0) then "PrefilledByAgent" else .hook_event_name end),
  ((.tool_response.answers[$q]? // "")|tostring) end'
field() {
  if python3 -c '' >/dev/null 2>&1; then printf '%s' "$IN" | EXLOOM_Q="$q" python3 -c "$py" 2>/dev/null
  else printf '%s' "$IN" | jq -r --arg q "$q" "$jqf" 2>/dev/null; fi
}
_exloom_say() {
  if python3 -c '' >/dev/null 2>&1; then
    printf '%s' "$1" | python3 -c 'import json,sys; print(json.dumps({"systemMessage": sys.stdin.buffer.read().decode("utf-8", "replace")}))'
  else printf '%s' "$1" | jq -Rsc '{systemMessage: .}'; fi
}
_exloom_spec_visible() {   # under 60 KB, only visible text, newlines and tabs (a leading BOM aside)
  [[ "$(printf '%s' "$1" | wc -c)" -le 61440 ]] || return 1
  if python3 -c '' >/dev/null 2>&1; then
    printf '%s' "$1" | python3 -c 'import itertools,sys,unicodedata as u
t=sys.stdin.buffer.read().decode("utf-8","replace").removeprefix("\ufeff")
hidden=set(map(chr,[*range(0xFE00,0xFE10),*range(0xE0100,0xE01F0),0x115F,0x1160,0x3164,0xFFA0,0x2800]))
visible=all(c in "\n\t" or (u.category(c)[0] in "LMNPS" or u.category(c)=="Zs") and c not in hidden for c in t)
marks=any(k and len(list(g))>=5 for k,g in itertools.groupby(t, key=lambda c: u.category(c)[0]=="M"))
sys.exit(0 if visible and not marks else 1)'
  else printf '%s' "$1" | jq -Rse 'ltrimstr("\ufeff") | (test("[^\\p{L}\\p{M}\\p{N}\\p{P}\\p{S}\\p{Zs}\n\t]") or test("[\\x{FE00}-\\x{FE0F}\\x{E0100}-\\x{E01EF}\\x{115F}\\x{1160}\\x{3164}\\x{FFA0}\\x{2800}]") or test("\\p{M}{5}")) | not' >/dev/null 2>&1; fi
}
out="$(field meta)" || exit 0
ev="$(printf '%s\n' "$out" | sed -n 1p | tr -d '\r')"; a="$(printf '%s\n' "$out" | sed -n 2p | tr -d '\r')"
txt="$(tr -d '\r' < "$spec"; printf x)"; txt="${txt%x}"
h="$(printf '%s' "$txt" | exloom_spec_fingerprint)" || exit 0
[[ "$ev" == PrefilledByAgent ]] && { rm -f "$v/person-input.pending"; exit 0; }
if [[ "$ev" == PreToolUse ]]; then
  if ! _exloom_spec_visible "$txt"; then
    rm -f "$v/person-input.pending"
    _exloom_say "exloom: $spec cannot be approved: it is over 60 KB, or holds control or invisible characters that could hide text from you. Remove them and ask again."
    exit 0
  fi
  printf '%s\n' "$h" > "$v/person-input.pending" 2>/dev/null
  _exloom_say "exloom: you are approving $spec exactly as it is on disk now:

$txt"
  exit 0
fi
[[ "$ev" == PostToolUse ]] || exit 0
pend="$(tr -d '\r' < "$v/person-input.pending" 2>/dev/null)"; rm -f "$v/person-input.pending"
[[ "$a" == Approve && "$pend" == "$h" ]] || exit 0
printf '{"check":"person-input","spec":"%s","at":"%s"}\n' "$h" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/person-input.jsonl" 2>/dev/null
exit 0
