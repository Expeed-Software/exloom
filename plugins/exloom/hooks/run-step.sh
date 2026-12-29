#!/usr/bin/env bash
# exloom — PreToolUse(StructuredOutput). A step of the exloom:run script returns what this hook
# fills in, never what the agent wrote: the next step, the verdict record, the commit. It records what the tester reports.
# The agent's identity comes from Claude Code, so an agent cannot choose which step it is.
set -u
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
[[ "$IN" == *exloom:* ]] || exit 0
_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_DIR" == "${BASH_SOURCE[0]}" ]] && _DIR=.
case "$_DIR" in /*|[A-Za-z]:*) ;; *) _DIR="$PWD/$_DIR" ;; esac
# shellcheck source=/dev/null
. "$_DIR/lib.sh" 2>/dev/null || exit 0
AT="$(exloom_json_field "$IN" agent_type)"; AID="$(exloom_json_field "$IN" agent_id | tr -cd 'A-Za-z0-9_-')"
case "$AT" in
  exloom:step-next|exloom:tester|exloom:step-commit|exloom:step-end|exloom:builder|exloom:planner|exloom:fixer|exloom:l1-reviewer|exloom:adversarial-reviewer|exloom:security-auditor) ;;
  *) exit 0 ;;
esac
TRUSTED=0; JOB="$(exloom_agent_root "$IN")" && TRUSTED=1
[[ -n "$JOB" ]] && { cd "$JOB" 2>/dev/null || exit 0; }
top="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$top" 2>/dev/null || exit 0
B="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"; [[ -n "$B" && "$B" != HEAD ]] || exit 0
CL=".claude/reviews/$B.md"; V="$(exloom_verdict_dir "$CL")"; ROOT="${_DIR%/hooks}"

_js() { printf '%s' "${1:-}" | LC_ALL=C tr -d '\000-\010\013-\037' | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' -e 's/\t/ /g' | awk 'NR>1{printf "\\n"} {printf "%s", $0}'; }
_deny() { printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\n' "$(_js "$1")"; exit 0; }
_fill() {   # an answer that is not valid JSON is refused, never left for the agent's own to stand
  local p t=(jq -es 'length==1')   # the first tool that runs decides: jq accepts what python refuses
  for p in python3 python; do "$p" -I -c '' >/dev/null 2>&1 && { t=("$p" -I -X utf8 -c 'import json,sys; json.load(sys.stdin)'); break; }; done
  printf '%s' "$1" | "${t[@]}" >/dev/null 2>&1 || _deny "exloom could not build this step's answer"
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","updatedInput":%s}}\n' "$1"; exit 0; }
_in() {   # <field of tool_input>: a string or number, else empty
  if command -v jq >/dev/null 2>&1; then printf '%s' "$IN" | jq -r --arg k "$1" '.tool_input[$k] // empty | if type=="string" or type=="number" then tostring else empty end' 2>/dev/null | tr -d '\r'
  else printf '%s' "$IN" | K="$1" python3 -I -c 'import json,os,sys
v=(json.load(sys.stdin).get("tool_input") or {}).get(os.environ["K"])
print(v if isinstance(v,(str,int)) and not isinstance(v,bool) else "")' 2>/dev/null | tr -d '\r'; fi
}
_bool() {   # <field of tool_input>: true only when it is the boolean true
  if command -v jq >/dev/null 2>&1; then printf '%s' "$IN" | jq -r --arg k "$1" '.tool_input[$k] == true' 2>/dev/null | tr -d '\r'
  else printf '%s' "$IN" | K="$1" python3 -I -c 'import json,os,sys
print("true" if (json.load(sys.stdin).get("tool_input") or {}).get(os.environ["K"]) is True else "false")' 2>/dev/null | tr -d '\r'; fi
}
_proof_is_next() { [[ -f "$CL" && "$(exloom_guarantees "$CL" "$(exloom_review_tip)" 2>/dev/null | awk -F'\t' '$1=="G3"{print $4}')" == proof ]]; }
_findings() {   # tool_input.findings as "SEVERITY<TAB>SCOPE<TAB>cite<TAB>reason", tabs and line ends inside a field made spaces
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$IN" | jq -r '.tool_input.findings // [] | .[] | select(type=="object") | [.severity,.scope,.cite,.reason] | map((. // "")|tostring|gsub("[\t\r\n]";" ")) | join("\t")' 2>/dev/null | tr -d '\r'
  else printf '%s' "$IN" | python3 -I -c 'import json,re,sys
for f in (json.load(sys.stdin).get("tool_input") or {}).get("findings") or []:
    if isinstance(f,dict): print("\t".join(re.sub(r"[\t\r\n]"," ",str(f.get(k) or "")) for k in ("severity","scope","cite","reason")))' 2>/dev/null | tr -d '\r'; fi
}
_trusted() { [[ $TRUSTED -eq 1 ]]; }   # this agent belongs to a run started from the shipped script

_next_json() {   # <tasks the run passed over>: the next step, as the run reads it
  _exloom_next_step_core "$B" 2>/dev/null; step="${_EXLOOM_STEP:-blocked}"   # in this shell: what it read is reused below
  tip="$(exloom_review_tip 2>/dev/null)"; head="$(git rev-parse HEAD)"; base="$(exloom_fork_point HEAD 2>/dev/null)"
  spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' "$CL" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
  plan="$(sed -n 's/^\*\*Plan:\*\*[[:space:]]*//p' "$CL" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
  task=""; title=""; treview=false; revs=""; finds=""; reason=""; round=0; asked=""; skip=",${1:-},"
  if [[ -f "$CL" ]]; then
    asked="$(tr -d '\r' < "$CL" | exloom_asked | cut -c1-500 | head -20)"
    exloom_task_review "$CL" "$tip" 2>/dev/null && treview=true
    round="$(exloom_round_count "$CL" "$tip" 2>/dev/null)"; [[ "$round" =~ ^[0-9]+$ ]] || round=0
    reason="$(exloom_guarantees "$CL" "$tip" 2>/dev/null | awk -F'\t' '$2=="not met"{printf "%s%s", (n++?"; ":""), $3}')"
  fi
  if [[ "$step" == build && -n "$plan" && "$plan" != none && -f "$plan" ]]; then
    donelist="$(exloom_done_tasks "$B" "$plan")"
    while IFS= read -r line; do
      id="$(printf '%s' "$line" | sed -nE 's/^### Task ([0-9][0-9A-Za-z.-]*).*/\1/p')"; id="${id%.}"; id="${id%:}"
      [[ -n "$id" ]] || continue
      { printf '%s\n' "$donelist" | grep -qxF -- "$id" || [[ "$skip" == *",$id,"* ]]; } && continue   # done, or the run could not build it and says so at the end
      task="$id"; title="$(printf '%s' "$line" | sed -E 's/^### Task [0-9][0-9A-Za-z.-]*[[:space:]:.—-]*//')"; break
    done < <(tr -d '\r' < "$plan" | grep -E '^### Task [0-9]')
  fi
  if [[ "$step" == review ]]; then
    while IFS=$'\t' read -r a m f; do [[ -n "$a" ]] || continue
      pj=""; [[ "$a|$m" == l1-reviewer\|full ]] && while IFS= read -r p; do IFS=$'\t' read -ra fs <<< "$p"; q=""
        for x in "${fs[@]}"; do q="${q:+$q,}\"$(_js "$x")\""; done; pj="${pj:+$pj,}[$q]"; done < <(exloom_review_parts "$base" "$tip")
      revs="${revs:+$revs,}{\"agent\":\"$a\",\"mode\":\"$m\",\"from\":\"$f\",\"parts\":[$pj]}"
    done < <(exloom_review_plan "$CL" "$tip" 2>/dev/null)
  fi
  if [[ "$step" == review || "$step" == fix || "$step" == accept ]]; then
    while IFS=$'\t' read -r a c fp sev why k; do [[ -n "$c" ]] || continue
      [[ "$step" == accept || "$k" != ask ]] || continue
      finds="${finds:+$finds,}{\"agent\":\"$a\",\"cite\":\"$(_js "$c")\",\"severity\":\"$sev\",\"reason\":\"$(_js "$why")\"}"
    done < <(exloom_open_findings "$CL" "$tip" 2>/dev/null)
  fi
  suite=false; [[ "$step" == review || "$step" == fix ]] && exloom_guarantees "$CL" "$tip" 2>/dev/null | grep -qE $'^G3\tnot met\t.*\ttests$' && suite=true
  printf '%s' "{\"step\":\"$step\",\"branch\":\"$(_js "$B")\",\"head\":\"$head\",\"base\":\"$base\",\"root\":\"$(_js "$ROOT")\",\"folder\":\"$(_js "$JOB")\",\"spec\":\"$(_js "$spec")\",\"plan\":\"$(_js "$plan")\",\"work_type\":\"$(exloom_work_type "$CL" "$tip" 0)\",\"task\":\"$(_js "$task")\",\"task_title\":\"$(_js "$title")\",\"task_review\":$treview,\"round\":$round,\"reason\":\"$(_js "$reason")\",\"instructions\":\"$(_js "$asked")\",\"reviewers\":[$revs],\"findings\":[$finds],\"suite\":$suite}"
}

