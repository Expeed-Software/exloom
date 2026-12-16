#!/usr/bin/env bash
# exloom — prove-change-is-tested.sh
#
# Answers one question mechanically, before review:
#
#     If I take my source change away and keep my tests, do my tests fail?
#
# If they still pass, the tests do not test the change.
#
# NOT A SANDBOX. Everything runs in a throwaway `git worktree`, so your working
# tree is never modified — that is ALL it protects. A worktree isolates git
# state, not the process: `eval "$TESTCMD"` runs with your full filesystem,
# network and credential access, and $TESTCMD may come from a committed
# `.claude/exloom-test-command`. Only run this on a branch you would already be
# willing to run `npm test` on.
#
# Usage:
#   bash prove-change-is-tested.sh [--base <ref>] [--cmd "<test command>"]
#
#   --base  what to compare against (default: merge-base with the upstream
#           default branch, else HEAD~1)
#   --cmd   the test command (default: auto-detected, see below)
#
# Repo config, all committed:
#   .claude/exloom-test-command      the test command, pinned
#   .claude/exloom-test-report       where the runner writes JUnit XML, as a path
#                                    glob relative to the repo root (e.g.
#                                    build/test-results/**). Only needed when the
#                                    reports are somewhere unconventional; the
#                                    usual locations are found without it.
#   .claude/exloom-mutation-command  proves a purely additive change, which the
#                                    three-run proof cannot. Must exit 0 when your
#                                    mutation threshold is met.
#
# Three results, and they are not the same claim:
#
#   PROVED              removing the change makes the tests fail. Strongest.
#   PROVED_BY_MUTATION  the tests kill the mutants the repo's threshold requires.
#   NOT_APPLICABLE      the tests do not compile without the change, so the
#                       question cannot be asked. Recorded, not waived - the
#                       receipt carries method=not-applicable and the gate says
#                       so on every push. Weakest of the three.
#   NO_NEW_BEHAVIOUR    no test changed and the diff adds no behavioural source
#                       line (a deletion); the full suite passes at the tip.
#
# NOT_PROVED is reserved for the actual finding: the tests ran without the change
# and passed anyway. Reporting an additive change as NOT_PROVED made a new class
# indistinguishable from a vacuous test, and left the author no exit but a bypass.
#
# Exit codes:
#   0  proved, proved by mutation, or not applicable (all recorded on the receipt)
#   1  NOT proved: tests still pass without the change  <-- the finding
#   2  could not run (no test command, no changed sources, worktree failure)

set -u

# shellcheck source=/dev/null
. "$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../hooks" && pwd)/lib.sh"

BASE=""; TESTCMD=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base) BASE="${2:-}"; shift 2 ;;
    --cmd)  TESTCMD="${2:-}"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "not a git repo" >&2; exit 2; }
cd "$ROOT" || exit 2

# ---------- base ----------
# THE NEAREST CANDIDATE, not the first that resolves. Same rule as the gate's
# exloom_fork_point, and the same reason: where main is a release branch and dev
# the branch work merges into, taking main puts the whole release gap in the diff
# and the "base" becomes a commit from months ago.
#
# Duplicated here rather than sourced, because this script runs standalone and
# from a repo that has no exloom hooks installed. Keep the two in step.
#
# A wrong base is not a small error: it can sit hundreds of commits back, so the
# test class under review does not exist there at all, the control run reports
# "No tests found", and the proof is VOID with a message that blames the test
# filter instead.
if [[ -z "$BASE" ]]; then
  _best=""; _best_dist=""
  for r in origin/main origin/master origin/dev origin/develop \
           origin/development origin/trunk main master dev develop; do
    git rev-parse --verify --quiet "$r" >/dev/null 2>&1 || continue
    _mb="$(git merge-base HEAD "$r" 2>/dev/null)" || continue
    [[ -n "$_mb" ]] || continue
    _d="$(git rev-list --count "${_mb}..HEAD" 2>/dev/null)" || continue
    [[ "$_d" =~ ^[0-9]+$ ]] || continue
    if [[ -z "$_best_dist" || "$_d" -lt "$_best_dist" ]]; then _best="$_mb"; _best_dist="$_d"; fi
  done
  BASE="$_best"
  [[ -n "$BASE" ]] || BASE="$(git rev-parse HEAD~1 2>/dev/null || true)"
fi
[[ -n "$BASE" ]] || { echo "cannot determine a base commit; pass --base" >&2; exit 2; }

# Resolve to a commit id before ANY use: `--base` reaches the receipt, so a value
# that is not a commit must not be able to exist past this line.
BASE="$(git rev-parse --verify --quiet "${BASE}^{commit}" 2>/dev/null || true)"
[[ -n "$BASE" ]] || { echo "--base does not resolve to a commit in this repo" >&2; exit 2; }

# ---------- classify the diff ----------
CHANGED="$(git diff --name-only "$BASE" -- . 2>/dev/null; git diff --name-only --cached "$BASE" -- . 2>/dev/null; git ls-files --others --exclude-standard 2>/dev/null)"
CHANGED="$(printf '%s\n' "$CHANGED" | sed '/^$/d' | sort -u)"
[[ -n "$CHANGED" ]] || { echo "no changes against ${BASE:0:12}" >&2; exit 2; }

