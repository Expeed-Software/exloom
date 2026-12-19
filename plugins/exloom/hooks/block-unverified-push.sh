#!/usr/bin/env bash
# exloom — PreToolUse hook (push gate). Does nothing unless exloom is on in the repo.
# Intercepts `git push`, `gh pr create` and the GitHub MCP publish tools, and
# blocks (exit 2) unless exloom_gate finds the three guarantees met or accepted.
#
# Bypass (when enabled): EXLOOM_REVIEW_SKIP=1

set -u
SCRIPT_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$SCRIPT_DIR" == "${BASH_SOURCE[0]}" ]] && SCRIPT_DIR=.
# shellcheck source=/dev/null
. "$SCRIPT_DIR/prefilter.sh"

# ---------- read hook input ----------
HOOK_INPUT=""
if [[ -p /dev/stdin || ! -t 0 ]]; then
  IFS= read -r -d '' HOOK_INPUT || true
fi

# ---------- bypass ----------
# Read the payload FIRST, so the receipt can name the tool that was let through.
# A line saying only "a bypass happened" answers none of the questions a reader
# of it will have.
if [[ "${EXLOOM_REVIEW_SKIP:-0}" == "1" ]]; then
  # shellcheck source=/dev/null
  . "$SCRIPT_DIR/lib.sh"
  echo "exloom: push bypass via EXLOOM_REVIEW_SKIP=1" >&2
  exloom_bypass_receipt "push:$(exloom_json_field "$HOOK_INPUT" tool_name)"
  exit 0
fi

exloom_may_publish "$HOOK_INPUT" || exit 0
# shellcheck source=/dev/null
. "$SCRIPT_DIR/lib.sh"
exloom_enter_job "$HOOK_INPUT"

# ---------- which tool fired? ----------
TOOL="$(exloom_json_field "$HOOK_INPUT" tool_name)"
IS_PUBLISH=0
CMD_MATCH=""
case "$TOOL" in
  # The tool call IS the publish; there is no shell command to parse.
  mcp__github__*|mcp__plugin_github_github__*)
    case "${TOOL#mcp__*__}" in
      push_files|create_or_update_file|delete_file|create_pull_request|merge_pull_request) IS_PUBLISH=1 ;;
      *) exit 0 ;;
    esac ;;
  # An unreadable tool name is judged as a command, never let through.
  Bash|"") ;;
  *) exit 0 ;;
esac

if [[ "$IS_PUBLISH" -eq 0 ]]; then
  # Treat as a Bash command; match git push / gh pr create. The command may
  # contain quotes, so the sed fallback (which truncates at the first quote) is
  # unsafe here — fall back to the RAW hook input instead.
  CMD=""
  if command -v jq >/dev/null 2>&1; then
    CMD="$(printf '%s' "$HOOK_INPUT" | jq -r '.tool_input.command // empty' 2>/dev/null || true)"
  fi
  if [[ -z "$CMD" ]] && command -v python3 >/dev/null 2>&1; then
    CMD="$(printf '%s' "$HOOK_INPUT" | python3 -I -c 'import json,sys
try:
    d=json.load(sys.stdin)
    print((d.get("tool_input") or {}).get("command",""))
except Exception:
    print("")' 2>/dev/null || true)"
  fi
  [[ -z "$CMD" ]] && CMD="$HOOK_INPUT"
  # Collapse newlines/tabs so a multi-line command still matches on one line.
  # (A backslash line-continuation can still evade this — documented limit; the
  # gate is a cooperating-team tool, not an obfuscation-proof boundary.)
  CMD_MATCH="${CMD//$'\n'/ }"; CMD_MATCH="${CMD_MATCH//$'\r'/ }"; CMD_MATCH="${CMD_MATCH//$'\t'/ }"
  # git push (allowing git global options) or gh pr create. Trailing boundary is
  # any non-word char or end-of-string, so `git push;`, `cd x && git push`,
  # `(git push)` all match; `git pushx` does not.
  if printf '%s' "$CMD_MATCH" | grep -Eq '(^|[^[:alnum:]_])git([[:space:]]+(-C|-c)[[:space:]]+[^[:space:]]+|[[:space:]]+-[^[:space:]]+)*[[:space:]]+push([^[:alnum:]_]|$)|(^|[^[:alnum:]_])gh[[:space:]]+pr[[:space:]]+create([^[:alnum:]_]|$)'; then
    IS_PUBLISH=1
  fi
