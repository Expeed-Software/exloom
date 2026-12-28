#!/usr/bin/env bash
# exloom gate library. Sourced by the hooks, the recorders and /exloom.
# A push needs three guarantees, each read from a recorded event and never from checklist text:
#   G1 a person approved the spec, G2 the final code was reviewed, G3 the tests pass.

# Internal state starts empty: nothing the caller's environment holds may stand in for what is read here.
unset ${!_EXLOOM_@}
EXLOOM_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
export GIT_NO_REPLACE_OBJECTS=1
[[ "${OSTYPE:-}" == msys* || "${OSTYPE:-}" == cygwin* ]] && export -n HOSTNAME 2>/dev/null   # only Git Bash's login profile exports it; tests run as an IDE or CI would run them
[[ -r "$EXLOOM_LIB_DIR/policy.sh" ]] && . "$EXLOOM_LIB_DIR/policy.sh"
_EXLOOM_SCRATCH='\.playwright-mcp|\.superpowers|node_modules|\.pytest_cache|__pycache__|\.ruff_cache|\.venv|dist|build|\.gradle|bin|obj|\.dart_tool|\.angular|target|coverage|htmlcov|\.tox|\.nox|venv|\.eggs|\.mypy_cache|TestResults|\.next|\.nuxt|\.turbo|\.parcel-cache'
_EXLOOM_SCRATCH_ANY='[^/ ]*\.egg-info|[^/ ]*\.dist-info|__pycache__|node_modules|\.pytest_cache|\.mypy_cache|\.ruff_cache'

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

exloom_strip_heredocs() {
  local s="$1" pre rest tag
  s="$(printf '%s' "$s" | sed -E "s/<<<[[:space:]]*(\"[^\"]*\"|'[^']*'|[^[:space:];&|]*)/ /g")"
  while [[ "$s" == *"<<"* ]]; do
    pre="${s%%<<*}"
    rest="${s#*<<}"
    rest="${rest#-}"                       # <<- strips leading tabs in the body
    rest="${rest#"${rest%%[![:space:]]*}"}" # skip space between << and the tag
    tag="${rest%%[[:space:]]*}"
    tag="${tag//\'/}"; tag="${tag//\"/}"
    if [[ -z "$tag" ]]; then s="$pre"; break; fi
    rest="${rest#*"$tag"}"
    if [[ "$rest" == *" $tag "* ]]; then
      s="$pre ${rest#*" $tag "}"
    else
      s="$pre"   # unterminated body: nothing after it can be a target
    fi
  done
  printf '%s' "$s"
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

_exloom_branch_tip() { git rev-parse -q --verify "refs/heads/$1" >/dev/null 2>&1 && printf 'refs/heads/%s' "$1" || printf HEAD; }
exloom_is_protected_branch() {
  local br="$1"
  [[ -z "$br" || "$br" == "HEAD" ]] && return 0
  case "$br" in main|master|dev|develop) return 0 ;; esac
  return 1
}

exloom_gate_active() {   # exloom_gate_active [branch]
  local br="${1:-}" base="" range fp=--first-parent
  git rev-parse --show-toplevel >/dev/null 2>&1 || return 1
  [[ -n "$br" ]] || br="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  [[ -n "$br" && "$br" != "HEAD" ]] || return 1
  git rev-parse --verify --quiet "$br" >/dev/null 2>&1 || return 1
  base="$(exloom_fork_point "$br" 2>/dev/null)"
  if [[ -n "$base" ]]; then range="${base}..${br}"; else range="$br"; fp=""; fi
  [[ -n "$(git log ${fp:+"$fp"} --format=%H "$range" \
             -- ':(top,glob).claude/reviews/*.md' ':(top,glob).claude/reviews/**/*.md' \
             2>/dev/null | head -1)" ]]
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

exloom_recorded_base() {   # exloom_recorded_base <tip>
  local tip="$1" branch file val
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 0
  [[ -n "$branch" && "$branch" != "HEAD" ]] || return 0
  file=".claude/reviews/${branch}.md"
  val="$(MSYS_NO_PATHCONV=1 git show "${tip}:${file}" 2>/dev/null \
         | sed -n 's/^\*\*Base branch:\*\*[[:space:]]*//p' | head -1 \
         | tr -d '\r' | tr -d '[:space:]')"
  case "${val:-}" in ''|'<'*|auto|AUTO|Auto) return 0 ;; esac
  printf '%s' "$val"
}

exloom_own_base() {   # exloom_own_base <from> <to>
  local fork t
  fork="$(exloom_fork_point "$2" 2>/dev/null)"
  if [[ -n "$fork" ]] && ! git merge-base --is-ancestor "$fork" "$1" 2>/dev/null      && t="$(git merge-tree --write-tree "$1" "$fork" 2>/dev/null)" && [[ -n "$t" ]]; then
    printf '%s' "${t%%$'
'*}"; return 0
  fi
  printf '%s' "$1"
}

# The branch checked out here and its commit, read from git's own files: sets _EXLOOM_BR and _EXLOOM_HEAD.
# Either is empty when it cannot be read that way (a detached HEAD, a packed ref); callers then ask git.
_exloom_head_fast() {
  local g=.git h=""
  _EXLOOM_BR=""; _EXLOOM_HEAD=""
  if [[ -f .git ]]; then IFS= read -r g < .git || true; g="${g%$'\r'}"; [[ "$g" == 'gitdir: '* ]] || return 0; g="${g#gitdir: }"; fi
  [[ -f "$g/HEAD" ]] || return 0
  IFS= read -r h < "$g/HEAD" || true; h="${h%$'\r'}"
  [[ "$h" == 'ref: refs/heads/'* ]] || return 0
  _EXLOOM_BR="${h#ref: refs/heads/}"
  [[ -f "$g/commondir" ]] && { IFS= read -r h < "$g/commondir" || true; h="${h%$'\r'}"; case "$h" in /*|[A-Za-z]:*) g="$h" ;; *) g="$g/$h" ;; esac; }
  [[ -f "$g/refs/heads/$_EXLOOM_BR" ]] || return 0
  IFS= read -r h < "$g/refs/heads/$_EXLOOM_BR" || true; h="${h%$'\r'}"
  [[ "$h" =~ ^[0-9a-f]{40}$ ]] && _EXLOOM_HEAD="$h"
  return 0
}
exloom_fork_point() {   # exloom_fork_point <tip>
  local tip="$1" out sha="" br="" line bl="" key i n=0 msg=""
  _exloom_head_fast; br="$_EXLOOM_BR"
  if [[ "$tip" =~ ^[0-9a-f]{40}$ ]]; then sha="$tip"
  elif [[ "$tip" == HEAD && -n "$_EXLOOM_HEAD" ]]; then sha="$_EXLOOM_HEAD"
  else sha="$(git rev-parse -q --verify "$tip^{commit}" 2>/dev/null)"; sha="${sha%$'\r'}"; fi
  [[ -n "$br" ]] || br="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  if [[ -n "$br" && -f ".claude/reviews/$br.md" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      line="${line%$'\r'}"; [[ "$line" == '**Base branch:**'* ]] && { bl="$line"; break; }
    done < ".claude/reviews/$br.md"
  fi
  key="$sha|$bl|${_EXLOOM_FP_NOREC:-}"
  [[ -n "${_EXLOOM_FP_TIP+x}" ]] && n=${#_EXLOOM_FP_TIP[@]}
  for ((i = 0; i < n && ${#sha} > 0; i++)); do
    [[ "${_EXLOOM_FP_TIP[$i]}" == "$key" && -n "${_EXLOOM_FP[$i]:-}" ]] || continue
    printf '%s' "${_EXLOOM_FP_MSG[$i]:-}" >&2; printf '%s' "${_EXLOOM_FP[$i]}"; return 0
  done

  local cand mb dist best="" best_dist="" best_cand="" existing recorded=""

  recorded="$(exloom_recorded_base "$tip")"
  existing="$(git for-each-ref --format='%(if)%(symref)%(then)%(else)%(refname)%(end)' refs/remotes/origin refs/heads 2>/dev/null | sed -e '/^$/d' -e 's#^refs/remotes/##' -e 's#^refs/##')"   # no symbolic refs; local branches as heads/<name>, so a local origin/x is not the remote one

  if [[ -n "$recorded" ]]; then
    case "
${existing}
" in
      *"
${recorded}
"*|*"
heads/${recorded}
"*) ;;
      *) msg+="exloom: the checklist records base branch '${recorded}', which is not a ref here - deriving from the built-in candidates instead"$'\n'
         recorded="" ;;
    esac
  fi
  # The checklist is the branch's own file: where a trunk exists it may name a base only among the trunk's protected branches.
  if [[ -n "$recorded" ]]; then
    if [[ -n "${_EXLOOM_FP_NOREC:-}" || "${recorded#origin/}" == "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" ]]; then recorded=""
    elif [[ "$recorded" != origin/* ]] && printf '%s\n' "$existing" | grep -q '^origin/'; then
      msg+="exloom: the checklist records base branch '${recorded}'; with a remote, only an origin/ branch can be a base - deriving from the built-in candidates instead"$'\n'
      recorded=""
    elif printf '%s\n' "$existing" | grep -qxE '(origin/|heads/)?(main|master|dev|develop|development|trunk)' \
         && ! _EXLOOM_FP_NOREC=1 exloom_is_protected_branch "${recorded#origin/}"; then
      msg+="exloom: the checklist records base branch '${recorded}', which is not main, master, dev or develop - deriving from the built-in candidates instead"$'\n'
      recorded=""
    fi
  fi
  local pass cands
  for pass in origin local; do
    if [[ "$pass" == "origin" ]]; then
      cands="$recorded origin/main origin/master origin/dev origin/develop origin/development origin/trunk"
    else
      cands="main master dev develop development trunk"
    fi
    for cand in $cands; do
      local ref="refs/heads/$cand" seen="heads/$cand"; [[ "$cand" == origin/* ]] && ref="refs/remotes/$cand" seen="$cand"
      case "
${existing}
" in *"
${seen}
"*) ;; *) continue ;; esac
      mb="$(git merge-base "$tip" "$ref" 2>/dev/null)" || continue
      [[ -n "$mb" ]] || continue
      dist="$(git rev-list --count "${mb}..${tip}" 2>/dev/null)" || continue
      [[ "$dist" =~ ^[0-9]+$ ]] || continue
      if [[ -z "$best_dist" || "$dist" -lt "$best_dist" ]]; then
        best="$mb"; best_dist="$dist"; best_cand="$cand"
        [[ "$dist" -eq 0 ]] && break
      fi
    done
    [[ -n "$best" ]] && break
  done
  [[ -n "$best" ]] || { printf '%s' "$msg" >&2; return 1; }
  [[ "$pass" == "local" ]] && msg+="exloom: no origin/ base branch here; deriving from a local branch, which may be nearer HEAD than the real base"$'\n'
  [[ -n "$msg" ]] && msg+="exloom: using the fork point with ${best_cand} ($(git rev-parse --short "$best" 2>/dev/null)) as the base"$'\n'
  if [[ -n "$sha" ]]; then i=$(( ${_EXLOOM_FP_NEXT:-0} % 6 )); _EXLOOM_FP_NEXT=$(( i + 1 )); _EXLOOM_FP_TIP[$i]="$key"; _EXLOOM_FP[$i]="$best"; _EXLOOM_FP_MSG[$i]="$msg"; fi
  printf '%s' "$msg" >&2; printf '%s' "$best"
}

exloom_verdict_dir() { printf '%s' "${1%.md}.verdicts"; }

exloom_config() { bash "$(dirname "${BASH_SOURCE[0]}")/../scripts/config.sh" "$@"; }   # init | show | set | list | convert
exloom_test_command() { exloom_opt test_command "${1:-HEAD}" 2>/dev/null | head -1; }   # [disk|commit]
exloom_test_command_id() {   # [disk|commit]: what a person's confirmation and a test run are bound to
  local c; c="$(exloom_test_command "${1:-HEAD}")"; [[ -n "$c" ]] && printf '%s\n' "$c" | git hash-object --stdin 2>/dev/null
}
exloom_test_command_unconfirmed() {   # <checklist> <tip> <worktree 0|1> [disk]: disk reads the working file
  local base want old
  base="$(exloom_fork_point "$2" 2>/dev/null)"; [[ -n "$base" ]] || return 1
  want="$(exloom_test_command_id "$([[ "${4:-}" == disk ]] && echo disk || echo "$2")")"; [[ -n "$want" ]] || return 1
  old="$(exloom_test_command_id "$base")"; [[ -n "$old" ]] || old="$(printf '%s\n' "$(git show "$base:.claude/exloom-test-command" 2>/dev/null | tr -d '\r' | head -1)" | git hash-object --stdin 2>/dev/null)"
  [[ "$want" == "$old" ]] && return 1
  ! _exloom_person_log "$1" "$2" "$3" | grep -qF "\"key\":\"test-command\",\"answer\":\"$want\""
}

exloom_ignored_settings() {   # exloom_ignored_settings <branch>
  printf '%s\n' ".claude/reviews/${1}.md" ".claude/reviews/${1}.verdicts/l1-reviewer.json" \
    .exloom.yml \
    | git check-ignore --no-index --stdin 2>/dev/null
}

exloom_bypass_receipt() {
  local action="${1:-unknown}" root branch sha who when file
  root="$(git rev-parse --show-toplevel 2>/dev/null)" || return 0
  [[ -n "$root" ]] || return 0
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null || true)"
  [[ -n "$branch" && "$branch" != "HEAD" ]] || return 0
  exloom_gate_active "$branch" || return 0
  sha="$(git rev-parse HEAD 2>/dev/null || true)"
  who="$(git config user.name 2>/dev/null || true)"
  when="$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)"

  action="$(printf '%s' "$action" | tr -cd 'A-Za-z0-9:._ -' | cut -c1-120)"
  who="$(printf '%s' "$who" | tr -cd 'A-Za-z0-9@:._ -' | cut -c1-200)"

  file="${root}/.claude/reviews/${branch}.bypass.json"
  mkdir -p "$(dirname "$file")" 2>/dev/null || return 0
  printf '{"bypass":"EXLOOM_REVIEW_SKIP","action":"%s","branch":"%s","head":"%s","by":"%s","at":"%s"}\n' \
    "$action" "$branch" "$sha" "$who" "$when" >> "$file" 2>/dev/null || return 0

  echo "exloom: bypass recorded in .claude/reviews/${branch}.bypass.json — commit it with the change, and write the reason in the checklist's 'Escape hatches used' section. Nothing verifies either; both exist so the next reader can see this happened." >&2
  return 0
}

exloom_security_surface() {   # exloom_security_surface <base> <tip>
  local base="$1" tip="$2" files
  files="$(git diff --no-ext-diff --no-textconv --name-only "$base" "$tip" -- . ':(exclude).claude/reviews' 2>/dev/null)"
  [[ -n "$files" ]] || return 1

  if printf '%s\n' "$files" | grep -Eq '(^|/)(package\.json|package-lock\.json|yarn\.lock|pnpm-lock\.yaml|pom\.xml|build\.gradle(\.kts)?|gradle/libs\.versions\.toml|requirements[^/]*\.txt|Pipfile(\.lock)?|poetry\.lock|pyproject\.toml|go\.mod|go\.sum|Cargo\.(toml|lock)|Gemfile(\.lock)?|composer\.(json|lock)|.*\.csproj|packages\.lock\.json|pubspec\.(yaml|lock)|Directory\.Packages\.props)$'; then
    return 0
  fi

  if git diff --no-ext-diff --no-textconv -U0 "$base" "$tip" -- . ':(exclude).claude/reviews' 2>/dev/null \
     | grep -Eq '^\+.*(ObjectInputStream|readObject\(|XMLDecoder|yaml\.load\(|pickle\.loads?\(|cPickle\.loads?\(|Marshal\.load|unserialize\(|JsonConvert\.DeserializeObject|BinaryFormatter|TypeNameHandling|SnakeYAML|readValue\(.*Object\.class)'; then
    return 0
  fi
  return 1
}


exloom_hooks_are_crlf() {   # exloom_hooks_are_crlf [plugin-root]
  local root="${1:-}" f a b
  [[ -n "$root" ]] || root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)"
  f="${root}/hooks/lib.sh"
  [[ -f "$f" ]] || return 1
  a="$(head -5 "$f" 2>/dev/null | wc -c)"
  b="$(head -5 "$f" 2>/dev/null | tr -d '\r' | wc -c)"
  [[ "$a" -ne "$b" ]]
}


# A builder's word that a path is generated is only a proposal, noted beside the review records: a person's click decides.
# Only a path that is untracked and holds no tracked file is taken; anything else is passed over.
exloom_propose_left_out() {   # <checklist> <paths, one per line>; the paths taken are left in _EXLOOM_LEFT
  local v p n=0
  _EXLOOM_LEFT=""
  [[ -n "$2" ]] || return 0
  v="$(exloom_verdict_dir "$1")"
  while IFS= read -r p; do
    p="${p%$'\r'}"; p="${p#./}"; p="${p%/}"
    [[ "$p" =~ ^[A-Za-z0-9_@+][A-Za-z0-9_@+./-]*$ && "$p" != *..* && "$p" != .claude && "$p" != .claude/* && "$p" != .git && "$p" != .git/* ]] || continue
    [[ -e "$p" && -z "$(git ls-files -- "$p" 2>/dev/null | head -1)" && -n "$(git ls-files --others --exclude-standard -- "$p" 2>/dev/null | head -1)" ]] || continue
    (( ++n <= 30 )) || break
    mkdir -p "$v" 2>/dev/null || return 0
    grep -qxF -- "$p" "$v/left-out.txt" 2>/dev/null || printf '%s\n' "$p" >> "$v/left-out.txt"
    _EXLOOM_LEFT+="${_EXLOOM_LEFT:+ }$p"
  done <<< "$2"
  return 0
}
# A click covers a path as it was: its untracked files by name and content. Anything added or changed there asks again.
exloom_path_print() {   # <path>; fails unless every file under it is named plainly and hashed
  local l h; l="$(git ls-files --others -- "$1" 2>/dev/null | LC_ALL=C sort)"; [[ -n "$l" ]] || return 1
  [[ "$l" != \"* && "$l" != *$'\n"'* && "$l" != */ && "$l" != *$'/\n'* ]] || return 1
  h="$(printf '%s\n' "$l" | git hash-object --no-filters --stdin-paths 2>/dev/null)" || return 1
  [[ "$(printf '%s\n' "$l" | grep -c .)" -eq "$(printf '%s\n' "$h" | grep -c '^[0-9a-f]\{40\}$')" ]] || return 1
  printf '%s\n%s\n' "$l" "$h" | git hash-object --stdin
}
_exloom_left_ok() {   # [all]: the paths a person left out of git on this branch, still as they were; with all, those proposed too
  local b p h; _exloom_head_fast; b="${_EXLOOM_BR:-$(git rev-parse --abbrev-ref HEAD 2>/dev/null)}"
  _exloom_person_log ".claude/reviews/$b.md" "$(exloom_review_tip)" 0 \
    | sed -n 's/.*"key":"leave-out","answer":"leave","path":"\([^"]*\)","print":"\([0-9a-f]\{40\}\)".*/\1 \2/p' \
    | while read -r p h; do [[ "$(exloom_path_print "$p")" == "$h" ]] && printf '%s\n' "$p"; done
  [[ -z "${1:-}" ]] || tr -d '\r' 2>/dev/null < ".claude/reviews/$b.verdicts/left-out.txt"
}
_exloom_dirty_lines() {
  git status --porcelain -- . ':(exclude).claude/reviews' 2>/dev/null \
    | grep -vE "^\?\? (${_EXLOOM_SCRATCH})/$" | grep -vE "^\?\? ([^ ]*/)?(${_EXLOOM_SCRATCH_ANY})/$"
}
exloom_work_is_dirty() {
  local left ok l p
  left="$(_exloom_dirty_lines)"; [[ -n "$left" ]] || return 1
  ok="$(_exloom_left_ok all)"; [[ -n "$ok" ]] || return 0
  while IFS= read -r l; do
    p="${l#\?\? }"; p="${p%/}"
    [[ "$l" == '?? '* ]] && grep -qxF -- "$p" <<< "$ok" || return 0
  done <<< "$left"
  return 1
}
# The paths a person is to decide on: what the builder called generated, when nothing else is uncommitted.
exloom_leftover() {   # <branch>
  local v=".claude/reviews/$1.verdicts" left ok l p out=""
  [[ -s "$v/left-out.txt" ]] || return 0
  left="$(_exloom_dirty_lines)"; [[ -n "$left" ]] || return 0
  ok="$(_exloom_left_ok)"
  while IFS= read -r l; do
    [[ "$l" == '?? '* ]] || return 0
    p="${l#\?\? }"; p="${p%/}"
    grep -qxF -- "$p" <<< "$ok" && continue
    tr -d '\r' < "$v/left-out.txt" | grep -qxF -- "$p" || return 0
    out+="$p"$'\n'
  done <<< "$left"
  printf '%s' "$out"
}

