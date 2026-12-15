#!/usr/bin/env bash
# exloom — PreToolUse hook. Denies hand-writing a verdict receipt, which is what
# makes a receipt evidence rather than another author-written artifact.
#
# OPT-IN: no-op unless `.claude/exloom-gate.enabled` exists.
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
  # the allow skips every check below it: `python3 -c ...record-verdict.sh...`
  # writing a receipt directly would have been permitted.
  #
  # The path token may carry ${CLAUDE_PLUGIN_ROOT}, which is how the reviewer
  # agents are told to call it, so $ { } are allowed THERE and nowhere else.
  local c="$1"
  [[ "$c" == *$'\n'* ]] && return 1
  printf '%s' "$c" | grep -qE '^[[:space:]]*(bash[[:space:]]+)?"?[A-Za-z0-9_${}./:-]*record-verdict[.]sh"?([[:space:]]+--[a-z-]+[[:space:]]+"?[A-Za-z0-9._/-]+"?)*[[:space:]]*$'
}
if [[ "$TOOL" == "Bash" ]] && _is_record_verdict_call "$(_tool_input command)"; then
  _CALLER="$(exloom_json_field "$HOOK_INPUT" agent_type)"
  _CLAIMED="$(printf '%s' "$(_tool_input command)" \
    | grep -oE -- '--agent[[:space:]]+[A-Za-z0-9-]+' | head -1 | awk '{print $2}')"
  case "$_CALLER" in
    exloom:l1-reviewer|exloom:adversarial-reviewer|exloom:security-auditor)
      [[ "exloom:${_CLAIMED}" == "$_CALLER" ]] && exit 0 ;;
  esac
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
VERDICT_RE='\.verdicts[/\\]|\.claude[/\\]reviews[/\\].*\.state([^A-Za-z0-9]|$)|\.claude[/\\]exloom-gate\.enabled'

# A patch names its targets inside the file, not on the command line.
_patch_writes_receipts() {
  local p
  for p in $1; do
    [[ "$p" != -* && -f "$p" ]] || continue
    grep -Eq '^(\+\+\+|---) [ab]/.*\.verdicts/' "$p" 2>/dev/null && return 0
  done
  return 1
}