fi

[[ "$IS_PUBLISH" -eq 0 ]] && exit 0

# A push runs where the command goes first, so the hook goes there too. Only two forms are followed:
# a leading `cd <dir> &&` and a `-C <dir>` on the pushing git itself. Any other change of folder is refused.
if [[ -n "${CMD_MATCH:-}" ]]; then
  _orig="$PWD"; _unknown=0; _lead=0; _att=0
  _p1="$CMD_MATCH"; [[ "$CMD_MATCH" =~ [[:space:]]push([^[:alnum:]_]|$) ]] && _p1="${CMD_MATCH%%[[:space:]]push*}"
  _p2="$CMD_MATCH"; [[ "$CMD_MATCH" == *"gh pr create"* ]] && _p2="${CMD_MATCH%%gh pr create*}"
  if [[ "$_p1" == "$CMD_MATCH" ]]; then _pre="$_p2"; elif [[ "$_p2" == "$CMD_MATCH" || ${#_p1} -ge ${#_p2} ]]; then _pre="$_p1"; else _pre="$_p2"; fi
  _tok="(\"[^\"]*\"|'[^']*'|[^[:space:];&|()]+)"
  _re_lead="^[[:space:]]*cd[[:space:]]+${_tok}[[:space:]]*(&&|;)"
  _re_att="(^|[^[:alnum:]_])git[[:space:]]+-C[[:space:]]+${_tok}([[:space:]]+-c[[:space:]]+[^[:space:]]+)*[[:space:]]*\$"
  _go() {   # <token>: enter that folder, or mark the command as one exloom cannot follow
    local d="$1"; d="${d#\"}"; d="${d%\"}"; d="${d#\'}"; d="${d%\'}"
    case "$d" in "~"|"~/"*) d="${HOME}${d#\~}" ;; esac
    if [[ -z "$d" || "$d" == *'$'* || "$d" == *'`'* || "$d" == "-" || "$d" == *'*'* || "$d" == *'?'* ]] || ! cd "$d" 2>/dev/null; then _unknown=1; fi
  }
  [[ "$_pre" == *'--git-dir'* || "$_pre" == *'--work-tree'* || "$_pre" == *'GIT_DIR='* || "$_pre" == *'GIT_WORK_TREE='* || "$_pre" == *'('* || "$_pre" == *'`'* || "$_pre" == *'{'* ]] && _unknown=1
  if [[ "$_pre" =~ $_re_lead ]]; then _lead=1; _go "${BASH_REMATCH[1]}"; fi
  if [[ "$_pre" =~ $_re_att ]]; then _att=1; _go "${BASH_REMATCH[2]}"; fi
  [[ "$(printf '%s\n' "$_pre" | grep -oE '(^|[;&|][[:space:]]*)(cd|pushd|popd)([[:space:]]|$)' | wc -l)" -gt $_lead ]] && _unknown=1
  [[ "$(printf '%s\n' " $_pre " | grep -oE '[[:space:]]-C[[:space:]]' | wc -l)" -gt $_att ]] && _unknown=1
  [[ $_unknown -eq 1 || $((_lead + _att)) -eq 0 ]] || git rev-parse --show-toplevel >/dev/null 2>&1 || _unknown=1
  if [[ $_unknown -eq 1 ]]; then
    cd "$_orig" 2>/dev/null || exit 0
    exloom_gate_active_anywhere || exit 0
    _exloom_block "push" "exloom cannot tell which folder this push runs in.
Name the folder plainly and the branch by name: cd <folder> && git push origin <branch>"
    exit 2
  fi
fi

# ---------- repo + opt-in ----------
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"
[[ -z "$REPO_ROOT" ]] && exit 0
cd "$REPO_ROOT" || exit 0
CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"

DOC_WARN=""
exloom_gate_active "$CURRENT_BRANCH" && ! exloom_is_protected_branch "$CURRENT_BRANCH" && DOC_WARN="$(exloom_doc_warnings ".claude/reviews/${CURRENT_BRANCH}.md" HEAD 2>/dev/null)"

# ---------- which branch(es) does this push ship? ----------
# Only a parsed `git push` yields explicit targets; gh pr create / MCP publish
# tools ship the current branch.
declare -a VBRANCHES=()
TARGETS=""
[[ -n "$CMD_MATCH" ]] && TARGETS="$(exloom_push_target_branches "$CMD_MATCH")"
if [[ -z "$TARGETS" ]]; then
  VBRANCHES=( "$CURRENT_BRANCH" )
else
  while IFS= read -r tb; do
    [[ -z "$tb" || "$tb" == "__DELETE__" ]] && continue
    if [[ "$tb" == "__BLOCK__" ]]; then
      _any=0
      for _b in $(git for-each-ref --format='%(refname:short)' refs/heads 2>/dev/null); do
        exloom_is_protected_branch "$_b" || ! exloom_gate_active "$_b" || { _any=1; break; }
      done
      [[ $_any -eq 1 ]] || exit 0
      _exloom_block "push" "exloom cannot tell which branch this push carries: it pushes every branch, a tag or a detached commit to a branch, or a protected branch under another name.
Push each feature branch by its own name: git push origin <branch>"
      exit 2
    fi
    VBRANCHES+=( "$tb" )
  done <<< "$TARGETS"
  # An all-deletion push ships no code.
  [[ ${#VBRANCHES[@]} -eq 0 ]] && exit 0
fi

# ---------- validate each branch being pushed ----------
LEGACY="$(exloom_legacy_options | tr '\n' ' ')"
for br in "${VBRANCHES[@]}"; do
  # Old option files are not read, so a repository that still has them is refused, never run on defaults.
  if [[ -n "${LEGACY// /}" ]] && ! exloom_is_protected_branch "$br" && { exloom_gate_active "$br" || [[ " $LEGACY" == *" .claude/exloom-gate.enabled "* ]]; }; then
    _exloom_block "push / open a PR for '$br'" "This repository still has option files from exloom 6, which exloom no longer reads: ${LEGACY}
Run /exloom-setup: it moves them into .exloom.yml."
    exit 2
  fi
  exloom_gate_active "$br" || continue
  exloom_is_protected_branch "$br" && continue
  exloom_is_skip_branch "$br" && continue

  if [[ "$br" == "$CURRENT_BRANCH" ]]; then
    UNCOMMITTED="$(git status --porcelain -- ".claude/reviews/${br}.*" 2>/dev/null)"
    if [[ -n "$UNCOMMITTED" ]]; then
      _exloom_block "push / open a PR for '$br'" "There is uncommitted review evidence for '$br':
${UNCOMMITTED}
Run /exloom: its push step commits it in one commit."
      exit 2
    fi
    exloom_gate ".claude/reviews/${br}.md" HEAD "push / open a PR for '$br'"
  else
    # Pushing a branch other than the one checked out — validate ITS committed
    # checklist against ITS tip, from the ref (its working tree isn't present).
    exloom_gate ".claude/reviews/${br}.md" "refs/heads/${br}" "push / open a PR for '$br'"
  fi
  # Any non-zero result is a block, the round cap included. The cap does not get
  # a softer exit code: an approve/cancel prompt cannot express two of its three
  # answers, so it blocks like everything else and hands the session a question
  # to put to the user.
  case "$?" in 0) ;; *) [[ -n "$DOC_WARN" ]] && printf '%s\n' "$DOC_WARN" >&2; exit 2 ;; esac
done

if [[ -n "$DOC_WARN" ]]; then
  printf '{"systemMessage":"%s"}\n' "$(printf '%s' "$DOC_WARN" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk 'NR>1{printf "\\n"} {printf "%s", $0}')"
fi
exit 0