case "$AT" in
exloom:step-next)
  _trusted && _proof_is_next && exloom_proof_undo "$(exloom_fork_point HEAD 2>/dev/null)"
  _fill "$(_next_json "$(_in task | tr -cd '0-9A-Za-z.,-')")"
  ;;
exloom:tester)
  [[ "$(_in kind)" == proof ]] && _trusted && _proof_is_next && exloom_proof_undo "$(exloom_fork_point HEAD 2>/dev/null)"
  git diff --quiet HEAD -- . ':(exclude).claude/reviews' 2>/dev/null || _deny "Tracked files differ from the commit: $(git diff --name-only HEAD -- . ':(exclude).claude/reviews' | head -5 | tr '\n' ' '). Put each back as the commit has it, then return the structured output again."
  ok=false; [[ "$(_bool passed)" == true ]] && ok=true; kind="$(_in kind | tr -cd 'a-z')"; proof="$(_in proof | tr -cd 'A-Z_')"; rec=false
  out="$(_in output | tail -40 | cut -c1-400)"; cmd="$(_in command | tr -cd 'A-Za-z0-9 ._:/@=+,-' | cut -c1-200)"
  if _trusted && [[ -f "$CL" ]] && mkdir -p "$V" 2>/dev/null; then
    h="$(git rev-parse HEAD)"; now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    case "$kind" in
      full) [[ -n "$cmd" ]] || _deny "A full run names the command that ran."
        printf '%s\n' "$out" > "$V/tests.out"; rec=true
        prev="$(grep -F '"check":"tests"' "$V/tests.json" 2>/dev/null | tail -1)"; re=""   # a pass of code whose last run failed is a second run, and stays one
        [[ $ok == true ]] && [[ "$prev" == *'"exit":1,'* || "$prev" == *'"retried":true'* ]] && _exloom_same_tree "$(printf '%s' "$prev" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')" "$h" && re=',"retried":true'
        printf '{"check":"tests","head":"%s","cmd":"%s","exit":%s,"output":"tests.out","at":"%s","left":"%s"%s}\n' "$h" "$cmd" "$([[ $ok == true ]] && echo 0 || echo 1)" "$now" "$(_exloom_left_prints "$V")" "$re" >> "$V/tests.json" ;;
      proof) case "$proof" in PROVED|NOT_PROVED|NOT_TESTABLE|NOT_RUNNABLE) ;; *) _deny "proof must be PROVED, NOT_PROVED, NOT_TESTABLE or NOT_RUNNABLE" ;; esac; rec=true
        printf '{"check":"proof","result":"%s","head":"%s","base":"%s","reason":"%s","at":"%s"}\n' "$proof" "$h" "$(exloom_fork_point HEAD 2>/dev/null)" "$(_in reason | tr -cd 'A-Za-z0-9 ._:/@=+,()-' | cut -c1-300)" "$now" >> "$V/proof.json" ;;
    esac
    [[ $rec == true ]] && exloom_sync_receipts "$B"
  fi
  _fill "{\"passed\":$ok,\"kind\":\"$kind\",\"command\":\"$(_js "$cmd")\",\"output\":\"$(_js "$out")\",\"proof\":\"$proof\",\"recorded\":$rec,\"next\":$(_next_json)}"
  ;;
