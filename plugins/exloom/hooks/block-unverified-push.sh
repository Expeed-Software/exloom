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
# Claude Code says which folder the session's shell is in; the hook itself may be started elsewhere.
if [[ -z "${EXLOOM_PUSH_AT:-}" ]]; then
  _cwd="$(exloom_json_field "$HOOK_INPUT" cwd)"; [[ -n "$_cwd" && -d "$_cwd" ]] && cd "$_cwd" 2>/dev/null
fi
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
  if printf '%s' "$CMD_MATCH" | grep -Eq '(^|[^[:alnum:]_])git(\.exe)?([[:space:]]+(-C|-c)[[:space:]]+[^[:space:]]+|[[:space:]]+-[^[:space:]]+)*[[:space:]]+push([^[:alnum:]_]|$)|(^|[^[:alnum:]_])gh(\.exe)?([[:space:]]+(-R|--repo)[[:space:]=]+[^[:space:]]+)*[[:space:]]+pr[[:space:]]+create([^[:alnum:]_]|$)'; then
    IS_PUBLISH=1
  fi
fi

[[ "$IS_PUBLISH" -eq 0 ]] && exit 0

# Where a command line runs cannot be read from its text. A plain `git push` is taken at its word.
# For anything more, every branch checked out in a worktree of this repository is checked as well,
# and a command holding anything that could run the push elsewhere is refused.
WIDE=0; HEADS=""; REFUSE=""
_PUBRE='(^|[^[:alnum:]_])git(\.exe)?([[:space:]]+(-C|-c)[[:space:]]+[^[:space:]]+|[[:space:]]+-[^[:space:]]+)*[[:space:]]+push([^[:alnum:]_]|$)|(^|[^[:alnum:]_])gh(\.exe)?([[:space:]]+(-R|--repo)[[:space:]=]+[^[:space:]]+)*[[:space:]]+pr[[:space:]]+create([^[:alnum:]_]|$)'
_PLAIN='[A-Za-z0-9_./:@+=~^,-]+'
_MOVES='(^|[^[:alnum:]_/.-])(cd|pushd|popd|eval|source|exec|xargs|env|builtin|command|sudo)([^[:alnum:]_/.=-]|$)|(^|[[:space:]])-C([[:space:]]|$)|--git-dir|--work-tree|GIT_DIR|GIT_WORK_TREE|CDPATH=|HOME=|[$`\\]|(^|[^[:alnum:]_/.-])(ba|z|da|k)?sh(\.exe)?[[:space:]]+-[A-Za-z]*c'
if [[ -n "${CMD:-}" ]]; then
  _c="$CMD_MATCH"; [[ "$CMD" == "$HOOK_INPUT" ]] && { _c="${_c//\\n/ ; }"; _c="${_c//\\t/ }"; _c="${_c//\\r/ }"; }   # raw JSON when no parser is there
  HEADS="$(printf '%s\n' "$_c" | grep -oE "(^|[[:space:]])(--head|-H)[[:space:]=]+${_PLAIN}([[:space:]]|\$)" | sed -E "s/^[[:space:]]*(--head|-H)[[:space:]=]+//; s/[[:space:]]*\$//; s/^[^:]*://")"
  _unread=0   # a head flag the hook cannot read cleanly, or a flag touched by a quote
  [[ "$(printf '%s\n' "$_c" | grep -oE -- '--head|-[A-Za-z]*H' | wc -l | tr -d ' ')" == "$(printf '%s\n' "$HEADS" | grep -c .)" ]] || _unread=1
  printf '%s\n' "$_c" | grep -Eq -- "[\"']-|-[\"']|--?[A-Za-z-]*[\"']" && _unread=1
  if [[ "$CMD" != *$'\n'* && "$CMD" != *$'\r'* && "$CMD" =~ ^[[:space:]]*git(\.exe)?[[:space:]]+push([[:space:]]+${_PLAIN})*[[:space:]]*$ ]]; then HEADS=""
  elif [[ "$CMD" != "$HOOK_INPUT" && $_unread -eq 0 && "$CMD" =~ ^[[:space:]]*gh(\.exe)?[[:space:]]+pr[[:space:]]+create([[:space:]]|$) \
          && "$(printf '%s\n' "$_c" | grep -oE "$_PUBRE" | wc -l | tr -d ' ')" == 1 ]]; then :
  else
    WIDE=1
    if printf '%s\n' "$_c" | grep -Eq "$_MOVES"; then
      REFUSE="exloom cannot tell where this push runs.