exloom_round_count() {   # exloom_round_count <checklist> <tip>
  local vdir committed working d f
  vdir="$(exloom_verdict_dir "$1")"
  d="$( { MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/dispatches.jsonl" 2>/dev/null; cat "${vdir}/dispatches.jsonl" 2>/dev/null; } \
    | grep -F '"agent":"l1-reviewer","key":"final"' | sed -n 's/.*"dispatch_head":"\([0-9a-f]*\)".*/\1/p' | sort -u | awk 'END{print NR}')"
  f="$( { MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/dispatches.jsonl" 2>/dev/null; cat "${vdir}/dispatches.jsonl" 2>/dev/null; } \
    | grep -F '"agent":"fixer","key":"final"' | sed -n 's/.*"tool_use_id":"\([^"]*\)".*/\1/p' | sort -u | awk 'END{print NR}')"
  [[ "$f" -gt 0 ]] && { printf '%s\n' $(( f + 1 )); return 0; }   # each fixer pass is a round, even one that changed nothing
  if [[ "$d" -gt 0 ]]; then printf '%s\n' "$d"; return 0; fi
  committed="$(MSYS_NO_PATHCONV=1 git show "${2}:${vdir}/l1-reviewer.json" 2>/dev/null || true)"
  working="$(cat "${vdir}/l1-reviewer.json" 2>/dev/null || true)"
  printf '%s\n%s\n' "$committed" "$working" \
    | sed -n 's/.*"head"[[:space:]]*:[[:space:]]*"\([0-9a-f]\{7,40\}\)".*/\1/p' \
    | sort -u | awk 'END{print NR}'
}


exloom_diff_adds_behaviour() {   # exloom_diff_adds_behaviour <from> <to>
  _EXLOOM_ADDED_ONLY=1 exloom_diff_is_behavioural "$1" "$2"
}

exloom_diff_is_behavioural() {
  local from="$1" to="$2" files f ext body line stripped marker rest

  if git diff --no-ext-diff --no-textconv --numstat "$from" "$to" -- . ':(exclude).claude/reviews' "${@:3}" 2>/dev/null \
     | grep -qE '^-[[:space:]]+-[[:space:]]'; then
    return 0
  fi
  local meta_re='^(old mode|new mode|rename from|rename to|deleted file|new file) '
  [[ -n "${_EXLOOM_ADDED_ONLY:-}" ]] && meta_re='^(old mode|new mode|rename from|rename to|new file) '
  if git diff --no-ext-diff --no-textconv --no-color "$from" "$to" -- . ':(exclude).claude/reviews' "${@:3}" 2>/dev/null \
     | grep -qE "$meta_re"; then
    return 0
  fi

  files="$(git -c core.quotepath=false diff --no-ext-diff --no-textconv --name-only "$from" "$to" -- . ':(exclude).claude/reviews' "${@:3}" 2>/dev/null)"
  [[ -n "$files" ]] || return 1

  while IFS= read -r f; do
    [[ -n "$f" ]] || continue
    ext="${f##*.}"
    case "$ext" in
      py|rb|yaml|yml|toml|ini|cfg|conf|tf|Dockerfile|dockerfile|gitignore|env)
        marker='#' ;;
      sh|bash|zsh)
        marker='' ;;
      java|kt|kts|scala|groovy|js|jsx|ts|tsx|mjs|cjs|go|swift|dart|php|c|h|cc|cpp|hpp|cs|rs|proto)
        marker='//' ;;
      sql|hs|lua|elm)      marker='--' ;;
      *)                   marker='' ;;   # unknown language: nothing is a comment
    esac

    body="$(git diff --no-ext-diff --no-textconv --no-color --ignore-space-at-eol --ignore-blank-lines "$from" "$to" -- "$f" 2>/dev/null)" || return 0
    while IFS= read -r line; do
      case "$line" in
        '+++ '*|'--- '*|'@@'*|'diff --git '*|'index '*) continue ;;
        '+'*) ;;
        '-'*) [[ -n "${_EXLOOM_ADDED_ONLY:-}" ]] && continue ;;
        *) continue ;;
      esac
      stripped="${line:1}"
      stripped="${stripped#"${stripped%%[![:space:]]*}"}"
      [[ -z "$stripped" ]] && continue

      case "$marker" in
        '#')  case "$stripped" in '#!'*) return 0 ;; '#'*) continue ;; esac ;;
        '//') case "$stripped" in '//go:'*|*\\|*'\u'*|*'?>'*) return 0 ;; '//'*) continue ;; esac ;;
        '--') case "$stripped" in '--[['*|'--]]'*) return 0 ;; '--'*) continue ;; esac ;;
      esac
      return 0
    done <<< "$body"
  done <<< "$files"
  return 1
}

exloom_spec_criteria() {   # exloom_spec_criteria <spec.md>
  local fnum
  fnum="$(basename "$1" | sed -n 's/^F-\{0,1\}\([0-9][0-9]*\).*/\1/p')"
  [[ -n "$fnum" ]] || fnum="$(tr -d '\r' 2>/dev/null < "$1" | sed -n 's/^ref:[[:space:]]*F-\([0-9][0-9]*\).*/\1/p' | head -1)"
  [[ -n "$fnum" ]] || return 1
  tr -d '\r' < "$1" | awk -v f="$fnum" '
    /^R-[0-9]+/ { r=$0; sub(/^R-/, "", r); sub(/[^0-9].*/, "", r) }
    /^[[:space:]]*AC-[0-9]+/ && r!="" { a=$0; sub(/^[[:space:]]*AC-/, "", a); sub(/[^0-9].*/, "", a); print "F-" f "/R-" r "/AC-" a }'
}

exloom_spec_existing() {   # exloom_spec_existing <spec.md>
  local refs
  refs="$(exloom_spec_criteria "$1")" || return 1
  tr -d '\r' < "$1" | awk '
    /^R-[0-9]+/ { r=$0; sub(/^R-/, "", r); sub(/[^0-9].*/, "", r) }
    /^[[:space:]]*AC-[0-9]+/ && r!="" && /·[[:space:]]*existing([[:space:]]|$)/ { a=$0; sub(/^[[:space:]]*AC-/, "", a); sub(/[^0-9].*/, "", a); print "/R-" r "/AC-" a }' \
    | while IFS= read -r t; do printf '%s\n' "$refs" | grep -E "^F-[0-9]+${t}\$"; done
}

_exloom_matrix_table() {   # _exloom_matrix_table <matrix> [spec.md]
  local m="$1" c
  printf '| Criterion | Test | Fails without the change | Passes with it |\n|---|---|---|---|\n'
  printf '%s' "$m" | tr ';' '\n' | awk -F'=' 'NF==3 { printf "| %s | %s | %s | yes |\n", $1, $2, $3 }'
  [[ -n "${2:-}" && -f "${2:-}" ]] || return 0
  while IFS= read -r c; do
    [[ -n "$c" ]] || continue
    case ";${m}" in *";${c}="*) ;; *) printf '| %s | — | open | — |\n' "$c" ;; esac
  done < <(exloom_spec_criteria "$2")
}

exloom_spec_fingerprint() {   # exloom_spec_fingerprint [file]
  local f="${1:-}" tmp="" h=""
  if [[ -z "$f" ]]; then tmp="$(mktemp)" || return 1; cat > "$tmp"; f="$tmp"; fi
  [[ "$(tr -d '[:space:]' 2>/dev/null < "$f" | head -c 1 | wc -c)" -gt 0 ]] && h="$(tr -d '\r' < "$f" \
    | awk '{l[NR]=$0} END {e=0; if (l[1] ~ /^---[ \t]*$/) for (i=2; i<=NR; i++) if (l[i] ~ /^---[ \t]*$/) {e=i; break}
           for (i=2; i<e; i++) if (l[i] ~ /^status:/) {
             if (l[i] ~ /^status:[ \t]*(draft|approved)[ \t]*(#[ \t]*draft \| approved \| superseded \| built[ \t]*)?$/) l[i]="status: approved"; break}
           for (i=1; i<=NR; i++) print l[i]}' \
    | git hash-object --stdin 2>/dev/null)"
  [[ -n "$tmp" ]] && rm -f "$tmp"
  [[ -n "$h" ]] && printf '%s\n' "$h"
}

exloom_branch_identity() {   # <tip>
  local fk t="$1" i n=0 out; fk="$(exloom_fork_point "$1" 2>/dev/null)"; [[ -n "$fk" ]] || return 1
  if [[ "$t" == HEAD ]]; then _exloom_head_fast; t="${_EXLOOM_HEAD:-HEAD}"; fi
  [[ -n "${_EXLOOM_BI_KEY+x}" ]] && n=${#_EXLOOM_BI_KEY[@]}
  for ((i = 0; i < n; i++)); do [[ "${_EXLOOM_BI_KEY[$i]}" == "$fk|$t" ]] && { printf '%s\n' "${_EXLOOM_BI[$i]}"; return 0; }; done
  out="$(git rev-list --first-parent --topo-order --reverse "$fk..$1" 2>/dev/null | head -1)"
  # Two commits name one answer for good, so only a full commit id is kept.
  if [[ "$t" =~ ^[0-9a-f]{40}$ && -n "$out" ]]; then i=$(( ${_EXLOOM_BI_NEXT:-0} % 6 )); _EXLOOM_BI_NEXT=$(( i + 1 )); _EXLOOM_BI_KEY[$i]="$fk|$t"; _EXLOOM_BI[$i]="$out"; fi
  [[ -z "$out" ]] || printf '%s\n' "$out"
}

_exloom_person_log() {   # <checklist> <tip> <worktree 0|1>
  local v id; v="$(exloom_verdict_dir "$1")"; id="$(exloom_branch_identity "$2")"; [[ -n "$id" ]] || return 0
  { if [[ "$3" == 1 ]]; then cat "$v/person-input.jsonl"; else MSYS_NO_PATHCONV=1 git show "$2:$v/person-input.jsonl"; fi; } 2>/dev/null \
    | tr -d '\r' | grep -F "\"branch\":\"$id\""
}

_exloom_person_choice() {   # <checklist> <work-type|quick-fix> <tip> <worktree 0|1>: a person's click, else a headless run's own choice
  local a; a="$(_exloom_person_log "$1" "$3" "$4" | sed -n "s/.*\"check\":\"person-choice\",\"key\":\"$2\",\"answer\":\"\([^\"]*\)\".*/\1/p" | tail -1)"
  [[ -n "$a" ]] || a="$({ if [[ "$4" == 1 ]]; then cat "$(exloom_verdict_dir "$1")/headless.jsonl"; else MSYS_NO_PATHCONV=1 git show "$3:$(exloom_verdict_dir "$1")/headless.jsonl"; fi; } 2>/dev/null \
    | tr -d '\r' | grep -F "\"branch\":\"$(exloom_branch_identity "$3")\"" | sed -n "s/.*\"what\":\"choice:$2\",\"fingerprint\":\"\([^\"]*\)\".*/\1/p" | tail -1)"
  printf '%s' "$a"
}
exloom_headless_choose() {   # <branch> <key> <answer>: a run with nobody to ask answers a start question itself, on the record
  local cl=".claude/reviews/$1.md"
  _exloom_headless_ok || { echo "exloom: a person is here to answer" >&2; return 2; }
  git cat-file -e "HEAD:$cl" 2>/dev/null || { echo "exloom: commit the checklist first (/review-init)" >&2; return 2; }
  case "$2|$3" in "work-type|New feature"|"work-type|Bug fix"|"work-type|Change to existing code"|quick-fix\|Yes|quick-fix\|No|prove\|"Prove it"|prove\|"Skip it"|smoke\|"Waive it") ;;
    *) echo "exloom: no start question $2 with the answer $3" >&2; return 2 ;; esac
  _exloom_headless_record "$cl" "$(exloom_review_tip)" "choice:$2" "$3"; return 0
}

