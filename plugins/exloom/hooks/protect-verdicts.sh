#!/usr/bin/env bash
# exloom — PreToolUse hook. Denies hand-writing a verdict receipt, which is what
# makes a receipt evidence rather than another author-written artifact.
#
# No-op unless exloom gates this branch (exloom_gate_active).
# Exit 0 = allow (including any parse failure), 2 = deny. Bypass: EXLOOM_REVIEW_SKIP=1.
#
# Matches the obvious write forms only; an obfuscated command can still get
# through. Cooperating-team gate, not a security boundary.

set -u

HOOK_INPUT=""
if [[ -p /dev/stdin || ! -t 0 ]]; then
  IFS= read -r -d '' HOOK_INPUT || true
fi

SCRIPT_DIR="${BASH_SOURCE[0]%[/\\]*}"; [[ "$SCRIPT_DIR" == "${BASH_SOURCE[0]}" ]] && SCRIPT_DIR=.
# shellcheck source=/dev/null
. "$SCRIPT_DIR/prefilter.sh"

# The bypass here lifts the one protection that makes a receipt evidence, so it
# is the bypass most worth leaving a trace of.
if [[ "${EXLOOM_REVIEW_SKIP:-0}" == "1" ]]; then
  # shellcheck source=/dev/null
  . "$SCRIPT_DIR/lib.sh"
  echo "exloom: verdict-receipt protection bypassed via EXLOOM_REVIEW_SKIP=1" >&2
  exloom_bypass_receipt "verdict-write:$(exloom_json_field "$HOOK_INPUT" tool_name)"
  exit 0
fi

[[ -n "$HOOK_INPUT" ]] || exit 0
exloom_may_touch_receipts "$HOOK_INPUT" || exit 0
# shellcheck source=/dev/null
. "$SCRIPT_DIR/lib.sh"

TOOL="$(exloom_json_field "$HOOK_INPUT" tool_name)"
if [[ "$TOOL" == "Bash" ]]; then
  ( cd "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null && exloom_sync_receipts "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" )
fi

_tool_input() { exloom_tool_input "$HOOK_INPUT" "$1"; }

# A reviewer recording its OWN verdict is the one write this hook permits, and
# only from inside a reviewer subagent: a PreToolUse payload raised there carries
# agent_type, which the authoring session's calls do not. The session still
# cannot write its own approval, which is the property that makes a receipt
# evidence. A reviewer naming an agent other than itself is denied too.
_is_record_verdict_call() {
  # The WHOLE command must be one invocation of this script with flag/value
  # pairs - matched by shape, not by banning punctuation. A blocklist leaves
  # the allow open to any single command that merely mentions the script, and
  # the allow skips every check below it: `python3 -I -c ...record-verdict.sh...`
  # writing a receipt directly would have been permitted.
  #
  # The path token may carry ${CLAUDE_PLUGIN_ROOT}, which is how the reviewer
  # agents are told to call it, so $ { } are allowed THERE and nowhere else.
  local c="$1"
  [[ "$c" == *$'\n'* ]] && return 1
  printf '%s' "$c" | grep -qE '^[[:space:]]*(bash[[:space:]]+)?"?[A-Za-z0-9_${}./:\\-]*record-verdict[.]sh"?([[:space:]]+--[a-z-]+[[:space:]]+("[A-Za-z0-9._/:\\ -]+"|[A-Za-z0-9._/:\\-]+))*[[:space:]]*$'
}
_only_reads() {   # one plain read, stage or commit, optionally piped to head, tail or wc
  printf '%s' "$1" | grep -qE '^[[:space:]]*(cat|head|tail|wc|ls|grep|git[[:space:]]+(status|add|commit))([[:space:]][^;&|`$<>]*)?(\|[[:space:]]*(head|tail|wc)([[:space:]]+-[A-Za-z0-9]+)*([[:space:]]+[0-9]+)?[[:space:]]*)?$'
}
_runs_record_verdict() {   # the raw command: any mention that is not one plain read
  local c="$1"
  [[ "$c" == *record-verdict* ]] || return 1
  [[ "$c" == *$'\n'* || "$c" == *$'\r'* ]] && return 0
  ! _only_reads "$c"
}
_writes_remote_refs() {   # the command names remote-tracking refs and some part of it writes
  local c seg
  c="$(printf '%s' "$1" | sed -E 's/[0-9]?>[[:space:]]*\/dev\/null//g; s/2>&1//g')"
  printf '%s' "$c" | grep -Eq 'git[[:space:]]+([^;&|]*[[:space:]])?update-ref[[:space:]]+([^;&|]*[[:space:]])?--stdin' && return 0
  printf '%s' "$c" | grep -Eq 'refs[/\\]+remotes|packed-refs' || return 1
  while IFS= read -r seg; do
    printf '%s' "$seg" | grep -Eq '^[[:space:]]*git[[:space:]]+symbolic-ref[[:space:]]+((-q|--short)[[:space:]]+)*[^[:space:]-][^[:space:]]*[[:space:]]*$' && continue
    [[ "$seg" =~ ^[[:space:]]*git[[:space:]]+fetch([[:space:]]+([A-Za-z0-9_-]+))?[[:space:]]*$ ]] \
      && { [[ -z "${BASH_REMATCH[2]}" ]] || git remote 2>/dev/null | grep -qxF "${BASH_REMATCH[2]}"; } && continue
    printf '%s' "$seg" | grep -Eq 'git[[:space:]]+([^;&|]*[[:space:]])?(update-ref|symbolic-ref|push|fetch|pull|remote|pack-refs|config)([[:space:]]|$)|>>?[[:space:]]*[^[:space:]&]|(^|[^[:alnum:]_])(rm|mv|cp|ln|tee|truncate|touch|install|dd|cd|pushd)([^[:alnum:]_]|$)|sed[[:space:]]+[^|;]*-i|^[[:space:]]*[A-Za-z_][A-Za-z0-9_]*=' && return 0
  done < <(printf '%s\n' "$c" | awk '{gsub(/\|\||&&|;|\|/,"\n"); print}')
  return 1
}
if [[ "$TOOL" == "Bash" ]] && _runs_record_verdict "$(_tool_input command)"; then
  _CALLER="$(exloom_json_field "$HOOK_INPUT" agent_type)"
  _CLAIMED="$(printf '%s' "$(_tool_input command)" \
    | grep -oE -- '--agent[[:space:]]+[A-Za-z0-9-]+' | head -1 | awk '{print $2}')"
  if _is_record_verdict_call "$(_tool_input command)"; then
    case "$_CALLER" in
      exloom:l1-reviewer|exloom:adversarial-reviewer|exloom:security-auditor)
        [[ "exloom:${_CLAIMED}" == "$_CALLER" ]] && exit 0 ;;
    esac
  fi
  REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
  cd "$REPO_ROOT" 2>/dev/null || exit 0
  exloom_gate_active || exit 0
  printf '%s