exloom:step-end)   # how the run ended, where a session that waits for it reads it
  st="$(_in status | tr -cd 'a-z')"; gd="$(git rev-parse --absolute-git-dir 2>/dev/null)"
  case "$st" in ready) [[ "$(exloom_next_step "$B" 2>/dev/null)" == push ]] || st=stuck ;; person|stuck) ;; *) st=stuck ;; esac
  if _trusted && [[ -n "$gd" ]] && mkdir -p "$gd/exloom" 2>/dev/null; then
    printf '%s\t%s\t%s\n' "$st" "$(_in step | tr -cd 'a-z-')" "$(_in reason | tr '\t\r\n' '   ' | sed 's/ *$//' | cut -c1-400)" > "$gd/exloom/run-end"
    if [[ "$st" != ready && -f "$CL" ]]; then   # a ready branch was reported and committed already; the others say where they stand
      exloom_render_report "$B" >/dev/null 2>&1
      git add -- ':/.claude/reviews' ':(top,exclude,glob).claude/reviews/**/*.pending' 2>/dev/null && git commit -q -m "chore(review): record where $B stands" -- ':/.claude/reviews' >/dev/null 2>&1
    fi
  fi
  _fill "{\"status\":\"$st\"}"
  ;;
exloom:step-commit)
  [[ -f "$CL" ]] || _fill '{"committed":false,"note":"no checklist on this branch"}'
  _exloom_next_step_core "$B" 2>/dev/null; [[ "$_EXLOOM_STEP" == push ]] && exloom_render_report "$B" >/dev/null 2>&1
  note="nothing to commit"
  if [[ -n "$(git status --porcelain -- ':/.claude/reviews' 2>/dev/null)" ]]; then
    git add -- ':/.claude/reviews' ':(top,exclude,glob).claude/reviews/**/*.pending' 2>/dev/null \
      && git commit -q -m "chore(review): record the review of $B" -- ':/.claude/reviews' >/dev/null 2>&1 \
      && note="committed .claude/reviews" || note="could not commit .claude/reviews"
  fi
  unset _EXLOOM_TIPC _EXLOOM_G_KEY _EXLOOM_RISK_KEY; _exloom_next_step_core "$B" 2>/dev/null; next="$_EXLOOM_STEP"   # computed here once, so what follows reuses it
  _fill "{\"committed\":true,\"note\":\"$note\",\"step\":\"$next\",\"head\":\"$(git rev-parse HEAD)\",\"status\":\"$(_js "$(exloom_status_line "$B" "$next" 2>/dev/null)")\",\"summary\":\"$(_js "$(exloom_branch_summary "$B" 2>/dev/null)")\",\"next\":$(_next_json)}"
  ;;
