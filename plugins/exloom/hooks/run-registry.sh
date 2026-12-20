#!/usr/bin/env bash
# exloom — PostToolUse(Workflow). Notes a run that was started from the script this plugin ships,
# with the folder its job works in, so a verdict counts only from such a run. Never blocks; exits 0.
set -u
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
[[ "$IN" == *transcriptDir* ]] || exit 0
_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_DIR" == "${BASH_SOURCE[0]}" ]] && _DIR=.
case "$_DIR" in /*|[A-Za-z]:*) ;; *) _DIR="$PWD/$_DIR" ;; esac
SHIPPED="$_DIR/../workflows/run.js"
[[ -f "$SHIPPED" ]] || exit 0
if command -v jq >/dev/null 2>&1; then
  script="$(printf '%s' "$IN" | jq -j '.tool_input.script // empty' 2>/dev/null)"
  dir="$(printf '%s' "$IN" | jq -r '.tool_response.transcriptDir // empty' 2>/dev/null)"
  folder="$(printf '%s' "$IN" | jq -r '.tool_input.args | if type=="object" then (.folder // "") else "" end | if type=="string" then . else "" end' 2>/dev/null)"
elif command -v python3 >/dev/null 2>&1; then
  script="$(printf '%s' "$IN" | python3 -I -c 'import json,sys
d=json.load(sys.stdin); sys.stdout.write((d.get("tool_input") or {}).get("script") or "")' 2>/dev/null)"
  dir="$(printf '%s' "$IN" | python3 -I -c 'import json,sys
d=json.load(sys.stdin); r=d.get("tool_response"); print((r.get("transcriptDir") or "") if isinstance(r,dict) else "")' 2>/dev/null)"
  folder="$(printf '%s' "$IN" | python3 -I -c 'import json,sys
a=(json.load(sys.stdin).get("tool_input") or {}).get("args"); f=a.get("folder") if isinstance(a,dict) else ""; print(f if isinstance(f,str) else "")' 2>/dev/null)"
else exit 0; fi
folder="$(printf '%s' "$folder" | tr -d '\r' | tr '\\' '/')"; folder="${folder%/}"
dir="$(printf '%s' "$dir" | tr -d '\r' | tr '\\' '/')"
[[ -n "$dir" && "$dir" != *$'\n'* ]] || exit 0
_norm() { tr -d '\r' | awk '{sub(/[ \t]+$/,""); l[NR]=$0} END{n=NR; while(n>0 && l[n]=="") n--; for(i=1;i<=n;i++) print l[i]}' | git hash-object --stdin 2>/dev/null; }
gd=""; [[ -n "$folder" && -d "$folder" ]] && gd="$(git -C "$folder" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
[[ -n "$gd" ]] || gd="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || exit 0
if [[ "$(printf '%s' "$script" | _norm)" != "$(_norm < "$SHIPPED")" ]]; then   # a folder reused by another script is no longer a run's
  if [[ -n "$dir" && -f "$gd/exloom/runs" ]] && grep -qF -- "$dir	" "$gd/exloom/runs"; then
    t="$(mktemp "$gd/exloom/runs.XXXXXX")" && { grep -vF -- "$dir	" "$gd/exloom/runs" > "$t"; cat "$t" > "$gd/exloom/runs"; rm -f "$t"; }
  fi
  exit 0
fi
[[ "$folder" != *$'\n'* && "$folder" != *$'\t'* ]] || exit 0
# A job's folder is a worktree of this repository, named as git names it.
[[ -z "$folder" ]] || git -C "$folder" worktree list --porcelain 2>/dev/null | tr -d '\r' | grep -qxF -- "worktree $folder" || exit 0
mkdir -p "$gd/exloom" 2>/dev/null || exit 0
grep -qF -- "$dir	" "$gd/exloom/runs" 2>/dev/null || printf '%s\t%s\n' "$dir" "$folder" >> "$gd/exloom/runs"
[[ -z "$folder" || ! -d "$dir" ]] || printf '%s\n' "$gd" > "$dir/exloom-job"
jd="$(git -C "${folder:-.}" rev-parse --absolute-git-dir 2>/dev/null)" && rm -f "$jd/exloom/run-end"
exit 0
