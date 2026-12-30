#!/usr/bin/env bash
# exloom: UserPromptSubmit hook. Keeps the developer's last message, outside the work tree, so that
# scripts/exloom.sh can put the request on the branch's record in their own words. Never blocks.
set -u
XL_IN=""; if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' XL_IN || true; fi
[[ -n "$XL_IN" ]] || exit 0
_d="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d=.
# shellcheck source=/dev/null
. "$_d/lib.sh" 2>/dev/null || exit 0
cwd="$(xl_in cwd)"; [[ -n "$cwd" && -d "$cwd" ]] && cd "$cwd" 2>/dev/null
g="$(git rev-parse --git-common-dir 2>/dev/null)" || exit 0
text="$(xl_in prompt)"
case "$text" in ''|'<task-notification>'*|'<system'*|'<local-command'*|'<command-'*) exit 0 ;; esac
mkdir -p "$g/exloom" 2>/dev/null || exit 0
xl_line fact said text "$(printf '%s' "$text" | cut -c1-4000)" by "$(xl_who)" at "$(xl_now)" > "$g/exloom/said" 2>/dev/null
exit 0
