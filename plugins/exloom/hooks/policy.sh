#!/usr/bin/env bash
# exloom — the repository's configuration, .exloom.yml. Sourced by lib.sh; never executed.
# Fixed top-level keys with one-line values. A key exloom no longer reads is ignored with the lines
# under it; any other unknown key is an error and the gate blocks, so a rule never silently fails to load.
shopt -u nocasematch 2>/dev/null || true

EXLOOM_POLICY_FILE=".exloom.yml"
_EXLOOM_CFG_KEYS="version test_command headless_approval"
_EXLOOM_CFG_RETIRED="mandatory no_tests ci max_rounds smoke_test jobs_in_place pr_note protected_branches skip_branches docs doc_types proof risk reviewers"

_exloom_cfg_kind() {   # <key>: what the key holds; 1 when exloom reads no such key
  case "$1" in version) echo int ;; headless_approval) echo bool ;; test_command) echo command ;; *) return 1 ;; esac
}

_exloom_policy_did_you_mean() {   # _exloom_policy_did_you_mean <bad-key>
  local bad="$1" cand best="" bl cl common ch score best_score=0
  bl=${#bad}
  for cand in $_EXLOOM_CFG_KEYS; do
    cl=${#cand}
    [[ $((bl > cl ? bl - cl : cl - bl)) -le 2 ]] || continue
    common=0
    for (( ch=0; ch<bl; ch++ )); do
      case "$cand" in *"${bad:$ch:1}"*) common=$((common+1)) ;; esac
    done
    score=$(( common * 100 / (cl > bl ? cl : bl) ))
    if [[ $score -gt $best_score ]]; then best_score=$score; best="$cand"; fi
  done
  [[ $best_score -ge 70 && -n "$best" ]] && printf ' — did you mean `%s`?' "$best"
}

_exloom_policy_fail() {   # _exloom_policy_fail <line> <message>
  _EXLOOM_CFG_ERR="exloom configuration error in ${EXLOOM_POLICY_FILE}, line ${1}:

  ${2}

The file is committed repository configuration and the gate will not run
without understanding it. Fix the file, commit it, and retry."
}

# Sets _EXLOOM_CFG_OUT to "<key><TAB><value>" lines, or _EXLOOM_CFG_ERR and returns 1.
# Parsed text is cached, so a hook reads each version once.
_exloom_cfg_parse() {   # <the file's text>
  local content="$1" line key="" val kind lineno=0 version_seen=0 out="" sq="'" skip=0
  local q1="^'(([^']|'')*)'\$"
  _EXLOOM_CFG_ERR=""; _EXLOOM_CFG_OUT=""; _EXLOOM_CFG_IGN=""
  local ci cn=0; [[ -n "${_EXLOOM_CFGC_IN+x}" ]] && cn=${#_EXLOOM_CFGC_IN[@]}
  for ((ci = 0; ci < cn && ${#content} > 0; ci++)); do
    [[ "${_EXLOOM_CFGC_IN[$ci]}" == "$content" ]] || continue
    _EXLOOM_CFG_OUT="${_EXLOOM_CFGC_OUT[$ci]}"; _EXLOOM_CFG_ERR="${_EXLOOM_CFGC_ERR[$ci]}"; _EXLOOM_CFG_IGN="${_EXLOOM_CFGC_IGN[$ci]:-}"
    [[ -z "$_EXLOOM_CFG_ERR" ]]; return
  done
  _exloom_cfg_done() {
    local s=$(( ${_EXLOOM_CFGC_NEXT:-0} % 4 )); _EXLOOM_CFGC_NEXT=$(( s + 1 ))
    _EXLOOM_CFGC_IN[$s]="$content"; _EXLOOM_CFGC_OUT[$s]="$_EXLOOM_CFG_OUT"; _EXLOOM_CFGC_ERR[$s]="$_EXLOOM_CFG_ERR"; _EXLOOM_CFGC_IGN[$s]="$_EXLOOM_CFG_IGN"; [[ -z "$_EXLOOM_CFG_ERR" ]]
  }
  _bad() { _exloom_policy_fail "$lineno" "$1"; _exloom_cfg_done; }
  while IFS= read -r line || [[ -n "$line" ]]; do
    lineno=$((lineno + 1)); line="${line%$'\r'}"
    case "$line" in *$'\t'*) _bad "tabs are not permitted — indent with two spaces"; return 1 ;; esac
    [[ -z "${line//[[:space:]]/}" ]] && continue
    case "${line#"${line%%[![:space:]]*}"}" in '#'*) continue ;; esac
    if [[ "$line" == [[:space:]]* || "$line" == '-'* ]]; then
      [[ $skip -eq 1 ]] && continue
      _bad "\`${key:-this line}\` takes one value on its own line, nothing beneath it"; return 1
    fi
    skip=0
    case "$line" in
      *': '*) key="${line%%:*}"; val="${line#*: }" ;;
      *':')   key="${line%:}";   val="" ;;
      *) _bad "expected \`key: value\`"; return 1 ;;
    esac
    [[ "$key" =~ ^[A-Za-z][A-Za-z0-9_-]*$ ]] || { _bad "\`${key}\` is not a valid key name"; return 1; }
    if ! kind="$(_exloom_cfg_kind "$key")"; then
      case " $_EXLOOM_CFG_RETIRED " in *" $key "*) skip=1; [[ " $_EXLOOM_CFG_IGN " == *" $key "* ]] || _EXLOOM_CFG_IGN+="${_EXLOOM_CFG_IGN:+ }$key"; continue ;; esac
      _bad "unknown configuration key \`${key}\`$(_exloom_policy_did_you_mean "$key")"; return 1
    fi
    case "$val" in
      '['*|'&'*|'*'*|'|'|'>'|'|-'|'>-') _bad "\`${key}\` is a one-line value"; return 1 ;;
      '') _bad "\`${key}\` needs a value"; return 1 ;;
    esac
    case "$kind" in
      int)
        [[ "$val" == 2 ]] || { _bad "this exloom reads version 2 of this file, found \`${val}\` — run /exloom-setup to convert it"; return 1; }
        version_seen=1 ;;
      bool)
        [[ "$val" == true || "$val" == false ]] || { _bad "\`${key}\` is \`true\` or \`false\`, found \`${val}\`"; return 1; } ;;
      command)
        if [[ "$val" =~ $q1 ]]; then val="${BASH_REMATCH[1]//$sq$sq/$sq}"
        else _bad "\`${key}\` is a command in single quotes, with '' for a quote inside it"; return 1; fi
        [[ -n "$val" ]] || { _bad "\`${key}\` is empty"; return 1; } ;;
    esac
    out="${out}${key}	${val}"$'\n'
  done <<< "$content"
  if [[ $version_seen -ne 1 ]]; then
    _EXLOOM_CFG_ERR="exloom configuration error in ${EXLOOM_POLICY_FILE}:

  no \`version: 2\` — the file must say which version it is, so a later exloom
  can convert it rather than guess at it."
    _exloom_cfg_done; return 1
  fi
  _EXLOOM_CFG_OUT="$out"; _exloom_cfg_done
}

_exloom_cfg_text() {   # <where> [tip]: the file's text. where: disk, base (as the branch's base has it) or a commit
  case "${1:-HEAD}" in
    disk) [[ -f "$EXLOOM_POLICY_FILE" ]] && cat "$EXLOOM_POLICY_FILE" ;;
    base) local b; b="$(exloom_fork_point "${2:-HEAD}" 2>/dev/null)"; [[ -n "$b" ]] && _exloom_cfg_at "$b" ;;
    HEAD) _exloom_head_fast; _exloom_cfg_at "${_EXLOOM_HEAD:-HEAD}" ;;
    *)    _exloom_cfg_at "$1" ;;
  esac
}
_exloom_cfg_at() { _exloom_cfg_load "$1"; [[ -z "$_EXLOOM_CFGT_VAL" ]] || printf '%s\n' "$_EXLOOM_CFGT_VAL"; }   # <commit>
# Sets _EXLOOM_CFGT_VAL to the file's text at <commit>. A full commit id names one text for good, so that is kept.
_exloom_cfg_load() {
  local i n=0
  _EXLOOM_CFGT_VAL=""
  [[ "$1" =~ ^[0-9a-f]{40}$ ]] || { _EXLOOM_CFGT_VAL="$(MSYS_NO_PATHCONV=1 git show "${1}:${EXLOOM_POLICY_FILE}" 2>/dev/null)"; return 0; }
  [[ -n "${_EXLOOM_CFGT_KEY+x}" ]] && n=${#_EXLOOM_CFGT_KEY[@]}
  for ((i = 0; i < n; i++)); do [[ "${_EXLOOM_CFGT_KEY[$i]}" == "$PWD|$1" ]] && { _EXLOOM_CFGT_VAL="${_EXLOOM_CFGT[$i]}"; return 0; }; done
  _EXLOOM_CFGT_VAL="$(MSYS_NO_PATHCONV=1 git show "${1}:${EXLOOM_POLICY_FILE}" 2>/dev/null)"
  i=$(( ${_EXLOOM_CFGT_NEXT:-0} % 6 )); _EXLOOM_CFGT_NEXT=$(( i + 1 )); _EXLOOM_CFGT_KEY[$i]="$PWD|$1"; _EXLOOM_CFGT[$i]="$_EXLOOM_CFGT_VAL"
  return 0
}

# Every value of one option, one per line. 2 = the file at that place does not parse.
exloom_opt() {   # <key> [where] [tip]
  local text; text="$(_exloom_cfg_text "${2:-HEAD}" "${3:-}")"; [[ -n "$text" ]] || return 0
  _exloom_cfg_parse "$text" || return 2
  local k v
  while IFS= read -r v; do k="${v%%$'\t'*}"; [[ "$k" == "$1" && "$v" == *$'\t'* ]] && printf '%s\n' "${v#*$'\t'}"; done <<< "$_EXLOOM_CFG_OUT"
  return 0
}

exloom_opt_all() {   # <where>: every key and value, sorted. 2 = the file does not parse
  local text; text="$(_exloom_cfg_text "$1")"; [[ -n "$text" ]] || return 0
  _exloom_cfg_parse "$text" || return 2
  printf '%s' "$_EXLOOM_CFG_OUT" | LC_ALL=C sort
}

# The option files of exloom 6, which are no longer read: each one committed or on disk.
exloom_legacy_options() {
  { git ls-files -- ':(top,glob).claude/exloom-*' 2>/dev/null; ls -d "$(git rev-parse --show-toplevel 2>/dev/null)"/.claude/exloom-* 2>/dev/null | sed 's#.*/\.claude/#.claude/#'; } \
    | grep -xE '\.claude/exloom-(test-command|gate\.enabled|proof\.(enabled|disabled)|smoke\.enabled|max-rounds|ci|docs|doc-patterns|protected-branches|skip-branches|test-patterns|not-testable-patterns|test-select|test-report|fast-command|mutation-command|reviewer-model|pr-note|task-review|lane|strict|min-tier)' | sort -u
  [[ "$(_exloom_cfg_text HEAD | tr -d '\r' | sed -n 's/^version:[[:space:]]*//p' | head -1)" == 1 ]] && echo "$EXLOOM_POLICY_FILE (version 1)"
  return 0
}

# Loads the configuration committed at HEAD. On failure exloom_policy_error holds the message.
exloom_policy_load() {
  local head text
  head="$(git rev-parse HEAD 2>/dev/null || printf 'none')"
  if [[ "${_EXLOOM_POL_LOADED:-0}" == "1" && "${_EXLOOM_POL_HEAD:-}" == "$head" ]]; then
    [[ -z "${_EXLOOM_POL_ERR:-}" ]]; return
  fi
  _EXLOOM_POL_LOADED=1; _EXLOOM_POL_HEAD="$head"
  _EXLOOM_POL_PRESENT=0; _EXLOOM_POL_ERR=""
  text="$(_exloom_cfg_text HEAD)"
  [[ -n "$text" ]] || return 0
  _EXLOOM_POL_PRESENT=1
  _exloom_cfg_parse "$text" || { _EXLOOM_POL_ERR="$_EXLOOM_CFG_ERR"; return 1; }
  return 0
}

exloom_policy_error() { printf '%s' "${_EXLOOM_POL_ERR:-}"; }