is_test() {
  # A production source root is never a test, whatever its subdirectories are
  # called. A package such as `orchestration/spec/` under src/main is production
  # code; matching */spec/* there would revert half of it, leave the tree
  # uncompilable, and fail the proof for a reason unrelated to the tests.
  case "$1" in
    */src/main/*|*/main/java/*|*/main/kotlin/*|*/main/scala/*|*/main/resources/*|*/app/src/main/*) return 1 ;;
  esac
  case "$1" in
    */test/*|*/tests/*|*/spec/*|*/__tests__/*|test/*|tests/*|spec/*|integration_test/*|*/integration_test/*) return 0 ;;
    *Test.java|*Tests.java|*IT.java|*Spec.groovy|*_test.go|*_test.py|test_*.py) return 0 ;;
    *.test.ts|*.test.js|*.test.tsx|*.spec.ts|*.spec.js|*.spec.tsx) return 0 ;;
    test-*.sh|*/test-*.sh|*.bats|*_test.dart) return 0 ;;
    *Test.cs|*Tests.cs|*.*Tests/*|*.Test/*) return 0 ;;
  esac
  # A repo adds its own globs, one per line, in a COMMITTED file.
  local pat
  if [[ -f .claude/exloom-test-patterns ]] && git ls-files --error-unmatch .claude/exloom-test-patterns >/dev/null 2>&1; then
    while IFS= read -r pat; do
      pat="${pat%$'\r'}"
      [[ -z "$pat" || "$pat" == \#* ]] && continue
      # shellcheck disable=SC2254
      case "$1" in $pat) return 0 ;; esac
    done < .claude/exloom-test-patterns
  fi
  return 1
}

# Only a machine-readable report may route a run-2 failure to PROOF_ERROR. Text
# matching stays where it is, as the fallback: an assertion message that happens
# to contain the wrong word must never make a branch unpushable.
_classify_run2() {   # _classify_run2 <report> <exit-code> -> proved|error|unknown
  local rep="${1:-}" rc="${2:-1}"
  [[ "$rc" -ne 0 ]] 2>/dev/null || { echo unknown; return 0; }
  [[ -n "$rep" && -f "$rep" ]] || { echo unknown; return 0; }
  command -v python3 >/dev/null 2>&1 || { echo unknown; return 0; }
  EXLOOM_REP="$rep" python3 -c '
import json, os, re, sys

def out(v):
    print(v)
    raise SystemExit(0)

try:
    raw = open(os.environ["EXLOOM_REP"], encoding="utf-8", errors="replace").read()
except OSError:
    out("unknown")

# JUnit XML: Gradle, Maven, pytest --junitxml. errors and failures are separate
# attributes precisely because the outcomes differ.
if "<testsuite" in raw:
    f = sum(int(x) for x in re.findall(r"<testsuite[^>]*\sfailures=\"(\d+)\"", raw))
    e = sum(int(x) for x in re.findall(r"<testsuite[^>]*\serrors=\"(\d+)\"", raw))
    if f > 0:
        out("proved")
    if e > 0:
        out("error")
    out("unknown")

# TRX: dotnet test --logger trx.
if "<Counters" in raw:
    def attr(name):
        m = re.search(r"<Counters[^>]*\s%s=\"(\d+)\"" % name, raw)
        return int(m.group(1)) if m else 0
    if attr("failed") > 0:
        out("proved")
    if attr("error") > 0 or attr("aborted") > 0:
        out("error")
    out("unknown")

# Jest and Vitest --json: a suite that throws before any test runs reports
# testExecError with zero failed tests.
try:
    d = json.loads(raw)
except Exception:
    d = None
if isinstance(d, dict) and "numFailedTests" in d:
    if int(d.get("numFailedTests") or 0) > 0:
        out("proved")
    results = d.get("testResults") or []
    crashed = any(isinstance(r, dict) and r.get("testExecError") for r in results)
    if crashed or int(d.get("numFailedTestSuites") or 0) > 0:
        out("error")
    out("unknown")

# flutter test --machine: one JSON event per line.
saw_failure = saw_error = False
for line in raw.splitlines():
    line = line.strip()
    if not line.startswith("{"):
        continue
    try:
        ev = json.loads(line)
    except Exception:
        continue
    if not isinstance(ev, dict):
        continue
    if ev.get("type") == "testDone" and ev.get("result") in ("failure", "error"):
        saw_failure = True
    if ev.get("type") == "error":
        saw_error = True
if saw_failure:
    out("proved")
if saw_error:
    out("error")
out("unknown")
' 2>/dev/null || echo unknown
}

# The tests the diff touches, named on the side of the range that holds them: a
# rename is the same test under two names, and a deletion proves nothing about
# the change, so it is selected nowhere.
_selected_tests() {   # _selected_tests <base|head>
  local side="${1:-head}" status old new
  git diff --find-renames --name-status "$BASE" HEAD 2>/dev/null \
  | while IFS=$'\t' read -r status old new; do
      case "$status" in
        R*) [[ "$side" == base ]] && { is_test "$old" && printf '%s\n' "$old"; } \
                                  || { is_test "${new:-}" && printf '%s\n' "${new:-}"; } ;;
        C*) [[ "$side" == head ]] && { is_test "${new:-}" && printf '%s\n' "${new:-}"; } ;;
        A*) [[ "$side" == head ]] && { is_test "$old" && printf '%s\n' "$old"; } ;;
        M*) is_test "$old" && printf '%s\n' "$old" ;;
        D*) ;;
      esac
    done | sort -u
}

# With no test in the diff, the tests named after the changed source files:
# PaymentService.java -> PaymentServiceTest.java, login.ts -> login.spec.ts.
_tests_by_name() {
  local f s all
  all="$(git ls-files 2>/dev/null)"
  while IFS= read -r f; do
    s="${f##*/}"; s="${s%.*}"
    [[ ${#s} -ge 3 ]] || continue
    s="$(printf '%s' "$s" | sed 's/[^A-Za-z0-9_-]/./g')"
    printf '%s\n' "$all" \
      | grep -E "(^|/)(${s}(Test|Tests|IT|Spec)|${s}[._-](test|spec)|test[_-]${s})\.[A-Za-z0-9]+$"
  done <<< "$SRC" | while IFS= read -r f; do is_test "$f" && printf '%s\n' "$f"; done | sort -u
}

# Which runner this repo uses, for selection only. A stack with no adapter runs
# the whole suite exactly as before.
_adapter() {
  if   [[ -f gradlew || -f build.gradle || -f build.gradle.kts ]]; then echo gradle
  elif [[ -f package.json ]] && grep -q '"vitest"' package.json 2>/dev/null; then echo vitest
  elif [[ -f package.json ]]; then echo jest
  elif [[ -f pytest.ini || -f pyproject.toml || -f setup.cfg || -f tox.ini ]]; then echo pytest
  elif [[ -f pubspec.yaml ]]; then echo flutter
  elif compgen -G "*.sln" >/dev/null 2>&1 || compgen -G "*.csproj" >/dev/null 2>&1; then echo dotnet
  elif [[ -f mvnw || -f pom.xml ]]; then echo maven
  elif [[ -f go.mod ]]; then echo go
  elif [[ -f Cargo.toml ]]; then echo cargo
  else echo none
  fi
}

# The FQN a JUnit selector needs, from the file's own package declaration.
_fqn() {
  local f="$1" pkg cls
  cls="$(basename "$f")"; cls="${cls%.*}"
  pkg="$(sed -n 's/^[[:space:]]*package[[:space:]]\{1,\}\([A-Za-z0-9_.]*\).*/\1/p' "$f" 2>/dev/null | head -1)"
  [[ -n "$pkg" ]] && printf '%s.%s\n' "$pkg" "$cls" || printf '%s\n' "$cls"
}

# The command for a narrowed run, or empty when this stack cannot be narrowed.
# `--continue` on Gradle because --tests fails any module the pattern misses.
_narrow_cmd() {   # _narrow_cmd <adapter> <paths…>
  local a="$1"; shift
  [[ $# -gt 0 ]] || { printf ''; return 0; }
  local p sel=""
  case "$a" in
    gradle)
      for p in "$@"; do sel="$sel --tests '$(_fqn "$p")'"; done
      printf './gradlew test --continue%s' "$sel" ;;
    pytest)
      for p in "$@"; do sel="$sel '$p'"; done
      printf 'pytest -q --junitxml=.exloom-junit.xml%s' "$sel" ;;
    jest)
      for p in "$@"; do sel="$sel '$p'"; done
      printf './node_modules/.bin/jest --json --outputFile=.exloom-jest.json --runTestsByPath%s' "$sel" ;;
    vitest)
      for p in "$@"; do sel="$sel '$p'"; done
      printf './node_modules/.bin/vitest run --reporter=json --outputFile=.exloom-jest.json%s' "$sel" ;;
    flutter)
      for p in "$@"; do sel="$sel '$p'"; done
      printf 'flutter test --machine%s' "$sel" ;;
    dotnet)
      for p in "$@"; do sel="$sel${sel:+|}FullyQualifiedName~$(basename "${p%.*}")"; done
      printf 'dotnet test --logger "trx;LogFileName=exloom.trx" --filter "%s"' "$sel" ;;
    maven)
      for p in "$@"; do [[ "$p" == *.java ]] || { printf ''; return 0; }; sel="$sel${sel:+,}$(basename "${p%.*}")"; done
      local mvn=mvn; [[ -f mvnw ]] && mvn=./mvnw
      printf "%s -q test -Dtest='%s' -Dsurefire.failIfNoSpecifiedTests=false" "$mvn" "$sel" ;;
    go)
      for p in "$@"; do [[ "$p" == *_test.go ]] || { printf ''; return 0; }; done
      sel="$(for p in "$@"; do printf './%s\n' "$(dirname "$p")"; done | sort -u | tr '\n' ' ')"
      printf 'go test -count=1 %s' "${sel% }" ;;
    cargo)
      # --test names only a top-level tests/<name>.rs target.
      for p in "$@"; do [[ "$p" == tests/*.rs && "$p" != tests/*/* ]] || { printf ''; return 0; }; sel="$sel --test $(basename "${p%.rs}")"; done
      printf 'cargo test%s' "$sel" ;;
    *) printf '' ;;
  esac
}

