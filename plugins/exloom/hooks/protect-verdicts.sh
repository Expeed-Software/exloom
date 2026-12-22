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

exloom_enter_job "$HOOK_INPUT"
TOOL="$(exloom_json_field "$HOOK_INPUT" tool_name)"
if [[ "$TOOL" == "Bash" ]]; then
  ( cd "$(git rev-parse --show-toplevel 2>/dev/null)" 2>/dev/null && exloom_sync_receipts "$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" )
fi

_tool_input() { exloom_tool_input "$HOOK_INPUT" "$1"; }

_only_reads() {   # one plain read, stage or commit, optionally piped to head, tail or wc
  printf '%s' "$1" | grep -qE '^[[:space:]]*((cat|head|tail|wc|ls|grep|git[[:space:]]+(status|add|commit))([[:space:]][^;&|`$<>]*)?|sed[[:space:]]+-n[[:space:]]+[0-9]+(,[0-9]+)?p([[:space:]]+[A-Za-z0-9_./][A-Za-z0-9_./-]*)+)(\|[[:space:]]*(head|tail|wc)([[:space:]]+-[A-Za-z0-9]+)*([[:space:]]+[0-9]+)?[[:space:]]*)?$'
}
_runs_record_verdict() {   # the raw command: any mention that is not one plain read
  local c="$1"
  [[ "$c" == *record-verdict* ]] || return 1
  [[ "$c" == *$'\n'* || "$c" == *$'\r'* ]] && return 0
  ! _only_reads "$c"
}
_writes_remote_refs() {   # the command names remote-tracking refs and some part of it is not a plain read
  local c n seg
  c="$(printf '%s' "$1" | sed -E 's/[0-9]?>[[:space:]]*\/dev\/null//g; s/2>&1//g')"
  n="$(printf '%s\n' "$c"; for r in '' '*'; do printf '%s' "$c" | tr -d "'\"\\\\" | sed -E "s/\\\$\\{[^}]*\\}|\\\$[A-Za-z_][A-Za-z0-9_]*|\`[^\`]*\`|\\\$\\([^)]*\\)/$r/g"; echo; done)"   # also as the shell may see it
  printf '%s' "$n" | grep -Eq 'git[[:space:]]+([^;&|]*[[:space:]])?update-ref[[:space:]]+([^;&|]*[[:space:]])?--stdin' && return 0
  printf '%s' "$n" | grep -Eq 'update-ref|symbolic-ref|(fetch|pull|push)[^;&|]*:' && printf '%s' "$c" | grep -q '[$`{*?[]' && return 0
  printf '%s' "$n" | grep -Eq '(fetch|pull|push)[^;&|]*:[[:space:]]*\+?(refs[/\\]+)?remotes[/\\]' && return 0
  printf '%s' "$n" | grep -Eq 'refs[/\\]+(remotes|[^[:space:]/]*[]?*[])|packed-refs' || return 1; [[ "${2:-}" == *[$'\n\r']* ]] && return 0
  while IFS= read -r seg; do
    [[ "$seg" =~ ^[[:space:]]*git[[:space:]]+fetch([[:space:]]+([A-Za-z0-9_-]+))?[[:space:]]*$ ]] \
      && { [[ -z "${BASH_REMATCH[2]}" ]] || git remote 2>/dev/null | grep -qxF "${BASH_REMATCH[2]}"; } && continue
    printf '%s' "$seg" | grep -Eq '^[[:space:]]*$|^[[:space:]]*(git[[:space:]]+(-C[[:space:]]+[^[:space:]$`]+[[:space:]]+)?(for-each-ref|rev-parse|log|diff|show-ref|merge-base|rev-list|show|status|cat-file|symbolic-ref[[:space:]]+((-q|--short)[[:space:]]+)*[^[:space:]-][^[:space:]]*[[:space:]]*$|remote([[:space:]]+(-v|--verbose))?[[:space:]]*$)|cat|head|tail|grep|wc|cut|echo|printf)([[:space:]][^$`<>&]*)?$' \
      && ! printf '%s' "$seg" | tr -d "'\"\\\\" | grep -Eq -- '--output|[$`<>&]|\{[^}]*(,|\.\.)' && continue
    return 0
  done < <(printf '%s\n' "$c" | awk '{gsub(/\|\||&&|;|\|/,"\n"); print}')
  return 1
}
if [[ "$TOOL" == "Bash" ]] && _runs_record_verdict "$(_tool_input command)"; then
  _CALLER="$(exloom_json_field "$HOOK_INPUT" agent_type)"
  REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
  cd "$REPO_ROOT" 2>/dev/null || exit 0
  exloom_gate_active_anywhere || exit 0
  printf '%s\n' 'exloom review gate: DENIED — no session or agent records a verdict by hand.' '' \
    "Caller: ${_CALLER:-the authoring session}" '' \
    'A reviewer returns its verdict to the exloom:run script, and a hook records it.' \
    'Run /exloom, which starts that run.' >&2
  exit 2