# Could this command line discard uncommitted changes under .claude/reviews?
_exloom_may_discard() {   # _exloom_may_discard <command> <directory it runs in>
  local prefix
  prefix="$(git -C "$2" rev-parse --show-prefix 2>/dev/null)" || return 0
  command -v python3 >/dev/null 2>&1 || return 0
  python3 - "$1" "$prefix" <<'PY'
import os, re, shlex, sys

# Fails closed: anything not read plainly as a known-safe git command "may discard".
src, prefix = sys.argv[1], sys.argv[2]
if re.search(r"\\\r?\n", src):
    sys.exit(0)

# A heredoc body is data only when every command on its line just reads data.
INERT = {"cat", "tee", "printf", "echo", "head", "tail", "wc", "sort", "grep", "jq"}

def inert(line):
    for part in re.split(r"[|;&()]+", re.sub(r"(?<!<)<<(?!<)-?\s*(['\"]?)[A-Za-z_][A-Za-z0-9_]*\1", " ", line)):
        words = [w for w in part.split() if not re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=\S*", w)]
        # git apply, am and fast-import write from stdin; only commit just reads a message.
        if words[:2] == ["git", "commit"]:
            continue
        if words and words[0] not in INERT:
            return False
    return True

def strip_heredocs(text):
    out, pending = [], []
    for line in text.split("\n"):
        if pending:
            tag, keep = pending[0]
            if line.lstrip("\t").rstrip("\r") == tag:
                pending.pop(0)
            elif keep:
                out.append(line)
            continue
        for m in re.finditer(r"(?<!<)<<(?!<)-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1", line):
            pending.append((m.group(2), not inert(line)))
        out.append(line)
    return "\n".join(out)

src = strip_heredocs(src)

SAFE = {"status", "log", "diff", "show", "add", "commit", "branch", "fetch", "push",
        "rev-parse", "rev-list", "ls-files", "ls-tree", "grep", "blame", "merge-base",
        "cat-file", "remote", "tag", "describe", "shortlog", "version", "help",
        "reflog", "check-ignore", "show-ref", "symbolic-ref", "for-each-ref", "config",
        "var", "count-objects", "name-rev"}
OPTS = {
    "reset": {"--soft", "--mixed", "-q", "--quiet", "-N", "--keep"},
    "switch": {"-c", "-C", "--create", "--force-create", "-d", "--detach", "-q", "--quiet",
               "-t", "--track", "--no-track", "--guess", "--no-guess", "--orphan"},
    "checkout": {"-b", "-B", "--orphan", "-q", "--quiet", "--detach", "-t", "--track", "--no-track"},
    "restore": {"-S", "--staged", "-W", "--worktree", "-s", "--source", "-q", "--quiet"},
}
TAKES = {"-b", "-B", "--orphan", "-s", "--source", "-c", "-C", "--create", "--force-create"}

def segments(text):
    lex = shlex.shlex(text, posix=True, punctuation_chars=";&|()\n")
    lex.whitespace = " \t\r"
    lex.whitespace_split = True
    lex.commenters = ""
    segs, cur = [], []
    for w in lex:
        if w and set(w) <= set(";&|()\n"):
            segs.append(cur); cur = []
        else:
            cur.append(w)
    segs.append(cur)
    return segs

def opaque(v, rev=False):
    bad = "*?[$`" if rev else "*?[$`~"
    return v is None or any(c in v for c in bad) or v.startswith(("~", "/", "\\")) or v[1:2] == ":"

def risky(p, base):
    if opaque(base) or opaque(p) or p.startswith(":"):
        return True
    n = os.path.normpath(os.path.join(prefix, base, p)).replace("\\", "/")
    return n in (".", "") or n.startswith("..") or n == ".claude" or n.startswith(".claude/")

def discards(args, moved):
    base, i = (None if moved else "."), 0
    while i < len(args) and args[i].startswith("-"):
        a = args[i]
        if a == "-C":
            base = os.path.join(base, args[i + 1]) if base is not None and i + 1 < len(args) else None
            i += 2
        elif a in ("--no-pager", "-p", "--paginate", "--no-replace-objects", "--literal-pathspecs"):
            i += 1
        else:
            return True
    if i >= len(args):
        return False
    sub, rest = args[i], args[i + 1:]
    if sub in SAFE or (sub == "stash" and rest[:1] in (["list"], ["show"])):
        return False
    if sub not in OPTS:
        return True
    pos, skip, after = [], False, False
    for a in rest:
        if skip:
            skip = False; continue
        if after:
            pos.append(a); continue
        if a == "--":
            after = True; continue
        if a.startswith("-"):
            if a.split("=", 1)[0] not in OPTS[sub]:
                return True
            skip = a in TAKES
            continue
        pos.append(a)
    if sub in ("reset", "switch"):
        return False
    opts = {a for a in rest if a.startswith("-")}
    if sub == "restore" and opts & {"-S", "--staged"} and not opts & {"-W", "--worktree"}:
        return False
    if sub == "checkout" and pos and not after:
        head, pos = pos[0], pos[1:]
        if opaque(head, rev=True) or risky(re.sub(r"[~^].*", "", head) or "x", base):
            return True
    return any(risky(p, base) for p in pos)

def scan(text, moved=False, depth=0):
    for s in segments(text):
        k = 0
        while k < len(s) and re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*=.*", s[k]):
            k += 1
        if k < len(s) and s[k] in ("cd", "pushd", "popd", "chdir", "builtin", "command", "env", "sudo", "exec", "nice", "time", "xargs", "eval", "source", "."):
            moved = True
        for j in range(k, len(s)):
            w = s[j]
            if "git" in w and (re.search(r"\s", w) or "$" in w or "`" in w):
                if depth >= 3 or "$" in w or "`" in w or scan(w, moved, depth + 1):
                    return True
            if re.fullmatch(r"(.*[/\\])?git(\.exe)?", w):
                if discards(s[j + 1:], moved or j > k):
                    return True
                break
        if k < len(s) and ("$" in s[k] or "`" in s[k]):
            return True
    return False

try:
    sys.exit(0 if scan(src) else 1)
except Exception:
    sys.exit(0)
PY
  [[ $? -ne 1 ]]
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
    # Review evidence stays uncommitted until the push step, and these discard
    # tracked changes without naming the path. Exit 1 from diff means changed.
    if printf '%s' "$RAW_CMD" | grep -q 'git'; then
      _cwd="$(exloom_json_field "$HOOK_INPUT" cwd)"
      git -C "${_cwd:-.}" diff --quiet HEAD -- ':/.claude/reviews' 2>/dev/null
      [[ $? -eq 1 ]] && _exloom_may_discard "$RAW_CMD" "${_cwd:-.}" && DISCARD=1
    fi
    if [[ -n "${DISCARD:-}" ]]; then
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq '[.]claude/reviews' \
       && printf '%s' "$SCAN_CMD" | grep -Eq '(^|[;&|(][[:space:]]*)(rm|mv|git[[:space:]]+(clean|checkout|restore|rm))([[:space:]]|$)'; then
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq '(^|[;&|(][[:space:]]*)git[[:space:]]+clean([[:space:]]|$)' \
         && printf '%s' "$SCAN_CMD" | grep -Eq '(^|[[:space:]])-[a-zA-Z]*[dx]'; then
      # `git clean -fdx` removes untracked files repo-wide, which includes an
      # uncommitted checklist, state file and receipts, without naming them.
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq '(^|[;&|(][[:space:]]*)git[[:space:]]+(apply|am)([[:space:]]|$)' \
         && _patch_writes_receipts "$SCAN_CMD"; then
      TARGET="$CMD"
    elif printf '%s' "$SCAN_CMD" | grep -Eq '(^|[;&|(][[:space:]]*)(cd|pushd)[[:space:]]+[^;&|]*(\.verdicts|\.claude[/\\]reviews)' \
         && printf '%s' "$SCAN_CMD" | grep -Eq '(^|[[:space:]]|&|[0-9])>>?[[:space:]]*[^[:space:]&/]|(^|[^[:alnum:]_])(rm|mv|cp|tee|truncate|touch|install|dd|chmod)([^[:alnum:]_]|$)|sed[[:space:]]+[^|;]*-i'; then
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
      if ! printf '%s' "$REDIR" | grep -Eq "$VERDICT_RE"          && ! printf '%s' "$SCAN_CMD" | grep -Eq '(^|[^[:alnum:]_])(rm|mv|cp|tee|truncate|touch|install|dd|chmod)([^[:alnum:]_]|$)|sed[[:space:]]+[^|;]*-i|python[0-9.]*[[:space:]]+-c|perl[[:space:]]+-[a-z]*e|node[[:space:]]+(-e|--eval|-p|--print)'; then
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

if [[ -n "${DISCARD:-}" ]]; then
  printf '%s\n' \
    'exloom review gate: DENIED — this would discard uncommitted review evidence.' \
    '' \
    "Target: ${TARGET}" \
    '' \
    'Receipts and the checklist under .claude/reviews stay uncommitted until the push' \
    'step of /exloom commits them in one commit. Run /exloom to reach that step, or' \
    'commit .claude/reviews first.' >&2
  exit 2
fi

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