# Everything the runner wrote that a machine can read, in one file. A committed
# .claude/exloom-test-report wins, because the repo knows where its runner puts
# reports better than any guess here.
_report_blob() {   # _report_blob <adapter> <stdout-file>
  local a="$1" out="$2" blob="$WT/.exloom-report" declared=""
  : > "$blob" 2>/dev/null || { printf ''; return 0; }
  declared="$(head -1 .claude/exloom-test-report 2>/dev/null | tr -d '\r')"
  if [[ -n "$declared" ]] && git ls-files --error-unmatch .claude/exloom-test-report >/dev/null 2>&1; then
    cat "$WT/$declared" >> "$blob" 2>/dev/null
  fi
  case "$a" in
    gradle)  find "$WT" -path '*/test-results/*' -name '*.xml' -exec cat {} + >> "$blob" 2>/dev/null ;;
    maven)   find "$WT" -path '*/surefire-reports/*' -name '*.xml' -exec cat {} + >> "$blob" 2>/dev/null ;;
    pytest)  cat "$WT/.exloom-junit.xml" >> "$blob" 2>/dev/null ;;
    jest|vitest) cat "$WT/.exloom-jest.json" >> "$blob" 2>/dev/null ;;
    dotnet)  find "$WT" -name 'exloom.trx' -exec cat {} + >> "$blob" 2>/dev/null ;;
    flutter) cat "$out" >> "$blob" 2>/dev/null ;;
  esac
  [[ -s "$blob" ]] && printf '%s' "$blob" || printf ''
}

# Certified says a narrow proof is not enough, and strict mode puts every branch
# on Certified. Both are honoured only when committed.
_wide_lane() {
  local v=""
  if [[ -f .claude/exloom-strict ]] && git ls-files --error-unmatch .claude/exloom-strict >/dev/null 2>&1; then return 0; fi
  if [[ -f .claude/exloom-lane ]] && git ls-files --error-unmatch .claude/exloom-lane >/dev/null 2>&1; then
    v="$(head -1 .claude/exloom-lane 2>/dev/null | tr -d '\r' | tr '[:upper:]' '[:lower:]')"
  fi
  [[ "$v" == certified ]]
}

# Styles, assets, lockfiles, dependency manifests and config: nothing a test can notice.
not_testable() {
  case "${1##*/}" in
    *.css|*.scss|*.sass|*.less|*.png|*.jpg|*.jpeg|*.gif|*.svg|*.ico|*.webp|*.bmp|*.woff|*.woff2|*.ttf|*.otf|*.eot) return 0 ;;
    package.json|package-lock.json|pnpm-lock.yaml|*.lock|go.sum|pom.xml|*.csproj|pubspec.yaml|*.yml|*.yaml|*.json) return 0 ;;
  esac
  local pat
  if [[ -f .claude/exloom-not-testable-patterns ]] && git ls-files --error-unmatch .claude/exloom-not-testable-patterns >/dev/null 2>&1; then
    while IFS= read -r pat; do
      pat="${pat%$'\r'}"
      [[ -z "$pat" || "$pat" == \#* ]] && continue
      # shellcheck disable=SC2254
      case "$1" in $pat) return 0 ;; esac
    done < .claude/exloom-not-testable-patterns
  fi
  return 1
}

