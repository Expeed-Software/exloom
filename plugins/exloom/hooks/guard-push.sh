#!/usr/bin/env bash
# exloom: PreToolUse hook (push gate). Does nothing for a branch with no exloom record.
# Intercepts `git push`, `gh pr create` and the GitHub tools that publish, and blocks (exit 2)
# unless the three facts are on record for the code being pushed.

set -u
SCRIPT_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$SCRIPT_DIR" == "${BASH_SOURCE[0]}" ]] && SCRIPT_DIR=.
# shellcheck source=/dev/null
exloom_may_publish() {   # could this payload publish at all? quotes and backslashes out first
  local p="${1//\\\\\\n/}"; p="${p//\\/}"; p="${p//\"/}"; p="${p//\'/}"
  case "$p" in *[Pp][Uu][Ss][Hh]*|*send-pack*|*create*|*new*|*merge_pull_request*|*delete_file*) return 0 ;; esac
  return 1
}

# ---------- read hook input ----------
HOOK_INPUT=""
if [[ -p /dev/stdin || ! -t 0 ]]; then
  IFS= read -r -d '' HOOK_INPUT || true
fi

exloom_may_publish "$HOOK_INPUT" || exit 0
# shellcheck source=/dev/null
. "$SCRIPT_DIR/lib.sh"
# Claude Code says which folder the session's shell is in; the hook itself may be started elsewhere.
_cwd="$(exloom_json_field "$HOOK_INPUT" cwd)"; [[ -n "$_cwd" && -d "$_cwd" ]] && cd "$_cwd" 2>/dev/null

# ---------- which tool fired? ----------
TOOL="$(exloom_json_field "$HOOK_INPUT" tool_name)"
IS_PUBLISH=0
CMD_MATCH=""
case "$TOOL" in
  # The tool call IS the publish; there is no shell command to parse.
  mcp__github__*|mcp__plugin_github_github__*)
    case "${TOOL#mcp__*__}" in
      push_files|create_or_update_file|delete_file|create_pull_request|merge_pull_request) IS_PUBLISH=1 ;;
      *) exit 0 ;;
    esac ;;
  # An unreadable tool name is judged as a command, never let through.
  Bash|"") ;;
  *) exit 0 ;;
esac

_json_text() {   # a JSON string's text, for when no JSON parser is installed
  local s="$1" o="" c
  while [[ -n "$s" ]]; do
    case "$s" in
      '\n'*) o+=$'\n'; s="${s:2}" ;; '\t'*) o+=$'\t'; s="${s:2}" ;; '\r'*) s="${s:2}" ;;
      '\"'*) o+='"'; s="${s:2}" ;; '\\'*) o+='\'; s="${s:2}" ;; '\/'*) o+='/'; s="${s:2}" ;;
      '\'*) return 1 ;;
      *) c="${s%%\\*}"; o+="$c"; s="${s:${#c}}" ;;
    esac
  done
  printf '%s' "$o"
}

_PUBRE='(^|[^[:alnum:]_])git(\.exe)?["'"'"']?[[:space:]]+([^;&|]*[[:space:]=])?(push|send-pack)([[:space:];&|)]|$)|(^|[^[:alnum:]_])gh(\.exe)?["'"'"']?[[:space:]]+([^;&|]*[[:space:]])?(pr[[:space:]]+(create|new)|--push)([^[:alnum:]_-]|$)'
if [[ "$IS_PUBLISH" -eq 0 ]]; then
  # Treat as a Bash command; match git push / gh pr create. The command may
  # contain quotes, so the sed fallback (which truncates at the first quote) is
  # unsafe here — fall back to the RAW hook input instead.
  CMD=""
  if command -v jq >/dev/null 2>&1; then
    CMD="$(printf '%s' "$HOOK_INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null || true)"
  fi
  if [[ -z "$CMD" ]] && command -v python3 >/dev/null 2>&1; then
    CMD="$(printf '%s' "$HOOK_INPUT" | python3 -I -c 'import json,sys
try:
    d=json.load(sys.stdin)
    print((d.get("tool_input") or {}).get("command",""))
except Exception:
    print("")' 2>/dev/null || true)"
  fi
  if [[ -z "$CMD" ]]; then CMD="$(_json_text "$(printf '%s' "$HOOK_INPUT" | _exloom_sed_str command)")" || CMD=""; fi
  [[ -z "$CMD" ]] && CMD="$HOOK_INPUT"
  CMD_MATCH="${CMD//$'\n'/ }"; CMD_MATCH="${CMD_MATCH//$'\r'/ }"; CMD_MATCH="${CMD_MATCH//$'\t'/ }"
  # A publish is looked for one line at a time, with a continued line joined to the next and the quotes
  # and backslashes the shell would drop taken out; `git stash push` is not one.
  _d="${CMD//$'\\\n'/}"; [[ "$CMD" == "$HOOK_INPUT" ]] && { _d="${_d//\\\\\\n/}"; _d="${_d//\\n/$'\n'}"; }
  _d="${_d//\$\{IFS\}/ }"; _d="${_d//\$IFS/ }"; _d="${_d//$'\t'/ }"; _d="${_d//\\/}"; _d="${_d//\"/}"; _d="${_d//\'/}"
  if printf '%s\n' "$_d" | sed -E 's/(^|[^[:alnum:]_])git[[:space:]]+stash[[:space:]]+push/\1git stash save/g' | grep -aEiq "$_PUBRE"; then
    IS_PUBLISH=1
  fi
