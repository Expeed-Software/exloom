#!/usr/bin/env bash
# exloom — record-tests.sh: run the pinned test command once and record the result.
# Writes .claude/reviews/<branch>.verdicts/tests.json (command, exit code, commit) and
# tests.out (the last 60 lines). The push gate's "tests pass" guarantee reads only this.
set -u
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "not in a git repository" >&2; exit 2; }
cd "$ROOT" || exit 2
export GIT_NO_REPLACE_OBJECTS=1
. "${BASH_SOURCE[0]%[/\\]*}/../hooks/lib.sh"
TESTCMD="$(exloom_test_command HEAD)"; RUNCMD="$(exloom_gradle_cached "$TESTCMD")"
[[ -n "$TESTCMD" ]] || { echo "record-tests.sh: no committed test_command in .exloom.yml; pin one with /exloom-setup" >&2; exit 2; }
git ls-files -v 2>/dev/null | grep -q '^[a-zS]' && { echo "record-tests.sh: some files are marked assume-unchanged or skip-worktree, so git cannot say the run is of this commit; clear the marks (git update-index --no-assume-unchanged, --no-skip-worktree) first" >&2; exit 2; }
exloom_work_is_dirty && { echo "record-tests.sh: there are uncommitted changes; commit them first, so the run is of the commit it is recorded against" >&2; exit 2; }
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
HEAD_SHA="$(git rev-parse HEAD)"
VDIR=".claude/reviews/${BRANCH}.verdicts"
mkdir -p "$VDIR" || exit 2
OUT="$(mktemp)"; trap 'rm -f "$OUT"' EXIT
LEFT="$(tr -d '\r' 2>/dev/null < "$VDIR/left-out.txt" | while IFS= read -r p; do [[ "$p" =~ ^[A-Za-z0-9_@+./-]+$ && -n "$(git ls-files --others -- "$p" 2>/dev/null | head -1)" ]] && printf '%s:%s ' "$p" "$(exloom_path_print "$p")"; done)"
LAST="$(grep -F '"exit":0,' "$VDIR/tests.json" 2>/dev/null | tail -1 | sed -n 's/.*"secs":\([0-9]*\).*/\1/p')"
LIMIT=$(( ${LAST:-0} * 2 )); (( LIMIT < 3600 )) && LIMIT=3600; (( LIMIT > 14000 )) && LIMIT=14000   # twice the last pass; the hook allows 14400
T0=$SECONDS
if command -v timeout >/dev/null 2>&1; then
  timeout "$LIMIT" bash -c "$RUNCMD" >"$OUT" 2>&1; rc=$?
else
  bash -c "$RUNCMD" >"$OUT" 2>&1; rc=$?
fi
CHANGED=""; [[ "$(git rev-parse HEAD)" == "$HEAD_SHA" ]] && ! exloom_work_is_dirty || CHANGED=1
[[ -n "$CHANGED" ]] && { (( rc == 0 )) && rc=3; printf '\nexloom: the code changed while the tests ran, so this run is recorded as failed for %s\n' "${HEAD_SHA:0:12}" >> "$OUT"; }
[[ $rc -eq 124 ]] && printf '\nexloom: the tests were stopped after %s minutes, twice their last passing run or at least 60\n' "$(( LIMIT / 60 ))" >> "$OUT"
{ printf 'exloom ran: %s\n' "$RUNCMD"; tail -60 "$OUT" | tr -d '\r'; } > "$VDIR/tests.out"
printf '{"check":"tests","head":"%s","cmd":"%s","cmd_hash":"%s","exit":%s,"secs":%s,"output":"tests.out","at":"%s","left":"%s"}\n' \
  "$HEAD_SHA" "$(printf '%s' "$TESTCMD" | tr -cd 'A-Za-z0-9 ._:/@=+,-' | cut -c1-200)" \
  "$(exloom_test_command_id HEAD)" "$rc" "$(( SECONDS - T0 ))" "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)" "$LEFT" >> "$VDIR/tests.json"
exloom_sync_receipts "$BRANCH"
cat "$VDIR/tests.out"
echo "exloom: recorded the test run (exit $rc) at ${HEAD_SHA:0:12} in $VDIR/tests.json" >&2
exit "$rc"
