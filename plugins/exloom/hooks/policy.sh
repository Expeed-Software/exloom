#!/usr/bin/env bash
# exloom — the repository's configuration, .exloom.yml. Sourced by lib.sh; never executed.
# A strict format that looks like YAML: fixed keys, single-line values, lists of quoted strings.
# An unknown key or a bad value is an error and the gate blocks: it never falls back to defaults,
# because the failure that matters is a rule everyone believes in that never loaded.
shopt -u nocasematch 2>/dev/null || true

EXLOOM_POLICY_FILE=".exloom.yml"
EXLOOM_POLICY_AGENTS="l1-reviewer adversarial-reviewer security-auditor"

# Globs are matched against paths from git, never the filesystem: `*` stops at `/`, `**` does not.
exloom_policy_glob_to_re() {   # exloom_policy_glob_to_re <glob>
  local g="$1" re="" i=0 n c nxt
  n=${#g}
  if [[ "${g:0:3}" == "**/" ]]; then re="(.*/)?"; i=3; fi
  while [[ $i -lt $n ]]; do
    c="${g:$i:1}"
    nxt="${g:$((i+1)):1}"
    case "$c" in
      '*')
        if [[ "$nxt" == "*" ]]; then re="${re}.*"; i=$((i+2)); continue; fi
        re="${re}[^/]*"; i=$((i+1)) ;;
      '?')  re="${re}[^/]";  i=$((i+1)) ;;
      '.')  re="${re}\\.";   i=$((i+1)) ;;
      '/')
        if [[ "${g:$i:3}" == "/**" && $((i+3)) -eq $n ]]; then re="${re}(/.*)?"; i=$n; continue; fi
        re="${re}/"; i=$((i+1)) ;;
      *)    re="${re}${c}";  i=$((i+1)) ;;
    esac
  done
  printf '^%s$' "$re"
}

exloom_policy_match() {   # exloom_policy_match <glob> <path>
  local re
  re="$(exloom_policy_glob_to_re "$1")"
  [[ "$2" =~ $re ]]
}

_EXLOOM_CFG_KEYS="version mandatory test_command no_tests ci max_rounds smoke_test headless_approval jobs_in_place pr_note
protected_branches skip_branches docs doc_types proof enabled test_patterns not_testable_patterns test_select
test_report mutation_command risk security risky paths reviewers require ${EXLOOM_POLICY_AGENTS}"

_exloom_cfg_kind() {   # <dotted key>: what the key holds; 1 when exloom has no such key
  case "$1" in
    version|max_rounds) echo int ;;
    mandatory|no_tests|smoke_test|headless_approval|jobs_in_place|pr_note|proof.enabled) echo bool ;;
    test_command|proof.test_select|proof.mutation_command) echo command ;;
    proof.test_report) echo text ;;
    ci) echo ci ;;
    protected_branches|skip_branches|doc_types|proof.test_patterns|proof.not_testable_patterns) echo list ;;
    docs) echo docs ;;
    risk.security.paths|risk.risky.paths) echo globs ;;
    proof|risk|risk.security|risk.risky|reviewers|reviewers.require) echo map ;;
    reviewers.require.*.paths)
      local a="${1#reviewers.require.}"; a="${a%.paths}"
      case " ${EXLOOM_POLICY_AGENTS} " in *" $a "*) echo globs ;; *) return 1 ;; esac ;;
    reviewers.require.*)
      case " ${EXLOOM_POLICY_AGENTS} " in *" ${1#reviewers.require.} "*) echo map ;; *) return 1 ;; esac ;;
    *) return 1 ;;
  esac
}

