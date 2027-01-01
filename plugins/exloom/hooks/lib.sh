#!/usr/bin/env bash

export GIT_NO_REPLACE_OBJECTS=1
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'

exloom_json_field() {
  local json="$1" field="$2" out=""
  if command -v jq >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | jq -r --arg f "$field" '.[$f] // empty' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]] && command -v python3 >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | FIELD="$field" python3 -I -c 'import json,os,sys
try:
    print(json.load(sys.stdin).get(os.environ["FIELD"],""))
except Exception:
    print("")' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]]; then
    out="$(printf '%s' "$json" | _exloom_sed_str "$field")"
  fi
  out="${out//$'\r'$'\n'/$'\n'}"
  printf '%s' "$out"
}

_exloom_sed_str() {
  grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"\(\\\\.\|[^\"\\\\]\)*\"" 2>/dev/null \
    | head -1 | sed -e "s/^\"$1\"[[:space:]]*:[[:space:]]*\"//" -e 's/"$//'
}

exloom_tool_input() {
  local json="$1" key="$2" out=""
  if command -v jq >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | jq -r --arg k "$key" '.tool_input[$k] // empty' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]] && command -v python3 >/dev/null 2>&1; then
    out="$(printf '%s' "$json" | KEY="$key" python3 -I -c 'import json,os,sys
try:
    v = (json.load(sys.stdin).get("tool_input") or {}).get(os.environ["KEY"], "")
    print(v if isinstance(v, str) else "")
except Exception:
    print("")' 2>/dev/null || true)"
  fi
  if [[ -z "$out" ]]; then
    out="$(printf '%s' "$json" | _exloom_sed_str "$key")"
  fi
  out="${out//$'\r'$'\n'/$'\n'}"
  printf '%s' "$out"
}

exloom_is_protected_branch() {
  local br="$1"
  [[ -z "$br" || "$br" == "HEAD" ]] && return 0
  case "$br" in main|master|dev|develop) return 0 ;; esac
  return 1
}

exloom_push_target_branches() {
  local cmd="$1" seg
  cmd="${cmd//\$(git branch --show-current)/HEAD}"; cmd="${cmd//\$(git rev-parse --abbrev-ref HEAD)/HEAD}"
  while IFS= read -r seg; do
    [[ " $seg " == *" push "* ]] && _exloom_push_segment "$seg"
  done < <(printf '%s\n' "$cmd" | awk '{gsub(/\|\||&&|;|\||\(|\)/,"\n"); print}')
}

