#!/usr/bin/env bash
# exloom: the lead's commands. Run from the folder of the branch being worked on.
#   start            put the developer's request on the branch's record; print where the branch stands
#   asked            put the developer's latest message on the record as a further request
#   brief <path>     name the brief the developer is asked to approve
#   stand-in         in a run with nobody to ask, stand in for the approval of the brief, on the record
#   note <what> -- <why>   record a decision the team made
#   status [branch]  the three facts, and what is open
#   finish           commit the record; print the three facts and the note for the pull request
set -u
_d="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d=.
# shellcheck source=/dev/null
. "$_d/../hooks/lib.sh" || exit 1
top="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "exloom: not in a git repository" >&2; exit 1; }
cd "$top" || exit 1
b="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
on_branch() {
  if [[ -z "$b" || "$b" == HEAD ]] || exloom_is_protected_branch "$b"; then
    echo "exloom: work happens on a branch of its own, not on ${b:-a detached commit}. Create one first: git switch -c <name>" >&2; exit 1
  fi
}
show() {   # <branch> <tip> <tip|disk>
  local base; base="$(xl_base "$2")"
  printf 'branch\t%s\nbase\t%s\ntip\t%s\n' "$1" "${base:0:12}" "$(git rev-parse --short=12 "$2" 2>/dev/null)"
  xl_status "$1" "$2" "$3"
}

said_to_record() {   # the developer's last message, as on-prompt.sh kept it, becomes a request line
  local g said text by
  g="$(git rev-parse --git-common-dir)"; said=""; [[ -f "$g/exloom/said" ]] && said="$(tr -d '\r' < "$g/exloom/said")"
  text="$(printf '%s\n' "$said" | xl_rows said text | sed -E 's#^/?exloom(:exloom)?[[:space:]]*##')"
  by="$(printf '%s\n' "$said" | xl_rows said by)"
  [[ -n "${text// /}" && "$text" != "$(xl_record "$b" disk | xl_rows request text | tail -1)" ]] && xl_append "$b" fact request text "$text" by "${by:-a person}"
  return 0
}

case "${1:-status}" in
  start)
    on_branch
    x="$(git rev-parse --git-common-dir)/info/exclude"; mkdir -p "$(dirname "$x")" 2>/dev/null
    grep -qxF '.claude/exloom-notes.md' "$x" 2>/dev/null || printf '.claude/exloom-notes.md\n' >> "$x"
    [[ -n "$(xl_record "$b" disk | xl_rows request text | tail -1)" ]] || said_to_record
    show "$b" HEAD disk
    printf 'request\t%s\n' "$(xl_record "$b" disk | xl_rows request text | tail -1 | cut -c1-300)"
    xl_no_person && printf 'person\tnobody is here to ask\n' ;;
  asked)
    on_branch; said_to_record
    printf 'request\t%s\n' "$(xl_record "$b" disk | xl_rows request text | tail -1 | cut -c1-300)" ;;
  brief)
    on_branch; p="${2:-}"
    [[ -f "$p" && "$p" != /* && "$p" != *..* ]] || { echo "exloom: name the brief by its path inside the repository" >&2; exit 1; }
    [[ "$(xl_record "$b" disk | xl_rows brief path | tail -1)" == "$p" ]] || xl_append "$b" fact brief path "$p"
    printf 'ask\tApprove brief %s?\n' "$p" ;;
  stand-in)
    on_branch
    xl_no_person || { echo "exloom: a person is here; ask them" >&2; exit 1; }
    p="$(xl_record "$b" disk | xl_rows brief path | tail -1)"; [[ -f "$p" ]] || { echo "exloom: no brief is named" >&2; exit 1; }
    xl_append "$b" fact stand-in brief "$p" print "$(git hash-object -- "$p")" by "a run started with nobody to ask" ;;
  note)
    on_branch; shift; all="$*"; what="${all%% -- *}"; why=""; [[ "$all" == *" -- "* ]] && why="${all#* -- }"
    [[ -n "$what" ]] || { echo "exloom: note <what> -- <why>" >&2; exit 1; }
    xl_append "$b" fact decision what "$what" why "$why" ;;
  status)
    [[ -n "${2:-}" ]] && { w="$(xl_worktree_of "$2")"; [[ -n "$w" ]] && cd "$w" && b="$2"; }
    [[ -f "$(xl_file "$b")" ]] || { echo "exloom: no work on record for branch $b"; exit 0; }
    show "$b" HEAD disk
    xl_open "$b" HEAD disk | while IFS= read -r t; do [[ -n "$t" ]] && printf 'ask\tPush branch %s although %s?\n' "$b" "$t"; done ;;
  finish)
    on_branch
    [[ -f "$(xl_file "$b")" ]] || { echo "exloom: no work on record for branch $b" >&2; exit 1; }
    left="$(git status --porcelain -- ':(top)' ':(top,exclude).claude/exloom' 2>/dev/null)"
    [[ -z "$left" ]] || { printf 'exloom: uncommitted work is left; commit what belongs to the branch first:\n%s\n' "$left" >&2; exit 1; }
    git add -f -- "$(xl_file "$b")" && { git diff --cached --quiet -- "$(xl_file "$b")" || git commit -q -m "exloom: the record of $b" -- "$(xl_file "$b")"; }
    show "$b" HEAD HEAD
    printf '\nFor the pull request:\n'
    xl_record "$b" HEAD | xl_rows decision what why | awk -F'\t' '{printf "- %s%s\n", $1, ($2!="" ? " (" $2 ")" : "")}'
    xl_open "$b" HEAD HEAD | while IFS= read -r t; do [[ -n "$t" ]] && printf 'ask\tPush branch %s although %s?\n' "$b" "$t"; done ;;
  *) echo "exloom: unknown command $1" >&2; exit 1 ;;
esac
exit 0