exloom_work_type() {   # <checklist> <tip> <worktree 0|1>
  local a; a="$(_exloom_person_choice "$1" work-type "$2" "$3" | tr '[:upper:]' '[:lower:]')"
  printf '%s' "${a:-new feature}"
}


exloom_set_up() { git cat-file -e "HEAD:$EXLOOM_POLICY_FILE" 2>/dev/null; }   # the repository's options are committed
exloom_no_person() { case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) return 0 ;; esac; return 1; }   # a headless or SDK run
exloom_unattended() { exloom_no_person; }

_EXLOOM_HEADLESS_BY="a run started with nobody to ask"
_exloom_headless_ok() { exloom_no_person; }   # the person who starts the run chooses it

_exloom_headless_record() {   # <checklist> <tip> <what> <fingerprint>: 0 once the record is in <tip>, whoever reads it; only a headless run writes one
  local v line id; v="$(exloom_verdict_dir "$1")"; id="$(exloom_branch_identity "$2")"
  line="{\"check\":\"headless-approval\",\"what\":\"$3\",\"fingerprint\":\"$4\""
  [[ "$3" == choice:* ]] || { MSYS_NO_PATHCONV=1 git show "$2:$v/headless.jsonl" 2>/dev/null | grep -F "$line" | grep -qF "\"branch\":\"$id\"" && return 0; }
  _exloom_headless_ok || return 1
  mkdir -p "$v" 2>/dev/null; { MSYS_NO_PATHCONV=1 git show "$2:$v/headless.jsonl"; cat "$v/headless.jsonl"; } 2>/dev/null | grep -F "{\"check\":\"headless-approval\",\"what\":\"$3\"," | grep -F "\"branch\":\"$id\"" | tail -1 | grep -qF "$line" \
    || printf '%s,"by":"%s","branch":"%s","at":"%s"}\n' "$line" "$_EXLOOM_HEADLESS_BY" "$id" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/headless.jsonl"
  return 1
}


_exloom_person_spoke_after() {   # _exloom_person_spoke_after <checklist> <tip> <worktree 0|1> <spec>
  local v fork want seen
  v="$(exloom_verdict_dir "$1")"
  fork="$(exloom_fork_point "$2" 2>/dev/null)" || return 1
  [[ -n "$fork" && -n "$(git log -1 --format=%H "$fork..$2" -- "$4" 2>/dev/null)" ]] || return 1
  MSYS_NO_PATHCONV=1 git cat-file -e "$2:$4" 2>/dev/null || return 1
  want="$(MSYS_NO_PATHCONV=1 git show "$2:$4" 2>/dev/null | exloom_spec_fingerprint)"
  seen="$(_exloom_person_log "$1" "$2" "$3" | sed -n 's/.*"spec":"\([0-9a-f]\{40,64\}\)".*/\1/p')"
  [[ -n "$want" && -n "$seen" ]] && printf '%s\n' "$seen" | grep -qxF "$want"
}

exloom_review_tip() {
  local idx tree tip
  [[ -z "${_EXLOOM_TIPC:-}" ]] || { printf '%s\n' "$_EXLOOM_TIPC"; return 0; }
  [[ -z "$(git status --porcelain -- ':/.claude/reviews' 2>/dev/null)" ]] && { git rev-parse HEAD; return 0; }
  idx="$(mktemp)" || { git rev-parse HEAD; return 0; }
  if GIT_INDEX_FILE="$idx" git read-tree HEAD 2>/dev/null \
     && GIT_INDEX_FILE="$idx" git add -A -- ':/.claude/reviews' ':(top,exclude,glob).claude/reviews/**/*.pending' 2>/dev/null \
     && tree="$(GIT_INDEX_FILE="$idx" git write-tree 2>/dev/null)" \
     && tip="$(GIT_AUTHOR_NAME=exloom GIT_AUTHOR_EMAIL=exloom@localhost GIT_COMMITTER_NAME=exloom GIT_COMMITTER_EMAIL=exloom@localhost \
               git -c commit.gpgsign=false commit-tree "$tree" -p HEAD -m "exloom: uncommitted review evidence" 2>/dev/null)"; then
    printf '%s\n' "$tip"
  else
    echo "exloom: could not read the uncommitted review evidence; commit .claude/reviews to continue" >&2
    git rev-parse HEAD
  fi
  rm -f "$idx"
}

_exloom_no_code_yet() {   # _exloom_no_code_yet <spec> <plan>
  local fork
  fork="$(exloom_fork_point HEAD 2>/dev/null || true)"
  [[ -z "$fork" || -z "$(git diff --no-ext-diff --no-textconv --name-status "$fork" HEAD -- . ':(exclude).claude' ':(exclude).gitignore' ':(exclude).exloom.yml' \
       ":(exclude)$1" ${2:+":(exclude)$2"} 2>/dev/null | awk -F'\t' '!($1 == "D" && $2 ~ /\.md$/)')" ]]
}

# Records stay uncommitted until the push step, so each is mirrored under .git/exloom/<branch identity>,
# which no checkout, reset, stash or clean touches. A file cut back or deleted is restored.
exloom_receipt_mirror() {   # <branch>
  local g id; g="$(git rev-parse --git-dir 2>/dev/null)" || return 1
  id="$(exloom_branch_identity "refs/heads/$1" 2>/dev/null)"; [[ -n "$id" ]] || return 1
  printf '%s/exloom/%s/%s.verdicts' "$g" "$id" "$1"
}
_exloom_rewritable_receipt() { case "$1" in smoke.out|tests.out|*/smoke.out|*/tests.out|*.pending) return 0 ;; esac; return 1; }   # a .pending file is an open question, never evidence
_exloom_is_prefix() {   # <a> <b>: a is a prefix of b, line-end CRs ignored
  local x y n r; x="$(mktemp)" && y="$(mktemp)" || return 1
  awk '{sub(/\r$/,"")}1' < "$1" > "$x" 2>/dev/null; awk '{sub(/\r$/,"")}1' < "$2" > "$y" 2>/dev/null
  n="$(wc -c < "$x")"; [[ $n -le $(wc -c < "$y") ]] && cmp -s -n "$n" "$x" "$y"; r=$?
  rm -f "$x" "$y"; return $r
}
exloom_sync_receipts() {   # <branch>, run from the repository's top
  local v s f w o
  v=".claude/reviews/$1.verdicts"
  s="$(exloom_receipt_mirror "$1")" || return 0
  [[ -d "$v" || -d "$s" ]] || return 0
  [[ -L .claude || -L .claude/reviews || -L "$v" || -L "$s" ]] && return 0
  mkdir -p "$v" "$s" 2>/dev/null || return 0
  case "$(cd "$v" && pwd -P)/" in "$(pwd -P)/.claude/reviews/"*) ;; *) return 0 ;; esac
  for f in $( { ls -A "$v"; ls -A "$s"; } 2>/dev/null | sort -u); do
    [[ "$f" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ && "$f" != *.pending ]] || continue
    w="$v/$f"; o="$s/$f"
    [[ -L "$w" || -L "$o" || ( -e "$w" && ! -f "$w" ) || ( -e "$o" && ! -f "$o" ) ]] && continue
    [[ -f "$w" && -f "$o" ]] && cmp -s "$w" "$o" && continue
    if [[ -f "$o" ]] && { [[ ! -f "$w" ]] || { _exloom_is_prefix "$w" "$o" && ! _exloom_is_prefix "$o" "$w"; }; }; then cp "$o" "$w"
    elif [[ -f "$w" ]] && { [[ ! -f "$o" ]] || _exloom_rewritable_receipt "$f" || _exloom_is_prefix "$o" "$w"; }; then awk '{sub(/\r$/,"")}1' < "$w" > "$o"; fi
  done
  return 0
}
# Records only grow: every mirrored record must still be whole in <tip>. Prints the first one cut back or removed.
_exloom_receipts_rewound() {   # <checklist> <tip>; prints the first receipt cut back or removed
  local v fk f c tipf; v="$(exloom_verdict_dir "$1")"; fk="$(exloom_fork_point "$2" 2>/dev/null)"
  tipf="$(mktemp)" || return 1
  [[ -n "$fk" ]] && for f in $(git log -m --full-history --format= --name-only "$fk..$2" -- "$v" 2>/dev/null | sort -u); do
    _exloom_rewritable_receipt "$f" && continue
    MSYS_NO_PATHCONV=1 git show "$2:$f" > "$tipf" 2>/dev/null || { rm -f "$tipf"; printf '%s' "$f"; return 0; }
    for c in "$fk" $(git rev-list --full-history "$fk..$2" -- "$f"); do
      MSYS_NO_PATHCONV=1 git show "$c:$f" > "$tipf.c" 2>/dev/null || : > "$tipf.c"
      _exloom_is_prefix "$tipf.c" "$tipf" || { rm -f "$tipf" "$tipf.c"; printf '%s' "$f"; return 0; }
    done
    rm -f "$tipf.c"
  done
  local s b; b="${v#.claude/reviews/}"; s="$(exloom_receipt_mirror "${b%.verdicts}")" || s=""
  if [[ -n "$s" && -d "$s" && ! -L "$s" ]]; then
    for f in $(ls -A "$s" 2>/dev/null); do
      _exloom_rewritable_receipt "$f" && continue
      [[ -f "$s/$f" && ! -L "$s/$f" ]] || continue
      MSYS_NO_PATHCONV=1 git show "$2:$v/$f" > "$tipf" 2>/dev/null || : > "$tipf"
      _exloom_is_prefix "$s/$f" "$tipf" || { rm -f "$tipf"; printf '%s' "$v/$f"; return 0; }
    done
  fi
  rm -f "$tipf"; return 1
}

_exloom_show() { MSYS_NO_PATHCONV=1 git show "$1:$2" 2>/dev/null | tr -d '\r'; }   # <commit> <path>

# Same code: since <reviewed> only Markdown under docs/ or comments changed. Merging the base in is not a change.
_exloom_same_tree() {   # <reviewed sha> <tip>: nothing outside the review records changed, documents included
  git cat-file -e "$1^{commit}" 2>/dev/null || return 1
  git diff --quiet --no-ext-diff --no-textconv "$(exloom_own_base "$1" "$2")" "$2" -- . ':(exclude).claude/reviews' 2>/dev/null
}
_exloom_same_code() {   # <reviewed sha> <tip>
  git cat-file -e "$1^{commit}" 2>/dev/null || return 1
  ! exloom_diff_is_behavioural "$(exloom_own_base "$1" "$2")" "$2" ':(top,exclude,glob,icase)docs/**/*.md'
}

exloom_quick_fix() { [[ "$(_exloom_person_choice "$1" quick-fix "$2" 0)" == Yes ]]; }   # <checklist> <tip>

_exloom_needs_spec() {   # <checklist> <tip>
  ! exloom_quick_fix "$1" "$2" && [[ "$(exloom_work_type "$1" "$2" 0)" == "new feature" ]]
}