SRC=""; TST=""
while IFS= read -r f; do
  [[ -z "$f" ]] && continue
  case "$f" in *.md|docs/*|.claude/*) continue ;; esac
  if is_test "$f"; then TST+="$f"$'\n'; else SRC+="$f"$'\n'; fi
done <<< "$CHANGED"
SRC="$(printf '%s' "$SRC" | sed '/^$/d')"
TST="$(printf '%s' "$TST" | sed '/^$/d')"

_receipt_early() {   # _receipt_early <result> <method>
  local branch vdir head
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 0
  [[ -n "$branch" && "$branch" != "HEAD" ]] || return 0
  exloom_gate_active "$branch" || return 0
  head="$(git rev-parse HEAD 2>/dev/null)" || return 0
  vdir=".claude/reviews/${branch}.verdicts"
  mkdir -p "$vdir" 2>/dev/null || return 0
  printf '{"check":"change-is-tested","result":"%s","method":"%s","base":"%s","head":"%s","cmd":"none","at":"%s"}\n' \
    "$1" "$2" "$BASE" "$head" "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)" \
    >> "${vdir}/proof.json" 2>/dev/null || return 0
  echo "exloom: recorded proof receipt (${1}, ${2}) at ${vdir}/proof.json — /exloom commits it at the push step" >&2
}

if [[ -z "$SRC" && -n "$TST" ]]; then
  _receipt_early TESTS_ONLY tests-only
  echo "TESTS_ONLY — only tests changed, so there is no source change to prove."
  exit 0
fi
[[ -n "$SRC" ]] || { echo "no source changes to prove (docs only)" >&2; exit 2; }
_all_not_testable=1
while IFS= read -r f; do not_testable "$f" || { _all_not_testable=0; break; }; done <<< "$SRC"
if [[ $_all_not_testable -eq 1 ]]; then
  _receipt_early NOT_TESTABLE not-testable
  echo "NOT_TESTABLE — every changed file is a style, asset, lockfile, manifest or config file."
  exit 0
fi

# ---------- test command ----------
# A repo may pin its own, which is always better than detection.
# Must be TRACKED: this value is `eval`d with full filesystem and credential
# access, so an untracked file is arbitrary code execution that appears in no
# diff and no PR. Same rule as exloom-protected-branches / exloom-skip-branches.
if [[ -z "$TESTCMD" && -f ".claude/exloom-test-command" ]]; then
  if git ls-files --error-unmatch ".claude/exloom-test-command" >/dev/null 2>&1; then
    TESTCMD="$(head -1 .claude/exloom-test-command | tr -d '\r')"
  else
    echo "exloom: ignoring UNTRACKED .claude/exloom-test-command — this value is eval'd," >&2
    echo "        so it must be committed to be honoured. Run:" >&2
    echo "          git add .claude/exloom-test-command && git commit -m 'chore: pin exloom test command'" >&2
    echo "        or pass the command explicitly with --cmd." >&2
  fi
fi
if [[ -z "$TESTCMD" ]]; then
  # `--rerun-tasks` / `--force` are deliberate: a cached "BUILD SUCCESSFUL" is the
  # exact failure this check exists to expose, so never let the build skip work.
  if   [[ -f gradlew        ]]; then TESTCMD="./gradlew test --rerun-tasks"
  elif [[ -f mvnw           ]]; then TESTCMD="./mvnw -q test"
  elif [[ -f package.json   ]]; then TESTCMD="npm test"
  elif [[ -f pytest.ini || -f pyproject.toml || -f setup.cfg ]]; then TESTCMD="pytest -q"
  elif [[ -f go.mod         ]]; then TESTCMD="go test ./... -count=1"
  elif [[ -f Cargo.toml     ]]; then TESTCMD="cargo test"
  elif [[ -f pubspec.yaml   ]]; then TESTCMD="flutter test"
  else
    shopt -s nullglob; _sln=( *.sln ); _proj=( *.csproj ); shopt -u nullglob
    if [[ ${#_sln[@]} -eq 1 && ${#_proj[@]} -eq 0 ]]; then TESTCMD="dotnet test ${_sln[0]}"
    elif [[ ${#_sln[@]} -eq 0 && ${#_proj[@]} -eq 1 ]]; then TESTCMD="dotnet test ${_proj[0]}"
    elif [[ $(( ${#_sln[@]} + ${#_proj[@]} )) -gt 1 ]]; then
      # Plain `dotnet test` fails here with "multiple project/solution files".
      echo "more than one .NET solution or project at the root — commit the one to test in .claude/exloom-test-command" >&2
      exit 2
    fi
  fi
fi
[[ -n "$TESTCMD" ]] || {
  echo "no test command detected — pass --cmd or commit .claude/exloom-test-command" >&2; exit 2; }

NNB=0
if [[ -z "$TST" ]]; then
  if ! git diff --quiet HEAD -- . ':(exclude).claude' 2>/dev/null \
     || [[ -n "$(git ls-files --others --exclude-standard -- . ':(exclude).claude' 2>/dev/null)" ]]; then
    echo "no test changed: commit the change first, then re-run, so the suite runs on what ships." >&2
    exit 2
  fi
  exloom_diff_adds_behaviour "$BASE" HEAD || NNB=1
fi

# ---------- build the counterfactual in a throwaway worktree ----------
WT="$(mktemp -d "${TMPDIR:-/tmp}/exloom-proof.XXXXXX")" || exit 2
cleanup() { git worktree remove --force "$WT" >/dev/null 2>&1 || rm -rf "$WT"; }
trap cleanup EXIT

git worktree add --detach -q "$WT" "$BASE" >/dev/null 2>&1 || { echo "worktree failed" >&2; exit 2; }

echo "base:    ${BASE:0:12}"
echo "command: $TESTCMD"

ADAPTER="$(_adapter)"
SELECTION=""; SELECTION_SOURCE="fallback"; CLASSIFICATION="fallback"; RUN1_STATE="pass"
CMD_BASE="$TESTCMD"; CMD_HEAD="$TESTCMD"
if ! _wide_lane; then
  _sel_head="$(_selected_tests head)"; _sel_base="$(_selected_tests base)"
  _named=0
  if [[ -z "$TST" ]]; then
    _sel_head="$(_tests_by_name)"; _sel_base="$_sel_head"
    [[ -n "$_sel_head" ]] && _named=1
  fi
  _tmpl=""
  if [[ -f .claude/exloom-test-select ]] && git ls-files --error-unmatch .claude/exloom-test-select >/dev/null 2>&1; then
    _tmpl="$(head -1 .claude/exloom-test-select 2>/dev/null | tr -d '
')"
  fi
  if [[ -n "$_tmpl" && "$_tmpl" == *"{tests}"* && -n "$_sel_head" ]]; then
    CMD_HEAD="${_tmpl//\{tests\}/$(printf '%s' "$_sel_head" | tr '
' ' ')}"
    [[ -n "$_sel_base" ]] && CMD_BASE="${_tmpl//\{tests\}/$(printf '%s' "$_sel_base" | tr '
' ' ')}"
    SELECTION_SOURCE="exloom-test-select"
  elif [[ -n "$_sel_head" ]]; then
    _nh="$(_narrow_cmd "$ADAPTER" $_sel_head)"
    if [[ -n "$_nh" ]]; then
      CMD_HEAD="$_nh"
      [[ -n "$_sel_base" ]] && CMD_BASE="$(_narrow_cmd "$ADAPTER" $_sel_base)" || CMD_BASE=""
      SELECTION_SOURCE="diff"
    fi
  fi
  SELECTION="$(printf '%s' "$_sel_head" | tr '
' ' ' | sed 's/ *$//')"
  [[ $_named -eq 1 && "$SELECTION_SOURCE" != fallback ]] && SELECTION_SOURCE="name"
  [[ "$SELECTION_SOURCE" != fallback && -z "$CMD_BASE" ]] && RUN1_STATE="n/a"
  [[ "$SELECTION_SOURCE" != fallback ]] && echo "selection: ${SELECTION:-none} (${SELECTION_SOURCE})"
fi

# ---------- write the receipt ----------
# Into the SAME protected directory as reviewer receipts, for the same reason:
# protect-verdicts.sh denies writing there by hand, so this file is evidence that
# the check ran, not an assertion that it did. Only this script writes it, and
# the gate requires one covering the commit being shipped.
#
# Without a receipt this is a script somebody has to remember to run, which is
# exactly the category of thing the gate exists to stop relying on.

# ---------- which acceptance criteria did the suite run? ----------
# The ref goes in the test NAME, so one JUnit-XML parser covers every runner
# instead of one annotation reader per framework. Both `F-012/R-3/AC-2` and
# `F012_R3_AC2` are read, since a method name cannot contain `/` or `-`.
# Only passing cases count.
_criteria_from_reports() {   # _criteria_from_reports <worktree>
  local wt="$1" glob="" reports=""
  glob="$(head -1 .claude/exloom-test-report 2>/dev/null | tr -d '\r[:space:]')"
  if [[ -n "$glob" ]]; then
    reports="$(cd "$wt" 2>/dev/null && find . -path "./$glob" -name '*.xml' 2>/dev/null)"
  fi
  if [[ -z "$reports" ]]; then
    # The conventional locations, in the order they are worth trying. Bounded so
    # a huge tree does not turn a proof run into a filesystem walk.
    reports="$(cd "$wt" 2>/dev/null && find . \
      \( -path '*/test-results/*' -o -path '*/surefire-reports/*' -o -path '*/failsafe-reports/*' \
         -o -path '*/junit*' -o -path '*/reports/*' \) \
      -name '*.xml' -type f 2>/dev/null | head -400)"
  fi
  [[ -n "$reports" ]] || return 0

  if command -v python3 >/dev/null 2>&1; then
    ( cd "$wt" && printf '%s\n' "$reports" | PAIRS="${2:-}" PYTHONIOENCODING=utf-8 python3 -c '
import os, sys, re, xml.etree.ElementTree as ET
REF = re.compile(r"F-?(\d+)[/_]R-?(\d+)[/_]AC-?(\d+)")
# XXE and billion-laughs both need a DTD, and a JUnit report never has one, so
# refusing any file that declares one closes both without needing defusedxml —
# which cannot be assumed present on a developer machine or a CI image. These
# files are normally written by the repo test runner, but a proof run parses
# whatever is on disk, and that is not the same trust boundary.
DTD = re.compile(rb"<!(DOCTYPE|ENTITY)", re.I)
found = set()
tests = {}
for line in sys.stdin:
    path = line.strip()
    if not path:
        continue
    try:
        with open(path, "rb") as fh:
            head = fh.read(8192)
        if DTD.search(head):
            continue
        root = ET.parse(path).getroot()
    except Exception:
        continue
    for tc in root.iter("testcase"):
        # A case with a child failure/error/skipped did not pass, so it covers
        # nothing. Absence of those children is what "passed" means in this format.
        if any(c.tag in ("failure", "error", "skipped") for c in tc):
            continue
        for attr in ("name", "classname"):
            for m in REF.finditer(tc.get(attr) or ""):
                ref = "F-%s/R-%s/AC-%s" % (m.group(1), m.group(2), m.group(3))
                found.add(ref)
                tests.setdefault(ref, "%s.%s" % (tc.get("classname") or "", tc.get("name") or ""))
if os.environ.get("PAIRS"):
    for ref in sorted(tests):
        print("%s\t%s" % (ref, re.sub(r"[\"\\;=\t\n]", "", tests[ref])))
else:
    print(" ".join(sorted(found)))
' 2>/dev/null | tr -d '\r' )
  else
    # No python3: name-only scan. Cannot tell a passing case from a failing one,
    # so it reports nothing rather than reporting a criterion that failed as
    # covered. Silence is the honest answer; a wrong coverage number is not.
    return 0
  fi
}

# The receipt records HOW the result was reached, not only what it was. The three
# outcomes are not equally strong claims, and a reader who cannot tell them apart
# has a number without its units:
#
#   three-run       the tests ran without the change and failed. Strongest.
#   mutation        the tests killed the mutants the repo's threshold requires.
#   not-applicable  the tests cannot compile without the change, so the question
#                   cannot be asked. Weakest: it shows the tests depend on the
#                   change, not that they would notice it being wrong.
_receipt() {
  local result="$1" method="${2:-three-run}" branch vdir head
  branch="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || return 0
  [[ -n "$branch" && "$branch" != "HEAD" ]] || return 0
  exloom_gate_active "$branch" || return 0
  head="$(git rev-parse HEAD 2>/dev/null)" || return 0
  vdir=".claude/reviews/${branch}.verdicts"
  mkdir -p "$vdir" 2>/dev/null || return 0
  local cmdhash="none"
  [[ -f ".claude/exloom-test-command" ]] && cmdhash="$(git hash-object .claude/exloom-test-command 2>/dev/null || echo none)"
  printf '{"check":"change-is-tested","result":"%s","method":"%s","base":"%s","head":"%s","cmd":"%s","cmd_hash":"%s","criteria":"%s","matrix":"%s","selection":"%s","selection_source":"%s","run1":"%s","classification":"%s","at":"%s"}\n' \
    "$result" "$method" "$BASE" "$head" \
    "$(printf '%s' "$TESTCMD" | tr -cd 'A-Za-z0-9 ._:/@=+-' | cut -c1-200)" \
    "$cmdhash" \
    "${CRITERIA_RAN:-}" \
    "${MATRIX:-}" \
    "$(printf '%s' "${SELECTION:-}" | tr -cd 'A-Za-z0-9 ._/-' | cut -c1-300)" \
    "${SELECTION_SOURCE:-fallback}" \
    "${RUN1_STATE:-pass}" \
    "${CLASSIFICATION:-fallback}" \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ 2>/dev/null || true)" \
    >> "${vdir}/proof.json" 2>/dev/null || return 0
  echo "exloom: recorded proof receipt (${result}, ${method}) at ${vdir}/proof.json — /exloom commits it at the push step" >&2
}
# A pinned command filtered to tests the diff does not touch passes run 2 having
# run none of them, which would read as weak tests. Drop the filter and run the
# suite: that costs minutes, not a blocked push.
_chk_sel="$(_selected_tests head)"
_filter_re='(--tests|--filter|--grep|--testNamePattern|-k|-run)'
if [[ "$SELECTION_SOURCE" == fallback && -n "$_chk_sel" ]] \
   && printf '%s' "$CMD_HEAD" | grep -qE "(^|[[:space:]])${_filter_re}([[:space:]]|=)"; then
  _unrun=""
  while IFS= read -r _t; do
    [[ -n "$_t" ]] || continue
    _b="${_t##*/}"; _b="${_b%.*}"
    printf '%s' "$CMD_HEAD" | grep -qF -- "$_b" || _unrun="${_unrun}${_unrun:+ }${_t}"
  done <<< "$_chk_sel"
  if [[ -n "$_unrun" ]]; then
    TESTCMD="$(printf '%s' "$TESTCMD" \
      | sed -E "s/(^|[[:space:]])${_filter_re}(=|[[:space:]]+)('[^']*'|\"[^\"]*\"|[^[:space:]]+)//g")"
    CMD_BASE="$TESTCMD"; CMD_HEAD="$TESTCMD"
    echo "the pinned command filters out tests this change touches (${_unrun}); running without the filter"
    echo "command: $TESTCMD"
  fi