_exloom_push_segment() {
  local cmd="$1" i t pushidx=-1 skip_next=0 deletion=0 allrefs=0 tagsonly=0 cflag=0 cur
  local -a toks=() positionals=() refspecs=()
  read -r -a toks <<< "$cmd"
  for i in "${!toks[@]}"; do
    if [[ "${toks[$i]}" == "push" ]]; then pushidx=$i; break; fi
    [[ "${toks[$i]}" == -c || "${toks[$i]}" == --config-env* ]] && cflag=1
  done
  [[ $pushidx -lt 0 ]] && return 0
  for ((i=pushidx+1; i<${#toks[@]}; i++)); do
    t="${toks[$i]}"
    case "$t" in ';'|'&&'|'||'|'|'|'&') break ;; esac
    if [[ $skip_next -eq 1 ]]; then skip_next=0; continue; fi
    case "$t" in
      [0-9]*'>&'[0-9]*|'&>'*|'>'*|'>>'*|[0-9]*'>'*|'<'*) continue ;;
    esac
    case "$t" in
      --all|--mirror|--branches) allrefs=1; continue ;;
      --tags) tagsonly=1; continue ;;
      --delete|-d) deletion=1; continue ;;
      --repo|-o|--push-option|--exec|--receive-pack) skip_next=1; continue ;;
      --repo=*|--push-option=*|--exec=*|--receive-pack=*) continue ;;
      -u|--set-upstream|-f|--force|--force-with-lease|--force-with-lease=*|--force-if-includes|--no-verify|--verify|-q|--quiet|-v|--verbose) continue ;;
      -n|--dry-run|--porcelain|--progress|--no-progress|--atomic|--follow-tags|--no-follow-tags|--thin|--no-thin|-4|-6|--no-recurse-submodules) continue ;;
      -*) allrefs=1; continue ;;
    esac
    positionals+=( "$t" )
  done
  if [[ $allrefs -eq 1 ]]; then echo "__BLOCK__"; return 0; fi
  if [[ ${#positionals[@]} -ge 2 ]]; then refspecs=( "${positionals[@]:1}" ); fi
  if [[ $deletion -eq 1 ]]; then echo "__DELETE__"; return 0; fi
  if [[ ${#refspecs[@]} -eq 0 ]]; then
    [[ $tagsonly -eq 1 ]] && { echo "__DELETE__"; return 0; }
    cur="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
    if [[ $cflag -eq 1 || -z "$cur" || "$cur" == HEAD || "$(git config --get push.default 2>/dev/null)" == matching \
          || -n "$(git config --get-regexp '^remote\..*\.push$' 2>/dev/null)" ]]; then echo "__BLOCK__"; else echo "$cur"; fi
    return 0
  fi
  local r src dst skipnext=0
  for r in "${refspecs[@]}"; do
    if [[ $skipnext -eq 1 ]]; then skipnext=0; continue; fi
    r="${r#\"}"; r="${r%\"}"; r="${r#\'}"; r="${r%\'}"
    if [[ "$r" == "tag" ]]; then echo "__DELETE__"; skipnext=1; continue; fi
    if [[ "$r" == ":" || "$r" == "+:" ]]; then echo "__BLOCK__"; continue; fi
    if [[ "$r" == :* ]]; then echo "__DELETE__"; continue; fi
    src="${r%%:*}"; src="${src#+}"
    dst=""; [[ "$r" == *:* ]] && dst="${r#*:}"
    if [[ "$src" == refs/tags/* ]] || { [[ "$src" != refs/heads/* ]] && git show-ref --verify -q "refs/tags/${src}" 2>/dev/null \
       && ! git show-ref --verify -q "refs/heads/${src}" 2>/dev/null; }; then
      if [[ -n "$dst" && "$dst" != refs/tags/* ]]; then echo "__BLOCK__"; else echo "__DELETE__"; fi
      continue
    fi
    src="${src#refs/heads/}"; dst="${dst#refs/heads/}"
    [[ "$src" == HEAD || "$src" == "@" ]] && src="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
    if [[ -z "$src" || "$src" == HEAD ]] || ! git show-ref --verify -q "refs/heads/${src}" 2>/dev/null \
       || { [[ -n "$dst" && "$dst" != "$src" ]] && exloom_is_protected_branch "$src" && ! exloom_is_protected_branch "$dst" \
            && ! git merge-base --is-ancestor "refs/heads/${src}" "refs/remotes/origin/${src}" 2>/dev/null; }; then echo "__BLOCK__"; continue; fi
    echo "$src"
    [[ -n "$dst" && "$dst" != "$src" ]] && git show-ref --verify -q "refs/heads/${dst}" 2>/dev/null && ! exloom_is_protected_branch "$dst" && echo "$dst"
  done
}


XL_DIR=".claude/exloom"

_xl_py() { python3 -I -c '' >/dev/null 2>&1; }

xl_in() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "${XL_IN:-}" | jq -r --arg p "$1" 'getpath($p|split(".")) | if type=="string" then . elif .==null then empty else tojson end' 2>/dev/null | tr -d '\r'
  else
    printf '%s' "${XL_IN:-}" | XLP="$1" python3 -I -c 'import json,os,sys
try:
    v=json.load(sys.stdin)
    for k in os.environ["XLP"].split("."): v=v.get(k) if isinstance(v,dict) else None
    sys.stdout.write(v if isinstance(v,str) else "" if v is None else json.dumps(v))
except Exception: pass' 2>/dev/null | tr -d '\r'
  fi
}

xl_line() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s\0' "$@" | jq -Rsc 'split("\u0000")[:-1] as $a | [range(0; $a|length; 2) as $i | {($a[$i]): $a[$i+1]}] | add' | tr -d '\r'
  else
    python3 -I -c 'import json,sys
a=sys.argv[1:]; sys.stdout.write(json.dumps(dict(zip(a[::2],a[1::2])),ensure_ascii=False,separators=(",",":"))+"\n")' "$@"
  fi
}

xl_rows() {
  local f="$1"; shift
  if command -v jq >/dev/null 2>&1; then
    jq -Rr --arg f "$f" '(try fromjson catch null) | select(type=="object" and .fact==$f) | [$ARGS.positional[] as $k | (.[$k] // "" | tostring | gsub("[\t\r\n]"; " "))] | join("\t")' --args "$@" 2>/dev/null | tr -d '\r'
  else
    XLF="$f" python3 -I -c 'import json,os,sys
for l in sys.stdin:
    try: d=json.loads(l)
    except Exception: continue
    if isinstance(d,dict) and d.get("fact")==os.environ["XLF"]:
        print("\t".join(" ".join(str(d.get(k,"")).split()) if any(c in str(d.get(k,"")) for c in "\t\r\n") else str(d.get(k,"")) for k in sys.argv[1:]))' "$@" 2>/dev/null
  fi
}

xl_now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
xl_who() { git config user.name 2>/dev/null | tr -cd 'A-Za-z0-9 ._-' | cut -c1-60; }
xl_no_person() { case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) return 0 ;; esac; return 1; }
xl_said() { printf 'said.%s' "$(printf '%s' "$1" | tr -cd 'A-Za-z0-9-' | cut -c1-64)"; }
xl_file() { printf '%s/%s.jsonl' "$XL_DIR" "$1"; }

xl_record() {
  if [[ "$2" == disk ]]; then cat "$(xl_file "$1")" 2>/dev/null
  else MSYS_NO_PATHCONV=1 git show "$2:$(xl_file "$1")" 2>/dev/null; fi | tr -d '\r'
}

xl_append() {
  local f; f="$(xl_file "$1")"; shift
  mkdir -p "$(dirname "$f")" 2>/dev/null || return 1
  xl_line "$@" "at" "$(xl_now)" >> "$f"
}

xl_base() {
  local c mb d best="" bd=""
  for c in origin/main origin/master origin/dev origin/develop main master dev develop; do
    [[ "$c" != origin/* && -n "$best" ]] && break
    git rev-parse -q --verify "$c^{commit}" >/dev/null 2>&1 || continue
    mb="$(git merge-base "$1" "$c" 2>/dev/null)" || continue
    d="$(git rev-list --count "$mb..$1" 2>/dev/null)" || continue
    if [[ -z "$bd" || "$d" -lt "$bd" ]]; then best="$mb"; bd="$d"; fi
  done
  [[ -n "$best" ]] && printf '%s' "$best"
}

xl_same() { [[ -n "${1:-}" && -n "${2:-}" ]] && git diff --quiet "$1" "$2" -- ':(top)' ':(top,exclude).claude/exloom' 2>/dev/null; }

xl_worktree_of() {
  git worktree list --porcelain 2>/dev/null | tr -d '\r' | awk -v b="refs/heads/$1" '/^worktree /{w=substr($0,10)} /^branch /{ if (substr($0,8)==b) {print w; exit} }'
}

xl_gate_active() {
  local br="${1:-}" base w
  [[ -n "$br" ]] || br="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  [[ -n "$br" && "$br" != HEAD ]] || return 1
  git rev-parse -q --verify "refs/heads/$br" >/dev/null 2>&1 || return 1
  w="$(xl_worktree_of "$br")"; [[ -n "$w" && -s "$w/$(xl_file "$br")" ]] && return 0
  base="$(xl_base "refs/heads/$br")"
  [[ -n "$(git log --format=%H ${base:+"$base.."}"refs/heads/$br" -- ":(top)$(xl_file "$br")" ":(top).claude/reviews/$br.md" 2>/dev/null | head -1)" ]]
}


_xl_accepted() {
  local what head
  while IFS=$'\t' read -r what head; do
    [[ "$what" == "$2" ]] && xl_same "$head" "$3" && return 0
  done < <(printf '%s\n' "$1" | xl_rows accepted what head)
  return 1
}

_xl_among() { local c="$1" s; shift; for s in "$@"; do xl_same "$c" "$s" && return 0; done; return 1; }

xl_facts() {
  local br="$1" tip="$2" src="${3:-$2}" rec base
  rec="$(xl_record "$br" "$src")"; base="$(xl_base "$tip")"
  XL_G1=$'open\tno request and no approved brief is on record'
  XL_G2=$'open\tthe code is not reviewed'
  XL_G3=$'open\tthe tests have not run'

  local brief print bp ap by req
  brief="$(printf '%s\n' "$rec" | xl_rows brief path | tail -1)"
  req="$(printf '%s\n' "$rec" | xl_rows request text | tail -1)"
  if [[ -n "$brief" ]]; then
    if [[ "$src" == disk ]]; then print="$(git hash-object -- "$brief" 2>/dev/null)"; else print="$(MSYS_NO_PATHCONV=1 git rev-parse -q --verify "$tip:$brief" 2>/dev/null)"; fi
    XL_G1="$(printf 'open\tbrief %s is not approved' "$brief")"
    while IFS=$'\t' read -r bp ap by; do
      [[ "$bp" == "$brief" && -n "$print" && "$ap" == "$print" ]] && XL_G1="$(printf 'met\t%s approved %s' "${by:-a person}" "$brief")"
    done < <(printf '%s\n' "$rec" | xl_rows approval brief print by)
    if [[ "$XL_G1" == open* ]]; then
      while IFS=$'\t' read -r bp ap; do
        [[ "$bp" == "$brief" && -n "$print" && "$ap" == "$print" ]] && XL_G1="$(printf 'accepted\tnobody was there to approve %s; the run stood in' "$brief")"
      done < <(printf '%s\n' "$rec" | xl_rows stand-in brief print)
    fi
  elif [[ -n "$req" ]]; then
    XL_G1=$'met\tthe request is the approval: the developer stated the outcome'
  fi

  local agent id from to scope verdict n=0 full=0 cov="" last="" seen="" pend
  while IFS=$'\t' read -r agent id from to scope verdict; do
    [[ -n "$to" ]] || continue
    n=$((n+1))
    [[ "$scope" == all && "$agent" == exloom:reviewer ]] || continue
    if xl_same "$from" "$base" || git merge-base --is-ancestor "$from" "$base" 2>/dev/null; then cov="$to"; last="$verdict"; full=$n
    elif [[ -n "$cov" ]] && { xl_same "$from" "$cov" || { _xl_among "$from" $seen && git merge-base --is-ancestor "$cov" "$to" 2>/dev/null; }; }; then cov="$to"; last="$verdict"
    else continue; fi
    [[ "$verdict" == APPROVED ]] && seen+=" $to"
  done < <(printf '%s\n' "$rec" | xl_rows review agent id from to scope verdict)
  pend="$(printf '%s\n' "$rec" | xl_rows review agent id verdict | awk -F'\t' -v full="$full" '{n++; v[$2]=$3; at[$2]=n; ty[$2]=$1; if ($3=="APPROVED") ok[$1]=n}
    END{for (k in v) if (v[k]!="APPROVED" && (ty[k]=="exloom:reviewer" ? at[k]>=full : ok[ty[k]]<at[k])) c++; print c+0}')"
  if [[ -n "$cov" ]]; then
    if ! xl_same "$cov" "$tip"; then XL_G2=$'open\tthe code changed after the review'
    elif [[ "$last" == APPROVED && "$pend" == 0 ]]; then XL_G2=$'met\tthe reviewer agent approved this code'
    else XL_G2=$'open\tthe review left problems open'; fi
  fi

  local head result proof th="" tr="" tp=""
  while IFS=$'\t' read -r head result proof; do th="$head"; tr="$result"; tp="$proof"; done < <(printf '%s\n' "$rec" | xl_rows tests head result proof)
  if [[ -n "$th" ]]; then
    if ! xl_same "$th" "$tip"; then XL_G3=$'open\tthe code changed after the tests ran'
    elif [[ "$tr" != PASSED ]]; then XL_G3=$'open\tthe tests fail'
    else case "$tp" in
      PROVED) XL_G3="$(printf 'met\tthe tester agent ran the tests and they passed at %s, and a new test fails without the change' "${th:0:12}")" ;;
      CARRIED) XL_G3="$(printf 'met\tthe tester agent ran the tests and they passed at %s; the proof from earlier on the branch still holds' "${th:0:12}")" ;;
      NOT_TESTABLE) XL_G3="$(printf 'met\tthe tester agent ran the tests and they passed at %s; the change has nothing a test could notice' "${th:0:12}")" ;;
      NOT_RUNNABLE) XL_G3="$(printf 'met\tthe tester agent ran the tests and they passed at %s; the new tests cannot be built without the change' "${th:0:12}")" ;;
      *) XL_G3=$'open\tno test is shown to catch the change' ;;
    esac; fi
  fi

  local g
  for g in XL_G1 XL_G2 XL_G3; do
    [[ "${!g}" == open* ]] && _xl_accepted "$rec" "${!g#open$'\t'}" "$tip" && printf -v "$g" 'accepted\ta person accepted that %s' "${!g#open$'\t'}"
  done
  return 0
}

xl_open() {
  local g; xl_facts "$@"
  for g in "$XL_G1" "$XL_G2" "$XL_G3"; do [[ "$g" == open* ]] && printf '%s\n' "${g#open$'\t'}"; done
  return 0
}

xl_status() {
  xl_facts "$@"
  printf 'approved\t%s\nreviewed\t%s\ntested\t%s\n' "$XL_G1" "$XL_G2" "$XL_G3"
}

exloom_gate() {
  local open
  if ! MSYS_NO_PATHCONV=1 git cat-file -e "$2:$(xl_file "$1")" 2>/dev/null; then
    _exloom_block "$3" "branch $1 was started on an earlier exloom and has no record this version reads"; return 1
  fi
  open="$(xl_open "$1" "$2" "$2")"
  [[ -z "$open" ]] && return 0
  _exloom_block "$3" "$(printf '%s' "$open" | paste -sd ';' - | sed 's/;/; /g')"
  return 1
}

_exloom_block() {
  printf 'exloom: cannot %s yet: %s. Run /exloom: it finishes the work or asks the developer.\n' "$1" "$2" >&2
}