_EXLOOM_SEC_RE='(^|[^a-z])auth([^a-z]|$|entic|oriz|z|n)|oauth|tenant|secret|crypto|jwt|api[-_]?key|(^|[^a-z])(security|password|credential|encrypt|cipher|permission|lockout|brute)|(^|[^a-z])(log[-_ ]?ins?|sign[-_ ]?(in|on)s?|rbac|acl|sso|saml|oidc|iam)([^a-z]|$)'
_EXLOOM_ROUTE_RE="^[+-](.*[^A-Za-z0-9_])?(@(Get|Post|Put|Patch|Delete|Request)Mapping([^A-Za-z0-9_]|\$)|@(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)([^A-Za-z0-9_]|\$)|@(Get|Post|Put|Patch|Delete|Head|Options|Trace)[[:space:]]*(\\(|\$)|@(Path|Controller)\\([^)]*[\"'\`/]"
_EXLOOM_ROUTE_RE+="|\\[([^]]*,[[:space:]]*)?(Http(Get|Post|Put|Patch|Delete|Head|Options)([^A-Za-z0-9_]|\$)|Route\\()|[A-Za-z0-9_]*\\.Map(Get|Post|Put|Patch|Delete|Methods|Group|ControllerRoute)\\("
_EXLOOM_ROUTE_RE+="|([A-Za-z0-9_]*([Aa]pp|[Rr]outer|[Rr]outes?|[Ss]erver|[Mm]ux|fastify)|r|e|g|v[0-9]+|[A-Za-z0-9_]*\\.With\\(.*\\))\\.(get|post|put|patch|delete|all|use|head|options|route|Get|Post|Put|Patch|Delete|Head|Options|Route|Mount)\\([[:space:]]*[\"'\`]/"
_EXLOOM_ROUTE_RE+="|[A-Za-z0-9_]*\\.(GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS|Any|Handle|HandleFunc)\\([[:space:]]*[\"\`]([A-Z]+ )?/|@[A-Za-z_][A-Za-z0-9_.]*\\.(route|get|post|put|patch|delete|head|options|api_route|websocket)\\()"
_EXLOOM_ROUTE_RE+="|^[+-]([^#]*[[,])?[[:space:]]*(path|re_path|url)\\([[:space:]]*r?[\"'][^\"']*[\"'][[:space:]]*,"
_EXLOOM_ROUTE_RE+="|^[+-][[:space:]]*((get|post|put|patch|delete|match)([[:space:]]+|\\()[\"':][^,=]*(=>|,[[:space:]]*:?(to|on|via|controller|action|as|defaults|constraints)[: ])|(get|post|put|patch|delete)[[:space:]]+([\"'][a-z0-9_/:-]+[\"']|:[a-z0-9_]+)[[:space:]]*(\$|#|do)|(resources?|namespace)([[:space:]]+|\\():[a-z]|root[[:space:]]+(to:|[\"'][a-z_/]+#))"
_EXLOOM_ROUTE_RE+="|^[+-][[:space:]]*[\"']?/[^\"'[:space:]]*[\"']?:[[:space:]]*\\{?[[:space:]]*\$"
# Prints "normal", "risky" or "risky security"; every reason, joined by "; ", in _EXLOOM_RISK_REASONS. 1 = no base found.
_exloom_settings_changed() {   # <base> <tip>: an option differs; a first test command is not a change
  local a b
  if ! git cat-file -e "$1:.exloom.yml" 2>/dev/null; then   # a first file counts unless it only keeps defaults or adds a check
    b="$(exloom_opt_all "$2")" || return 0
    printf '%s\n' "$b" | grep -vE '^(version	2|test_command	.*)$' | grep -q .
    return
  fi
  a="$(exloom_opt_all "$1")" || return 0; b="$(exloom_opt_all "$2")" || return 0
  [[ "$a" == *$'\n'"test_command	"* || "$a" == "test_command	"* ]] || b="$(printf '%s\n' "$b" | grep -v '^test_command	')"
  [[ "$a" != "$b" ]]
}
exloom_is_test_path() {   # <path>: a test or its setup; a production source root never is
  case "$1" in */src/main/*|*/main/java/*|*/main/kotlin/*|*/main/scala/*|*/main/resources/*|*/app/src/main/*) return 1 ;; esac
  case "$1" in
    */test/*|*/tests/*|*/spec/*|*/__tests__/*|test/*|tests/*|spec/*|integration_test/*|*/integration_test/*|e2e/*|*/e2e/*) return 0 ;;
    *Test.java|*Tests.java|*IT.java|*Spec.groovy|*_test.go|*_test.py|test_*.py|*Test.cs|*Tests.cs|*.*Tests/*|*.Test/*) return 0 ;;
    *.test.ts|*.test.js|*.test.tsx|*.spec.ts|*.spec.js|*.spec.tsx|test-*.sh|*/test-*.sh|*.bats|*_test.dart) return 0 ;;
    playwright.config.*|*/playwright.config.*|jest.config.*|*/jest.config.*|vitest.config.*|*/vitest.config.*) return 0 ;;
  esac
  return 1
}
_exloom_named_test() {   # <path>: its own name marks it a test or a test runner's setup; a folder alone never does, a production root never is
  case "/$1" in */src/main/*|*/main/java/*|*/main/kotlin/*|*/main/scala/*|*/main/resources/*) return 1 ;; esac
  case "${1##*/}" in
    *_test.go|*.bats) return 0 ;;
    *Test.java|*Tests.java|*IT.java|*Spec.groovy|*_test.py|test_*.py|*_spec.rb|*Test.cs|*Tests.cs|*_test.dart|test-*.sh)
      case "/$1" in */test/*|*/tests/*|*/spec/*|*/__tests__/*|*/integration_test/*|*.Tests/*|*.Test/*) return 0 ;; esac ;;
    *.test.[jt]s|*.test.[jt]sx|*.spec.[jt]s|*.spec.[jt]sx|*.test.m[jt]s|*.spec.m[jt]s|playwright.config.*|jest.config.*|vitest.config.*) return 0 ;;
  esac
  return 1
}
_exloom_task_risk() {   # stdin: a spec or change note. Its requirements, else its whole text, decide
  local t req
  t="$(tr -d '\r')"; req="$(printf '%s\n' "$t" | awk '/^R-[0-9]+/ { h=1; print; next } /^[[:space:]]*$/ { h=0 } h')"
  [[ -n "$req" ]] || req="$t"
  if printf '%s\n' "$req" | tr '[:upper:]' '[:lower:]' | grep -Eq "$_EXLOOM_SEC_RE"; then printf 'risky security'
  elif printf '%s\n' "$req" | grep -Eq '^R-[0-9]+[[:space:]]*·[[:space:]]*unwanted|^[[:space:]]*IF '; then printf risky
  else printf normal; fi
}
exloom_prove_recommended() { [[ "$(_exloom_task_risk < "$1" 2>/dev/null)" == risky* ]] && printf 'Prove it' || printf 'Skip it'; }   # <spec>
_exloom_code_files() {   # <base> <tip> <changed files>: those that are neither a document nor named a test
  { printf '%s\n' "$3" | grep '^\.claude/'
    printf '%s\n' "$3" | grep -v '^\.claude/' | grep -viE '^$|\.md$|(^|/)README(\.(md|txt|rst|adoc))?$|^docs/.*\.(mmd|txt|adoc|rst|png|jpe?g|svg|pdf|drawio)$' \
      | while IFS= read -r f; do _exloom_named_test "$f" || printf '%s\n' "$f"; done; } | grep .
}
exloom_risk() {   # <tip> [from]: from what the change does. Tests and docs alone are normal; else the changed code, raised by the task. Routes are matched before the case is folded, which annotation names need
  local tip="$1" base files code cl spec t j level=normal why="" key
  base="${2:-$(exloom_fork_point "$tip" 2>/dev/null)}"; [[ -n "$base" ]] || return 1
  key="$(git rev-parse -q --verify "$tip^{commit}" 2>/dev/null)|$base"   # a primed answer for the same commits is reused
  [[ "${_EXLOOM_RISK_KEY:-}" == "$key" ]] && { _EXLOOM_RISK_REASONS="$_EXLOOM_RISK_WHY"; printf '%s' "$_EXLOOM_RISK_VAL"; return 0; }
  files="$(git -c core.quotepath=false diff --no-renames --no-ext-diff --no-textconv --name-only "$base" "$tip" -- . ':(exclude).claude/reviews' 2>/dev/null)"
  _exloom_settings_changed "$base" "$tip" || files="$(printf '%s\n' "$files" | grep -vxF '.exloom.yml')"
  code="$(_exloom_code_files "$base" "$tip" "$files")"
  _sec() { level="risky security"; why="${why:+$why; }$1"; }
  _risky() { [[ "$level" == normal ]] && level=risky; why="${why:+$why; }$1"; }
  exloom_security_surface "$base" "$tip" && _sec "a dependency manifest or a deserialization entry point"
  [[ -n "$code" ]] || { _EXLOOM_RISK_REASONS="$why"; _EXLOOM_RISK_KEY="$key"; _EXLOOM_RISK_WHY="$why"; _EXLOOM_RISK_VAL="$level"; printf '%s' "$level"; return 0; }
  printf '%s\n' "$code" | grep -Eqi '(^|/)(migrations?|liquibase|flyway|changesets?)(/|$)|db/changelog' && _sec "data migration"
  printf '%s\n' "$code" | grep -Eq '(^|/)\.claude/exloom-|^\.exloom\.yml$' && _sec "changes exloom's own settings"
  printf '%s\n' "$code" | grep -Eq '(^|/)\.gitattributes$' && _sec "changes how git shows files"
  cl="$(git diff --no-ext-diff --name-only --diff-filter=A "$(exloom_fork_point "$tip" 2>/dev/null)" "$tip" -- '.claude/reviews/*.md' 2>/dev/null | head -1)"
  spec="$([[ -n "$cl" ]] && _exloom_show "$tip" "$cl" | sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
  t="$([[ -n "$spec" && "$spec" != none ]] && _exloom_show "$tip" "$spec")"
  for t in "$t" "$([[ -n "$cl" ]] && _exloom_show "$tip" "$cl" | tr -d '\r' | exloom_asked)"; do   # the spec, and what was asked beyond it
    case "$([[ -n "$t" ]] && printf '%s\n' "$t" | _exloom_task_risk)" in
      "risky security") _sec "the task is about auth, secrets, permissions or crypto" ;;
      risky) _risky "the task guards against a harmful outcome" ;;
    esac
  done
  t="$(printf '%s\n' "$code" | while IFS= read -r f; do git diff --text --no-ext-diff --no-textconv -U0 "$base" "$tip" -- "$f" 2>/dev/null; done | LC_ALL=C tr -d '\000\r' | LC_ALL=C awk '/^diff --git /{h=0} /^@@/{h=1} h && /^(@@|[+-])/')"
  j="$(printf '%s\n' "$code" | while IFS= read -r f; do git diff --text --no-ext-diff --no-textconv -U1 "$base" "$tip" -- "$f" 2>/dev/null; done | LC_ALL=C tr -d '\000\r' | LC_ALL=C awk '
    function side(i, m) { if (o[i] != "" && (c[i] || s == m)) print m o[i] y; o[i] = ""; if (x ~ /\([ \t]*$/) { o[i] = x; sub(/[ \t]+$/, "", o[i]); c[i] = (s == m) } }
    /^diff --git /{h=0} /^@@/{h=1; o[1]=o[2]=""; next} h && /^[ +-]/ { s=substr($0,1,1); x=substr($0,2); y=x; sub(/^[ \t]+/, "", y); if (s != "+") side(1, "-"); if (s != "-") side(2, "+") }')"
  printf '%s\n' "$t" "$j" | LC_ALL=C grep -Eq "$_EXLOOM_ROUTE_RE" && _risky "changes an HTTP route or API endpoint"
  printf '%s\n' "$t" | LC_ALL=C sed -e 's/\([a-z0-9]\)\([A-Z]\)/\1_\2/g' | LC_ALL=C tr '[:upper:]' '[:lower:]' | LC_ALL=C grep -Eq "$_EXLOOM_SEC_RE" && _sec "the changed code touches auth, secrets or crypto"
  _EXLOOM_RISK_REASONS="$why"; _EXLOOM_RISK_KEY="$key"; _EXLOOM_RISK_WHY="$why"; _EXLOOM_RISK_VAL="$level"
  printf '%s' "$level"
}

exloom_required_reviewers() {   # <tip>
  local risk list=l1-reviewer
  risk="$(exloom_risk "$1" 2>/dev/null)"
  [[ "$risk" == risky* ]] && list="$list adversarial-reviewer"
  [[ "$risk" == *security ]] && list="$list security-auditor"
  printf '%s' "$list"
}

# A reviewer's standing verdict: "<APPROVED|REJECTED> <head>", empty when it never reported.
# An approval at a commit the same reviewer rejected does not count.
_exloom_last_verdict() {   # <checklist> <tip> <agent>
  local lines last sha kind
  lines="$(_exloom_show "$2" "$(exloom_verdict_dir "$1")/$3.json" | grep -F "\"agent\":\"$3\"," \
    | awk -v ok="\"subagent_type\":\"exloom:$3\"" '!/"subagent_type":"/ || index($0, ok)' | grep -E '"verdict":"(APPROVED|REJECTED)"')"
  last="$(printf '%s\n' "$lines" | tail -1)"; [[ -n "$last" ]] || return 0
  sha="$(printf '%s' "$last" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')"
  kind=APPROVED; [[ "$last" == *'"verdict":"REJECTED"'* ]] && kind=REJECTED
  printf '%s\n' "$lines" | grep -F "\"head\":\"$sha\"" | grep -qF '"verdict":"REJECTED"' && kind=REJECTED
  local np=0 k   # a full L1 review of a branch split in parts counts once every part has a verdict
  [[ "$3" == l1-reviewer && "$last" != *'"mode":"verify"'* ]] && np="$(exloom_review_parts "$(exloom_fork_point "$sha")" "$sha" | grep -c .)"
  for (( k = 1; k <= ${np:-0}; k++ )); do printf '%s\n' "$lines" | grep -F "\"head\":\"$sha\"" | grep -qF "\"part\":\"$k/$np\"" || return 0; done
  printf '%s %s %s' "$kind" "$sha" "$(printf '%s' "$last" | sed -n 's/.*"at":"\([^"]*\)".*/\1/p')"
}