Run the push on its own, with the branch named plainly: git push origin <branch>"
      # A folder the command names may be another repository with its own gate: ask there as well.
      if [[ -z "${EXLOOM_PUSH_AT:-}" ]]; then
        _here="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; _seen=$'\n'
        while IFS= read -r _d; do
          _d="${_d#\"}"; _d="${_d%\"}"; _d="${_d#\'}"; _d="${_d%\'}"; case "$_d" in "~"|"~/"*) _d="${HOME}${_d#\~}" ;; esac
          [[ -n "$_d" && -d "$_d" ]] || continue
          _oc="$(git -C "$_d" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || continue
          [[ -n "$_oc" && "$_oc" != "$_here" && "$_seen" != *$'\n'"$_oc"$'\n'* ]] || continue
          _seen+="$_oc"$'\n'
          ( cd "$_d" && printf '%s' "$HOOK_INPUT" | EXLOOM_PUSH_AT=1 bash "${BASH_SOURCE[0]}" ) || exit 2
        done < <(printf '%s\n' "$_c" | grep -oE "(cd|pushd|-C|--git-dir=?|--work-tree=?|GIT_DIR=|GIT_WORK_TREE=)[[:space:]]*(\"[^\"]*\"|'[^']*'|[^[:space:];&|()]+)" | sed -E 's/^(cd|pushd|-C|--git-dir=?|--work-tree=?|GIT_DIR=|GIT_WORK_TREE=)[[:space:]]*//')
      fi
    elif [[ $_unread -eq 1 ]] && printf '%s\n' "$_c" | grep -Eq '(^|[^[:alnum:]_])gh(\.exe)?[[:space:]]'; then
      REFUSE="exloom cannot read which branch this pull request is for.
Name it plainly: gh pr create --head <branch> ..."
    fi
  fi
else   # a GitHub tool names the branch it writes to
  HEADS="$(printf '%s\n%s\n' "$(exloom_tool_input "$HOOK_INPUT" head)" "$(exloom_tool_input "$HOOK_INPUT" branch)" | sed 's/^[^:]*://' | grep -xE "$_PLAIN")"
fi

# ---------- repo + opt-in ----------
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"
[[ -z "$REPO_ROOT" ]] && exit 0
cd "$REPO_ROOT" || exit 0
CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
if [[ -n "$REFUSE" ]] && exloom_gate_active_anywhere; then _exloom_block "push" "$REFUSE"; exit 2; fi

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
  [[ ${#VBRANCHES[@]} -eq 0 && $WIDE -eq 0 ]] && exit 0
fi
while IFS= read -r _b; do
  [[ -n "$_b" ]] && git show-ref --verify -q "refs/heads/$_b" 2>/dev/null && [[ " ${VBRANCHES[*]:-} " != *" $_b "* ]] && VBRANCHES+=( "$_b" )
done <<< "$HEADS"
if [[ $WIDE -eq 1 ]]; then
  [[ " ${VBRANCHES[*]:-} " == *" $CURRENT_BRANCH "* ]] || VBRANCHES+=( "$CURRENT_BRANCH" )
  while IFS=$'\t' read -r _w _b; do
    [[ -n "$_b" && " ${VBRANCHES[*]} " != *" $_b "* ]] && VBRANCHES+=( "$_b" )
  done < <(_exloom_worktrees)
fi
_wide_note() {   # <branch that stopped it>
  [[ $WIDE -eq 1 ]] && echo "exloom: this command is more than a plain push, so every branch checked out in a worktree was checked, and '$1' is not ready. To push one branch, run on its own: git push origin <branch>. To open its pull request: gh pr create --head <branch> ..." >&2
  return 0
}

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
  case "$?" in 0) ;; *) _wide_note "$br"; [[ -n "$DOC_WARN" ]] && printf '%s\n' "$DOC_WARN" >&2; exit 2 ;; esac
done

if [[ -n "$DOC_WARN" ]]; then
  printf '{"systemMessage":"%s"}\n' "$(printf '%s' "$DOC_WARN" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk 'NR>1{printf "\\n"} {printf "%s", $0}')"
fi
exit 0
