#!/usr/bin/env bash
# exloom library, sourced by the hooks and by scripts/exloom.sh.
# A branch can be pushed when three facts are on its record: a person approved what was built,
# someone other than the author reviewed the final code, and the tests pass with a test shown to catch the change.

export GIT_NO_REPLACE_OBJECTS=1
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'   # Git Bash must not rewrite text that starts with a slash into a Windows path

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
  out="${out//$'\r'$'\n'/$'\n'}"   # see exloom_tool_input: jq on Windows emits CRLF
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

exloom_push_target_branches() {   # every `git push` in the command line, one target per line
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
      -*) allrefs=1; continue ;;   # an option exloom does not know, a shortened --all among them
    esac
    positionals+=( "$t" )
  done
  if [[ $allrefs -eq 1 ]]; then echo "__BLOCK__"; return 0; fi
  if [[ ${#positionals[@]} -ge 2 ]]; then refspecs=( "${positionals[@]:1}" ); fi
  if [[ $deletion -eq 1 ]]; then echo "__DELETE__"; return 0; fi
  if [[ ${#refspecs[@]} -eq 0 ]]; then
    [[ $tagsonly -eq 1 ]] && { echo "__DELETE__"; return 0; }
    cur="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
    # Without a refspec git pushes what its settings say, which may be more than the current branch.
    if [[ $cflag -eq 1 || -z "$cur" || "$cur" == HEAD || "$(git config --get push.default 2>/dev/null)" == matching \
          || -n "$(git config --get-regexp '^remote\..*\.push$' 2>/dev/null)" ]]; then echo "__BLOCK__"; else echo "$cur"; fi
    return 0
  fi
  local r src dst skipnext=0
  for r in "${refspecs[@]}"; do
    if [[ $skipnext -eq 1 ]]; then skipnext=0; continue; fi
    r="${r#\"}"; r="${r%\"}"; r="${r#\'}"; r="${r%\'}"   # strip surrounding quotes
    if [[ "$r" == "tag" ]]; then echo "__DELETE__"; skipnext=1; continue; fi
    if [[ "$r" == ":" || "$r" == "+:" ]]; then echo "__BLOCK__"; continue; fi   # every matching branch
    if [[ "$r" == :* ]]; then echo "__DELETE__"; continue; fi   # :dst = delete
    src="${r%%:*}"; src="${src#+}"
    dst=""; [[ "$r" == *:* ]] && dst="${r#*:}"
    if [[ "$src" == refs/tags/* ]] || { [[ "$src" != refs/heads/* ]] && git show-ref --verify -q "refs/tags/${src}" 2>/dev/null \
       && ! git show-ref --verify -q "refs/heads/${src}" 2>/dev/null; }; then
      if [[ -n "$dst" && "$dst" != refs/tags/* ]]; then echo "__BLOCK__"; else echo "__DELETE__"; fi
      continue
    fi
    src="${src#refs/heads/}"; dst="${dst#refs/heads/}"
    [[ "$src" == HEAD || "$src" == "@" ]] && src="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
    # A protected source renamed onto an unprotected branch carries code no gate has read, unless the remote already has it.
    if [[ -z "$src" || "$src" == HEAD ]] || ! git show-ref --verify -q "refs/heads/${src}" 2>/dev/null \
       || { [[ -n "$dst" && "$dst" != "$src" ]] && exloom_is_protected_branch "$src" && ! exloom_is_protected_branch "$dst" \
            && ! git merge-base --is-ancestor "refs/heads/${src}" "refs/remotes/origin/${src}" 2>/dev/null; }; then echo "__BLOCK__"; continue; fi
    echo "$src"
    # HEAD may have been moved earlier in the same command, so the branch written to is checked as well.
    [[ -n "$dst" && "$dst" != "$src" ]] && git show-ref --verify -q "refs/heads/${dst}" 2>/dev/null && ! exloom_is_protected_branch "$dst" && echo "$dst"
  done
}

# ---------- the record of a branch ----------
# One file per branch, .claude/exloom/<branch>.jsonl, a JSON object per line. Only exloom's hooks and
# scripts/exloom.sh append to it. The push gate reads the committed file.

XL_DIR=".claude/exloom"

_xl_py() { python3 -I -c '' >/dev/null 2>&1; }

xl_in() {   # <dotted.path>: a value of the hook payload held in XL_IN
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

xl_line() {   # key value ...: one JSON object on one line
  if command -v jq >/dev/null 2>&1; then
    jq -cn '[range(0; $ARGS.positional|length; 2) as $i | {($ARGS.positional[$i]): $ARGS.positional[$i+1]}] | add' --args "$@" | tr -d '\r'
  else
    python3 -I -c 'import json,sys
a=sys.argv[1:]; sys.stdout.write(json.dumps(dict(zip(a[::2],a[1::2])),ensure_ascii=False,separators=(",",":"))+"\n")' "$@"
  fi
}

xl_rows() {   # <fact> <field>...: those fields of each line of that fact, tab-separated, read from stdin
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
xl_file() { printf '%s/%s.jsonl' "$XL_DIR" "$1"; }

xl_record() {   # <branch> <tip|disk>: the record as committed at <tip>, or as it is on disk
  if [[ "$2" == disk ]]; then cat "$(xl_file "$1")" 2>/dev/null
  else MSYS_NO_PATHCONV=1 git show "$2:$(xl_file "$1")" 2>/dev/null; fi | tr -d '\r'
}

xl_append() {   # <branch> key value ...: add a line to the branch's record in this folder
  local f; f="$(xl_file "$1")"; shift
  mkdir -p "$(dirname "$f")" 2>/dev/null || return 1
  xl_line "$@" "at" "$(xl_now)" >> "$f"
}

xl_base() {   # <tip>: the commit where the branch left the main line
  local c mb d best="" bd=""
  for c in origin/main origin/master origin/dev origin/develop main master dev develop; do
    [[ "$c" != origin/* && -n "$best" ]] && break   # a local main line only where there is no remote one
    git rev-parse -q --verify "$c^{commit}" >/dev/null 2>&1 || continue
    mb="$(git merge-base "$1" "$c" 2>/dev/null)" || continue
    d="$(git rev-list --count "$mb..$1" 2>/dev/null)" || continue
    if [[ -z "$bd" || "$d" -lt "$bd" ]]; then best="$mb"; bd="$d"; fi
  done
  [[ -n "$best" ]] && printf '%s' "$best"
}

# The same code: two commits that differ in nothing but exloom's own record.
xl_same() { [[ -n "${1:-}" && -n "${2:-}" ]] && git diff --quiet "$1" "$2" -- ':(top)' ':(top,exclude).claude/exloom' 2>/dev/null; }

xl_worktree_of() {   # <branch>: the folder that has it checked out
  git worktree list --porcelain 2>/dev/null | tr -d '\r' | awk -v b="refs/heads/$1" '/^worktree /{w=substr($0,10)} /^branch /{ if (substr($0,8)==b) {print w; exit} }'
}

xl_gate_active() {   # [branch]: the branch has an exloom record, committed or still in its folder
  local br="${1:-}" base w
  [[ -n "$br" ]] || br="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  [[ -n "$br" && "$br" != HEAD ]] || return 1
  git rev-parse -q --verify "refs/heads/$br" >/dev/null 2>&1 || return 1
  w="$(xl_worktree_of "$br")"; [[ -n "$w" && -s "$w/$(xl_file "$br")" ]] && return 0
  base="$(xl_base "refs/heads/$br")"
  [[ -n "$(git log --format=%H ${base:+"$base.."}"refs/heads/$br" -- ":(top)$(xl_file "$br")" ":(top).claude/reviews/$br.md" 2>/dev/null | head -1)" ]]
}

# ---------- the three facts ----------
# xl_facts <branch> <tip> <tip|disk> sets XL_G1, XL_G2 and XL_G3 to "<met|accepted|open><TAB><text>".
# An open fact's text is what a person is asked to accept, word for word.

_xl_accepted() {   # <record> <text> <tip>: a person accepted exactly this, for this code
  local what head
  while IFS=$'\t' read -r what head; do
    [[ "$what" == "$2" ]] && xl_same "$head" "$3" && return 0
  done < <(printf '%s\n' "$1" | xl_rows accepted what head)
  return 1
}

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

  local agent id from to scope verdict n=0 full=0 cov="" last="" pend
  while IFS=$'\t' read -r agent id from to scope verdict; do
    [[ -n "$to" ]] || continue
    n=$((n+1))
    [[ "$scope" == all && "$agent" == exloom:reviewer ]] || continue
    # A review that starts where the branch left the main line, or before it, reads the whole branch.
    if xl_same "$from" "$base" || git merge-base --is-ancestor "$from" "$base" 2>/dev/null; then cov="$to"; last="$verdict"; full=$n
    elif [[ -n "$cov" ]] && xl_same "$from" "$cov"; then cov="$to"; last="$verdict"; fi
  done < <(printf '%s\n' "$rec" | xl_rows review agent id from to scope verdict)
  # A reviewer's CHANGES stands until a reviewer of its own kind approves later: for the reviewer, a later
  # review of the whole branch; for any other kind, a later approval by that kind.
  pend="$(printf '%s\n' "$rec" | xl_rows review agent id verdict | awk -F'\t' -v full="$full" '{n++; v[$2]=$3; at[$2]=n; ty[$2]=$1; if ($3=="APPROVED") ok[$1]=n}
    END{for (k in v) if (v[k]!="APPROVED" && (ty[k]=="exloom:reviewer" ? at[k]>=full : ok[ty[k]]<at[k])) c++; print c+0}')"
  if [[ -n "$cov" ]]; then
    if ! xl_same "$cov" "$tip"; then XL_G2=$'open\tthe code changed after the review'
    elif [[ "$last" == APPROVED && "$pend" == 0 ]]; then XL_G2=$'met\tthe review approved this code'
    else XL_G2=$'open\tthe review left problems open'; fi
  fi

  local head result proof th="" tr="" tp=""
  while IFS=$'\t' read -r head result proof; do th="$head"; tr="$result"; tp="$proof"; done < <(printf '%s\n' "$rec" | xl_rows tests head result proof)
  if [[ -n "$th" ]]; then
    if ! xl_same "$th" "$tip"; then XL_G3=$'open\tthe code changed after the tests ran'
    elif [[ "$tr" != PASSED ]]; then XL_G3=$'open\tthe tests fail'
    else case "$tp" in
      PROVED) XL_G3="$(printf 'met\tthe tests passed at %s, and a new test fails without the change' "${th:0:12}")" ;;
      CARRIED) XL_G3="$(printf 'met\tthe tests passed at %s; the proof from earlier on the branch still holds' "${th:0:12}")" ;;
      NOT_TESTABLE) XL_G3="$(printf 'met\tthe tests passed at %s; the change has nothing a test could notice' "${th:0:12}")" ;;
      NOT_RUNNABLE) XL_G3="$(printf 'met\tthe tests passed at %s; the new tests cannot be built without the change' "${th:0:12}")" ;;
      *) XL_G3=$'open\tno test is shown to catch the change' ;;
    esac; fi
  fi

  local g
  for g in XL_G1 XL_G2 XL_G3; do
    [[ "${!g}" == open* ]] && _xl_accepted "$rec" "${!g#open$'\t'}" "$tip" && printf -v "$g" 'accepted\ta person accepted that %s' "${!g#open$'\t'}"
  done
  return 0
}

xl_open() {   # <branch> <tip> <tip|disk>: the text of each fact still open, one per line
  local g; xl_facts "$@"
  for g in "$XL_G1" "$XL_G2" "$XL_G3"; do [[ "$g" == open* ]] && printf '%s\n' "${g#open$'\t'}"; done
  return 0
}

xl_status() {   # <branch> <tip> <tip|disk>: the three facts, one per line
  xl_facts "$@"
  printf 'approved\t%s\nreviewed\t%s\ntested\t%s\n' "$XL_G1" "$XL_G2" "$XL_G3"
}

exloom_gate() {   # <branch> <tip> <action>: 0 when the three facts are on record for the code at <tip>
  local open
  if ! MSYS_NO_PATHCONV=1 git cat-file -e "$2:$(xl_file "$1")" 2>/dev/null; then
    _exloom_block "$3" "branch $1 was started on an earlier exloom and has no record this version reads"; return 1
  fi
  open="$(xl_open "$1" "$2" "$2")"
  [[ -z "$open" ]] && return 0
  _exloom_block "$3" "$(printf '%s' "$open" | paste -sd ';' - | sed 's/;/; /g')"
  return 1
}

_exloom_block() {   # <action> <what is open>
  printf 'exloom: cannot %s yet: %s. Run /exloom: it finishes the work or asks the developer.\n' "$1" "$2" >&2
}