exloom:planner)
  plan="$(_in plan | tr -d '\r' | tr '\\' '/')"; plan="${plan#./}"; status="$(_in status)"; rec=false
  if [[ "$status" == done && -f "$CL" && "$plan" =~ ^[A-Za-z0-9_][A-Za-z0-9_./-]*\.md$ && "$plan" != *..* && -f "$plan" ]] \
     && _trusted && git cat-file -e "HEAD:$plan" 2>/dev/null; then
    tmp="$(mktemp)" && awk -v p="$plan" '!d && /^\*\*Plan:\*\*/ {print "**Plan:** " p; d=1; next} {print}' "$CL" > "$tmp" && cat "$tmp" > "$CL"; rm -f "$tmp"
    git add -- "$CL" 2>/dev/null && git commit -q -m "chore(review): record the plan for $B" -- "$CL" >/dev/null 2>&1 && rec=true
  fi
  _fill "{\"plan\":\"$(_js "$plan")\",\"status\":\"$(_js "$status")\",\"note\":\"$(_js "$(_in note | cut -c1-600)")\",\"recorded\":$rec}"
  ;;
exloom:fixer)   # each pass of the whole-branch fixer is a round, whether or not it changed anything
  _trusted && printf '{"agent":"fixer","key":"final","kind":"fix","tool_use_id":"%s","dispatch_head":"%s","at":"%s"}\n' "$AID" "$(git rev-parse HEAD)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$V/dispatches.jsonl"
  _fill "{\"status\":\"$(_js "$(_in status)")\",\"note\":\"$(_js "$(_in note | cut -c1-600)")\"}"
  ;;