fi


# ---------- RUN 1: base source + base tests. MUST PASS. ----------
# Without this control the whole check is meaningless, because "the tests failed
# without the change" and "the tests cannot run here at all" look identical.
# Every one of these produces a failure at base that proves nothing:
#   - the new test references a symbol the change introduced, so it does not
#     compile at base — the modal case for any change that adds a function;
#   - `git worktree add` does not copy gitignored files, so node_modules, .venv,
#     vendor and target are absent and every run fails on a missing dependency;
#   - a broken runner, an OOM, a daemon crash, or a `--cmd` that always fails.
# The control turns all of those into "the environment cannot run the suite".
if [[ -z "$TST" ]]; then
  git -C "$WT" checkout -q "$(git rev-parse HEAD)" >/dev/null 2>&1 || { echo "worktree failed" >&2; exit 2; }
  _how="full-suite"
  if [[ "$SELECTION_SOURCE" == fallback ]]; then
    echo "no test changed: running the full suite at the tip…"
  else
    _how="selected"
    echo "no test changed: running the tests named after the changed files at the tip…"
  fi
  ( cd "$WT" && eval "$CMD_HEAD" ) >"$WT/.tip-out" 2>&1
  tip_rc=$?
  if [[ $tip_rc -ne 0 && "$SELECTION_SOURCE" != fallback ]]; then
    echo "the narrowed command did not pass here; retrying on the pinned suite…"
    ( cd "$WT" && eval "$TESTCMD" ) >"$WT/.tip-out" 2>&1
    tip_rc=$?
    _how="full-suite"; SELECTION_SOURCE="fallback"; SELECTION=""
  fi
  if [[ $tip_rc -eq 0 && $NNB -eq 1 ]]; then
    _receipt NO_NEW_BEHAVIOUR "$_how"
    echo "NO_NEW_BEHAVIOUR — the change only removes code, and the suite passes at the tip."
    exit 0
  elif [[ $tip_rc -eq 0 ]]; then
    _receipt NO_TEST_CHANGED "$_how"
    echo "NO_TEST_CHANGED — no test changed, and the suite passes at the tip."
    echo "It passes the gate only as a refactor: ask the user, and record their reason under"
    echo "'## Rulings' as  - Proof: refactor — <reason>. Otherwise add a test that fails without the change."
    exit 0
  fi
  _receipt NOT_PROVED "$_how"
  echo "NOT PROVED — no test changed, and the suite fails at the tip:"
  tail -25 "$WT/.tip-out" 2>/dev/null
  exit 1
