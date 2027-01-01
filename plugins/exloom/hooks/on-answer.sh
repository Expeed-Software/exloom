#!/usr/bin/env bash
set -u
XL_IN=""; if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' XL_IN || true; fi
[[ "$XL_IN" == *"Approve brief "* || "$XL_IN" == *"Push branch "* ]] || exit 0
_d="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d=.
. "$_d/lib.sh" 2>/dev/null || exit 0
cwd="$(xl_in cwd)"; [[ -n "$cwd" && -d "$cwd" ]] && cd "$cwd" 2>/dev/null
top="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$top" 2>/dev/null || exit 0
g="$(git rev-parse --git-common-dir 2>/dev/null)" || exit 0
ev="$(xl_in hook_event_name)"
pend="$g/exloom/asked.$(xl_in tool_use_id | tr -cd 'A-Za-z0-9_' | cut -c1-64)"

questions() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$XL_IN" | jq -r '. as $d | .tool_input.questions[]? | select((.question|type)=="string" and ((.multiSelect // false)|not)) | .question as $q | [$q, (($d.tool_response.answers // {})[$q] // "" | tostring)] | join("\t")' 2>/dev/null | tr -d '\r'
  else
    printf '%s' "$XL_IN" | python3 -I -c 'import json,sys
d=json.load(sys.stdin); r=d.get("tool_response"); a=(r.get("answers") or {}) if isinstance(r,dict) else {}
for q in (d.get("tool_input") or {}).get("questions") or []:
    t=q.get("question")
    if isinstance(t,str) and not q.get("multiSelect"): print(t+"\t"+str(a.get(t,"")))' 2>/dev/null
  fi
}

about() {
  local q="$1" b w p t h found=""
  if [[ "$q" == "Approve brief "*"?" ]]; then
    p="${q#Approve brief }"; p="${p%\?}"
    while IFS=$'\t' read -r w b; do
      ( cd "$w" 2>/dev/null && [[ -f "$p" && "$(xl_record "$b" disk | xl_rows brief path | tail -1)" == "$p" ]] ) || continue
      [[ "$b" == "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" ]] && { found="$w"$'\t'"$b"$'\n'; break; }
      found+="$w"$'\t'"$b"$'\n'
    done < <(git worktree list --porcelain 2>/dev/null | tr -d '\r' | awk '/^worktree /{w=substr($0,10)} /^branch refs\/heads\//{print w "\t" substr($0,19)}')
    [[ "$(printf '%s' "$found" | wc -l)" -eq 1 ]] || return 1
    IFS=$'\t' read -r w b <<< "$found"
    [[ ! -f "$p" || "$(git hash-object -- "$p")" == "$(git -C "$w" hash-object -- "$p" 2>/dev/null)" ]] \
      || { h="$(git symbolic-ref --short -q HEAD)" && exloom_is_protected_branch "$h"; } || return 1
    printf 'brief\t%s\t%s\t%s\t%s\n' "$b" "$w" "$p" "$(git -C "$w" hash-object -- "$p" 2>/dev/null)"
  elif [[ "$q" == "Push branch "*" although "*"?" ]]; then
    b="${q#Push branch }"; b="${b%% although *}"; t="${q#* although }"; t="${t%\?}"
    w="$(xl_worktree_of "$b")"; [[ -n "$w" ]] || return 1
    ( cd "$w" 2>/dev/null && xl_open "$b" HEAD disk | grep -qxF -- "$t" ) || return 1
    printf 'open\t%s\t%s\t%s\t%s\n' "$b" "$w" "$t" "$(git -C "$w" rev-parse HEAD 2>/dev/null)"
  else return 1; fi
}

case "$ev" in
  PreToolUse)
    filled="$(xl_in tool_input.answers)"
    out=""
    while IFS=$'\t' read -r q _; do
      [[ "$q" == "Approve brief "* || "$q" == "Push branch "* ]] || continue
      a="$(about "$q")" || {
        echo "exloom: ask exactly 'Approve brief <path>?' for the brief this branch names, from the folder it is in, or 'Push branch <branch> although <what is open>?' with the text exloom's status prints, and nothing after it. Put the explanation in your message before the question." >&2
        exit 2; }
      out+="$a"$'\n'
    done < <(questions)
    [[ -n "$out" && ( -z "$filled" || "$filled" == "{}" ) ]] || exit 0
    xl_no_person && exit 0
    mkdir -p "$g/exloom" 2>/dev/null && printf '%s' "$out" > "$pend"
    exit 0 ;;
  PostToolUse) ;;
  *) exit 0 ;;
esac

[[ -f "$pend" ]] || exit 0
asked="$(tr -d '\r' < "$pend")"; rm -f "$pend"
who="$(xl_who)"
while IFS=$'\t' read -r q ans; do
  ans="${ans% (Recommended)}"
  a="$(about "$q")" || continue
  printf '%s\n' "$asked" | grep -qxF -- "$a" || continue
  IFS=$'\t' read -r kind b w x y <<< "$a"
  case "$kind|$ans" in
    "brief|Approve") ( cd "$w" && xl_append "$b" fact approval brief "$x" print "$y" by "${who:-a person}" ) ;;
    "open|Yes")      ( cd "$w" && xl_append "$b" fact accepted what "$x" head "$y" by "${who:-a person}" ) ;;
  esac
done < <(questions)
exit 0