exloom:builder)
  task="$(_in task | tr -cd '0-9A-Za-z.-')"; status="$(_in status)"; rec=false
  # Only the commit-work step proposes files to leave out, and a person decides: an answer that names a task proposes none.
  _EXLOOM_LEFT=""; gen="$(_in generated)"
  [[ -n "$gen" && -z "$task" ]] && _trusted && [[ "$(exloom_next_step "$B" 2>/dev/null)" == commit-work ]] && exloom_propose_left_out "$CL" "$gen"
  if [[ "$status" == done && "$task" =~ ^[0-9] ]] && _trusted && ! exloom_work_is_dirty; then
    f=".claude/reviews/$B.tasks"; h="plan $(sed -n 's/^\*\*Plan:\*\*[[:space:]]*//p' "$CL" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
    first="$(head -1 "$f" 2>/dev/null | tr -d '\r')"
    if [[ "$first" == plan\ * && "$first" != "$h" ]]; then printf '%s\n' "$h" > "$f"
    elif [[ "$first" != "$h" ]]; then { printf '%s\n' "$h"; cat "$f" 2>/dev/null; true; } > "$f.new" && mv "$f.new" "$f"; fi
    grep -qxF -- "$task" "$f" 2>/dev/null || printf '%s\n' "$task" >> "$f"
    rec=true
  fi
  _fill "{\"task\":\"$task\",\"status\":\"$(_js "$status")\",\"note\":\"$(_js "$(_in note | cut -c1-600)")\",\"commit\":\"$(git rev-parse HEAD)\",\"recorded\":$rec,\"generated\":\"$(_js "$_EXLOOM_LEFT")\",\"next\":$([[ -n "$task" ]] && echo null || _next_json)}"
  ;;