fi

if [[ "$RUN1_STATE" == "n/a" ]]; then
  echo "run 1/3: skipped — every selected test is new at base, so there is nothing to control against."
  base_rc=0
  : > "$WT/.base-out"
else
  echo "run 1/3: base source + base tests (control — must pass)…"
  ( cd "$WT" && eval "$CMD_BASE" ) >"$WT/.base-out" 2>&1
  base_rc=$?
  # An adapter builds commands for toolchains exloom cannot run, so one being
  # wrong for a given project is a matter of when. That must cost minutes, not a
  # blocked push: retry on the pinned suite before concluding anything, and if
  # THAT passes, the narrowing was at fault and the whole run goes wide.
  if [[ $base_rc -ne 0 && "$SELECTION_SOURCE" != "fallback" ]]; then
    echo "run 1/3: the narrowed command did not pass here; retrying on the pinned suite…"
    ( cd "$WT" && eval "$TESTCMD" ) >"$WT/.base-out" 2>&1
    base_rc=$?
    if [[ $base_rc -eq 0 ]]; then
      SELECTION_SOURCE="fallback"; SELECTION=""
      CMD_BASE="$TESTCMD"; CMD_HEAD="$TESTCMD"
      echo "selection: none (fallback — the narrowed command did not run in this repo)"
    fi
  fi
fi
if [[ $base_rc -ne 0 ]]; then
  echo
  echo "PROOF VOID — the suite does not pass at the base commit (exit $base_rc)."
  echo "Nothing can be concluded: a failure with your tests added would be"
  echo "indistinguishable from the environment simply not working here."
  echo
  # A pinned command whose filter selects nothing at the base is a different
  # problem from a missing dependency, and pointing at node_modules sends the
  # reader to the wrong place. The usual cause is a committed command naming test
  # classes another branch added: they do not exist at this base, so the filter
  # matches nothing and the proof is void for every branch without them.
  if grep -qiE 'No tests found for given includes|no tests (were )?found|matched no tests|ERROR: not found: |No test files found|no tests ran' \
       "$WT/.base-out" 2>/dev/null; then
    echo "The command's test FILTER matched nothing at the base commit — see below."
    echo "A pinned .claude/exloom-test-command that names specific test classes is"
    echo "branch-specific: classes another branch added do not exist here, so the"
    echo "control run selects nothing and fails. Pin a command that is valid at any"
    echo "base, or pass this branch's own with --cmd."
  else
    echo "Most common cause: the throwaway worktree has no gitignored dependencies"
    echo "(node_modules/, .venv/, vendor/, target/). Install them there, pin a"
    echo "self-contained command in .claude/exloom-test-command, or run this from a"
    echo "checkout where the suite passes."
  fi
  echo
  echo "--- last 25 lines ---"; tail -25 "$WT/.base-out" 2>/dev/null
  exit 2                      # deliberately NO receipt: not proved, not disproved
fi

# ---------- RUN 2: base source + NEW tests. MUST FAIL, and for the right reason.
_stage_tests() {
  copied=0
  while IFS= read -r t; do
    [[ -z "$t" ]] && continue
    # A test the branch deleted must not run against the change it was replaced for.
    [[ -f "$t" ]] || { rm -f "$WT/$t"; copied=$((copied+1)); continue; }
    mkdir -p "$WT/$(dirname "$t")" 2>/dev/null
    cp "$t" "$WT/$t" 2>/dev/null && copied=$((copied+1))
  done <<< "$TST"
}
_stage_sources() {
  while IFS= read -r sf; do
    [[ -n "$sf" ]] || continue
    [[ -f "$sf" ]] || { rm -f "$WT/$sf"; continue; }
    mkdir -p "$WT/$(dirname "$sf")" 2>/dev/null
    cp "$sf" "$WT/$sf" 2>/dev/null
  done <<< "$SRC"
}
_stage_tests
[[ $copied -gt 0 ]] || { echo "could not stage test files into the worktree" >&2; exit 2; }