'     'exloom review gate: DENIED — only a reviewer subagent may record a verdict.'     ''     "Caller: ${_CALLER:-the authoring session}"     "Claimed: ${_CLAIMED:-none}"     ''     'record-verdict.sh is the reviewer own last action, and the receipt it writes is'     'the one piece of review evidence the authoring session does not author. Dispatch'     'the reviewer for real instead:'     '  exloom:l1-reviewer'     '  exloom:adversarial-reviewer | exloom:security-auditor' >&2
  exit 2
fi

# Bare `.verdicts/` rather than the full `.claude/reviews/` prefix: an absolute
# Windows path uses backslashes. `exloom-gate.enabled` is included because
# deleting it disables every other hook.
VERDICT_RE='\.verdicts([^A-Za-z0-9_-]|$)|\.git[/\\]+([^[:space:]]*[/\\]+)?exloom([^A-Za-z0-9_.-]|$)|\.claude[/\\]reviews[/\\].*\.state([^A-Za-z0-9]|$)|\.claude[/\\]+exloom-gate'

# A patch names its targets inside the file, not on the command line.
_patch_writes_receipts() {
  local p
  for p in $1; do
    [[ "$p" != -* && -f "$p" ]] || continue
    grep -Eq '^(\+\+\+|---) [ab]/.*\.verdicts/' "$p" 2>/dev/null && return 0
  done
  return 1
}


