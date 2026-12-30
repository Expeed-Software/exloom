#!/usr/bin/env bash
# exloom: PreToolUse hook. Two rules, each a plain sentence when it refuses:
#   the branch record is written only by exloom; a reviewer or the tester changes no code.
# Everything else passes untouched.
set -u
XL_IN=""; if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' XL_IN || true; fi
[[ "$XL_IN" == *exloom* || "$XL_IN" == *CLAUDE_CODE_ENTRYPOINT* ]] || exit 0
_d="${BASH_SOURCE[0]%[/\\]*}"; [[ "$_d" == "${BASH_SOURCE[0]}" ]] && _d=.
# shellcheck source=/dev/null
. "$_d/lib.sh" 2>/dev/null || exit 0
tool="$(xl_in tool_name)"; who="$(xl_in agent_type)"
REC='(\.claude[/\\]+exloom([/\\"'"'"' ]|$)|exloom[/\\][^[:space:]]*\.jsonl|\.git[/\\]+exloom)'

if [[ "$tool" != Bash ]]; then
  path="$(xl_in tool_input.file_path)$(xl_in tool_input.notebook_path)"
  if printf '%s' "$path" | grep -Eq "$REC"; then
    echo "exloom: the branch record is written by exloom from what happened, never by hand. Leave it as it is." >&2; exit 2
  fi
  case "$who" in exloom:reviewer|exloom:security-reviewer|exloom:tester)
    echo "exloom: this agent reads and runs; it changes no file. Report what you found." >&2; exit 2 ;; esac
  exit 0
fi

cmd="$(xl_in tool_input.command)"; [[ -n "$cmd" ]] || exit 0
if printf '%s' "$cmd" | grep -Eq '(^|[^[:alnum:]_])CLAUDE_CODE_ENTRYPOINT=|(bash|sh|source|\.)[[:space:]][^;|&]*hooks[/\\](on-answer|on-agent-stop|on-prompt)\.sh'; then
  echo "exloom: the record is written from what happened in this session. A command may not run exloom's recorders or say that nobody is here." >&2; exit 2
fi
if printf '%s' "$cmd" | grep -Eq "$REC"; then
  # Reading the record, and committing it, are the only things a command does with it.
  rest="$(printf '%s\n' "$cmd" | tr '\n' ';' | sed -E 's/[0-9]?>[[:space:]]*\/dev\/null|2>&1//g; s/(\|\||&&|;|\||\$\(|`)/\n/g' | grep -E "$REC" \
    | grep -Ev '^[[:space:]]*(git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?(add|commit|show|log|diff|status|ls-files|check-ignore)|cat|ls|head|tail|wc|grep|test|\[)([[:space:]]|$)' )"
  if [[ -n "$rest" ]] || printf '%s' "$cmd" | grep -Eq -- '--out[a-z]*[= ]' || printf '%s' "$cmd" | grep -Eq ">>?[[:space:]]*[\"']?[^[:space:]]*${REC}"; then
    echo "exloom: the branch record is written by exloom from what happened, never by hand. Read it with cat or git show; commit it with git add and git commit." >&2; exit 2
  fi
fi
case "$who" in
  exloom:reviewer|exloom:security-reviewer) deny='(add|commit|push|reset|checkout|switch|restore|stash|rebase|merge|cherry-pick|revert|apply|clean|rm|mv|worktree)' ;;
  exloom:tester) deny='(add|commit|push|reset|checkout|switch|stash|rebase|merge|cherry-pick|revert|clean|worktree)' ;;
  *) exit 0 ;;
esac
if printf '%s\n' "$cmd" | grep -Eq "(^|[;&|(\`]|\\$\\()[[:space:]]*git([[:space:]]+-[^[:space:]]+([[:space:]]+[^-][^[:space:]]*)?)*[[:space:]]+${deny}([[:space:];&|)]|$)"; then
  echo "exloom: this agent changes nothing in git. A reviewer reads with git diff, git show and git log; the tester may only put work files back with git restore." >&2; exit 2
fi
exit 0