echo "run 2/3: base source + your $copied test file(s) (must fail)…"
( cd "$WT" && eval "$CMD_HEAD" ) >"$WT/.exloom-out" 2>&1
rc=$?

# A criterion ref in a test name is a claim, and a test that passes against the
# BASE source does not notice the change whatever it is called. Subtracting this
# set from run 3's leaves the criteria the runs actually prove. Captured now,
# because run 3 reuses this worktree and overwrites the reports.
CRITERIA_BASE_OK="$(_criteria_from_reports "$WT")"

# 126/127 are "not executable" / "command not found" — a broken command, never a
# test noticing anything. Under a narrowed selection that is most likely the
# adapter, not the repository, so the suite is retried wide before concluding.
if [[ ( $rc -eq 126 || $rc -eq 127 ) && "$SELECTION_SOURCE" != "fallback" ]]; then
  echo "run 2/3: the narrowed command could not run (exit $rc); retrying on the pinned suite…"
  git -C "$WT" checkout -q -- . 2>/dev/null
  _stage_tests
  ( cd "$WT" && eval "$TESTCMD" ) >"$WT/.exloom-out" 2>&1
  rc=$?
  CRITERIA_BASE_OK="$(_criteria_from_reports "$WT")"
  SELECTION_SOURCE="fallback"; SELECTION=""
  CMD_BASE="$TESTCMD"; CMD_HEAD="$TESTCMD"
  echo "selection: none (fallback — the narrowed command did not run in this repo)"
fi

if [[ $rc -eq 126 || $rc -eq 127 ]]; then
  _receipt NOT_PROVED
  echo; echo "NOT PROVED — the test command could not run (exit $rc)."
  tail -10 "$WT/.exloom-out" 2>/dev/null
  exit 1
fi

# RUN 3: your change + your tests. MUST PASS.
#
# Catches a command that inverts on a test file's existence — `[ ! -e tests/t.sh ]`
# passes runs 1 and 2 while testing nothing — and, on its own merit, tests that
# do not pass on the change they were written for.
if [[ $rc -ne 0 ]]; then
  _stage_sources
  echo "run 3/3: your change + your tests (must pass)…"
  ( cd "$WT" && eval "$CMD_HEAD" ) >"$WT/.now-out" 2>&1
  now_rc=$?
  # Where every selected test is new, run 1 was skipped, so run 3 is the first
  # place a wrong narrowed command shows itself — and it shows as the author's
  # change being broken. Retry runs 2 and 3 wide before saying that.
  if [[ $now_rc -ne 0 && "$SELECTION_SOURCE" != "fallback" ]]; then
    echo "run 3/3: the narrowed command did not pass here; retrying runs 2 and 3 on the pinned suite…"
    git -C "$WT" checkout -q -- . 2>/dev/null
    _stage_tests
    ( cd "$WT" && eval "$TESTCMD" ) >"$WT/.exloom-out" 2>&1
    rc=$?
    CRITERIA_BASE_OK="$(_criteria_from_reports "$WT")"
    if [[ $rc -ne 0 ]]; then
      _stage_sources
      ( cd "$WT" && eval "$TESTCMD" ) >"$WT/.now-out" 2>&1
      now_rc=$?
    else
      now_rc=0          # the tests pass without the change: a real NOT_PROVED
    fi
    if [[ $now_rc -eq 0 ]]; then
      SELECTION_SOURCE="fallback"; SELECTION=""
      CMD_BASE="$TESTCMD"; CMD_HEAD="$TESTCMD"
      echo "selection: none (fallback — the narrowed command did not run in this repo)"
    fi
  fi
  if [[ $now_rc -ne 0 ]]; then
    _receipt NOT_PROVED
    echo
    echo "NOT PROVED — your tests do not pass on your own change (exit $now_rc)."
    echo
    echo "The suite passed at the base commit and failed with your tests added, but"
    echo "it also fails with the change itself applied. So the failure is not your"
    echo "tests noticing the change — either the change is broken, or the command"
    echo "does not run tests at all (a command that inverts on a file's existence"
    echo "produces exactly this shape)."
    echo
    echo "command: $TESTCMD"
    echo "--- last 25 lines ---"; tail -25 "$WT/.now-out" 2>/dev/null
    exit 1
  fi
fi

# A BUILD failure proves only that the tests mention new code, not that they
# assert anything about it — `typeof f === 'function'` yields PROVED purely
# because `f` does not exist at base. Signatures cover the "symbol missing at
# base" form per language. Do NOT add `no such file or directory`: that is a
# normal assertion failure when a test checks for an output artifact.
RUN2_VERDICT="unknown"
if [[ $rc -ne 0 ]]; then
  _blob="$(_report_blob "$ADAPTER" "$WT/.exloom-out")"
  RUN2_VERDICT="$(_classify_run2 "$_blob" "$rc")"
  [[ "$RUN2_VERDICT" != unknown ]] && CLASSIFICATION="adapter"
fi
if [[ "$RUN2_VERDICT" == error ]]; then
  _receipt PROOF_ERROR run2-error
  echo
  echo "PROOF_ERROR — your tests ran at the base commit and failed, but the"
  echo "report says they neither asserted nor failed to compile: the run itself"
  echo "broke. Whether your tests notice your change is unknown."
  echo
  echo "This is NOT the same as PROOF VOID, which is run 1 — the suite already"
  echo "failing at the base commit, before your tests were added."
  echo
  echo "To fix, in order of likelihood:"
  echo "  1. A fixture, config or plugin your tests load is missing at the base"
  echo "     commit. Commit it, or make the test provide it."
  echo "  2. The runner crashed. The last 25 lines below name what it could not do."
  echo "  3. If the change is purely additive, pin .claude/exloom-mutation-command;"
  echo "     mutation asks the same question without needing the code to be absent."
  echo
  echo "command: $CMD_HEAD"
  echo "--- last 25 lines ---"; tail -25 "$WT/.exloom-out" 2>/dev/null
  exit 2