exloom_gradle_cached() {   # <command>: a plain Gradle run reuses compiled classes from the build cache; the init script keeps every test task from being skipped or cached
  local c="$1" sd t skip=0
  if [[ " $c " == *" --rerun-tasks "* ]]; then   # dropped only when every task named is test, which the init script makes run anyway
    for t in $c; do
      if (( skip )); then skip=0; continue; fi
      case "$t" in gradlew|./gradlew|--rerun-tasks) ;; --tests|-x|--exclude-task|-p|--project-dir) skip=1 ;; -*) ;; *) [[ "$t" =~ ^(:[A-Za-z0-9_.-]+)*:?test$ ]] || { printf '%s' "$1"; return 0; } ;; esac
    done
    c="$(printf ' %s ' "$c" | sed 's/ --rerun-tasks / /g; s/^ *//; s/ *$//')"
  fi
  sd="$(cd "$EXLOOM_LIB_DIR/../scripts" 2>/dev/null && pwd)/tests-always-run.gradle"; command -v cygpath >/dev/null 2>&1 && sd="$(cygpath -m "$sd")"
  [[ "$c" =~ ^(\./)?gradlew[[:space:]] && "$c" != *[\;\&\|\`\$\<\>\(\)\"\#\\]* && $(( $(printf '%s' "$c" | tr -cd "'" | wc -c) % 2 )) -eq 0 && "$c" != *build-cache* && "$c" != *init-script* && -f "$sd" && "$sd" != *[\'\ ]* ]] \
    || { printf '%s' "$1"; return 0; }
  printf "%s --build-cache --init-script '%s'" "$c" "$sd"
}

exloom_review_parts() {   # <base> <tip>: one part per line, paths tab-separated, each under 2000 changed lines; nothing when one part holds them
  local a d f s=0 p="" P=()
  while IFS=$'\t' read -r -d '' a d f; do
    [[ "$f" == *[$'\t\n']* ]] && return 0
    [[ "$a" =~ ^[0-9]+$ ]] || a=0; [[ "$d" =~ ^[0-9]+$ ]] || d=0
    if [[ -n "$p" ]] && (( s + a + d > 2000 )); then P+=("$p"); p=""; s=0; fi
    p="${p:+$p$'\t'}$f"; s=$(( s + a + d ))
  done < <(git -c core.quotepath=false diff --no-ext-diff --no-textconv --no-renames --numstat -z "$1" "$2" -- . ':(exclude).claude/reviews' 2>/dev/null)
  [[ -n "$p" ]] && P+=("$p")
  [[ ${#P[@]} -gt 1 ]] && printf '%s\n' "${P[@]}"; true
}

_exloom_finding_answer() {   # <checklist> <tip> <fingerprint>: prints "<answer> <at>"
  _exloom_person_log "$1" "$2" 0 | grep -F '"key":"finding"' | grep -F "\"finding\":\"$3\"" | tail -1 \
    | sed -n 's/.*"answer":"\([a-z]*\)".*"at":"\([^"]*\)".*/\1 \2/p'
}

# Blocking findings a reviewer raised that it has not since marked addressed: "<agent>\t<cite>\t<fingerprint>\t<severity>\t<reason>\t<accepted 0|1>".
# Read over the reviewer's whole history, so a later approval cannot drop one.
_exloom_standing_findings() {   # <checklist> <tip> <agent>
  local cite fp sev why ans k
  _exloom_show "$2" "$(exloom_verdict_dir "$1")/$3.findings.jsonl" | awk -v a="$3" '
    { c=$0; if (!sub(/.*"cite":"/,"",c)) next; sub(/".*/,"",c); f=$0; if (sub(/.*"fingerprint":"/,"",f)) sub(/".*/,"",f); else f=""
      if ($0 ~ /"scope":"ADDRESSED"/) { for (k in open) if (cof[k]==c) delete open[k]; next }
      if (($0 ~ /"scope":"IN-SCOPE"/ && $0 !~ /"severity":"LOW"/) || (a=="security-auditor" && $0 ~ /"scope":"PRE-EXISTING"/ && $0 ~ /"severity":"HIGH"/)) { k=c SUBSEP f; order[++n]=k; open[k]=$0; cof[k]=c } }
    END { for (i=1;i<=n;i++) if ((order[i] in open) && !seen[order[i]]++) print open[order[i]] }' \
  | while IFS= read -r f; do
      cite="$(printf '%s' "$f" | sed -n 's/.*"cite":"\([^"]*\)".*/\1/p')"; fp="$(printf '%s' "$f" | sed -n 's/.*"fingerprint":"\([^"]*\)".*/\1/p')"
      sev="$(printf '%s' "$f" | sed -n 's/.*"severity":"\([A-Z]*\)".*/\1/p')"; why="$(printf '%s' "$f" | sed -n 's/.*"reason":"\([^"]*\)".*/\1/p')"
      read -r ans _ <<< "$(_exloom_finding_answer "$1" "$2" "${fp:-$cite}")"
      k=fix; [[ "$f" == *'"scope":"PRE-EXISTING"'* && "$ans" != fix ]] && k=ask   # old code is fixed here only when a person says so
      printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$3" "$cite" "${fp:-$cite}" "$sev" "${why:--}" "$([[ "$ans" == accept || "$ans" == ticket ]] && echo 1 || echo 0)" "$k"
    done
}

# Findings still waiting for a fix or a person: "<agent>\t<cite>\t<fingerprint>\t<severity>\t<reason>".
exloom_open_findings() {   # <checklist> <tip>
  local agent
  for agent in $(exloom_required_reviewers "$2"); do _exloom_standing_findings "$1" "$2" "$agent"; done | awk -F'\t' -v OFS='\t' '$6==0 {print $1,$2,$3,$4,$5,$7}'
}

_exloom_g1() {   # <checklist> <tip> <checklist content>
  local spec fp
  exloom_quick_fix "$1" "$2" && { printf 'met\tquick fix: no spec is needed\t\n'; return 0; }
  _exloom_needs_spec "$1" "$2" || { printf 'met\t%s: no spec approval is needed\t\n' "$(exloom_work_type "$1" "$2" 0)"; return 0; }
  spec="$(printf '%s\n' "$3" | sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
  [[ -n "$spec" && "$spec" != none ]] || { printf 'not met\tthe checklist names no spec\tspec\n'; return 1; }
  _exloom_person_spoke_after "$1" "$2" 0 "$spec" && { printf 'met\ta person approved %s\t\n' "$spec"; return 0; }
  fp="$(_exloom_show "$2" "$spec" | exloom_spec_fingerprint)"
  if [[ -n "$fp" ]] && _exloom_headless_record "$1" "$2" spec "$fp"; then
    printf 'accepted\theadless stand-in for %s (%s), not a person\t\n' "$spec" "$_EXLOOM_HEADLESS_BY"; return 0
  fi
  printf 'not met\tno person approved %s as it is now\tspec-approval\n' "$spec"; return 1
}

_exloom_g2() {   # <checklist> <tip>
  local agent kind sha at st open fixable ans aat fa rounds lvl accepted=0 step="" ask="" why=""
  for agent in $(exloom_required_reviewers "$2"); do
    read -r kind sha at <<< "$(_exloom_last_verdict "$1" "$2" "$agent")"
    if [[ -z "$kind" ]]; then why="${why:+$why; }${agent} has not reviewed this branch"; step="${step:-review}"; continue; fi
    if [[ "$agent" == l1-reviewer ]] && ! _exloom_same_code "$sha" "$2"; then
      why="${why:+$why; }l1-reviewer reviewed ${sha:0:12} and the code has changed since"; step="${step:-review}"; continue
    fi
    if [[ "$agent" != l1-reviewer ]] && ! _exloom_same_code "$sha" "$2"; then
      lvl="$(exloom_risk "$2" "$(exloom_own_base "$sha" "$2")" 2>/dev/null)"
      if { [[ "$agent" == security-auditor && "$lvl" == *security ]] || [[ "$agent" == adversarial-reviewer && "$lvl" == risky* ]]; }; then
        why="${why:+$why; }${agent} reviewed ${sha:0:12} and risky code has changed since"; step="${step:-review}"; continue
      fi
    fi
    st="$(_exloom_standing_findings "$1" "$2" "$agent")"
    open="$(printf '%s\n' "$st" | awk -F'\t' '$6=="0"')"
    if [[ -z "$open" ]]; then
      [[ -n "$st" ]] && accepted=1
      [[ "$kind" == APPROVED ]] && continue
      at="$(_exloom_show "$2" "$(exloom_verdict_dir "$1")/$agent.findings.jsonl" | grep -F "\"head\":\"$sha\"")"
      printf '%s\n' "$at" | grep -F '"scope":"IN-SCOPE"' | grep -qvF '"severity":"LOW"' && continue
      [[ -n "$at" ]] && _exloom_show "$2" "$(exloom_verdict_dir "$1")/$agent.json" | grep -F "\"head\":\"$sha\"" | grep -F '"verdict":"REJECTED"' | tail -1 \
        | grep -qF '"round_needed":"NO"' && continue
      why="${why:+$why; }${agent} rejected ${sha:0:12} with no finding recorded"; step="${step:-review}"; continue
    fi
    why="${why:+$why; }${agent} left $(printf '%s\n' "$open" | grep -c .) finding(s) open: $(printf '%s\n' "$open" | cut -f2 | paste -sd' ' -)"
    fixable="$(printf '%s\n' "$open" | awk -F'\t' '$7!="ask"')"
    if [[ -z "$fixable" ]]; then ask=accept; continue; fi
    if [[ "$agent" != l1-reviewer ]] && ! _exloom_same_code "$sha" "$2"; then step="${step:-review}"; continue; fi
    if ! _exloom_same_tree "$sha" "$2"; then step="${step:-review}"; continue; fi   # a fix in a document is still a fix to verify
    read -r ans aat <<< "$(_exloom_finding_answer "$1" "$2" "$(printf '%s\n' "$fixable" | head -1 | cut -f3)")"
    rounds="$(exloom_round_count "$1" "$2")"
    fa="$( { MSYS_NO_PATHCONV=1 git show "$2:$(exloom_verdict_dir "$1")/dispatches.jsonl"; cat "$(exloom_verdict_dir "$1")/dispatches.jsonl"; } 2>/dev/null | grep -F '"agent":"fixer"' | sed -n 's/.*"at":"\([^"]*\)".*/\1/p' | sort | tail -1)"
    if [[ "$ans" == fix && ! "$aat" < "$at" && ! "$fa" > "$aat" ]] || [[ "$rounds" -le 3 ]]; then step="${step:-fix}"; else ask=accept; fi   # a Fix again buys one fixer pass
  done
  if [[ -n "$why" && -z "$step" && "$ask" == accept ]] \
     && _exloom_headless_record "$1" "$2" findings "$(exloom_open_findings "$1" "$2" | sort | git hash-object --stdin)"; then
    printf 'accepted\theadless stand-in for %s (%s), not a person\t\n' "the open findings" "$_EXLOOM_HEADLESS_BY"; return 0
  fi
  if [[ -n "$why" ]]; then printf 'not met\t%s\t%s\n' "$why" "${step:-$ask}"; return 1; fi
  if [[ $accepted -eq 1 ]]; then printf 'accepted\ta person accepted each finding the review left open\t\n'
  else printf 'met\tthe review approved this code\t\n'; fi
}

_exloom_tests_line() {   # <checklist> <tip>: the last run of the command pinned at <tip>
  _exloom_show "$2" "$(exloom_verdict_dir "$1")/tests.json" | grep -F "\"cmd_hash\":\"$(exloom_test_command_id "$2")\"" | tail -1
}
_exloom_proof_line() { _exloom_show "$2" "$(exloom_verdict_dir "$1")/proof.json" | grep -F '"result":' | tail -1; }

exloom_smoke_wanted() {   # <checklist> <tip>: unless the person chose to skip it, or the change has no app code to start
  local base
  [[ "$(_exloom_person_choice "$1" smoke "$2" 0)" != "Waive it" ]] && base="$(exloom_fork_point "$2" 2>/dev/null)" || return 1
  [[ -z "$base" ]] || _exloom_code_files "$base" "$2" "$(git -c core.quotepath=false diff --no-renames --no-ext-diff --no-textconv --name-only "$base" "$2" -- . ':(exclude).claude' 2>/dev/null)" >/dev/null
}
_exloom_smoke_done() {   # <checklist> <tip>: the last smoke run was of this code; a failed one is reported, not run again
  local line sha; line="$(_exloom_show "$2" "$(exloom_verdict_dir "$1")/smoke.json" | grep -F '"check":"smoke"' | tail -1)"
  sha="$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')"
  [[ -n "$sha" ]] && _exloom_same_code "$sha" "$2"
}
# What the review step dispatches: "<agent>\t<full|verify>\t<from>", one line per reviewer that has to read this code.
exloom_review_plan() {   # <checklist> <tip>
  local agent kind sha at lvl
  for agent in $(exloom_required_reviewers "$2"); do
    read -r kind sha at <<< "$(_exloom_last_verdict "$1" "$2" "$agent")"
    if [[ -z "$kind" ]]; then printf '%s\tfull\t\n' "$agent"; continue; fi
    if _exloom_same_code "$sha" "$2"; then
      _exloom_same_tree "$sha" "$2" || [[ -z "$(_exloom_standing_findings "$1" "$2" "$agent" | awk -F'\t' '$6=="0"')" ]] || printf '%s\tverify\t%s\n' "$agent" "$sha"
      continue
    fi
    if [[ "$agent" != l1-reviewer ]]; then
      lvl="$(exloom_risk "$2" "$(exloom_own_base "$sha" "$2")" 2>/dev/null)"
      { [[ "$agent" == security-auditor && "$lvl" == *security ]] || [[ "$agent" == adversarial-reviewer && "$lvl" == risky* ]]; } \
        || [[ -n "$(_exloom_standing_findings "$1" "$2" "$agent" | awk -F'\t' '$6=="0"')" ]] || continue
    fi
    printf '%s\tverify\t%s\n' "$agent" "$sha"
  done
}
_exloom_proof_owed() { [[ "$(exloom_risk "$2" 2>/dev/null)" == risky* || "$(_exloom_person_choice "$1" prove "$2" 0)" == "Prove it" ]]; }   # <checklist> <tip>
_exloom_g3() {   # <checklist> <tip>
  local line sha res p how="" accepted=0 ask=0 left=""
  if exloom_test_command_unconfirmed "$1" "$2" 0; then
    _exloom_headless_record "$1" "$2" test-command "$(exloom_test_command_id "$2")" || ask=1   # asked once the rest is done
    accepted=1
  fi
  if [[ -z "$(exloom_test_command "$2")" ]]; then
    printf 'not met\tno test command is pinned (test_command in .exloom.yml)\ttests\n'; return 1
  else
    line="$(_exloom_tests_line "$1" "$2")"; sha="$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')"
    [[ -n "$sha" ]] && _exloom_same_code "$sha" "$2" || { printf 'not met\tthe pinned test command has not run on this code\ttests\n'; return 1; }
    [[ "$line" == *'"exit":124,'* ]] && { printf 'not met\tthe pinned test command ran out of time at %s\ttests\n' "${sha:0:12}"; return 1; }
    [[ "$line" == *'"exit":0,'* ]] || { printf 'not met\tthe pinned test command failed at %s\ttests\n' "${sha:0:12}"; return 1; }
    how="the pinned test command passed at ${sha:0:12}"
    for p in $(printf '%s' "$line" | sed -n 's/.*"left":"\([^"]*\)".*/\1/p'); do   # path:fingerprint of each untracked file the run had; a person's click on that content leaves it out
      _exloom_person_log "$1" "$2" 0 | grep -qF "\"key\":\"leave-out\",\"answer\":\"leave\",\"path\":\"${p%%:*}\",\"print\":\"${p#*:}\"" && continue
      [[ "$(exloom_path_print "${p%%:*}" 2>/dev/null)" == "${p#*:}" ]] || { printf 'not met\t%s with %s there, which is not in git\ttests\n' "$how" "${p%%:*}"; return 1; }
      _exloom_headless_record "$1" "$2" leftover "$p" && { accepted=1; continue; }
      [[ -n "$left" ]] || left="${p%%:*}"   # asked once the proof is done
    done
  fi
  if _exloom_proof_owed "$1" "$2"; then
    line="$(_exloom_proof_line "$1" "$2")"; sha="$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')"
    res="$(printf '%s' "$line" | sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p')"
    [[ -n "$sha" && "$line" == *"\"base\":\"$(exloom_fork_point "$2" 2>/dev/null)\""* ]] && _exloom_same_code "$sha" "$2" || { printf 'not met\t%s, but this change has no proof run on this code\tproof\n' "$how"; return 1; }
    # A person said the work is a new feature: its tests cannot run without it, and that they fail there is the proof.
    [[ "$res" == NOT_APPLICABLE && "$(_exloom_person_choice "$1" work-type "$2" 0)" == "New feature" ]] && res=PROVED
    case "$res" in
      PROVED|TESTS_ONLY|NOT_TESTABLE) ;;
      *) accepted=1
         if _exloom_headless_record "$1" "$2" unproved "$sha"; then :; else
         _exloom_person_log "$1" "$2" 0 | grep -F '"key":"unproved"' | grep -qF "\"answer\":\"$sha\"" || { printf 'not met\t%s, but no test is proved to catch this change (%s)\taccept-unproved\n' "$how" "$res"; return 1; }
         how="${how}; a person accepted that no test is proved to catch the change"; fi ;;
    esac
  fi
  [[ -z "$left" ]] || { printf 'not met\t%s with %s there, which is not in git and no person has left out\tleftover\n' "$how" "$left"; return 1; }
  [[ $ask -eq 0 ]] || { printf 'not met\tno person confirmed the test command pinned on this branch\ttest-command\n'; return 1; }
  if [[ $accepted -eq 1 ]]; then printf 'accepted\t%s\t\n' "$how"; else printf 'met\t%s\t\n' "$how"; fi
}

# The three guarantees, one per line: "G<n>\t<met|accepted|not met>\t<reason>\t<next step>". 0 when none is "not met".
# Reads the options and the fork point once in this shell, so the commands it starts reuse them. Both are
# kept by what they were read from, so calling it can make a later call faster, never different.
_exloom_prime() {   # [tip]
  local w t
  exloom_fork_point HEAD >/dev/null 2>&1; exloom_branch_identity HEAD >/dev/null 2>&1
  [[ -z "${1:-}" ]] || { exloom_fork_point "$1" >/dev/null 2>&1; exloom_branch_identity "$1" >/dev/null 2>&1; }
  _exloom_head_fast; exloom_risk "${1:-HEAD}" >/dev/null 2>&1
  for w in "$(exloom_fork_point "${1:-HEAD}" 2>/dev/null)" "$_EXLOOM_HEAD" "${1:-}"; do
    [[ "$w" =~ ^[0-9a-f]{40}$ ]] || continue
    _exloom_cfg_load "$w"; [[ -z "$_EXLOOM_CFGT_VAL" ]] || _exloom_cfg_parse "$_EXLOOM_CFGT_VAL" >/dev/null 2>&1
  done
  t="$(_exloom_cfg_text disk)"; [[ -z "$t" ]] || _exloom_cfg_parse "$t" >/dev/null 2>&1
  return 0
}
exloom_guarantees() {   # <checklist> <tip>
  local content rc=0
  if [[ -n "${_EXLOOM_G_KEY:-}" && "$_EXLOOM_G_KEY" == "$1|$2" ]]; then printf '%s\n' "$_EXLOOM_G_VAL"; return 0; fi
  _exloom_prime "$2"
  content="$(_exloom_show "$2" "$1")"
  printf 'G1\t%s\n' "$(_exloom_g1 "$1" "$2" "$content")"
  printf 'G2\t%s\n' "$(_exloom_g2 "$1" "$2")"
  printf 'G3\t%s\n' "$(_exloom_g3 "$1" "$2")"
}

_EXLOOM_G_NAMES=$'G1\tA person approved the spec\nG2\tThe final code was reviewed\nG3\tThe tests pass'
_exloom_guarantee_text() {   # guarantees on stdin: "- <name>: <status> (<reason>)"
  awk -F'\t' -v names="$_EXLOOM_G_NAMES" 'BEGIN{n=split(names,a,"\n"); for(i=1;i<=n;i++){split(a[i],b,"\t"); nm[b[1]]=b[2]}}
    {printf "- %s: %s (%s)\n", nm[$1], $2, $3}'
}

# The push gate: 0 = every guarantee is met or accepted, 2 = blocked.
exloom_gate() {   # <checklist> <tip> <action>
  local out
  exloom_policy_load 2>/dev/null || { _exloom_block "$3" "$(exloom_policy_error)"; return 2; }
  [[ -n "$(_exloom_show "$2" "$1")" ]] || { _exloom_block "$3" "No review checklist is committed at $1. Run /exloom."; return 2; }
  [[ -n "$(exloom_fork_point "$2" 2>/dev/null)" ]] || { _exloom_block "$3" "exloom cannot find the branch this one forked from.
Add the base to $1, e.g. '**Base branch:** origin/production', and commit it."; return 2; }
  out="$(_exloom_receipts_rewound "$1" "$2")" && { _exloom_block "$3" "Review records are missing from the commit: ${out}.
Either they are not committed yet (run /exloom, which commits them), or a commit cut them back or removed them. Records only grow."; return 2; }
  out="$(exloom_guarantees "$1" "$2")"
  [[ "$(printf '%s\n' "$out" | grep -cE $'^G[123]\t(met|accepted)\t')" -eq 3 ]] && ! printf '%s\n' "$out" | grep -qF $'\tnot met\t' && return 0
  _exloom_block "$3" "$(printf '%s\n' "$out" | grep -F $'\tnot met\t' | _exloom_guarantee_text)
Not blocking:
$(printf '%s\n' "$out" | grep -vF $'\tnot met\t' | _exloom_guarantee_text)"
  return 2
}

exloom_task_review() { [[ "$(_exloom_person_choice "$1" task-review "$2" 0)" == Yes ]]; }   # <checklist> <tip>

exloom_task_progress() {   # <branch>: "<done>/<total>" when the plan has tasks
  local cl=".claude/reviews/$1.md" plan total done
  plan="$(sed -n 's/^\*\*Plan:\*\*[[:space:]]*//p' "$cl" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
  [[ -n "$plan" && -f "$plan" ]] || return 0
  total="$(grep -cE '^### Task [0-9]' "$plan")"
  done="$(exloom_done_tasks "$1" "$plan" | grep -c .)"
  printf '%s/%s' "${done:-0}" "$total"
}

exloom_done_tasks() {   # <branch> <plan>: the ids of that plan's finished tasks; a list or receipt from an earlier plan does not count
  local cl=".claude/reviews/$1.md"
  if exloom_task_review "$cl" "$(exloom_review_tip)"; then
    grep -F '"verdict":' "$(exloom_verdict_dir "$cl")/l1-reviewer.tasks.json" 2>/dev/null | grep -vE '"plan":"' | cat - <(grep -F "\"plan\":\"$2\"" "$(exloom_verdict_dir "$cl")/l1-reviewer.tasks.json" 2>/dev/null) \
      | awk -F'"task":"' 'NF>1{split($2,a,"\""); last[a[1]]=($0 ~ /"verdict":"APPROVED"/)} END{for(t in last) if (last[t]) print t}'
  else
    cat ".claude/reviews/$1.tasks" 2>/dev/null | tr -d '\r' | awk -v p="plan $2" 'NR==1 && /^plan /{if ($0 != p) exit; next} /^[0-9][0-9A-Za-z.-]*$/' | sort -u
  fi
}

_exloom_next_step_core() {   # <branch>: sets _EXLOOM_STEP, and leaves the tip and the guarantees it read for the caller
  local branch="$1" cl=".claude/reviews/$1.md" tip spec plan wtype fork progress g="" step hl h0="" noplan=""
  _EXLOOM_STEP=blocked; unset _EXLOOM_TIPC _EXLOOM_G_KEY
  exloom_is_protected_branch "$branch" && { _EXLOOM_STEP=branch; return 0; }
  [[ -n "$(exloom_legacy_options)" ]] && { _EXLOOM_STEP=setup; return 0; }
  exloom_sync_receipts "$branch"
  [[ -f "$cl" ]] || { _EXLOOM_STEP=init; return 0; }
  git cat-file -e "HEAD:$cl" 2>/dev/null || { _EXLOOM_STEP=commit; return 0; }
  exloom_work_is_dirty && { _EXLOOM_STEP=commit-work; return 0; }
  tip="$(exloom_review_tip)"
  if _exloom_headless_ok; then   # the stand-in may add its record; when it adds none, what was read stands
    hl="$(exloom_verdict_dir "$cl")/headless.jsonl"; [[ -f "$hl" ]] && h0="$(< "$hl")"
    g="$(exloom_guarantees "$cl" "$tip")"
    if [[ ! -f "$hl" && -z "$h0" ]] || [[ -f "$hl" && "$(< "$hl")" == "$h0" ]]; then :; else g=""; tip="$(exloom_review_tip)"; fi
  fi
  _EXLOOM_TIPC="$tip"; _exloom_prime "$tip"
  spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' "$cl" | head -1 | tr -d '\r[:space:]')"
  plan="$(sed -n 's/^\*\*Plan:\*\*[[:space:]]*//p' "$cl" | head -1 | tr -d '\r[:space:]')"
  wtype="$(exloom_work_type "$cl" "$tip" 0)"
  if ! exloom_quick_fix "$cl" "$tip" && [[ "$wtype" != "bug fix" ]]; then
    [[ -n "$spec" && "$spec" != none && -f "$spec" ]] || { _EXLOOM_STEP=spec; return 0; }
    if [[ "$wtype" == "new feature" ]] && ! tr -d '\r' < "$cl" | grep -qE '^## Spec review[[:space:]]*$' && _exloom_no_code_yet "$spec" "$plan"; then _EXLOOM_STEP=spec-review; return 0; fi
    if [[ "$wtype" == "new feature" ]] && ! tr -d '\r' < "$spec" | grep -qE '^## Design[[:space:]]*$' && ! _exloom_person_spoke_after "$cl" "$tip" 0 "$spec"; then
      _EXLOOM_STEP=design; return 0
    fi
    _exloom_g1 "$cl" "$tip" "$(tr -d '\r' < "$cl")" >/dev/null || { _EXLOOM_STEP=spec-approval; return 0; }
    [[ "$wtype" == "change to existing code" && "$plan" == none ]] || [[ -n "$plan" && "$plan" != none && -f "$plan" ]] || noplan=1
  fi
  [[ -z "$noplan" ]] || { _EXLOOM_STEP=plan; return 0; }
  progress="$(exloom_task_progress "$branch")"
  [[ -n "$progress" && "${progress%/*}" != "${progress#*/}" ]] && { _EXLOOM_STEP=build; return 0; }
  fork="$(exloom_fork_point HEAD 2>/dev/null || true)"
  [[ -n "$fork" && -z "$(git diff --no-ext-diff --no-textconv --name-only "$fork" HEAD -- . ':(exclude).claude/reviews' \
       ${spec:+":(exclude)$spec"} ${plan:+":(exclude)$plan"} 2>/dev/null)" ]] && { _EXLOOM_STEP=build; return 0; }
  [[ -n "$g" ]] || g="$(exloom_guarantees "$cl" "$tip")"
  _EXLOOM_G_VAL="$g"; _EXLOOM_G_KEY="$cl|$tip"
  if exloom_smoke_wanted "$cl" "$tip" && ! _exloom_smoke_done "$cl" "$tip"; then _EXLOOM_STEP=smoke; return 0; fi
  printf '%s\n' "$g" | grep -qF $'\tnot met\t' || { _EXLOOM_STEP=push; return 0; }
  step="$(printf '%s\n' "$g" | awk -F'\t' '$2=="not met" && $4=="tests"{print $4; exit}')"
  [[ "$step" == tests ]] && r="$(printf '%s\n' "$g" | awk -F'\t' '$1=="G2" && $2=="not met" && $4 ~ /^(review|fix)$/{print $4}')" \
    && [[ -n "$r" ]] && step="$r"   # the full suite runs once, after the review approves the final code
  [[ -n "$step" ]] || step="$(printf '%s\n' "$g" | awk -F'\t' '$2=="not met" && $4 !~ /^(accept|leftover|test-command|spec-approval)/{print $4; exit}')"   # work before questions
  [[ -n "$step" ]] || step="$(printf '%s\n' "$g" | awk -F'\t' '$2=="not met"{print $4; exit}')"
  _EXLOOM_STEP="${step:-blocked}"
}
exloom_next_step() {   # <branch>
  local _w; _w="$(_exloom_elsewhere "$1")" && { _exloom_there "$_w" exloom_next_step "$@"; return; }
  _exloom_next_step_core "$@"; unset _EXLOOM_TIPC _EXLOOM_G_KEY
  printf '%s\n' "$_EXLOOM_STEP"
}

exloom_criteria_matrix() {   # <checklist> <tip> [spec.md]
  _exloom_matrix_table "$(_exloom_show "$2" "$(exloom_verdict_dir "$1")/proof.json" | grep -F '"result":"PROVED"' | tail -1 | sed -n 's/.*"matrix":"\([^"]*\)".*/\1/p')" "${3:-}"
}

_exloom_proved_count() {   # <checklist> <tip> <spec>: "n of m criteria proved", or why there is no count
  local refs existing total matrix line res
  line="$(_exloom_proof_line "$1" "$2")"; res="$(printf '%s' "$line" | sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p')"
  if [[ -z "$3" || "$3" == none || ! -f "$3" ]]; then printf 'proof: %s' "${res:-not run}"; return 0; fi
  existing="$(exloom_spec_existing "$3")"
  refs="$(exloom_spec_criteria "$3" | grep -vxF -f <(printf '%s\n' "${existing:-//none//}"))"
  total="$(printf '%s' "$refs" | grep -c .)"
  [[ "$total" -gt 0 ]] || { printf 'proof: %s, no countable criteria' "${res:-not run}"; return 0; }
  matrix="$(_exloom_show "$2" "$(exloom_verdict_dir "$1")/proof.json" | grep -F '"result":"PROVED"' | tail -1 | sed -n 's/.*"matrix":"\([^"]*\)".*/\1/p' | tr ';' '\n')"
  printf '%s of %s criteria proved' "$(printf '%s\n' "$matrix" | grep '=yes$' | cut -d= -f1 | sort -u | grep -cxF -f <(printf '%s\n' "$refs"))" "$total"
  [[ "$res" == NOT_APPLICABLE ]] && printf ': the tests fail without the change'
  return 0
}

_exloom_minutes() { if [[ $1 -lt 60 ]]; then printf '%s min' "$1"; else printf '%s h %s min' "$(( $1 / 60 ))" "$(( $1 % 60 ))"; fi; }

_exloom_branch_merged() {   # <branch>: its remote branch is gone, or a protected branch already holds its checklist
  local r
  exloom_is_protected_branch "$1" && return 1
  [[ "$(git for-each-ref --format='%(upstream:track)' "refs/heads/$1" 2>/dev/null)" == "[gone]" ]] && return 0
  for r in $(git for-each-ref --format='%(refname)' refs/remotes/origin refs/heads 2>/dev/null); do
    exloom_is_protected_branch "${r#refs/remotes/origin/}" || exloom_is_protected_branch "${r#refs/heads/}" || continue
    MSYS_NO_PATHCONV=1 git cat-file -e "$r:.claude/reviews/$1.md" 2>/dev/null && return 0
  done
  return 1
}
_exloom_runs_file() { local c; c="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && printf '%s/exloom/runs' "$c"; }
_exloom_worktrees() {   # "<folder><TAB><branch>" for the main checkout and each linked worktree
  git worktree list --porcelain 2>/dev/null | tr -d '\r' | awk '/^worktree /{w=substr($0,10)} /^branch refs\/heads\//{print w "\t" substr($0,19)}'
}
# A branch's records are in the folder it is checked out in. Prints that folder when it is not this one.
_exloom_elsewhere() {   # <branch>
  local w
  [[ "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" == "$1" ]] && return 1
  w="$(_exloom_worktree_of "$1")"; [[ -n "$w" && -d "$w" ]] && printf '%s' "$w"
}
_exloom_there() {   # <folder> <function> [args]: run it in that folder
  ( cd "$1" 2>/dev/null || exit 1; unset _EXLOOM_POL_LOADED _EXLOOM_FP _EXLOOM_FP_TIP _EXLOOM_BI_KEY _EXLOOM_TIPC _EXLOOM_G_KEY _EXLOOM_RISK_KEY; shift; "$@" )
}
_exloom_worktree_of() { _exloom_worktrees | awk -F'\t' -v b="$1" '$2==b {print $1; exit}'; }   # <branch>

# The folder of the job the calling agent belongs to. 0 when the agent is in a run started from the
# shipped script (the folder is empty when that run works in the session's folder), else 1.
exloom_agent_root() {   # <hook input>
  local aid at f d r c tp pd i=0
  [[ "$1" == *'"agent_id"'* ]] || return 1
  aid="$(exloom_json_field "$1" agent_id | tr -cd 'A-Za-z0-9_-')"; [[ -n "$aid" ]] || return 1
  f="$(_exloom_runs_file)" || f=""
  at="$(exloom_json_field "$1" agent_type)"
  # A run in another repository is listed there; the session's own run folders say where.
  tp="$(exloom_json_field "$1" transcript_path | tr '\\' '/' | sed 's#//*#/#g')"; tp="${tp%.jsonl}/subagents/workflows"
  [[ -n "$f" || -d "$tp" ]] || return 1
  while :; do
    if [[ -n "$f" && -f "$f" ]]; then
      while IFS=$'\t' read -r d r; do
        [[ -n "$d" && -f "$d/agent-$aid.jsonl" ]] && { printf '%s' "${r%$'\r'}"; return 0; }
      done < "$f"
    fi
    # Elsewhere a run counts only when the job's own repository lists this very run folder for that job.
    for pd in "$tp"/*/; do
      pd="${pd%/}"; [[ -f "$pd/agent-$aid.jsonl" && -f "$pd/exloom-job" ]] || continue
      c="$(head -1 "$pd/exloom-job" | tr -d '\r')"; [[ -n "$c" && -f "$c/exloom/runs" ]] || continue
      while IFS=$'\t' read -r d r; do
        r="${r%$'\r'}"; [[ -n "$d" && -n "$r" && -d "$r" && "$d" -ef "$pd" ]] || continue
        [[ "$(git -C "$r" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" -ef "$c" ]] && { printf '%s' "$r"; return 0; }
      done < "$c/exloom/runs"
    done
    # A run is noted as it starts, and its first agent can ask a moment sooner.
    [[ "$at" == exloom:step-next && $i -lt 6 ]] || return 1
    i=$((i+1)); sleep 0.5
  done
}
exloom_enter_job() { local r; r="$(exloom_agent_root "$1")" && [[ -n "$r" && -d "$r" ]] && cd "$r" 2>/dev/null; return 0; }   # <hook input>

exloom_workflows_off() {   # prints why, when a setting this session can read switches Claude Code's workflows off
  local f
  case "${CLAUDE_CODE_DISABLE_WORKFLOWS:-}" in 1|true|TRUE|yes|YES) echo "CLAUDE_CODE_DISABLE_WORKFLOWS is set"; return 0 ;; esac
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}/settings.json" .claude/settings.json .claude/settings.local.json; do
    [[ -f "$f" ]] && tr -d '\r\n' < "$f" | grep -Eq '"disableWorkflows"[[:space:]]*:[[:space:]]*true' && { echo "disableWorkflows is true in $f"; return 0; }
  done
  return 1
}
exloom_workflows_help() {
  cat <<'EOF'
exloom cannot run here: after the spec is approved it does the work with Claude Code's Workflow tool, and that tool is off in this session.
To switch it on: open /config and turn on "Dynamic workflows". If "disableWorkflows" is in a settings.json or CLAUDE_CODE_DISABLE_WORKFLOWS is set, remove it. If your organization has switched workflows off, ask an administrator.
Then restart Claude Code and run /exloom again. Nothing was changed on this branch.
EOF
}

exloom_gate_active_anywhere() {   # records are guarded wherever the repository is set up or a branch is gated
  local wt b
  exloom_set_up || exloom_gate_active && return 0
  while IFS=$'\t' read -r wt b; do ( cd "$wt" 2>/dev/null && exloom_gate_active "$b" ) && return 0; done < <(_exloom_worktrees)
  return 1
}

# Where the job for <branch> runs. Prints its folder, creating a worktree beside the repository and
# returning this folder to the main line; prints nothing when the job runs in this folder.
exloom_job_start() {   # <branch>
  local b="$1" top wt back="" c dest f sp own step
  top="$(git rev-parse --show-toplevel 2>/dev/null)" || return 1
  [[ -n "$(exloom_test_command "$(git rev-parse -q --verify "refs/heads/$b" || echo HEAD)")" ]] || { echo 'exloom: no job yet: no test command is committed; pin one as the step "init" says' >&2; return 1; }
  wt="$(_exloom_worktree_of "$b")"
  [[ -n "$wt" && "$wt" != "$top" ]] && { printf '%s\n' "$wt"; return 0; }
  c="$(_exloom_person_choice ".claude/reviews/$b.md" job-folder "$(exloom_review_tip)" 0)"
  [[ "$c" == "This folder" ]] && return 0
  [[ "$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" == "$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" ]] || return 0
  command -v jq >/dev/null 2>&1 || python3 -I -c '' >/dev/null 2>&1 || { echo "exloom: neither jq nor python3 is installed, so the job runs in this folder" >&2; return 0; }
  [[ "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" == "$b" ]] || { echo "exloom: this folder is not on $b" >&2; return 1; }
  sp="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' ".claude/reviews/$b.md" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
  [[ -n "$sp" && "$sp" != none && "$sp" != /* && "$sp" != *..* && -f "$sp" ]] || sp=""
  # The approval marks the spec approved in the working tree; that edit is part of the answer.
  own=(); for f in ".claude/reviews/$b.md" ".claude/reviews/$b.verdicts" ".claude/reviews/$b.tasks" ".claude/reviews/$b.ledger.md" ${sp:+"$sp"}; do [[ -e "$f" ]] && own+=("$f"); done
  if [[ ${#own[@]} -gt 0 && -n "$(git status --porcelain -- "${own[@]}" 2>/dev/null)" ]]; then
    git add -- "${own[@]}" 2>/dev/null; git commit -q -m "chore(review): record the answers for $b" -- "${own[@]}" >/dev/null 2>&1
  fi
  step="$(exloom_next_step "$b" 2>/dev/null)"
  # commit-work is not in this list: the run commits what is work and sets aside what a tool generated, in this folder.
  case "$step" in setup|branch|init|commit|leftover|spec|spec-review|design|spec-approval|test-command)
    echo "exloom: no job yet: the step \"$step\" comes first, in this conversation" >&2; return 1 ;;
  esac
  [[ -n "$(git status --porcelain -- ':/.claude/reviews' 2>/dev/null)" ]] && { echo "exloom: .claude/reviews holds uncommitted files of another branch, so the job runs in this folder" >&2; return 0; }
  exloom_work_is_dirty && { echo "exloom: there are uncommitted changes here, so the job runs in this folder" >&2; return 0; }
  for c in "$(git rev-parse --abbrev-ref '@{-1}' 2>/dev/null)" main master develop dev; do
    [[ -n "$c" && "$c" != "$b" ]] && git show-ref --verify --quiet "refs/heads/$c" && exloom_is_protected_branch "$c" && { back="$c"; break; }
  done
  [[ -n "$back" ]] || { echo "exloom: no main branch to return this folder to, so the job runs here" >&2; return 0; }
  dest="$(dirname "$top")/$(basename "$top").worktrees/$(printf '%s' "$b" | tr -c 'A-Za-z0-9._-' '-')"
  [[ -e "$dest" ]] && { echo "exloom: $dest exists and is not the worktree of $b" >&2; return 1; }
  git checkout -q "$back" 2>/dev/null || { echo "exloom: could not switch this folder to $back, so the job runs here" >&2; return 0; }
  if ! git worktree add -q "$dest" "$b" >/dev/null 2>&1; then
    git checkout -q "$b" 2>/dev/null; echo "exloom: could not create $dest" >&2; return 1
  fi
  { [[ -f "$dest/.worktreeinclude" ]] && git -C "$top" ls-files --others --ignored --exclude-from="$dest/.worktreeinclude" 2>/dev/null; echo .claude/exloom.local.md; } \
    | tr -d '\r' | while IFS= read -r f; do
        [[ -n "$f" && -f "$top/$f" && ! -e "$dest/$f" ]] && mkdir -p "$(dirname "$dest/$f")" && cp -p "$top/$f" "$dest/$f"
      done
  _exloom_worktree_of "$b"
}

# Prints how the job's run ended: "push", the step a person is due at, or "stuck: <reason>". Prints "idle"
# when the run has written nothing for 30 minutes, else "running" after <seconds> (default 540).
exloom_job_wait() {   # [folder] [seconds]
  local f="${1:-}" end=$(( SECONDS + ${2:-540} )) nap="${EXLOOM_WAIT_NAP:-5}" gd e st sp why dir
  gd="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
  e="$(git -C "${f:-.}" rev-parse --absolute-git-dir 2>/dev/null)/exloom/run-end"
  while :; do
    if [[ -f "$e" ]]; then
      IFS=$'\t' read -r st sp why < "$e" || true
      [[ "$sp" =~ ^[a-z-]{1,30}$ ]] || sp=blocked
      case "$st" in ready) echo push ;; person) echo "$sp" ;; *) printf 'stuck: %s\n' "$(printf '%s' "$why" | tr -cd '[:print:]' | cut -c1-400)" ;; esac
      return 0
    fi
    dir="$(awk -F'\t' -v f="$f" '$2==f{d=$1} END{print d}' "$gd/exloom/runs" 2>/dev/null)"
    [[ -n "$dir" && -d "$dir" && -z "$(find "$dir" -type f -mmin -30 2>/dev/null | head -1)" ]] && { echo idle; return 0; }
    (( SECONDS + nap > end )) && { echo running; return 0; }
    sleep "$nap"
  done
}
exloom_jobs() {   # "<branch><TAB><folder><TAB><next step>" for each worktree whose branch uses exloom
  local wt b
  while IFS=$'\t' read -r wt b; do
    [[ -f "$wt/.claude/reviews/$b.md" ]] || continue
    printf '%s\t%s\t%s\n' "$b" "$wt" "$(_exloom_there "$wt" exloom_next_step "$b" 2>/dev/null)"
  done < <(_exloom_worktrees)
}

exloom_merged_worktrees() {   # linked worktrees whose branch is merged: "<path><TAB><branch>" per line
  local line wt="" br="" main
  main="$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p')"
  while IFS= read -r line; do
    case "$line" in
      "worktree "*) wt="${line#worktree }"; br="" ;;
      "branch refs/heads/"*) br="${line#branch refs/heads/}" ;;
      "") [[ -n "$wt" && -n "$br" && "$wt" != "$main" ]] && _exloom_branch_merged "$br" && printf '%s\t%s\n' "$wt" "$br"; wt="" ;;
    esac
  done < <(git worktree list --porcelain 2>/dev/null; echo)
}
_exloom_by() {   # <person log> <grep pattern>: "<name> on <date>" from the last matching click
  local l n; l="$(printf '%s\n' "$1" | grep -F -- "$2" | tail -1)"; [[ -n "$l" ]] || return 0
  n="$(printf '%s' "$l" | sed -n 's/.*"by":"\([^"]*\)".*/\1/p')"
  printf '%s on %s' "${n:-a person}" "$(printf '%s' "$l" | sed -n 's/.*"at":"\([0-9-]*\)T\([0-9:]\{5\}\).*/\1, \2 UTC/p')"
}
exloom_pr_note() {   # <branch>: what a pull request body ends with, for the person reviewing it
  local cl=".claude/reviews/$1.md" tip g v log spec ver bad sha lvl why rows wait="" built="" look="" ch="" old="" ag f line r
  tip="$(exloom_review_tip)"; g="$(exloom_guarantees "$cl" "$tip")"; v="$(exloom_verdict_dir "$cl")"
  log="$(_exloom_person_log "$cl" "$tip" 0)"; sha="$(git rev-parse --short=7 "$tip" 2>/dev/null)"
  spec="$(_exloom_show "$tip" "$cl" | sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
  ver="$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([0-9.]*\)".*/\1/p' "$EXLOOM_LIB_DIR/../.claude-plugin/plugin.json" 2>/dev/null | head -1)"
  bad=$(( 3 - $(printf '%s\n' "$g" | grep -cE $'^G[123]\t(met|accepted)\t') ))
  rows="$(printf '%s\n' "$g" | awk -F'\t' '{print ($2=="not met"?0:1) "\t" $0}' | sort -s -k1,1 | cut -f2- | while IFS=$'\t' read -r n st say _; do
    case "$n|$st" in
      G1\|met) [[ "$say" == "a person approved "* ]] && say="Approved by $(_exloom_by "$log" "\"spec\":\"$(_exloom_show "$tip" "$spec" | exloom_spec_fingerprint)\""). Spec: \`$spec\`" ;;
      G2\|met|G2\|accepted) hl="$([[ "$say" == *"headless stand-in"* ]] && echo 1)"; say="$(exloom_required_reviewers "$tip" | sed 's/ /, /g') approved this code$(r=$(( $(exloom_round_count "$cl" "$tip") - 1 )); [[ $r -gt 0 ]] && printf ', after %s fix round%s' "$r" "$([[ $r -gt 1 ]] && echo s)")$( [[ "$st" == accepted ]] && { [[ -n "$hl" ]] && printf '; a headless run, not a person, accepted the findings left open' || printf '; a person accepted the findings left open'; })" ;;
      G3\|met|G3\|accepted) line="$(_exloom_tests_line "$cl" "$tip")"; f="$(printf '%s' "$line" | sed -n 's/.*"secs":\([0-9]*\).*/\1/p')"
        say="The full test suite passed${f:+ ($([[ $f -lt 60 ]] && echo "under a minute" || _exloom_minutes $(( (f + 30) / 60 ))))}$(_exloom_proved_count "$cl" "$tip" "$spec" | sed -n 's/^\([0-9]* of [0-9]*\) criteria proved$/. \1 acceptance criteria have a test that fails without the change/p')" ;;
    esac
    printf '| %s | %s | %s |\n' "$(printf '%s' "$_EXLOOM_G_NAMES" | awk -F'\t' -v n="$n" '$1==n {print $2}')" "$(case "$st" in met) echo Passed ;; accepted) echo Accepted ;; *) echo "Not passed" ;; esac)" "$say"
  done)"
  {
    if [[ "$bad" -eq 0 ]]; then printf '## exloom: ready to merge\n\nAll three checks passed on commit `%s`.\n\n' "$sha"
    else printf '## exloom: not ready\n\n%s of 3 checks have not passed on commit `%s`.\n\n' "$bad" "$sha"; fi
    printf '| Check | Result | How it was checked |\n|---|---|---|\n%s\n' "$rows"
    if [[ "$bad" -gt 0 ]]; then
      wait="$(exloom_open_findings "$cl" "$tip" | awk -F'\t' '{printf "- `%s`: %s (%s)\n", $2, $5, $1}')"
      [[ -z "$wait" ]] || printf '\n### Waiting on\n\n%s\n' "$wait"
      printf '\nThe rest of the note appears once all three checks pass.\n'
    else
      exloom_risk "$tip" >/dev/null 2>&1; why="$_EXLOOM_RISK_REASONS"; lvl="$(exloom_risk "$tip" 2>/dev/null)"
      case "$lvl" in
        *security) printf '\n**Why these reviews:** %s, so a security review was required.\n' "$why" ;;
        risky) printf '\n**Why these reviews:** %s, so an adversarial review was required.\n' "$why" ;;
        *) printf '\n**Why these reviews:** a low-risk change, so code review alone.\n' ;;
      esac
      [[ -n "$spec" && "$spec" != none ]] && built="$(_exloom_show "$tip" "$spec" | tr -d '\r' | sed -n 's/^\(R-[0-9]*\)[[:space:]]*·[^:]*:[[:space:]]*/- \1: /p' | sed 's/[[:space:]]*\[[^]]*\][[:space:]]*$//')"
      [[ -z "$built" ]] || printf '\n### What was built\n\n%s\n' "$built"
      line="$(_exloom_show "$tip" "$v/smoke.json" | grep -F '"check":"smoke"' | tail -1)"
      [[ -z "$line" ]] || printf '\n### Tried as a user\n\nRan `%s`, which exited %s. Its output is in `%s/smoke.out`.\n' "$(printf '%s' "$line" | sed -n 's/.*"cmd":"\([^"]*\)".*/\1/p' | sed -E 's/ *$//; s/(authorization[=: ]+)[^ ]+( +[^ "'"'"']+)?/\1***/Ig; s/(^| )-u[= ]*[^ ]+/\1-u ***/g; s/(^| )--user[= ]+[^ ]+/\1--user ***/g; s/(token|key|secret|passw[a-z]*|auth[a-z]*|bearer)([=: ]+)[^ ]+/\1\2***/Ig; s#://[^/@ ]*@#://***@#g')" "$(printf '%s' "$line" | sed -n 's/.*"exit":\([0-9]*\).*/\1/p')" "$v"
      look="$( [[ "$(_exloom_person_choice "$cl" smoke "$tip" 0)" != "Waive it" ]] || { by="$(_exloom_by "$log" '"key":"smoke","answer":"Waive it"' | sed 's/ on .*//')"
          printf '%s' "$log" | grep -qF '"key":"smoke","answer":"Waive it"' && printf -- '- **Skipped by a person:** the app was not run before review; %s chose "Skip it".\n' "$by" || printf -- '- **Skipped by a headless run, not a person:** the app was not run before review.\n'; }
        _exloom_show "$tip" "$v/headless.jsonl" | grep -F "\"what\":\"unproved\",\"fingerprint\":\"$(_exloom_proof_line "$cl" "$tip" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')\"" | grep -qF "\"branch\":\"$(exloom_branch_identity "$tip")\"" \
          && [[ "$(printf '%s\n' "$g" | grep $'^G3\t')" == $'G3\taccepted\t'* ]] && printf -- '- **Accepted by a headless run, not a person:** no test is proved to catch this change.\n'
        [[ "$(printf '%s\n' "$g" | grep $'^G2\t')" == *"headless stand-in"* ]] && exloom_open_findings "$cl" "$tip" | awk -F'\t' '{printf "- **Accepted by a headless run, not a person:** `%s`: %s (%s).\n", $2, $5, $1}'
        [[ "$(printf '%s\n' "$g" | grep $'^G3\t')" == *"a person accepted that no test"* ]] && printf -- '- **Accepted by a person:** no test is proved to catch this change; %s chose to ship it.\n' "$(_exloom_by "$log" "\"key\":\"unproved\",\"answer\":\"$(_exloom_proof_line "$cl" "$tip" | sed -n 's/.*"head":"\([0-9a-f]\{40\}\)".*/\1/p')\"" | sed 's/ on .*//')"
        for ag in $(exloom_required_reviewers "$tip"); do _exloom_standing_findings "$cl" "$tip" "$ag" | awk -F'\t' '$6==1'; done | while IFS=$'\t' read -r ag f fp _ why _; do
          printf -- '- **Accepted by a person:** `%s`: %s (%s). %s\n' "$f" "$why" "$ag" "$(printf '%s\n' "$log" | grep -F "\"finding\":\"$fp\"" | tail -1 | sed -n 's/.*"answer":"ticket".*"by":"\([^"]*\)".*/\1 chose to fix it later, with a ticket./p; s/.*"answer":"accept".*"by":"\([^"]*\)".*/\1 chose "not a real problem"./p')"
        done
        [[ -n "$spec" && "$spec" != none ]] && _exloom_show "$tip" "$spec" | tr -d '\r' | grep -E '^R-[0-9]+.*\[assumed\][[:space:]]*$' \
          | sed 's/^\(R-[0-9]*\)[[:space:]]*·[^:]*:[[:space:]]*/- **Not confirmed by a person:** \1: /; s/[[:space:]]*\[assumed\][[:space:]]*$/. Nobody was asked; this was the agent'"'"'s assumption./' )"
      [[ -z "$look" ]] || printf '\n### Please look at\n\n%s\n' "$look"
      ch="$(git log --format=%b "$(exloom_fork_point "$tip" 2>/dev/null)..$tip" 2>/dev/null | sed -n 's/^Choice: \(.*\)/- \1/p')"
      [[ -z "$ch" ]] || printf '\n### Choices made while building\n\n%s\n' "$ch"
      old="$(cat "$v/"*.findings.jsonl 2>/dev/null | grep -E '"severity":"LOW"|"scope":"(PRE-EXISTING|OUT-OF-SCOPE)"' \
        | sed -n 's/.*"agent":"\([^"]*\)".*"cite":"\([^"]*\)".*"reason":"\(.*\)"}$/- `\2`: \3 (\1)/p' | awk -F'`' '!seen[$2]++')"
      [[ -z "$old" ]] || printf '\n### Found, not changed here\n\n%s\n' "$old"
    fi
    printf '\nChecked by [exloom %s](https://github.com/Expeed-Software/exloom) · records in `%s/`\n' "$ver" "$v"
  } | sed 's/l1-reviewer/code review/g; s/adversarial-reviewer/adversarial review/g; s/security-auditor/security review/g'
}
# A line added below the generated report, under no heading, is read as an instruction: it is not lost.
exloom_asked() {   # stdin: a checklist. What was asked beyond the spec: its Instructions, and lines under no heading below the report
  awk '/^## Instructions[[:space:]]*$|^<!-- \/exloom:report -->/{on=1; next} /^<!-- exloom:report|^## /{on=0} on && NF'
}
exloom_branch_summary() {   # <branch> [end-time]
  local _w; _w="$(_exloom_elsewhere "$1")" && { _exloom_there "$_w" exloom_branch_summary "$@"; return; }
  local cl=".claude/reviews/$1.md" v tip start end secs=0 wait idle fork dur="time not recorded" spec
  v="$(exloom_verdict_dir "$cl")"; tip="$(exloom_review_tip)"
  start="$( { git log --diff-filter=A --format=%cI -- "$cl" 2>/dev/null | tail -1
             cat "$v"/dispatches.jsonl "$v"/*.json 2>/dev/null | sed -n 's/.*"at":"\([0-9T:Z-]*\)".*/\1/p'; } \
           | while IFS= read -r t; do [[ -n "$t" ]] && date -u -d "$t" +%Y-%m-%dT%H:%M:%SZ 2>/dev/null; done | sort | head -1)"
  end="${2:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  if [[ -n "$start" ]] && secs=$(( $(date -u -d "$end" +%s 2>/dev/null) - $(date -u -d "$start" +%s 2>/dev/null) )) 2>/dev/null && [[ $secs -ge 0 ]]; then
    dur="$(_exloom_minutes $(( secs / 60 )))"
    wait="$(sed -n 's/.*"asked":"\([0-9T:Z-]*\)".*"at":"\([0-9T:Z-]*\)".*/\1 \2/p' "$v/person-input.jsonl" 2>/dev/null | sort -u \
      | while read -r a z; do echo $(( $(date -u -d "$z" +%s 2>/dev/null || echo 0) - $(date -u -d "$a" +%s 2>/dev/null || echo 0) )); done \
      | awk '$1>0 {s+=$1} END {print s+0}')"
    [[ "$wait" -le "$secs" ]] || wait=0
    fork="$(exloom_fork_point HEAD 2>/dev/null || true)"
    # An hour with nothing recorded and no question open is time nobody was working.
    idle="$( { git log --format='%ct e' "${fork:+$fork..}HEAD" 2>/dev/null
               cat "$v"/dispatches.jsonl "$v"/*.json "$v"/*.findings.jsonl 2>/dev/null | sed -n 's/.*"at":"\([0-9T:Z-]*\)".*/\1 e/p'
               sed -n 's/.*"asked":"\([0-9T:Z-]*\)".*"at":"[0-9T:Z-]*".*/\1 a/p' "$v/person-input.jsonl" 2>/dev/null
               sed -n 's/.*"asked":"[0-9T:Z-]*".*"at":"\([0-9T:Z-]*\)".*/\1 z/p' "$v/person-input.jsonl" 2>/dev/null
               printf '%s e\n%s e\n' "$start" "$end"; } | awk '
      function ep(s,  y,m,d) { if (s ~ /^[0-9]+$/) return s+0; y=substr(s,1,4)+0; m=substr(s,6,2)+0; d=substr(s,9,2)+0; if (m<=2) { y--; m+=12 }
        return (365*y + int(y/4) - int(y/100) + int(y/400) + int((153*(m-3)+2)/5) + d - 719469)*86400 + substr(s,12,2)*3600 + substr(s,15,2)*60 + substr(s,18,2) }
      NF==2 { print ep($1), $2 }' | sort -k1,1n -k2,2 | awk -v s0="$(date -u -d "$start" +%s 2>/dev/null)" -v s1="$(date -u -d "$end" +%s 2>/dev/null)" '
      $1<s0 || $1>s1 { next } p!="" { g=$1-p; if (!(pk=="a" && $2=="z") && g>3600) idle+=g } { p=$1; pk=$2 } END { print idle+0 }')"
    [[ "$idle" =~ ^[0-9]+$ && $(( wait + idle )) -le "$secs" ]] || idle=0
    if [[ "$idle" -gt 0 ]]; then
      dur="$dur ($(_exloom_minutes $(( (secs - wait - idle) / 60 ))) working, $([[ "$wait" -ge 60 ]] && printf '%s waiting for a person, ' "$(_exloom_minutes $(( wait / 60 )))")$(_exloom_minutes $(( idle / 60 ))) idle)"
    elif [[ "$wait" -gt 0 ]]; then dur="$dur ($(_exloom_minutes $(( (secs - wait) / 60 ))) working, $(_exloom_minutes $(( wait / 60 ))) waiting for a person)"; fi
  fi
  spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' "$cl" 2>/dev/null | head -1 | tr -d '\r[:space:]')"
  printf '%s · %s review pass(es) · %s · %s%s\n' "$dur" "$(exloom_round_count "$cl" "$tip")" \
    "$(exloom_guarantees "$cl" "$tip" | awk -F'\t' '{printf "%s%s %s", (NR>1?", ":""), $1, $2}')" "$(_exloom_proved_count "$cl" "$tip" "$spec")" \
    "$([[ "$(_exloom_tests_line "$cl" "$tip")" == *'"retried":true'* ]] && printf ' · the tests passed on a second run after a failure')"
}