*)
  agent="${AT#exloom:}"; verdict="$(_in verdict)"; head="$(_in head)"; mode="$(_in mode)"; from="$(_in from)"
  task="$(_in task | tr -cd '0-9A-Za-z.-')"; part="$(_in part | tr -cd '0-9/')"; rn="$(_in round_needed)"; report="$(_in report | cut -c1-4000)"
  case "$verdict" in APPROVED|REJECTED) ;; *) _deny "verdict must be APPROVED or REJECTED" ;; esac
  [[ "$rn" == YES || "$rn" == NO ]] || rn="$([[ "$verdict" == REJECTED ]] && echo YES || echo NO)"
  fj="$(_findings | awk -F'\t' '{gsub(/[\\"]/,""); printf "%s{\"severity\":\"%s\",\"scope\":\"%s\",\"cite\":\"%s\",\"reason\":\"%s\"}", (NR>1?",":""), $1,$2,$3,$4}')"
  _back() { _fill "{\"verdict\":\"$1\",\"round_needed\":\"$rn\",\"head\":\"$(_js "$head")\",\"mode\":\"$(_js "$mode")\",\"from\":\"$(_js "$from")\",\"task\":\"$task\",\"findings\":[$fj],\"report\":\"$(_js "$report")\",\"recorded\":$2,\"note\":\"$(_js "$3")\"}"; }
  exloom_gate_active "$B" || _back "$verdict" false "exloom does not gate this branch"
  _trusted || _back "$verdict" false "not recorded: a verdict counts only from the exloom:run script"
  mkdir -p "$V" 2>/dev/null || _back "$verdict" false "cannot create $V"
  # Which record a verdict goes to follows from where the branch stands, never from the reviewer's own word.
  if [[ -n "$task" ]]; then exloom_task_review "$CL" "$(exloom_review_tip)" || _back "$verdict" false "not recorded: this branch has no review per task"
  else case "$(exloom_next_step "$B" 2>/dev/null | head -1 | cut -f1)" in
    review|fix|accept|push) ;;
    commit-work) git diff --quiet HEAD 2>/dev/null || _back "$verdict" false "not recorded: the whole branch is reviewed after it is built and tested" ;;   # only untracked files: the code reviewed is HEAD
    *) _back "$verdict" false "not recorded: the whole branch is reviewed after it is built and tested" ;; esac
  fi
  [[ "$mode" != verify || -n "$task" ]] || exloom_review_plan "$CL" "$(exloom_review_tip)" 2>/dev/null | grep -qxF "$agent"$'\t'verify$'\t'"$from" \
    || _deny "This review was dispatched as a full review. Return mode full."
  if [[ "$mode" == verify && -n "$from" && -z "$task" ]]; then
    gd="$(git rev-parse --absolute-git-dir 2>/dev/null)"; full="$(git rev-parse --verify -q "${from}^{commit}" 2>/dev/null)"
    missing="$(grep -F "\"head\":\"${full:-none}\"" "$V/$agent.findings.jsonl" 2>/dev/null | grep -F '"scope":"IN-SCOPE"' | grep -vF '"severity":"LOW"' \
      | sed -n 's/.*"cite":"\([^"]*\)".*/\1/p' | sort -u | grep -vxFf <(_findings | cut -f3; echo) | tr '\n' ' ')"
    if [[ -n "${missing// /}" && -n "$gd" && ! -e "$gd/exloom/asked-$AID" ]]; then
      mkdir -p "$gd/exloom" 2>/dev/null && : > "$gd/exloom/asked-$AID"
      _deny "A verify pass returns every earlier finding with its cite exactly as it was given, even when the line has moved. Missing: ${missing}. Return each with scope ADDRESSED, or IN-SCOPE if it is still open, and return the structured output again."
    fi
  fi
  key=final; [[ -n "$task" ]] && key="task:$task"
  printf '{"agent":"%s","key":"%s","kind":"%s","tool_use_id":"%s","dispatch_head":"%s","prompt_hash":"","at":"%s"}\n' \
    "$agent" "$key" "$([[ "$mode" == verify ]] && echo verify || echo review)" "$AID" "$(git rev-parse HEAD)" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$V/dispatches.jsonl"
  tsv="$(mktemp)" || _back "$verdict" false "no temporary file"
  _findings > "$tsv"
  set -- --agent "$agent" --verdict "$verdict" --head "${head:-HEAD}" --round-needed "$rn"
  [[ -s "$tsv" ]] && set -- "$@" --findings "$tsv"
  [[ -n "$task" ]] && set -- "$@" --task "$task"
  if [[ "$agent" == l1-reviewer && -z "$task" && "$mode" != verify ]]; then
    np="$(exloom_review_parts "$(exloom_fork_point "$head")" "$head" | grep -c .)"
    [[ $np -eq 0 && -z "$part" ]] || [[ "$part" =~ ^([1-9][0-9]*)/$np$ && ${BASH_REMATCH[1]} -le $np ]] \
      || _deny "This branch is reviewed in $np parts. Return the part the prompt named, as k/$np."
  fi
  [[ -n "$part" ]] && set -- "$@" --part "$part"
  [[ "$mode" == verify && -n "$from" ]] && set -- "$@" --mode verify --from "$from"
  msg="$(bash "$ROOT/scripts/record-verdict.sh" "$@" 2>&1 >/dev/null)"; rc=$?
  rm -f "$tsv"
  [[ $rc -eq 0 ]] || _deny "$(printf '%s' "$msg" | tail -3) Correct the structured output and return it again."
  rcpt="$V/$agent.json"; [[ -n "$task" ]] && rcpt="$V/$agent.tasks.json"
  rec="$(grep -F '"verdict":' "$rcpt" 2>/dev/null | tail -1 | sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p')"
  [[ -n "$report" ]] && printf '## %s%s at %s: %s\n\n%s\n\n' "${mode:-full}" "${task:+, task $task}" "$(printf '%s' "$head" | tr -cd 'a-f0-9' | cut -c1-12)" "${rec:-$verdict}" "$report" >> "$V/$agent.report.md"
  _back "${rec:-$verdict}" true "$(printf '%s' "$msg" | tail -2)"
  ;;
esac
exit 0
