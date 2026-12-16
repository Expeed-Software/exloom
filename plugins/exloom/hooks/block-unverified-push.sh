#!/usr/bin/env bash
# exloom — PreToolUse hook (review gate).
#
# OPT-IN: does nothing unless the repo created `.claude/exloom-gate.enabled`.
# When enabled, intercepts `git push`, `gh pr create`, and the GitHub MCP
# publish/PR tools; blocks (exit 2) if the review checklist for the branch being
# pushed is missing, incomplete, or not bound to the code. The validation itself
# lives in lib.sh, so every caller answers "is this branch reviewed?" the same
# way.
#
# Exit codes:
#   0  — allow (gate off, not a publish action, checklist complete, protected/skip
#              branch, or no repo or payload to read)
#   2  — block with stderr message; also when .exloom.yml cannot be read or no
#              base branch can be found, since both would weaken the tier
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

# ---------- repo + opt-in ----------
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)"
[[ -z "$REPO_ROOT" ]] && exit 0
cd "$REPO_ROOT" || exit 0
CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)"
exloom_gate_active "$CURRENT_BRANCH" || exit 0

DOC_WARN=""
exloom_is_protected_branch "$CURRENT_BRANCH"   || DOC_WARN="$(exloom_doc_warnings ".claude/reviews/${CURRENT_BRANCH}.md" HEAD 2>/dev/null)"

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
    [[ "$tb" == "HEAD" ]] && tb="$CURRENT_BRANCH"
    VBRANCHES+=( "$tb" )
  done <<< "$TARGETS"
  # An all-deletion push ships no code.
  [[ ${#VBRANCHES[@]} -eq 0 ]] && exit 0
fi

# ---------- validate each branch being pushed ----------
for br in "${VBRANCHES[@]}"; do
  exloom_is_protected_branch "$br" && continue
  exloom_is_skip_branch "$br" && continue

  # A committed floor turns the gate off below it. Capped at 2, ignored under
  # Certified and strict, and never silent: the receipt names the tier, the
  # floor, and who set it where, so a reader of the branch sees the skip.
  MINT="$(exloom_min_tier)"
  if [[ "$MINT" -gt 0 ]] 2>/dev/null; then
    BTIP="$([[ "$br" == "$CURRENT_BRANCH" ]] && echo HEAD || echo "refs/heads/${br}")"
    BTIER="$(exloom_derive_tier "$BTIP" 2>/dev/null)"
    if [[ "$BTIER" =~ ^[0-9]$ ]] && [[ "$BTIER" -lt "$MINT" ]] \
       && ! exloom_test_command_unconfirmed ".claude/reviews/${br}.md" "$BTIP" 0; then
      PROV="$(exloom_min_tier_provenance)"
      SKDIR=".claude/reviews"; mkdir -p "$(dirname "${SKDIR}/${br}.skip.json")" 2>/dev/null
      printf '{"check":"min-tier-skip","branch":"%s","tier":%s,"min_tier":%s,"set_in":"%s","set_by":"%s","head":"%s","at":"%s"}\n' \
        "$br" "$BTIER" "$MINT" \
        "$(printf '%s' "${PROV%%	*}" | tr -cd 'a-f0-9')" \
        "$(printf '%s' "${PROV#*	}" | tr -cd 'A-Za-z0-9 ._@-' | cut -c1-80)" \
        "$(git rev-parse HEAD 2>/dev/null)" \
        "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)" \
        >> "${SKDIR}/${br}.skip.json" 2>/dev/null
      echo "exloom: '$br' derives Tier ${BTIER}, below the committed floor of ${MINT} — no review and no proof required. Recorded in ${SKDIR}/${br}.skip.json; commit it so the skip is visible in the PR." >&2
      continue
    fi
  fi
  if [[ "$br" == "$CURRENT_BRANCH" ]]; then
    UNCOMMITTED="$(git status --porcelain -- ".claude/reviews/${br}.*" 2>/dev/null)"
    if [[ -n "$UNCOMMITTED" ]]; then
      _exloom_block "push / open a PR for '$br'" "There is uncommitted review evidence for '$br':
${UNCOMMITTED}
Run /exloom: its push step commits it in one commit."
      exit 2
    fi
    exloom_validate_checklist ".claude/reviews/${br}.md" "HEAD" 1 "push / open a PR for '$br'"
  else
    # Pushing a branch other than the one checked out — validate ITS committed
    # checklist against ITS tip, from the ref (its working tree isn't present).
    exloom_validate_checklist ".claude/reviews/${br}.md" "refs/heads/${br}" 0 "push / open a PR for '$br'"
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
