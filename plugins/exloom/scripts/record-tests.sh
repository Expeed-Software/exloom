#!/usr/bin/env bash
# exloom — record-tests.sh: runs the pinned test command and records the result in <branch>.verdicts/tests.json
# and the last 60 lines in tests.out. The push gate's "tests pass" guarantee reads only this.
set -u
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "not in a git repository" >&2; exit 2; }
cd "$ROOT" || exit 2
export GIT_NO_REPLACE_OBJECTS=1
. "${BASH_SOURCE[0]%[/\\]*}/../hooks/lib.sh"
HEAD_SHA="$(git rev-parse HEAD)"; BRANCH="$(git rev-parse --abbrev-ref HEAD)"   # every field below is of this commit
TESTCMD="$(exloom_test_command "$HEAD_SHA")"; RUNCMD="$(exloom_gradle_cached "$TESTCMD")"; CMDID="$(exloom_test_command_id "$HEAD_SHA")"
[[ -n "$TESTCMD" ]] || { echo "record-tests.sh: no committed test_command in .exloom.yml; pin one with /exloom-setup" >&2; exit 2; }
exloom_work_is_dirty && { echo "record-tests.sh: there are uncommitted changes; commit them first, so the run is of the commit it is recorded against" >&2; exit 2; }
VDIR=".claude/reviews/${BRANCH}.verdicts"
mkdir -p "$VDIR" || exit 2
OUT="$(mktemp)"; OUT2="$(mktemp)"; WTS=(); trap 'rm -f "$OUT" "$OUT2"; for w in "${WTS[@]}"; do git worktree remove --force "$w"; ( rm -rf "$w" & ); done >/dev/null 2>&1' EXIT
LEFT="$(tr -d '\r' 2>/dev/null < "$VDIR/left-out.txt" | while IFS= read -r p; do [[ "$p" =~ ^[A-Za-z0-9_@+./-]+$ && -n "$(git ls-files --others -- "$p" 2>/dev/null | head -1)" ]] && printf '%s:%s ' "$p" "$(exloom_path_print "$p")"; done)"
LAST="$(grep -F '"exit":0,' "$VDIR/tests.json" 2>/dev/null | tail -1 | sed -n 's/.*"secs":\([0-9]*\).*/\1/p')"
LIMIT=$(( ${LAST:-0} * 2 )); (( LIMIT < 3600 )) && LIMIT=3600; (( LIMIT > 14000 )) && LIMIT=14000   # twice the last pass; the hook allows 14400
TO="$(command -v timeout)"; _suite() {   # every run gets a fresh, full checkout of its commit, so nothing carries over from another
  local w; NOCO=1; w="$(mktemp -d)" && WTS+=("$w") && git -c core.sparseCheckout=false worktree add -q --detach "$w" "$2" >/dev/null 2>&1 || return 1
  NOCO=""; ( cd "$w" && ${TO:+timeout $LIMIT} bash -c "$RUNCMD" ) >"$1" 2>&1; }
T0=$SECONDS; _suite "$OUT" "$HEAD_SHA"; rc=$?; HOW=""; RE=""
[[ -n "$NOCO" ]] && { echo "record-tests.sh: could not check out ${HEAD_SHA:0:12} to run the tests" >&2; exit 2; }
if (( rc != 0 && rc != 124 )); then   # a failure the change did not cause never reaches the builder
  if _suite "$OUT2" "$HEAD_SHA"; then rc=0; RE=',"retried":true'; HOW="exloom: passed on a second run; the first failed"
  elif BASE="$(exloom_fork_point "$HEAD_SHA" 2>/dev/null)" && ! _suite "$OUT2" "$BASE" && [[ -z "$NOCO" ]]; then HOW="exloom: the tests fail at the base ${BASE:0:12} too, so this change did not cause it"; fi
fi
[[ $rc -eq 124 ]] && printf '\nexloom: the tests were stopped after %s minutes, twice their last passing run or at least 60\n' "$(( LIMIT / 60 ))" >> "$OUT"
{ printf 'exloom ran: %s\n' "$RUNCMD"; tail -60 "$OUT" | tr -d '\r'; [[ -n "$HOW" ]] && echo "$HOW"; } > "$VDIR/tests.out"
printf '{"check":"tests","head":"%s","cmd":"%s","cmd_hash":"%s","exit":%s,"secs":%s,"output":"tests.out","at":"%s","left":"%s"%s}\n' \
  "$HEAD_SHA" "$(printf '%s' "$TESTCMD" | tr -cd 'A-Za-z0-9 ._:/@=+,-' | cut -c1-200)" \
  "$CMDID" "$rc" "$(( SECONDS - T0 ))" "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)" "$LEFT" "$RE" >> "$VDIR/tests.json"
exloom_sync_receipts "$BRANCH"
cat "$VDIR/tests.out"
echo "exloom: recorded the test run (exit $rc) at ${HEAD_SHA:0:12} in $VDIR/tests.json" >&2
exit "$rc"
