#!/usr/bin/env bash
set -u
XL_IN=""; if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' XL_IN || true; fi
[[ "$XL_IN" == *'"exloom:'* ]] || exit 0
_d="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d=.
. "$_d/lib.sh" 2>/dev/null || exit 0
who="$(xl_in agent_type)"
case "$who" in exloom:reviewer|exloom:security-reviewer|exloom:tester) ;; *) exit 0 ;; esac
cwd="$(xl_in cwd)"; [[ -n "$cwd" && -d "$cwd" ]] && cd "$cwd" 2>/dev/null
git rev-parse --git-dir >/dev/null 2>&1 || exit 0
msg="$(xl_in last_assistant_message)"; id="$(xl_in agent_id)"; again="$(xl_in stop_hook_active)"

last() { printf '%s\n' "$msg" | tr -d '\r*`' | sed -n "s/^[[:space:]]*$1:[[:space:]]*//p" | tail -1 | sed 's/[[:space:]]*$//'; }
back() {
  [[ "$again" == true ]] && exit 0
  xl_line decision block reason "$1"; exit 0
}
folder_at() {
  local w b
  w="$(git rev-parse --show-toplevel 2>/dev/null)"; b="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  [[ -n "$b" && "$b" != HEAD && "$(git rev-parse HEAD 2>/dev/null)" == "$1" ]] && { printf '%s\t%s\n' "$w" "$b"; return 0; }
  while IFS=$'\t' read -r w b; do
    [[ "$(git -C "$w" rev-parse HEAD 2>/dev/null)" == "$1" ]] && { printf '%s\t%s\n' "$w" "$b"; return 0; }
  done < <(git worktree list --porcelain 2>/dev/null | tr -d '\r' | awk '/^worktree /{w=substr($0,10)} /^branch refs\/heads\//{print w "\t" substr($0,19)}')
  return 1
}
folder_with() {
  local w b at here found=""
  here="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
  while IFS=$'\t' read -r w b; do
    [[ -s "$w/$(xl_file "$b")" ]] && git merge-base --is-ancestor "$1" "refs/heads/$b" 2>/dev/null || continue
    at="$(xl_base "refs/heads/$b")"
    [[ -n "$at" ]] && git merge-base --is-ancestor "$1" "$at" 2>/dev/null && continue
    [[ "$b" == "$here" ]] && { printf '%s\t%s\n' "$w" "$b"; return 0; }
    found+="$w"$'\t'"$b"$'\n'
  done < <(git worktree list --porcelain 2>/dev/null | tr -d '\r' | awk '/^worktree /{w=substr($0,10)} /^branch refs\/heads\//{print w "\t" substr($0,19)}')
  [[ "$(printf '%s' "$found" | wc -l)" -eq 1 ]] && printf '%s' "$found"
}

if [[ "$who" == exloom:tester ]]; then
  sha="$(last TESTED)"; res="$(last TESTS)"; proof="$(last PROOF)"
  sha="$(git rev-parse -q --verify "${sha}^{commit}" 2>/dev/null)"
  [[ -n "$sha" && "$res" =~ ^(PASSED|FAILED)$ && "$proof" =~ ^(PROVED|CARRIED|NOT_TESTABLE|NOT_RUNNABLE|NOT_PROVED)$ ]] \
    || back "End your report with these three lines, filled in: TESTED: <the commit you tested>, TESTS: PASSED or FAILED, PROOF: PROVED, CARRIED, NOT_TESTABLE, NOT_RUNNABLE or NOT_PROVED."
  at="$(folder_at "$sha")" || back "TESTED names $sha, which is not the tip of a checked-out branch. Test the branch as it is now and name that commit."
  IFS=$'\t' read -r w b <<< "$at"
  [[ -z "$(git -C "$w" status --porcelain --untracked-files=no -- ':(top)' ':(top,exclude).claude/exloom' 2>/dev/null)" ]] \
    || back "The work tree is not as the branch has it: put back every file you changed for the proof (git restore --worktree), then report."
  ( cd "$w" && xl_append "$b" fact tests by "$who" id "$id" head "$sha" result "$res" proof "$proof" report "$(printf '%s' "$msg" | cut -c1-6000)" )
  exit 0
fi

range="$(last REVIEWED)"; scope="$(last SCOPE)"; verdict="$(last VERDICT)"
from="$(git rev-parse -q --verify "${range%%..*}^{commit}" 2>/dev/null)"; to="$(git rev-parse -q --verify "${range##*..}^{commit}" 2>/dev/null)"
[[ "$range" == *..* && -n "$from" && -n "$to" && -n "$scope" && "$verdict" =~ ^(APPROVED|CHANGES)$ ]] \
  || back "End your report with these three lines, filled in: REVIEWED: <first commit>..<last commit> (the range you read), SCOPE: all (or the area you were given), VERDICT: APPROVED or CHANGES."
git merge-base --is-ancestor "$from" "$to" 2>/dev/null || back "REVIEWED must run from an earlier commit to a later one on the branch."
[[ "$scope" == all || "$scope" == ALL || "$scope" == All ]] && scope=all
printf '%s\n' "$msg" | tr -d '\r*`#' | grep -Eq '^[[:space:]]*PROBLEM([[:space:]]+[0-9]+)?:' && verdict=CHANGES
if ! at="$(folder_at "$to")"; then
  at="$(folder_with "$to")"
  [[ -n "$at" ]] || back "REVIEWED ends at $to, which is not on a checked-out branch exloom works on. Name the last commit of the branch that you read."
  [[ "$verdict" == CHANGES || "$who $scope" == "exloom:reviewer all" ]] || back "REVIEWED ends at $to, and the branch has moved on. Review the branch as it is now and name its last commit."
fi
IFS=$'\t' read -r w b <<< "$at"
( cd "$w" && xl_append "$b" fact review agent "$who" id "$id" from "$from" to "$to" scope "$scope" verdict "$verdict" report "$(printf '%s' "$msg" | cut -c1-8000)" )
exit 0