exloom_status_line() {   # <branch> [next step, when the caller already knows it]
  local _w; _w="$(_exloom_elsewhere "$1")" && { _exloom_there "$_w" exloom_status_line "$@"; return; }
  local cl=".claude/reviews/$1.md" tip tasks
  tip="$(exloom_review_tip 2>/dev/null)"; tasks="$(exloom_task_progress "$1")"
  printf '%s%s · review %s/%s · %s · next: %s\n' "$(exloom_risk HEAD 2>/dev/null || echo 'base unknown')" "${tasks:+ · task $tasks}" \
    "$(exloom_round_count "$cl" "$tip")" 3 \
    "$(exloom_guarantees "$cl" "$tip" | awk -F'\t' '{printf "%s%s %s", (NR>1?", ":""), $1, $2}')" "${2:-$(exloom_next_step "$1")}"
}

# Writes .claude/reviews/<branch>.md. The part above the report marker is the person's; the block below it is rebuilt from the records.
# What each reviewer checked and found, for a person to read. Reviewer text is quoted, so no line of it reads as a heading here.
_exloom_review_text() {   # <checklist> <tip>
  local v a rows="" rep
  v="$(exloom_verdict_dir "$1")"
  printf '\n### Review\n\n'
  for a in $(exloom_required_reviewers "$2"); do
    rows+="$(_exloom_show "$2" "$v/$a.findings.jsonl" | ST="$(_exloom_standing_findings "$1" "$2" "$a")" awk -v a="$a" '
      function field(k,  s) { s=$0; if (!sub(".*\"" k "\":\"","",s)) return ""; sub(/".*/,"",s); return s }
      BEGIN { n=split(ENVIRON["ST"], L, "\n"); for (i=1;i<=n;i++) { split(L[i], F, "\t"); if (F[2]=="") continue; if (F[6]=="0") open[F[2]]=1; else acc[F[2]]=1 } }
      { c=field("cite"); sc=field("scope"); if (c=="") next; if (sc=="ADDRESSED") { adr[c]=1; next }
        if (!(c in sev)) order[++m]=c; sev[c]=field("severity"); why[c]=field("reason"); scope[c]=sc }
      END { for (i=1;i<=m;i++) { c=order[i]; r=why[c]; gsub(/\|/,"/",r); if (length(r)>220) r=substr(r,1,217) "..."
        s=(c in open) ? "open" : (c in acc) ? "accepted by a person" : ((scope[c]=="IN-SCOPE" && sev[c]!="LOW") || (c in adr)) ? "fixed" : "noted, not blocking"
        printf "| %s | %s | %s | %s | %s |\n", c, sev[c], a, s, r } }')"$'\n'
  done
  rows="$(printf '%s' "$rows" | grep . || true)"
  if [[ -n "$rows" ]]; then printf '| Where | Severity | Found by | Now | What |\n|---|---|---|---|---|\n%s\n' "$rows"; else printf 'No findings recorded.\n'; fi
  for a in $(exloom_required_reviewers "$2"); do
    rep="$(_exloom_show "$2" "$v/$a.report.md")"; [[ -n "$rep" ]] || continue
    printf '\n<details><summary>%s: what it checked, in its own words</summary>\n\n' "$a"
    printf '%s\n' "$rep" | head -150 | sed 's/^/> /'
    [[ "$(printf '%s\n' "$rep" | wc -l)" -le 150 ]] || printf '>\n> (cut here; all of it is in %s)\n' "$v/$a.report.md"
    printf '\n</details>\n'
  done
}
exloom_render_report() {   # <branch>
  local _w; _w="$(_exloom_elsewhere "$1")" && { _exloom_there "$_w" exloom_render_report "$@"; return; }
  local branch="$1" file human tip risk spec v a kind sha at line log
  file=".claude/reviews/${branch}.md"; v="$(exloom_verdict_dir "$file")"
  mkdir -p "$(dirname "$file")" || return 1
  if [[ -f "$file" ]]; then human="$(tr -d '\r' < "$file" | awk '/^<!-- exloom:report/{skip=1} !skip && t && /^## /{t=0} !skip && t && NF && !h{print "\n## Instructions\n"; h=1} !skip{print} /^<!-- \/exloom:report -->/{skip=0; t=1}')"
  else human="$(cat "$EXLOOM_LIB_DIR/../templates/review-checklist.md")"; human="${human//<branch-name>/$branch}"; fi
  printf '%s\n' "$human" | sed -e :a -e '/^\n*$/{$d;N;ba' -e '}' > "$file"
  tip="$(exloom_review_tip)"; risk="$(exloom_risk "$tip" 2>/dev/null || echo 'unknown: no base branch found; set **Base branch:** above')"
  spec="$(printf '%s\n' "$human" | sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' | head -1 | tr -d '[:space:]')"
  log="$(_exloom_person_log "$file" "$tip" 0)"
  {
    printf '\n<!-- exloom:report — generated by /exloom from the records; edits here are replaced -->\n## Evidence\n\n'
    printf 'Code commit: %s\nRisk: %s%s\n\n### Guarantees\n\n' "$(git rev-parse HEAD)" "$risk" "${_EXLOOM_RISK_REASONS:+ (${_EXLOOM_RISK_REASONS})}"
    exloom_guarantees "$file" "$tip" | _exloom_guarantee_text
    printf '\n### Decisions by a person\n\n'
    printf '%s\n' "$log" | sed -n 's/.*"check":"person-input","spec":"\([0-9a-f]\{12\}\).*"at":"\([^"]*\)".*/- Spec approved (\1) at \2/p'
    printf '%s\n' "$log" | sed -n 's/.*"key":"\(test-command\|unproved\|quick-fix\|work-type\)","answer":"\([^"]*\)".*"at":"\([^"]*\)".*/- \1: \2 at \3/p'
    printf '%s\n' "$log" | sed -n 's/.*"key":"finding","answer":"\([a-z]*\)","finding":"[^"]*","cite":"\([^"]*\)".*"at":"\([^"]*\)".*/- Finding \2: \1 at \3/p'
    _exloom_show "$tip" "$v/headless.jsonl" | sed -nE 's/.*"what":"([a-z-]*)".*"by":"([^"]*)".*"at":"([^"]*)".*/- \1: headless stand-in (\2) at \3, not a person/p; s/.*"what":"([a-z-]*)".*"at":"([^"]*)".*/- \1: headless stand-in at \2, not a person/p'
    _exloom_review_text "$file" "$tip"
    printf '\n### Reviewers\n\n| Reviewer | Verdict | Commit |\n|---|---|---|\n'
    for a in $(exloom_required_reviewers "$tip"); do
      read -r kind sha at <<< "$(_exloom_last_verdict "$file" "$tip" "$a")"
      printf '| %s | %s | %s |\n' "$a" "${kind:-not run}" "${sha:0:12}"
    done
    printf '\n### Tests, smoke and proof\n\n'
    line="$(_exloom_tests_line "$file" "$tip")"
    if [[ -n "$line" ]]; then printf -- '- Tests: `%s`, exit %s, at %s%s\n' "$(printf '%s' "$line" | sed -n 's/.*"cmd":"\([^"]*\)".*/\1/p')" \
      "$(printf '%s' "$line" | sed -n 's/.*"exit":\([0-9]*\).*/\1/p')" "$(printf '%s' "$line" | sed -n 's/.*"head":"\([0-9a-f]\{12\}\).*/\1/p')" "$([[ "$line" == *'"retried":true'* ]] && printf ', on a second run after a failure')"
    else printf -- '- Tests: none recorded\n'; fi
    line="$(_exloom_show "$tip" "$v/smoke.json" | tail -1)"
    if [[ -n "$line" ]]; then printf -- '- Smoke: `%s`, exit %s (output in smoke.out)\n' "$(printf '%s' "$line" | sed -n 's/.*"cmd":"\([^"]*\)".*/\1/p')" \
      "$(printf '%s' "$line" | sed -n 's/.*"exit":\([0-9]*\).*/\1/p')"
    else printf -- '- Smoke: none recorded\n'; fi
    printf -- '- Proof: %s\n\n' "$(_exloom_proved_count "$file" "$tip" "$spec")"
    line="$(printf '%s\n' "$log" | sed -n 's/.*"key":"leave-out","answer":"leave","path":"\([^"]*\)".*"at":"\([^"]*\)".*/- `\1`, by a person at \2/p')"
    [[ -z "$line" ]] || printf '### Left out of git\n\nNot part of the branch: untracked on the machine that built it, and a person chose to leave each out.\n\n%s\n\n' "$line"
    exloom_criteria_matrix "$file" "$tip" "$spec"
    printf '\n### Summary\n\n%s\n<!-- /exloom:report -->\n' "$(exloom_branch_summary "$branch")"
  } >> "$file"
}

_exloom_block() {   # <action> <detail>
  local first
  if [[ "${EXLOOM_VERBOSE:-0}" != "1" && "${CLAUDE_PLUGIN_OPTION_VERBOSE:-false}" != "true" ]]; then
    first="$(printf '%s\n' "$2" | sed -n '/[^[:space:]]/{s/^[[:space:]]*//;p;q;}')"
    printf 'exloom: blocked — %s → run /exloom\n' "$first" >&2
    return 0
  fi
  cat >&2 <<EOF
exloom: BLOCKED — cannot $1.

$2

Do not change any setting to get past this, and never set the bypass yourself.
Only the user can choose the emergency bypass: EXLOOM_REVIEW_SKIP=1 under "env" in
their own Claude Code settings.json. It records itself in .claude/reviews/<branch>.bypass.json.
EOF
}
