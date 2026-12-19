#!/usr/bin/env bash
# exloom — Pre/PostToolUse(AskUserQuestion) hook. Records the option a person clicked for exloom's own
# questions (spec approval, test command, start questions, findings, unproved change), each worded
# exactly. An answer the agent filled in is never recorded. Never blocks; always exits 0.
set -u
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) exit 0 ;; esac
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
[[ -n "$IN" ]] || exit 0
_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_DIR" == "${BASH_SOURCE[0]}" ]] && _DIR=.
case "$_DIR" in /*|[A-Za-z]:*) ;; *) _DIR="$PWD/$_DIR" ;; esac
# shellcheck source=/dev/null
. "$_DIR/lib.sh" 2>/dev/null || exit 0
# A question about a job in its own worktree is recorded there: the same hook runs again in that folder.
# A question counts when it is the exact wording, or that wording followed by more text.
if [[ -n "${1:-}" ]]; then cd "$1" 2>/dev/null || exit 0
else
  here="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
  while IFS=$'\t' read -r wt wb; do
    [[ "$wt" != "$here" && ( "$IN" == *"branch ${wb}?"* || "$IN" == *"branch ${wb} "* || "$IN" == *"Approve spec "* ) ]] && printf '%s' "$IN" | bash "${BASH_SOURCE[0]}" "$wt"
  done < <(_exloom_worktrees)
fi
top="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$top" 2>/dev/null || exit 0
b="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || exit 0
spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' ".claude/reviews/$b.md" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
[[ -n "$spec" && "$spec" != none && -f "$spec" ]] || spec=""
qtest=""; cmd="$(exloom_test_command disk)"
[[ -n "$cmd" && "$cmd" != *'`'* ]] && qtest="Pin test command \`${cmd}\` for branch ${b}?"
qspec="${spec:+Approve spec ${spec}?}"
if [[ -n "$spec" ]]; then   # the same file named by its absolute path is the same question
  abs="$top/$spec"; IN="${IN//"Approve spec ${abs}?"/"$qspec"}"; IN="${IN//"Approve spec ${abs//\//\\\\}?"/"$qspec"}"
fi
qsmoke="Smoke test for branch ${b}?"; qwork="Work type for branch ${b}?"; qquick="Quick fix for branch ${b}?"; qtask="Review each task on branch ${b}?"
v=".claude/reviews/$b.verdicts"; qproof="Ship branch ${b} with no test proved to catch the change?"
open=""; [[ "$IN" == *"Finding "* ]] && open="$(exloom_open_findings ".claude/reviews/$b.md" "$(exloom_review_tip)" 2>/dev/null)"
qfind="$(printf '%s\n' "$open" | awk -F'\t' -v b="$b" '$2!="" && !s[$2]++ {print "Finding " $2 " on branch " b "?"}')"
py='import json,os,sys
d=json.load(sys.stdin); qs=[q for q in os.environ["EXLOOM_QS"].split("\n") if q]; ti=d.get("tool_input") or {}
def known(t): return next((q for q in qs if t==q or t.startswith(q+" ")),None) if isinstance(t,str) else None
asked=[(known(x.get("question")),x["question"]) for x in ti.get("questions") or [] if known(x.get("question")) and not x.get("multiSelect")]
if not asked: sys.exit(0)
ev=d.get("hook_event_name","")
if ev=="PreToolUse" and ti.get("answers"): ev="PrefilledByAgent"
r=d.get("tool_response"); r=r.get("answers") or {} if isinstance(r,dict) else {}
print(ev)
for q,t in asked: print(q+"\t"+str(r.get(t,"")))'
jqf='($qs|split("\n")|map(select(length>0))) as $Q
| def known: . as $t | first($Q[] | select(. as $q | $t == $q or ($t | startswith($q + " ")))) // null;
  [.tool_input.questions[]? | select(((.multiSelect // false) | not) and (.question | type == "string")) | {t: .question, q: (.question | known)} | select(.q != null)] as $a
| if ($a|length)==0 then empty else
  (if .hook_event_name=="PreToolUse" and ((.tool_input.answers // {})|length>0) then "PrefilledByAgent" else .hook_event_name end),
  ($a[] as $x | $x.q + "\t" + ((.tool_response.answers[$x.t]? // "")|tostring)) end'
qs="$(printf '%s\n%s\n%s\n%s\n%s\n%s\n%s\n%s' "$qspec" "$qtest" "$qwork" "$qquick" "$qproof" "$qtask" "$qsmoke" "$qfind")"
if python3 -I -c '' >/dev/null 2>&1; then out="$(printf '%s' "$IN" | EXLOOM_QS="$qs" python3 -I -c "$py" 2>/dev/null)"
else out="$(printf '%s' "$IN" | jq -r --arg qs "$qs" "$jqf" 2>/dev/null)"; fi
[[ -n "$out" ]] || exit 0
ev="$(printf '%s\n' "$out" | sed -n 1p | tr -d '\r')"
# One pending file per dialog, so a second question in the same message cannot borrow its answer.
PEND="$v/person-input.$(exloom_json_field "$IN" tool_use_id | tr -cd 'A-Za-z0-9_' | cut -c1-64).pending"
case "$ev" in
  PrefilledByAgent) rm -f "$PEND"; exit 0 ;;
  PreToolUse)
    mkdir -p "$v" 2>/dev/null || exit 0
    { printf 'asked\t%s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    printf '%s\n' "$out" | sed 1d | cut -f1 | while IFS= read -r q; do
      if [[ "$q" == "$qspec" ]]; then printf 'spec\t%s\n' "$(exloom_spec_fingerprint "$spec")"
      elif [[ "$q" == "$qtest" ]]; then printf 'test\t%s\n' "$(exloom_test_command_id disk)"
      elif [[ "$q" == "$qproof" ]]; then printf 'proof\t%s\n' "$(sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p' "$v/proof.json" 2>/dev/null | tail -1)"
      elif [[ "$q" == Finding\ * ]]; then c="${q#Finding }"; c="${c%% on branch *}"
        printf '%s\n' "$open" | awk -F'\t' -v c="$c" '$2==c {print "finding\t" c "\t" $3}'
      else printf 'ask\t%s\n' "$q"; fi
    done; } > "$PEND" 2>/dev/null
    # The dialog can hide the agent's last message, so the person is told where the spec is.
    [[ -n "$qspec" ]] && printf '%s\n' "$out" | sed 1d | cut -f1 | grep -qxF "$qspec" \
      && printf '{"systemMessage":"exloom: the spec to approve is %s"}\n' "$(printf '%s/%s' "$top" "$spec" | sed 's/[\\"]/\\&/g')"
    exit 0 ;;
  PostToolUse) ;;
  *) exit 0 ;;
esac
_exloom_mark_spec_approved() {   # a draft spec inside the repository, not a link, gets status: approved
  local f="$1" d t; [[ -f "$f" && ! -L "$f" && "$f" != /* && "$f" != *..* ]] || return 0
  d="$(cd "$(dirname "$f")" 2>/dev/null && pwd -P)"; case "$d/" in "$(pwd -P)/"*) ;; *) return 0 ;; esac
  t="$(mktemp "$(dirname "$f")/.exloom-tmp.XXXXXX")" || return 0
  awk 'NR==1 && /^---[ \t\r]*$/ {fm=1; print; next} fm && /^---[ \t\r]*$/ {fm=0}
       fm && !done && /^status:[ \t]*draft/ {sub(/draft/, "approved"); done=1} {print}' "$f" > "$t" 2>/dev/null \
    && ! cmp -s "$f" "$t" && chmod "$(stat -c %a "$f" 2>/dev/null || stat -f %Lp "$f")" "$t" 2>/dev/null && mv -f "$t" "$f"
  rm -f "$t"
}
pend="$(tr -d '\r' < "$PEND" 2>/dev/null)"; rm -f "$PEND"
[[ -n "$pend" ]] || exit 0
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; fk="$(exloom_branch_identity HEAD)"
asked="$(printf '%s\n' "$pend" | sed -n 's/^asked\t\([0-9T:Z-]*\)$/\1/p' | head -1)"; asked="${asked:-$now}"
printf '%s\n' "$out" | sed 1d | tr -d '\r' | while IFS=$'\t' read -r q a; do
  a="${a% (Recommended)}"
  if [[ -n "$qspec" && "$q" == "$qspec" ]]; then
    h="$(exloom_spec_fingerprint "$spec")" || continue
    [[ "$a" == Approve ]] && printf '%s\n' "$pend" | grep -qxF "spec	$h" || continue
    printf '{"check":"person-input","spec":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$h" "$fk" "$asked" "$now"
    _exloom_mark_spec_approved "$spec"
  elif [[ -n "$qtest" && "$q" == "$qtest" ]]; then
    h="$(exloom_test_command_id disk)"; [[ -n "$h" ]] || continue
    [[ "$a" == Yes ]] && printf '%s\n' "$pend" | grep -qxF "test	$h" \
      && printf '{"check":"person-choice","key":"test-command","answer":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$h" "$fk" "$asked" "$now"
  elif [[ "$q" == "$qproof" ]]; then
    h="$(sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p' "$v/proof.json" 2>/dev/null | tail -1)"
    [[ "$a" == Yes && -n "$h" ]] && printf '%s\n' "$pend" | grep -qxF "proof	$h" \
      && printf '{"check":"person-choice","key":"unproved","answer":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$h" "$fk" "$asked" "$now"
  elif [[ "$q" == Finding\ * ]]; then
    c="${q#Finding }"; c="${c%% on branch *}"
    case "$a" in "Fix again") w=fix ;; "Accept: not a real problem") w=accept ;; "Accept: fix later, with a ticket") w=ticket ;; *) continue ;; esac
    printf '%s\n' "$pend" | awk -F'\t' -v c="$c" '$1=="finding" && $2==c {print $3}' | while IFS= read -r fp; do
      printf '{"check":"person-choice","key":"finding","answer":"%s","finding":"%s","cite":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$w" "$fp" "$c" "$fk" "$asked" "$now"
    done
  elif printf '%s\n' "$pend" | grep -qxF "ask	$q"; then
    case "$q|$a" in
      "$qwork|New feature"|"$qwork|Bug fix"|"$qwork|Change to existing code")
        printf '{"check":"person-choice","key":"work-type","answer":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$a" "$fk" "$asked" "$now" ;;
      "$qquick|Yes"|"$qquick|No")
        printf '{"check":"person-choice","key":"quick-fix","answer":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$a" "$fk" "$asked" "$now" ;;
      "$qsmoke|Run it"|"$qsmoke|Waive it")
        printf '{"check":"person-choice","key":"smoke","answer":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$a" "$fk" "$asked" "$now" ;;
      "$qtask|Yes"|"$qtask|No")
        printf '{"check":"person-choice","key":"task-review","answer":"%s","branch":"%s","asked":"%s","at":"%s"}\n' "$a" "$fk" "$asked" "$now" ;;
    esac
  fi
done >> "$v/person-input.jsonl" 2>/dev/null
( exloom_sync_receipts "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" )
exit 0