_exloom_policy_did_you_mean() {   # _exloom_policy_did_you_mean <bad-key>
  local bad="$1" cand best="" bl cl common ch score best_score=0
  bad="${bad##*.}"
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

_exloom_policy_path() {   # _exloom_policy_path <arrayname> <n>
  local -n _st="$1"; local n="$2" i out=""
  for (( i=0; i<n && i<${#_st[@]}; i++ )); do
    [[ -n "${_st[$i]:-}" ]] || continue
    out="${out:+${out}.}${_st[$i]}"
  done
  printf '%s' "$out"
}

_exloom_policy_fail() {   # _exloom_policy_fail <line> <message>
  _EXLOOM_CFG_ERR="exloom configuration error in ${EXLOOM_POLICY_FILE}, line ${1}:

  ${2}

The file is committed repository configuration and the gate will not run
without understanding it. Fix the file, commit it, and retry.

exloom does not fall back to its built-in rules here. A file that silently
failed to load is how a rule everyone believes in turns out never to
have run."
}

# Sets _EXLOOM_CFG_OUT to "<key><TAB><value>" lines, one per value and per list item, or
# _EXLOOM_CFG_ERR and returns 1. Parsed text is cached, so a hook reads each version once.
_exloom_cfg_parse() {   # <the file's text>
  local content="$1" line indent key val path depth kind lineno=0 version_seen=0 out="" sq="'"
  local -a stack=()
  local q1="^'(([^']|'')*)'\$" q2='^"([^"\\]*)"$'
  _EXLOOM_CFG_ERR=""; _EXLOOM_CFG_OUT=""
  local ci cn=0; [[ -n "${_EXLOOM_CFGC_IN+x}" ]] && cn=${#_EXLOOM_CFGC_IN[@]}
  for ((ci = 0; ci < cn && ${#content} > 0; ci++)); do
    [[ "${_EXLOOM_CFGC_IN[$ci]}" == "$content" ]] || continue
    _EXLOOM_CFG_OUT="${_EXLOOM_CFGC_OUT[$ci]}"; _EXLOOM_CFG_ERR="${_EXLOOM_CFGC_ERR[$ci]}"
    [[ -z "$_EXLOOM_CFG_ERR" ]]; return
  done
  # Kept by the file's text, so a parse is never reused for other text; four texts cover base, commit and disk.
  _exloom_cfg_done() {
    local s=$(( ${_EXLOOM_CFGC_NEXT:-0} % 4 )); _EXLOOM_CFGC_NEXT=$(( s + 1 ))
    _EXLOOM_CFGC_IN[$s]="$content"; _EXLOOM_CFGC_OUT[$s]="$_EXLOOM_CFG_OUT"; _EXLOOM_CFGC_ERR[$s]="$_EXLOOM_CFG_ERR"; [[ -z "$_EXLOOM_CFG_ERR" ]]
  }
  while IFS= read -r line || [[ -n "$line" ]]; do
    lineno=$((lineno + 1)); line="${line%$'\r'}"
    case "$line" in
      *$'\t'*) _exloom_policy_fail "$lineno" "tabs are not permitted — indent with two spaces per level"; _exloom_cfg_done; return 1 ;;
    esac
    [[ -z "${line//[[:space:]]/}" ]] && continue
    case "${line#"${line%%[![:space:]]*}"}" in '#'*) continue ;; esac
    indent="${line%%[![:space:]]*}"
    if [[ $(( ${#indent} % 2 )) -ne 0 ]]; then
      _exloom_policy_fail "$lineno" "indent must be two spaces per level, found ${#indent}"; _exloom_cfg_done; return 1
    fi
    depth=$(( ${#indent} / 2 ))
    line="${line#"$indent"}"

    if [[ "$line" == '- '* ]]; then
      val="${line#- }"
      path="$(_exloom_policy_path stack "$depth")"
      kind="$(_exloom_cfg_kind "$path")"
      case "$kind" in
        list|docs|globs) ;;
        '') _exloom_policy_fail "$lineno" "a list item with nothing above it"; _exloom_cfg_done; return 1 ;;
        *)  _exloom_policy_fail "$lineno" "\`${path}\` does not take a list"; _exloom_cfg_done; return 1 ;;
      esac
      if [[ "$val" =~ $q2 ]]; then val="${BASH_REMATCH[1]}"
      elif [[ "$val" =~ ^\"[^\"]*\"[[:space:]]+# ]]; then _exloom_policy_fail "$lineno" "a comment must be a whole-line comment — put it on the line above"; _exloom_cfg_done; return 1
      else _exloom_policy_fail "$lineno" "a list item must be double-quoted: \`- \"${val//\"/}\"\`"; _exloom_cfg_done; return 1; fi
      [[ -n "$val" ]] || { _exloom_policy_fail "$lineno" "an empty list item"; _exloom_cfg_done; return 1; }
      if [[ "$kind" == globs && "$val" =~ [^A-Za-z0-9_./*?-] ]]; then
        _exloom_policy_fail "$lineno" "\`${val}\` is not a glob — permitted characters are letters, digits, and \`_ . / * ? -\`"; _exloom_cfg_done; return 1
      fi
      if [[ "$kind" == docs && ! "$val" =~ ^[A-Za-z0-9_./-]+:\ +[^[:space:]] ]]; then
        _exloom_policy_fail "$lineno" "a docs entry is \`\"<folder>: <glob> <glob>\"\`, found \`${val}\`"; _exloom_cfg_done; return 1
      fi
      out="${out}${path}	${val}"$'\n'
      continue
    fi

    case "$line" in
      *': '*) key="${line%%:*}"; val="${line#*: }" ;;
      *':')   key="${line%:}";   val="" ;;
      *) _exloom_policy_fail "$lineno" "expected \`key:\`, \`key: value\` or \`- \"item\"\`"; _exloom_cfg_done; return 1 ;;
    esac
    if [[ ! "$key" =~ ^[A-Za-z][A-Za-z0-9_-]*$ ]]; then
      _exloom_policy_fail "$lineno" "\`${key}\` is not a valid key name"; _exloom_cfg_done; return 1
    fi
    stack=( "${stack[@]:0:$depth}" )
    stack[$depth]="$key"
    path="$(_exloom_policy_path stack "$((depth + 1))")"
    if ! kind="$(_exloom_cfg_kind "$path")"; then
      case "$path" in
        reviewers.require.*)
          _exloom_policy_fail "$lineno" "unknown reviewer \`${path#reviewers.require.}\`
Available reviewers: ${EXLOOM_POLICY_AGENTS}" ;;
        risk.tier*)
          _exloom_policy_fail "$lineno" "\`${path}\` is from version 1 of this file — run /exloom-setup to convert it" ;;
        *)
          _exloom_policy_fail "$lineno" "unknown configuration key \`${path}\`$(_exloom_policy_did_you_mean "$path")" ;;
      esac
      _exloom_cfg_done; return 1
    fi
    case "$val" in
      '['*) _exloom_policy_fail "$lineno" "inline arrays are not supported — write one \`- \"item\"\` per line"; _exloom_cfg_done; return 1 ;;
      '&'*|'*'*) _exloom_policy_fail "$lineno" "anchors and aliases are not supported"; _exloom_cfg_done; return 1 ;;
      '|'|'>'|'|-'|'>-') _exloom_policy_fail "$lineno" "block scalars are not supported — a value is one line"; _exloom_cfg_done; return 1 ;;
    esac
    case "$kind" in
      map|list|docs|globs)
        [[ -z "$val" ]] || { _exloom_policy_fail "$lineno" "\`${path}\` takes the lines beneath it, not a value"; _exloom_cfg_done; return 1; }
        continue ;;
    esac
    [[ -n "$val" ]] || { _exloom_policy_fail "$lineno" "\`${path}\` needs a value"; _exloom_cfg_done; return 1; }
    case "$kind" in
      int)
        [[ "$val" =~ ^[0-9]+$ ]] || { _exloom_policy_fail "$lineno" "\`${path}\` must be a whole number, found \`${val}\`"; _exloom_cfg_done; return 1; }
        if [[ "$path" == version ]]; then
          [[ "$val" == 2 ]] || { _exloom_policy_fail "$lineno" "this exloom reads version 2 of this file, found version ${val} — run /exloom-setup to convert it"; _exloom_cfg_done; return 1; }
          version_seen=1
        elif [[ "$val" -lt 1 ]]; then _exloom_policy_fail "$lineno" "\`${path}\` must be 1 or more"; _exloom_cfg_done; return 1; fi ;;
      bool)
        [[ "$val" == true || "$val" == false ]] || { _exloom_policy_fail "$lineno" "\`${path}\` is \`true\` or \`false\`, found \`${val}\`"; _exloom_cfg_done; return 1; } ;;
      ci)
        case "$val" in github|azure|none) ;; *) _exloom_policy_fail "$lineno" "\`ci\` is \`github\`, \`azure\` or \`none\`, found \`${val}\`"; _exloom_cfg_done; return 1 ;; esac ;;
      command)
        if [[ "$val" =~ $q1 ]]; then val="${BASH_REMATCH[1]//$sq$sq/$sq}"
        else _exloom_policy_fail "$lineno" "\`${path}\` is a command in single quotes, with '' for a quote inside it"; _exloom_cfg_done; return 1; fi
        [[ -n "$val" ]] || { _exloom_policy_fail "$lineno" "\`${path}\` is empty"; _exloom_cfg_done; return 1; } ;;
      text)
        if [[ "$val" =~ $q2 ]]; then val="${BASH_REMATCH[1]}"
        else _exloom_policy_fail "$lineno" "\`${path}\` is text in double quotes"; _exloom_cfg_done; return 1; fi ;;
    esac
    out="${out}${path}	${val}"$'\n'
  done <<< "$content"
  if [[ $version_seen -ne 1 ]]; then
    _EXLOOM_CFG_ERR="exloom configuration error in ${EXLOOM_POLICY_FILE}:

  no \`version:\` — the file must say \`version: 2\`, so a later exloom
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

# A switch a branch may turn on but never off: true at the branch's base or at its tip.
exloom_opt_on() {   # <key> [tip]
  [[ "$(exloom_opt "$1" base "${2:-HEAD}" 2>/dev/null)" == true || "$(exloom_opt "$1" "${2:-HEAD}" 2>/dev/null)" == true ]]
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
  local head text rank glob
  head="$(git rev-parse HEAD 2>/dev/null || printf 'none')"
  if [[ "${_EXLOOM_POL_LOADED:-0}" == "1" && "${_EXLOOM_POL_HEAD:-}" == "$head" ]]; then
    [[ -z "${_EXLOOM_POL_ERR:-}" ]]; return
  fi
  _EXLOOM_POL_LOADED=1; _EXLOOM_POL_HEAD="$head"
  _EXLOOM_POL_PRESENT=0; _EXLOOM_POL_RISK=""; _EXLOOM_POL_REVIEWERS=""
  _EXLOOM_POL_ERR=""; _EXLOOM_POL_FINGERPRINT=""
  text="$(_exloom_cfg_text HEAD)"
  [[ -n "$text" ]] || return 0
  _EXLOOM_POL_PRESENT=1
  _EXLOOM_POL_FINGERPRINT="$(printf '%s' "$text" \
    | { sha256sum 2>/dev/null || shasum -a 256 2>/dev/null || printf 'unavailable  -'; } \
    | cut -d' ' -f1)"
  _exloom_cfg_parse "$text" || { _EXLOOM_POL_ERR="$_EXLOOM_CFG_ERR"; return 1; }
  while IFS=$'\t' read -r rank glob; do
    case "$rank" in
      risk.security.paths) _EXLOOM_POL_RISK="${_EXLOOM_POL_RISK}3	${glob}"$'\n' ;;
      risk.risky.paths)    _EXLOOM_POL_RISK="${_EXLOOM_POL_RISK}2	${glob}"$'\n' ;;
      reviewers.require.*.paths)
        rank="${rank#reviewers.require.}"; _EXLOOM_POL_REVIEWERS="${_EXLOOM_POL_REVIEWERS}${rank%.paths}	${glob}"$'\n' ;;
    esac
  done <<< "$_EXLOOM_CFG_OUT"
  return 0
}

exloom_policy_error() { printf '%s' "${_EXLOOM_POL_ERR:-}"; }

exloom_policy_fingerprint() {
  exloom_policy_load >/dev/null 2>&1 || true
  printf '%s' "${_EXLOOM_POL_FINGERPRINT:-none}"
}

# Prints 3 (risky security) or 2 (risky) when a repository rule matches one of the files, and
# keeps why in _EXLOOM_POL_REASONS. The built-in rules still run; a repository only adds.
exloom_policy_tier() {   # <newline-separated paths>
  local files="${1:-}" tier best="" glob f
  _EXLOOM_POL_REASONS=""; _EXLOOM_POL_TIER=""
  exloom_policy_load >/dev/null 2>&1 || return 1
  [[ -n "${_EXLOOM_POL_RISK:-}" ]] || return 0
  while IFS=$'\t' read -r tier glob; do
    [[ -n "$tier" && -n "$glob" ]] || continue
    while IFS= read -r f; do
      [[ -n "$f" ]] || continue
      if exloom_policy_match "$glob" "$f"; then
        _EXLOOM_POL_REASONS="${_EXLOOM_POL_REASONS}${f}	${glob}	.exloom.yml:risk.$([[ "$tier" == 3 ]] && echo security || echo risky)"$'\n'
        [[ -z "$best" || "$tier" -gt "$best" ]] && best="$tier"
        break
      fi
    done <<< "$files"
  done <<< "${_EXLOOM_POL_RISK}"
  _EXLOOM_POL_TIER="$best"
  [[ -n "$best" ]] && printf '%s' "$best"
  return 0
}

exloom_policy_reviewers() {   # exloom_policy_reviewers <newline-separated-paths>
  local files="${1:-}" agent glob f out=""
  exloom_policy_load >/dev/null 2>&1 || return 1
  [[ -n "${_EXLOOM_POL_REVIEWERS:-}" ]] || return 0
  while IFS=$'\t' read -r agent glob; do
    [[ -n "$agent" && -n "$glob" ]] || continue
    case " $out " in *" $agent "*) continue ;; esac
    while IFS= read -r f; do
      [[ -n "$f" ]] || continue
      if exloom_policy_match "$glob" "$f"; then out="${out:+$out }$agent"; break; fi
    done <<< "$files"
  done <<< "${_EXLOOM_POL_REVIEWERS}"
  printf '%s' "$out"
}
