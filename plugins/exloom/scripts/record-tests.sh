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
OUT="$(mktemp)"; OUT2="$(mktemp)"; WT="$ROOT.exloom-tests"; L="$(git rev-parse --absolute-git-dir)/exloom/tests.lock"; trap 'rm -f "$OUT" "$OUT2"; [[ -f "$L/$$" ]] && rm -rf "${L:?}"' EXIT   # kept for its packages; outside .git, where Jest finds no tests
mkdir -p "${L%/*}"; { mkdir "$L" || { p="$(ls "$L" | head -1)"; ! kill -0 "${p:-none}" && rm -rf "${L:?}" && mkdir "$L"; }; } 2>/dev/null && : > "$L/$$" || { echo "record-tests.sh: another test run is using exloom's checkout" >&2; exit 2; }
{ [[ "$(git -C "$WT" rev-parse --show-toplevel 2>/dev/null)" -ef "$WT" && "$(git -C "$WT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" -ef "$(git rev-parse --path-format=absolute --git-common-dir)" ]] || { git worktree remove --force "$WT"; rm -rf "${WT:?}"; git worktree add -q --detach "$WT" "$HEAD_SHA"; }; } >/dev/null 2>&1 \
  || { echo "record-tests.sh: could not check out ${HEAD_SHA:0:12} to run the tests" >&2; exit 2; }
LEFT="$(tr -d '\r' 2>/dev/null < "$VDIR/left-out.txt" | while IFS= read -r p; do [[ "$p" =~ ^[A-Za-z0-9_@+./-]+$ && -n "$(git ls-files --others -- "$p" 2>/dev/null | head -1)" ]] && printf '%s:%s ' "$p" "$(exloom_path_print "$p")"; done)"
LAST="$(grep -F '"exit":0,' "$VDIR/tests.json" 2>/dev/null | tail -1 | sed -n 's/.*"secs":\([0-9]*\).*/\1/p')"
LIMIT=$(( ${LAST:-0} * 2 )); (( LIMIT < 3600 )) && LIMIT=3600; (( LIMIT > 14000 )) && LIMIT=14000   # twice the last pass; the hook allows 14400
TO="$(command -v timeout)"; _suite() { rm -f "$(git -C "$WT" rev-parse --absolute-git-dir)/index" && git -C "$WT" -c core.sparseCheckout=false checkout -q -f --detach "$2" && git -C "$WT" clean -qffdx -e node_modules -e .venv && ( cd "$WT" && ${TO:+timeout $LIMIT} bash -c "$RUNCMD" ) >"$1" 2>&1; }   # only installed packages carry over
T0=$SECONDS; _suite "$OUT" "$HEAD_SHA"; rc=$?; HOW=""
if (( rc != 0 && rc != 124 )); then   # a failure the change did not cause never reaches the builder
  if _suite "$OUT2" "$HEAD_SHA"; then rc=0; HOW="exloom: passed on a second run; the first failed"
  elif BASE="$(exloom_fork_point "$HEAD_SHA" 2>/dev/null)" && ! _suite "$OUT2" "$BASE"; then HOW="exloom: the tests fail at the base ${BASE:0:12} too, so this change did not cause it"; fi
fi
[[ $rc -eq 124 ]] && printf '\nexloom: the tests were stopped after %s minutes, twice their last passing run or at least 60\n' "$(( LIMIT / 60 ))" >> "$OUT"
{ printf 'exloom ran: %s\n' "$RUNCMD"; tail -60 "$OUT" | tr -d '\r'; [[ -n "$HOW" ]] && echo "$HOW"; } > "$VDIR/tests.out"
printf '{"check":"tests","head":"%s","cmd":"%s","cmd_hash":"%s","exit":%s,"secs":%s,"output":"tests.out","at":"%s","left":"%s"}\n' \
  "$HEAD_SHA" "$(printf '%s' "$TESTCMD" | tr -cd 'A-Za-z0-9 ._:/@=+,-' | cut -c1-200)" \
  "$CMDID" "$rc" "$(( SECONDS - T0 ))" "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)" "$LEFT" >> "$VDIR/tests.json"
exloom_sync_receipts "$BRANCH"
cat "$VDIR/tests.out"
echo "exloom: recorded the test run (exit $rc) at ${HEAD_SHA:0:12} in $VDIR/tests.json" >&2
exit "$rc"