TARGET=""
case "$TOOL" in
  Write|Edit|NotebookEdit|MultiEdit)
    TARGET="$(_tool_input file_path)"
    [[ -z "$TARGET" ]] && TARGET="$(_tool_input notebook_path)"
    printf '%s' "$TARGET" | grep -Eq "$VERDICT_RE" || exit 0
    ;;
  Bash)
    CMD="$(_tool_input command)"
    [[ -z "$CMD" ]] && CMD="$HOOK_INPUT"
    # `\r` as well as `\n`: exloom_tool_input normalises CRLF, but the
    # raw-payload fallback above does not, and a lone CR leaves the last word of
    # every line as `word\r`, so command-position anchors never fire.
    RAW_CMD="$CMD"
    CMD="${CMD//$'\n'/ }"; CMD="${CMD//$'\r'/ }"; CMD="${CMD//$'\t'/ }"
    # Match TARGETS, not content. Heredoc bodies and `-m` messages are stripped
    # so that a command which merely NAMES the directory is allowed;
    # over-blocking is what teaches people to reach for EXLOOM_REVIEW_SKIP.
    SCAN_CMD="$(exloom_strip_heredocs "$CMD")"
    SCAN_CMD="$(printf '%s' "$SCAN_CMD" | sed -E "s/(-m|--message=?)[[:space:]]*'[^']*'//g")"
    SCAN_CMD="$(printf '%s' "$SCAN_CMD" | sed -E 's/(-m|--message=?)[[:space:]]*"[^"]*"//g')"
    # Destroying the whole reviews tree names neither the verdicts directory nor
    # the state file, so it needs its own arm. The verb must be in COMMAND
    # position and the path must be named: a search whose pattern happens to be
    # `rm` is read-only, and a bare-verb heuristic denies any command line that
    # removes an unrelated file first.
    if printf '%s' "$SCAN_CMD" | grep -Eq 'record-person-input'; then
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq 'record-tests[.]sh' \
         && ! _only_reads "$RAW_CMD" \
         && ! printf '%s' "$RAW_CMD" | grep -Eq '^[[:space:]]*(cd[[:space:]]+"?[A-Za-z0-9_./:\\ ~-]+"?[[:space:]]*&&[[:space:]]*)?(bash[[:space:]]+)?"?[A-Za-z0-9_${}./:\\-]*record-tests[.]sh"?([[:space:]]+2>&1)?([[:space:]]*\|[[:space:]]*(tail|head)([[:space:]]+-n)?[[:space:]]+-?[0-9]+)?[[:space:]]*$'; then
      # The test run is evidence only as the bare command: a prefix can swap the tools it runs.
      TARGET="$CMD"
    elif _writes_remote_refs "$SCAN_CMD"; then
      # A remote branch made by hand would move where exloom thinks this branch started.
      # Only Claude Code runs this hook, with the person's own answer; run by hand it would forge one.
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq '[.]claude/reviews' \
       && printf '%s' "$SCAN_CMD" | grep -Eq '(^|[;&|(][[:space:]]*)(rm|mv|cp|ln|rsync|tar|install|git[[:space:]]+(clean|checkout|restore|rm))([[:space:]]|$)'; then
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq '(^|[;&|(][[:space:]]*)git[[:space:]]+(apply|am)([[:space:]]|$)' \
         && _patch_writes_receipts "$SCAN_CMD"; then
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq '(^|[;&|(][[:space:]]*)(cd|pushd)[[:space:]]+[^;&|]*(\.verdicts|\.claude|\.git)' \
         && printf '%s' "$SCAN_CMD" | grep -Eq '(^|[[:space:]]|&|[0-9])>>?[[:space:]]*[^[:space:]&/]|(^|[^[:alnum:]_])(rm|mv|cp|ln|rsync|tar|tee|truncate|touch|install|dd|chmod)([^[:alnum:]_]|$)|sed[[:space:]]+[^|;]*-i'; then
      # After a cd into the receipts folder a relative write names no guarded path.
      TARGET="$CMD"
    elif ! printf '%s' "$SCAN_CMD" | grep -Eq "$VERDICT_RE"; then
      exit 0
    else
      # Reading, staging and committing receipts must keep working — only deny
      # the forms that create or change one.
      #
      # REDIRECT TARGETS, not "is there a `>` anywhere". Matching a bare `>`
      # denies two read-only forms:
      #
      #   ls -1 .claude/reviews/x.verdicts/ 2>/dev/null    a stderr redirect
      #   ls .claude/reviews/<branch>.verdicts/            `<branch>` contains a >
      #
      # The second is the form /review-complete literally instructs, so the
      # command would be telling people to run something the gate refuses.
      #
      # A redirect operator follows whitespace, a `&`, a digit (as in `2>`), or
      # the start of the command. Inside `<branch>` the `>` follows a letter, so
      # it is not one. `2>/dev/null` IS a redirect, and its target is /dev/null,
      # which is not a receipt.
      REDIR="$(printf '%s' "$SCAN_CMD"         | grep -oE '(^|[[:space:]]|&|[0-9])>>?[[:space:]]*[^[:space:];|&()]+'         | sed -E 's/^.*>>?[[:space:]]*//')"
      if ! printf '%s' "$REDIR" | grep -Eq "$VERDICT_RE"          && ! printf '%s' "$SCAN_CMD" | grep -Eq '(^|[^[:alnum:]_])(rm|mv|cp|ln|rsync|tar|tee|truncate|touch|install|dd|chmod)([^[:alnum:]_]|$)|sed[[:space:]]+[^|;]*-i|python[0-9.]*[[:space:]]+-c|perl[[:space:]]+-[a-z]*e|node[[:space:]]+(-e|--eval|-p|--print)'; then
        exit 0
      fi
      TARGET="$CMD"
    fi
    ;;
  *) exit 0 ;;
esac

REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
[[ -n "$REPO_ROOT" ]] || exit 0
cd "$REPO_ROOT" || exit 0
exloom_gate_active || exit 0

printf '%s\n' \
  'exloom review gate: DENIED — cannot write a reviewer verdict receipt by hand.' \
  '' \
  "Target: ${TARGET}" \
  '' \
  'Receipts under .claude/reviews/<branch>.verdicts/ are written by the exloom' \
  'PostToolUse hook when a reviewer subagent actually completes. They are the only' \
  'review evidence the authoring session does not author, which is the entire reason' \
  'the gate trusts them.' \
  '' \
  'To produce one, dispatch the reviewer for real:' \
  '  exloom:l1-reviewer' \
  '  exloom:adversarial-reviewer | exloom:security-auditor' \
  '' \
  'The push step of /exloom commits it with the checklist (git add/commit are not blocked).' \
  '' \
  'Do not change any setting to get past this gate, and never set the bypass yourself.' \
  'Only the user can choose the emergency bypass: tell them they can set' \
  'EXLOOM_REVIEW_SKIP=1 under "env" in their own Claude Code settings.json. It records' \
  'itself in .claude/reviews/<branch>.bypass.json — commit that with the change.' >&2
exit 2