fi

[[ "$IS_PUBLISH" -eq 0 ]] && exit 0

# exloom judges a push before it runs, so nothing else may run in the same command: a push is
# `git push <plain words>` and a pull request is `gh pr create` with literal text, and no more.
HEADS=""; REFUSE=""
_PLAIN='[A-Za-z0-9_./:@+=~^,-]+'
_TAIL='([[:space:]]+2>&1)?([[:space:]]*\|[[:space:]]*(tail|head|cat)([[:space:]]+-[A-Za-z0-9]+|[[:space:]]+[0-9]+)*)?[[:space:]]*'
if [[ -n "${CMD:-}" ]]; then
  _lit=$'\001'; _nl=$'\002'; _ok=1; _out=""; _lits=""
  # A quoted single word is the word itself to the shell; longer quoted text becomes one mark.
  _word() { if [[ -z "$_s" || "$_s" =~ ^${_PLAIN}$ ]]; then _out+="$_s"; else _out+="$_lit"; fi; }
  if [[ "$CMD" == "$HOOK_INPUT" || "$CMD" == *"$_lit"* || "$CMD" == *"$_nl"* ]]; then _ok=0
  else
    # Read as the shell reads it, left to right: literal text (a quoted string with nothing to expand,
    # a here-document with a quoted tag) becomes one mark. Anything the scan cannot place ends it.
    _t="$(printf '%s' "$CMD" | tr -d '\r' | tr '\n' '\002')"; while [[ "$_t" == *"$_nl" ]]; do _t="${_t%"$_nl"}"; done
    _hre='^"\$\(cat <<'"'"'([A-Za-z_]+)'"'"$'\002'
    _i=0; _n=${#_t}
    while (( _ok && _i < _n )); do
      case "${_t:_i:1}" in
        "'") _r="${_t:_i+1}"; [[ "$_r" == *"'"* ]] || { _ok=0; break; }
             _s="${_r%%"'"*}"; _lits+="$_s"$'\n'; _word; _i=$(( _i + ${#_s} + 2 )) ;;
        '"') _r="${_t:_i}"
             if [[ "$_r" =~ $_hre ]]; then
               _dl="${BASH_REMATCH[1]}"; _rest="$_nl${_r#"${BASH_REMATCH[0]}"}"
               [[ "$_rest" == *"$_nl$_dl$_nl"* ]] || { _ok=0; break; }
               _after="${_rest#*"$_nl$_dl$_nl"}"; [[ "$_after" == ')"'* ]] || { _ok=0; break; }
               _out+="$_lit"; _i=$(( _n - ${#_after} + 2 ))
             else
               _r="${_r:1}"; [[ "$_r" == *'"'* ]] || { _ok=0; break; }
               _s="${_r%%'"'*}"; [[ "$_s" == *'$'* || "$_s" == *'`'* || "$_s" == *'\'* ]] && { _ok=0; break; }
               _lits+="$_s"$'\n'; _word; _i=$(( _i + ${#_s} + 2 ))
             fi ;;
        *)   _s="${_t:_i}"; _s="${_s%%[\'\"]*}"; _out+="$_s"; _i=$(( _i + ${#_s} )) ;;
      esac
    done
  fi
  [[ "$_out" == *\\* || "$_out" == *IFS* || "$_out" =~ [^[:space:]=\($_nl]$_lit|$_lit[^[:space:]\;\&\|\)$_nl] ]] && _ok=0
  _BOOL='(--draft|-d|--fill|-f|--fill-first|--fill-verbose|--web|-w|--no-maintainer-edit|--dry-run|--editor|-e)'
  _VAL='(--title|-t|--body|-b|--base|-B|--repo|-R|--assignee|-a|--label|-l|--reviewer|-r|--milestone|-m|--project|-p|--template|-T|--body-file|-F)'
  _ITEM="(${_BOOL}|${_VAL}([[:space:]]+|=)(${_PLAIN}|${_lit})|(--head|-H)([[:space:]]+|=)${_PLAIN})"
  if [[ "$CMD" != *$'\n'* && "$CMD" != *$'\r'* && "$CMD" =~ ^([[:space:]]*git(\.exe)?[[:space:]]+push([[:space:]]+${_PLAIN})*)${_TAIL}$ ]]; then
    CMD_MATCH="${BASH_REMATCH[1]}"
  elif [[ $_ok -eq 1 && "$_out" =~ ^[[:space:]]*gh(\.exe)?[[:space:]]+pr[[:space:]]+create([[:space:]]+${_ITEM})*${_TAIL}$ ]]; then
    CMD_MATCH=""
    HEADS="$(printf '%s\n' "$_out" | grep -aoE "(^|[[:space:]])(--head|-H)([[:space:]]+|=)${_PLAIN}" | sed -E 's/^[[:space:]]*(--head|-H)([[:space:]]+|=)//; s/^[^:]*://')"
  elif [[ $_ok -eq 1 ]] && ! printf '%s\n%s\n' "$(printf '%s' "$_out" | tr '\002' '\n')" "${_lits//\\/}" \
       | sed -E 's/(^|[^[:alnum:]_])git[[:space:]]+stash[[:space:]]+push/\1git stash save/g' | grep -aEiq "$_PUBRE"; then
    exit 0   # the word is only inside quoted text, such as a commit message, and no quoted text is itself a publish
  else
    REFUSE="exloom checks a push before it runs, so the push has to be the whole command.
Push with, on its own:            git push origin <branch>
Open the pull request with:       gh pr create --head <branch> --title '...' --body '...'"
  fi
else   # a GitHub tool names the branch it writes to
  HEADS="$(printf '%s\n%s\n' "$(exloom_tool_input "$HOOK_INPUT" head)" "$(exloom_tool_input "$HOOK_INPUT" branch)" | sed 's/^[^:]*://' | grep .)"
  printf '%s\n' "$HEADS" | grep . | grep -qvxE "$_PLAIN" && REFUSE="exloom cannot read the branch this tool writes to: its name holds characters exloom does not accept."
fi

# A refused command may have been headed for another repository: every folder it names is asked.
_any_gated() {   # some local branch here has an exloom record
  local x
  for x in $(git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null); do
    exloom_is_protected_branch "$x" || ! xl_gate_active "$x" || return 0
  done
  return 1
}
_gate_somewhere() {
  git rev-parse --git-dir >/dev/null 2>&1 && _any_gated && return 0
  local t b d c seen=$'\n'; local -a found=( "$PWD" )
  while IFS= read -r t; do
    [[ -n "$t" ]] || continue
    case "$t" in "~"|"~/"*) t="${HOME}${t#\~}" ;; esac
    for b in "${found[@]}"; do
      case "$t" in /*|[A-Za-z]:*) d="$t" ;; *) d="$b/$t" ;; esac
      [[ -d "$d" ]] || continue
      [[ ${#found[@]} -lt 24 ]] && found+=( "$d" )
      c="$(git -C "$d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || continue
      [[ "$seen" == *$'\n'"$c"$'\n'* ]] && continue
      seen+="$c"$'\n'
      ( cd "$d" && _any_gated ) && return 0
    done
  done < <(printf '%s\n' "${CMD:-}" | sed 's/\\[nrt]/ /g' | tr -s '[:space:]"'"'"';&|()=<>\\' '\n' | awk '!s[$0]++')
  return 1
}
if [[ -n "$REFUSE" ]]; then
  _gate_somewhere || exit 0
  printf 'exloom: blocked — %s\n' "$REFUSE" >&2   # in full: /exloom does not help here, the form does
  exit 2
fi

# ---------- repo + opt-in ----------
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"
[[ -z "$REPO_ROOT" ]] && exit 0
cd "$REPO_ROOT" || exit 0
CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"

# ---------- which branch(es) does this push ship? ----------
# Only a parsed `git push` yields explicit targets; gh pr create / MCP publish
# tools ship the current branch.
declare -a VBRANCHES=()
TARGETS=""
[[ -n "$CMD_MATCH" ]] && TARGETS="$(exloom_push_target_branches "$CMD_MATCH")"
if [[ -z "$TARGETS" ]]; then
  VBRANCHES=( "$CURRENT_BRANCH" )
else
  while IFS= read -r tb; do
    [[ -z "$tb" || "$tb" == "__DELETE__" ]] && continue
    if [[ "$tb" == "__BLOCK__" ]]; then
      _any=0
      for _b in $(git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null); do
        exloom_is_protected_branch "$_b" || ! xl_gate_active "$_b" || { _any=1; break; }
      done
      [[ $_any -eq 1 ]] || exit 0
      echo "exloom: cannot tell which branch this push carries. Push each branch by its own name: git push origin <branch>" >&2
      exit 2
    fi
    VBRANCHES+=( "$tb" )
  done <<< "$TARGETS"
  # An all-deletion push ships no code.
  [[ ${#VBRANCHES[@]} -eq 0 ]] && exit 0
fi
while IFS= read -r _b; do
  [[ -n "$_b" ]] && git show-ref --verify -q "refs/heads/$_b" 2>/dev/null && [[ " ${VBRANCHES[*]:-} " != *" $_b "* ]] && VBRANCHES+=( "$_b" )
done <<< "$HEADS"

# ---------- validate each branch being pushed ----------
for br in "${VBRANCHES[@]}"; do
  xl_gate_active "$br" || continue
  exloom_is_protected_branch "$br" && continue
  if [[ "$br" == "$CURRENT_BRANCH" && -n "$(git status --porcelain -- "$(xl_file "$br")" 2>/dev/null)" ]]; then
    _exloom_block "push '$br'" "its record has lines that are not committed"
    exit 2
  fi
  exloom_gate "$br" "refs/heads/$br" "push '$br'" || exit 2
done

exit 0