fi
if [[ $rc -ne 0 && "$RUN2_VERDICT" != proved ]] && grep -qiE 'cannot find symbol|error: package .* does not exist|compilation failed|compileJava FAILED|ModuleNotFoundError|ImportError|NameError|AttributeError: module|cannot find module|unresolved reference|error TS[0-9]+|undefined reference|undefined: [A-Za-z_]|cannot find function|cannot find value|cannot find type|error CS[0-9]+|error\[E0[0-9]+\]|command not found' "$WT/.exloom-out" 2>/dev/null; then
  # A purely additive change cannot satisfy the three-run proof: its tests do not
  # compile at base. Mutation asks the same question without needing the code to
  # be absent. The contract is the EXIT CODE — the repo owns the tool and the
  # threshold, exloom does not parse reports.
  MUTCMD="$(head -1 .claude/exloom-mutation-command 2>/dev/null | tr -d '\r')"
  if [[ -n "$MUTCMD" ]] && git ls-files --error-unmatch .claude/exloom-mutation-command >/dev/null 2>&1; then
    echo
    echo "The base run failed to BUILD, so the three-run proof cannot apply here."
    echo "Falling back to mutation, which does not need the code to be absent."
    echo "run 3/3 (mutation): mutating the changed code…"
    # $WT already holds your change and your tests, and the suite passed there —
    # run 3 above put it in exactly that state before this branch was reached.
    ( cd "$WT" && eval "$MUTCMD" ) >"$WT/.mut-out" 2>&1
    mut_rc=$?
    if [[ $mut_rc -eq 0 ]]; then
      CRITERIA_RAN="$(_criteria_from_reports "$WT")"
      _receipt PROVED_BY_MUTATION mutation
      echo
      echo "PROVED BY MUTATION — the tests kill the mutants your repo's threshold requires."
      echo "The three-run proof does not apply to a purely additive change; this answers"
      echo "the same question (would the tests notice this being wrong?) without needing"
      echo "the code to be absent."
      [[ -n "$CRITERIA_RAN" ]] && echo "criteria covered by passing tests: $CRITERIA_RAN"
      exit 0
    fi
    _receipt NOT_PROVED
    echo
    echo "NOT PROVED — mutants survived (exit $mut_rc)."
    echo "Tests exist and pass, but they do not notice the change being wrong."
    echo
    echo "command: $MUTCMD"
    echo "--- last 25 lines ---"; tail -25 "$WT/.mut-out" 2>/dev/null
    exit 1
  fi

  # NOT the same finding as "the tests passed without the change", and it must not
  # produce the same result. That one says the tests are weak and is the author's
  # to fix. This one says the question cannot be asked here, which is a property
  # of additive code and not a defect. Reporting both as NOT_PROVED made a new
  # class or a new endpoint indistinguishable from a vacuous test, and left the
  # author with no exit but a bypass - which records less than this does.
  CRITERIA_RAN="$(_criteria_from_reports "$WT")"
  _receipt NOT_APPLICABLE not-applicable
  echo
  echo "NOT APPLICABLE — the base run failed to BUILD, not to assert (exit $rc)."
  echo "Your tests reference code the change introduces, so they cannot compile"
  echo "without it. That shows the tests depend on the change; it does not show"
  echo "they would notice the change being WRONG."
  echo
  echo "This is recorded, not waived. The receipt carries method=not-applicable,"
  echo "which is the weakest of the three and says so to anyone reading the branch."
  echo
  echo "To make the claim a strong one:"
  echo "  1. If the change extends existing behaviour, exercise it through an"
  echo "     interface that exists at base and assert on an observable output."
  echo "     That earns the three-run proof, which is the strongest evidence here."
  echo "  2. If the change is PURELY ADDITIVE — a new API, a new control — then"
  echo "     no such interface exists and this proof cannot apply, however the"
  echo "     test is written. Pin a mutation command in"
  echo "     .claude/exloom-mutation-command (committed) that exits 0 when your"
  echo "     threshold is met, and re-run: PIT, Stryker, mutmut, go-mutesting."
  echo "     Mutation is slow, so it is a repo's choice and not a requirement."
  echo
  echo "--- last 25 lines ---"; tail -25 "$WT/.exloom-out" 2>/dev/null
  exit 0
fi


if [[ $rc -ne 0 ]]; then
  # Read from the run-3 worktree, which holds your change and your tests and
  # passed, then drop anything that also passed at base — see CRITERIA_BASE_OK.
  CRITERIA_RAN="$(_criteria_from_reports "$WT")"
  CRITERIA_UNPROVED=""
  if [[ -n "$CRITERIA_RAN" ]]; then
    for _c in $CRITERIA_RAN; do
      case " $CRITERIA_BASE_OK " in
        *" $_c "*) CRITERIA_UNPROVED="${CRITERIA_UNPROVED} ${_c}" ;;
        *) CRITERIA_PROVED="${CRITERIA_PROVED:-} ${_c}" ;;
      esac
    done
    CRITERIA_RAN="$(printf '%s' "${CRITERIA_PROVED:-}" | tr -s ' ' | sed 's/^ //;s/ $//')"
    CRITERIA_UNPROVED="$(printf '%s' "$CRITERIA_UNPROVED" | tr -s ' ' | sed 's/^ //;s/ $//')"
    # criterion=test=fails-without-the-change, for the evidence report's matrix.
    MATRIX=""
    while IFS=$'\t' read -r _c _t; do
      [[ -n "$_c" ]] || continue
      case " $CRITERIA_BASE_OK " in *" $_c "*) _f=no ;; *) _f=yes ;; esac
      MATRIX="${MATRIX:+${MATRIX};}${_c}=${_t}=${_f}"
    done < <(_criteria_from_reports "$WT" pairs)
  fi
  _receipt PROVED
  echo
  echo "PROVED — without the source change, the tests fail (exit $rc)."
  echo "The tests notice this change. That is the property; it is not a guarantee they assert the RIGHT thing."
  if [[ -n "$CRITERIA_RAN" ]]; then
    echo
    echo "criteria PROVED (their tests pass with the change and not without it):"
    printf '  %s\n' $CRITERIA_RAN
  fi
  if [[ -n "$CRITERIA_UNPROVED" ]]; then
    echo
    echo "criteria CLAIMED but not proved — these tests pass against the BASE source,"
    echo "so they do not notice the change whatever their name says. A ref in a test"
    echo "name is a claim; this is the check on it."
    printf '  %s\n' $CRITERIA_UNPROVED
  fi
  if [[ -z "$CRITERIA_RAN$CRITERIA_UNPROVED" ]] && grep -rqsE 'F-?[0-9]+[/_]R-?[0-9]+[/_]AC-?[0-9]+' "$WT" --exclude-dir=.git --exclude-dir=docs --exclude-dir=.claude; then
    echo
    echo "criteria: tests name criterion refs, but the run wrote no JUnit report, so none could be"
    echo "counted. Pin a test command that writes one; /exloom-setup lists them."
  fi
  exit 0
fi
_receipt NOT_PROVED

echo
echo "NOT PROVED — the tests PASS without the source change (exit 0)."
echo
echo "What clears it:"
echo "  1. strengthen the assertions until a test fails without the change;"
echo "  2. make the runner actually run them (not cached, UP-TO-DATE or filtered out) — check the tail below;"
echo "  3. for purely additive code, commit a mutation command in .claude/exloom-mutation-command and re-run."
echo
echo "--- last 25 lines of the run ---"
tail -25 "$WT/.exloom-out" 2>/dev/null
exit 1