fi

# Bare `.verdicts/` rather than the full `.claude/reviews/` prefix: an absolute
# Windows path uses backslashes.
# A run's transcript folder is what marks an agent as part of that run, so it is guarded as a record is.
VERDICT_RE='\.verdicts([^A-Za-z0-9_-]|$)|\.git[/\\]+([^[:space:]]*[/\\]+)?exloom([^A-Za-z0-9_.-]|$)|\.claude[/\\]reviews[/\\].*\.state([^A-Za-z0-9]|$)|subagents[/\\]+workflows([^A-Za-z0-9_-]|$)|(^|[^A-Za-z0-9_])wf_[A-Za-z0-9]+-[A-Za-z0-9-]+|agent-[A-Za-z0-9_-]+\.jsonl'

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
    if printf '%s' "$SCAN_CMD" | grep -Eq 'record-person-input|person[.]py' && ! _only_reads "$RAW_CMD"; then
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq 'record-tests[.]sh' \
         && ! _only_reads "$RAW_CMD" \
         && ! printf '%s' "$RAW_CMD" | grep -Eq '^[[:space:]]*(cd[[:space:]]+"?[A-Za-z0-9_./:\\ ~-]+"?[[:space:]]*&&[[:space:]]*)?(bash[[:space:]]+)?"?[A-Za-z0-9_${}./:\\-]*record-tests[.]sh"?([[:space:]]+2>&1)?([[:space:]]*\|[[:space:]]*(tail|head)([[:space:]]+-n)?[[:space:]]+-?[0-9]+)?[[:space:]]*$'; then
      # The test run is evidence only as the bare command: a prefix can swap the tools it runs.
      TARGET="$CMD"
    elif _writes_remote_refs "$SCAN_CMD" "$RAW_CMD"; then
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
         && printf '%s' "$SCAN_CMD" | grep -Eq '>[>|]?[[:space:]]*[^[:space:]&/>]|>&[[:space:]]*[^[:space:]0-9-]|(^|[^[:alnum:]_])(rm|mv|cp|ln|rsync|tar|tee|truncate|touch|install|dd|chmod)([^[:alnum:]_]|$)|sed[[:space:]]+[^|;]*-i|sort[[:space:]]+[^|;]*-o'; then
      # After a cd into the receipts folder a relative write names no guarded path.
      TARGET="$CMD"
    elif ! printf '%s' "$SCAN_CMD" | grep -Eq "$VERDICT_RE"; then
      exit 0
    else
      # Reading, staging and committing receipts keeps working: only a redirect whose target is a
      # guarded path, or a command that changes files, is a write. Any `>` starts a redirect.
      REDIR="$(printf '%s' "$SCAN_CMD" | grep -oE '>[>|&]?[[:space:]]*[^[:space:];|&()<>]+' | sed -E 's/^>[>|&]?[[:space:]]*//')"
      if ! printf '%s' "$REDIR" | grep -Eq "$VERDICT_RE"          && ! printf '%s' "$SCAN_CMD" | grep -Eq '(^|[^[:alnum:]_])(rm|mv|cp|ln|rsync|tar|tee|truncate|touch|install|dd|chmod)([^[:alnum:]_]|$)|sort[[:space:]]+[^|;]*-o|sed[[:space:]]+[^|;]*-i|python[0-9.]*[[:space:]]+-c|perl[[:space:]]+-[a-z]*e|node[[:space:]]+(-e|--eval|-p|--print)'; then
        exit 0
      fi
      TARGET="$CMD"
    fi
    ;;
  *) exit 0 ;;
esac

# A run's registry is guarded for the repository it belongs to, wherever the session sits.
_guards_a_gated_registry() {
  local p
  while IFS= read -r p; do
    [[ -n "$p" ]] && ( cd "$p" 2>/dev/null && git rev-parse --git-dir >/dev/null 2>&1 && exloom_gate_active_anywhere ) && return 0
  done < <(printf '%s\n' "$TARGET" | grep -oE "[^[:space:]'\"=<>|;&()]*\.git[/\\]+([^[:space:]'\"]*[/\\]+)?exloom" | sed -E 's#[/\\]*\.git[/\\].*$##'
           printf '%s\n' "$TARGET" | grep -oE "(^|[[:space:];&|(])(cd|pushd|-C)[[:space:]]+[^[:space:];&|()]+" | sed -E "s#^.*(cd|pushd|-C)[[:space:]]+##; s#^['\"]##; s#['\"]\$##")
  return 1
}
REPO_ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || REPO_ROOT=""
if [[ -n "$REPO_ROOT" ]] && cd "$REPO_ROOT" 2>/dev/null && exloom_gate_active_anywhere; then :
elif printf '%s' "$TARGET" | grep -Eq '\.git[/\\]+([^[:space:]]*[/\\]+)?exloom([^A-Za-z0-9_.-]|$)' && _guards_a_gated_registry; then :
else exit 0; fi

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
