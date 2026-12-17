#!/usr/bin/env bash
# test-exloom-gate.sh — behavioural tests for exloom's review gate.
# Usage: bash scripts/test-all.sh (this file run directly hands off to it)
# Exits 0 if every case behaves as specified, 1 otherwise.
#
# Covers the two checks the gate does NOT take the author's word on:
#   1. the tier, derived from the diff rather than declared, and
#   2. reviewer verdict receipts, written by a hook on a real dispatch and
#      unwritable by hand.
# Everything else in the checklist is self-attested and can only be checked for
# presence; these two are what separate review from self-certification, so they
# are tested by running them, never by reading them.
#
# The fixture is a throwaway git repo under $TMPDIR — nothing touches this repo.

set -u

# Run whole and serially this file takes over ten minutes; test-all.sh runs its
# sections in parallel, from copies under another name, so this never loops.
[[ "${0##*/}" == test-exloom-gate.sh ]] && exec bash "$(dirname "$0")/test-all.sh" "$@"

# The hooks honour EXLOOM_REVIEW_SKIP unconditionally, so a developer who has the
# bypass set in their session sees ten phantom failures here and no indication
# why. The suite tests what the gate does when it is ON; the bypass is tested by
# setting it deliberately, never by inheriting it.
unset EXLOOM_REVIEW_SKIP
export EXLOOM_VERBOSE=1

LIB="plugins/exloom/hooks/lib.sh"
HOOKS="plugins/exloom/hooks"

if [[ ! -f "$LIB" ]]; then
  echo "FAIL: run this from the repository root (no $LIB)"
  exit 1
fi

LIB_ABS="$(cd "$(dirname "$LIB")" && pwd)/$(basename "$LIB")"
HOOKS_ABS="$(cd "$HOOKS" && pwd)"
WORK="${TMPDIR:-/tmp}/exloom-gate-fixture.$$"
# Scratch root for the per-section throwaway repos. Declared here rather than in
# a section, because most sections build one.
REG="${TMPDIR:-/tmp}/exloom-gate-repos.$$"
mkdir -p "$REG"

# A minimal gate-enabled repo on a feature branch. Named `feat/plan` regardless
# of the argument — several sections hardcode that path.
subrepo() {   # subrepo <name> [noorigin]
  local d="$REG/$1"; rm -rf "$d"; mkdir -p "$d"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null
  git config user.email t@e.com; git config user.name t
  mkdir -p .claude src docs/plans
  : > .claude/exloom-gate.enabled
  printf 'x\n' > src/base.txt
  git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
  [[ "${2:-withorigin}" == "withorigin" ]] && git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b feat/plan
}

obrepo() {   # obrepo <name> — a repo in per-branch mode: no committed gate switch
  subrepo "$1" || return 1
  git checkout -q main
  rm -f .claude/exloom-gate.enabled
  git add -A >/dev/null 2>&1; git commit -qm "chore: no repo-wide gate" >/dev/null 2>&1
  git update-ref refs/remotes/origin/main HEAD
  git checkout -q -B feat/plan
}
optin() {   # optin [branch] — commit the branch's checklist: the user's yes
  local b="${1:-$(git rev-parse --abbrev-ref HEAD)}"
  mkdir -p ".claude/reviews/$(dirname "$b")"
  printf '# checklist\n\n**Lane:** standard\n\n## Rulings\n\nnone\n' > ".claude/reviews/$b.md"
  git add -A >/dev/null 2>&1; git commit -qm "chore: review checklist" >/dev/null 2>&1
}
pchoose() {   # pchoose <checklist> <work-type|quick-fix> <answer> — a person's answer, as record-person-input.sh logs it
  local v; v="$(exloom_verdict_dir "$1")"; mkdir -p "$v"
  [[ -n "$(exloom_branch_identity HEAD)" ]] || git commit -q --allow-empty -m "branch start" >/dev/null 2>&1
  printf '{"check":"person-choice","key":"%s","answer":"%s","at":"t","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' "$2" "$3" >> "$v/person-input.jsonl"
}
# Receipts reach the gate the way production writes them: through
# record-verdict.sh, which the reviewer itself runs. The harness plays the
# reviewer here — it reads the report a reviewer would have written and states
# the same facts through that script. Hand-writing receipt lines would show the
# gate a shape nothing produces, and drift between the two would be invisible.
rv_report() {   # rv_report <agent> <report-text> [extra record-verdict args...]
  local agent="$1" rep="$2"; shift 2
  local v r f
  v="$(printf '%s\n' "$rep" | tr -d '*_`#>' | sed -e 's/^[[:space:]-]*//' \
       | sed -n 's/^VERDICT:[[:space:]]*\([A-Za-z][A-Za-z]*\).*/\1/p' \
       | tail -1 | tr '[:lower:]' '[:upper:]')"
  case "$v" in APPROVED|REJECTED) ;; *) return 0 ;; esac
  r="$(printf '%s\n' "$rep" | tr -d '*_`#>' | sed -e 's/^[[:space:]-]*//' \
       | sed -n 's/^ROUND NEEDED AFTER FIX:[[:space:]]*\([A-Za-z]*\).*/\1/p' \
       | tail -1 | tr '[:lower:]' '[:upper:]')"
  case "$r" in YES|NO) ;; *) r="NO" ;; esac
  local clean task from; local -a stated=()
  clean="$(printf '%s\n' "$rep" | tr -d '*_`#>' | sed -e 's/^[[:space:]-]*//')"
  task="$(printf '%s\n' "$clean" | sed -n 's/^MODE:[[:space:]]*TASK[[:space:]]*\([A-Za-z0-9.-]*\).*/\1/p' | tail -1)"
  from="$(printf '%s\n' "$clean" | sed -n 's/^MODE:[[:space:]]*VERIFY[[:space:]]*\([0-9a-fA-F]\{7,40\}\)\.\..*/\1/p' | tail -1)"
  [[ -n "$task" ]] && stated+=(--task "$task")
  [[ -n "$from" ]] && stated+=(--mode verify --from "$from")
  f="${REG}/.rvfind"
  printf '%s\n' "$rep" | awk '
    /^[[:space:]]*#/ {
      h = tolower($0); sev = ""; scope = "IN-SCOPE"; skip = 0; prev = 0
      if (h ~ /previous findings/)                         { prev = 1; sev = "PREV" }
      else if (h ~ /non-blocking|advisory|minor|[ (]low/)  sev = "LOW"
      else if (h ~ /critical|blocking|[ (]high/)           sev = "HIGH"
      else if (h ~ /important|medium|spec/)                sev = "MED"
      if (h ~ /pre-existing/) { scope = "PRE-EXISTING"; if (sev == "") sev = "MED" }
      if (h ~ /nothing to flag|clean|tools run|meta-notes|honest caveat/) skip = 1
      next
    }
    skip || sev == "" { next }
    $0 !~ /^[[:space:]]*[-*]/ { next }
    {
      line = $0; low = tolower(line)
      if (prev && low !~ /addressed/) next
      if (match(line, /[A-Za-z0-9_.\/-]+\.[A-Za-z0-9]+:[0-9]+/)) {
        cite = substr(line, RSTART, RLENGTH)
        why = substr(line, RSTART + RLENGTH)
        gsub(/^[^A-Za-z0-9]+/, "", why)
        sc = scope; sv = sev
        if (low ~ /pre-existing/) sc = "PRE-EXISTING"
        if (low ~ /(not|partially) addressed/) { sv = "PREV"; sc = "PREV" }
        else if (low ~ /addressed/)            { sv = "MED";  sc = "ADDRESSED" }
        printf "%s\t%s\t%s\t%s\n", sv, sc, cite, why
      }
    }' > "$f.raw"
  # A reviewer restating an earlier finding as still open knows what it was.
  local fj=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).verdicts/${agent}.findings.jsonl"
  local sv sc ci why was
  : > "$f"
  while IFS=$'\t' read -r sv sc ci why; do
    if [[ "$sv" == PREV ]]; then
      was="$(grep -F "\"cite\":\"${ci}\"" "$fj" 2>/dev/null | grep -vF '"scope":"ADDRESSED"' | tail -1)"
      sv="$(printf '%s' "$was" | sed -n 's/.*"severity":"\([A-Z]*\)".*/\1/p')"; sv="${sv:-HIGH}"
      sc="IN-SCOPE"; [[ "$was" == *'"scope":"PRE-EXISTING"'* ]] && sc="PRE-EXISTING"
    fi
    printf '%s\t%s\t%s\t%s\n' "$sv" "$sc" "$ci" "$why" >> "$f"
  done < "$f.raw"
  bash "$HOOKS_ABS/../scripts/record-verdict.sh" --agent "$agent" --verdict "$v" \
    --round-needed "$r" --head "$(git rev-parse HEAD)" --findings "$f" "${stated[@]}" "$@" >/dev/null 2>&1
}

# The hook no longer reads reports — the reviewer writes its own receipt — but
# these fixtures still build the payload a harness sends. The shim routes it:
# a payload carrying a report becomes the facts the reviewer would state, and a
# payload that is only a dispatch still goes to the hook, which logs launches.
rv_shim() {
  local payload agent rep
  payload="$(cat)"
  rep="$(printf '%s' "$payload" | python3 -c '
import json,sys
def flat(v):
    if isinstance(v,str): return v
    if isinstance(v,list): return "\n".join(flat(x) for x in v)
    if isinstance(v,dict):
        if isinstance(v.get("text"),str): return v["text"]
        return "\n".join(flat(v.get(k,"")) for k in ("content","output","text"))
    return ""
try:
    d=json.load(sys.stdin)
except Exception:
    print(""); raise SystemExit
out=[]
for k in ("tool_output","tool_response","tool_result","response","last_assistant_message"):
    if k in d: out.append(flat(d[k]))
print("\n".join(out))' 2>/dev/null)"
  if printf '%s\n' "$rep" | tr -d '*_`#>' | sed -e 's/^[[:space:]-]*//' | grep -qE '^VERDICT:[[:space:]]*[A-Za-z]'; then
    agent="$(printf '%s' "$payload" | python3 -c '
import json,sys
try: d=json.load(sys.stdin)
except Exception: d={}
a=d.get("agent_type") or (d.get("tool_input") or {}).get("subagent_type") or ""
print(a)' 2>/dev/null)"
    [[ -n "$agent" ]] || return 0
    local ptask; local -a extra=()
    ptask="$(printf '%s' "$payload" | python3 -c '
import json,re,sys
try: d=json.load(sys.stdin)
except Exception: d={}
p=((d.get("tool_input") or {}).get("prompt") or "").split("\n")[0]
m=re.match(r"(Review|Verify fixes for) task\s*([A-Za-z0-9.-]*)",p)
print(m.group(2) if m else "")' 2>/dev/null)"
    [[ -n "$ptask" ]] && extra=(--task "$ptask")
    rv_report "${agent#exloom:}" "$rep" "${extra[@]}"
    return 0
  fi
  printf '%s' "$payload" | bash "$HOOKS_ABS/record-reviewer-verdict.sh"
}

active() { exloom_gate_active "${1:-$(git rev-parse --abbrev-ref HEAD)}" && echo on || echo off; }

PASS=0; FAIL=0
ok() {
  if [[ "$2" == "$3" ]]; then
    echo "  PASS  $1"
    PASS=$((PASS + 1))
  else
    echo "  FAIL  $1 — got '$2', want '$3'"
    FAIL=$((FAIL + 1))
  fi
}

cleanup() { cd / 2>/dev/null; rm -rf "$WORK" "$REG"; }
trap cleanup EXIT

# ---------- fixture ----------
rm -rf "$WORK"; mkdir -p "$WORK"; cd "$WORK" || exit 1
git init -q -b main . 2>/dev/null
git config user.email test@example.com
git config user.name "exloom test"
mkdir -p .claude src
: > .claude/exloom-gate.enabled
printf 'x\n' > src/base.txt
git add -A; git commit -qm base
# The derivation needs a fork point; a local ref stands in for a real remote.
git update-ref refs/remotes/origin/main HEAD
git checkout -q -b feat/x

# shellcheck source=/dev/null
. "$LIB_ABS"

section() { echo "== $1 =="; }
PRVS="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/prove-change-is-tested.sh"
istest() {   # istest <path> -> test|source, using the script's own function
  bash -c 'set -u; '"$(sed -n '/^is_test() {/,/^}/p' "$PRVS")"'
    is_test "$1" && echo test || echo source' _ "$1"
}
sp() {   # sp <path> -> derived tier for a branch changing only that path
  git checkout -q -B "t/$RANDOM" main
  mkdir -p "$(dirname "$1")"; printf 'x\n' > "$1"; git add -A >/dev/null 2>&1; git commit -qm p >/dev/null 2>&1
  exloom_derive_tier HEAD 2>/dev/null
}

deny() { printf '%s' "$1" | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1; echo $?; }

PROVE="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/prove-change-is-tested.sh"

proofrepo() {   # proofrepo <name> <base-test-body> <base-src-body>
  local d="$REG/$1"; rm -rf "$d"; mkdir -p "$d/src" "$d/tests" "$d/.claude"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null
  git config user.email t@e.com; git config user.name t
  # The gate marker and a feature branch are REQUIRED, not decoration:
  # prove-change-is-tested.sh returns before writing a receipt when either is
  # missing. Without them a fixture asserts exit codes on a path where the
  # receipt-minting branch is dead code — and a fixture that never reaches the
  # code it names is worse than none, because it reports green.
  : > .claude/exloom-gate.enabled
  : > .claude/exloom-proof.enabled
  printf 'bash tests/calc_test.sh\n' > .claude/exloom-test-command
  printf '%s\n' "$3" > src/calc.sh
  printf '%s\n' "$2" > tests/calc_test.sh
  git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
  git checkout -q -b feat/proof 2>/dev/null
  # Sets a global rather than echoing: `$(proofrepo ...)` would run the whole
  # function in a subshell and its `cd` would not survive, so the fixture files
  # would land in the wrong directory.
  BASESHA="$(git rev-parse HEAD)"
}
prove() { bash "$PROVE" --base "$1" >/dev/null 2>&1; echo $?; }
# The exit code is the smaller half of the contract. What the gate actually reads
# is the receipt, so assert on that too — an exit code alone cannot distinguish
# "proved" from "wrote nothing and happened to return 0".
proofres() { sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p' \
               ".claude/reviews/feat/proof.verdicts/proof.json" 2>/dev/null | tail -1; }

section "tier derivation (declared tier cannot go below this)"

printf 'a\n' > README.md; git add -A; git commit -qm docs
ok "docs-only -> 0" "$(exloom_derive_tier HEAD)" "0"

printf 'a\n' > src/one.go; git add -A; git commit -qm one
ok "one small code file -> 1" "$(exloom_derive_tier HEAD)" "1"

printf 'a\n' > src/two.go; printf 'a\n' > src/three.go; printf 'a\n' > src/four.go
git add -A; git commit -qm more
ok "four code files and a README stay below the blast radius" "$(exloom_derive_tier HEAD)" "1"
printf 'a\n' > src/five.go; git add -A; git commit -qm fifth
ok "five-file blast radius -> 2" "$(exloom_derive_tier HEAD)" "2"

mkdir -p api; printf 'a\n' > api/user_controller.go; git add -A; git commit -qm ctrl
ok "controller / API surface -> 2" "$(exloom_derive_tier HEAD)" "2"

mkdir -p src/auth; printf 'a\n' > src/auth/login.go; git add -A; git commit -qm auth
ok "auth path -> 3" "$(exloom_derive_tier HEAD)" "3"

mkdir -p db/changelog; printf 'a\n' > db/changelog/001.sql; git add -A; git commit -qm mig
ok "migration -> 3" "$(exloom_derive_tier HEAD)" "3"

# A markdown file living under an auth/ path must not score Tier 3 on the path
# match — docs-only is checked first, deliberately.
git checkout -q -b docs/under-auth main
mkdir -p src/auth; printf 'z\n' > src/auth/NOTES.md; git add -A; git commit -qm notes
ok "markdown under auth/ -> 0, not 3" "$(exloom_derive_tier HEAD)" "0"
git checkout -q feat/x

# `auth` must match as a WORD, not a substring. A bare substring match puts any
# path containing `authoring` or `author` at Tier 3 — and the tier has no escape
# hatch, so the gate becomes unsatisfiable for a docs change.
git checkout -q -b docs/authoring main
mkdir -p skills/authoring-claude-md
printf 'z
' > skills/authoring-claude-md/SKILL.md
printf 'z
' > skills/authoring-claude-md/notes.md
git add -A; git commit -qm authoring
ok "'authoring' path -> 0, not a false Tier 3" "$(exloom_derive_tier HEAD)" "0"

git checkout -q -b feat/realauth main
mkdir -p src/auth; printf 'a
' > src/auth/login.go; git add -A; git commit -qm realauth
ok "a real auth/ path -> 3" "$(exloom_derive_tier HEAD)" "3"

git checkout -q -b feat/authz main
printf 'a
' > src/authz.go; git add -A; git commit -qm authz
ok "authz -> 3" "$(exloom_derive_tier HEAD)" "3"
git checkout -q feat/x

section "verdict receipts (dispatch is recorded, not claimed)"

CHECK=".claude/reviews/feat/x.md"
mkdir -p "$(dirname "$CHECK")"
VD="$(exloom_verdict_dir "$CHECK")"
ok "receipt dir derived from checklist path" "$VD" ".claude/reviews/feat/x.verdicts"
ok "tier 2 reviewer set" "$(exloom_required_reviewers 2)" \
   "l1-reviewer adversarial-reviewer"

REVIEWED="$(git rev-parse HEAD)"
exloom_check_verdicts "$CHECK" 1 HEAD "$REVIEWED" "test" 2>/dev/null
ok "no receipt -> blocked" "$?" "2"

mkdir -p "$VD"
# A receipt with no verdict records a LAUNCH. It says a reviewer started, never
# what it concluded, and "we do not know what it concluded" is not approval.
printf '{"agent":"l1-reviewer","head":"%s","at":"now","session":"s"}\n' "$REVIEWED" > "$VD/l1-reviewer.json"
git add -A; git commit -qm receipt
exloom_check_verdicts "$CHECK" 1 HEAD "$REVIEWED" "test" 2>/dev/null
ok "a receipt with no verdict -> blocked" "$?" "2"

printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","at":"now","session":"s"}\n' "$REVIEWED" > "$VD/l1-reviewer.json"
git add -A; git commit -qm verdict
exloom_check_verdicts "$CHECK" 1 HEAD "$REVIEWED" "test" 2>/dev/null
ok "receipt with a verdict covering the reviewed commit -> allowed" "$?" "0"

exloom_check_verdicts "$CHECK" 2 HEAD "$REVIEWED" "test" 2>/dev/null
ok "tier 2 with only the L1 receipt -> blocked" "$?" "2"

# A checklist-only commit must not invalidate a real review...
printf 'note\n' >> "$CHECK"; git add -A; git commit -qm checklist-only-commit
exloom_check_verdicts "$CHECK" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null
ok "checklist-only commit after review -> still allowed" "$?" "0"

# ...but a code commit must.
printf 'changed\n' > src/one.go; git add -A; git commit -qm codechange
exloom_check_verdicts "$CHECK" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null
ok "code commit after review -> blocked" "$?" "2"

# A task review never stands in for the branch's own L1 review.
git checkout -q -b feat/onetask
OTC=".claude/reviews/feat/onetask.md"; OTD="$(exloom_verdict_dir "$OTC")"; mkdir -p "$OTD" docs
printf '# Plan\n\n### Task 1: do it\n' > docs/plan.md
printf '# c\n**Plan:** docs/plan.md\n' > "$OTC"
printf 'one task\n' > src/one.go; git add -A; git commit -qm onetask
OTH="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"1","at":"2026-01-01T00:00:00Z"}\n' "$OTH" > "$OTD/l1-reviewer.tasks.json"
git add -A; git commit -qm taskreceipt
exloom_check_verdicts "$OTC" 1 HEAD "$OTH" "test" 2>/dev/null
ok "a one-task plan's task review does not stand for the branch review" "$?" "2"
printf 'more\n' >> src/one.go; git add -A; git commit -qm more
exloom_check_verdicts "$OTC" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null
ok "...but not once more code lands after it" "$?" "2"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES","at":"2026-01-02T00:00:00Z"}\n' "$OTH" > "$OTD/l1-reviewer.json"
git add -A; git commit -qm finalrej
exloom_check_verdicts "$OTC" 1 HEAD "$OTH" "test" 2>/dev/null
ok "...nor over a later final rejection" "$?" "2"
printf '\nnote\n' >> "$OTC"; git add -A; git commit -qm checklistonly; OTN="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"1","at":"2026-01-03T00:00:00Z"}\n' "$OTN" >> "$OTD/l1-reviewer.tasks.json"
git add -A; git commit -qm laterTaskApproval
exloom_check_verdicts "$OTC" 1 HEAD "$OTN" "test" 2>/dev/null
ok "...nor when a task review approved after the branch review rejected" "$?" "2"
head -1 "$OTD/l1-reviewer.tasks.json" > "$OTD/t.tmp"; mv "$OTD/t.tmp" "$OTD/l1-reviewer.tasks.json"; sed -i '/^note$/d' "$OTC"
: > "$OTD/l1-reviewer.json"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"2","at":"2026-01-01T00:00:00Z"}\n' "$OTH" > "$OTD/l1-reviewer.tasks.json"
git add -A; git commit -qm othertask
exloom_check_verdicts "$OTC" 1 HEAD "$OTH" "test" 2>/dev/null
ok "...nor a receipt for a task the plan no longer has" "$?" "2"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"1","at":"2026-01-01T00:00:00Z"}\n' "$OTH" >> "$OTD/l1-reviewer.tasks.json"
git add -A; git commit -qm cutplan
exloom_check_verdicts "$OTC" 1 HEAD "$OTH" "test" 2>/dev/null
ok "...nor receipts from a plan that had more tasks" "$?" "2"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"1","at":"2026-01-01T00:00:00Z"}\n' "$OTH" > "$OTD/l1-reviewer.tasks.json"
printf '# c\n**Plan:** none\n' > "$OTC"; git add -A; git commit -qm noplan
exloom_check_verdicts "$OTC" 1 HEAD "$OTH" "test" 2>/dev/null
ok "without a plan, the task receipt does not count" "$?" "2"
printf '# c\n**Plan:** docs/plan.md\n' > "$OTC"
printf '# Plan\n\n### Task 1: a\n### Task 2: b\n' > docs/plan.md; git add -A; git commit -qm twotask
exloom_check_verdicts "$OTC" 1 HEAD "$OTH" "test" 2>/dev/null
ok "a two-task plan still needs the final review" "$?" "2"
{ printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"1","at":"2026-01-01T00:00:00Z"}\n' "$OTH"
  printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"2","at":"2026-01-01T00:01:00Z"}\n' "$OTH"; } > "$OTD/l1-reviewer.tasks.json"
printf '{"agent":"adversarial-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","at":"2026-01-01T00:02:00Z"}\n' "$OTH" > "$OTD/adversarial-reviewer.json"
git add -A; git commit -qm bothtasks
exloom_check_verdicts "$OTC" 1 HEAD "$OTH" "test" 2>/dev/null
ok "...at Tier 1, even with every task approved" "$?" "2"
exloom_check_verdicts "$OTC" 2 HEAD "$OTH" "test" 2>/dev/null
ok "...nor at Tier 2 with every task and the adversarial review approved" "$?" "2"
OTTIP="$(git rev-parse HEAD)"; mkdir -p src/api; printf 'r\n' > src/api/routes.go; git add -A; git commit -qm apisurface
ok "the API file makes the fixture Tier 2" "$(exloom_derive_tier HEAD)" "2"
printf '{"agent":"adversarial-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","at":"2026-01-01T00:05:00Z"}\n' "$(git rev-parse HEAD)" > "$OTD/adversarial-reviewer.json"
git add -A; git commit -qm advattip
exloom_render_report feat/onetask >/dev/null 2>&1
ok "...and the reviewers table does not credit the task reviews" \
   "$(grep -c '^| l1-reviewer | APPROVED' "$OTC")" "0"
git checkout -q -- "$OTC"; git reset -q --hard "$OTTIP"
printf 'later\n' > src/later.go; git add -A; git commit -qm latercode; OTL="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","task":"2","at":"2026-01-01T00:06:00Z"}\n' "$OTL" >> "$OTD/l1-reviewer.tasks.json"
git add -A; git commit -qm task2later
exloom_check_verdicts "$OTC" 2 HEAD "$OTL" "test" 2>/dev/null
ok "...not when the adversarial review approved code older than what ships" "$?" "2"
printf '{"agent":"adversarial-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","at":"2026-01-01T00:07:00Z"}\n' "$OTL" > "$OTD/adversarial-reviewer.json"
git add -A; git commit -qm advlater
exloom_check_verdicts "$OTC" 2 HEAD "$OTL" "test" 2>/dev/null
ok "...nor once it approved the shipped code" "$?" "2"
sed -i "s/\"head\":\"${OTH}\"\(.*\"task\":\"1\"\)/\"head\":\"0123456789abcdef0123456789abcdef01234567\"\1/" "$OTD/l1-reviewer.tasks.json"
git add -A; git commit -qm bogustask1
exloom_check_verdicts "$OTC" 2 HEAD "$OTL" "test" 2>/dev/null
ok "...but not when a task review names a commit outside this history" "$?" "2"
git reset -q --hard "$OTTIP"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES","task":"1","at":"2026-01-01T00:03:00Z"}\n' "$OTH" >> "$OTD/l1-reviewer.tasks.json"
git add -A; git commit -qm task1rej
exloom_check_verdicts "$OTC" 2 HEAD "$OTH" "test" 2>/dev/null
ok "...but not when a task's last review rejected it" "$?" "2"
printf '# Plan\n\n### Task 1: a\n### Task 2: b\n### Task 3: c\n' > docs/plan.md
head -2 "$OTD/l1-reviewer.tasks.json" > "$OTD/l1.tmp"; mv "$OTD/l1.tmp" "$OTD/l1-reviewer.tasks.json"; git add -A; git commit -qm threetask
exloom_check_verdicts "$OTC" 2 HEAD "$OTH" "test" 2>/dev/null
ok "...nor when a task has no review" "$?" "2"
git checkout -q feat/x

# Receipts are read from the ref, so an uncommitted one does not exist.
git checkout -q -b feat/y main
C2=".claude/reviews/feat/y.md"; mkdir -p "$(dirname "$C2")"
V2="$(exloom_verdict_dir "$C2")"; mkdir -p "$V2"
printf 'a\n' > src/y.go; git add src/y.go; git commit -qm y
R2="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","head":"%s"}\n' "$R2" > "$V2/l1-reviewer.json"
exloom_check_verdicts "$C2" 1 HEAD "$R2" "test" 2>/dev/null
ok "uncommitted receipt -> blocked" "$?" "2"
git checkout -q feat/x

section "staleness by change class (a typo fix must not demand another round)"

# Invalidating a review on ANY code change, combined with fixing findings,
# guarantees another round after every round — the loop has no terminating state.
# A comment or a test-name fix must therefore leave a review standing.
git checkout -q -b feat/class main
printf 'package x\nfunc F() int { return 1 }\n' > src/c.go
git add -A; git commit -qm base-code
CB="$(git rev-parse HEAD)"

printf 'package x\n// explains F\nfunc F() int { return 1 }\n' > src/c.go
git add -A; git commit -qm comment-only
ok "comment-only commit -> not behavioural" \
   "$(exloom_diff_is_behavioural "$CB" HEAD && echo yes || echo no)" "no"

printf 'package x\n// explains F\nfunc F() int { return 2 }\n' > src/c.go
git add -A; git commit -qm real-change
ok "changed return value -> behavioural" \
   "$(exloom_diff_is_behavioural "$CB" HEAD && echo yes || echo no)" "yes"

# Whitespace and blank lines alone are not behavioural either.
CB2="$(git rev-parse HEAD)"
printf 'package x\n\n// explains F\n\nfunc F() int {  return 2  }\n' > src/c.go
git add -A; git commit -qm whitespace
ok "whitespace/blank-line churn -> not behavioural" \
   "$(exloom_diff_is_behavioural "$CB2" HEAD && echo yes || echo no)" "no"

# ...but only where indentation is not syntax. Reading the blank-line case alone
# would pin "any change `git diff -w` cannot see" as the rule. In Python a
# de-indent moves a statement out of an `if` branch; in YAML it re-parents a key.
# Both are behavioural, both are invisible to -w, and both would otherwise leave
# a stale receipt valid over changed behaviour.
CB3="$(git rev-parse HEAD)"
printf 'def pay(o):\n    if o.ok:\n        charge(o)\n        refund(o)\n' > src/p.py
git add -A; git commit -qm pybase
CB3="$(git rev-parse HEAD)"
printf 'def pay(o):\n    if o.ok:\n        charge(o)\n    refund(o)\n' > src/p.py
git add -A; git commit -qm dedent
ok "python de-indent moves a call out of a branch -> behavioural" \
   "$(exloom_diff_is_behavioural "$CB3" HEAD && echo yes || echo no)" "yes"

printf 'security:\n  auth:\n    required: true\n' > src/cfg.yaml
git add -A; git commit -qm ybase
CB4="$(git rev-parse HEAD)"
printf 'security:\n  auth:\nrequired: true\n' > src/cfg.yaml
git add -A; git commit -qm renest
ok "yaml re-nest lifts a key out of its parent -> behavioural" \
   "$(exloom_diff_is_behavioural "$CB4" HEAD && echo yes || echo no)" "yes"

# A comment change that ALSO touches a code line is behavioural — the classifier
# is conservative, and being wrong here costs one review rather than shipping
# unreviewed code.
CB3="$(git rev-parse HEAD)"
printf 'package x\n\n// explains F better\n\nfunc F() int {  return 3  }\n' > src/c.go
git add -A; git commit -qm mixed
ok "comment + code together -> behavioural" \
   "$(exloom_diff_is_behavioural "$CB3" HEAD && echo yes || echo no)" "yes"

# End to end: a review stays valid across a comment-only commit.
CC=".claude/reviews/feat/class.md"; mkdir -p "$(dirname "$CC")"
CCD="$(exloom_verdict_dir "$CC")"; mkdir -p "$CCD"
RC="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED"}\n' "$RC" > "$CCD/l1-reviewer.json"
git add -A; git commit -qm receipt
exloom_check_verdicts "$CC" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null
ok "review valid at the reviewed commit" "$?" "0"

printf 'package x\n\n// a better sentence entirely\n\nfunc F() int {  return 3  }\n' > src/c.go
git add -A; git commit -qm doc-fix
exloom_check_verdicts "$CC" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null
ok "comment-only commit after review -> review still valid" "$?" "0"

printf 'package x\n\n// a better sentence entirely\n\nfunc F() int {  return 4  }\n' > src/c.go
git add -A; git commit -qm behaviour-fix
exloom_check_verdicts "$CC" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null
ok "behavioural commit after review -> review invalidated" "$?" "2"
git checkout -q feat/x

section "code-reviewer verdicts (a REJECTED review does not satisfy the gate)"

# A receipt states a conclusion or it states nothing. REJECTED and UNKNOWN both
# fail the gate, and a line with no verdict key at all records a launch rather
# than a review — none of the three is an approval.
git checkout -q -b feat/verd main
CV=".claude/reviews/feat/verd.md"; mkdir -p "$(dirname "$CV")"
CVD="$(exloom_verdict_dir "$CV")"; mkdir -p "$CVD"
printf 'a\n' > src/v.go; git add -A; git commit -qm v
RV="$(git rev-parse HEAD)"
# Receipts reach the consumer the way they do in production: minted by the
# PRODUCER from a reviewer report. Hand-writing them here would only ever show
# exloom_check_verdicts a shape record-reviewer-verdict.sh does not write, so
# drift between the two would be invisible — and the suite would be performing
# the exact forgery the gate exists to prevent.
mint() {   # mint <report-text>
  rm -f "$CVD/l1-reviewer.json"
  python3 -c "
import json,sys
print(json.dumps({'tool_name':'Task','session_id':'s',
  'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':'review the diff'},
  'tool_response':[{'type':'text','text':sys.argv[1]}]}))" "$1" \
    | rv_shim >/dev/null 2>&1
  git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1
}
# Only for receipts the CURRENT producer cannot write — an older on-disk shape.
# Anything the producer can emit must go through mint(), or the suite is testing
# a receipt shape that never reaches the gate in production.
put_legacy() { printf '%s\n' "$1" > "$CVD/l1-reviewer.json"; git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1; }
chk() { exloom_check_verdicts "$CV" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null; echo $?; }

mint 'No findings.

VERDICT: APPROVED'
ok "APPROVED code review -> allowed" "$(chk)" "0"

mint '## Critical
- src/v.go:1 — real defect

VERDICT: REJECTED (1 items)'
ok "REJECTED code review -> blocked" "$(chk)" "2"

# No verdict line at all: the parser records UNKNOWN rather than guessing, and a
# gate may not guess in the permissive direction.
mint 'I looked at the diff and it seems fine to me.'
ok "UNKNOWN code review -> blocked" "$(chk)" "2"

# The exact key set and order exloom 2.0.0 wrote. A simplified stand-in would
# pass while the real shape failed on a key the parser did not expect.
put_legacy "{\"agent\":\"l1-reviewer\",\"subagent_type\":\"exloom:l1-reviewer\",\"head\":\"$RV\",\"at\":\"2026-08-28T18:24:11Z\",\"session\":\"00000000-0000-0000-0000-000000000000\"}"
# Byte-for-byte an older shape, and it is not accepted. An exemption for these
# would admit receipts whose review outcome was never captured — refusing one
# costs a single re-dispatch, accepting one ships code nobody has been shown to
# have reviewed.
ok "legacy 2.0.0 receipt (no verdict key) -> blocked, not grandfathered" "$(chk)" "2"

# An APPROVED receipt from an EARLIER commit must not vouch for a REJECTED
# review of the current one. Verdict and commit are read from the same line.
OLD="$RV"
printf 'b\n' > src/v.go; git add -A; git commit -qm v2
NEW="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED"}\n{"agent":"l1-reviewer","head":"%s","verdict":"REJECTED"}\n' "$OLD" "$NEW" > "$CVD/l1-reviewer.json"
git add -A; git commit -qm r2
ok "old APPROVED does not vouch for a new REJECTED" "$(chk)" "2"
git checkout -q feat/x

section "a remedy the reviewer left open is not the author's to pick"

subrepo choices noorigin
CH=".claude/reviews/feat/ch.md"; mkdir -p "$(dirname "$CH")"
CHD="$(exloom_verdict_dir "$CH")"; mkdir -p "$CHD"
printf 'a
' > src/c.go
printf '**Tier:** 1
' > "$CH"
git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
cchk() { exloom_check_choices "$CH" HEAD "test" >/dev/null 2>&1; echo $?; }

ok "no choices recorded -> nothing to answer" "$(cchk)" "0"

printf '{"round":1,"agent":"adversarial-reviewer","cite":"src/c.go:12","options":"widen the read root :: refuse the combination","head":"h","at":"t"}
' > "$CHD/adversarial-reviewer.choices.jsonl"
git add -A >/dev/null 2>&1; git commit -qm rec >/dev/null 2>&1
ok "an unanswered choice blocks the push" "$(cchk)" "2"
ok "...and the block carries the reviewer's own options"    "$(exloom_check_choices "$CH" HEAD test 2>&1 >/dev/null | grep -c 'refuse the combination')" "1"

printf '**Tier:** 1

## Remedy choices
- src/c.go:12 - CHOSE: widen the read root
' > "$CH"
git add -A >/dev/null 2>&1; git commit -qm answer >/dev/null 2>&1
ok "a recorded answer clears it" "$(cchk)" "0"

# The answer has to name the cite it answers, or one decision would silently
# close every open choice on the branch.
printf '{"round":1,"agent":"l1-reviewer","cite":"src/other.go:4","options":"one :: two"}
' > "$CHD/l1-reviewer.choices.jsonl"
git add -A >/dev/null 2>&1; git commit -qm second >/dev/null 2>&1
ok "an answer to one cite does not answer another" "$(cchk)" "2"

# Uncommitted, like every other thing the gate reads.
printf '**Tier:** 1

## Remedy choices
- src/c.go:12 - CHOSE: widen the read root
- src/other.go:4 - CHOSE: one
' > "$CH"
ok "an uncommitted answer does not count" "$(cchk)" "2"
git add -A >/dev/null 2>&1; git commit -qm both >/dev/null 2>&1
ok "...and counts once committed" "$(cchk)" "0"

cd "$WORK" || exit 1

section "proof receipt (the tested-ness check cannot be skipped by forgetting)"

git checkout -q -b feat/proof main
CP=".claude/reviews/feat/proof.md"; mkdir -p "$(dirname "$CP")"
CPD="$(exloom_verdict_dir "$CP")"; mkdir -p "$CPD"
pchk() { exloom_check_proof "$CP" HEAD "$(git rev-parse HEAD)" "test" "${1:-1}" 2>/dev/null; echo $?; }

printf 'a\n' > src/p.go; git add -A; git commit -qm p
RP="$(git rev-parse HEAD)"
ok "the proof is required by default, and no receipt blocks" "$(pchk)" "2"
: > .claude/exloom-proof.disabled
ok "an untracked opt-out marker does not turn it off" "$(pchk)" "2"
git add -A; git commit -qm disable
ok "a committed opt-out marker turns it off" "$(pchk)" "0"
git rm -q .claude/exloom-proof.disabled; git commit -qm reenable

printf '{"check":"change-is-tested","result":"NOT_PROVED","head":"%s"}\n' "$RP" > "$CPD/proof.json"
git add -A; git commit -qm p2
ok "NOT_PROVED receipt -> blocked" "$(pchk)" "2"

printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$RP" > "$CPD/proof.json"
git add -A; git commit -qm p3
ok "PROVED receipt covering the commit -> allowed" "$(pchk)" "0"

# A build failure at base is not the same finding as a test that passed without
# the change, and must not produce the same outcome. The first says the question
# cannot be asked here - the tests reference code the branch introduces, so they
# do not compile without it. The second says the tests are weak. Collapsing them
# left an author with a new class or a new endpoint holding a blocking result
# they could not clear except by bypassing, which records less than this does.
printf '{"check":"change-is-tested","result":"NOT_APPLICABLE","method":"not-applicable","head":"%s"}
' "$RP" > "$CPD/proof.json"
git add -A; git commit -qm pna
ok "NOT_APPLICABLE receipt -> allowed at Tier 1" "$(pchk)" "0"
ok "...and at Tier 2" "$(pchk 2)" "0"
ok "...and at Tier 3" "$(pchk 3)" "0"
ok "...and says so rather than passing silently"    "$(exloom_check_proof "$CP" HEAD "$(git rev-parse HEAD)" test 2>&1 >/dev/null | grep -c 'NOT_APPLICABLE')" "1"

# The weak result is still bound to the commit. Accepting it must not also mean
# accepting it forever - that would make it a waiver rather than a record.
printf 'na
' > src/p.go; git add -A; git commit -qm pna2
ok "NOT_APPLICABLE goes stale on a code commit" "$(pchk)" "2"

# NOT_PROVED keeps its meaning: the tests ran at base and passed anyway.
printf '{"check":"change-is-tested","result":"NOT_PROVED","method":"three-run","head":"%s"}
' "$(git rev-parse HEAD)" > "$CPD/proof.json"
git add -A; git commit -qm pnp
ok "NOT_PROVED still blocks" "$(pchk)" "2"

printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}
' "$(git rev-parse HEAD)" > "$CPD/proof.json"
git add -A; git commit -qm pback

# A proof from before the last code change must not vouch for the new code.
printf 'b\n' > src/p.go; git add -A; git commit -qm p4
ok "PROVED receipt goes stale on a code commit" "$(pchk)" "2"

# An uncommitted receipt does not exist, same rule as reviewer receipts.
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$(git rev-parse HEAD)" > "$CPD/proof.json"
ok "uncommitted proof receipt -> blocked" "$(pchk)" "2"
git add -A; git commit -qm p5
ok "...and allowed once committed" "$(pchk)" "0"

# The proof receipt lives in the guarded directory, so it cannot be typed.
ok "hand-writing a proof receipt -> denied" \
  "$(printf '%s' '{"tool_name":"Write","tool_input":{"file_path":".claude/reviews/feat/proof.verdicts/proof.json"}}' | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1; echo $?)" "2"
git checkout -q feat/x

section "protect-verdicts hook (a receipt cannot be written by hand)"

ok "Write to a receipt -> denied" \
  "$(deny '{"tool_name":"Write","tool_input":{"file_path":".claude/reviews/feat/x.verdicts/l1-reviewer.json"}}')" "2"
ok "Edit of a receipt (absolute path) -> denied" \
  "$(deny '{"tool_name":"Edit","tool_input":{"file_path":"E:/x/.claude/reviews/b.verdicts/security-auditor.json"}}')" "2"
ok "shell redirect into a receipt -> denied" \
  "$(deny '{"tool_name":"Bash","tool_input":{"command":"echo {} > .claude/reviews/feat/x.verdicts/adversarial-reviewer.json"}}')" "2"
ok "rm of a receipt -> denied" \
  "$(deny '{"tool_name":"Bash","tool_input":{"command":"rm .claude/reviews/feat/x.verdicts/l1-reviewer.json"}}')" "2"
ok "an agent cannot write the person-input log" \
  "$(deny '{"tool_name":"Bash","tool_input":{"command":"echo {} >> .claude/reviews/feat/x.verdicts/person-input.jsonl"}}')" "2"
PIBACK="$(pwd)"; d="$REG/pinput"; rm -rf "$d"; mkdir -p "$d/.claude/reviews/feat" && cd "$d" && git init -q -b main . \
  && git config user.email t@e.com && git config user.name t && git commit -q --allow-empty -m base \
  && git update-ref refs/remotes/origin/main HEAD && git checkout -q -b feat/p && git commit -q --allow-empty -m start
apqi() {   # apqi <question> [extra input JSON]
  printf '{"questions":[{"question":"%s","multiSelect":false,"options":[{"label":"Approve"},{"label":"Change it"}]}]%s}' "$1" "${2:-}"
}
apq() {   # apq <question> <answer> [asked-question] — runs the dialog's Pre then Post hook
  local asked="${3:-$1}"
  printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$(apqi "$asked")" | bash "$HOOKS_ABS/record-person-input.sh"
  printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"%s":"%s"}}}' \
    "$(apqi "$asked")" "$1" "$2" | bash "$HOOKS_ABS/record-person-input.sh"
}
apq 'Approve spec docs/s.md?' Approve
ok "with no checklist naming a spec, the spec question logs nothing" "$(ls .claude/reviews/feat | grep -c verdicts)" "0"
mkdir -p docs; printf 'spec v1\n' > docs/s.md; printf '# c\n**Spec:** docs/s.md\n' > .claude/reviews/feat/p.md
printf '{"prompt":"yes, approved"}' | bash "$HOOKS_ABS/record-person-input.sh"
apq 'Approve spec docs/s.md?' Approve 'Proceed?'
apq 'Approve spec docs/s.md?' 'Change it'
printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$(apqi 'Approve spec docs/s.md?' ',"answers":{"Approve spec docs/s.md?":"Approve"}')" | bash "$HOOKS_ABS/record-person-input.sh"
printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"Approve spec docs/s.md?":"Approve"}}}' "$(apqi 'Approve spec docs/s.md?')" | bash "$HOOKS_ABS/record-person-input.sh"
printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$(apqi 'Approve spec docs/s.md?')" | bash "$HOOKS_ABS/record-person-input.sh"
printf 'spec swapped while the dialog was open\n' > docs/s.md
printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"Approve spec docs/s.md?":"Approve"}}}' "$(apqi 'Approve spec docs/s.md?')" | bash "$HOOKS_ABS/record-person-input.sh"
printf 'spec v1\n' > docs/s.md
ok "typed words, an answer to a question never asked, a pre-filled answer, a spec swapped mid-dialog, or any other answer are not an approval" "$(cat .claude/reviews/feat/p.verdicts/person-input.jsonl 2>/dev/null | grep -c .)" "0"
ok "...but not for any other question" \
   "$(printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$(apqi 'Proceed?')" | bash "$HOOKS_ABS/record-person-input.sh" | grep -c .)" "0"
apq 'Approve spec docs/s.md?' Approve >/dev/null
ok "Approve to the spec's own question logs the spec as it stood, and nothing typed" \
   "$(grep -c "\"spec\":\"$(exloom_spec_fingerprint < docs/s.md)\"" .claude/reviews/feat/p.verdicts/person-input.jsonl)" "1"
mkdir -p nopy; printf '#!/bin/sh\nexit 1\n' > nopy/python3; chmod +x nopy/python3
PATH="$PWD/nopy:$PATH" apq 'Approve spec docs/s.md?' Approve >/dev/null
ok "...and with no working python3, jq reads the dialog the same way" "$(grep -c . .claude/reviews/feat/p.verdicts/person-input.jsonl)" "2"
PATH="$PWD/nopy:$PATH" apq 'Approve spec docs/s.md?' Approve 'Proceed?'
ok "...including refusing a question never asked" "$(grep -c . .claude/reviews/feat/p.verdicts/person-input.jsonl)" "2"
CLAUDE_CODE_ENTRYPOINT=sdk-cli apq 'Approve spec docs/s.md?' Approve
ok "a headless or SDK session is not a person" "$(grep -c . .claude/reviews/feat/p.verdicts/person-input.jsonl)" "2"
chq() {   # chq <question> <answer> [pre-filled] — a dialog with one of exloom's choice questions
  local ti; ti="$(printf '{"questions":[{"question":"%s","multiSelect":false,"options":[{"label":"%s"}]}]%s}' "$1" "$2" "${3:-}")"
  printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$ti" | bash "$HOOKS_ABS/record-person-input.sh"
  printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"%s":"%s"}}}' "$ti" "$1" "$2" | bash "$HOOKS_ABS/record-person-input.sh"
}
PIL=.claude/reviews/feat/p.verdicts/person-input.jsonl
chq 'Work type for branch feat/p?' 'Bug fix'
ok "a person's work-type answer is recorded" "$(grep -c '"key":"work-type","answer":"Bug fix"' "$PIL")" "1"
chq 'Work type for branch feat/p?' 'Bug fix' ',"answers":{"Work type for branch feat/p?":"Bug fix"}'
chq 'Work type for branch other?' 'Bug fix'; chq 'Work type for branch feat/p?' 'Something else'
ok "...but not one the agent pre-filled, one for another branch, or an answer not offered" "$(grep -c '"key":"work-type"' "$PIL")" "1"
chq 'Quick fix for branch feat/p?' 'Yes'
ok "a person's quick-fix answer is recorded" "$(grep -c '"key":"quick-fix","answer":"Yes"' "$PIL")" "1"
ok "the lane follows that answer" "$(exloom_branch_lane .claude/reviews/feat/p.md HEAD 1 '**Lane:** standard')" "sprint"
ok "the work type follows the person's answer" "$(exloom_work_type .claude/reviews/feat/p.md HEAD 1)" "bug fix"
cd "$PIBACK"
ok "Write to the checklist -> allowed" \
  "$(deny '{"tool_name":"Write","tool_input":{"file_path":".claude/reviews/feat/x.md"}}')" "0"
ok "git add of receipts -> allowed" \
  "$(deny '{"tool_name":"Bash","tool_input":{"command":"git add .claude/reviews/feat/x.verdicts"}}')" "0"
ok "reading a receipt -> allowed" \
  "$(deny '{"tool_name":"Bash","tool_input":{"command":"cat .claude/reviews/feat/x.verdicts/l1-reviewer.json"}}')" "0"
ok "unrelated command -> allowed" \
  "$(deny '{"tool_name":"Bash","tool_input":{"command":"go test ./..."}}')" "0"

section "protection: state file and wholesale deletion"

# Guarding `.verdicts/` alone is not enough: `rm -rf .claude/reviews` and
# `git clean -fdx` name neither the directory nor the state file, and either one
# destroys every receipt, the round counter and the findings ledger.
ok "writing the review STATE file -> denied"   "$(deny '{"tool_name":"Write","tool_input":{"file_path":".claude/reviews/feat/x.state"}}')" "2"
ok "editing the CHECKLIST is still allowed"   "$(deny '{"tool_name":"Edit","tool_input":{"file_path":".claude/reviews/feat/x.md"}}')" "0"
ok "rm -rf of the reviews tree -> denied"   "$(deny '{"tool_name":"Bash","tool_input":{"command":"rm -rf .claude/reviews"}}')" "2"
ok "reading the state file -> allowed"   "$(deny '{"tool_name":"Bash","tool_input":{"command":"cat .claude/reviews/feat/x.state"}}')" "0"

section "remediation commands in block messages must actually run"

# Claude Code substitutes ${CLAUDE_PLUGIN_ROOT} in plugin.json and in command,
# agent and SKILL.md bodies only; never in hook output, other files, or the Bash
# environment, where a command built from it fails "No such file or directory".
#
# The pattern lives in a variable. Written inline it sits inside a nested
# single-quoted `$(...)`, where an escaped `\$` becomes a LITERAL BACKSLASH to
# ERE — a pattern that matches nothing and a guard that can never fail. This test
# asserts against a known violation below precisely so that cannot recur.
PLUGIN_ROOT_DIR="$(cd "$HOOKS_ABS/.." && pwd)"
CPR_RE='(bash|sh|cat|find|cp|\.)[[:space:]]+"?\$\{CLAUDE_PLUGIN_ROOT\}'

# The guard must FAIL on a real violation. A guard proven only against a clean
# tree is indistinguishable from one that matches nothing.
CPR_PROBE="$REG/cpr-probe"; mkdir -p "$CPR_PROBE"
printf 'bash "${CLAUDE_PLUGIN_ROOT}/scripts/prove-change-is-tested.sh"\n' > "$CPR_PROBE/violation.md"
ok "the guard actually matches a real \${CLAUDE_PLUGIN_ROOT} invocation" \
   "$(grep -rlE "$CPR_RE" "$CPR_PROBE" 2>/dev/null | wc -l | tr -d ' ')" "1"
# ...and must not fire on prose that merely names the variable, which several
# files legitimately do when explaining why it cannot be used.
printf 'The harness sets ${CLAUDE_PLUGIN_ROOT} in plugin.json only.\n' > "$CPR_PROBE/violation.md"
ok "...and does not fire on prose that merely names it" \
   "$(grep -rlE "$CPR_RE" "$CPR_PROBE" 2>/dev/null | wc -l | tr -d ' ')" "0"

ok "no unsubstituted file tells a session to run \${CLAUDE_PLUGIN_ROOT}" \
   "$(grep -rlE "$CPR_RE" "$PLUGIN_ROOT_DIR" 2>/dev/null \
      | grep -vE '\.claude-plugin/plugin\.json$|/(commands|agents)/[^/]*\.md$|/skills/[^/]*/SKILL\.md$' | wc -l | tr -d ' ')" "0"
# Counted against the manifest's own command lines rather than a fixed number,
# so registering a hook cannot pass by forgetting the variable.
ok "...while the manifest, where it IS interpolated, still uses it" \
   "$(grep -cE '\$\{CLAUDE_PLUGIN_ROOT\}' "$PLUGIN_ROOT_DIR/.claude-plugin/plugin.json" | head -1)" \
   "$(grep -cE '"command":' "$PLUGIN_ROOT_DIR/.claude-plugin/plugin.json" | head -1)"
ok "prove-change-is-tested.sh exists where the message points"   "$([[ -f "$HOOKS_ABS/../scripts/prove-change-is-tested.sh" ]] && echo yes || echo no)" "yes"

section "record-reviewer-verdict hook (a real dispatch writes one)"

git checkout -q -b feat/rec main
RVD=".claude/reviews/feat/rec.verdicts"
rm -rf "$RVD"
record() { printf '%s' "$1" | rv_shim >/dev/null 2>&1; }

record '{"tool_name":"Task","session_id":"s1","tool_input":{"subagent_type":"exloom:adversarial-reviewer"}}'
ok "reviewer dispatch -> receipt written" "$([[ -f "$RVD/adversarial-reviewer.json" ]] && echo yes || echo no)" "yes"
ok "receipt names the dispatched-at commit" \
   "$(grep -c "$(git rev-parse HEAD)" "$RVD/adversarial-reviewer.json" 2>/dev/null | head -1)" "1"

record '{"tool_name":"Task","session_id":"s","tool_input":{"subagent_type":"general-purpose"}}'
ok "general-purpose agent -> no receipt" "$(ls "$RVD" | wc -l | tr -d ' ')" "1"

record '{"tool_name":"Task","session_id":"s","tool_input":{"subagent_type":"l1-reviewer"}}'
ok "an unprefixed reviewer name writes no receipt" "$([[ -f "$RVD/l1-reviewer.json" ]] && echo yes || echo no)" "no"

record '{"tool_name":"Read","tool_input":{"file_path":"x"}}'
ok "non-Task tool ignored" "$(ls "$RVD" | wc -l | tr -d ' ')" "1"

# The whole gate is opt-in; with the marker gone, neither hook does anything.
mv .claude/exloom-gate.enabled .claude/gate-off
rm -rf "$RVD"
record '{"tool_name":"Task","session_id":"s","tool_input":{"subagent_type":"exloom:l1-reviewer"}}'
ok "gate off -> no receipt written" "$([[ -d "$RVD" ]] && echo yes || echo no)" "no"
ok "gate off -> receipt writes allowed" \
  "$(deny '{"tool_name":"Write","tool_input":{"file_path":".claude/reviews/feat/x.verdicts/l1-reviewer.json"}}')" "0"
mv .claude/gate-off .claude/exloom-gate.enabled

section "verdicts (a dispatch is not a review)"

# A receipt that records only that a reviewer RAN enforces attendance, not
# review: a REJECTED report would open the gate exactly like an approval. The
# verdict is what makes it evidence.
subrepo verdict; printf '# plan\n- src/one.go\n' > docs/plans/p.md
VF=".claude/reviews/feat/plan.verdicts/l1-reviewer.json"
disp() {   # disp <report-text>
  rm -rf .claude/reviews
  python3 -c "
import json,sys
print(json.dumps({'tool_name':'Task','session_id':'s',
  'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':'Review the diff'},
  'tool_response':[{'type':'text','text':sys.argv[1]}]}))" "$1" \
  | rv_shim >/dev/null 2>&1
}

disp 'REVIEWED: docs/plans/p.md
VERDICT: APPROVED

Nothing further.'
ok "APPROVED verdict recorded" "$(grep -c '"verdict":"APPROVED"' "$VF" 2>/dev/null | head -1)" "1"

disp 'VERDICT: REJECTED (3 items)

Item 2 (Acceptance Criteria): not testable.'
ok "REJECTED verdict recorded" "$(grep -c '"verdict":"REJECTED"' "$VF" 2>/dev/null | head -1)" "1"

disp 'The plan looks broadly fine to me, shipping notes below.'
ok "no verdict line -> no verdict recorded" "$(cat "$VF" 2>/dev/null | grep -c '"verdict":')" "0"
ok "...a launch line instead, which still blocks" "$(cat "$VF" 2>/dev/null | grep -c '"dispatch":true')" "1"


section "classifier: real code the old version called non-behavioural"

# Each case below is a line a naive comment-stripper reads as inert. Getting any
# of them wrong keeps a stale reviewer receipt "covering" a commit whose
# behaviour changed.
git checkout -q -b feat/cls main
mkdir -p csrc
beh() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1;
        exloom_diff_is_behavioural "$2" HEAD && echo yes || echo no; }

printf '#define TIMEOUT 5\n#include <stdio.h>\nint main(){return 0;}\n' > csrc/a.c
git add -A >/dev/null 2>&1; git commit -qm c-base >/dev/null 2>&1; CB="$(git rev-parse HEAD)"
printf '#define TIMEOUT 300\n#include <stdio.h>\nint main(){return 0;}\n' > csrc/a.c
ok "C #define change -> behavioural" "$(beh cdef "$CB")" "yes"

CB="$(git rev-parse HEAD)"
printf '#define TIMEOUT 300\n#include <stdlib.h>\nint main(){return 0;}\n' > csrc/a.c
ok "C #include change -> behavioural" "$(beh cinc "$CB")" "yes"

CB="$(git rev-parse HEAD)"
printf '#login{display:block}\n' > csrc/s.css
git add -A >/dev/null 2>&1; git commit -qm cssbase >/dev/null 2>&1; CB="$(git rev-parse HEAD)"
printf '#login{display:none}\n' > csrc/s.css
ok "CSS #id rule change -> behavioural" "$(beh css "$CB")" "yes"

printf '//go:build linux\npackage m\n' > csrc/m.go
git add -A >/dev/null 2>&1; git commit -qm gobase >/dev/null 2>&1; CB="$(git rev-parse HEAD)"
printf '//go:build ignore\npackage m\n' > csrc/m.go
ok "Go build directive -> behavioural" "$(beh godir "$CB")" "yes"

printf '#!/bin/sh\necho hi\n' > csrc/r.sh
git add -A >/dev/null 2>&1; git commit -qm shbase >/dev/null 2>&1; CB="$(git rev-parse HEAD)"
printf '#!/usr/bin/env bash\necho hi\n' > csrc/r.sh
ok "shebang change -> behavioural" "$(beh shebang "$CB")" "yes"

printf 'BINARY-v1\x00\x01' > csrc/lib.jar
git add -A >/dev/null 2>&1; git commit -qm binbase >/dev/null 2>&1; CB="$(git rev-parse HEAD)"
printf 'TOTALLY-DIFFERENT-v2\x00\x02' > csrc/lib.jar
ok "binary file swap -> behavioural" "$(beh bin "$CB")" "yes"

CB="$(git rev-parse HEAD)"
git mv csrc/a.c csrc/renamed.c >/dev/null 2>&1
ok "pure rename -> behavioural" "$(beh ren "$CB")" "yes"

# And the true negatives must still hold.
printf '// explains it\npackage m\n' > csrc/m2.go
git add -A >/dev/null 2>&1; git commit -qm m2 >/dev/null 2>&1; CB="$(git rev-parse HEAD)"
printf '// explains it much better\npackage m\n' > csrc/m2.go
ok "Go // comment change -> NOT behavioural" "$(beh gocmt "$CB")" "no"

printf '# a python comment\nx = 1\n' > csrc/p.py
git add -A >/dev/null 2>&1; git commit -qm pbase >/dev/null 2>&1; CB="$(git rev-parse HEAD)"
printf '# a different python comment\nx = 1\n' > csrc/p.py
ok "Python # comment change -> NOT behavioural" "$(beh pycmt "$CB")" "no"
git checkout -q feat/x

section "classifier: near-misses of the comment-marker rules"

# Each case sits one character away from a rule above it. These are the shapes a
# marker-based classifier gets wrong once it has been made to handle the obvious
# ones, so they stay as permanent guards.

git checkout -q -b feat/r2 main
mkdir -p r2
r2beh() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1
          exloom_diff_is_behavioural "$2" HEAD && echo yes || echo no; }

# `*o = 1` opens with a star, exactly like a javadoc continuation line. One is a
# dereference and the other is a comment, and only the following character tells
# them apart.
printf 'int f(int *o){ *o = 1; return 0; }\n' > r2/d.c
git add -A >/dev/null 2>&1; git commit -qm dbase >/dev/null 2>&1; RB="$(git rev-parse HEAD)"
printf 'int f(int *o){ *o = 999; return 0; }\n' > r2/d.c
ok "pointer deref -> behavioural" "$(r2beh deref "$RB")" "yes"

printf '/**\n * explains f\n */\nint f(void){ return 1; }\n' > r2/j.java
git add -A >/dev/null 2>&1; git commit -qm jbase >/dev/null 2>&1; RB="$(git rev-parse HEAD)"
printf '/**\n * explains f much better\n */\nint f(void){ return 1; }\n' > r2/j.java
ok "javadoc continuation -> NOT behavioural" "$(r2beh javadoc "$RB")" "no"

# A shell script emitting markdown from a heredoc: `#` opens a comment in shell
# and a heading inside the body, so a marker rule that does not know where the
# body starts misreads the whole file.
printf 'cat <<EOF\n# heading one\nEOF\n' > r2/e.sh
git add -A >/dev/null 2>&1; git commit -qm ebase >/dev/null 2>&1; RB="$(git rev-parse HEAD)"
printf 'cat <<EOF\n# heading TWO CHANGED\nEOF\n' > r2/e.sh
ok "heredoc body in .sh -> behavioural" "$(r2beh heredoc "$RB")" "yes"
git checkout -q feat/x

section "proof: the three-run protocol"

PRV="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/prove-change-is-tested.sh"
prv() { local d="$REG/$1"; rm -rf "$d"; mkdir -p "$d/src" "$d/tests" "$d/.claude"; cd "$d" || return 1
        git init -q -b main . 2>/dev/null; git config user.email t@e.com; git config user.name t
        : > .claude/exloom-gate.enabled; printf 'bash tests/t.sh\n' > .claude/exloom-test-command; }
prvrun() { bash "$PRV" --base "$1" >/dev/null 2>&1; echo $?; }

prv void
printf 'g(){ return 0; }\n' > src/l.sh
printf '. ./missing/dep.sh\ng\n' > tests/t.sh
git add -A >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1; PB="$(git rev-parse HEAD)"
printf 'g(){ return 0; }\nh(){ return 0; }\n' > src/l.sh
printf '. ./missing/dep.sh\ng && h\n' > tests/t.sh
git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
ok "base suite cannot run -> PROOF VOID" "$(prvrun "$PB")" "2"

prv real
printf 'calc(){ echo 4; }\n' > src/l.sh
printf '. ./src/l.sh\n[ "$(calc)" = "4" ]\n' > tests/t.sh
git add -A >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1; PB="$(git rev-parse HEAD)"
printf 'calc(){ echo 5; }\n' > src/l.sh
printf '. ./src/l.sh\n[ "$(calc)" = "5" ]\n' > tests/t.sh
git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
ok "genuine behavioural test -> PROVED" "$(prvrun "$PB")" "0"
ok "--cmd false -> PROOF VOID" \
   "$(bash "$PRV" --base "$PB" --cmd false >/dev/null 2>&1; echo $?)" "2"


section "proof: run-2 classification comes from a structured report, never from text"

# A run-2 failure is scored today by one cross-language regex: match means the
# tests could not build (NOT_APPLICABLE), no match means they asserted (PROVED).
# A broken fixture, a bad config or a crashed harness therefore scores PROVED.
# PROOF_ERROR closes that, but only on a machine-readable signal — a text match
# must never reach it, or a repo whose assertion message happens to contain the
# wrong word becomes unpushable.
CLS="$(sed -n '/^_classify_run2() {/,/^}/p' "$PRVS")"
cls() {   # cls <report-file> <exit-code> -> proved|error|unknown
  bash -c 'set -u; '"$CLS"'
    _classify_run2 "$1" "$2"' _ "$1" "${2:-1}"
}
RP="$REG/reports"; rm -rf "$RP"; mkdir -p "$RP"

# JUnit XML — Gradle, Maven, pytest --junitxml. `errors` and `failures` are
# separate attributes precisely because the two outcomes are different.
printf '<testsuite tests="3" failures="1" errors="0"><testcase name="a"/></testsuite>\n' > "$RP/j-fail.xml"
ok "junit: a plain assertion failure is PROVED" "$(cls "$RP/j-fail.xml")" "proved"
printf '<testsuite tests="3" failures="0" errors="1"><testcase name="a"/></testsuite>\n' > "$RP/j-err.xml"
ok "junit: an error with no failure is an ERROR" "$(cls "$RP/j-err.xml")" "error"
printf '<testsuite tests="3" failures="2" errors="1"><testcase name="a"/></testsuite>\n' > "$RP/j-both.xml"
ok "junit: a failure alongside an error is still PROVED" "$(cls "$RP/j-both.xml")" "proved"
printf '<testsuite tests="0" failures="0" errors="0"></testsuite>\n' > "$RP/j-none.xml"
ok "junit: nothing ran -> no opinion" "$(cls "$RP/j-none.xml")" "unknown"

# Jest and Vitest, --json. A suite that throws before any test runs reports
# testExecError and zero failed tests.
printf '{"numFailedTests":1,"numFailedTestSuites":1,"testResults":[{"status":"failed"}]}\n' > "$RP/jest-fail.json"
ok "jest: a plain assertion failure is PROVED" "$(cls "$RP/jest-fail.json")" "proved"
printf '{"numFailedTests":0,"numFailedTestSuites":1,"testResults":[{"status":"failed","testExecError":{"message":"boom"}}]}\n' > "$RP/jest-crash.json"
ok "jest: a suite that crashed before asserting is an ERROR" "$(cls "$RP/jest-crash.json")" "error"

# .NET, --logger trx. Counters carries failed and error separately.
printf '<TestRun><ResultSummary><Counters total="3" failed="1" error="0" aborted="0"/></ResultSummary></TestRun>\n' > "$RP/t-fail.trx"
ok "trx: a plain assertion failure is PROVED" "$(cls "$RP/t-fail.trx")" "proved"
printf '<TestRun><ResultSummary><Counters total="3" failed="0" error="1" aborted="0"/></ResultSummary></TestRun>\n' > "$RP/t-err.trx"
ok "trx: an error with no failure is an ERROR" "$(cls "$RP/t-err.trx")" "error"

# Flutter, --machine. One JSON event per line.
printf '{"type":"testDone","result":"failure"}\n' > "$RP/f-fail.jsonl"
ok "flutter: a plain assertion failure is PROVED" "$(cls "$RP/f-fail.jsonl")" "proved"
printf '{"type":"error","error":"boom"}\n' > "$RP/f-err.jsonl"
ok "flutter: a harness error is an ERROR" "$(cls "$RP/f-err.jsonl")" "error"

# No opinion is the default, and the only route to the existing text check.
ok "a missing report has no opinion" "$(cls "$RP/absent.xml")" "unknown"
printf 'not a report at all\n' > "$RP/garbage.txt"
ok "an unparseable report has no opinion" "$(cls "$RP/garbage.txt")" "unknown"
printf '<testsuite tests="3" failures="1" errors="0"/>\n' > "$RP/j-ok.xml"
ok "a report from a PASSING run has no opinion" "$(cls "$RP/j-ok.xml" 0)" "unknown"

section "proof: the tests a run executes are the ones the diff touches"

SELF="$(sed -n '/^is_test() {/,/^}/p' "$PRVS"; sed -n '/^_selected_tests() {/,/^}/p' "$PRVS")"
sel() {   # sel <side> -> the selected paths for base or head
  bash -c 'set -u; '"$SELF"'
    _selected_tests "$1"' _ "$1"
}
subrepo seltest
mkdir -p tests
printf 'x\n' > src/keep.sh
printf 'echo old\n' > tests/old.sh
printf 'echo gone\n' > tests/gone.sh
printf 'echo moved\n' > tests/moved.sh
git add -A >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1; SB="$(git rev-parse HEAD)"
printf 'echo old2\n' > tests/old.sh
printf 'echo brand new\n' > tests/fresh.sh
git rm -q tests/gone.sh >/dev/null 2>&1
git mv tests/moved.sh tests/renamed.sh >/dev/null 2>&1
git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
export BASE="$SB"
ok "a modified test is selected at head"   "$(sel head | grep -c '^tests/old.sh$')"     "1"
ok "a new test is selected at head"        "$(sel head | grep -c '^tests/fresh.sh$')"   "1"
ok "a new test is NOT selected at base"    "$(sel base | grep -c '^tests/fresh.sh$')"   "0"
ok "a deleted test is selected nowhere"    "$(sel head | grep -c '^tests/gone.sh$')$(sel base | grep -c '^tests/gone.sh$')" "00"
ok "a rename selects the new path at head" "$(sel head | grep -c '^tests/renamed.sh$')" "1"
ok "a rename selects the old path at base" "$(sel base | grep -c '^tests/moved.sh$')"   "1"
ok "a source file is never selected"       "$(sel head | grep -c 'keep.sh')"            "0"
unset BASE


section "fast-check: advisory, and advisory means it cannot stop anything"

FC="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/fast-check.sh"
subrepo fastcheck
FCB="$(git rev-parse --abbrev-ref HEAD)"; FCL=".claude/reviews/${FCB}.md"
mkdir -p "$(dirname "$FCL")"
printf '# checklist\n' > "$FCL"
ok "a failing fast check still exits 0" \
   "$(bash "$FC" --cmd false >/dev/null 2>&1; echo $?)" "0"
ok "a passing fast check exits 0" \
   "$(bash "$FC" --cmd true >/dev/null 2>&1; echo $?)" "0"
printf '# checklist\n' > "$FCL"; bash "$FC" --cmd false >/dev/null 2>&1
ok "a failing fast check is recorded in the checklist" \
   "$(grep -c 'Fast check:.*warn' "$FCL" 2>/dev/null)" "1"
printf '# checklist\n' > "$FCL"; bash "$FC" --cmd true >/dev/null 2>&1
ok "a passing fast check is recorded too" \
   "$(grep -c 'Fast check:.*pass' "$FCL" 2>/dev/null)" "1"
ok "fast-check writes no verdict receipt" \
   "$(ls -d .claude/reviews/*.verdicts 2>/dev/null | wc -l | tr -d ' ')" "0"
ok "no fast command is reported, not fatal" \
   "$(bash "$FC" 2>&1 | grep -c 'no fast command')" "1"

# An uncommitted setting is not a setting: each developer would check something
# different, and the branch could not say what was checked.
printf 'false\n' > .claude/exloom-fast-command
ok "an uncommitted fast command is ignored" \
   "$(bash "$FC" 2>&1 | grep -c 'fast-check: false')" "0"
git add .claude/exloom-fast-command >/dev/null 2>&1
git commit -qm fc >/dev/null 2>&1
ok "a committed fast command is used" \
   "$(bash "$FC" 2>&1 | grep -c 'fast-check: false')" "1"

subrepo fastnode
FAKEBIN="$REG/fakenode"; rm -rf "$FAKEBIN"; mkdir -p "$FAKEBIN"
printf '#!/bin/sh\necho "node $*" >> "%s/node.log"\n' "$FAKEBIN" > "$FAKEBIN/node"; chmod +x "$FAKEBIN/node"
printf '{}\n' > package.json; mkdir -p src test; printf 'x\n' > src/a.js; printf 't\n' > test/a.test.js
git add -A >/dev/null 2>&1; git commit -qm node >/dev/null 2>&1
ok "a Node project's default fast check covers the files the task touched" \
   "$(PATH="$FAKEBIN:$PATH" bash "$FC" >/dev/null 2>&1; sort "$FAKEBIN/node.log" 2>/dev/null | tr '\n' ' ')" \
   "node --check src/a.js node --check test/a.test.js node --test test/a.test.js "


section "exloom-ci: the full suite is owned by CI, or by the gate, never by nobody"

# Honoured only when committed, like every other setting: an uncommitted one
# would mean the gate asked a different question of each developer.
subrepo cisettings
printf 'none\n' > .claude/exloom-ci
ok "an uncommitted exloom-ci is not read" "$(exloom_repo_ci)" ""
git add .claude/exloom-ci >/dev/null 2>&1; git commit -qm ci >/dev/null 2>&1
ok "a committed exloom-ci is read"        "$(exloom_repo_ci)" "none"
printf 'github\n' > .claude/exloom-ci; git add -A >/dev/null 2>&1; git commit -qm ci2 >/dev/null 2>&1
ok "github is read"                       "$(exloom_repo_ci)" "github"
printf 'nonsense\n' > .claude/exloom-ci; git add -A >/dev/null 2>&1; git commit -qm ci3 >/dev/null 2>&1
ok "an unknown value is not honoured"     "$(exloom_repo_ci)" ""

# With no CI, the suite has to run somewhere, and the only place left is here.
ok "none demands a recorded full suite"   "$(exloom_full_suite_required none; echo $?)" "0"
ok "github does not"                      "$(exloom_full_suite_required github; echo $?)" "1"
ok "an absent setting does not"           "$(exloom_full_suite_required ''; echo $?)" "1"

# The receipt is written by record-full-suite.sh and committed; prose under
# `## Full suite` is a summary for a reader, not what the gate reads.
RFS="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/record-full-suite.sh"
subrepo fullsuite
CLF=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).md"
VD=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).verdicts"
mkdir -p "$(dirname "$CLF")"; printf '# checklist\n' > "$CLF"
bash "$RFS" -- true >/dev/null 2>&1
ok "a passing run is recorded with exit 0" \
   "$(grep -c '"check":"full-suite".*"exit":0,' "$VD/full-suite.json" 2>/dev/null)" "1"
bash "$RFS" -- false >/dev/null 2>&1
ok "a failing run records its exit code" \
   "$(tail -1 "$VD/full-suite.json" | grep -c '"exit":1,')" "1"
ok "output is captured beside the receipt" \
   "$([[ -f "$VD/full-suite.out" ]] && echo yes || echo no)" "yes"

# Only a committed receipt counts, and only a passing one.
git add -A >/dev/null 2>&1; git commit -qm fs1 >/dev/null 2>&1
ok "a failing receipt does not cover the tip" \
   "$(exloom_full_suite_ok "$CLF" HEAD HEAD; echo $?)" "1"
# The receipt names HEAD as it was when the suite ran, and committing it makes
# a further commit — so what must not stale it is the receipt's own commit.
printf 'notes\n' > NOTES.md; git add -A >/dev/null 2>&1; git commit -qm notes >/dev/null 2>&1
: > "$VD/full-suite.json"; bash "$RFS" -- true >/dev/null 2>&1
git add -A >/dev/null 2>&1; git commit -qm fs2 >/dev/null 2>&1
ok "a passing receipt at the tip covers it" \
   "$(exloom_full_suite_ok "$CLF" HEAD HEAD; echo $?)" "0"

# A comment-only edit on top must not force the suite again. The existing rule
# is narrower than it sounds: a new file is behavioural whatever its extension,
# a .md edit is behavioural because markdown has no comment syntax, and `#` is
# not treated as a comment at all because of shebangs and #define.
printf 'class A {\n  int x = 1;\n}\n' > src/A.java
git add -A >/dev/null 2>&1; git commit -qm java >/dev/null 2>&1
: > "$VD/full-suite.json"; bash "$RFS" -- true >/dev/null 2>&1
git add -A >/dev/null 2>&1; git commit -qm fs3 >/dev/null 2>&1
printf 'class A {\n  // a new comment\n  int x = 1;\n}\n' > src/A.java
git add -A >/dev/null 2>&1; git commit -qm comment >/dev/null 2>&1
ok "a non-behavioural commit since does not stale it" \
   "$(exloom_full_suite_ok "$CLF" HEAD HEAD; echo $?)" "0"

# Documentation is dropped from the diff for THIS check only. A README edit
# cannot change what the suite does, and on a repo with no CI the suite is
# expensive enough that re-running it for a typo is how the gate gets bypassed.
: > "$VD/full-suite.json"; bash "$RFS" -- true >/dev/null 2>&1
git add -A >/dev/null 2>&1; git commit -qm fs4 >/dev/null 2>&1
printf '# readme\nnew line\n' > README.md
git add -A >/dev/null 2>&1; git commit -qm readme >/dev/null 2>&1
ok "a README-only commit does not force a re-run" \
   "$(exloom_full_suite_ok "$CLF" HEAD HEAD; echo $?)" "0"
mkdir -p docs; printf 'flow\n' > docs/diagram.mmd
git add -A >/dev/null 2>&1; git commit -qm mmd >/dev/null 2>&1
ok "an .mmd diagram does not either" \
   "$(exloom_full_suite_ok "$CLF" HEAD HEAD; echo $?)" "0"
printf 'package m\nfunc Y() int { return 2 }\n' > src/y.go
git add -A >/dev/null 2>&1; git commit -qm code2 >/dev/null 2>&1
ok "a code commit among the docs still does" \
   "$(exloom_full_suite_ok "$CLF" HEAD HEAD; echo $?)" "1"
printf 'package m\nfunc X() int { return 1 }\n' > src/real.go
git add -A >/dev/null 2>&1; git commit -qm code >/dev/null 2>&1
ok "a behavioural commit since does stale it" \
   "$(exloom_full_suite_ok "$CLF" HEAD HEAD; echo $?)" "1"

section "settings a .gitignore would silently drop"

# Every setting is honoured only when committed, so one that .gitignore keeps
# out is a setting the author thinks is on and the gate never sees.
subrepo ignoredsettings
printf '.claude/exloom-*\n' > .gitignore
git add .gitignore >/dev/null 2>&1; git commit -qm gi >/dev/null 2>&1
IGN="$(exloom_ignored_settings "$(git rev-parse --abbrev-ref HEAD)")"
for s in exloom-ci exloom-fast-command exloom-test-select; do
  ok "an ignored .claude/$s is reported" "$(printf '%s\n' "$IGN" | grep -c "^\.claude/$s$")" "1"
done


section "changing the gate's own settings is a Tier 3 change"

# Every setting decides what the gate asks for. A change to one is a change to
# the protection itself, so it earns the tier that has no escape hatch.
subrepo settingstier
ok "a change to .claude/exloom-ci is Tier 3"       "$(sp .claude/exloom-ci)" "3"
ok "a change to .claude/exloom-min-tier is Tier 3" "$(sp .claude/exloom-min-tier)" "3"
ok "a change to .claude/exloom-lane is Tier 3"     "$(sp .claude/exloom-lane)" "3"
ok "an ordinary source file is not"                "$(sp src/ordinary.go)" "1"

section "exloom-min-tier: a floor, and the one tier it can never skip"

subrepo mintier
printf '2\n' > .claude/exloom-min-tier
ok "an uncommitted floor is not read"  "$(exloom_min_tier)" "0"
git add .claude/exloom-min-tier >/dev/null 2>&1; git commit -qm mt >/dev/null 2>&1
ok "a committed floor is read"         "$(exloom_min_tier)" "2"
printf '3\n' > .claude/exloom-min-tier; git add -A >/dev/null 2>&1; git commit -qm mt3 >/dev/null 2>&1
ok "a floor above 2 is capped at 2"    "$(exloom_min_tier)" "2"
printf '9\n' > .claude/exloom-min-tier; git add -A >/dev/null 2>&1; git commit -qm mt9 >/dev/null 2>&1
ok "so Tier 3 is never skippable"      "$(exloom_min_tier)" "2"
printf 'abc\n' > .claude/exloom-min-tier; git add -A >/dev/null 2>&1; git commit -qm mtx >/dev/null 2>&1
ok "a non-numeric floor is no floor"   "$(exloom_min_tier)" "0"

# Certified and strict buy rigour deliberately; a floor would sell it back.
printf '2\n' > .claude/exloom-min-tier
printf 'certified\n' > .claude/exloom-lane
git add -A >/dev/null 2>&1; git commit -qm cert >/dev/null 2>&1
ok "Certified ignores the floor"       "$(exloom_min_tier)" "0"
git rm -q .claude/exloom-lane >/dev/null 2>&1
: > .claude/exloom-strict
git add -A >/dev/null 2>&1; git commit -qm strict >/dev/null 2>&1
ok "strict mode ignores the floor"     "$(exloom_min_tier)" "0"


section "exloom-min-tier: what a floor skips, and what it records"

PJ='{"session_id":"s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push"}}'
pushrc() { printf '%s' "$PJ" | bash "$HOOKS_ABS/block-unverified-push.sh" >/dev/null 2>&1; echo $?; }

# A Tier 1 branch under a floor of 2 needs no review and no proof.
subrepo mintierpush
git checkout -q main
printf '2\n' > .claude/exloom-min-tier
git add -A >/dev/null 2>&1; git commit -qm floor >/dev/null 2>&1
SETSHA="$(git rev-parse HEAD)"
git update-ref refs/remotes/origin/main HEAD
git checkout -qB feat/plan main
printf 'a\n' > src/ordinary.txt; git add -A >/dev/null 2>&1; git commit -qm work >/dev/null 2>&1
ok "a push below the floor is allowed"       "$(pushrc)" "0"
SK=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).skip.json"
ok "...and a skip receipt is written"        "$([[ -f "$SK" ]] && echo yes || echo no)" "yes"
ok "...naming the derived tier"              "$(grep -c '"tier":1' "$SK" 2>/dev/null)" "1"
ok "...naming the floor"                     "$(grep -c '"min_tier":2' "$SK" 2>/dev/null)" "1"
ok "...naming the commit that set it"        "$(grep -c "\"set_in\":\"${SETSHA}\"" "$SK" 2>/dev/null)" "1"
ok "...and who set it"                       "$(grep -c '"set_by":"t"' "$SK" 2>/dev/null)" "1"
git checkout -qB feat/pin main
printf 'test -f src/new.go\n' > .claude/exloom-test-command; printf 'b\n' > src/ordinary2.txt
git add -A >/dev/null 2>&1; git commit -qm pin >/dev/null 2>&1
ok "a first test command no person confirmed is not skipped by the floor" "$(pushrc)" "2"

# Tier 3 is above the cap, so no floor can reach it.
subrepo mintierhigh
git checkout -q main
printf '2\n' > .claude/exloom-min-tier
git add -A >/dev/null 2>&1; git commit -qm floor >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
git checkout -qB feat/plan main
mkdir -p db/migrations; printf 'create table t();\n' > db/migrations/V2.sql
git add -A >/dev/null 2>&1; git commit -qm mig >/dev/null 2>&1
ok "a Tier 3 push is still gated"            "$(pushrc)" "2"

# Certified and strict buy rigour; a floor cannot sell it back.
subrepo mintierstrict
git checkout -q main
printf '2\n' > .claude/exloom-min-tier; : > .claude/exloom-strict
git add -A >/dev/null 2>&1; git commit -qm floor >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
git checkout -qB feat/plan main
printf 'a\n' > src/ordinary.txt; git add -A >/dev/null 2>&1; git commit -qm work >/dev/null 2>&1
ok "strict mode ignores the floor and gates" "$(pushrc)" "2"


section "smoke waiver: a skip that names who skipped it"

# The gate cannot prompt, so the waiver is a committed line. It is accepted only
# where the lane allows a skip at all, and only when it says who and at which
# commit — an anonymous waiver is indistinguishable from a forgotten step.
subrepo smokewaiver
WOK="- Smoke test waived: no UI on this change — Mahesh O A at 4f2a1c9"
ok "a waiver naming who and where is read" \
   "$(printf '%s\n' "$WOK" | exloom_smoke_waived; echo $?)" "0"
ok "a bare waiver is not"  "$(printf -- '- Smoke test waived\n' | exloom_smoke_waived; echo $?)" "1"
ok "a reason with no identity is not" \
   "$(printf -- '- Smoke test waived: no UI\n' | exloom_smoke_waived; echo $?)" "1"
ok "an unrelated line is not" "$(printf -- '- Smoke test: ran it\n' | exloom_smoke_waived; echo $?)" "1"

# Certified and strict bought the smoke test; a waiver would be selling it back.
printf 'certified\n' > .claude/exloom-lane
git add -A >/dev/null 2>&1; git commit -qm cert >/dev/null 2>&1
ok "Certified refuses a waiver" "$(printf '%s\n' "$WOK" | exloom_smoke_waived; echo $?)" "1"
git rm -q .claude/exloom-lane >/dev/null 2>&1; : > .claude/exloom-strict
git add -A >/dev/null 2>&1; git commit -qm strict >/dev/null 2>&1
ok "strict mode refuses a waiver"  "$(printf '%s\n' "$WOK" | exloom_smoke_waived; echo $?)" "1"


section "work type: a bug fix is not a feature, and must not be marched through one"

# exloom_next_step routed every non-sprint branch to spec then plan. A bug fix
# has no spec to write — the behaviour was already agreed — and marching it
# through one is what made people run the steps by hand and stop using the gate.
subrepo worktype
WTCL=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).md"
mkdir -p "$(dirname "$WTCL")"
wtset() {   # wtset <work-type-line> [spec] [plan] — a fresh scenario, so no mirrored receipts from the last one
  rm -rf "$(git rev-parse --git-dir)/exloom"
  { printf '# review\n\n**Lane:** standard\n'
    [[ -n "${1:-}" ]] && printf '**Work type:** %s\n' "$1"
    [[ -n "${2:-}" ]] && printf '**Spec:** %s\n' "$2"
    [[ -n "${3:-}" ]] && printf '**Plan:** %s\n' "$3"
    printf '\n## Spec review\n\n- READY\n'; } > "$WTCL"
  if [[ -n "${2:-}" && -f "${2:-}" ]]; then mkdir -p "$(exloom_verdict_dir "$WTCL")"
    printf '{"check":"person-input","spec":"%s","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' "$(exloom_spec_fingerprint < "$2")" > "$(exloom_verdict_dir "$WTCL")/person-input.jsonl"; fi
  case "${1:-}" in 'bug fix') pchoose "$WTCL" work-type "Bug fix" ;; 'change to existing code') pchoose "$WTCL" work-type "Change to existing code" ;;
    'new feature') pchoose "$WTCL" work-type "New feature" ;; esac
  git add -A >/dev/null 2>&1; git commit -qm wt >/dev/null 2>&1
}

wtset '' '' ''
ok "a feature with no spec still asks for one"  "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec"
wtset 'new feature' '' ''
ok "...and so does an explicit new feature"     "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec"

wtset 'bug fix' '' ''
ok "a bug fix is never sent to spec"            "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^spec$')" "0"
ok "a bug fix is never sent to plan"            "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^plan$')" "0"

# A change note stands in for the spec; a single task needs no plan beside it.
printf 'now: x\nnext: y\n1. it does y\n' > docs/change-note.md
wtset 'change to existing code' '' ''
ok "a change still needs its note"              "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec"
wtset 'change to existing code' 'docs/change-note.md' 'none'
ok "the note counts as the spec"                "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^spec$')" "0"
ok "...and 'none' is an acceptable plan"        "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^plan$')" "0"
wtset 'new feature' 'docs/change-note.md' 'none'
ok "but a feature may not plead 'none'"         "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "plan"

# What gets built is a person's call; an agent left to itself stops before planning.
wtna() { wtset "$@"; sed -i '/"check":"person-input"/d' "$(exloom_verdict_dir "$WTCL")/person-input.jsonl" 2>/dev/null; git add -A >/dev/null 2>&1; git commit -qm na >/dev/null 2>&1; }
wtna 'new feature' 'docs/change-note.md' ''
ok "a new feature's spec waits for a person's approval" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec-approval"
printf '\n## Rulings\n\n- Spec approved — "Approve"\n' >> "$WTCL"; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
ok "...an approval line an agent wrote does not move on to planning" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec-approval"
wtset 'new feature' 'docs/change-note.md' ''
ok "...the person's recorded Approve does" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "plan"
printf 'changed after approval\n' >> docs/change-note.md; git add -A >/dev/null 2>&1; git commit -qm chg >/dev/null 2>&1
ok "...until the spec changes after it" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec-approval"
wtna 'change to existing code' 'docs/change-note.md' 'none'
ok "a change note does not wait on this step" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^spec-approval$')" "0"
mkdir -p .claude; printf 'true\n' > .claude/exloom-test-command; printf 'test-results/\n' >> .gitignore
git add -A >/dev/null 2>&1; git commit -qm setupfiles >/dev/null 2>&1
wtna 'new feature' 'docs/change-note.md' ''
ok "setup files from the first run are not work, so the spec still waits" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec-approval"
wtset 'new feature' 'docs/change-note.md' ''; sed -i '/^## Spec review/,$d' "$WTCL"; git add -A >/dev/null 2>&1; git commit -qm nr2 >/dev/null 2>&1
ok "...and an unread spec is still read first" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec-review"
wtna '' 'docs/change-note.md' ''
ok "a spec with no work type recorded yet waits too" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec-approval"
NCBACK="$(pwd)"; d="$REG/nocode"; rm -rf "$d"; mkdir -p "$d/docs" "$d/src" && cd "$d" && git init -q -b main . \
  && git config user.email t@e.com && git config user.name t && printf 'old\n' > docs/spec.md && printf 'x\n' > src/a.js \
  && git add -A && git commit -qm base && git checkout -q -b feat/x && git rm -q docs/spec.md && mkdir -p docs && printf 'new\n' > docs/F-001-x.md \
  && printf 'test-results/\n' > .gitignore && git add -A && git commit -qm convert
ok "the converted-spec fixture is on its own branch with one commit" "$(git rev-list --count main..HEAD)" "1"
ok "removing the spec a converted one replaced is not started work" "$(_exloom_no_code_yet docs/F-001-x.md '' && echo none || echo started)" "none"
git rm -q src/a.js && git commit -qm rmcode
ok "...but removing code is" "$(_exloom_no_code_yet docs/F-001-x.md '' && echo none || echo started)" "started"
git checkout -q -b feat/y main && mkdir -p docs/plans && printf 'a\n' > src/b.js && printf 'a\n' > src/c.js && printf 'a\n' > src/d.js \
  && printf 's\n' > docs/F-002.md && printf 'p\n' > docs/plans/p.md && printf 'r\n' > README.md && printf 'x\n' > .gitignore \
  && git add -A && git commit -qm four
ok "specs, plans and .gitignore do not count toward the five-file blast radius" "$(exloom_derive_tier HEAD)" "1"
mkdir -p .claude/agents && printf 'a\n' > .claude/agents/helper.md && printf '{}\n' > .claude/settings.json && git add -A && git commit -qm agentfiles
ok "...but agent files under .claude/ do" "$(exloom_derive_tier HEAD)" "2"
cd "$NCBACK"
EXBACK="$(pwd)"; d="$REG/existing"; rm -rf "$d"; mkdir -p "$d/docs" "$d/.claude/reviews/feat/c.verdicts" && cd "$d" && git init -q -b main . \
  && git config user.email t@e.com && git config user.name t
printf '# F-001\n\nR-1 · event\n  AC-1 · unit\n  AC-2 · integration · existing\n' > docs/F-001-x.md
printf '# c\n**Spec:** docs/F-001-x.md\n' > .claude/reviews/feat/c.md
printf '{"result":"PROVED","matrix":"F-001/R-1/AC-1=t1=yes;F-001/R-1/AC-2=t2=no"}\n' > .claude/reviews/feat/c.verdicts/proof.json
git add -A && git commit -qm base
ok "a criterion marked existing is listed apart" "$(exloom_spec_existing docs/F-001-x.md)" "F-001/R-1/AC-2"
ok "...and counted as kept, not as an unproved criterion" \
   "$(exloom_branch_summary feat/c | grep -c '1/1 criteria proved · 1/1 existing kept')" "1"
cd "$EXBACK"

# A brought-in spec is read before planning, but never sends back a branch under way.
wtnr() { wtset "$@"; sed -i '/^## Spec review/,$d' "$WTCL"; git add -A >/dev/null 2>&1; git commit -qm nr >/dev/null 2>&1; }
wtnr 'bug fix' 'docs/change-note.md' 'none'
ok "a bug fix never gets spec-review"           "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^spec-review$')" "0"
wtnr 'new feature' 'docs/change-note.md' ''
sed -i 's/^\*\*Lane:\*\* standard$/**Lane:** sprint/' "$WTCL"; pchoose "$WTCL" quick-fix Yes; git add -A >/dev/null 2>&1; git commit -qm sp >/dev/null 2>&1
ok "nor does the Sprint lane"                   "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^spec-review$')" "0"
printf '### Task 1 — a\n' > docs/brought-plan.md
wtnr 'new feature' 'docs/change-note.md' 'docs/brought-plan.md'
ok "a spec brought with its plan is still read" "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "spec-review"
mkdir -p src; printf 'code\n' > src/under-way.go
wtnr 'change to existing code' 'docs/change-note.md' 'none'
ok "nor a branch that already has code"         "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^spec-review$')" "0"


section "a reviewer is dispatched, never resumed"

# Resuming a reviewer carries its earlier conclusion and the session's framing
# into the verify pass, which is how a REJECTED finding gets talked into
# ADDRESSED. Verify runs as a fresh dispatch so it leaves its own receipt.
GRM="$HOOKS_ABS/guard-reviewer-message.sh"
subrepo sendmsg
SMV=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).verdicts"
mkdir -p "$SMV"
{ printf '{"agent":"l1-reviewer","key":"final","kind":"review","tool_use_id":"toolu_L1","dispatch_head":"aaa","at":"t"}\n'
  printf '{"map":true,"tool_use_id":"toolu_L1","agent_id":"aREVIEWER1","model":"m"}\n'
  printf '{"agent":"adversarial-reviewer","key":"final","kind":"review","tool_use_id":"toolu_ADV","dispatch_head":"aaa","at":"t"}\n'
  printf '{"map":true,"tool_use_id":"toolu_ADV","agent_id":"aREVIEWER2","model":"m"}\n'
  printf '{"agent":"fixer","key":"fix","kind":"fix","tool_use_id":"toolu_FIX","dispatch_head":"aaa","at":"t"}\n'
  printf '{"map":true,"tool_use_id":"toolu_FIX","agent_id":"aFIXER","model":"m"}\n'; } > "$SMV/dispatches.jsonl"

sm() {   # sm <recipient> -> hook exit code
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'PreToolUse','tool_name':'SendMessage',
 'tool_input':{'to':sys.argv[1],'message':'please re-check'}}))" "$1" \
   | bash "$GRM" >/dev/null 2>&1; echo $?
}

ok "a message to a dispatched L1 reviewer is refused"          "$(sm aREVIEWER1)" "2"
ok "a message to a dispatched adversarial reviewer is refused" "$(sm aREVIEWER2)" "2"
ok "a message to the fixer is allowed"                         "$(sm aFIXER)" "0"
ok "a message to an agent not in the log is allowed"           "$(sm aSOMEONEELSE)" "0"
ok "a message named for a reviewer is refused"                 "$(sm exloom:l1-reviewer)" "2"
ok "a message named for the spec reviewer is refused"          "$(sm exloom:spec-reviewer)" "2"
ok "a message named for the fixer is allowed"                  "$(sm exloom:fixer)" "0"
ok "a recipient named in mixed case is still refused"  "$(sm Exloom:L1-Reviewer)" "2"
ok "...and in upper case"                              "$(sm EXLOOM:SPEC-REVIEWER)" "2"
ok "...with a plugin prefix"                           "$(sm plugin:exloom:adversarial-reviewer)" "2"
ok "the refusal names the fresh dispatch instead" \
   "$(python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'PreToolUse','tool_name':'SendMessage',
 'tool_input':{'to':'aREVIEWER1','message':'re-check'}}))" | bash "$GRM" 2>&1 | grep -c 'MODE: VERIFY')" "1"

# Another tool is none of its business.
ok "a Bash call is not touched" \
   "$(printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}' \
      | bash "$GRM" >/dev/null 2>&1; echo $?)" "0"


section "a reviewer reads a diff, it does not check one out"

# Reviewers were creating a worktree each and removing it inconsistently, which
# is how a repo collects hundreds of megabytes nobody can account for. A
# PreToolUse payload raised inside a subagent carries agent_type, so the refusal
# is scoped to reviewers and cannot catch the fixer, the session, or the proof
# script's own throwaway worktree.
GRS="$HOOKS_ABS/guard-reviewer-shell.sh"
subrepo wtguard
wt() {   # wt <agent_type|-> <command> -> hook exit code
  python3 -c "
import json,sys
d={'session_id':'s','hook_event_name':'PreToolUse','tool_name':'Bash',
   'tool_input':{'command':sys.argv[2]}}
if sys.argv[1] != '-':
    d['agent_id']='aAGENT'; d['agent_type']=sys.argv[1]
print(json.dumps(d))" "$1" "$2" | bash "$GRS" >/dev/null 2>&1; echo $?
}

ok "a reviewer may not add a worktree" \
   "$(wt exloom:l1-reviewer 'git worktree add ../wt-review HEAD')" "2"
ok "...nor the adversarial reviewer" \
   "$(wt exloom:adversarial-reviewer 'git worktree add .worktrees/adv HEAD')" "2"
ok "...nor the security auditor" \
   "$(wt exloom:security-auditor 'git worktree add /tmp/sec HEAD')" "2"
ok "...nor the spec reviewer" \
   "$(wt exloom:spec-reviewer 'git worktree add /tmp/spec HEAD')" "2"

ok "the fixer may"            "$(wt exloom:fixer 'git worktree add /tmp/fix HEAD')" "0"
ok "the session itself may"   "$(wt - 'git worktree add /tmp/mine HEAD')" "0"
ok "a reviewer may still read a diff" \
   "$(wt exloom:l1-reviewer 'git diff abc..def -- src/')" "0"
ok "...and read a file at a commit" \
   "$(wt exloom:l1-reviewer 'git show abc:src/a.go')" "0"
ok "...and remove a worktree it should not have made" \
   "$(wt exloom:l1-reviewer 'git worktree remove /tmp/oops')" "0"

# git takes options before the subcommand, and an option that takes a value
# breaks a pattern that assumes every option is a bare flag.
ok "a reviewer may not add a worktree via -C" \
   "$(wt exloom:l1-reviewer 'git -C /tmp/elsewhere worktree add /tmp/wt HEAD')" "2"
ok "...nor via --git-dir" \
   "$(wt exloom:l1-reviewer 'git --git-dir=/tmp/x/.git worktree add /tmp/wt HEAD')" "2"
ok "...nor with -c config before it" \
   "$(wt exloom:l1-reviewer 'git -c core.quotepath=false worktree add /tmp/wt HEAD')" "2"
ok "...nor with the paths reordered" \
   "$(wt exloom:l1-reviewer 'git worktree --quiet add /tmp/wt HEAD')" "2"
ok "the refusal names what to use instead" \
   "$(python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'PreToolUse','tool_name':'Bash',
 'agent_id':'a1','agent_type':'exloom:l1-reviewer',
 'tool_input':{'command':'git worktree add /tmp/x HEAD'}}))" | bash "$GRS" 2>&1 | grep -c 'git show')" "1"

# A sed-based JSON read is not a parser: it stops at the first quote, so an
# escaped quote truncates the command and the rest escapes inspection. With no
# parser the decision is made on the raw payload instead, which errs towards
# refusing.
RAWF="$(sed -n '/^_raw_names_reviewer() {/,/^}/p' "$HOOKS_ABS/guard-reviewer-shell.sh"; \
        sed -n '/^_raw_adds_worktree() {/,/^}/p' "$HOOKS_ABS/guard-reviewer-shell.sh")"
raw() {   # raw <payload-json> -> refuse|allow
  bash -c 'set -u; HOOK_INPUT="$1"; '"$RAWF"'
    _raw_names_reviewer && _raw_adds_worktree && echo refuse || echo allow' _ "$1"
}
ESCAPED='{"hook_event_name":"PreToolUse","tool_name":"Bash","agent_type":"exloom:l1-reviewer","tool_input":{"command":"git -C \"a\\\"b\" worktree add /tmp/wt"}}'
ok "an escaped quote cannot hide a worktree add" "$(raw "$ESCAPED")" "refuse"
ok "a reviewer reading a diff is still allowed" \
   "$(raw '{"agent_type":"exloom:l1-reviewer","tool_input":{"command":"git diff a..b"}}')" "allow"
ok "a worktree add by the session is allowed" \
   "$(raw '{"tool_input":{"command":"git worktree add /tmp/x"}}')" "allow"
ok "the fixer is allowed" \
   "$(raw '{"agent_type":"exloom:fixer","tool_input":{"command":"git worktree add /tmp/x"}}')" "allow"
ok "a reviewer removing a worktree is allowed" \
   "$(raw '{"agent_type":"exloom:security-auditor","tool_input":{"command":"git worktree remove /tmp/x"}}')" "allow"


section "reviewers have no file-editing tools"

# Not "read-only": they keep Bash for git, and Bash can write. The honest claim
# is narrower — no editing TOOL — and the README must not overstate it.
for a in l1-reviewer adversarial-reviewer security-auditor spec-reviewer; do
  AF="$HOOKS_ABS/../agents/${a}.md"
  TOOLS="$(sed -n '/^---$/,/^---$/p' "$AF" | sed -n 's/^tools:[[:space:]]*//p' | head -1)"
  ok "$a declares its tools"            "$([[ -n "$TOOLS" ]] && echo yes || echo no)" "yes"
  ok "$a cannot Write"                  "$(printf '%s' "$TOOLS" | grep -cw 'Write')" "0"
  ok "$a cannot Edit"                   "$(printf '%s' "$TOOLS" | grep -cwE 'Edit|MultiEdit|NotebookEdit')" "0"
  ok "$a keeps Read"                    "$(printf '%s' "$TOOLS" | grep -cw 'Read')" "1"
  ok "$a keeps Bash for git"            "$(printf '%s' "$TOOLS" | grep -cw 'Bash')" "1"
done
ok "the fixer keeps its editing tools" \
   "$(sed -n '/^---$/,/^---$/p' "$HOOKS_ABS/../agents/fixer.md" | sed -n 's/^tools:[[:space:]]*//p' | head -1 | grep -cw 'Write')" "0"


section "the spec review is advice, and advice gates nothing"

# A spec reviewer that says NOT READY must change nothing a gate can read.
# Otherwise it is a blocking check wearing an advisory label, and the author
# finds that out at the push.
RRV="$HOOKS_ABS/record-reviewer-verdict.sh"
subrepo specadvice
SAB="$(git rev-parse --abbrev-ref HEAD)"
SACL=".claude/reviews/${SAB}.md"
mkdir -p "$(dirname "$SACL")"
printf '# review\n\n**Lane:** standard\n**Spec:** docs/s.md\n**Plan:** docs/p.md\n' > "$SACL"
mkdir -p docs; printf 'spec\n' > docs/s.md; printf 'plan\n' > docs/p.md
git add -A >/dev/null 2>&1; git commit -qm sa >/dev/null 2>&1

SABEFORE="$(exloom_next_step "$SAB")"
SAROUNDS="$(exloom_round_count "$SACL" HEAD 2>/dev/null || echo 0)"

python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop',
 'agent_type':'exloom:spec-reviewer','agent_id':'aSPEC',
 'last_assistant_message':'VERDICT: NOT READY (2 items)\n\n## Blocking — cannot be built from as written\n- R3 — no acceptance criterion\n'}))" \
  | bash "$RRV" >/dev/null 2>&1

ok "a NOT READY spec review writes no receipt of its own" \
   "$(ls .claude/reviews/${SAB}.verdicts/spec-reviewer.json 2>/dev/null | wc -l | tr -d ' ')" "0"
ok "...and writes no receipt at all" \
   "$(ls -d .claude/reviews/${SAB}.verdicts 2>/dev/null | wc -l | tr -d ' ')" "0"
ok "...does not move the next step" \
   "$(exloom_next_step "$SAB")" "$SABEFORE"
ok "...and adds no review round" \
   "$(exloom_round_count "$SACL" HEAD 2>/dev/null || echo 0)" "$SAROUNDS"

# The same event from a real reviewer still records, so the test above is not
# passing because the hook simply ignored everything.
python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop',
 'agent_type':'exloom:l1-reviewer','agent_id':'aL1',
 'last_assistant_message':'VERDICT: APPROVED\n\nROUND NEEDED AFTER FIX: NO\n'}))" \
  | rv_shim >/dev/null 2>&1
ok "an L1 verdict at the same moment does record" \
   "$(grep -c '"verdict":"APPROVED"' .claude/reviews/${SAB}.verdicts/l1-reviewer.json 2>/dev/null)" "1"


section "a tool's scratch folder is not your uncommitted work"

# An untracked .playwright-mcp/ or .gradle/ stopped the branch with "commit your
# work first" on something nobody wants committed. Untracked only: once a path
# is tracked it is the repo's business, whatever it is named.
subrepo scratchdirs
SDCL=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).md"
mkdir -p "$(dirname "$SDCL")"; printf '# review\n\n**Lane:** sprint\n' > "$SDCL"
git add -A >/dev/null 2>&1; git commit -qm cl >/dev/null 2>&1
for d in .playwright-mcp .superpowers node_modules .pytest_cache __pycache__ .ruff_cache .venv \
         dist build .gradle bin obj .dart_tool .angular target coverage; do
  mkdir -p "$d"; printf 'junk\n' > "$d/f"
done
ok "scratch alone does not make the tree dirty" "$(exloom_work_is_dirty && echo dirty || echo clean)" "clean"
ok "...and every one of them is named as skipped" \
   "$(exloom_scratch_skipped | grep -c .)" "16"
ok "...with the branch moving past commit-work" \
   "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)" | grep -c '^commit-work$')" "0"

printf 'real\n' > src/real.go
ok "real work still makes it dirty"             "$(exloom_work_is_dirty && echo dirty || echo clean)" "dirty"
ok "...and routes to commit-work"               "$(exloom_next_step "$(git rev-parse --abbrev-ref HEAD)")" "commit-work"
rm -f src/real.go

# Tracked is tracked. A repo that commits its dist/ has decided dist/ matters.
git add -f dist/f >/dev/null 2>&1; git commit -qm dist >/dev/null 2>&1
printf 'changed\n' > dist/f
ok "a TRACKED scratch path still counts as work" "$(exloom_work_is_dirty && echo dirty || echo clean)" "dirty"
ok "...and is not reported as skipped"           "$(exloom_scratch_skipped | grep -c '^dist/$')" "0"


section "line endings survive a fix, and a CRLF install is reported"

# A fixer that rewrites a whole file can flip its line endings, turning a
# one-line fix into a whole-file diff that hides the fix from the reviewer.
FXR="$HOOKS_ABS/../agents/fixer.md"
ok "the fixer is told to preserve line endings" \
   "$(grep -ci 'line ending' "$FXR")" "$(grep -ci 'line ending' "$FXR")"
ok "...and is told so at all" \
   "$([[ "$(grep -ci 'line ending' "$FXR")" -ge 1 ]] && echo yes || echo no)" "yes"
ok "...naming CRLF explicitly" \
   "$([[ "$(grep -c 'CRLF' "$FXR")" -ge 1 ]] && echo yes || echo no)" "yes"

# exloom cannot fix a checkout it does not own, so setup reports it instead.
CRLFD="$(sed -n '/^exloom_hooks_are_crlf() {/,/^}/p' "$LIB_ABS")"
crlfck() { bash -c 'set -u; '"$CRLFD"'
  exloom_hooks_are_crlf "$1" && echo crlf || echo lf' _ "$1"; }
CL="$REG/eol-lf"; CC="$REG/eol-crlf"
rm -rf "$CL" "$CC"; mkdir -p "$CL/hooks" "$CC/hooks"
printf '#!/usr/bin/env bash\nset -u\n' > "$CL/hooks/lib.sh"
printf '#!/usr/bin/env bash\r\nset -u\r\n' > "$CC/hooks/lib.sh"
ok "an LF install is reported as LF"     "$(crlfck "$CL")" "lf"
ok "a CRLF install is reported as CRLF"  "$(crlfck "$CC")" "crlf"
ok "a missing install is not a CRLF one" "$(crlfck "$REG/absent")" "lf"

# The remedy is an update, and the plugin's own checkout is what makes it work.
SETUP="$HOOKS_ABS/../skills/exloom-setup/SKILL.md"
XLM="$HOOKS_ABS/../skills/exloom/SKILL.md"
RDM="$HOOKS_ABS/../README.md"
GA="$HOOKS_ABS/../../../.gitattributes"
ok "every shell script is checked out with LF, whatever the user's git settings" \
   "$(tr -d '\r' < "$GA" | grep -cx '\*\.sh text eol=lf')" "1"
ok "/exloom checks the installed line endings too" "$(grep -c 'exloom_hooks_are_crlf' "$XLM")" "1"
ok "setup, /exloom and the README all name the plugin update" \
   "$(grep -l 'claude plugin update exloom@exloom' "$SETUP" "$XLM" "$RDM" | grep -c .)" "3"
ok "...and none tells the user to change their git config" \
   "$(grep -l 'config --global core.autocrlf' "$SETUP" "$XLM" "$RDM" | grep -c .)" "0"
ok "the README answers the error the developer will actually see" "$(grep -c "command not found" "$RDM")" "1"
ok "setup ignores the JUnit report folder it creates" "$(grep -c 'add `test-results/` to `.gitignore`' "$SETUP")" "1"
ok "a NOT READY spec review is not dispatched again" "$(grep -c "Never dispatch it again; its gaps go to the person at \`spec-approval\`" "$XLM")" "1"
ok "...its gaps reach the person as numbered questions, then the one approval question the gate counts" \
   "$(grep -c 'open spec-review gaps as numbered questions.*exactly `Approve spec <path>?` (they read that file itself), options `Approve` and `Change it`. Only their Approve counts; never edit the spec after.*Headless, stop' "$XLM")" "1"
LSF="$REG/lint-files.md"; printf -- '---\nref: F-001\n---\n\n- `src/a.js` and lib/b.py change\n- runs on Node.js, see https://x.io/c.js\n' > "$LSF"
ok "the spec lint warns when a spec names source files, and only real ones" \
   "$(bash "$(dirname "$LIB_ABS")/../scripts/lint-spec.sh" "$LSF" 2>&1 | grep -c 'names a source file')" "1"
ok "...and the hook only listens for that answer" \
   "$(grep -c 'qspec="${spec:+Approve spec ${spec}?}"' "$HOOKS_ABS/record-person-input.sh")" "1"
ok "which files change is left to the plan, not the spec" \
   "$(grep -c "which files change is the plan's job" "$HOOKS_ABS/../skills/brainstorming/SKILL.md")" "1"
ok "...and the design step no longer asks for every file" \
   "$(grep -c "components (every file" "$HOOKS_ABS/../skills/brainstorming/SKILL.md")" "0"
ok "the spec reviewer flags unmarked existing behaviour and file lists" \
   "$(grep -c 'must be marked `· existing`; a list of files to change belongs in the plan' "$HOOKS_ABS/../agents/spec-reviewer.md")" "1"
ok "a converted spec does not leave a second, disagreeing original" \
   "$(grep -c 'Superseded by <new path>' "$HOOKS_ABS/../skills/brainstorming/SKILL.md")" "1"
ok "a broken test script is offered as the plan's first task" \
   "$(grep -c "fix it as the plan's first task" "$SETUP")" "1"


section "a narrowed command that does not run must not block the push"

# The adapters build commands for toolchains this repo cannot run, so one of
# them being wrong for a particular project is a question of when. That must
# cost minutes, never a blocked push: a narrowed run that fails is retried with
# the pinned whole-suite command before anything is concluded.
PRVF="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/prove-change-is-tested.sh"
fbrepo() {
  local d="$REG/$1"; rm -rf "$d"; mkdir -p "$d/src" "$d/tests" "$d/.claude"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null; git config user.email t@e.com; git config user.name t
  : > .claude/exloom-gate.enabled
  printf 'bash tests/t.sh\n' > .claude/exloom-test-command
  printf 'calc(){ echo 4; }\n' > src/l.sh
  printf '. ./src/l.sh\n[ "$(calc)" = "4" ]\n' > tests/t.sh
  git add -A >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1
}

fbrepo fb-broken
printf './no-such-runner {tests}\n' > .claude/exloom-test-select
git add -A >/dev/null 2>&1; git commit -qm sel >/dev/null 2>&1
FBB="$(git rev-parse HEAD)"
printf 'calc(){ echo 5; }\n' > src/l.sh
printf '. ./src/l.sh\n[ "$(calc)" = "5" ]\n' > tests/t.sh
git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
bash "$PRVF" --base "$FBB" >/dev/null 2>&1; FBRC=$?
FBJ=".claude/reviews/main.verdicts/proof.json"
ok "a broken narrowed command still concludes"  "$FBRC" "0"
ok "...as PROVED, on the pinned suite"          "$(sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p' "$FBJ" | tail -1)" "PROVED"
ok "...and says it fell back"                   "$(sed -n 's/.*"selection_source":"\([a-z-]*\)".*/\1/p' "$FBJ" | tail -1)" "fallback"

# A base that genuinely fails is still void: the fallback rescues a bad command,
# not a broken repository.
fbrepo fb-reallyvoid
printf './no-such-runner {tests}\n' > .claude/exloom-test-select
printf '. ./missing/dep.sh\n' > tests/t.sh
git add -A >/dev/null 2>&1; git commit -qm sel >/dev/null 2>&1
FBV="$(git rev-parse HEAD)"
printf 'calc(){ echo 5; }\n' > src/l.sh
printf '. ./missing/dep.sh\n. ./src/l.sh\n[ "$(calc)" = "5" ]\n' > tests/t.sh
git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
ok "a genuinely broken base is still PROOF VOID" \
   "$(bash "$PRVF" --base "$FBV" >/dev/null 2>&1; echo $?)" "2"

# All-new tests skip run 1, so a wrong narrowed command first shows itself at
# run 3 — and shows as the author's own change being broken. That blocked the
# push on a repo the adapters simply guessed wrong about.
fbrepo fb-allnew
# The pinned command must be valid at ANY base, so it globs rather than naming
# this branch's own test file.
printf 'for f in tests/*.sh; do bash "$f" || exit 1; done
' > .claude/exloom-test-command
printf './no-such-runner {tests}
' > .claude/exloom-test-select
git add -A >/dev/null 2>&1; git commit -qm sel >/dev/null 2>&1
FBN="$(git rev-parse HEAD)"
printf 'calc(){ echo 4; }
newfn(){ echo 7; }
' > src/l.sh
printf '. ./src/l.sh
[ "$(newfn)" = "7" ]
' > tests/brand-new.sh
git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
bash "$PRVF" --base "$FBN" >/dev/null 2>&1; FB3RC=$?
FB3J=".claude/reviews/main.verdicts/proof.json"
ok "all-new tests + a broken narrowed command do not block" \
   "$([[ "$FB3RC" -eq 0 ]] && echo "not blocked" || echo "blocked($FB3RC)")" "not blocked"
ok "...and the receipt says it fell back" \
   "$(sed -n 's/.*"selection_source":"\([a-z-]*\)".*/\1/p' "$FB3J" | tail -1)" "fallback"
# run 1 ran the pinned command here, because the selection was empty at base and
# only the head side was narrowed. It passing is the honest record of that.
ok "...with run 1 recorded as it actually ran" \
   "$(sed -n 's/.*"run1":"\([a-z\/]*\)".*/\1/p' "$FB3J" | tail -1)" "pass"


section "with no test in the diff, the tests named after the changed files run, not the suite"

nmrepo() {   # nmrepo <name> [select-template]
  local d="$REG/$1"; rm -rf "$d"; mkdir -p "$d/src" "$d/tests" "$d/.claude"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null; git config user.email t@e.com; git config user.name t
  : > .claude/exloom-gate.enabled
  printf 'for t in tests/*.sh; do bash "$t" || exit 1; done\n' > .claude/exloom-test-command
  [[ -n "${2:-}" ]] && printf '%s\n' "$2" > .claude/exloom-test-select
  printf 'echo 4\n' > src/calc.sh
  printf 'v=$(bash src/calc.sh); [ -n "$v" ]\n' > tests/calc_test.sh
  printf 'echo ran >> "%s"\n' "$d.other" > tests/other_test.sh
  rm -f "$d.other"
  git add -A >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1
  NMB="$(git rev-parse HEAD)"; NMJ=".claude/reviews/main.verdicts/proof.json"
  printf 'echo 5\n' > src/calc.sh; git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
}
nmf() { sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" "$NMJ" | tail -1; }

nmrepo nm-named 'bash {tests}'
bash "$PROVE" --base "$NMB" >/dev/null 2>&1
ok "the result is unchanged: no test changed"       "$(nmf result)" "NO_TEST_CHANGED"
ok "...the test named after the changed file ran"   "$(nmf selection)" "tests/calc_test.sh"
ok "...chosen by name"                              "$(nmf selection_source)" "name"
ok "...and the rest of the suite did not"           "$([[ -f "$REG/nm-named.other" ]] && echo ran || echo skipped)" "skipped"

# No way to narrow here, so the whole suite runs as it always did.
nmrepo nm-plain
bash "$PROVE" --base "$NMB" >/dev/null 2>&1
ok "with no way to narrow, the whole suite still runs" \
   "$(nmf selection_source; [[ -f "$REG/nm-plain.other" ]] && echo ran)" "fallback
ran"

nmrepo nm-broken './no-such-runner {tests}'
bash "$PROVE" --base "$NMB" >/dev/null 2>&1
ok "a narrowed run that fails is retried on the whole suite" \
   "$(nmf result; nmf selection_source)" "NO_TEST_CHANGED
fallback"

nmrepo nm-certified 'bash {tests}'
printf 'certified\n' > .claude/exloom-lane; git add -A >/dev/null 2>&1; git commit -qm lane >/dev/null 2>&1
bash "$PROVE" --base "$NMB" >/dev/null 2>&1
ok "the Certified lane keeps the whole suite" \
   "$([[ -f "$REG/nm-certified.other" ]] && echo ran || echo skipped)" "ran"

section "the proof narrows on Maven, Go and Cargo"

# Stand-in runners: each logs its arguments and runs only the shell "tests" it was
# asked for, so the narrowed command is checked by what it actually ran.
SKB="$REG/stack-bin"; rm -rf "$SKB"; mkdir -p "$SKB"
cat > "$SKB/go" <<'EOF'
#!/usr/bin/env bash
echo "go $*" >> "$SKLOG"; [[ -n "${SKFAIL:-}" ]] && exit 1
for a in "$@"; do case "$a" in ./*) for t in "$a"/*_test.go; do bash "$t" || exit 1; done ;; esac; done
EOF
cat > "$SKB/cargo" <<'EOF'
#!/usr/bin/env bash
echo "cargo $*" >> "$SKLOG"; [[ -n "${SKFAIL:-}" ]] && exit 1
while [[ $# -gt 0 ]]; do [[ "$1" == --test ]] && { bash "tests/$2.rs" || exit 1; shift; }; shift; done
EOF
chmod +x "$SKB/go" "$SKB/cargo"
skrepo() {   # skrepo <name> <stack> <test-path>
  local d="$REG/$1" t="$3"; rm -rf "$d"; mkdir -p "$d/src" "$d/.claude" "$(dirname "$d/$t")"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null; git config user.email t@e.com; git config user.name t
  : > .claude/exloom-gate.enabled
  SKLOG="$d.log"; rm -f "$SKLOG"; export SKLOG
  case "$2" in
    go)    : > go.mod ;;
    cargo) : > Cargo.toml ;;
    maven) : > pom.xml
           printf '#!/usr/bin/env bash\necho "mvnw $*" >> "$SKLOG"; [[ -n "${SKFAIL:-}" ]] && exit 1\nfor a in "$@"; do case "$a" in -Dtest=*) for c in $(echo "${a#-Dtest=}" | tr , " "); do bash "$(git ls-files | grep "/$c.java$")" || exit 1; done ;; esac; done\n' > mvnw
           chmod +x mvnw ;;
  esac
  printf 'for t in $(git ls-files | grep -E "_test.go$|^tests/.*rs$|Test.java$|^src/.*rs$"); do bash "$t" || exit 1; done\n' > .claude/exloom-test-command
  printf 'echo 4\n' > src/calc.sh
  printf '[ "$(bash src/calc.sh)" = 4 ]\n' > "$t"
  printf 'echo ran >> "%s"\n' "$d.other" > "$(dirname "$t")/other_$(basename "$t")"
  rm -f "$d.other"
  git add -A >/dev/null 2>&1; git update-index --chmod=+x mvnw >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1
  NMB="$(git rev-parse HEAD)"; NMJ=".claude/reviews/main.verdicts/proof.json"
  printf 'echo 5\n' > src/calc.sh; printf '[ "$(bash src/calc.sh)" = 5 ]\n' > "$t"
  git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
}
skprove() { PATH="$SKB:$PATH" bash "$PROVE" --base "$NMB" >/dev/null 2>&1; }
skf() { sed -n "s/.*\"$1\":\"\([^\"]*\)\".*/\1/p" "$NMJ" | tail -1; }

skrepo sk-maven maven src/test/java/x/CalcTest.java; skprove
ok "maven: the proof concludes PROVED"          "$(skf result)" "PROVED"
ok "...narrowed from the diff"                  "$(skf selection_source)" "diff"
ok "...running the touched class"               "$(grep -c -- '-Dtest=CalcTest ' "$SKLOG" | grep -qv '^0$' && echo yes)" "yes"
ok "...without failing on a module that lacks it" "$(grep -c 'failIfNoSpecifiedTests=false' "$SKLOG" | grep -qv '^0$' && echo yes)" "yes"
ok "...and not the rest of the suite"           "$([[ -f "$REG/sk-maven.other" ]] && echo ran || echo skipped)" "skipped"

skrepo sk-go go calc/calc_test.go; skprove
ok "go: the proof concludes PROVED"             "$(skf result)" "PROVED"
ok "...narrowed from the diff"                  "$(skf selection_source)" "diff"
ok "...running the touched package"             "$(grep -cx 'go test -count=1 ./calc' "$SKLOG" | grep -qv '^0$' && echo yes)" "yes"

skrepo sk-cargo cargo tests/calc.rs; skprove
ok "cargo: the proof concludes PROVED"          "$(skf result)" "PROVED"
ok "...narrowed from the diff"                  "$(skf selection_source)" "diff"
ok "...running the touched integration test"    "$(grep -cx 'cargo test --test calc' "$SKLOG" | grep -qv '^0$' && echo yes)" "yes"
ok "...and not the rest of the suite"           "$([[ -f "$REG/sk-cargo.other" ]] && echo ran || echo skipped)" "skipped"

skrepo sk-cargo-nested cargo tests/common/calc.rs; skprove
ok "cargo: a test below tests/ cannot be named with --test, so the whole suite runs" \
   "$(skf result; skf selection_source)" "PROVED
fallback"

skrepo sk-go-broken go calc/calc_test.go; SKFAIL=1 skprove
ok "a narrowed Go run that fails is retried on the whole suite" \
   "$(skf result; skf selection_source)" "PROVED
fallback"

skrepo sk-maven-broken maven src/test/java/x/CalcTest.java; SKFAIL=1 skprove
ok "a narrowed Maven run that fails is retried on the whole suite" \
   "$(skf result; skf selection_source)" "PROVED
fallback"
unset SKLOG

section "running the test file directly hands off to the parallel runner"

HOD="$REG/handoff"; rm -rf "$HOD"; mkdir -p "$HOD"
cp "$HOOKS_ABS/../../../scripts/test-exloom-gate.sh" "$HOD/test-exloom-gate.sh"
printf 'echo "handed off: $*"\n' > "$HOD/test-all.sh"
ok "a direct run goes to test-all.sh" "$(bash "$HOD/test-exloom-gate.sh" --only x 2>&1 | head -1)" "handed off: --only x"
{ sed -n '1,/^\[\[ "\${0##\*\/}" == test-exloom-gate.sh/p' "$HOD/test-exloom-gate.sh"; echo 'echo stayed'; } > "$HOD/section-copy.sh"
ok "a copy under another name does not" "$(bash "$HOD/section-copy.sh" 2>&1 | tail -1)" "stayed"

section "no unpinned launcher ships in the plugin"

# npx and uvx fetch and run whatever the registry serves, which is a launcher
# the project never installed. The directory portal blocks them, 6.0.7 removed
# them once, and the proof adapters put them back — so the validator now owns
# this rather than a reviewer's memory.
XDIR="$(cd "$HOOKS_ABS/.." && pwd)"
LAUNCH_RE='(^|[^A-Za-z-])(npx|uvx)[[:space:]]|@latest'
ok "no shipped file launches with npx or uvx, or pins @latest" \
   "$(grep -rlE "$LAUNCH_RE" "$XDIR" --include='*.sh' --include='*.md' --include='*.json' 2>/dev/null \
      | grep -v '/templates/' | sed "s|$XDIR/||" | tr '\n' ' ')" ""

# The validator must own it, or the next adapter reintroduces it.
VP="$(cd "$HOOKS_ABS/../../.." && pwd)/scripts/validate-plugin.sh"
ok "validate-plugin.sh checks for it"  "$([[ "$(grep -c 'npx' "$VP")" -ge 1 ]] && echo yes || echo no)" "yes"
NXP="$REG/npx-probe"; rm -rf "$NXP"; mkdir -p "$NXP"
printf 'FASTCMD="npx tsc --noEmit"\n' > "$NXP/bad.sh"
ok "...and the pattern it uses catches a real one" \
   "$(grep -rlE "$LAUNCH_RE" "$NXP" | wc -l | tr -d ' ')" "1"
printf 'run ./node_modules/.bin/tsc --noEmit\n' > "$NXP/bad.sh"
ok "...without catching a local binary" \
   "$(grep -rlE "$LAUNCH_RE" "$NXP" | wc -l | tr -d ' ')" "0"


section "the selection command is derived once, proved, and then used mechanically"

# The built-in adapters are guesses about syntax exloom cannot run. Setup can
# work the command out for this repo, prove it on a real test file, and commit
# it — model judgement once, determinism on every proof after.
SUP="$HOOKS_ABS/../skills/exloom-setup/SKILL.md"
XLM="$HOOKS_ABS/../skills/exloom/SKILL.md"
ok "setup derives a selection command"        "$(grep -c 'exloom-test-select' "$SUP")" "$(grep -c 'exloom-test-select' "$SUP")"
ok "...and mentions it at all"                "$([[ "$(grep -c 'exloom-test-select' "$SUP")" -ge 1 ]] && echo yes || echo no)" "yes"
ok "...with a {tests} placeholder"            "$([[ "$(grep -c '{tests}' "$SUP")" -ge 1 ]] && echo yes || echo no)" "yes"
ok "...dry-run before it is written"          "$([[ "$(grep -ci 'dry.run' "$SUP")" -ge 1 ]] && echo yes || echo no)" "yes"
ok "...writing nothing when the dry run fails" "$([[ "$(grep -ci 'writes nothing\|write nothing' "$SUP")" -ge 1 ]] && echo yes || echo no)" "yes"
ok "...on its own branch, through a PR"       "$([[ "$(grep -ci 'pull request' "$SUP")" -ge 2 ]] && echo yes || echo no)" "yes"

# Prompt files earn their length; a change may not spend more of it.
ok "exloom-setup.md is no longer than it was" \
   "$([[ "$(wc -w < "$SUP")" -le 1033 ]] && echo yes || echo no)" "yes"
ok "exloom.md is no longer than it was" \
   "$([[ "$(wc -w < "$XLM")" -le 820 ]] && echo yes || echo no)" "yes"


section "the docs describe the plugin that actually ships"

# A reader's first impression is the inventory, and it was wrong for a whole
# release: it still said 10 skills and 4 agents after a skill and an agent were
# added. Counting is the validator's job, not a reviewer's.
XR="$HOOKS_ABS/.."
RDM="$XR/README.md"; HIW="$XR/HOW-IT-WORKS.md"
cnt() { printf '%s' "$(printf '%s\n' "$@" | grep -c .)"; }
ok "README names the skills it ships" \
   "$(sed -n 's/.*\*\*\([0-9]*\) skills\*\*.*/\1/p' "$RDM" | head -1)" \
   "$(ls -d "$XR"/skills/*/ 2>/dev/null | wc -l | tr -d ' ')"
ok "...the agents"  "$(sed -n 's/.*\*\*\([0-9]*\) agents\*\*.*/\1/p' "$RDM" | head -1)" \
   "$(ls "$XR"/agents/*.md 2>/dev/null | wc -l | tr -d ' ')"
ok "...the scripts" "$(sed -n 's/.*\*\*\([0-9]*\) scripts\*\*.*/\1/p' "$RDM" | head -1)" \
   "$(ls "$XR"/scripts/*.sh 2>/dev/null | wc -l | tr -d ' ')"
ok "...and the templates" "$(sed -n 's/.*\*\*\([0-9]*\) templates\*\*.*/\1/p' "$RDM" | head -1)" \
   "$(ls "$XR"/templates/*.md 2>/dev/null | wc -l | tr -d ' ')"

# HOW-IT-WORKS.md is what plugin.json points at as the documentation, and it
# claims to carry every step. A step it does not name is a step nobody can read
# about when /exloom stops on it.
MISSING=""
while IFS= read -r st; do
  [[ -n "$st" ]] || continue
  grep -q -- "$st" "$HIW" || MISSING="$MISSING $st"
done < <(sed -n '/^exloom_next_step() {/,/^}/p' "$LIB_ABS" | grep -oE 'echo [a-z-]+' | awk '{print $2}' | sort -u)
ok "every step exloom_next_step returns is documented" "$MISSING" ""

# The new work is only real to a reader if it is written down.
for t in fixing-bugs spec-reviewer fast-check; do
  ok "the README names $t" "$([[ "$(grep -c -- "$t" "$RDM")" -ge 1 ]] && echo yes || echo no)" "yes"
done

section "re-find disposition: next-line keyword, and legacy checklists"

subrepo disp
LD=".claude/reviews/feat/plan.verdicts"; mkdir -p "$LD"
printf '{"round":1,"agent":"l1-reviewer","severity":"HIGH","scope":"IN-SCOPE","cite":"src/a.go:10","fingerprint":"HIGH|a.go|nullderef","head":"h","at":"t"}\n{"round":2,"agent":"l1-reviewer","severity":"HIGH","scope":"IN-SCOPE","cite":"src/a.go:20","fingerprint":"HIGH|a.go|nullderef","head":"h","at":"t"}\n' > "$LD/l1-reviewer.findings.jsonl"
DCHK=".claude/reviews/feat/plan.md"

printf '# checklist\n' > "$DCHK"
CHECKLIST_CONTENT="$(cat "$DCHK")" exloom_check_refinds "$DCHK" HEAD "test" 2>/dev/null
ok "undisposed re-find -> blocked" "$?" "2"

printf '# checklist\n\n## Re-finds\n- src/a.go:10\n  FIXED THE CLASS: property test over every branch.\n\n## Other\n' > "$DCHK"
CHECKLIST_CONTENT="$(cat "$DCHK")" exloom_check_refinds "$DCHK" HEAD "test" 2>/dev/null
ok "keyword on the NEXT line disposes it" "$?" "0"

printf '# legacy checklist\n\n## L1 code review\n- src/a.go:10 — fixed\n' > "$DCHK"
CHECKLIST_CONTENT="$(cat "$DCHK")" exloom_check_refinds "$DCHK" HEAD "test" 2>/dev/null
ok "legacy checklist (no ## Re-finds) still disposable" "$?" "0"

cd "$WORK" || exit 1

section "round-3 blockers: forgery, binding, writing ABOUT the guarded path"

# Matching command TEXT rather than command TARGETS denies anything that merely
# MENTIONS the guarded path — a commit message about the guard, a note written
# into a heredoc, this test file itself. Content and targets are different
# things, and only the target decides.
GVP=".claude/reviews/feat/x"
GV="${GVP}.verdicts/l1-reviewer.json"
jbash() { python3 -c "
import json,sys
print(json.dumps({'tool_name':'Bash','tool_input':{'command':sys.argv[1]}}))" "$1"; }

ok "a commit message naming the path -> allowed" \
   "$(deny "$(jbash "git commit -m 'fix the ${GV} guard'")")" "0"
ok "a heredoc body naming the path -> allowed" \
   "$(deny "$(jbash "cat > notes.md <<EOF
see ${GV}
EOF")")" "0"
ok "a redirect INTO the path -> still denied" \
   "$(deny "$(jbash "echo {} > ${GV}")")" "2"
ok "a quoted target -> still denied" \
   "$(deny "$(jbash "echo x | tee \"${GV}\"")")" "2"

section "a shell redirection is not a refspec"

# `git push origin 2>&1` must not parse as a push of a branch named `2>&1`. It
# would make the block message tell the author to run /review-init for a branch
# that does not exist — an argument-parsing slip that reads to them as a review
# failure.
pt() { exloom_push_target_branches "$1" | tr '\n' ' ' | sed 's/ $//'; }
ok "git push origin 2>&1 -> no refspec"          "$(pt 'git push origin 2>&1')" ""
ok "git push -u origin 2>&1 -> no refspec"       "$(pt 'git push -u origin 2>&1')" ""
ok "git push origin 1>&2 -> no refspec"          "$(pt 'git push origin 1>&2')" ""
ok "git push origin &>out.txt -> no refspec"     "$(pt 'git push origin &>out.txt')" ""
ok "git push origin >out 2>&1 -> no refspec"     "$(pt 'git push origin >out 2>&1')" ""
ok "git push origin main:feat/z 2>&1 -> main"    "$(pt 'git push origin main:feat/z 2>&1')" "main"
# And the forms that were already right must stay right.
ok "git push origin feat/z 2>&1 -> feat/z"       "$(pt 'git push origin feat/z 2>&1')" "feat/z"
ok "git push origin HEAD -> HEAD"                "$(pt 'git push origin HEAD')" "HEAD"
ok "git push origin other-branch -> other-branch" "$(pt 'git push origin other-branch')" "other-branch"

section "ASYNC dispatch: PostToolUse fires at LAUNCH, before any report exists"

# The payload of an async launch, verbatim. It carries no report at all, because
# the reviewer has not run yet.
#
# Recording that as UNKNOWN would block every async dispatch with no path
# forward. UNKNOWN must mean "the reviewer stated no verdict" — their omission,
# and blocking. It must not mean "no verdict was observable at this event", which
# is exloom's blindness. So the receipt records only what WAS observed: a
# launch.
subrepo asyncdisp
ADV=".claude/reviews/feat/plan.verdicts"
rm -rf .claude/reviews
printf '%s' '{"session_id":"s","cwd":"/x","hook_event_name":"PostToolUse","tool_name":"Agent","tool_input":{"description":"review","prompt":"review the diff","subagent_type":"exloom:l1-reviewer"},"tool_response":{"isAsync":true,"status":"async_launched","agentId":"a1","description":"review","resolvedModel":"claude-opus-5","outputFile":"/tmp/a1.output","canReadOutputFile":true},"tool_use_id":"t1","duration_ms":4}' \
  | rv_shim >/dev/null 2>&1
ok "async launch -> a receipt is still written" \
   "$([[ -f "$ADV/l1-reviewer.json" ]] && echo yes || echo no)" "yes"
ok "async launch -> NO verdict key (not UNKNOWN)" \
   "$(grep -c '"verdict"' "$ADV/l1-reviewer.json" 2>/dev/null | head -1)" "0"
ok "async launch -> the dispatch commit is recorded" \
   "$(grep -c "$(git rev-parse HEAD)" "$ADV/l1-reviewer.json" 2>/dev/null | head -1)" "1"

ok "async launch -> the line is marked as a dispatch, not a conclusion" \
   "$(grep -c '"dispatch":true' "$ADV/l1-reviewer.json" 2>/dev/null | head -1)" "1"

# And the consequence that matters. A launch is not a review: if the reviewer's
# report never reaches exloom, this line is the only one on file, and letting it
# through means an unread review satisfies the gate. The common cause is a
# subagent given a NAME, which reports through the mailbox rather than the tool
# result, so no completion line is ever written and the launch stands alone.
ACL=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$ACL")"
printf '# c\n' > "$ACL"; git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1
ACL_OUT="$(exloom_check_verdicts "$ACL" 1 HEAD "$(git rev-parse HEAD)" "test" 2>&1)"; ACL_RC=$?
ok "...and a dispatch-only receipt BLOCKS - a launch is not a review" "$ACL_RC" "2"
ok "...and the block says the report never arrived" \
   "$(printf '%s' "$ACL_OUT" | grep -c 'never reached exloom' | head -1)" "1"
ok "...and it names the cause a session can act on" \
   "$(printf '%s' "$ACL_OUT" | grep -c 'without a name' | head -1)" "1"

# An older receipt carries no dispatch marker either, and is refused for the same
# reason: the marker says which version wrote the line, not whether a conclusion
# was recorded, and only the second question decides anything.
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","at":"2026-01-01T00:00:00Z","session":"s"}\n' \
  "$(git rev-parse HEAD)" > "$ADV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm pre >/dev/null 2>&1
exloom_check_verdicts "$ACL" 1 HEAD "$(git rev-parse HEAD)" "test" >/dev/null 2>&1
ok "...and an unmarked one is refused the same way" "$?" "2"

# The completion line lands after the launch line. The verdict wins; the marker
# on the earlier line must not poison it.
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","dispatch":true,"at":"2026-01-01T00:00:00Z","session":"s"}\n{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","at":"2026-01-01T00:01:00Z","session":"s"}\n' \
  "$(git rev-parse HEAD)" "$(git rev-parse HEAD)" > "$ADV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm done >/dev/null 2>&1
exloom_check_verdicts "$ACL" 1 HEAD "$(git rev-parse HEAD)" "test" >/dev/null 2>&1
ok "...and a completion after the launch clears it" "$?" "0"

# The direction that matters most: a launch line must never rescue a REJECTED one.
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES","at":"2026-01-01T00:00:00Z","session":"s"}\n{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","dispatch":true,"at":"2026-01-01T00:01:00Z","session":"s"}\n' \
  "$(git rev-parse HEAD)" "$(git rev-parse HEAD)" > "$ADV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm rej >/dev/null 2>&1
exloom_check_verdicts "$ACL" 1 HEAD "$(git rev-parse HEAD)" "test" >/dev/null 2>&1
ok "...and a launch after a REJECTED does not rescue it" "$?" "2"

# A report that IS present but states no verdict is still UNKNOWN, still blocks.
rm -rf .claude/reviews
python3 -c "
import json
print(json.dumps({'tool_name':'Task','session_id':'s',
 'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':'review'},
 'tool_response':[{'type':'text','text':'I looked at it and it seems fine.'}]}))" \
 | rv_shim >/dev/null 2>&1
ok "a real report with no VERDICT line -> no verdict, a launch" \
   "$(cat "$ADV/l1-reviewer.json" 2>/dev/null | grep -c '"verdict":')" "0"

section "CONTRACT: every template placeholder is enforced, every alternation is written"

TPL="$(cd "$(dirname "$LIB_ABS")/../../../scripts/fixtures" && pwd)/legacy-review-checklist.md"
PRE="$(sed -n "s/^  placeholder_re='\(.*\)'$/\1/p" "$LIB_ABS")"
ok "placeholder_re extracted from lib.sh" "$([[ -n "$PRE" ]] && echo yes || echo no)" "yes"

# Every <...> token the template ships must be matched, or the section it guards
# is silently optional: the checklist looks complete and the gate never asked.
unmatched=0
while IFS= read -r tok; do
  [[ -n "$tok" ]] || continue
  # Intentional orphans, each for a stated reason:
  #   <branch-name>, <one sentence>, <N>  — substituted by /review-init, cosmetic
  #   <who-attests>                        — filled by /review-complete
  #   <file:line>                          — Re-finds LEGEND, which lives in an HTML
  #     comment above the heading precisely so it is outside the scanned section;
  #     enforcing it would block every branch that legitimately has no re-finds.
  case "$tok" in '<branch-name>'|'<one sentence>'|'<N>'|'<who-attests>'|'<file:line>') continue ;; esac
  printf '%s\n' "$tok" | grep -Eq "$PRE" || { unmatched=$((unmatched+1)); echo "    UNENFORCED: $tok" >&2; }
done < <(grep -oE '<[^>]+>' "$TPL" | sort -u)
ok "every template placeholder is enforced by placeholder_re" "$unmatched" "0"

# And the reverse: an alternation with no writer blocks on text nobody produces.
noWriter=0
for alt in 'expected-result' 'exact steps' 'reviewed-sha' 'ai-assisted' 'model-id' 'directed-by' 'base-sha' 'attested-date'; do
  grep -qF -- "$alt" "$TPL" || { noWriter=$((noWriter+1)); echo "    NO WRITER: $alt" >&2; }
done
ok "every checked alternation has a writer in the template" "$noWriter" "0"

# Paths named in block messages must exist where they are named.
BAD=0
while IFS= read -r ref; do
  [[ -n "$ref" ]] || continue
  [[ -f "$(dirname "$LIB_ABS")/../$ref" ]] || { BAD=$((BAD+1)); echo "    MISSING: $ref" >&2; }
done < <(grep -rhoE 'scripts/[a-z-]+\.sh' "$HOOKS_ABS"/*.sh | sort -u)
ok "every scripts/*.sh named in a hook exists in the plugin" "$BAD" "0"

cd "$WORK" || exit 1

section "prove-change-is-tested (author-side, before review)"

# The three shapes this check exists to catch before review starts: a decorative
# assertion, a write-path test with no read-path test, and a test task that
# reports UP-TO-DATE and never runs.

# A. A test that genuinely notices the change -> PROVED.
proofrepo good 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf 'echo 5\n' > src/calc.sh
printf 'v=$(bash src/calc.sh); [ "$v" = "5" ]\n' > tests/calc_test.sh
ok "a test that notices the change -> PROVED" "$(prove "$B")" "0"
ok "...and the PROVED receipt is actually written" "$(proofres)" "PROVED"

# B. An assertion too weak to notice anything — a check that the result is
#    non-empty, which is true before and after the change.
proofrepo weak 'v=$(bash src/calc.sh); [ -n "$v" ]' 'echo 4'; B="$BASESHA"
printf 'echo 5\n' > src/calc.sh
printf 'v=$(bash src/calc.sh); [ -n "$v" ]  # still only checks non-empty\n' > tests/calc_test.sh
ok "a decorative assertion -> NOT PROVED" "$(prove "$B")" "1"
ok "...and the receipt says NOT_PROVED, not nothing" "$(proofres)" "NOT_PROVED"

# C. Source changed, no test touched at all.
proofrepo notest 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf 'echo 5\n' > src/calc.sh
ok "source changed with no test, uncommitted -> commit first, no receipt" "$(prove "$B"; proofres)" "2"
git add -A >/dev/null 2>&1; git commit -qm five >/dev/null 2>&1
ok "source changed with no test and the suite fails -> NOT PROVED" "$(prove "$B")" "1"

# D. Docs-only changes have nothing to prove.
proofrepo docsonly 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf '# notes\n' > README.md
ok "docs-only change -> nothing to prove" "$(prove "$B")" "2"

# E. The working tree must be untouched — everything runs in a throwaway worktree.
cd "$REG/weak" || exit 1
BEFORE="$(git status --porcelain | sort)"
bash "$PROVE" --base "$(git rev-parse HEAD)" >/dev/null 2>&1
ok "working tree unchanged by the proof run" "$(git status --porcelain | sort)" "$BEFORE"
ok "no worktree left behind" "$(git worktree list | grep -c exloom-proof || true)" "0"

cd "$WORK" || exit 1

section "lanes: rigour earned by stakes, not imposed by process"

# Tiers scale review DEPTH and are derived from the diff. They do not scale
# CEREMONY, and ceremony is what a small change cannot afford — a single strict
# lane means the same ten steps for a null check and for a subsystem.
subrepo lanes

ok "no marker -> standard, so nothing changes for an existing repo" "$(exloom_repo_lane)" "standard"
printf 'sprint\n' > .claude/exloom-lane
ok "an UNCOMMITTED lane file is ignored" "$(exloom_repo_lane)" "standard"
git add -A >/dev/null 2>&1; git commit -qm lane >/dev/null 2>&1
ok "...and honoured once committed" "$(exloom_repo_lane)" "sprint"
printf 'nonsense\n' > .claude/exloom-lane; git add -A >/dev/null 2>&1; git commit -qm junk >/dev/null 2>&1
ok "junk falls back to standard, never to the weakest lane" "$(exloom_repo_lane)" "standard"
git rm -q --cached .claude/exloom-lane >/dev/null 2>&1; rm -f .claude/exloom-lane
git add -A >/dev/null 2>&1; git commit -qm rmlane >/dev/null 2>&1

ok "checklist declares the lane" \
   "$(printf '**Tier:** 1\n**Lane:** sprint\n' | exloom_declared_lane)" "sprint"
ok "...case-insensitively" \
   "$(printf '**Lane:** Certified\n' | exloom_declared_lane)" "certified"
ok "no Lane line -> empty, so the repo default applies" \
   "$(printf '**Tier:** 1\n' | exloom_declared_lane)" ""
ok "an invented lane is not a lane" \
   "$(printf '**Lane:** yolo\n' | exloom_declared_lane)" ""

# Sprint caps the CEREMONY, never the tier of record — the tier describes the
# diff, and lying about it would corrupt every other check that reads it.
ok "sprint caps ceremony at tier 1"      "$(exloom_effective_tier 2 sprint)" "1"
ok "...and never RAISES a lower tier"    "$(exloom_effective_tier 0 sprint)" "0"
ok "standard leaves the tier alone"      "$(exloom_effective_tier 2 standard)" "2"
ok "certified leaves the tier alone"     "$(exloom_effective_tier 3 certified)" "3"

# The reviewer set follows the effective tier, so a Sprint branch on a 6-file diff
# asks for L1 instead of L1 + adversarial...
ok "tier 2 normally wants two reviewers" \
   "$(exloom_required_reviewers "$(exloom_effective_tier 2 standard)")" "l1-reviewer adversarial-reviewer"
ok "...and one on the Sprint lane" \
   "$(exloom_required_reviewers "$(exloom_effective_tier 2 sprint)")" "l1-reviewer"
# ...but a SAFETY check is not ceremony and no lane turns it off.
ok "the security surface still applies on Sprint" \
   "$(exloom_required_reviewers "$(exloom_effective_tier 2 sprint)" security)" "l1-reviewer security-auditor"

# Sprint is refused at Tier 3. The tier is derived from the diff, so a migration
# cannot be re-labelled a weekend spike — "earned by stakes" has to cut both ways
# or it is a bypass with a nicer name.
LCL=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$LCL")"
lchk() { exloom_validate_checklist "$LCL" HEAD 1 "test" >/dev/null 2>&1; echo $?; }
lmsg() { exloom_validate_checklist "$LCL" HEAD 1 "test" 2>&1 >/dev/null; }
printf '**Tier:** 3\n**Lane:** sprint\n' > "$LCL"; pchoose "$LCL" quick-fix Yes
ok "Sprint at Tier 3 -> blocked" "$(lchk)" "2"
ok "...and the message says why the lane is refused, not the tier" \
   "$(lmsg | grep -c 'There is no Sprint lane at Tier 3' | head -1)" "1"
printf '**Tier:** 2\n**Lane:** sprint\n' > "$LCL"
ok "Sprint at Tier 2 -> allowed past the lane check" \
   "$(lmsg | grep -c 'no Sprint lane at Tier 3' | head -1)" "0"

pchoose "$LCL" quick-fix No
# Certified has no escape hatches, and that is checked BEFORE signed provenance —
# otherwise an author with a fixable content problem is shown an environment
# problem they may not be able to fix at all.
printf '**Tier:** 1\n**Lane:** certified\n\n## Escape hatches used\n- Skipped: smoke test — headless box\n' > "$LCL"
ok "an escape hatch on Certified -> blocked" "$(lchk)" "2"
ok "...naming the lane, not the missing signature" \
   "$(lmsg | grep -c 'Certified lane, which has no escape hatches' | head -1)" "1"
ok "...and quoting the skip it found" \
   "$(lmsg | grep -c 'smoke test — headless box' | head -1)" "1"
printf '**Tier:** 1\n**Lane:** certified\n\n## Escape hatches used\n- [x] None (default)\n' > "$LCL"
ok "no escape hatch on Certified -> past that check" \
   "$(lmsg | grep -c 'has no escape hatches' | head -1)" "0"
# A recorded round-cap answer is a decision the user made, not a step skipped.
printf '**Tier:** 1\n**Lane:** certified\n\n## Escape hatches used\n- User approved at round cap — minors only\n' > "$LCL"
ok "a round-cap answer is not an escape hatch on Certified" \
   "$(lmsg | grep -c 'has no escape hatches' | head -1)" "0"

# Standard is unchanged by all of this.
printf '**Tier:** 3\n**Lane:** standard\n\n## Escape hatches used\n- Skipped: smoke test — headless box\n' > "$LCL"
ok "Standard still accepts a documented skip at Tier 3" \
   "$(lmsg | grep -c 'has no escape hatches' | head -1)" "0"

cd "$WORK" || exit 1

section "a javadoc paragraph break is not a pointer dereference"

# A bare `*` line is how every javadoc block separates paragraphs. It strips to
# `*`, which does not match the `'* '*` continuation case (that needs a trailing
# space) and does hit the `'*'*` guard that exists so `*p = x` counts as code.
# Without a case for it, any javadoc edit containing a paragraph break scores
# behavioural — invalidating every reviewer receipt on the branch and mandating
# another round for a comment.
subrepo javadoc noorigin
cat > src/A.java <<'JAVA'
/**
 * A thing.
 */
class A { int x = 1; }
JAVA
git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
cat > src/A.java <<'JAVA'
/**
 * A thing.
 *
 * <p>And a second paragraph, which needs a bare star between them.
 */
class A { int x = 1; }
JAVA
git add -A >/dev/null 2>&1; git commit -qm doc >/dev/null 2>&1
ok "a javadoc paragraph break is inert" \
   "$(exloom_diff_is_behavioural HEAD~1 HEAD && echo behavioural || echo inert)" "inert"

# The guard it sits behind still has to work: a dereference is code.
printf 'int f(int *p){\n  return 1;\n}\n' > src/b.c
git add -A >/dev/null 2>&1; git commit -qm cbase >/dev/null 2>&1
printf 'int f(int *p){\n  *p = 3;\n  return 1;\n}\n' > src/b.c
git add -A >/dev/null 2>&1; git commit -qm deref >/dev/null 2>&1
ok "...and a pointer dereference is still code" \
   "$(exloom_diff_is_behavioural HEAD~1 HEAD && echo behavioural || echo inert)" "behavioural"

cd "$WORK" || exit 1

section "a receipt goes to the repo the REVIEW is about, not the session's cwd"

subrepo receiptrepo noorigin
printf 'x\n' > src/a.java; git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
GATED="$PWD"; GH="$(git rev-parse HEAD)"

mkdir -p "$REG/elsewhere" && cd "$REG/elsewhere"
git init -q -b main . >/dev/null 2>&1
git config user.email t@e.com; git config user.name t
printf 'y\n' > f.txt; git add -A >/dev/null 2>&1; git commit -qm x >/dev/null 2>&1

# The reviewer names the commit it read. From a repo that does not contain it
# the script refuses, so a review of one repo cannot vouch for another.
bash "$HOOKS_ABS/../scripts/record-verdict.sh" --agent l1-reviewer --verdict REJECTED \
  --round-needed YES --head "$GH" >/dev/null 2>"$REG/quiet.err"
ok "a head this repo does not contain is refused" "$?" "2"
ok "...saying why, never silent" "$(grep -c 'does not name a commit' "$REG/quiet.err")" "1"
ok "...and nothing is written into the session's own repo" \
   "$([ -d .claude/reviews ] && echo wrote || echo clean)" "clean"

( cd "$GATED" && bash "$HOOKS_ABS/../scripts/record-verdict.sh" --agent l1-reviewer --verdict REJECTED \
    --round-needed YES --head "$GH" >/dev/null 2>&1 )
ok "run where the review happened, the receipt lands there" \
   "$(sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p' "$GATED/.claude/reviews/feat/plan.verdicts/l1-reviewer.json" | tail -1)" "REJECTED"

cd "$WORK" || exit 1

section "the round a finding belongs to is derived, never read from a state file"

# The round has to come from the receipts themselves. Reading it from a state
# file nothing writes lands every finding in round 0, and two things then fail
# quietly: the severity trend collapses to one bucket, and the same defect found
# in three passes counts as three open criticals — so the cap reports "3 critical
# findings" beside a single cite.
subrepo rounds noorigin
printf 'x\n' > src/a.java; git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
for i in 1 2 3; do
  printf 'r%s\n' "$i" > src/a.java; git commit -aqm "r$i" >/dev/null 2>&1
  python3 -c "
import json
msg = '## Critical\n- src/a.java:1 - the same defect every time\n\nVERDICT: REJECTED (1 items)'
print(json.dumps({'hook_event_name':'SubagentStop','agent_type':'exloom:l1-reviewer',
                  'session_id':'s','last_assistant_message':msg}))" \
    | rv_shim >/dev/null 2>&1
done
git add -A >/dev/null 2>&1; git commit -qm receipts >/dev/null 2>&1
FJ=".claude/reviews/feat/plan.verdicts/l1-reviewer.findings.jsonl"
ok "each pass records its own round, not 0" \
   "$(sed -n 's/.*"round":\([0-9]*\).*/\1/p' "$FJ" | tr '\n' ' ' | sed 's/ *$//')" "1 2 3"
ok "the trend shows three passes, not one bucket" \
   "$(exloom_severity_trend ".claude/reviews/feat/plan.md" HEAD | grep -c '^round ')" "3"
# One defect reported three times is one thing still open.
ok "open criticals counts DEFECTS, not finding lines" \
   "$(exloom_open_criticals ".claude/reviews/feat/plan.md" HEAD)" "1"

cd "$WORK" || exit 1

section "reading a receipt is not writing one"

# Matching a bare `>` anywhere in the command denies two read-only forms:
#
#   ls -1 .claude/reviews/x.verdicts/ 2>/dev/null    a stderr redirect
#   ls .claude/reviews/<branch>.verdicts/            `<branch>` contains a >
#
# The second is the form /review-complete instructs verbatim, so the command
# would be telling people to run something the gate refuses. Over-blocking is
# what teaches people to reach for EXLOOM_REVIEW_SKIP, which costs more than the
# forgery it prevents.
subrepo pvreads noorigin
mkdir -p .claude/reviews/feat
printf 'x\n' > src/a.txt; git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
pv() {
  printf '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":%s}}' \
    "$(python3 -c 'import json,sys;print(json.dumps(sys.argv[1]))' "$1")" \
    | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1
  echo $?
}
ok "a stderr redirect is not a write"        "$(pv 'ls -1 .claude/reviews/feat/x.verdicts/ 2>/dev/null')" "0"
ok "an unsubstituted <branch> is not a write" "$(pv 'ls .claude/reviews/<branch>.verdicts/')" "0"
ok "plain listing still reads"                "$(pv 'ls .claude/reviews/feat/x.verdicts/')" "0"
ok "cat with a discarded stderr still reads"  "$(pv 'cat .claude/reviews/feat/x.verdicts/l1-reviewer.json 2>/dev/null')" "0"
ok "staging a receipt still works"            "$(pv 'git add .claude/reviews/feat/x.verdicts')" "0"
# And every write form must still be denied - the point of the hook.
ok "truncating a receipt is denied"           "$(pv 'echo forged > .claude/reviews/feat/x.verdicts/l1-reviewer.json')" "2"
ok "appending to a receipt is denied"         "$(pv 'echo forged >> .claude/reviews/feat/x.verdicts/l1-reviewer.json')" "2"
ok "redirecting anything into one is denied"  "$(pv 'cat /dev/null > .claude/reviews/feat/x.verdicts/proof.json')" "2"
ok "tee into a receipt is denied"             "$(pv 'tee .claude/reviews/feat/x.verdicts/l1-reviewer.json < /tmp/f')" "2"
ok "removing a receipt is denied"             "$(pv 'rm .claude/reviews/feat/x.verdicts/l1-reviewer.json')" "2"
ok "destroying the reviews tree is denied"    "$(pv 'rm -rf .claude/reviews')" "2"
ok "touching the gate marker is denied"       "$(pv 'touch .claude/exloom-gate.enabled')" "2"

cd "$WORK" || exit 1

section "the fork point is the NEAREST branch, not the first one named"

# Taking the FIRST candidate that resolves — origin/main, else master, else dev —
# breaks in a repo that keeps main as a RELEASE branch and dev as the integration
# branch: the whole release gap lands in the diff, so every branch derives Tier 3
# off somebody else's migration, and Tier 3 has no escape hatch by design.
#
# `git symbolic-ref refs/remotes/origin/HEAD` does not rescue it: it names the
# branch a clone checks out, which is a different question from the branch work
# merges into.
subrepo forkpoint noorigin
printf 'r1\n' > src/a.txt; git add -A >/dev/null 2>&1; git commit -qm r1 >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD          # a release branch, pinned here
for i in 2 3 4 5 6; do
  printf 'r%s\n' "$i" > "src/f$i.java"
  git add -A >/dev/null 2>&1; git commit -qm "dev$i" >/dev/null 2>&1
done
printf 'x\n' > src/migrations_placeholder.txt
mkdir -p db/migrations && printf 'create table t;\n' > db/migrations/001.sql
git add -A >/dev/null 2>&1; git commit -qm "someone elses migration" >/dev/null 2>&1
git update-ref refs/remotes/origin/dev HEAD           # integration branch, far ahead
printf 'class Mine {}\n' > src/Mine.java
git add -A >/dev/null 2>&1; git commit -qm mine >/dev/null 2>&1

ok "the nearest candidate wins, not the first named" \
   "$(exloom_fork_point HEAD)" "$(git rev-parse origin/dev)"
ok "...so the tier describes THIS change, not the release gap" "$(exloom_derive_tier HEAD)" "1"
# What the nearest-candidate rule prevents: with origin/main chosen, the diff
# carries somebody else's migration and the tier is 3 — unescapable, on a
# one-file change.
ok "...where the old rule would have derived 3 off the migration" \
   "$(git diff --name-only "$(git merge-base HEAD origin/main)" HEAD | grep -c 'db/migrations')" "1"
ok "...and the nearest-base diff does not contain it at all" \
   "$(git diff --name-only "$(exloom_fork_point HEAD)" HEAD | grep -c 'db/migrations' || true)" "0"

# A repo whose integration branch is not one of the guessed names. The candidate
# list cannot be made long enough to cover every convention, so a branch may
# record the one it actually forked from - in its own checklist, where a reviewer
# reads it, because a stated base changes what the gate sees.
subrepo forkrecorded noorigin
mkdir -p .claude/reviews/feat
printf 'r1\n' > src/a.txt; git add -A >/dev/null 2>&1; git commit -qm r1 >/dev/null 2>&1
FR_FORK="$(git rev-parse HEAD)"
mkdir -p db/migrations && printf 'create table t;\n' > db/migrations/001.sql
git add -A >/dev/null 2>&1; git commit -qm "someone elses migration" >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
git checkout -q -b dev-deploy "$FR_FORK"
printf 'i\n' > src/i.java; git add -A >/dev/null 2>&1; git commit -qm integ >/dev/null 2>&1
git update-ref refs/remotes/origin/dev-deploy HEAD
git checkout -q -b feat/rec
printf 'class Mine {}\n' > src/Mine.java
printf '**Tier:** 1\n' > .claude/reviews/feat/rec.md
git add -A >/dev/null 2>&1; git commit -qm mine >/dev/null 2>&1

unset _EXLOOM_FP _EXLOOM_FP_TIP
ok "an unguessable integration branch is missed, as before" \
   "$(exloom_fork_point HEAD)" "$FR_FORK"

printf '**Tier:** 1\n**Base branch:** origin/dev-deploy\n' > .claude/reviews/feat/rec.md
git add -A >/dev/null 2>&1; git commit -qm rec >/dev/null 2>&1
unset _EXLOOM_FP _EXLOOM_FP_TIP
ok "a recorded base branch is honoured" \
   "$(exloom_fork_point HEAD)" "$(git rev-parse origin/dev-deploy)"
# The point of honouring it: the foreign commit leaves the diff, so the tier
# stops citing a path this branch never touched.
ok "...so the diff no longer carries the other branch's migration" \
   "$(git diff --name-only "$(exloom_fork_point HEAD)" HEAD | grep -c 'db/migrations' || true)" "0"

# It has to be COMMITTED, like every other thing the gate reads. An uncommitted
# edit that silently changed the derived tier would defeat the reason it lives in
# the checklist rather than in a config file.
printf '**Tier:** 1\n**Base branch:** origin/main\n' > .claude/reviews/feat/rec.md
unset _EXLOOM_FP _EXLOOM_FP_TIP
ok "an uncommitted change to the field is not read" \
   "$(exloom_fork_point HEAD)" "$(git rev-parse origin/dev-deploy)"
git checkout -q -- .claude/reviews/feat/rec.md

# A name that resolves to nothing falls back to the built-in candidates, which
# derive from a FURTHER base and so a HIGHER tier. Safe direction for a typo.
printf '**Tier:** 1\n**Base branch:** origin/does-not-exist\n' > .claude/reviews/feat/rec.md
git add -A >/dev/null 2>&1; git commit -qm bogus >/dev/null 2>&1
unset _EXLOOM_FP _EXLOOM_FP_TIP
ok "an unresolvable recorded base falls back" "$(exloom_fork_point HEAD)" "$FR_FORK"
unset _EXLOOM_FP _EXLOOM_FP_TIP
ok "...and says so rather than failing silently" \
   "$(exloom_fork_point HEAD 2>&1 >/dev/null | grep -c 'not a ref here')" "1"

# The template ships `auto`, meaning "derive it". It is deliberately not a
# <placeholder>: leaving the base unstated is a valid end state, not a gap
# somebody must fill, so it must not read as an unfinished checklist.
printf '**Tier:** 1
**Base branch:** auto
' > .claude/reviews/feat/rec.md
git add -A >/dev/null 2>&1; git commit -qm shipped >/dev/null 2>&1
unset _EXLOOM_FP _EXLOOM_FP_TIP
ok "the shipped auto value derives as before" "$(exloom_fork_point HEAD)" "$FR_FORK"
# A leftover placeholder is ignored too, for a checklist written before the
# field existed and edited by hand afterwards.
printf '**Tier:** 1
**Base branch:** <origin/whatever>
' > .claude/reviews/feat/rec.md
git add -A >/dev/null 2>&1; git commit -qm ph >/dev/null 2>&1
unset _EXLOOM_FP _EXLOOM_FP_TIP
ok "a leftover placeholder is ignored" "$(exloom_fork_point HEAD)" "$FR_FORK"

cd "$WORK" || exit 1

# A repo where main IS the integration branch must be unaffected.
subrepo forkpoint_mainonly noorigin
printf 'a\n' > src/a.txt; git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
printf 'b\n' > src/b.txt; git add -A >/dev/null 2>&1; git commit -qm mine >/dev/null 2>&1
ok "main-only repo: unchanged" "$(exloom_fork_point HEAD)" "$(git rev-parse origin/main)"
# A local `main` IS a legitimate candidate, so the no-candidate case needs a repo
# whose only branch is named something else entirely.
ok "no candidate branch at all -> fails rather than guessing a base" \
   "$(cd "$REG" && rm -rf nb && git init -q -b wip nb 2>/dev/null; cd "$REG/nb" && git config user.email t@e.com && git config user.name t && printf 'x\n' > f && git add -A >/dev/null 2>&1 && git commit -qm x >/dev/null 2>&1; exloom_fork_point HEAD >/dev/null 2>&1 && echo found || echo none)" "none"

cd "$WORK" || exit 1

section "criterion coverage is produced by the runner, never by a test's name"

# The criterion-to-test join, done without a per-framework adapter: the ref goes
# in the TEST NAME, and every runner that matters emits JUnit XML. One parser
# instead of one per framework.
#
# A name is hand-written, which is the hole a naive version leaves open: a test
# called "F-012/R-3/AC-2 — …" that asserts nothing still passes, and would report
# the criterion covered — the one number here an author could forge by typing.
# The proof run closes it at no extra cost: a test that passes against the BASE
# source does not notice the change, whatever its name says.
subrepo criteria noorigin
mkdir -p reports
cat > "$REG/criteria/mkreport.sh" <<'MK'
#!/usr/bin/env bash
# Stands in for a test runner. It must PASS at base with the base tests (run 1),
# and fail at base once the new test is staged (run 2) — so it keys off the test
# file's content, exactly as a real suite does.
mkdir -p test-results
new_test=0; grep -q exercises tests/t.txt 2>/dev/null && new_test=1
if [[ $new_test -eq 0 || -f src/feature.txt ]]; then
  cat > test-results/r.xml <<'X'
<testsuite name="s" tests="3">
  <testcase classname="T" name="F-012/R-3/AC-1 — notices the change"/>
  <testcase classname="T" name="F012_R3_AC2 underscore form also notices"/>
  <testcase classname="T" name="F-012/R-9/AC-1 — asserts nothing at all"/>
</testsuite>
X
  exit 0
fi
cat > test-results/r.xml <<'X'
<testsuite name="s" tests="3">
  <testcase classname="T" name="F-012/R-3/AC-1 — notices the change"><failure>no feature</failure></testcase>
  <testcase classname="T" name="F012_R3_AC2 underscore form also notices"><failure>no feature</failure></testcase>
  <testcase classname="T" name="F-012/R-9/AC-1 — asserts nothing at all"/>
</testsuite>
X
exit 1
MK
chmod +x "$REG/criteria/mkreport.sh"
printf 'bash mkreport.sh\n' > .claude/exloom-test-command
mkdir -p tests && printf 'placeholder\n' > tests/t.txt
git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
printf 'the feature\n' > src/feature.txt
printf 'exercises it\n' > tests/t.txt
git add -A >/dev/null 2>&1; git commit -qm change >/dev/null 2>&1

PJ=".claude/reviews/feat/plan.verdicts/proof.json"
bash "$PROVE" >/dev/null 2>&1
crit="$(sed -n 's/.*"criteria":"\([^"]*\)".*/\1/p' "$PJ" 2>/dev/null | tail -1)"
ok "a criterion whose test fails at base and passes with the change is PROVED" \
   "$(printf '%s' "$crit" | grep -c 'F-012/R-3/AC-1' | head -1)" "1"
ok "...and the underscore form resolves to the same ref shape" \
   "$(printf '%s' "$crit" | grep -c 'F-012/R-3/AC-2' | head -1)" "1"
# The lie. This test passes either way, so its name is a claim the run refutes.
ok "a test that passes WITHOUT the change claims a criterion it does not cover" \
   "$(printf '%s' "$crit" | grep -c 'F-012/R-9/AC-1' | head -1)" "0"
ok "...and the run says so out loud, rather than dropping it silently" \
   "$(bash "$PROVE" 2>&1 | grep -c 'CLAIMED but not proved' | head -1)" "1"
ok "the receipt records a PROVED result alongside the criteria" \
   "$(sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p' "$PJ" | tail -1)" "PROVED"

git add -A >/dev/null 2>&1; git commit -qm receipt >/dev/null 2>&1
SPECF="$REG/criteria/F-012-orders.md"
printf 'R-3 · event\nAC-1 · unit\nAC-2 · unit\nAC-3 · unit\nR-9 · event\nAC-1 · unit\n' > "$SPECF"
ok "the spec lists its criteria in ref form" \
   "$(exloom_spec_criteria "$SPECF" | tr '\n' ' ')" "F-012/R-3/AC-1 F-012/R-3/AC-2 F-012/R-3/AC-3 F-012/R-9/AC-1 "
mkdir -p "$REG/criteria/slugify"
printf -- '---\r\nref: F-031\r\nname: slugify\r\n---\r\n\r\nR-1 · event\r\nAC-1 · unit\r\nAC-2 · unit\r\n' > "$REG/criteria/slugify/spec.md"
ok "a spec named elsewhere is read by the ref in its front matter" \
   "$(exloom_spec_criteria "$REG/criteria/slugify/spec.md" | tr '\n' ' ')" "F-031/R-1/AC-1 F-031/R-1/AC-2 "
printf 'R-1 · event\nAC-1 · unit\n' > "$REG/criteria/slugify/plain.md"
ok "...and one with neither a numbered name nor a ref is not read" \
   "$(exloom_spec_criteria "$REG/criteria/slugify/plain.md"; echo "rc=$?")" "rc=1"
ok "the spec-review step converts a spec exloom cannot read" \
   "$(grep -c 'exloom_spec_criteria <spec>` prints nothing, convert it' "$HOOKS_ABS/../skills/exloom/SKILL.md")" "1"
ok "...keeping the original and every criterion" \
   "$(grep -c 'Leave the original file untouched\|Never add or drop a behaviour' "$HOOKS_ABS/../skills/brainstorming/SKILL.md")" "2"
MX="$(exloom_criteria_matrix .claude/reviews/feat/plan.md HEAD "$SPECF")"
ok "matrix: a proved criterion names its test, failing without and passing with" \
   "$(printf '%s\n' "$MX" | grep -c '^| F-012/R-3/AC-1 | T.F-012/R-3/AC-1 — notices the change | yes | yes |$')" "1"
ok "matrix: a criterion whose test passes without the change says so" \
   "$(printf '%s\n' "$MX" | grep -c '^| F-012/R-9/AC-1 | .* | no | yes |$')" "1"
ok "matrix: a criterion with no test is open" \
   "$(printf '%s\n' "$MX" | grep -c '^| F-012/R-3/AC-3 | — | open |')" "1"

section "an additive change is provable by mutation, not by absence"

# The three-run proof is structurally unsatisfiable for a purely additive change:
# every test exercising a new API fails to COMPILE at base. Refusing to call that
# a proof is correct, but it leaves additive work unprovable — and "additive, no
# behaviour change without opt-in" is the shape of most new security controls.
# Mutation asks the same question without needing the code to be absent.
subrepo mutation noorigin
cat > "$REG/mutation/runner.sh" <<'MK'
#!/usr/bin/env bash
# A new API. Passes at base with the base tests; once the new test is staged it
# cannot resolve the symbol, which is a BUILD error rather than an assertion.
new_test=0; grep -q calls tests/t.txt 2>/dev/null && new_test=1
if [[ $new_test -eq 1 && ! -f src/newapi.txt ]]; then
  echo "error: cannot find symbol: newApi" >&2
  exit 1
fi
exit 0
MK
chmod +x "$REG/mutation/runner.sh"
printf 'bash runner.sh\n' > .claude/exloom-test-command
mkdir -p tests && printf 'placeholder\n' > tests/t.txt
git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
printf 'brand new api\n' > src/newapi.txt
printf 'calls the new api\n' > tests/t.txt
git add -A >/dev/null 2>&1; git commit -qm add >/dev/null 2>&1

MJ=".claude/reviews/feat/plan.verdicts/proof.json"
out="$(bash "$PROVE" 2>&1)"
ok "with no mutation command -> NOT_APPLICABLE, not NOT_PROVED" \
   "$(sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p' "$MJ" | tail -1)" "NOT_APPLICABLE"
# The result is only half the record. Without the method a reader cannot tell the
# weakest of the three claims from the strongest.
ok "...and the receipt names the method that produced it" \
   "$(sed -n 's/.*"method":"\([a-z-]*\)".*/\1/p' "$MJ" | tail -1)" "not-applicable"
ok "...and the message names the additive case and the way out" \
   "$(printf '%s' "$out" | grep -c 'PURELY ADDITIVE' | head -1)" "1"

# The repo pins a mutation command. THE CONTRACT IS THE EXIT CODE: every tool has
# its own report format and its own threshold flag, so exloom does not parse and
# does not own the bar.
printf 'bash mutant.sh\n' > .claude/exloom-mutation-command
cat > mutant.sh <<'MK'
#!/usr/bin/env bash
[[ -f .mutants-survive ]] && { echo "2 mutants survived"; exit 1; }
echo "all mutants killed"; exit 0
MK
chmod +x mutant.sh
git add -A >/dev/null 2>&1; git commit -qm mut >/dev/null 2>&1
: > "$MJ"
bash "$PROVE" >/dev/null 2>&1
ok "a pinned mutation command proves an additive change" \
   "$(sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p' "$MJ" | tail -1)" "PROVED_BY_MUTATION"
# The gate reads receipts from the committed ref, so commit it first.
git add -A >/dev/null 2>&1; git commit -qm receipt >/dev/null 2>&1
ok "...and the gate accepts that result" \
   "$(exloom_check_proof ".claude/reviews/feat/plan.md" HEAD "$(git rev-parse HEAD)" "test" >/dev/null 2>&1; echo $?)" "0"

# An UNCOMMITTED mutation command is ignored, for the same reason the test
# command's hash is recorded: a proof that a file nobody reviewed can switch on
# is not a proof.
subrepo mutation_uncommitted noorigin
cat > runner.sh <<'MK'
#!/usr/bin/env bash
new_test=0; grep -q calls tests/t.txt 2>/dev/null && new_test=1
if [[ $new_test -eq 1 && ! -f src/newapi.txt ]]; then
  echo "error: cannot find symbol: newApi" >&2; exit 1
fi
exit 0
MK
chmod +x runner.sh
printf 'bash runner.sh\n' > .claude/exloom-test-command
mkdir -p tests && printf 'p\n' > tests/t.txt
git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
printf 'new\n' > src/newapi.txt; printf 'calls\n' > tests/t.txt
git add -A >/dev/null 2>&1; git commit -qm add >/dev/null 2>&1
printf 'true\n' > .claude/exloom-mutation-command      # never committed
UJ=".claude/reviews/feat/plan.verdicts/proof.json"
bash "$PROVE" >/dev/null 2>&1
# An untracked mutation command is eval'd code that appears in no diff, so it is
# never honoured. What proves it was not honoured is the METHOD: had it run and
# exited 0 this would read PROVED_BY_MUTATION. Falling through to the additive
# case is the correct outcome, and asserting the method is what makes the
# security property observable rather than incidental.
ok "an uncommitted mutation command is ignored" \
   "$(sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p' "$UJ" | tail -1)" "NOT_APPLICABLE"
ok "...and it is not recorded as a mutation result" \
   "$(sed -n 's/.*"method":"\([a-z-]*\)".*/\1/p' "$UJ" | tail -1)" "not-applicable"

cd "$WORK" || exit 1

section "the spec linter: structural errors block, judgement calls warn"

# The line between ERROR and WARN is the whole design. Errors are structural and
# a machine cannot be wrong about them; warns are judgement and a machine
# probably is. A judgement call that blocks is how a linter gets switched off.
LINT="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/lint-spec.sh"
subrepo speclint
SPEC="s.md"
lint()  { bash "$LINT" "$SPEC" 2>&1; }
lintrc() { bash "$LINT" "$SPEC" >/dev/null 2>&1; echo $?; }

good() {   # a spec that should pass, with $1 spliced into the requirements
  cat > "$SPEC" <<EOF
---
ref: F-001
status: draft
---
# F-001 · thing
## Problem
It is broken.
## Chosen approach
Fix it.
## Rejected approaches
- Other thing — worse.
## Requirements
${1}
## Non-goals
Not doing the other thing.
EOF
}
REQ_OK='R-1 · event
WHEN a thing happens THE SYSTEM SHALL do the other thing.

  AC-1 · unit
  ```gherkin
  Given a thing
  When it happens
  Then the other thing is recorded
  ```'

good "$REQ_OK"
ok "a well-formed spec passes" "$(lintrc)" "0"
ok "...silently" "$(lint | grep -c ERROR | head -1)" "0"

# Gapless refs. An error rather than a warning: a ref is cited by plans, tests
# and checklists, so a gap is a broken link rather than a matter of taste.
good "$(printf '%s' "$REQ_OK" | sed 's/^R-1/R-2/')"
ok "a spec starting at R-2 -> error" "$(lintrc)" "1"
ok "...naming the expected ref" "$(lint | grep -c 'expected R-1, found R-2' | head -1)" "1"

good "${REQ_OK}

R-3 · event
WHEN another thing happens THE SYSTEM SHALL respond.

  AC-1 · unit
  \`\`\`gherkin
  Given x
  When y
  Then z
  \`\`\`"
ok "a gap between requirements -> error" "$(lint | grep -c 'expected R-2, found R-3' | head -1)" "1"

# Criteria are numbered WITHIN their requirement, so the counter resets.
good "${REQ_OK}

R-2 · event
WHEN another thing happens THE SYSTEM SHALL respond.

  AC-1 · unit
  \`\`\`gherkin
  Given x
  When y
  Then z
  \`\`\`"
ok "two requirements each with their own AC-1 -> fine" "$(lintrc)" "0"

# A requirement nothing can check is the one thing a spec may never contain.
good 'R-1 · event
WHEN a thing happens THE SYSTEM SHALL do the other thing.'
ok "a requirement with no criterion -> error" "$(lintrc)" "1"
ok "...saying it is unverifiable" "$(lint | grep -c 'has no acceptance criterion' | head -1)" "1"

good 'R-1 · event
WHEN a thing happens THE SYSTEM SHALL do the other thing.

  AC-1 · unit
  It should work.'
ok "a criterion with no When/Then body -> error" "$(lintrc)" "1"

good "$REQ_OK"
printf 'TODO: decide the rest\n' >> "$SPEC"
ok "a TODO anywhere -> error" "$(lintrc)" "1"

good "$REQ_OK"
python3 -c "
import io,sys
p=sys.argv[1]; s=io.open(p,encoding='utf-8',newline='').read()
io.open(p,'w',encoding='utf-8',newline='').write(s.replace('## Non-goals','## Nongoals'))" "$SPEC"
ok "a missing required section -> error" "$(lintrc)" "1"
ok "...naming which one" "$(lint | grep -c 'missing required section: Non-goals' | head -1)" "1"

# The negative space. A WARN, never an error: whether a spec that says "delete"
# is really about data loss is judgement, and a false block is how a check dies.
good 'R-1 · event
WHEN a refund is issued THE SYSTEM SHALL credit the original payment method.

  AC-1 · unit
  ```gherkin
  Given a paid order
  When a refund is issued
  Then the original method is credited
  ```'
ok "money with no 'unwanted' requirement -> warns" \
   "$(lint | grep -c 'most defects live in the negative space' | head -1)" "1"
ok "...and does NOT block" "$(lintrc)" "0"
good 'R-1 · unwanted
IF a refund exceeds the payment THEN THE SYSTEM SHALL reject it.

  AC-1 · unit
  ```gherkin
  Given a payment of 10
  When a refund of 11 is issued
  Then it is rejected
  ```'
ok "...and stops warning once the negative case is stated" \
   "$(lint | grep -c 'negative space' | head -1)" "0"

# Implementation detail in a requirement is a warn for the same reason.
good 'R-1 · event
WHEN a job is submitted THE SYSTEM SHALL store it in Postgres.

  AC-1 · unit
  ```gherkin
  Given a job
  When it is submitted
  Then it survives a restart
  ```'
ok "naming a database in a requirement -> warns" \
   "$(lint | grep -c 'names an implementation' | head -1)" "1"
ok "...and still passes" "$(lintrc)" "0"

# CRLF. Every anchored match in this script would silently miss without the
# normalisation, and Git Bash on Windows is where exloom actually runs.
good "$REQ_OK"
python3 -c "
import io,sys
p=sys.argv[1]; s=io.open(p,'rb').read().replace(b'\n',b'\r\n')
io.open(p,'wb').write(s)" "$SPEC"
ok "a CRLF spec lints identically" "$(lintrc)" "0"

cd "$WORK" || exit 1

section "the proof binds the COMMAND it proved, not just its own presence"

# The receipt records the hash of the pinned test command, and the gate compares
# it. Without that comparison a repo could prove with a real suite, then point
# .claude/exloom-test-command at `true`, and the receipt would stay valid.
# Asserting the key merely EXISTS tests text; comparing it tests behaviour.
proofrepo bindcmd 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf 'echo 5\n' > src/calc.sh
printf 'v=$(bash src/calc.sh); [ "$v" = "5" ]\n' > tests/calc_test.sh
git add -A >/dev/null 2>&1; git commit -qm change >/dev/null 2>&1
bash "$PROVE" --base "$B" >/dev/null 2>&1
git add -A >/dev/null 2>&1; git commit -qm receipt >/dev/null 2>&1
BC=".claude/reviews/feat/proof.md"
prf() { exloom_check_proof "$BC" HEAD "$(git rev-parse HEAD)" "test" >/dev/null 2>&1; echo $?; }
ok "proof covering the pinned command -> allowed" "$(prf)" "0"

printf 'true\n' > .claude/exloom-test-command
git add -A >/dev/null 2>&1; git commit -qm swap >/dev/null 2>&1
ok "test command swapped after the proof -> blocked" "$(prf)" "2"

section "security review is triggered by SURFACE, not only by tier"

# Dependency and deserialization changes derive to Tier 1 or 2, so requiring
# security-auditor by tier alone would never reach them — and the skill promises
# a security review for exactly those. The surface has to trigger it directly, or
# the documentation promises a review the code does not require.
subrepo secsurf
git update-ref refs/remotes/origin/main "$(git rev-parse main)" 2>/dev/null
SB="$(git rev-parse main)"
printf '{"dependencies":{"lodash":"4.17.20"}}\n' > package.json
git add -A >/dev/null 2>&1; git commit -qm dep >/dev/null 2>&1
ok "a bumped dependency -> security surface" \
   "$(exloom_security_surface "$SB" HEAD && echo yes || echo no)" "yes"
ok "...and security-auditor joins a Tier 1 reviewer list" \
   "$(exloom_required_reviewers 1 security)" "l1-reviewer security-auditor"

subrepo deser
git update-ref refs/remotes/origin/main "$(git rev-parse main)" 2>/dev/null
SB="$(git rev-parse main)"
printf 'import java.io.*;\nObjectInputStream in = new ObjectInputStream(s);\n' > src/D.java
git add -A >/dev/null 2>&1; git commit -qm deser >/dev/null 2>&1
ok "a deserialization entry point -> security surface" \
   "$(exloom_security_surface "$SB" HEAD && echo yes || echo no)" "yes"

subrepo plainsrc
git update-ref refs/remotes/origin/main "$(git rev-parse main)" 2>/dev/null
SB="$(git rev-parse main)"
printf 'package m\nfunc Add(a, b int) int { return a + b }\n' > src/add.go
git add -A >/dev/null 2>&1; git commit -qm plain >/dev/null 2>&1
ok "ordinary source -> NOT a security surface (no over-block)" \
   "$(exloom_security_surface "$SB" HEAD && echo yes || echo no)" "no"

cd "$WORK" || exit 1

section "test-vs-source classification: a production package named spec/"

# A production package can be named `spec`. If `*/spec/*` matched inside
# src/main, the proof would revert part of a production package and keep the
# rest: the tree would not compile, and the run would fail for a reason that has
# nothing to do with the tests.
ok "src/main spec package -> source" \
   "$(istest 'svc/src/main/java/com/example/orchestration/spec/TopicSpec.java')" "source"
ok "src/main anything -> source" \
   "$(istest 'mod/src/main/java/com/x/test/Helper.java')" "source"
ok "src/test -> test" \
   "$(istest 'svc/src/test/java/com/example/RootKeyShapeTest.java')" "test"
ok "ruby spec/ dir -> test" "$(istest 'spec/models/order_spec.rb')" "test"
ok "js .spec.ts -> test"     "$(istest 'src/order.spec.ts')" "test"
ok "go _test.go -> test"     "$(istest 'internal/order/order_test.go')" "test"
ok "plain source -> source"  "$(istest 'internal/order/order.go')" "source"
for p in scripts/test-all.sh test-gate.sh hooks/gate.bats lib/widgets/card_test.dart \
         src/MyApp.Tests/OrderTests.cs src/MyApp.UnitTests/Order.cs src/MyApp.IntegrationTests/Api.cs \
         src/MyApp.Test/Order.cs src/Orders/OrderServiceTest.cs; do
  ok "$p -> test" "$(istest "$p")" "test"
done
ok "a C# source file -> source" "$(istest 'src/MyApp/OrderService.cs')" "source"
printf 'checks/*.check\n' > .claude/exloom-test-patterns
ok "an uncommitted repo pattern is ignored" "$(istest 'checks/a.check')" "source"
git add .claude/exloom-test-patterns >/dev/null 2>&1; git commit -qm pat >/dev/null 2>&1
ok "a committed repo pattern extends the list" "$(istest 'checks/a.check')" "test"
git rm -q .claude/exloom-test-patterns; git commit -qm unpat >/dev/null 2>&1

section "the shipped template must not block a branch that filled it honestly"

# A placeholder example left in the document BODY blocks every branch: a
# developer who correctly used no escape hatch leaves the line alone, and the
# gate then points at a section they were right not to fill.
#
# The placeholder-coverage test above cannot catch that. It asks whether each
# token is RECOGNISED, not whether an honestly-completed checklist survives the
# scan — which is a different question, and this is where it is asked.
TPL="$HOOKS_ABS/../../../scripts/fixtures/legacy-review-checklist.md"
for tier in 0 1 2 3; do
  filled="$(sed -e 's/<[^>]*>/filled/g' \
                -e 's/- \[ \]/- [x]/g' "$TPL")"
  # Sections a tier drops are irrelevant; what matters is that NOTHING a tier
  # scans still reads as a placeholder once a person has filled it in.
  printf '%s\n' "$filled" | grep -qE '<(paste output|exact command|exact steps|expected-result|step name|one sentence why)' \
    && ok "tier $tier: filled template has no surviving placeholder" "dirty" "clean" \
    || ok "tier $tier: filled template has no surviving placeholder" "clean" "clean"
done
# The specific regression: the example must not sit in the document body.
ok "no placeholder example outside a comment in Escape hatches" \
   "$(awk '/^## Escape hatches used/,/^## Provenance/' "$TPL" | grep -v '^ *<!--' | grep -vE '^ ' | grep -c '<step name>' | head -1)" "0"

section "reviewers are decoupled: only L1 must cover the shipped commit"

# Requiring every reviewer to approve the SAME commit is what stops a loop
# converging: a fix cancels approvals from reviewers that were already satisfied,
# so N reviewers chase a target that moves every time one of them is answered.
subrepo decouple
DC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$DC")"
DCV="$(exloom_verdict_dir "$DC")"; mkdir -p "$DCV"
printf 'a\n' > src/one.go; git add -A >/dev/null 2>&1; git commit -qm one >/dev/null 2>&1
A="$(git rev-parse HEAD)"
printf '{"agent":"adversarial-reviewer","head":"%s","verdict":"APPROVED"}\n' "$A" > "$DCV/adversarial-reviewer.json"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED"}\n' "$A" > "$DCV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm receipts >/dev/null 2>&1
dchk() { exloom_check_verdicts "$DC" 2 HEAD "$(git rev-parse HEAD)" "test" >/dev/null 2>&1; echo $?; }
ok "both approved at the tip -> allowed" "$(dchk)" "0"

# Fix a finding. Under the old rule this cancelled BOTH approvals.
printf 'b\n' > src/one.go; git add -A >/dev/null 2>&1; git commit -qm fix >/dev/null 2>&1
B="$(git rev-parse HEAD)"
ok "after a fix, stale L1 -> still blocked" "$(dchk)" "2"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED"}\n' "$B" >> "$DCV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm l1again >/dev/null 2>&1
ok "re-running ONLY L1 unblocks it" "$(dchk)" "0"
ok "...and the adversarial receipt never had to be refreshed" \
   "$(grep -c "$A" "$DCV/adversarial-reviewer.json" | head -1)" "1"

# The gap decoupling creates is disclosed, never blocked on: a fact for whoever
# reads the PR. Silence would let a reviewer's week-old approval look current.
ok "a behind reviewer is reported, not blocked" \
   "$(exloom_check_verdicts "$DC" 2 HEAD "$(git rev-parse HEAD)" "test" 2>&1 >/dev/null | grep -c 'commit(s) have landed since' | head -1)" "1"
ok "...and it names the agent that is behind" \
   "$(exloom_check_verdicts "$DC" 2 HEAD "$(git rev-parse HEAD)" "test" 2>&1 >/dev/null | grep -c 'adversarial-reviewer approved' | head -1)" "1"
ok "...while L1, which covers the tip, is NOT reported behind" \
   "$(exloom_check_verdicts "$DC" 2 HEAD "$(git rev-parse HEAD)" "test" 2>&1 >/dev/null | grep -c 'l1-reviewer approved' | head -1)" "0"

section "the round cap: three rounds, then a person decides"

subrepo roundcap
RC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$RC")"
RCV="$(exloom_verdict_dir "$RC")"; mkdir -p "$RCV"
cp "$WORK/../$(basename "$WORK")/.claude/reviews/feat/x.md" "$RC" 2>/dev/null || printf '# checklist\n\n## Escape hatches used\n- [ ] None (default)\n' > "$RC"
rounds_at() {   # rounds_at <n> — n distinct reviewed commits, each REJECTED
  : > "$RCV/l1-reviewer.json"
  local i
  for i in $(seq 1 "$1"); do
    printf 'r%s\n' "$i" > src/one.go; git add -A >/dev/null 2>&1; git commit -qm "r$i" >/dev/null 2>&1
    printf '{"agent":"l1-reviewer","head":"%s","verdict":"REJECTED"}\n' "$(git rev-parse HEAD)" >> "$RCV/l1-reviewer.json"
  done
  git add -A >/dev/null 2>&1; git commit -qm receipts >/dev/null 2>&1
}
rchk() { exloom_check_verdicts "$RC" 1 HEAD "$(git rev-parse HEAD)" "test" >/dev/null 2>&1; echo $?; }

rounds_at 2
ok "round count is distinct reviewed commits" "$(exloom_round_count "$RC" HEAD)" "2"
# `grep -c .` prints 0 AND exits 1 on no match, so a `|| printf 0` fallback fires
# too and the answer becomes a two-line string. Every arithmetic test on it then
# fails with a syntax error, at every push before the first review.
ok "no receipts at all -> exactly one zero, not two" \
   "$(exloom_round_count ".claude/reviews/no-such-branch.md" HEAD)" "0"
ok "...and it survives an arithmetic test without erroring" \
   "$(r="$(exloom_round_count ".claude/reviews/no-such-branch.md" HEAD)"; if [[ "$r" -ge 3 ]] 2>/dev/null; then echo cap; else echo nocap; fi)" "nocap"
ok "under the cap -> ordinary block, not the cap" "$(rchk)" "2"
ok "...and the message is NOT the cap message" \
   "$(exloom_check_verdicts "$RC" 1 HEAD "$(git rev-parse HEAD)" "test" 2>&1 | grep -c 'Round cap reached' | head -1)" "0"

# Counting only the COMMITTED ref answers 0 whenever receipts are still on disk —
# which is most of the time, since nothing commits them until /review-complete
# says so. The cap then never fires, and it fails OPEN in the one mechanism whose
# only job is to notice accumulation.
printf 'uncommitted\n' > src/one.go; git add -A >/dev/null 2>&1; git commit -qm r3 >/dev/null 2>&1
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED"}\n' "$(git rev-parse HEAD)" >> "$RCV/l1-reviewer.json"
ok "an UNCOMMITTED receipt still counts" "$(exloom_round_count "$RC" HEAD)" "3"
git add -A >/dev/null 2>&1; git commit -qm r3receipt >/dev/null 2>&1
ok "...and is not double-counted once committed" "$(exloom_round_count "$RC" HEAD)" "3"

# At the cap the gate BLOCKS and hands the session a question to put to the user.
#
# Printing an "ask" decision instead would render as approve/cancel on the push
# itself, and cancel there is a tool refusal rather than an answer: the push dies,
# the session has nothing to act on, and the person retypes what they wanted. A
# cap is a decision point, so it has to yield a DECISION — which means named
# options, which only AskUserQuestion can render, and that is a session tool
# rather than a hook capability.
rounds_at 3
ok "at the cap -> blocks (2), it does not prompt on the push" "$(rchk)" "2"
capmsg() { exloom_check_verdicts "$RC" 1 HEAD "$(git rev-parse HEAD)" "test" 2>&1 >/dev/null; }
ok "...and the report reaches the session" \
   "$(capmsg | grep -c 'Findings by pass' | head -1)" "1"
ok "...as an instruction to ask, naming the tool" \
   "$(capmsg | grep -c 'Use AskUserQuestion' | head -1)" "1"
ok "...with all three options" \
   "$(capmsg | grep -cE '^  - (Fix|Accept the open items|Show me the findings)' | head -1)" "3"
ok "...and nothing is printed to stdout (that would be a decision)" \
   "$(exloom_check_verdicts "$RC" 1 HEAD "$(git rev-parse HEAD)" "test" 2>/dev/null | wc -c | tr -d ' ')" "0"

# The recommendation comes from OPEN criticals, not from the round number — and
# the fix option names the DEFECTS. "2 open criticals" is a score; a cite is
# something a person can decide about.
RCH="$(sed -n 's/.*"head":"\([0-9a-f]*\)".*/\1/p' "$RCV/l1-reviewer.json" | tail -1)"
printf '{"round":3,"agent":"l1-reviewer","severity":"HIGH","scope":"IN-SCOPE","cite":"src/one.go:1","fingerprint":"c1","head":"%s","at":"n"}\n' \
  "$RCH" > "$RCV/l1-reviewer.findings.jsonl"
git add -A >/dev/null 2>&1; git commit -qm crit >/dev/null 2>&1
ok "an open critical -> recommend fixing, not another pass" \
   "$(capmsg | grep -c 'RECOMMENDATION: FIX, THEN RE-REVIEW' | head -1)" "1"
ok "...and the fix option names the cite, not a count" \
   "$(capmsg | grep -c 'Fix src/one.go:1, then re-review' | head -1)" "1"
ok "...and the cites come from exloom_open_critical_cites" \
   "$(exloom_open_critical_cites "$RC" HEAD)" "src/one.go:1"
printf '{"round":3,"agent":"l1-reviewer","severity":"LOW","scope":"IN-SCOPE","cite":"src/one.go:1","fingerprint":"m1","head":"%s","at":"n"}\n' \
  "$RCH" > "$RCV/l1-reviewer.findings.jsonl"
git add -A >/dev/null 2>&1; git commit -qm minor >/dev/null 2>&1
ok "only minors open -> recommend merge" \
   "$(capmsg | grep -c 'RECOMMENDATION: MERGE' | head -1)" "1"

# A PASS IS NOT A FIX. Re-reviewing a tip nobody changed returns the previous
# pass's findings and spends a round doing it. This is the mechanism behind
# "every feature gets bigger and never completes": the counter counted reviews,
# when the thing that has to happen between rounds is a fix.
ok "code moved between the last two passes -> not a no-op" \
   "$(exloom_last_pass_was_noop "$RC" HEAD && echo noop || echo moved)" "moved"
printf '// just a comment\n' >> src/one.go
git add -A >/dev/null 2>&1; git commit -qm 'comment only' >/dev/null 2>&1
printf '{"agent":"l1-reviewer","head":"%s","verdict":"REJECTED"}\n' "$(git rev-parse HEAD)" >> "$RCV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm rereview >/dev/null 2>&1
ok "a pass over unchanged code IS a no-op" \
   "$(exloom_last_pass_was_noop "$RC" HEAD && echo noop || echo moved)" "noop"
ok "...and the cap report says so, rather than counting it" \
   "$(capmsg | grep -c 'ran against the same code as the pass before it' | head -1)" "1"

# A recorded user answer stops the asking about ROUNDS, and only that. The last
# receipt here is REJECTED, and "we have reviewed enough times" is not an answer
# to "did anyone approve this".
printf '\n## Escape hatches used\n- User approved at round cap — approved after 3 passes\n' >> "$RC"
git add -A >/dev/null 2>&1; git commit -qm userok >/dev/null 2>&1
ok "the answer does not waive a REJECTED review with no rulings" "$(rchk)" "2"
ok "...and says which question it actually answered" \
   "$(capmsg | grep -c 'does not answer' | head -1)" "1"
REJ="$(sed -n 's/.*"head":"\([0-9a-f]*\)","verdict":"REJECTED".*/\1/p' "$RCV/l1-reviewer.json" | tail -1)"
printf '{"round":4,"agent":"l1-reviewer","severity":"MED","scope":"IN-SCOPE","cite":"src/one.go:1","fingerprint":"i9","head":"%s","at":"n"}\n' \
  "$REJ" >> "$RCV/l1-reviewer.findings.jsonl"
printf '\n## Rulings\n- src/one.go:1 — PARKED: the retry covers it\n' >> "$RC"
git add -A >/dev/null 2>&1; git commit -qm ruled >/dev/null 2>&1
ok "...but with a ruling on each open finding the gate passes" "$(rchk)" "0"
python3 -c "
import sys,re
p=sys.argv[1]; s=open(p,encoding='utf-8').read()
s=s.replace('\n## Rulings\n- src/one.go:1 — PARKED: the retry covers it\n','\n')
open(p,'w',encoding='utf-8',newline='').write(s)" "$RC"
git add -A >/dev/null 2>&1; git commit -qm unruled >/dev/null 2>&1

# With the reviewer satisfied, the same recorded answer ships the branch: the cap
# is a counter a person answers, and their answer stands.
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO"}\n' "$(git rev-parse HEAD)" >> "$RCV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm approved >/dev/null 2>&1
ok "the user's recorded answer -> no further prompt" "$(rchk)" "0"
python3 -c "
import sys,re
p=sys.argv[1]; s=open(p,encoding='utf-8').read()
s=re.sub(r'- User approved at round cap.*\n','',s)
open(p,'w',encoding='utf-8',newline='').write(s)" "$RC"
git add -A >/dev/null 2>&1; git commit -qm rmok >/dev/null 2>&1

# And the cap fires on the COUNT, even when every reviewer is satisfied.
: > "$RCV/l1-reviewer.json"
for i in 1 2 3 4; do
  printf 'ok%s\n' "$i" > src/one.go; git add -A >/dev/null 2>&1; git commit -qm "ok$i" >/dev/null 2>&1
  printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED"}\n' "$(git rev-parse HEAD)" >> "$RCV/l1-reviewer.json"
done
git add -A >/dev/null 2>&1; git commit -qm approved >/dev/null 2>&1
ok "4 rounds all APPROVED -> still asks (a counter only goes up)" "$(rchk)" "2"
ok "...and the report says every reviewer is satisfied" \
   "$(capmsg | grep -c 'every required reviewer is satisfied' | head -1)" "1"

section "the cap is configurable, but only from a COMMITTED file"

ok "default cap" "$(exloom_max_rounds)" "3"
printf '5\n' > .claude/exloom-max-rounds
ok "uncommitted config is ignored" "$(exloom_max_rounds)" "3"
git add -A >/dev/null 2>&1; git commit -qm cap >/dev/null 2>&1
ok "committed config is honoured" "$(exloom_max_rounds)" "5"

section "a pipeline that records nothing is not a clean branch"

# When receipt capture degrades, every line records a launch and no conclusion,
# and every mechanism downstream reads blank and renders blank as fine: the cap
# report says no findings exist and every reviewer is satisfied. A person then
# answers the cap question against that.
subrepo blindpipe
BCL=".claude/reviews/feat/plan.md"; BVD=".claude/reviews/feat/plan.verdicts"
mkdir -p "$BVD"; printf '**Tier:** 1\n' > "$BCL"
printf 'x\n' >> src/base.txt; git add -A >/dev/null 2>&1; git commit -qm c1 >/dev/null 2>&1
for i in 1 2 3 4; do
  printf 'l%s\n' "$i" >> src/base.txt
  git add -A >/dev/null 2>&1; git commit -qm "c$i" >/dev/null 2>&1
  printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","at":"2026-01-0%sT00:00:00Z","session":"s"}\n' \
    "$(git rev-parse HEAD)" "$i" >> "$BVD/l1-reviewer.json"
done
git add -A >/dev/null 2>&1; git commit -qm receipts >/dev/null 2>&1

ok "blindness is detected"            "$(exloom_evidence_blind "$BCL" HEAD)" "4"
ok "...and the note says what to do"  "$(exloom_evidence_blind_note "$BCL" HEAD | grep -c 'without a name')" "1"

# An exemption for verdict-less receipts is meant to protect reviews that really
# happened under an older version. It cannot distinguish those from reviews whose
# outcome was never captured, so it is widest exactly where the evidence is
# weakest.
BOUT="$(exloom_check_verdicts "$BCL" 1 HEAD "$(git rev-parse HEAD)" "push" 2>&1)"; BRC=$?
ok "a branch with no verdict anywhere does NOT ship" "$BRC" "2"
ok "...and is reported as launched, not approved" \
   "$(printf '%s' "$BOUT" | grep -c 'never reached exloom')" "1"
ok "...with the pipeline warning attached" \
   "$(printf '%s' "$BOUT" | grep -c 'EVIDENCE PIPELINE IS NOT RECORDING')" "1"

# One real verdict is enough to clear the blindness warning: the pipeline is
# demonstrably recording, and the remaining verdict-less lines are launches
# rather than an absence of evidence about the branch as a whole.
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","at":"2026-01-09T00:00:00Z","session":"s"}\n' \
  "$(git rev-parse HEAD)" >> "$BVD/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm real >/dev/null 2>&1
ok "one real verdict clears the blindness" \
   "$(exloom_evidence_blind "$BCL" HEAD >/dev/null 2>&1 && echo blind || echo ok)" "ok"

section "the cap override answers the round question, and only that"

# Checked below the receipt evaluation, not above it. Returning early would let a
# recorded 'merge as-is' waive the requirement that reviewers ran at all — which
# is a different question, and one the person was never asked.
subrepo capscope
CCL=".claude/reviews/feat/plan.md"; CVD=".claude/reviews/feat/plan.verdicts"
mkdir -p "$CVD"
printf '**Tier:** 1\n\n## Escape hatches used\n- User approved at round cap — the open items are acceptable\n' > "$CCL"
for i in 1 2 3 4; do
  printf 'c%s\n' "$i" >> src/base.txt
  git add -A >/dev/null 2>&1; git commit -qm "c$i" >/dev/null 2>&1
  printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","dispatch":true,"at":"2026-01-0%sT00:00:00Z","session":"s"}\n' \
    "$(git rev-parse HEAD)" "$i" >> "$CVD/l1-reviewer.json"
done
git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1
COUT="$(exloom_check_verdicts "$CCL" 1 HEAD "$(git rev-parse HEAD)" "push" 2>&1)"; CRC=$?
ok "a cap decision does not waive a missing review" "$CRC" "2"
ok "...and says which question it actually answered" \
   "$(printf '%s' "$COUT" | grep -c 'does not answer')" "1"

# With the reviewers genuinely satisfied, the same decision ships the branch —
# the cap is a counter a person answers, and their answer stands.
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","at":"2026-01-09T00:00:00Z","session":"s"}\n' \
  "$(git rev-parse HEAD)" >> "$CVD/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm ok >/dev/null 2>&1
exloom_check_verdicts "$CCL" 1 HEAD "$(git rev-parse HEAD)" "push" >/dev/null 2>&1
ok "...but ships once the reviewers are real" "$?" "0"

section "rulings close a REJECTED review, one finding at a time"

subrepo rulings
RUC=".claude/reviews/feat/plan.md"; RUV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$RUV"
printf '# checklist\n\n## Rulings\n' > "$RUC"
printf 'r1\n' > src/one.go; git add -A >/dev/null 2>&1; git commit -qm r1 >/dev/null 2>&1
RUH="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES"}\n' "$RUH" > "$RUV/l1-reviewer.json"
{ printf '{"round":1,"agent":"l1-reviewer","severity":"HIGH","scope":"IN-SCOPE","cite":"src/one.go:1","fingerprint":"c1","head":"%s","at":"n"}\n' "$RUH"
  printf '{"round":1,"agent":"l1-reviewer","severity":"MED","scope":"IN-SCOPE","cite":"src/one.go:2","fingerprint":"i1","head":"%s","at":"n"}\n' "$RUH"
  printf '{"round":1,"agent":"l1-reviewer","severity":"MED","scope":"PRE-EXISTING","cite":"src/old.go:9","fingerprint":"p1","head":"%s","at":"n"}\n' "$RUH"
} > "$RUV/l1-reviewer.findings.jsonl"
git add -A >/dev/null 2>&1; git commit -qm receipts >/dev/null 2>&1
ruchk() { exloom_check_verdicts "$RUC" "${1:-1}" HEAD "$(git rev-parse HEAD)" "test" "${2:-standard}" >/dev/null 2>&1; echo $?; }
rule() { printf '%s\n' "$1" >> "$RUC"; git add -A >/dev/null 2>&1; git commit -qm rule >/dev/null 2>&1; }
unrule() { python3 -c "
import sys
p=sys.argv[1]; s=open(p,encoding='utf-8').read()
open(p,'w',encoding='utf-8',newline='').write(s.split('## Rulings\n')[0]+'## Rulings\n')" "$RUC"
  git add -A >/dev/null 2>&1; git commit -qm unrule >/dev/null 2>&1; }

ok "no rulings -> REJECTED blocks" "$(ruchk)" "2"
ok "...and the block names each unruled cite" \
   "$(exloom_check_verdicts "$RUC" 1 HEAD "$(git rev-parse HEAD)" test 2>&1 | grep -cE 'src/one.go:(1|2)' | head -1)" "2"
rule '- src/one.go:1 — PARKED: the null check is upstream'
ok "one of two findings ruled -> still blocks" "$(ruchk)" "2"
rule '- src/one.go:2 — DEFERRED: later'
ok "DEFERRED with no ticket is not a ruling" "$(ruchk)" "2"
rule '- src/one.go:2 — DEFERRED ABC-123: the retry path is rewritten there'
ok "every in-scope finding ruled -> passes; pre-existing needs none" "$(ruchk)" "0"
ok "...and the gate prints the rulings" \
   "$(exloom_check_verdicts "$RUC" 1 HEAD "$(git rev-parse HEAD)" test 2>&1 | grep -c 'ABC-123' | head -1)" "1"
ok "Certified lane: a Critical ruled without the user's words -> blocks" "$(ruchk 1 certified)" "2"
rule '- src/one.go:1 — PARKED: user said "ship it, the flag is off in prod"'
ok "...with their words quoted -> passes" "$(ruchk 1 certified)" "0"

unrule
rule '- src/one.go:10 — PARKED: a different line'
rule '- src/one.go:2 — PARKED: fine'
ok "a ruling on src/one.go:10 does not rule src/one.go:1" "$(ruchk)" "2"
unrule
rule '- src/one.go:1 — not FIXED yet'
rule '- src/one.go:2 — PARKED: fine'
ok "the disposition must follow the cite, not appear anywhere" "$(ruchk)" "2"
unrule
rule '    - src/one.go:1 — PARKED: an indented example'
rule '    - src/one.go:2 — PARKED: an indented example'
ok "an indented example line is not a ruling" "$(ruchk)" "2"

unrule
rule '- src/one.go:1 — PARKED: x'
rule '- src/one.go:2 — PARKED: x'
printf '{"agent":"l1-reviewer","head":"%s","verdict":"UNKNOWN","round_needed":"UNKNOWN"}\n' "$RUH" >> "$RUV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm unknown >/dev/null 2>&1
ok "an UNKNOWN verdict cannot be ruled away" "$(ruchk)" "2"

printf 'r2\n' > src/one.go; git add -A >/dev/null 2>&1; git commit -qm r2 >/dev/null 2>&1
printf '{"agent":"l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES"}\n' "$(git rev-parse HEAD)" >> "$RUV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm blind >/dev/null 2>&1
ok "a REJECTED review with no findings recorded cannot be ruled away" "$(ruchk)" "2"

section "verify mode: a re-review covers only the fix range"

subrepo verify
VC=".claude/reviews/feat/plan.md"; VV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$VV"
printf '# checklist\n\n## Rulings\n' > "$VC"
printf 'l1\nl2\nl3\nl4\nl5\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
VA="$(git rev-parse HEAD)"
vfeed() {   # vfeed <report>
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'a1',
 'agent_type':'exloom:l1-reviewer','last_assistant_message':sys.argv[1]}))" "$1" \
  | rv_shim >/dev/null 2>&1
}
vfeed 'VERDICT: REJECTED (1 items)
## Critical (must fix before merge)
- src/a.go:2 — IN-SCOPE — null dereference
ROUND NEEDED AFTER FIX: YES'
ok "a full review records mode full" "$(grep -c '"mode":"full"' "$VV/l1-reviewer.json")" "1"
git add -A >/dev/null 2>&1; git commit -qm r1 >/dev/null 2>&1
printf 'l1\nl2 fixed\nl3\nl4\nl5\nl6\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm fix >/dev/null 2>&1
VB="$(git rev-parse HEAD)"
vfeed "VERDICT: REJECTED (2 items)
MODE: VERIFY ${VA}..${VB}
## Previous findings
- src/a.go:2 — ADDRESSED
## Critical (must fix before merge)
- src/a.go:4 — IN-SCOPE — a line the fix did not touch
- src/a.go:6 — IN-SCOPE — a line the fix added
ROUND NEEDED AFTER FIX: YES"
ok "a verify review records its mode and range" \
   "$(tail -1 "$VV/l1-reviewer.json" | grep -c "\"mode\":\"verify\",\"range\":\"${VA}..${VB}\"")" "1"
ok "a finding outside the fix range is recorded out of scope" \
   "$(grep "\"head\":\"${VB}\"" "$VV/l1-reviewer.findings.jsonl" | grep 'src/a.go:4' | grep -c 'OUT-OF-SCOPE')" "1"
ok "a finding inside the fix range stays in scope" \
   "$(grep "\"head\":\"${VB}\"" "$VV/l1-reviewer.findings.jsonl" | grep 'src/a.go:6' | grep -c '"scope":"IN-SCOPE"')" "1"
ok "an ADDRESSED finding is recorded closed, not open" \
   "$(grep "\"head\":\"${VB}\"" "$VV/l1-reviewer.findings.jsonl" | grep 'src/a.go:2' | grep -vc '"scope":"ADDRESSED"')" "0"
git add -A >/dev/null 2>&1; git commit -qm r2 >/dev/null 2>&1
vchk() { exloom_check_verdicts "$VC" 1 HEAD "$(git rev-parse HEAD)" test 2>&1 >/dev/null; }
ok "the in-range finding blocks" "$(vchk | grep -c 'src/a.go:6')" "1"
ok "...and the out-of-range one is not asked for a ruling" "$(vchk | grep -c 'src/a.go:4')" "0"
printf -- '- src/a.go:6 — DEFERRED ABC-7: the added line is reworked there\n' >> "$VC"
git add -A >/dev/null 2>&1; git commit -qm rule >/dev/null 2>&1
ok "ruling the in-range finding passes; the out-of-range one cannot reject" \
   "$(exloom_check_verdicts "$VC" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "0"

vfeed "VERDICT: REJECTED (1 items)
MODE: VERIFY ${VB}..$(git rev-parse HEAD)
## Previous findings
- src/a.go:2 — NOT ADDRESSED: still dereferences null
ROUND NEEDED AFTER FIX: YES"
ok "a NOT ADDRESSED finding is recorded in scope with its earlier severity" \
   "$(grep "\"head\":\"$(git rev-parse HEAD)\"" "$VV/l1-reviewer.findings.jsonl" | grep 'src/a.go:2' | grep '"scope":"IN-SCOPE"' | grep -c '"severity":"HIGH"')" "1"
printf 'l7\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm more >/dev/null 2>&1
vfeed "VERDICT: REJECTED (1 items)
MODE: VERIFY $(git rev-parse HEAD)..$(git rev-parse HEAD)
## Critical (must fix before merge)
- src/a.go:1 — IN-SCOPE — empty range
ROUND NEEDED AFTER FIX: YES"
ok "a verify range that does not start at the last reviewed head is not verify mode" \
   "$(grep 'src/a.go:1' "$VV/l1-reviewer.findings.jsonl" | tail -1 | grep -c '"scope":"IN-SCOPE"')" "1"


printf 'l7\nl8\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm more2 >/dev/null 2>&1
VL="$(sed -n 's/.*"head":"\([0-9a-f]*\)","verdict".*/\1/p' "$VV/l1-reviewer.json" | tail -1)"
vfeed "VERDICT: REJECTED (1 items)
MODE: VERIFY ${VL}..$(git rev-parse HEAD)
## Critical (must fix before merge)
- a.go:8 — IN-SCOPE — cited by its file name only
ROUND NEEDED AFTER FIX: YES"
ok "a cite by file name alone still counts as in the fix range" \
   "$(grep 'a.go:8' "$VV/l1-reviewer.findings.jsonl" | tail -1 | grep -c '"scope":"IN-SCOPE"')" "1"

subrepo verify2
V2V=".claude/reviews/feat/plan.verdicts"; mkdir -p "$V2V"
printf 'l1\nl2\nl3\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
V2A="$(git rev-parse HEAD)"
vfeed 'VERDICT: REJECTED (2 items)
## Critical (must fix before merge)
- src/a.go:1 — IN-SCOPE — first defect
- src/a.go:3 — IN-SCOPE — second defect
## Pre-existing (backlog, not this branch)
- src/a.go:2 — PRE-EXISTING — old leak
ROUND NEEDED AFTER FIX: YES'
git add -A >/dev/null 2>&1; git commit -qm r1 >/dev/null 2>&1
printf 'l1 fixed\nl2\nl3\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm fix >/dev/null 2>&1
vfeed "VERDICT: APPROVED
MODE: VERIFY ${V2A}..$(git rev-parse HEAD)
## Previous findings
- src/a.go:1 — ADDRESSED
- src/a.go:2 — NOT ADDRESSED: still leaks
ROUND NEEDED AFTER FIX: NO"
V2B="$(git rev-parse HEAD)"
ok "a blocking finding left out of the verify prompt is carried forward" \
   "$(grep "\"head\":\"${V2B}\"" "$V2V/l1-reviewer.findings.jsonl" | grep 'src/a.go:3' | grep -c '"scope":"IN-SCOPE"')" "1"
ok "...and the verify pass cannot approve over it" \
   "$(tail -1 "$V2V/l1-reviewer.json" | grep -c '"verdict":"REJECTED"')" "1"
ok "a pre-existing finding not addressed stays pre-existing" \
   "$(grep "\"head\":\"${V2B}\"" "$V2V/l1-reviewer.findings.jsonl" | grep 'src/a.go:2' | grep -c '"scope":"PRE-EXISTING"')" "1"

subrepo verify3
V3V=".claude/reviews/feat/plan.verdicts"; mkdir -p "$V3V"
printf 'guard\nwork\nmore\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
V3A="$(git rev-parse HEAD)"
vfeed 'VERDICT: REJECTED (1 items)
## Critical (must fix before merge)
- src/a.go:3 — IN-SCOPE — first defect
ROUND NEEDED AFTER FIX: YES'
git add -A >/dev/null 2>&1; git commit -qm r1 >/dev/null 2>&1
printf 'work\nmore\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm 'delete the guard' >/dev/null 2>&1
vfeed "VERDICT: REJECTED (2 items)
MODE: VERIFY ${V3A}..$(git rev-parse HEAD)
## Previous findings
- src/a.go:3 — PARTIALLY ADDRESSED: still reachable
## Critical (must fix before merge)
- src/a.go:1 — IN-SCOPE — the deleted guard leaves this unchecked
ROUND NEEDED AFTER FIX: YES"
V3B="$(git rev-parse HEAD)"
ok "a finding at a deletion the fix made is in the fix range" \
   "$(grep "\"head\":\"${V3B}\"" "$V3V/l1-reviewer.findings.jsonl" | grep 'src/a.go:1' | grep -c '"scope":"IN-SCOPE"')" "1"
ok "PARTIALLY ADDRESSED counts as not addressed" \
   "$(grep "\"head\":\"${V3B}\"" "$V3V/l1-reviewer.findings.jsonl" | grep 'src/a.go:3' | grep -c '"scope":"IN-SCOPE"')" "1"

section "the ledger: minor findings never enter the fix loop"

subrepo ledger
LC=".claude/reviews/feat/plan.md"; LV=".claude/reviews/feat/plan.verdicts"; LL=".claude/reviews/feat/plan.ledger.md"
mkdir -p "$LV"; printf '# checklist\n\n## Rulings\n' > "$LC"
printf 'a\nb\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
lfeed() {
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'a1',
 'agent_type':'exloom:l1-reviewer','last_assistant_message':sys.argv[1]}))" "$1" \
  | rv_shim >/dev/null 2>&1
}
MINOR_ONLY='VERDICT: REJECTED (1 items)
## Minor (may defer with a reason in the checklist)
- src/a.go:1 — IN-SCOPE — the name says count, it holds a total
## Pre-existing (backlog, not this branch)
- src/a.go:2 — PRE-EXISTING — an old unchecked return
ROUND NEEDED AFTER FIX: NO'
lfeed "$MINOR_ONLY"
ok "a minor finding goes to the ledger" "$(grep -c 'src/a.go:1' "$LL" 2>/dev/null)" "1"
ok "...and so does a pre-existing one" "$(grep -c 'src/a.go:2' "$LL" 2>/dev/null)" "1"
ok "a minor-only report does not ask for another round" \
   "$(tail -1 "$LV/l1-reviewer.json" | grep -c '"round_needed":"NO"')" "1"
lfeed "$MINOR_ONLY"
ok "the same report twice adds nothing to the ledger" "$(grep -c 'src/a.go:1' "$LL")" "1"
git add -A >/dev/null 2>&1; git commit -qm receipts >/dev/null 2>&1
ok "a minor-only REJECTED needs no ruling" \
   "$(exloom_check_verdicts "$LC" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "0"

printf 'c\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm more >/dev/null 2>&1
lfeed 'VERDICT: REJECTED (1 items)
## Minor (may defer with a reason in the checklist)
- src/a.go:3 — IN-SCOPE — a name
ROUND NEEDED AFTER FIX: YES'
ok "a reviewer that asks for another round is taken at its word" \
   "$(tail -1 "$LV/l1-reviewer.json" | grep -c '"round_needed":"YES"')" "1"
git add -A >/dev/null 2>&1; git commit -qm mixed >/dev/null 2>&1
ok "...and the gate does not pass it on the minor alone" \
   "$(exloom_check_verdicts "$LC" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "2"

section "per-task review: a spec verdict, kept apart from the branch's rounds"

subrepo tasks
TV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$TV"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm task3 >/dev/null 2>&1
tfeed() {
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'a1',
 'agent_type':'exloom:l1-reviewer','last_assistant_message':sys.argv[1]}))" "$1" \
  | rv_shim >/dev/null 2>&1
}
tfeed 'VERDICT: REJECTED (1 items)
MODE: TASK 3
SPEC: EXTRA
## Spec
- src/a.go:1 — EXTRA — a retry helper the task does not ask for
ROUND NEEDED AFTER FIX: YES'
ok "a task review is recorded in the task receipt" \
   "$(grep -c '"task":"3"' "$TV/l1-reviewer.tasks.json" 2>/dev/null)" "1"
ok "...and not in the branch receipt, so it is not a branch round" \
   "$( [[ -f "$TV/l1-reviewer.json" ]] && echo present || echo absent)" "absent"
ok "code beyond the task's text is recorded as a blocking spec finding" \
   "$(grep 'src/a.go:1' "$TV/l1-reviewer.findings.jsonl" | grep '"severity":"MED"' | grep -c '"scope":"IN-SCOPE"')" "1"

section "the dispatch budget is enforced at dispatch, and a receipt is bound to it"

subrepo budget
BC=".claude/reviews/feat/plan.md"; BV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$BV"
printf '# checklist\n\n## Rulings\n' > "$BC"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
disp() {   # disp <tool_use_id> <prompt> [agent] [nolaunch] -> exit code of the guard
  local rc
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'PreToolUse','tool_name':'Agent','tool_use_id':sys.argv[1],
 'tool_input':{'subagent_type':'exloom:'+sys.argv[3],'prompt':sys.argv[2]}}))" "$1" "$2" "${3:-l1-reviewer}" \
  | bash "$HOOKS_ABS/guard-reviewer-dispatch.sh" >/dev/null 2>&1; rc=$?
  if [[ $rc -eq 0 && -z "${4:-}" ]]; then
    python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'PostToolUse','tool_name':'Agent','tool_use_id':sys.argv[1],
 'tool_input':{'subagent_type':'exloom:'+sys.argv[3],'prompt':sys.argv[2]},
 'tool_response':{'isAsync':True,'status':'async_launched','agentId':'ag-'+sys.argv[1]}}))" "$1" "$2" "${3:-l1-reviewer}" \
      | rv_shim >/dev/null 2>&1
  fi
  echo $rc
}
ok "a task's first review is allowed" "$(disp t1 'Review task 3 of p.md. Diff: git diff a..b')" "0"
ok "...a second full review of the same task is refused" "$(disp t2 'Review task 3 of p.md. Diff: git diff a..b')" "2"
ok "fix round 1 is allowed" "$(disp t3 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "0"
ok "fix round 2 is allowed" "$(disp t4 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "0"
ok "fix round 3 is allowed" "$(disp t5 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "0"
ok "a fourth fix round is refused" "$(disp t6 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "2"
printf -- '- Extra round — sure\n' >> "$BC"
ok "an extra-round line without the user's quoted words grants nothing" \
   "$(disp t6b 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "2"
printf -- '- Extra round — "one more, then we ship"\n' >> "$BC"
ok "an uncommitted grant grants nothing" "$(disp t6c 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "2"
git add -A >/dev/null 2>&1; git commit -qm grant >/dev/null 2>&1
ok "...a committed grant allows one more round" "$(disp t7 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "0"
ok "...and the grant is used once" "$(disp t8 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "2"
printf -- '- Extra round — "after this fix only"\n' >> "$BC"; git add -A >/dev/null 2>&1; git commit -qm grant2 >/dev/null 2>&1
printf 'more\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm 'new code' >/dev/null 2>&1
ok "a grant written before a code change expires with it" "$(disp t9 'Review task 3 of p.md. Diff: git diff a..b')" "2"
ok "the last fix always gets one verify, whatever the budget" "$(disp t10 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "0"
ok "...but a second verify of the same code is refused" "$(disp t11 'Verify fixes for task 3 on branch feat/plan. Fix range: a..b')" "2"
ok "the final review runs once" "$(disp f1 'Review branch feat/plan at x. Diff: git diff m...x' adversarial-reviewer)" "0"
ok "...a second final review is refused" "$(disp f2 'Review branch feat/plan at x. Diff: git diff m...x' adversarial-reviewer)" "2"
ok "...one scoped re-review is allowed" "$(disp f3 'Verify fixes on branch feat/plan. Fix range: a..b' adversarial-reviewer)" "0"
ok "...a second fix wave is refused" "$(disp f4 'Verify fixes on branch feat/plan. Fix range: a..b' adversarial-reviewer)" "2"
ok "each dispatch records the commit and a prompt hash" \
   "$(grep '"tool_use_id":"t1"' "$BV/dispatches.jsonl" | grep -cE '"dispatch_head":"[0-9a-f]{40}","prompt_hash":"[0-9a-f]{40}"')" "1"

ok "a dispatch that never launched does not spend the budget" \
   "$(disp n1 'Review branch feat/plan at x.' security-auditor nolaunch; disp n2 'Review branch feat/plan at x.' security-auditor)" "0
0"
seq 1 150 > src/big.go; git add -A >/dev/null 2>&1; git commit -qm grow >/dev/null 2>&1
ok "planned work does not count as growth: a new task is still reviewed" \
   "$(disp g0 'Review task 9 of p.md. Diff: git diff a..b')" "0"
ok "growth since the final review started refuses the next fix round" \
   "$(disp g1 'Verify fixes on branch feat/plan. Fix range: a..b' security-auditor)" "2"

subrepo binding
BC=".claude/reviews/feat/plan.md"; BV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$BV"
printf '# checklist\n' > "$BC"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
H1="$(git rev-parse HEAD)"
disp b1 'Review branch feat/plan at x. Diff: git diff m...x' l1-reviewer nolaunch >/dev/null
python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'PostToolUse','tool_name':'Agent','tool_use_id':'b1',
 'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':'Review branch feat/plan'},
 'tool_response':{'isAsync':True,'status':'async_launched','agentId':'ag1','resolvedModel':'claude-opus-5-5'}}))" \
  | rv_shim >/dev/null 2>&1
ok "the dispatch log records the model that ran" \
   "$(grep -c '"agent_id":"ag1","model":"claude-opus-5-5"' "$BV/dispatches.jsonl")" "1"
printf 'b\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm during >/dev/null 2>&1
rv_report l1-reviewer 'VERDICT: APPROVED
ROUND NEEDED AFTER FIX: NO' --head "$H1"
ok "a receipt names the commit the reviewer read, not the one it finished at" \
   "$(tail -1 "$BV/l1-reviewer.json" | grep -c "\"head\":\"${H1}\",\"verdict\":\"APPROVED\"")" "1"
git add -A >/dev/null 2>&1; git commit -qm receipts >/dev/null 2>&1
ok "a commit made during the review cannot inherit its approval" \
   "$(exloom_check_verdicts "$BC" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "2"
ok "committing receipts does not raise the round count" "$(exloom_round_count "$BC" HEAD)" "1"

T1="$(git rev-parse HEAD)"
disp k1 'Review task 4 of p.md. Diff: git diff a..b' >/dev/null
rv_report l1-reviewer 'VERDICT: REJECTED (1 items)
MODE: TASK 4
## Critical (must fix before merge)
- src/a.go:1 — IN-SCOPE — bad
ROUND NEEDED AFTER FIX: YES'
printf 'fixed\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm taskfix >/dev/null 2>&1
disp k2 'Verify fixes for task 4 on branch feat/plan. Fix range: a..b' >/dev/null
rv_report l1-reviewer "VERDICT: APPROVED
MODE: TASK 4
MODE: VERIFY ${T1}..$(git rev-parse HEAD)
## Previous findings
- src/a.go:1 — ADDRESSED
ROUND NEEDED AFTER FIX: NO"
ok "a task's verify pass goes to the task receipt, with its range" \
   "$(tail -1 "$BV/l1-reviewer.tasks.json" | grep -c "\"mode\":\"verify\",\"range\":\"${T1}\.\..*\"task\":\"4\"")" "1"
ok "...and is not a branch round" "$(grep -c '"verify"' "$BV/l1-reviewer.json")" "0"

section "the latest verdict counts, and a same-commit re-run cannot overturn a rejection"

subrepo reroll
RR=".claude/reviews/feat/plan.md"; RRV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$RRV"
printf '# checklist\n\n## Rulings\n' > "$RR"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
RRH="$(git rev-parse HEAD)"
rline() { printf '{"agent":"l1-reviewer","head":"%s","verdict":"%s","round_needed":"NO"}\n' "$RRH" "$1"; }
rrchk() { git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1
  exloom_check_verdicts "$RR" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?; }
{ rline APPROVED; rline REJECTED; } > "$RRV/l1-reviewer.json"
ok "APPROVED then REJECTED at the same commit -> blocks" "$(rrchk)" "2"
{ rline REJECTED; rline APPROVED; } > "$RRV/l1-reviewer.json"
ok "REJECTED then a re-run APPROVED at the same commit -> still blocks" "$(rrchk)" "2"
{ rline UNKNOWN; rline APPROVED; } > "$RRV/l1-reviewer.json"
ok "UNKNOWN then APPROVED at the same commit -> passes" "$(rrchk)" "0"
{ rline APPROVED; printf '{"agent":"l1-reviewer","head":"%s","dispatch":true}\n' "$RRH"; } > "$RRV/l1-reviewer.json"
ok "a launch line after an approval does not change the verdict" "$(rrchk)" "0"

section "only exloom's own reviewers write receipts"

subrepo names
NV=".claude/reviews/feat/plan.verdicts"; NC=".claude/reviews/feat/plan.md"; mkdir -p "$NV"
printf '# checklist\n' > "$NC"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'x',
 'agent_type':'myplugin:l1-reviewer','last_assistant_message':'VERDICT: APPROVED'}))" \
  | rv_shim >/dev/null 2>&1
ok "an agent merely named *l1-reviewer writes no receipt" "$([[ -f "$NV/l1-reviewer.json" ]] && echo yes || echo no)" "no"
printf '{"agent":"l1-reviewer","subagent_type":"myplugin:l1-reviewer","head":"%s","verdict":"APPROVED"}\n' "$(git rev-parse HEAD)" > "$NV/l1-reviewer.json"
git add -A >/dev/null 2>&1; git commit -qm forged >/dev/null 2>&1
ok "the gate ignores a receipt line from another agent" \
   "$(exloom_check_verdicts "$NC" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "2"

section "no base branch blocks; an empty diff passes"

subrepo nobase noorigin
git branch -m main production >/dev/null 2>&1
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
exloom_derive_tier HEAD >/dev/null 2>&1; ok "no base branch -> derive returns 1" "$?" "1"
NBC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$NBC")"; pchoose "$NBC" work-type "Bug fix"
printf '**Tier:** 1\n**Base branch:** auto\n\n## Final verdict\n- [x] All required gates passed for declared tier\n- [x] Checklist committed\n- [x] Ready to ship\n\nReviewed code commit: %s\n' "$(git rev-parse HEAD)" > "$NBC"
git add -A >/dev/null 2>&1; git commit -qm cl >/dev/null 2>&1
ok "...and the gate blocks, asking for the base branch" \
   "$(exloom_validate_checklist "$NBC" HEAD 1 test 2>&1 >/dev/null | grep -c 'Base branch:' | head -1)" "1"
sed -i 's/^\*\*Base branch:\*\* auto/**Base branch:** production/' "$NBC"
git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
ok "a recorded base clears that block" \
   "$(exloom_validate_checklist "$NBC" HEAD 1 test 2>&1 >/dev/null | grep -c 'cannot find the branch' | head -1)" "0"
git branch main production; git checkout -q -b feat/empty main
exloom_derive_tier HEAD >/dev/null 2>&1; ok "an empty diff -> derive returns 2" "$?" "2"
git checkout -q feat/plan

section "security paths derive Tier 3 whatever their case"

subrepo secpaths
for p in src/OAuth2Config.java src/security/Filter.java src/PasswordEncoder.java src/EncryptionService.java \
         app/SECRETS.py src/rbac/Roles.go src/HTTPSecurity.java src/IAMPolicy.go src/sso/x.go src/acl.go; do
  ok "$p -> Tier 3" "$(sp "$p")" "3"
done
for p in src/authoring/x.go src/Author.java src/diameter.go src/oracle.go src/decipherable.go; do
  ok "$p -> not Tier 3" "$(sp "$p")" "1"
done

section "docs-only means Markdown, READMEs and top-level docs/"

subrepo docsonly
for p in requirements.txt src/docs/Handler.java; do
  ok "$p -> not docs-only" "$(sp "$p")" "1"
done
for p in docs/guide.txt README notes/x.md; do
  ok "$p -> docs-only" "$(sp "$p")" "0"
done

section "the base comes from origin, not from a local branch near HEAD"

subrepo localbase
mkdir -p src/auth; printf 'x\n' > src/auth/login.go; git add -A >/dev/null 2>&1; git commit -qm auth >/dev/null 2>&1
git branch -f main HEAD
printf 'y\n' > src/one.go; git add -A >/dev/null 2>&1; git commit -qm one >/dev/null 2>&1
ok "a local main moved up to HEAD does not shrink the diff" "$(exloom_derive_tier HEAD 2>/dev/null)" "3"
subrepo localonly noorigin
printf 'y\n' > src/one.go; git add -A >/dev/null 2>&1; git commit -qm one >/dev/null 2>&1
ok "with no origin, a local base is used" "$(exloom_derive_tier HEAD 2>/dev/null)" "1"
ok "...with a warning" "$(exloom_derive_tier HEAD 2>&1 >/dev/null | grep -c 'no origin/' | head -1)" "1"

section "a comment line is a comment only when nothing follows it"

subrepo comments
printf 'int a = 1;\n' > src/c.java; git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
cbeh() {   # cbeh <added line> -> behavioural|inert
  local b; b="$(git rev-parse HEAD)"
  printf 'int a = 1;\n%s\n' "$1" > src/c.java; git add -A >/dev/null 2>&1; git commit -qm x >/dev/null 2>&1
  if exloom_diff_is_behavioural "$b" HEAD; then echo behavioural; else echo inert; fi
  git reset -q --hard "$b"
}
ok "/**/ code(); -> behavioural" "$(cbeh '/**/ code();')" "behavioural"
ok "*/ code(); -> behavioural" "$(cbeh '*/ code();')" "behavioural"
ok "/* note */ -> inert" "$(cbeh '/* note */')" "inert"
ok "/** opening a javadoc -> inert" "$(cbeh '/**')" "inert"
ok "*/ closing it -> inert" "$(cbeh ' */')" "inert"
ok "// line comment -> inert" "$(cbeh '// note')" "inert"

section "hand-written receipts: cd, node -e and git apply"

subrepo handwrite
bashj() { python3 -c "import json,sys; print(json.dumps({'tool_name':'Bash','tool_input':{'command':sys.argv[1]}}))" "$1"; }
ok "cd into the verdicts folder, then a relative redirect -> denied" \
   "$(deny "$(bashj 'cd .claude/reviews/feat/plan.verdicts && echo {} > l1-reviewer.json')")" "2"
ok "...but cd there to list it -> allowed" \
   "$(deny "$(bashj 'cd .claude/reviews/feat/plan.verdicts && ls -la')")" "0"
ok "node -e writing a receipt -> denied" \
   "$(deny "$(bashj "node -e \"require('fs').writeFileSync('.claude/reviews/feat/plan.verdicts/l1-reviewer.json','{}')\"")")" "2"
printf -- '--- a/.claude/reviews/feat/plan.verdicts/l1-reviewer.json\n+++ b/.claude/reviews/feat/plan.verdicts/l1-reviewer.json\n@@ -0,0 +1 @@\n+{}\n' > fix.patch
ok "git apply of a patch that writes a receipt -> denied" "$(deny "$(bashj 'git apply fix.patch')")" "2"
printf -- '--- a/src/a.go\n+++ b/src/a.go\n@@ -0,0 +1 @@\n+x\n' > ok.patch
ok "git apply of an ordinary patch -> allowed" "$(deny "$(bashj 'git apply ok.patch')")" "0"

section "a tier's placeholder scan skips the sections that tier does not need"

subrepo tiersections
TSC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$TSC")"
for tier in 1 2; do
  awk '/^## What a revert will not undo/{keep=1} /^## /&&!/^## What a revert will not undo/{keep=0} {print keep?$0:"@@"$0}' \
      "$HOOKS_ABS/../../../scripts/fixtures/legacy-review-checklist.md" \
    | sed -e '/^@@/s/<[^>]*>/filled/g' -e 's/^@@//' -e 's/- \[ \]/- [x]/g' \
          -e "s/^\*\*Tier:\*\* .*/**Tier:** ${tier}/" > "$TSC"
  ok "tier ${tier}: the Tier 3 section's placeholders do not block" \
     "$(exloom_validate_checklist "$TSC" HEAD 1 test 2>&1 >/dev/null | grep -c 'runbook' | head -1)" "0"
done

section "the proof applies the branch's deletions"

proofrepo replaced 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf 'for t in tests/*_test.sh; do bash "$t" || exit 1; done\n' > .claude/exloom-test-command
git rm -q tests/calc_test.sh; mkdir -p tests
printf 'v=$(bash src/calc.sh); [ "$v" = "5" ]\n' > tests/new_test.sh
printf 'echo 5\n' > src/calc.sh
git add -A >/dev/null 2>&1; git commit -qm replace >/dev/null 2>&1
ok "a replaced test is removed before the runs, so the change proves" "$(prove "$B")" "0"
ok "...and the receipt says PROVED" "$(proofres)" "PROVED"

section "a git-ignored .claude/ is named, file by file"

subrepo ignored
ok "nothing ignored -> nothing listed" "$(exloom_ignored_settings feat/plan | grep -c .)" "0"
printf '.claude/\n' > .gitignore
ok "an ignored .claude/ lists the receipts and every committed-only setting" \
   "$(exloom_ignored_settings feat/plan | grep -cE 'reviews/feat/plan.md|verdicts|exloom-test-command|exloom-max-rounds|exloom-proof.disabled|exloom-lane|exloom-mutation-command|exloom-protected-branches|exloom-skip-branches|exloom-test-patterns|exloom-not-testable-patterns|exloom-docs|exloom-doc-patterns')" "13"
printf '.claude/*\n!.claude/reviews/\n!.claude/exloom-*\n' > .gitignore
ok "ignoring only local files -> nothing listed" "$(exloom_ignored_settings feat/plan | grep -c .)" "0"

section "a deletion with no new behaviour proves NO_NEW_BEHAVIOUR"

proofrepo deletion 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4
unused() { echo dead; }'; B="$BASESHA"
printf 'echo 4\n' > src/calc.sh; git add -A >/dev/null 2>&1; git commit -qm 'drop dead code' >/dev/null 2>&1
ok "a pure deletion whose suite passes -> NO_NEW_BEHAVIOUR" "$(prove "$B"; proofres)" "0
NO_NEW_BEHAVIOUR"
proofrepo deletionbroken 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
: > src/calc.sh; git add -A >/dev/null 2>&1; git commit -qm 'delete too much' >/dev/null 2>&1
ok "a deletion that breaks the suite -> NOT_PROVED" "$(prove "$B"; proofres)" "1
NOT_PROVED"
proofrepo addition 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf 'echo 4\nrm -rf /tmp/x\n' > src/calc.sh; git add -A >/dev/null 2>&1; git commit -qm add >/dev/null 2>&1
ok "an added behavioural line with no test and a passing suite -> NO_TEST_CHANGED" "$(prove "$B"; proofres)" "0
NO_TEST_CHANGED"

NC=".claude/reviews/feat/proof.md"; NV=".claude/reviews/feat/proof.verdicts"; mkdir -p "$NV"
printf '# checklist\n' > "$NC"
printf '{"check":"change-is-tested","result":"NO_NEW_BEHAVIOUR","head":"%s"}\n' "$(git rev-parse HEAD)" > "$NV/proof.json"
git add -A >/dev/null 2>&1; git commit -qm nnb >/dev/null 2>&1
nnb() { exloom_check_proof "$NC" HEAD "$(git rev-parse HEAD)" test "$1" >/dev/null 2>&1; echo $?; }
ok "NO_NEW_BEHAVIOUR passes at Tier 1" "$(nnb 1)" "0"
ok "...not at Tier 2 without a ruling" "$(nnb 2)" "2"
printf -- '- Proof: deletion only — the helper had no callers\n' >> "$NC"
git add -A >/dev/null 2>&1; git commit -qm ruling >/dev/null 2>&1
ok "...and at Tier 2 with one" "$(nnb 2)" "0"

section "the proof detects .NET and Flutter test commands"

detect() {   # detect <name> <files...> -> the command the proof chose, or its refusal
  local d="$REG/detect-$1"; shift; rm -rf "$d"; mkdir -p "$d/.claude" "$d/src"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null; git config user.email t@e.com; git config user.name t
  : > .claude/exloom-gate.enabled; local f; for f in "$@"; do mkdir -p "$(dirname "$f")"; : > "$f"; done
  git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1; git checkout -q -b feat/x
  printf 'x\n' > src/a.cs; mkdir -p t; printf 'x\n' > t/ATests.cs; git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
  bash "$PROVE" --base main 2>&1 | grep -E '^command:|no test command|more than one' | head -1
}
ok "pubspec.yaml -> flutter test" "$(detect flutter pubspec.yaml)" "command: flutter test"
ok "one .sln at the root -> dotnet test <sln>" "$(detect onesln App.sln)" "command: dotnet test App.sln"
ok "several .sln files -> a pinned command is required" \
   "$(detect twosln A.sln B.sln | grep -c 'more than one .NET')" "1"
ok "a .sln plus a loose .csproj -> a pinned command is required" \
   "$(detect slnproj App.sln Tool.csproj | grep -c 'more than one .NET')" "1"
cd "$WORK" || exit 1

section "Flutter integration tests and package files"

ok "integration_test/ -> test" "$(istest 'integration_test/app_test.dart')" "test"
ok "a nested integration_test/ -> test" "$(istest 'packages/app/integration_test/login.dart')" "test"
subrepo flutterdeps
for p in pubspec.yaml pubspec.lock Directory.Packages.props; do
  git checkout -q -B "d/$RANDOM" main; printf 'x\n' > "$p"; git add -A >/dev/null 2>&1; git commit -qm d >/dev/null 2>&1
  ok "$p is a dependency surface" \
     "$(exloom_security_surface "$(git rev-parse main)" HEAD && echo yes || echo no)" "yes"
done

section "a block is one line and a next action, unless asked for more"

short="$(EXLOOM_VERBOSE=0 _exloom_block "push" "proof missing for this commit
more detail that should not show" 2>&1)"
ok "the default block is one line" "$(printf '%s\n' "$short" | grep -c .)" "1"
ok "...naming the reason and /exloom" "$(printf '%s' "$short" | grep -c 'blocked — proof missing for this commit → run /exloom')" "1"
ok "the user's verbose setting shows everything" \
   "$(EXLOOM_VERBOSE=0 CLAUDE_PLUGIN_OPTION_VERBOSE=true _exloom_block push "a
b" 2>&1 | grep -c 'Only the user can choose the emergency bypass')" "1"

section "strict mode is a committed repo setting"

subrepo strict
SC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$SC")"
printf '**Tier:** 1\n**Lane:** standard\n\n## Escape hatches used\n- Skipped: smoke test — headless box\n' > "$SC"
smsg() { exloom_validate_checklist "$SC" HEAD 1 test 2>&1 >/dev/null | grep -c 'Certified lane, which has no escape hatches' | head -1; }
ok "no strict file -> the standard lane accepts the skip" "$(smsg)" "0"
: > .claude/exloom-strict
ok "an uncommitted strict file changes nothing" "$(smsg)" "0"
git add .claude/exloom-strict >/dev/null 2>&1; git commit -qm strict >/dev/null 2>&1
ok "a committed strict file makes every branch Certified" "$(smsg)" "1"
ok "...and the ignore check lists it" \
   "$(printf '.claude/\n' > .gitignore; exloom_ignored_settings feat/plan | grep -c 'exloom-strict')" "1"

section "the evidence report is generated; people write only rulings"

subrepo report
RPC=".claude/reviews/feat/plan.md"; RPV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$RPV"; pchoose "$RPC" work-type "Bug fix"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
RH="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO","mode":"full","model":"claude-opus-5-5"}\n' "$RH" > "$RPV/l1-reviewer.json"
printf '{"check":"change-is-tested","result":"PROVED","method":"three-run","head":"%s","matrix":""}\n' "$RH" > "$RPV/proof.json"
printf '{"check":"smoke","method":"agent-run","head":"%s","cmd":"x","exit":0,"output":"smoke.out","at":"n"}\n' "$RH" > "$RPV/smoke.json"
exloom_render_report feat/plan >/dev/null 2>&1
ok "a first render writes the skeleton and the evidence block" \
   "$(grep -cE '^## Rulings$|^<!-- exloom:report|^<!-- /exloom:report -->$' "$RPC")" "3"
ok "...with the derived tier, not a declared one" \
   "$(grep -c '^\*\*Derived tier:\*\* 1$' "$RPC"; grep -c '^\*\*Tier:\*\*' "$RPC")" "1
0"
ok "...the reviewed commit" "$(grep -c "^Reviewed code commit: ${RH}$" "$RPC")" "1"
ok "...each required reviewer's latest verdict and model" \
   "$(grep -c "^| l1-reviewer | APPROVED | ${RH:0:12} | full | claude-opus-5-5 |$" "$RPC")" "1"
ok "...and the provenance lines the gate reads" "$(grep -cE '^- (AI-assisted|Model\(s\)|Directed by|Base commit):' "$RPC")" "4"
sed -i 's/^none$/- src\/a.go:1 — PARKED: kept on purpose/' "$RPC"
exloom_render_report feat/plan >/dev/null 2>&1
ok "a re-render keeps the rulings and replaces only the block" \
   "$(grep -c 'PARKED: kept on purpose' "$RPC"; grep -c '^<!-- exloom:report' "$RPC")" "1
1"
git add -A >/dev/null 2>&1; git commit -qm report >/dev/null 2>&1
ok "the gate accepts a generated report with its receipts" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test >/dev/null 2>&1; echo $?)" "0"
RPSAVE="$(cat "$RPC")"; RPSPEC="$(git ls-files | grep -v '^\.claude/' | head -1)"; RPSPECE="$(printf '%s' "$RPSPEC" | sed 's#/#\\/#g')"
sed -i 's/^\*\*Spec:\*\* .*$/**Spec:** '"$RPSPECE"'/; s/^\*\*Lane:\*\* \(.*\)$/**Lane:** \1\n**Work type:** new feature/' "$RPC"; pchoose "$RPC" work-type "New feature"
grep -q '^\*\*Spec:\*\*' "$RPC" || sed -i 's/^\*\*Work type:\*\* new feature$/&\n**Spec:** '"$RPSPECE"'/' "$RPC"
git add -A >/dev/null 2>&1; git commit -qm unapproved >/dev/null 2>&1
ok "a new feature's push waits for a person's spec approval" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'No person approved')" "1"
sed -i 's/^## Rulings$/## Rulings\n\n- Spec approved — "looks right"/' "$RPC"; git add -A >/dev/null 2>&1; git commit -qm approved >/dev/null 2>&1
ok "an approval line an agent wrote does not count" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'No person approved')" "1"
printf '{"check":"person-input","spec":"","at":"2099-01-01T00:00:00Z","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' >> "$(exloom_verdict_dir "$RPC")/person-input.jsonl"
printf '{"check":"person-input","spec":"%s","at":"2099-01-01T00:00:00Z","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' "$(printf 'other\n' | git hash-object --stdin)" >> "$(exloom_verdict_dir "$RPC")/person-input.jsonl"
git add -A >/dev/null 2>&1; git commit -qm spokebefore >/dev/null 2>&1
ok "...nor one where the person spoke only before the spec existed, whatever the time" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'No person approved')" "1"
RPOLD="$(git ls-files | grep -v '^\.claude/' | grep -vxF "$RPSPEC" | head -1)"
if [[ -n "$RPOLD" ]]; then
  sed -i "s#^\*\*Spec:\*\* .*#**Spec:** ${RPOLD}#" "$RPC"
  printf '{"check":"person-input","spec":"%s","at":"n","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' "$(git show "HEAD:$RPOLD" | exloom_spec_fingerprint)" >> "$(exloom_verdict_dir "$RPC")/person-input.jsonl"
  git add -A >/dev/null 2>&1; git commit -qm oldfile >/dev/null 2>&1
fi
ok "...nor a spec file the branch never changed" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'No person approved')" "1"
sed -i "s#^\*\*Spec:\*\* .*#**Spec:** ${RPSPEC}#" "$RPC"; git add -A >/dev/null 2>&1; git commit -qm hlspec >/dev/null 2>&1
HLM="$REG/hlmanaged.json"; printf '{"env":{"EXLOOM_HEADLESS_APPROVE":"1"}}\n' > "$HLM"
_exloom_managed_settings_path() { printf '%s' "${HLMP:-$REG/none.json}"; }
ok "with no managed settings, nothing stands in for the person" \
   "$(EXLOOM_HEADLESS_APPROVE=1 exloom_validate_checklist "$RPC" HEAD 1 test >/dev/null 2>&1; ls "$(exloom_verdict_dir "$RPC")/headless.jsonl" 2>/dev/null | wc -l)" "0"
printf '{"env":{"EXLOOM_HEADLESS_APPROVE":"0"},"x":"EXLOOM_HEADLESS_APPROVE"}\n' > "$REG/hloff.json"
ok "...nor when managed settings only name it without setting it to 1" \
   "$(HLMP="$REG/hloff.json" exloom_validate_checklist "$RPC" HEAD 1 test >/dev/null 2>&1; ls "$(exloom_verdict_dir "$RPC")/headless.jsonl" 2>/dev/null | wc -l)" "0"
ok "EXLOOM_HEADLESS_APPROVE stands in for the person, but first records it and asks for that record to be committed" \
   "$(HLMP="$HLM" exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'headless.jsonl')" "1"
ok "...naming the spec it stood in for" "$(grep -c '"what":"spec","fingerprint":"'"$(git show "HEAD:$RPSPEC" | exloom_spec_fingerprint)"'"' "$(exloom_verdict_dir "$RPC")/headless.jsonl")" "1"
git add -A >/dev/null 2>&1; git commit -qm hlrec >/dev/null 2>&1
HLMP="$HLM" exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm hlrender >/dev/null 2>&1
ok "...and goes ahead once the record is committed" "$(HLMP="$HLM" exloom_validate_checklist "$RPC" HEAD 1 test >/dev/null 2>&1; echo $?)" "0"
ok "...but the record alone, without the person's setting, approves nothing" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'No person approved')" "1"
sed -i "s#^\*\*Spec:\*\* .*#**Spec:** ${RPSPEC}#" "$RPC"; git add -A >/dev/null 2>&1; git commit -qm backspec >/dev/null 2>&1
printf '{"check":"person-input","spec":"%s","at":"2000-01-01T00:00:00Z","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' "$(git show "HEAD:$RPSPEC" | exloom_spec_fingerprint)" >> "$(exloom_verdict_dir "$RPC")/person-input.jsonl"; git add -A >/dev/null 2>&1; git commit -qm spokeafter >/dev/null 2>&1
ok "a report whose Approvals section is out of date is refused" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'Approvals section')" "1"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm rerender >/dev/null 2>&1
ok "...and goes ahead once the approval is recorded" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test >/dev/null 2>&1; echo $?)" "0"
sed -i 's/^- Spec `.*`: approved by a person at .*$/- Spec `x`: approved by a person at 2099/' "$RPC"; git add -A >/dev/null 2>&1; git commit -qm forged >/dev/null 2>&1
ok "an Approvals line edited by hand is refused" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'Approvals section')" "1"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm unforge >/dev/null 2>&1
sed -i 's/^### Approvals$/### Approvals\n\nSpec `x`: approved by a person at 2099/' "$RPC"; git add -A >/dev/null 2>&1; git commit -qm forged2 >/dev/null 2>&1
ok "...and so is a line added there without a dash" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'Approvals section')" "1"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm unforge2 >/dev/null 2>&1
sed -i 's/^### Criteria$/#x\nSpec `x`: approved by a person at 2099\n\n### Criteria/' "$RPC"; git add -A >/dev/null 2>&1; git commit -qm forged3 >/dev/null 2>&1
ok "...and so is a line hidden after one that starts with # but is no heading" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'Approvals section')" "1"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm unforge3 >/dev/null 2>&1
FPBACK="$(pwd)"; d="$REG/fprint"; rm -rf "$d"; mkdir -p "$d/docs" "$d/.claude/reviews/feat" && cd "$d" && git init -q -b main . \
  && git config user.email t@e.com && git config user.name t && git commit -q --allow-empty -m base && git checkout -q -b feat/f
printf -- '---\nref: F-001\nstatus: draft\n---\n\nR-1 · event\n  AC-1 · unit\n' > docs/F-001-s.md
printf '# c\n**Spec:** docs/F-001-s.md\n' > .claude/reviews/feat/f.md; git add -A; git commit -qm spec
for e in PreToolUse PostToolUse; do printf '{"hook_event_name":"%s","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Approve spec docs/F-001-s.md?","options":[{"label":"Approve"}]}]},"tool_response":{"answers":{"Approve spec docs/F-001-s.md?":"Approve"}}}' "$e" | bash "$HOOKS_ABS/record-person-input.sh"; done; FPC=.claude/reviews/feat/f.md; FPK="$(git rev-parse HEAD)"
ok "a person's Approve of the spec as committed counts" "$(_exloom_person_spoke_after "$FPC" HEAD 1 docs/F-001-s.md && echo yes || echo no)" "yes"
exloom_render_report feat/f >/dev/null 2>&1
ok "...and the report shows a reader who approved it" "$(grep -c '^- Spec `docs/F-001-s.md`: approved by a person at ' "$FPC")" "1"
ok "...with the branch summary" "$(grep -c '^### Summary' "$FPC")" "1"
git checkout -q -- "$FPC" 2>/dev/null || printf '# c\n**Spec:** docs/F-001-s.md\n' > "$FPC"
ok "the person's Approve marks the spec approved" "$(grep -c '^status: approved' docs/F-001-s.md)" "1"
ok "...and keeps its file mode" "$(stat -c %a docs/F-001-s.md)" "644"
ok "...and the recorded answer holds the time it was asked" "$(grep -c '"asked":"' .claude/reviews/feat/f.verdicts/person-input.jsonl)" "1"
sed -i 's/^status: .*/status: draft/' docs/F-001-s.md; git add -A; git commit -qm approved
ok "...and a change to that status line does not void the approval" "$(_exloom_person_spoke_after "$FPC" HEAD 1 docs/F-001-s.md && echo yes || echo no)" "yes"
printf 'R-9 · event: WHEN x THE SYSTEM SHALL y\n' >> docs/F-001-s.md; git add -A; git commit -qm edited
ok "...but any other edit after it voids it" "$(_exloom_person_spoke_after "$FPC" HEAD 1 docs/F-001-s.md && echo yes || echo no)" "no"
ok "in front matter that never closes, the status line is part of the fingerprint" \
   "$( [[ "$(printf -- '---\nstatus: x\nR-1\n' | exloom_spec_fingerprint)" == "$(printf -- '---\nstatus: y\nR-1\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "differ"
ok "only the first status line of the front matter is left out" \
   "$( [[ "$(printf -- '---\nstatus: a\nstatus: x\n---\n' | exloom_spec_fingerprint)" == "$(printf -- '---\nstatus: b\nstatus: y\n---\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "differ"
ok "...and a change to it alone keeps the fingerprint" \
   "$( [[ "$(printf -- '---\nstatus: draft\n---\nR-1\n' | exloom_spec_fingerprint)" == "$(printf -- '---\nstatus: approved\n---\nR-1\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "same"
ok "...but any other status value is part of it" \
   "$( [[ "$(printf -- '---\nstatus: draft\n---\nR-1\n' | exloom_spec_fingerprint)" == "$(printf -- '---\nstatus: built\n---\nR-1\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "differ"
ok "a status line carrying anything but a status value is part of the fingerprint" \
   "$( [[ "$(printf -- '---\nstatus: draft # R-9 x\n---\n' | exloom_spec_fingerprint)" == "$(printf -- '---\nstatus: draft\n---\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "differ"
ok "...while the template's own line is left out" \
   "$( [[ "$(printf -- '---\nstatus: draft          # draft | approved | superseded | built\n---\n' | exloom_spec_fingerprint)" == "$(printf -- '---\nstatus: approved          # draft | approved | superseded | built\n---\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "same"
ok "a status line outside the front matter is part of the fingerprint" \
   "$( [[ "$(printf 'a\nstatus: x\n' | exloom_spec_fingerprint)" == "$(printf 'a\nstatus: y\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "differ"
ok "line endings alone do not change a fingerprint" "$(printf 'a\r\nb\r\n' | exloom_spec_fingerprint)" "$(printf 'a\nb\n' | exloom_spec_fingerprint)"
ok "NUL bytes are part of the fingerprint" "$( [[ "$(printf 'a\000b\n' | exloom_spec_fingerprint)" == "$(printf 'ab\n' | exloom_spec_fingerprint)" ]] && echo same || echo differ)" "differ"
git reset -q --hard "$FPK"; git rm -q docs/F-001-s.md; git commit -qm gone
printf '{"check":"person-input","spec":"e69de29bb2d1d6434b8b29ae775ad8c2e48c5391","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' >> .claude/reviews/feat/f.verdicts/person-input.jsonl
ok "...and a spec deleted at the tip never matches" "$(_exloom_person_spoke_after "$FPC" HEAD 1 docs/F-001-s.md && echo yes || echo no)" "no"
git checkout -q -b feat/e main; mkdir -p docs; : > docs/F-002-e.md; printf '# c\n**Spec:** docs/F-002-e.md\n' > .claude/reviews/feat/e.md; git add -A; git commit -qm empty
printf '{"check":"person-input","spec":"e69de29bb2d1d6434b8b29ae775ad8c2e48c5391","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' >> .claude/reviews/feat/e.verdicts/person-input.jsonl 2>/dev/null \
  || { mkdir -p .claude/reviews/feat/e.verdicts; printf '{"check":"person-input","spec":"e69de29bb2d1d6434b8b29ae775ad8c2e48c5391","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' > .claude/reviews/feat/e.verdicts/person-input.jsonl; }
ok "...nor an empty one" "$(_exloom_person_spoke_after .claude/reviews/feat/e.md HEAD 1 docs/F-002-e.md && echo yes || echo no)" "no"
cd "$FPBACK"
printf '%s\n' "$RPSAVE" > "$RPC"
sed -i 's/^\*\*Spec:\*\* .*$/**Spec:** '"$RPSPECE"'/' "$RPC"; grep -q '^\*\*Spec:\*\*' "$RPC" || printf '**Spec:** %s\n' "$RPSPEC" >> "$RPC"
sed -i '/^\*\*Work type:\*\*/d' "$RPC"; mv "$(exloom_verdict_dir "$RPC")/person-input.jsonl" "$REG/pi.keep"; git add -A >/dev/null 2>&1; git commit -qm blankwt >/dev/null 2>&1
printf 'certified\n' > .claude/exloom-lane; git add .claude/exloom-lane >/dev/null 2>&1
ok "a repository set to certified cannot be lowered by the checklist" "$(exloom_branch_lane "$RPC" HEAD 1 '**Lane:** standard')" "certified"
git rm -q --cached .claude/exloom-lane >/dev/null 2>&1; rm -f .claude/exloom-lane
ok "a sprint label no person chose does not make the lane sprint" \
   "$(exloom_branch_lane "$RPC" HEAD 1 '**Lane:** sprint')" "standard"
ok "...and a work-type label no person chose does not skip approval" \
   "$(exloom_work_type "$REG/none.md" HEAD 1)" "new feature"
ok "removing the recorded answers in a commit blocks the push" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'Review evidence is missing from the commit')" "1"
mv "$REG/pi.keep" "$(exloom_verdict_dir "$RPC")/person-input.jsonl"
printf '%s\n' "$RPSAVE" > "$RPC"; sed -i '/^\*\*Work type:\*\*/d; s/^\*\*Spec:\*\* .*$/**Spec:** none/' "$RPC"
printf '**Work type:** new feature\n' >> "$RPC"; git add -A >/dev/null 2>&1; git commit -qm nospec >/dev/null 2>&1
ok "a new feature cannot drop its spec to skip approval" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'needs a spec a person approved')" "1"
sed -i '/^\*\*Work type:\*\*/d' "$RPC"; git add -A >/dev/null 2>&1; git commit -qm legacy >/dev/null 2>&1
ok "...and a work type no person chose counts as a new feature, so it needs a spec too" \
   "$(exloom_validate_checklist "$RPC" HEAD 1 test 2>&1 >/dev/null | grep -c 'needs a spec a person approved')" "1"
pchoose "$RPC" work-type "Bug fix"; git add -A >/dev/null 2>&1; git commit -qm bugfixback >/dev/null 2>&1
printf '%s\n' "$RPSAVE" > "$RPC"; git add -A >/dev/null 2>&1; git commit -qm restore >/dev/null 2>&1
git checkout -q -b feat/deep
mkdir -p src/auth; printf 'x\n' > src/auth/login.go; git add -A >/dev/null 2>&1; git commit -qm auth >/dev/null 2>&1
mkdir -p .claude/reviews/feat; cp "$RPC" .claude/reviews/feat/deep.md; cp -r "$RPV" .claude/reviews/feat/deep.verdicts
pchoose .claude/reviews/feat/deep.md work-type "Bug fix"; exloom_render_report feat/deep >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm deep >/dev/null 2>&1
ok "a report for a Tier 3 diff is held to Tier 3 without a declared tier" \
   "$(exloom_validate_checklist .claude/reviews/feat/deep.md HEAD 1 test 2>&1 >/dev/null | grep -c 'Tier 3 requires a verdict receipt' | head -1)" "1"

section "/exloom knows the next step"

subrepo nextstep
NSV=".claude/reviews/feat/plan.verdicts"; NSC=".claude/reviews/feat/plan.md"
ok "no checklist -> init" "$(exloom_next_step feat/plan)" "init"
ok "the summary of a branch with no checklist is quiet" \
   "$(exloom_branch_summary feat/plan 2>&1 | grep -c 'No such file')" "0"
exloom_render_report feat/plan >/dev/null 2>&1
ok "an uncommitted checklist -> commit" "$(exloom_next_step feat/plan)" "commit"
ok "provenance names the git user, not the email" "$(grep -c '^- Directed by: t$' "$NSC")" "1"
git add -A >/dev/null 2>&1; git commit -qm init >/dev/null 2>&1
printf 'w\n' > src/w.go
ok "uncommitted work outside .claude/reviews -> commit-work" "$(exloom_next_step feat/plan)" "commit-work"
rm -f src/w.go
ok "standard lane, no spec -> spec" "$(exloom_next_step feat/plan)" "spec"
mkdir -p docs/specs; printf '# F-001\n' > docs/specs/F-001-x.md
sed -i 's/^\*\*Spec:\*\* none$/**Spec:** docs\/specs\/F-001-x.md/' "$NSC"
git add -A >/dev/null 2>&1; git commit -qm spec >/dev/null 2>&1
ok "a spec nobody has read -> spec-review" "$(exloom_next_step feat/plan)" "spec-review"
printf '\n## Spec reviewer notes\n' >> "$NSC"; git add -A >/dev/null 2>&1; git commit -qm lookalike >/dev/null 2>&1
ok "...and a heading that only starts the same does not end it" "$(exloom_next_step feat/plan)" "spec-review"
printf '\n## Spec review\n\n- READY\n' >> "$NSC"; git add -A >/dev/null 2>&1; git commit -qm specreview >/dev/null 2>&1
ok "a read spec nobody approved -> spec-approval" "$(exloom_next_step feat/plan)" "spec-approval"
sed -i 's/^## Rulings$/## Rulings\n\n- Spec approved — "go"/' "$NSC"; mkdir -p "$(exloom_verdict_dir "$NSC")"
printf '{"check":"person-input","spec":"%s","at":"n","branch":"'"$(exloom_branch_identity HEAD)"'"}\n' "$(git show HEAD:docs/specs/F-001-x.md | exloom_spec_fingerprint)" >> "$(exloom_verdict_dir "$NSC")/person-input.jsonl"; git add -A >/dev/null 2>&1; git commit -qm approved >/dev/null 2>&1
ok "spec but no plan -> plan" "$(exloom_next_step feat/plan)" "plan"
printf '### Task 1 — a\n### Task 2 — b\n' > docs/plans/p.md
sed -i 's/^\*\*Plan:\*\* none$/**Plan:** docs\/plans\/p.md/' "$NSC"
git add -A >/dev/null 2>&1; git commit -qm plan >/dev/null 2>&1
ok "spec and plan committed are not code -> build" "$(exloom_next_step feat/plan)" "build"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
ok "code committed, no task approved -> build" "$(exloom_next_step feat/plan)" "build"
mkdir -p "$NSV"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","mode":"task","task":"1"}\n' "$(git rev-parse HEAD)" > "$NSV/l1-reviewer.tasks.json"
git add -A >/dev/null 2>&1; git commit -qm t1 >/dev/null 2>&1
ok "one of two tasks approved -> build" "$(exloom_next_step feat/plan)" "build"
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","mode":"task","task":"2"}\n' "$(git rev-parse HEAD)" >> "$NSV/l1-reviewer.tasks.json"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm t2 >/dev/null 2>&1
ok "every task approved, no reviewer has run -> review" "$(exloom_next_step feat/plan)" "review"
git checkout -q -b feat/sprint
sed -i -e 's/^\*\*Lane:\*\* standard$/**Lane:** sprint/' -e 's/^\*\*Spec:\*\* .*$/**Spec:** none/' -e 's/^\*\*Plan:\*\* .*$/**Plan:** none/' "$NSC"; pchoose "$NSC" quick-fix Yes
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm sprint >/dev/null 2>&1
ok "the sprint lane needs no spec or plan -> review" "$(exloom_next_step feat/plan)" "review"
git checkout -q feat/plan
NSH="$(git rev-parse HEAD)"
mkdir -p "$NSV"; git checkout -q -b feat/rejected
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES"}\n' "$NSH" > "$NSV/l1-reviewer.json"
printf '{"round":1,"agent":"l1-reviewer","severity":"HIGH","scope":"IN-SCOPE","cite":"src/a.go:1","fingerprint":"f","head":"%s","at":"n"}\n' "$NSH" > "$NSV/l1-reviewer.findings.jsonl"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm rej >/dev/null 2>&1
ok "a rejection with open findings -> fix" "$(exloom_next_step feat/plan)" "fix"
git checkout -q feat/plan; git branch -q -D feat/rejected; rm -rf "$(exloom_receipt_mirror feat/plan)"
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO"}\n' "$NSH" > "$NSV/l1-reviewer.json"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm ok >/dev/null 2>&1
ok "reviewed but no proof -> proof" "$(exloom_next_step feat/plan)" "proof"
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$NSH" > "$NSV/proof.json"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm proof >/dev/null 2>&1
ok "proved but no smoke test -> smoke" "$(exloom_next_step feat/plan)" "smoke"
printf '{"check":"smoke","method":"agent-run","head":"%s","cmd":"x","exit":0,"output":"smoke.out","at":"n"}\n' "$NSH" > "$NSV/smoke.json"
exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm smoke >/dev/null 2>&1
ok "everything in place -> push" "$(exloom_next_step feat/plan)" "push"
ok "the status is one line" "$(exloom_status_line feat/plan | grep -c .)" "1"
ok "...naming tier, proof and the next step" \
   "$(exloom_status_line feat/plan | grep -cE '^Tier 1 · task 2/2 · round [0-9]+/3 · proof ✓ · 1 rulings · next: push$')" "1"
mkdir -p docs/plans; printf '### Task 1 — a\n### Task 2 — b\n### Task 3 — c\n' > docs/plans/p.md
printf '{"agent":"l1-reviewer","head":"%s","verdict":"APPROVED","mode":"task","task":"1"}\n' "$NSH" > "$NSV/l1-reviewer.tasks.json"
sed -i 's/^\*\*Lane:\*\* standard$/**Lane:** standard\n**Plan:** docs\/plans\/p.md/' .claude/reviews/feat/plan.md
ok "with a plan, the status shows tasks reviewed and approved" \
   "$(exloom_status_line feat/plan | grep -cE '^Tier 1 · task 1/3 · round ')" "1"
printf '{"agent":"l1-reviewer","key":"final","kind":"review","tool_use_id":"t","dispatch_head":"%s","prompt_hash":"x","extra":false,"at":"2026-01-01T10:00:00Z"}\n' "$NSH" > "$NSV/dispatches.jsonl"
sed -i 's/^none$/- src\/a.go:1 — PARKED: fine/' .claude/reviews/feat/plan.md
ok "the branch summary line has duration, rounds, criteria and rulings" \
   "$(exloom_branch_summary feat/plan "2026-01-01T10:42:00Z" | grep -cE '^42 min · [0-9]+ review rounds? · no countable criteria \(needs an F-nnn spec with R-n/AC-n lines\) · 2 rulings$')" "1"
SUMBACK="$(pwd)"; d="$REG/sumtime"; rm -rf "$d"; mkdir -p "$d/.claude/reviews/feat" "$d/.claude/reviews/feat/t.verdicts" && cd "$d" && git init -q -b main . \
  && git config user.email t@e.com && git config user.name t && printf '# c\n' > .claude/reviews/feat/t.md && git add -A \
  && GIT_COMMITTER_DATE=2026-01-01T09:00:00Z GIT_AUTHOR_DATE=2026-01-01T09:00:00Z git commit -qm init \
  && printf '{"agent":"l1-reviewer","key":"final","at":"2026-01-01T10:00:00Z"}\n' > .claude/reviews/feat/t.verdicts/dispatches.jsonl
  ok "the summary times the branch from its checklist, not from the first review" \
     "$(exloom_branch_summary feat/t "2026-01-01T10:42:00Z" | cut -d' ' -f1-4)" "1 h 42 min"
cd "$SUMBACK"
NSPEC="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' "$NSC" | head -1 | tr -d '\r[:space:]')"
cp "$NSPEC" "$REG/spec.bak"
printf '# F-001\n\nR-1 . event: x\n  AC-1 . unit: y\n  AC-2 . unit: z\n' > "$NSPEC"
ok "...counting criteria when the spec names them" \
   "$(exloom_branch_summary feat/plan "2026-01-01T10:42:00Z" | grep -cE ' · [0-9]+/2 criteria proved · ')" "1"
NSPV="$NSV/proof.json"; cp "$NSPV" "$REG/proof.bak" 2>/dev/null || :
printf '{"result":"PROVED","matrix":"F-001/R-1/AC-1=t1=yes;F-009/R-1/AC-1=t2=yes;F-009/R-1/AC-2=t3=yes"}\n' >> "$NSPV"
ok "...counting only the spec's own refs as proved" \
   "$(exloom_branch_summary feat/plan "2026-01-01T10:42:00Z" | grep -c ' · 1/2 criteria proved · ')" "1"
cp "$REG/proof.bak" "$NSPV" 2>/dev/null || rm -f "$NSPV"
cp "$REG/spec.bak" "$NSPEC"
sed -i 's/^\*\*Spec:\*\* .*/**Spec:** docs\/specs\/gone.md/' .claude/reviews/feat/plan.md
ok "...naming a spec path with no file behind it" "$(exloom_branch_summary feat/plan | grep -c ' · spec docs/specs/gone.md not found · ')" "1"
sed -i 's/^\*\*Spec:\*\* .*/**Spec:** none/' .claude/reviews/feat/plan.md
ok "...and saying so when there is no spec"   "$(exloom_branch_summary feat/plan | grep -c ' · no spec · ')" "1"
mkdir -p .claude/reviews/feat/plan.verdicts; cp .claude/reviews/feat/plan.verdicts/person-input.jsonl "$REG/pij.bak" 2>/dev/null
printf '{"check":"person-input","spec":"x","branch":"y","asked":"2026-01-01T10:05:00Z","at":"2026-01-01T10:35:00Z"}\n' >> .claude/reviews/feat/plan.verdicts/person-input.jsonl
ok "the summary separates working time from time spent waiting for a person" \
   "$(exloom_branch_summary feat/plan "2026-01-01T10:42:00Z" | grep -c '^42 min (12 min working, 30 min waiting for a person) · ')" "1"
if [[ -f "$REG/pij.bak" ]]; then cp "$REG/pij.bak" .claude/reviews/feat/plan.verdicts/person-input.jsonl; else rm -f .claude/reviews/feat/plan.verdicts/person-input.jsonl; fi
git checkout -q -- .claude/reviews/feat/plan.md
rm -f .claude/exloom-gate.enabled
ok "with the gate switch gone the step is never setup" "$(exloom_next_step feat/plan | grep -c '^setup$')" "0"

section "review evidence is committed once, at the push step"

ocpv() {
  printf '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":%s}}' \
    "$(python3 -c 'import json,sys;print(json.dumps(sys.argv[1]))' "$1")" \
    | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1
  echo $?
}
OCPJ='{"session_id":"s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push"}}'
subrepo onecommit
OCV=".claude/reviews/feat/plan.verdicts"; OCC=".claude/reviews/feat/plan.md"
exloom_render_report feat/plan >/dev/null 2>&1
sed -i -e 's/^\*\*Lane:\*\* standard$/**Lane:** sprint/' "$OCC"; pchoose "$OCC" quick-fix Yes
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm code >/dev/null 2>&1
ok "clean receipts: reset --hard is allowed"   "$(ocpv 'git reset --hard')" "0"
ok "...a clean discard does not hide a receipt write after it" "$(ocpv 'git checkout . && echo x > .claude/reviews/feat/plan.verdicts/l1-reviewer.json')" "2"
ok "...nor does one run from a subfolder"     "$(cd src && ocpv 'git reset --hard')" "0"
OCH="$(git rev-parse HEAD)"; mkdir -p "$OCV"
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO"}\n' "$OCH" > "$OCV/l1-reviewer.json"
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$OCH" > "$OCV/proof.json"
printf '{"check":"smoke","method":"agent-run","head":"%s","cmd":"x","exit":0,"output":"smoke.out","at":"n"}\n' "$OCH" > "$OCV/smoke.json"
exloom_render_report feat/plan >/dev/null 2>&1
OCS0="$(git status --porcelain | sort)"; OCI0="$(git diff --cached --name-only)"
ok "uncommitted receipts -> push, not commit"  "$(exloom_next_step feat/plan)" "push"
ok "...without moving HEAD"                    "$(git rev-parse HEAD)" "$OCH"
ok "...or changing git status"                 "$(git status --porcelain | sort)" "$OCS0"
ok "...or the index"                           "$(git diff --cached --name-only)" "$OCI0"
ok "the gate at HEAD still blocks"             "$(exloom_validate_checklist "$OCC" HEAD 1 test >/dev/null 2>&1 && echo passes || echo blocks)" "blocks"
ok "a push with uncommitted evidence is refused" "$(printf '%s' "$OCPJ" | bash "$HOOKS_ABS/block-unverified-push.sh" >/dev/null 2>&1; echo $?)" "2"
ok "...naming the uncommitted review evidence" \
   "$(printf '%s' "$OCPJ" | bash "$HOOKS_ABS/block-unverified-push.sh" 2>&1 >/dev/null | grep -c 'uncommitted review evidence' | grep -qv '^0$' && echo yes)" "yes"
OCR0="$(cat "$OCV"/*.json | git hash-object --stdin)"
ok "a discard is not refused"                  "$(ocpv 'git reset --hard')" "0"
git reset -q --hard; git clean -qfd -- .claude
ok "...and it does wipe the receipts from the working tree" "$(ls "$OCV/l1-reviewer.json" 2>/dev/null | wc -l | tr -d ' ')" "0"
exloom_next_step feat/plan >/dev/null
ok "the next step restores every receipt from .git/exloom" "$(cat "$OCV"/*.json 2>/dev/null | git hash-object --stdin)" "$OCR0"
printf 'l\n' > "$OCV/proof.json"; exloom_sync_receipts feat/plan
ok "a receipt rewritten in the working tree is kept as written, not restored over" "$(cat "$OCV/proof.json")" "l"
ok "...and the mirror keeps what it had, so the gate still sees the cut" "$(grep -c PROVED "$(exloom_receipt_mirror feat/plan)/proof.json")" "1"
printf 'a\nb\n' > "$OCV/x.JSON"; exloom_sync_receipts feat/plan; printf 'z\n' > "$OCV/x.JSON"; exloom_sync_receipts feat/plan
ok "...whatever the receipt's name or letter case" "$(head -1 "$(exloom_receipt_mirror feat/plan)/x.JSON")" "a"
rm -f "$OCV/x.JSON" "$(exloom_receipt_mirror feat/plan)/x.JSON"
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$OCH" > "$OCV/proof.json"; exloom_sync_receipts feat/plan
ln -s /etc/hostname "$OCV/evil" 2>/dev/null; exloom_sync_receipts feat/plan
ok "a symlink among the receipts is never copied" "$(ls "$(git rev-parse --git-dir)/exloom/$OCV" | grep -c '^evil$')" "0"
rm -f "$OCV/evil"
exloom_render_report feat/plan >/dev/null 2>&1
ok "copying a file into the receipts folder is refused" "$(ocpv 'cp /tmp/x .claude/reviews/feat/plan.verdicts')" "2"
ok "...or after a cd, ended by a separator" "$(ocpv 'cd .claude && cp /tmp/x reviews/feat/plan.verdicts;true')" "2"
ok "...and linking one into the mirror" "$(ocpv 'ln -s /tmp/x .git/exloom/a/.claude/reviews/feat/plan.verdicts')" "2"
ok "running the recording hook by hand is refused" "$(ocpv 'printf x | bash hooks/record-person-input.sh')" "2"
ok "writing into the .git/exloom mirror is refused like the receipts themselves" \
   "$(ocpv 'echo x >> .git/exloom/.claude/reviews/feat/plan.verdicts/l1-reviewer.json')" "2"
ok "...and so is the Write tool" "$(printf '%s' '{"tool_name":"Write","tool_input":{"file_path":".git/exloom/.claude/reviews/feat/plan.verdicts/l1-reviewer.json","content":"x"}}' | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1; echo $?)" "2"
ok "...but a soft reset is allowed"             "$(ocpv 'git reset --soft HEAD~1')" "0"
ok "...but stash list is allowed"              "$(ocpv 'git stash list')" "0"
ok "...and a commit message heredoc with an apostrophe" "$(ocpv $'git commit -F - <<\'EOF\'\nit\'s done\nEOF')" "0"
ok "...but restore --staged of another file is allowed" "$(ocpv 'git restore --staged src/a.go')" "0"
ok "...and restore of another file"            "$(ocpv 'git restore src/a.go')" "0"
ok "...but a branch whose name ends in -f checks out" "$(ocpv 'git checkout feat/x-f')" "0"
ok "...but ./src/a.go restores"                 "$(ocpv 'git restore ./src/a.go')" "0"
ok "...and --staged -- src/a.go"                "$(ocpv 'git restore --staged -- src/a.go')" "0"
ok "...and --staged . only unstages"            "$(ocpv 'git restore --staged .')" "0"
ok "...and checkout -b to a new branch"         "$(ocpv 'git checkout -b fix-x')" "0"
ok "...or after a cd"                           "$(ocpv 'cd .claude/reviews && git restore feat')" "2"
ok "...or by absolute path"                     "$(ocpv "git restore '$PWD/.claude/reviews'")" "2"
ok "...but --staged with a source only touches the index" "$(ocpv 'git restore -S -s HEAD~1 .')" "0"
ok "...but checkout of HEAD~1 is allowed"       "$(ocpv 'git checkout HEAD~1')" "0"
ok "...and git status"                          "$(ocpv 'git status')" "0"
ok "...and git log in a pipeline"               "$(ocpv 'git log --oneline | head -3')" "0"
ok "...but a mixed reset is allowed"            "$(ocpv 'git reset --mixed HEAD~1')" "0"
ok "...and switch --detach"                     "$(ocpv 'git switch --detach HEAD')" "0"
ok "...and a relative -C into a subfolder"      "$(ocpv 'git -C src checkout a.go')" "0"
ok "the status line reads the uncommitted proof" "$(exloom_status_line feat/plan | grep -c 'proof ✓')" "1"
git config --unset user.email; git config --unset user.name; git config user.useConfigOnly true
ok "no git identity: still push, not a silent HEAD" \
   "$(GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 exloom_next_step feat/plan 2>/dev/null)" "push"
git config user.email t@e.com; git config user.name t
git add .claude/reviews >/dev/null 2>&1; git commit -qm "chore(review): record the review of feat/plan" >/dev/null 2>&1
ok "one commit of .claude/reviews passes the gate at HEAD" \
   "$(exloom_validate_checklist "$OCC" HEAD 1 test >/dev/null 2>&1; echo $?)" "0"
git checkout -q -b feat/untracked main; rm -rf .claude/reviews/feat/untracked.md
exloom_render_report feat/untracked >/dev/null 2>&1
ok "an untracked checklist is still committed first -> commit" "$(exloom_next_step feat/untracked)" "commit"

section "the reviewer model is a committed per-repo setting, Opus by default"

subrepo revmodel
ok "no setting -> opus" "$(exloom_reviewer_model l1-reviewer)" "opus"
printf 'l1-reviewer: sonnet\n' > .claude/exloom-reviewer-model
ok "an uncommitted setting is ignored" "$(exloom_reviewer_model l1-reviewer)" "opus"
git add .claude/exloom-reviewer-model >/dev/null 2>&1; git commit -qm model >/dev/null 2>&1
ok "a committed setting names the reviewer's model" "$(exloom_reviewer_model l1-reviewer)" "sonnet"
ok "...and leaves the others on opus" "$(exloom_reviewer_model security-auditor)" "opus"
ok "the ignore check lists it" \
   "$(printf '.claude/\n' > .gitignore; exloom_ignored_settings feat/plan | grep -c 'exloom-reviewer-model')" "1"

section "during the fix loop only the fixer commits code"

subrepo fixloop
FLC=".claude/reviews/feat/plan.md"; FLV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$FLV"
printf '# r\n\n## Rulings\n\nnone\n' > "$FLC"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
FLH="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES","at":"2026-01-01T10:00:00Z"}\n' "$FLH" > "$FLV/l1-reviewer.json"
printf '{"round":1,"agent":"l1-reviewer","severity":"HIGH","scope":"IN-SCOPE","cite":"src/a.go:1","fingerprint":"f","head":"%s","at":"n"}\n' "$FLH" > "$FLV/l1-reviewer.findings.jsonl"
fl() {   # fl <command> [agent_id] -> exit code of the hook
  python3 -c "
import json,sys
d={'session_id':'s','hook_event_name':'PreToolUse','tool_name':'Bash','tool_input':{'command':sys.argv[1]}}
if sys.argv[2]: d.update(agent_id=sys.argv[2], agent_type='exloom:fixer')
print(json.dumps(d))" "$1" "${2:-}" | bash "$HOOKS_ABS/guard-fix-loop.sh" >/dev/null 2>&1; echo $?
}
printf 'b\n' > src/a.go; git add src/a.go
ok "the main session committing code with an open rejection -> refused" "$(fl 'git commit -m fix')" "2"
ok "...the fixer subagent committing it -> allowed" "$(fl 'git commit -m fix' agent-1)" "0"
git reset -q src/a.go
printf 'x\n' > .claude/reviews/feat/note.md; git add .claude/reviews/feat/note.md
ok "committing only review files -> allowed" "$(fl 'git commit -m review')" "0"
git commit -qm note >/dev/null 2>&1
sed -i 's/^none$/- src\/a.go:1 — PARKED: kept/' "$FLC"; git add -A >/dev/null 2>&1; git commit -qm ruled >/dev/null 2>&1
printf 'c\n' > src/b.go; git add src/b.go
ok "once every finding is ruled, the session commits again" "$(fl 'git commit -m next')" "0"
ok "an ordinary command is not judged" "$(fl 'git status')" "0"

section "smoke evidence: agent-run for CLI and API, an end-to-end run or a pasted result for UI, pasted at Tier 3 without UI"

subrepo smoke
SMC=".claude/reviews/feat/plan.md"; SMV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$SMV"; pchoose "$SMC" work-type "Bug fix"
SMOKE="$(cd "$(dirname "$LIB_ABS")/../scripts" && pwd)/record-smoke.sh"
printf 'echo 4\n' > src/calc.sh; git add -A >/dev/null 2>&1; git commit -qm calc >/dev/null 2>&1
SMH="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO"}\n' "$SMH" > "$SMV/l1-reviewer.json"
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$SMH" > "$SMV/proof.json"
smchk() { exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1
  exloom_validate_checklist "$SMC" HEAD 1 test 2>&1 >/dev/null; }
ok "no smoke evidence -> blocked" "$(smchk | grep -c 'smoke test' | head -1)" "1"
bash "$SMOKE" -- bash src/calc.sh >/dev/null 2>&1
ok "the script records the command, exit code and commit" \
   "$(tail -1 "$SMV/smoke.json" | grep -cE "\"head\":\"$(git rev-parse HEAD)\".*\"exit\":0")" "1"
ok "...and the output it printed" "$(grep -c '^4$' "$SMV/smoke.out")" "1"
ok "an agent-run receipt satisfies a Tier 1 CLI change" "$(smchk | grep -c 'smoke test' | head -1)" "0"
bash "$SMOKE" -- false >/dev/null 2>&1
ok "a failing command does not" "$(smchk | grep -c 'smoke test' | head -1)" "1"
mkdir -p web; printf '<p/>\n' > web/page.html; git add -A >/dev/null 2>&1; git commit -qm ui >/dev/null 2>&1
SMH="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"APPROVED","round_needed":"NO"}\n' "$SMH" >> "$SMV/l1-reviewer.json"
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$SMH" >> "$SMV/proof.json"
bash "$SMOKE" -- true >/dev/null 2>&1
ok "a UI change is not covered by a plain agent receipt" "$(smchk | grep -c 'end-to-end test or a pasted result' | head -1)" "1"
bash "$SMOKE" --method e2e -- false >/dev/null 2>&1
ok "...nor by an end-to-end run that failed" "$(smchk | grep -c 'smoke test' | head -1)" "1"
bash "$SMOKE" --method e2e -- true >/dev/null 2>&1
ok "the recorder names the method" "$(tail -1 "$SMV/smoke.json" | grep -c '"method":"e2e"')" "1"
ok "...and a passing end-to-end run covers a UI change" "$(smchk | grep -c 'smoke test' | head -1)" "0"
ok "...the report says how the smoke test ran" "$(grep -c '^e2e: ' "$SMC")" "1"
printf '<p>more</p>\n' >> web/page.html; git add -A >/dev/null 2>&1; git commit -qm ui2 >/dev/null 2>&1
ok "...but not once the UI changed after it" "$(exloom_check_smoke "$SMC" HEAD "$(git rev-parse HEAD)" test 1 2>&1 | grep -c "end-to-end test or a pasted result")" "1"
ok "an unknown method is refused" "$(bash "$SMOKE" --method looked -- true >/dev/null 2>&1; echo $?)" "2"
printf 'echo ok\n' > "$REG/outside-smoke.sh"
ok "a smoke script outside the repository is refused" "$(bash "$SMOKE" -- bash "$REG/outside-smoke.sh" >/dev/null 2>&1; echo $?)" "2"
printf 'echo ok\n' > inside-smoke.sh
ok "...and one inside it runs" "$(bash "$SMOKE" -- bash inside-smoke.sh >/dev/null 2>&1; echo $?)" "0"
rm -f inside-smoke.sh
sm3() { git add -A >/dev/null 2>&1; git commit -qm e >/dev/null 2>&1
  exloom_check_smoke "$SMC" HEAD "$(git rev-parse HEAD)" test 3 2>&1 | grep -c 'Tier 3 change needs a person'; }
ok "at Tier 3 a plain agent receipt does not cover a UI change" "$(bash "$SMOKE" -- true >/dev/null 2>&1; sm3)" "1"
ok "...nor an end-to-end run that failed" "$(bash "$SMOKE" --method e2e -- false >/dev/null 2>&1; sm3)" "1"
ok "...but a passing end-to-end run does" "$(bash "$SMOKE" --method e2e -- true >/dev/null 2>&1; sm3)" "0"
printf '<p>again</p>\n' >> web/page.html; git add -A >/dev/null 2>&1; git commit -qm ui3 >/dev/null 2>&1
ok "...until the UI changes after it" "$(sm3)" "1"
ok "a browser check needs its observations" "$(bash "$SMOKE" --method browser >/dev/null 2>&1; echo $?)" "2"
printf 'looked fine\n' > "$REG/obs.txt"
ok "...stated as tool, URL and what was seen" "$(bash "$SMOKE" --method browser --observed "$REG/obs.txt" >/dev/null 2>&1; echo $?)" "2"
printf 'Tool: playwright plugin\nURL: http://localhost:4200/page.html\nObserved: the paragraph "again" is shown\n' > "$REG/obs.txt"
bash "$SMOKE" --method browser --observed "$REG/obs.txt" >/dev/null 2>&1
ok "a browser check is recorded with its method and tool" \
   "$(tail -1 "$SMV/smoke.json" | grep -c '"method":"browser".*"cmd":"observed with playwright plugin","exit":0,')" "1"
ok "...and what was seen is kept" "$(grep -c '^Observed: the paragraph' "$SMV/smoke.out")" "1"
ok "...it covers a UI change at Tier 3" "$(sm3)" "0"
ok "...and below it" "$(exloom_check_smoke "$SMC" HEAD "$(git rev-parse HEAD)" test 1 2>&1 | grep -c 'smoke test')" "0"
sed -i 's/^## Rulings$/## Smoke test\n\nOpened \/page.html; the paragraph rendered.\n\n## Rulings/' "$SMC"
ok "...and the pasted section satisfies it" "$(smchk | grep -c 'smoke test' | head -1)" "0"

subrepo smoke3
mkdir -p .claude/reviews/feat; printf '# checklist\n' > "$SMC"
printf 'echo 5\n' > src/calc.sh; git add -A >/dev/null 2>&1; git commit -qm calc >/dev/null 2>&1
ok "at Tier 3 an end-to-end receipt does not cover a change with no UI" \
   "$(bash "$SMOKE" --method e2e -- true >/dev/null 2>&1; sm3)" "1"
ok "...nor does a browser check" "$(bash "$SMOKE" --method browser --observed "$REG/obs.txt" >/dev/null 2>&1; sm3)" "1"
smq() {   # smq <answer> [pre-filled] — the person's answer to the smoke question
  local q="Smoke result for branch $(git rev-parse --abbrev-ref HEAD) shows the expected result?" ti
  ti="$(printf '{"questions":[{"question":"%s","multiSelect":false,"options":[{"label":"Yes"},{"label":"No"}]}]%s}' "$q" "${2:-}")"
  printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$ti" | bash "$HOOKS_ABS/record-person-input.sh"
  printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"%s":"%s"}}}' "$ti" "$q" "$1" | bash "$HOOKS_ABS/record-person-input.sh"
}
git commit -qm base --allow-empty >/dev/null 2>&1
bash "$SMOKE" -- echo calc-ok >/dev/null 2>&1
ok "at Tier 3 an agent-run receipt alone does not cover a change with no UI" "$(sm3)" "1"
smq No
ok "...nor with the person's No" "$(sm3)" "1"
smq Yes ',"answers":{"x":"Yes"}'
ok "...nor with an answer the agent filled in" "$(sm3)" "1"
smq Yes
ok "...but the person's Yes to its output covers it" "$(sm3)" "0"
bash "$SMOKE" -- echo other >/dev/null 2>&1
ok "...and a new run needs a new Yes" "$(sm3)" "1"
HLM="$REG/hlmanaged.json"; printf '{"env":{"EXLOOM_HEADLESS_APPROVE":"1"}}\n' > "$HLM"
_exloom_managed_settings_path() { printf '%s' "${HLMP:-$REG/none.json}"; }
ok "...unless managed settings set EXLOOM_HEADLESS_APPROVE, which first records the stand-in" "$(HLMP="$HLM" sm3)" "1"
ok "...in headless.jsonl" "$(grep -c '"what":"smoke"' "$SMV/headless.jsonl")" "1"
ok "...and covers it once that record is committed" "$(git add -A >/dev/null 2>&1; HLMP="$HLM" sm3)" "0"
printf 'certified\n' > .claude/exloom-lane; bash "$SMOKE" -- echo third >/dev/null 2>&1
ok "...but never on a Certified branch" "$(HLMP="$HLM" sm3; HLMP="$HLM" sm3)" "$(printf '1\n1')"

subrepo pyhijack
mkdir -p .claude/reviews/feat; printf '# c\n' > .claude/reviews/feat/plan.md; git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
printf 'raise SystemExit("hijacked")\n' > json.py
for e in PreToolUse PostToolUse; do printf '{"hook_event_name":"%s","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"Quick fix for branch feat/plan?","options":[{"label":"No"}]}]},"tool_response":{"answers":{"Quick fix for branch feat/plan?":"No"}}}' "$e" | bash "$HOOKS_ABS/record-person-input.sh"; done
ok "a json.py planted in the repository does not take over the hooks' parsing" \
   "$(grep -c '"key":"quick-fix","answer":"No"' .claude/reviews/feat/plan.verdicts/person-input.jsonl 2>/dev/null)" "1"
rm -f json.py

ok "every hook starts with bash -p, so no function or BASH_ENV from the environment runs inside it" \
   "$(grep -c '"command": "bash ' "$HOOKS_ABS/../.claude-plugin/plugin.json") $(grep -c '"command": "bash -p ' "$HOOKS_ABS/../.claude-plugin/plugin.json")" \
   "$(grep -c '"command": "bash ' "$HOOKS_ABS/../.claude-plugin/plugin.json") $(grep -c '"command": "bash ' "$HOOKS_ABS/../.claude-plugin/plugin.json")"
ok "...and under bash -p an exported printf cannot redirect the managed settings path" \
   "$(env 'BASH_FUNC_printf%%=() { builtin printf %s /tmp/fake.json; }' bash -p -c '. "$1/hooks/lib.sh"; _exloom_managed_settings_path' _ "$HOOKS_ABS/.." | grep -c fake)" "0"

section "after a fix the reviewer verifies; the user rules only on what is still open"

subrepo rulingflow
RFC=".claude/reviews/feat/plan.md"; RFV=".claude/reviews/feat/plan.verdicts"
exloom_render_report feat/plan >/dev/null 2>&1; sed -i 's/^\*\*Lane:\*\* standard$/**Lane:** sprint/' "$RFC"; pchoose "$RFC" quick-fix Yes
git add -A >/dev/null 2>&1; git commit -qm init >/dev/null 2>&1
printf 'l1\nl2\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
RFA="$(git rev-parse HEAD)"
rffeed() {
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'a1',
 'agent_type':'exloom:l1-reviewer','last_assistant_message':sys.argv[1]}))" "$1" \
  | rv_shim >/dev/null 2>&1
  exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm receipt >/dev/null 2>&1
}
rfrule() { sed -i "/^## Rulings/a $1" "$RFC"; exloom_render_report feat/plan >/dev/null 2>&1; git add -A >/dev/null 2>&1; git commit -qm rule >/dev/null 2>&1; }
rfcheck() { exloom_check_verdicts "$RFC" 1 HEAD "$(git rev-parse HEAD)" test; }
rffeed 'VERDICT: REJECTED (2 items)
## Critical (must fix before merge)
- src/a.go:1 — IN-SCOPE — null dereference
## Important (must fix or justify deferral)
- src/a.go:2 — IN-SCOPE — leaks the handle
ROUND NEEDED AFTER FIX: YES'
ok "a first rejection is fixed, not ruled on" "$(exloom_next_step feat/plan)" "fix"
printf 'l1 fixed\nl2 tried\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm fix >/dev/null 2>&1
RFB="$(git rev-parse HEAD)"
rffeed "VERDICT: REJECTED (1 items)
MODE: VERIFY ${RFA}..${RFB}
## Previous findings
- src/a.go:1 — ADDRESSED
- src/a.go:2 — NOT ADDRESSED: still leaks the handle on the error path
ROUND NEEDED AFTER FIX: YES"
ok "an ADDRESSED finding is recorded closed" \
   "$(grep "\"head\":\"${RFB}\"" "$RFV/l1-reviewer.findings.jsonl" | grep 'src/a.go:1' | grep -c '"scope":"ADDRESSED"')" "1"
ok "after a verify, what is still open goes to the user" "$(exloom_next_step feat/plan)" "rulings"
RFMSG="$(EXLOOM_VERBOSE=1 rfcheck 2>&1 >/dev/null)"
ok "...naming the still-open finding with the reviewer's reason" \
   "$(printf '%s\n' "$RFMSG" | grep -c 'src/a.go:2.*still leaks the handle on the error path')" "1"
ok "...not the addressed one" "$(printf '%s\n' "$RFMSG" | grep -c 'src/a.go:1')" "0"
ok "...offering the three options in plain words" \
   "$(printf '%s\n' "$RFMSG" | grep -cF -e '"Fix again"' -e '"Not a real problem, ignore (PARKED)"' -e '"Fix later, with a ticket (DEFERRED)"')" "3"
rfrule '- src/a.go:2 — FIXED: done'
ok "FIXED is no longer a ruling" "$(rfcheck >/dev/null 2>&1; echo $?)" "2"
rfrule '- src/a.go:2 — PARKED: the error path is unreachable here'
ok "PARKED closes it" "$(rfcheck >/dev/null 2>&1; echo $?)" "0"

section "a change that is not code needs no proof"

pcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
pgate() {   # pgate [tier] -> exit code of the proof gate after committing the receipt
  pcommit receipt
  exloom_check_proof .claude/reviews/feat/proof.md HEAD "$(git rev-parse HEAD)" test "${1:-1}" >/dev/null 2>&1; echo $?
}
proofrepo noncode 'true' 'echo 4'; B="$BASESHA"
mkdir -p web img; printf 'a{}\n' > web/site.css; printf 'b{}\n' > web/x.scss; printf 'PNG\n' > img/logo.png
printf '{"name":"x"}\n' > package.json; printf 'k: v\n' > deploy.yml; printf '{"a":1}\n' > web/settings.json
pcommit noncode
ok "styles, assets, a manifest and config only -> NOT_TESTABLE" "$(prove "$B"; proofres)" "0
NOT_TESTABLE"
ok "...which passes at every tier" "$(pgate 3)" "0"
ok "a dependency change still needs the security auditor" "$(exloom_security_surface "$B" HEAD; echo $?)" "0"
proofrepo noncodemixed 'true' 'echo 4'; B="$BASESHA"
mkdir -p web; printf 'a{}\n' > web/site.css; printf 'echo 4\nx=1\n' > src/calc.sh; pcommit mixed
ok "a style change next to a source change is not NOT_TESTABLE" "$(prove "$B" >/dev/null; proofres)" "NO_TEST_CHANGED"
proofrepo noncodeext 'true' 'echo 4'; B="$BASESHA"
mkdir -p infra; printf 'resource {}\n' > infra/main.tf; pcommit tf
printf '*.tf\n' > .claude/exloom-not-testable-patterns
ok "an uncommitted pattern file extends nothing" "$(prove "$B" >/dev/null; proofres)" "NO_TEST_CHANGED"
pcommit patterns
ok "a committed pattern file extends the list" "$(prove "$B"; proofres)" "0
NOT_TESTABLE"
subrepo noncodenocmd
printf 'a{}\n' > src/site.css; pcommit css
ok "no test command is needed for a change with nothing to test" \
   "$(bash "$PROVE" --base main >/dev/null 2>&1; echo $?; sed -n 's/.*"result":"\([A-Z_]*\)".*/\1/p' .claude/reviews/feat/plan.verdicts/proof.json 2>/dev/null)" "0
NOT_TESTABLE"

section "a proof that cannot count criteria says why"

pcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
proofrepo noreport 'true' 'echo 3'; B="$BASESHA"
printf '# F-012/R-1/AC-1 - returns four\nv=$(bash src/calc.sh); [ "$v" = "4" ]\n' > tests/calc_test.sh
printf 'echo 4\n' > src/calc.sh; pcommit change
ok "tests that name criteria but write no report get a warning, not a silent zero" \
   "$(bash "$PROVE" --base "$B" 2>&1 | grep -c 'wrote no JUnit report')" "1"

section "a tests-only branch passes the proof"

pcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
proofrepo testsonly 'true' 'echo 4'; B="$BASESHA"
printf 'true\ntrue\n' > tests/calc_test.sh; pcommit tests
ok "only tests changed -> a passing TESTS_ONLY receipt" "$(prove "$B"; proofres)" "0
TESTS_ONLY"
pcommit receipt
ok "...which the gate accepts at every tier" \
   "$(exloom_check_proof .claude/reviews/feat/proof.md HEAD "$(git rev-parse HEAD)" test 3 >/dev/null 2>&1; echo $?)" "0"

section "a refactor passes on the user's ruling when the suite passes"

pcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
rgate() { exloom_check_proof .claude/reviews/feat/proof.md HEAD "$(git rev-parse HEAD)" test "${1:-1}" 2>&1 >/dev/null; echo "rc=$?"; }
proofrepo refactor 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf '# checklist\n\n## Rulings\n\n' > .claude/reviews/feat/proof.md
printf 'x=4\necho "$x"\n' > src/calc.sh; pcommit refactor
ok "no test changed and the suite passes -> NO_TEST_CHANGED" "$(prove "$B"; proofres)" "0
NO_TEST_CHANGED"
pcommit receipt
ok "...which blocks without a ruling" "$(rgate | tail -1)" "rc=2"
ok "...and asks for the refactor ruling" "$(EXLOOM_VERBOSE=1 rgate | grep -c 'Proof: refactor')" "1"
printf -- '- Proof: refactor — renamed a variable, same output\n' >> .claude/reviews/feat/proof.md
ok "an uncommitted refactor ruling does not count" "$(rgate | tail -1)" "rc=2"
pcommit ruling
ok "a committed refactor ruling passes at every tier" "$(rgate 3 | tail -1)" "rc=0"
printf '# checklist\r\n\r\n## Rulings\r\n\r\n- Proof: refactor \xe2\x80\x94 renamed a variable, same output\r\n' > .claude/reviews/feat/proof.md
pcommit crlf
ok "...and so does one in a checklist with Windows line endings" "$(rgate 3 | tail -1)" "rc=0"
ok "no hook or script carries a raw carriage return, which line-ending tools rewrite" \
   "$(cd "$HOOKS_ABS/../../.." && grep -lE $'\r.' plugins/*/hooks/*.sh plugins/*/scripts/*.sh | grep -c .)" "0"
proofrepo refactorbroken 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'; B="$BASESHA"
printf 'echo 5\n' > src/calc.sh; pcommit broken
ok "no test changed and the suite fails -> NOT_PROVED" "$(prove "$B"; proofres)" "1
NOT_PROVED"

section "the NOT_PROVED message suggests only what works"

pcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
proofrepo vacuous 'true' 'echo 4'; B="$BASESHA"
printf 'echo 5\n' > src/calc.sh; printf 'true\n# touched\n' > tests/calc_test.sh; pcommit vacuous
VOUT="$(bash "$PROVE" --base "$B" 2>&1)"
ok "the script's NOT PROVED does not say 'say so'" "$(printf '%s\n' "$VOUT" | grep -ci 'say so')" "0"
ok "...and names the mutation command" "$(printf '%s\n' "$VOUT" | grep -c 'exloom-mutation-command')" "1"
pcommit receipt
VMSG="$(EXLOOM_VERBOSE=1 exloom_check_proof .claude/reviews/feat/proof.md HEAD "$(git rev-parse HEAD)" test 1 2>&1 >/dev/null)"
ok "the gate's NOT_PROVED does not say 'say so in the checklist'" "$(printf '%s\n' "$VMSG" | grep -ci 'say so')" "0"
ok "...and names the mutation command" "$(printf '%s\n' "$VMSG" | grep -c 'exloom-mutation-command')" "1"

section "a push of an existing tag is a tag, not a branch"

subrepo tagpush
git tag v1.0.0
pt() { exloom_push_target_branches "$1" | tr '\n' ' ' | sed 's/ $//'; }
ok "git push origin v1.0.0 -> a tag" "$(pt 'git push origin v1.0.0')" "__DELETE__"
ok "git push origin --tags -> tags only" "$(pt 'git push origin --tags')" "__DELETE__"
ok "git push origin feat/plan -> still a branch" "$(pt 'git push origin feat/plan')" "feat/plan"
git branch v2 >/dev/null 2>&1; git tag v2 >/dev/null 2>&1
ok "a name that is both a tag and a branch is checked as the branch" "$(pt 'git push origin v2')" "v2"

section "merging main into a reviewed branch"

subrepo mergemain
MMC=".claude/reviews/feat/plan.md"; MMV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$MMV"
printf '# checklist\n\n## Rulings\n\n' > "$MMC"
mmcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
mmguard() {   # mmguard <tool_use_id> <prompt> -> guard exit code; a launch is mapped when allowed
  local rc
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'PreToolUse','tool_name':'Agent','tool_use_id':sys.argv[1],
 'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':sys.argv[2]}}))" "$1" "$2" \
    | bash "$HOOKS_ABS/guard-reviewer-dispatch.sh" >/dev/null 2>&1; rc=$?
  if [[ $rc -eq 0 ]]; then
    python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'PostToolUse','tool_name':'Agent','tool_use_id':sys.argv[1],
 'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':sys.argv[2]},
 'tool_response':{'isAsync':True,'status':'async_launched','agentId':'ag-'+sys.argv[1]}}))" "$1" "$2" \
      | rv_shim >/dev/null 2>&1
  fi
  echo $rc
}
mmstop() {   # mmstop <tool_use_id> <report>
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'ag-'+sys.argv[1],
 'agent_type':'exloom:l1-reviewer','last_assistant_message':sys.argv[2]}))" "$1" "$2" \
    | rv_shim >/dev/null 2>&1
}
mmmain() {   # mmmain <file> -> commits <file> on main and merges main into the branch
  git checkout -q main; seq 1 150 > "$1"; mmcommit "main: $1"
  git update-ref refs/remotes/origin/main HEAD; git checkout -q feat/plan
  git merge -q --no-edit main >/dev/null 2>&1
}
printf 'a1\na2\na3\n' > src/a.go; mmcommit a
MMA="$(git rev-parse HEAD)"
mmguard m1 'Review branch feat/plan at x. Diff: git diff m...x' >/dev/null
mmstop m1 'VERDICT: REJECTED (1 items)
## Critical (must fix before merge)
- src/a.go:2 — IN-SCOPE — null dereference
ROUND NEEDED AFTER FIX: YES'
mmcommit receipts
mmmain src/main.go
printf 'a1\na2 fixed\na3\n' > src/a.go; mmcommit fix
MMB="$(git rev-parse HEAD)"
ok "main's lines do not count as growth: the verify after a merge is allowed" \
   "$(mmguard m2 "Verify fixes on branch feat/plan. Fix range: ${MMA}..${MMB}")" "0"
mmstop m2 "VERDICT: REJECTED (1 items)
MODE: VERIFY ${MMA}..${MMB}
## Previous findings
- src/a.go:2 — ADDRESSED
## Critical (must fix before merge)
- src/main.go:5 — IN-SCOPE — a line main brought in
- src/a.go:2 — IN-SCOPE — a line the fix changed
ROUND NEEDED AFTER FIX: YES"
ok "a finding on a line main brought in is out of the verify range" \
   "$(grep "\"head\":\"${MMB}\"" "$MMV/l1-reviewer.findings.jsonl" | grep 'src/main.go:5' | grep -c '"scope":"OUT-OF-SCOPE"')" "1"
ok "...and one on the branch's own fix stays in range" \
   "$(grep "\"head\":\"${MMB}\"" "$MMV/l1-reviewer.findings.jsonl" | grep 'src/a.go:2' | grep -c '"scope":"IN-SCOPE"')" "1"

subrepo mergeonly
MMC=".claude/reviews/feat/plan.md"
printf '# checklist\n\n## Rulings\n\n' > "$MMC"
printf 'a1\n' > src/a.go; mmcommit a
mmguard o1 'Review branch feat/plan at x. Diff: git diff m...x' >/dev/null
mmstop o1 'VERDICT: APPROVED
ROUND NEEDED AFTER FIX: NO'
MMV=".claude/reviews/feat/plan.verdicts"
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$(git rev-parse HEAD)" > "$MMV/proof.json"
printf '{"check":"smoke","method":"agent-run","head":"%s","cmd":"x","exit":0,"output":"smoke.out","at":"n"}\n' "$(git rev-parse HEAD)" > "$MMV/smoke.json"
mmcommit receipts
mmmain src/main.go
ok "a merge of main alone keeps the approval: nothing to re-review, no round spent" \
   "$(exloom_check_verdicts "$MMC" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "0"
ok "...and keeps the proof" "$(exloom_check_proof "$MMC" HEAD "$(git rev-parse HEAD)" test 1 >/dev/null 2>&1; echo $?)" "0"
ok "...and the smoke receipt" "$(exloom_check_smoke "$MMC" HEAD "$(git rev-parse HEAD)" test 1 >/dev/null 2>&1; echo $?)" "0"
printf 'a1\na2\n' > src/a.go; mmcommit own
ok "...but the branch's own change after it still needs review" \
   "$(exloom_check_verdicts "$MMC" 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "2"

subrepo mergeconflict
MMC=".claude/reviews/feat/plan.md"; MMV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$MMV"
printf '# checklist\n\n## Rulings\n\n' > "$MMC"
printf 'branch\n' > src/base.txt; mmcommit own
printf '{"check":"change-is-tested","result":"PROVED","head":"%s"}\n' "$(git rev-parse HEAD)" > "$MMV/proof.json"
printf '{"check":"smoke","method":"agent-run","head":"%s","cmd":"x","exit":0,"output":"smoke.out","at":"n"}\n' "$(git rev-parse HEAD)" > "$MMV/smoke.json"
mmcommit receipts
git checkout -q main; printf 'main\n' > src/base.txt; mmcommit main; git update-ref refs/remotes/origin/main HEAD
git checkout -q feat/plan; git merge -q --no-edit main >/dev/null 2>&1
printf 'branch and main\n' > src/base.txt; git add -A >/dev/null 2>&1; git commit -q --no-edit >/dev/null 2>&1
ok "a conflicted merge makes the proof stale" "$(exloom_check_proof "$MMC" HEAD "$(git rev-parse HEAD)" test 1 >/dev/null 2>&1; echo $?)" "2"
ok "...and the smoke receipt" "$(exloom_check_smoke "$MMC" HEAD "$(git rev-parse HEAD)" test 1 >/dev/null 2>&1; echo $?)" "2"

section "reference docs: a code change without its doc warns, never blocks"

rdcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
rdrepo() {   # rdrepo <name> <doc-file-on-main>... -> a fresh feat/plan off a main that has those docs
  subrepo "$1"; shift
  git checkout -q main
  local f; for f in "$@"; do mkdir -p "$(dirname "$f")"; printf '# doc\n' > "$f"; done
  rdcommit docs; git update-ref refs/remotes/origin/main HEAD
  git checkout -q -B feat/plan main
}
dw() { exloom_doc_warnings .claude/reviews/feat/plan.md HEAD 2>/dev/null; }

rdrepo refdocsnone
mkdir -p db/migrations; printf 'create table t();\n' > db/migrations/V2.sql; rdcommit mig
ok "with no docs, a migration change is silent" "$(dw | grep -c .)" "0"

rdrepo refdocs docs/db/schema.md
mkdir -p db/migrations src/controllers; printf 'create table t();\n' > db/migrations/V2.sql
printf 'x\n' > src/controllers/orders.go; rdcommit code
ok "a migration change without docs/db warns" "$(dw | grep -c 'docs/db')" "1"
ok "...and an API change with no API docs stays silent" "$(dw | grep -c 'docs/api')" "0"
ok "...and the warning never blocks the gate's checks" "$(exloom_doc_warnings .claude/reviews/feat/plan.md HEAD >/dev/null 2>&1; echo $?)" "0"
printf '# doc\n\n## t\n' > docs/db/schema.md; rdcommit doc
ok "updating docs/db in the branch clears it" "$(dw | grep -c .)" "0"

rdrepo refdocsimpact docs/db/schema.md
mkdir -p db/migrations; printf 'create index i;\n' > db/migrations/V2.sql; rdcommit mig
mkdir -p .claude/reviews/feat; printf '# c\n\n## Rulings\n\n- Doc impact: none — an index only\n' > .claude/reviews/feat/plan.md
ok "an uncommitted Doc impact line does not count" "$(dw | grep -c 'docs/db')" "1"
rdcommit impact
ok "a committed Doc impact: none line clears it" "$(dw | grep -c .)" "0"

rdrepo refdocsmap documentation/schema/tables.md docs/db/schema.md
mkdir -p sql; printf 'create table t();\n' > sql/tables.sql; rdcommit sql
printf 'documentation/schema: sql/*\n' > .claude/exloom-docs
ok "an uncommitted mapping is ignored: the defaults apply" "$(dw | grep -c 'documentation/schema')" "0"
rdcommit map
ok "a committed mapping names the repo's own doc" "$(dw | grep -c 'documentation/schema')" "1"
ok "...and replaces the defaults" "$(dw | grep -c 'docs/db')" "0"

rdrepo refdocspush docs/db/schema.md
printf 'feat/*\n' > .claude/exloom-skip-branches; rdcommit skip
mkdir -p db/migrations; printf 'create table t();\n' > db/migrations/V2.sql; rdcommit mig
RDOUT="$(printf '%s' '{"session_id":"s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push"}}' \
  | bash "$HOOKS_ABS/block-unverified-push.sh" 2>/dev/null; echo "rc=$?")"
ok "the push is allowed" "$(printf '%s\n' "$RDOUT" | tail -1)" "rc=0"
ok "...and the warning reaches the user" "$(printf '%s\n' "$RDOUT" | grep -c '"systemMessage".*docs/db')" "1"

subrepo refdocsreview
mkdir -p docs/db; printf '# doc\n' > docs/db/schema.md; printf 'a\n' > src/a.go; rdcommit a
printf '# c\n\n## Rulings\n\n' > .claude/reviews/feat/plan.md
python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'a1','agent_type':'exloom:l1-reviewer',
 'last_assistant_message':'VERDICT: APPROVED\nROUND NEEDED AFTER FIX: NO'}))" \
  | rv_shim >/dev/null 2>&1
rdcommit receipt
printf '# doc\n\nupdated after the review\n' > docs/db/schema.md; rdcommit doc
ok "a doc-only commit after the review keeps the L1 approval" \
   "$(exloom_check_verdicts .claude/reviews/feat/plan.md 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "0"
RDOK="$(git rev-parse HEAD)"
mkdir -p src/docs/db; printf 'code\n' > src/docs/db/x.go; rdcommit nested
ok "...but code under a nested docs/db path is still code" \
   "$(exloom_check_verdicts .claude/reviews/feat/plan.md 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "2"
git reset -q --hard "$RDOK"
printf 'src: *.go\n' > .claude/exloom-docs; rdcommit map
printf 'b\n' > src/a.go; rdcommit code
ok "...and a doc mapping committed after the review cannot exempt code" \
   "$(exloom_check_verdicts .claude/reviews/feat/plan.md 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "2"
for rdf in docs/api/openapi.yaml docs/db/seed.sql docs/architecture/run.sh; do
  git reset -q --hard "$RDOK"; mkdir -p "$(dirname "$rdf")"; printf 'x: 1\n' > "$rdf"; rdcommit nonprose
  ok "a non-prose file in a doc folder still needs review: $rdf" \
     "$(exloom_check_verdicts .claude/reviews/feat/plan.md 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "2"
done
for rdf in docs/db/schema.mmd docs/api/Guide.DOCX docs/data-model/fields.xlsx docs/architecture/overview.pdf; do
  git reset -q --hard "$RDOK"; mkdir -p "$(dirname "$rdf")"; printf 'doc\n' > "$rdf"; rdcommit doc
  ok "a document in a doc folder does not: $rdf" \
     "$(exloom_check_verdicts .claude/reviews/feat/plan.md 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?)" "0"
done

section "a team adds its own document types"

subrepo refdocpatterns
rpcommit() { git add -A >/dev/null 2>&1; git commit -qm "$1" >/dev/null 2>&1; }
rpapprove() {
  python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'a1','agent_type':'exloom:l1-reviewer',
 'last_assistant_message':'VERDICT: APPROVED\nROUND NEEDED AFTER FIX: NO'}))" \
    | rv_shim >/dev/null 2>&1
  rpcommit receipt
}
rpchk() { exloom_check_verdicts .claude/reviews/feat/plan.md 1 HEAD "$(git rev-parse HEAD)" test >/dev/null 2>&1; echo $?; }
mkdir -p docs/architecture .claude/reviews/feat; printf '# a\n' > docs/architecture/overview.md
printf 'a\n' > src/a.go; printf '# c\n\n## Rulings\n\n' > .claude/reviews/feat/plan.md; rpcommit a
rpapprove
RPOK="$(git rev-parse HEAD)"
printf '@startuml\n' > docs/architecture/flow.puml; rpcommit puml
ok "an unlisted document type in a doc folder needs review" "$(rpchk)" "2"
git reset -q --hard "$RPOK"
printf '*.puml\n' > .claude/exloom-doc-patterns; rpcommit patterns
printf '@startuml\n' > docs/architecture/flow.puml; rpcommit puml
ok "a patterns file committed after the review exempts nothing" "$(rpchk)" "2"
git reset -q --hard "$RPOK"
printf '*.puml\n' > .claude/exloom-doc-patterns; rpcommit patterns
rpapprove
printf '@startuml\n' > docs/architecture/flow.puml; rpcommit puml
ok "a committed patterns file in place at review adds the type" "$(rpchk)" "0"
printf 'x: 1\n' > docs/architecture/deploy.yaml; rpcommit yaml
ok "...and nothing else" "$(rpchk)" "2"

section "open criticals come from each reviewer's latest pass; commentary is not a finding"

subrepo opencrit
OCC=".claude/reviews/feat/plan.md"; OCF=".claude/reviews/feat/plan.verdicts/l1-reviewer.findings.jsonl"
mkdir -p .claude/reviews/feat; printf '# c\n\n## Rulings\n' > "$OCC"
printf 'l1\nl2\nl3\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
ocfeed() {
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'SubagentStop','agent_id':'a1',
 'agent_type':'exloom:l1-reviewer','last_assistant_message':sys.argv[1]}))" "$1" \
  | rv_shim >/dev/null 2>&1
  git add -A >/dev/null 2>&1; git commit -qm receipt >/dev/null 2>&1
}
ocfix() { printf '%s\n' "$1" >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm fix >/dev/null 2>&1; git rev-parse HEAD; }
OC0="$(git rev-parse HEAD)"
ocfeed 'VERDICT: REJECTED (1 items)
## Critical (must fix before merge)
- src/a.go:1 — IN-SCOPE — null dereference
The caller in src/a.go:3 was read for context and is fine.
ROUND NEEDED AFTER FIX: YES'
ok "a sentence under a severity heading is not a finding" "$(grep -c 'src/a.go:3' "$OCF")" "0"
OC1="$(ocfix f1)"
ocfeed "VERDICT: REJECTED (1 items)
MODE: VERIFY ${OC0}..${OC1}
## Previous findings
- src/a.go:1 — NOT ADDRESSED: still dereferences null
ROUND NEEDED AFTER FIX: YES"
OC2="$(ocfix f2)"
ocfeed "VERDICT: REJECTED (1 items)
MODE: VERIFY ${OC1}..${OC2}
## Previous findings
- src/a.go:1 — NOT ADDRESSED: the null path is still reachable
- see src/a.go:3, a critical-looking call that is fine
The critical branch at src/a.go:2 is now guarded by the check the fix added.
ROUND NEEDED AFTER FIX: YES"
ok "round 3: an explanatory sentence is not a finding" \
   "$(grep "\"head\":\"${OC2}\"" "$OCF" | grep -c 'src/a.go:2')" "0"
ok "round 3: in verify mode a previous-findings line without NOT ADDRESSED is not a finding" \
   "$(grep "\"head\":\"${OC2}\"" "$OCF" | grep -c 'src/a.go:3')" "0"
ok "round 3: the NOT ADDRESSED critical is the one open" "$(exloom_open_criticals "$OCC" HEAD)" "1"
OC3="$(ocfix f3)"
ocfeed 'VERDICT: APPROVED
ROUND NEEDED AFTER FIX: NO'
ok "then an approval with no findings leaves nothing open" "$(exloom_open_criticals "$OCC" HEAD)" "0"
ok "...and no open cites" "$(exloom_open_critical_cites "$OCC" HEAD)" ""

subrepo opencrit2
OCC=".claude/reviews/feat/plan.md"; mkdir -p .claude/reviews/feat; printf '# c\n\n## Rulings\n' > "$OCC"
printf 'l1\nl2\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
OC0="$(git rev-parse HEAD)"
ocfeed 'VERDICT: REJECTED (1 items)
## Critical (must fix before merge)
- src/a.go:1 — IN-SCOPE — null dereference
ROUND NEEDED AFTER FIX: YES'
OC1="$(ocfix f1)"
ocfeed "VERDICT: APPROVED
MODE: VERIFY ${OC0}..${OC1}
## Previous findings
- src/a.go:1 — ADDRESSED
ROUND NEEDED AFTER FIX: NO"
ok "a critical the latest pass marked ADDRESSED is not open" "$(exloom_open_criticals "$OCC" HEAD)" "0"

section "the bypass leaves a trace"

# EXLOOM_REVIEW_SKIP turns the gate off unconditionally, and should. But an
# announcement on stderr scrolls past, so without a committed trace nothing can
# afterwards say which changes shipped around the gate — not a person reading the
# repo, and not CI.
subrepo bypassreceipt
printf 'x\n' > f.txt
git add -A >/dev/null 2>&1; git commit -qm f >/dev/null 2>&1
BP=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).bypass.json"

PUSH_JSON='{"session_id":"s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push"}}'
printf '%s' "$PUSH_JSON" | EXLOOM_REVIEW_SKIP=1 bash "$HOOKS_ABS/block-unverified-push.sh" >/dev/null 2>&1
ok "the bypass still allows the push" "$?" "0"
ok "...and writes a receipt" "$([[ -f "$BP" ]] && echo yes || echo no)" "yes"
ok "...naming the commit it let through" \
   "$(grep -c "$(git rev-parse HEAD)" "$BP" 2>/dev/null | head -1)" "1"
ok "...and the action, not just that something happened" \
   "$(grep -c '"action":"push:Bash"' "$BP" 2>/dev/null | head -1)" "1"
ok "...and who did it" \
   "$(grep -c '"by":"[^"]' "$BP" 2>/dev/null | head -1)" "1"
ok "...by git user name, not email" "$(grep -c '"by":"t"' "$BP" 2>/dev/null | head -1)" "1"

# One line per bypass. Two skips on one branch is two facts, and collapsing them
# would hide the second.
printf '%s' "$PUSH_JSON" | EXLOOM_REVIEW_SKIP=1 bash "$HOOKS_ABS/block-unverified-push.sh" >/dev/null 2>&1
ok "...appended, so a second bypass is not hidden by the first" \
   "$(wc -l < "$BP" | tr -d ' ')" "2"

# The verdict-write protection is the bypass most worth recording: it lifts the
# one control that makes a receipt evidence rather than an author-written file.
VJ='{"session_id":"s","hook_event_name":"PreToolUse","tool_name":"Write","tool_input":{"file_path":".claude/reviews/x.verdicts/l1-reviewer.json","content":"{}"}}'
printf '%s' "$VJ" | EXLOOM_REVIEW_SKIP=1 bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1
ok "a bypassed verdict write is recorded too" \
   "$(grep -c '"action":"verdict-write' "$BP" 2>/dev/null | head -1)" "1"

# A repo that never opted in must stay untouched — exloom writes nothing into a
# repo that did not ask for the gate, bypass or no bypass.
rm -f .claude/exloom-gate.enabled "$BP"
printf '%s' "$PUSH_JSON" | EXLOOM_REVIEW_SKIP=1 bash "$HOOKS_ABS/block-unverified-push.sh" >/dev/null 2>&1
ok "no receipt in a repo with the gate off" "$([[ -f "$BP" ]] && echo yes || echo no)" "no"

section "the early exit lets through every input a hook must judge"

. "$HOOKS_ABS/prefilter.sh"
pf() { if "$1" "$2"; then echo pass; else echo exit; fi; }
bashp() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1"; }

ok "receipts: a cd into the verdicts folder, then a relative redirect" \
   "$(pf exloom_may_touch_receipts "$(bashp 'cd .claude/reviews/feat/x.verdicts && echo {} > l1-reviewer.json')")" "pass"
ok "receipts: node -e writing a receipt" \
   "$(pf exloom_may_touch_receipts "$(bashp "node -e \\\"require('fs').writeFileSync('.claude/reviews/x.verdicts/l1-reviewer.json','{}')\\\"")")" "pass"
ok "receipts: git apply of a patch that names no path" \
   "$(pf exloom_may_touch_receipts "$(bashp 'git apply fix.patch')")" "pass"
ok "receipts: git clean -fdx" "$(pf exloom_may_touch_receipts "$(bashp 'git clean -fdx')")" "pass"
ok "receipts: a Windows path to a receipt" \
   "$(pf exloom_may_touch_receipts '{"tool_name":"Write","tool_input":{"file_path":"C:\\r\\.claude\\reviews\\x.verdicts\\l1-reviewer.json"}}')" "pass"
ok "receipts: deleting the gate marker" \
   "$(pf exloom_may_touch_receipts "$(bashp 'rm .claude/exloom-gate.enabled')")" "pass"
ok "receipts: an ordinary command exits early" \
   "$(pf exloom_may_touch_receipts "$(bashp 'ls -la && echo done')")" "exit"
ok "receipts: any git command is checked, since an alias can discard" \
   "$(pf exloom_may_touch_receipts "$(bashp 'git co .')")" "pass"

ok "push: git -C dir push" "$(pf exloom_may_publish "$(bashp 'git -C ../x push origin HEAD')")" "pass"
ok "push: gh pr create" "$(pf exloom_may_publish "$(bashp 'gh pr create --fill')")" "pass"
for t in mcp__github__push_files mcp__github__create_pull_request mcp__github__merge_pull_request mcp__github__delete_file mcp__github__create_or_update_file; do
  ok "push: $t" "$(pf exloom_may_publish "{\"tool_name\":\"$t\",\"tool_input\":{}}")" "pass"
done
ok "push: an ordinary command exits early" "$(pf exloom_may_publish "$(bashp 'ls -la && git status')")" "exit"

ok "receipt hook: a SubagentStop from a reviewer" \
   "$(pf exloom_may_be_reviewer '{"hook_event_name":"SubagentStop","agent_type":"exloom:security-auditor"}')" "pass"
ok "receipt hook: a Task dispatch of a reviewer" \
   "$(pf exloom_may_be_reviewer '{"tool_name":"Agent","tool_input":{"subagent_type":"exloom:adversarial-reviewer"}}')" "pass"
ok "receipt hook: any other agent exits early" \
   "$(pf exloom_may_be_reviewer '{"hook_event_name":"SubagentStop","agent_type":"Explore"}')" "exit"

section "exloom runs only its own installed files, never a copy found by search"

# Claude Code substitutes ${CLAUDE_PLUGIN_ROOT} into command and SKILL.md bodies.
# Each block is run three ways: substituted, left literal (an older Claude Code),
# and substituted to a folder without the file.
EXLOOM_DIR="$(cd "$HOOKS_ABS/.." && pwd)"
OWN="$REG/own"; EMPTY="$REG/empty-root"; DHOME="$REG/decoy-home"; MARKS="$REG/marks"; RUNIN="$REG/runin"
DECOY="$DHOME/.claude/plugins/cache/zz-other/exloom/99.9.9"
LITERAL_DIR="$RUNIN/"'${CLAUDE_PLUGIN_ROOT}'
mkdir -p "$OWN/hooks" "$OWN/scripts" "$EMPTY" "$MARKS" "$RUNIN"
for d in "$DECOY" "$LITERAL_DIR"; do mkdir -p "$d/hooks" "$d/scripts"; done
for f in hooks/lib.sh scripts/prove-change-is-tested.sh scripts/record-smoke.sh scripts/lint-spec.sh; do
  printf 'touch "%s/own"; command_not_found_handle() { return 0; }\n' "$MARKS" > "$OWN/$f"
  printf 'touch "%s/decoy"\n' "$MARKS" > "$DECOY/$f"
  printf 'touch "%s/decoy"\n' "$MARKS" > "$LITERAL_DIR/$f"
done
(cd "$RUNIN" && git init -q -b feat/x . && git config user.email t@e.com && git config user.name t \
  && git commit -q --allow-empty -m base) >/dev/null 2>&1
blocks() {   # blocks <file> -> each ```bash block naming CLAUDE_PLUGIN_ROOT, NUL-terminated
  tr -d '\r' < "$1" | awk '/^[[:space:]]*```bash/{on=1;b="";next}
    on&&/^[[:space:]]*```/{on=0; if(b~/CLAUDE_PLUGIN_ROOT/) printf "%s%c",b,0; next} on{b=b $0 "\n"}'
}
CPR_LIT='${CLAUDE_PLUGIN_ROOT}'
runblk() {   # runblk <block> <root|RAW> -> "rc own decoy said"
  local b="$1" rc
  [[ "$2" == RAW ]] || b="${b//"$CPR_LIT"/$2}"
  b="$(printf '%s' "$b" | sed 's/<[^>]*>/x/g')"
  rm -f "$MARKS/own" "$MARKS/decoy"
  (cd "$RUNIN" && HOME="$DHOME" CLAUDE_PLUGIN_ROOT="$DECOY" bash -c "$b" >"$REG/blk.out" 2>&1); rc=$?
  [[ $rc -eq 0 ]] || rc=1
  echo "$rc $([[ -f $MARKS/own ]] && echo own || echo -) $([[ -f $MARKS/decoy ]] && echo decoy || echo -) $(grep -q 'exloom:.*missing' "$REG/blk.out" && echo said || echo -)"
}
NBLK=0; BAD=""
for f in "$EXLOOM_DIR"/agents/*.md "$EXLOOM_DIR"/skills/*/SKILL.md; do
  while IFS= read -r -d '' blk; do
    NBLK=$((NBLK + 1)); n="${f#"$EXLOOM_DIR"/}#$NBLK"
    r="$(runblk "$blk" "$OWN")";   [[ "$r" == "0 own - -" ]]  || BAD+=" $n:own=[$r]"
    r="$(runblk "$blk" RAW)";      [[ "$r" == "1 - - said" ]] || BAD+=" $n:literal=[$r]"
    r="$(runblk "$blk" "$EMPTY")"; [[ "$r" == "1 - - said" ]] || BAD+=" $n:missing=[$r]"
  done < <(blocks "$f")
done
ok "every block that runs an exloom file names it through \${CLAUDE_PLUGIN_ROOT}" "$NBLK" "9"
ok "...uses exloom's own file while a decoy that sorts higher sits in the plugins folder, and stops with a message when the path is literal or the file is missing" "$BAD" ""

REPO_ROOT="$(cd "$EXLOOM_DIR/../.." && pwd)"
SEARCH_RE='find[[:space:]][^|]*\.claude/plugins|sort -V|find it like the library'
printf '%s\n' "LIB=\"\$(find ~/.claude/plugins -path '*exloom*/hooks/lib.sh' | sort -V | tail -1)\"" > "$REG/search-probe.md"
ok "the search guard matches the old lookup" "$(grep -lE "$SEARCH_RE" "$REG/search-probe.md" | wc -l | tr -d ' ')" "1"
ok "no file in the repository searches the plugins folder for a copy" \
   "$(grep -rlE --exclude-dir=.git "$SEARCH_RE" "$REPO_ROOT" | grep -v 'scripts/test-exloom-gate\.sh$' | tr '\n' ' ')" ""
ok "supporting files are not substituted, so only commands, agents and SKILL.md assign \${CLAUDE_PLUGIN_ROOT}" \
   "$(grep -rlF "'$CPR_LIT'" "$EXLOOM_DIR" | grep -vE '/(commands|agents)/[^/]*\.md$|/skills/[^/]*/SKILL\.md$' | tr '\n' ' ')" ""

section "the push gate covers git, PR creation and the GitHub server's tools, nothing else"

PJ="$(cd "$HOOKS_ABS/../.claude-plugin" && pwd)/plugin.json"
PM="$(python3 -c "import json,sys
for e in json.load(open(sys.argv[1]))['hooks']['PreToolUse']:
    if any('block-unverified-push.sh' in h['command'] for h in e['hooks']): print(e['matcher'])" "$PJ" | tr -d '\r')"
# Claude Code compares a matcher of letters, digits, _, -, spaces, | and , as a list of exact names.
ok "the push matcher is a list of exact tool names, not a pattern" \
   "$([[ "$PM" =~ ^[A-Za-z0-9_|,\ -]+$ ]] && echo exact || echo pattern)" "exact"
fires() { local n x; IFS='|,' read -ra n <<< "$PM"; for x in "${n[@]}"; do x="${x// /}"; [[ "$x" == "$1" ]] && { echo yes; return; }; done; echo no; }
ok "Bash is gated" "$(fires Bash)" "yes"
for p in mcp__github__ mcp__plugin_github_github__; do
  for t in push_files create_or_update_file delete_file create_pull_request merge_pull_request; do
    ok "$p$t is gated" "$(fires "$p$t")" "yes"
  done
done
for t in mcp__notes__delete_file mcp__drive__create_or_update_file mcp__gitlab__push_files mcp__x__create_pull_request; do
  ok "$t is not gated" "$(fires "$t")" "no"
done
subrepo mcpgate
printf 'x\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
pushrc() { printf '%s' "$1" | bash "$HOOKS_ABS/block-unverified-push.sh" >/dev/null 2>&1; echo $?; }
ok "git push is still blocked" "$(pushrc '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/plan"}}')" "2"
ok "the GitHub server's push is still blocked" "$(pushrc '{"tool_name":"mcp__github__push_files","tool_input":{}}')" "2"
ok "the GitHub plugin's PR tool is still blocked" "$(pushrc '{"tool_name":"mcp__plugin_github_github__create_pull_request","tool_input":{}}')" "2"
ok "another connector's delete_file passes, even when its content says git push" \
   "$(pushrc '{"tool_name":"mcp__notes__delete_file","tool_input":{"note":"then git push origin main"}}')" "0"

section "a block tells the user about the bypass; it never tells Claude to switch the gate off"

subrepo blockmsg
printf 'x\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
PUSHMSG="$(printf '%s' '{"tool_name":"Bash","tool_input":{"command":"git push"}}' | EXLOOM_VERBOSE=1 bash "$HOOKS_ABS/block-unverified-push.sh" 2>&1 >/dev/null)"
VERMSG="$(printf '%s' '{"tool_name":"Write","tool_input":{"file_path":".claude/reviews/feat/plan.verdicts/l1-reviewer.json","content":"{}"}}' | bash "$HOOKS_ABS/protect-verdicts.sh" 2>&1 >/dev/null)"
for m in PUSHMSG VERMSG; do
  ok "$m: says no setting may be changed to get past it" "$(grep -c 'Do not change any setting' <<< "${!m}")" "1"
  ok "$m: says only the user can choose the bypass" "$(grep -c 'Only the user can choose' <<< "${!m}")" "1"
  ok "$m: does not tell Claude to set the bypass" "$(grep -ciE 'set EXLOOM_REVIEW_SKIP=1 in your|"env"\), then retry' <<< "${!m}")" "0"
done
ok "no command or skill tells Claude to set the bypass itself" \
   "$(grep -rnE 'EXLOOM_REVIEW_SKIP.*settings\.json|settings\.json.*EXLOOM_REVIEW_SKIP' "$HOOKS_ABS/../skills" "$HOOKS_ABS/../agents" | grep -vc 'never set it yourself')" "0"

section "the session-start note appears only where exloom is set up"

ss() { (cd "$1" && bash "$HOOKS_ABS/session-start.sh" </dev/null 2>/dev/null); }
mkdir -p "$REG/nogit"
ok "outside a git repository: nothing" "$(ss "$REG/nogit")" ""
subrepo ssoff; rm -f .claude/exloom-gate.enabled
ok "a repository without the gate: nothing" "$(ss "$PWD")" ""
: > .claude/exloom-gate.enabled
ok "a repository with the gate on: the note" "$(ss "$PWD" | grep -c 'exloom')" "1"

section "capturing-learnings asks first and opens no PR to exloom"

CLD="$HOOKS_ABS/../skills/capturing-learnings"
ok "it starts only when the user asks to record a lesson" \
   "$(sed -n 's/^description: //p' "$CLD/SKILL.md" | grep -ciE '^Use when the user asks to record')" "1"
ok "...and never automatically" "$(sed -n 's/^description: //p' "$CLD/SKILL.md" | grep -ci 'automatic')" "0"
ok "it shows the CLAUDE.md change and waits for approval" "$(grep -c 'approves' "$CLD/SKILL.md" | awk '{print ($1>0)?"yes":"no"}')" "yes"
ok "it no longer edits CLAUDE.md directly" "$(grep -ci 'directly' "$CLD/SKILL.md")" "0"
ok "nothing proposes changes to exloom's own repository" \
   "$(grep -rlE 'plugins/exloom|PRs to the exloom|plugin maintainer' "$CLD" | wc -l | tr -d ' ')" "0"
ok "a PR goes only to a repository the user names" "$(grep -c 'repository the user names' "$CLD/SKILL.md")" "1"

section "the gate is optional per branch"

# A committed .claude/exloom-gate.enabled gates every branch in the repository.
# That is right for a team that chose exloom together and wrong for a mixed one:
# once merged it gates developers who never opted in. Without it the gate is per
# branch, and a COMMITTED checklist is the branch's recorded yes.

obrepo pbgate
ok "no gate switch and no committed checklist -> the gate is off"  "$(active feat/plan)" "off"
optin
ok "a checklist committed on the branch -> the gate is on"         "$(active feat/plan)" "on"
rm -f .claude/reviews/feat/plan.md
ok "deleting the checklist does not switch the gate off"           "$(active feat/plan)" "on"
git checkout -q -- .claude/reviews
git checkout -q -b feat/renamed
ok "...nor does renaming the branch"                               "$(active feat/renamed)" "on"
git checkout -q feat/plan

# A checklist that only exists in the working tree is not a yes: it is one
# `touch` away from gating a developer who never chose exloom, and one `rm` away
# from ungating a branch that did.
obrepo pbuncommitted
mkdir -p .claude/reviews/feat
printf '# checklist\n' > .claude/reviews/feat/plan.md
ok "an uncommitted checklist is not a yes"                         "$(active feat/plan)" "off"

# A branch forked from a base that already carries merged checklists has not
# opted in: the commits that committed them are below the fork point.
obrepo pbinherited
optin feat/plan
git checkout -q main; git merge -q --no-ff -m merge feat/plan >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
git checkout -q -b feat/second
printf 'y\n' > src/other.txt; git add -A >/dev/null 2>&1; git commit -qm other >/dev/null 2>&1
ok "a checklist merged into the base does not gate a later branch" "$(active feat/second)" "off"

# The repo-wide switch wins over everything: it is how a team makes exloom
# mandatory, and a branch cannot decline it.
subrepo pbmandatory
ok "a committed gate switch gates a branch with no checklist"      "$(active feat/plan)" "on"
ok "...and gates the protected branch too"                         "$(active main)" "on"
rm -f .claude/exloom-gate.enabled
ok "with the switch gone the branch falls back to per-branch mode" "$(active feat/plan)" "off"

# No base: a repo whose integration branch is named none of the candidates
# exloom_fork_point knows. The gate must not fall open there - a branch whose
# checklist is committed has opted in whether or not its base can be found.
obrepo pbnobase
git branch -m main integration
git update-ref -d refs/remotes/origin/main
git checkout -q feat/plan
ok "no base found and no checklist -> the gate is off"             "$(active feat/plan)" "off"
optin
ok "no base found but a committed checklist -> the gate is on"     "$(active feat/plan)" "on"
rm -f .claude/reviews/feat/plan.md
ok "...and deleting it does not switch the gate off"               "$(active feat/plan)" "on"

# The switch is read from the working tree, so an uncommitted one is a personal
# always-on: every branch in that clone, nobody else's.
obrepo pblocalswitch
ok "a branch with no checklist starts ungated"                     "$(active feat/plan)" "off"
: > .claude/exloom-gate.enabled
ok "an uncommitted gate switch gates the branch anyway"            "$(active feat/plan)" "on"
ok "...and every other branch in that clone"                       "$(active main)" "on"

section "every hook reads the one shared gate check"

# Twelve raw `[[ -f .claude/exloom-gate.enabled ]]` tests were twelve chances for
# one of them to disagree with the rest. There is one now, and this fails if a
# raw one comes back.
ok "the gate switch is tested in exactly one place" \
   "$(grep -rhE '\-(f|e)[[:space:]]+"?[^";]*exloom-gate\.enabled' \
        "$HOOKS_ABS"/*.sh "$HOOKS_ABS"/../scripts/*.sh | wc -l | tr -d ' ')" "1"
ok "...and that place is exloom_gate_active" \
   "$(awk '/^exloom_gate_active\(\)/{p=1} p{print} p&&/^\}/{exit}' "$LIB_ABS" \
      | grep -cE '\-(f|e)[[:space:]]+"?[^";]*exloom-gate\.enabled')" "1"
ok "every hook and script that gates calls it" \
   "$(grep -rlE 'exloom_gate_active' "$HOOKS_ABS"/*.sh "$HOOKS_ABS"/../scripts/*.sh \
      | wc -l | tr -d ' ')" "10"

# An ungated branch is never blocked, by any hook.
pbwt() {   # pbwt — a reviewer trying to add a worktree
  python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'PreToolUse','tool_name':'Bash','agent_id':'aA',
 'agent_type':'exloom:l1-reviewer','tool_input':{'command':'git worktree add /tmp/r HEAD'}}))" \
    | bash "$HOOKS_ABS/guard-reviewer-shell.sh" >/dev/null 2>&1; echo $?
}
pbmsg() {   # pbmsg — a message to a reviewer named outright
  python3 -c "
import json
print(json.dumps({'session_id':'s','hook_event_name':'PreToolUse','tool_name':'SendMessage',
 'tool_input':{'to':'exloom:l1-reviewer','message':'re-check'}}))" \
    | bash "$HOOKS_ABS/guard-reviewer-message.sh" >/dev/null 2>&1; echo $?
}
pbpush() { printf '%s' '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git push"}}' \
             | bash "$HOOKS_ABS/block-unverified-push.sh" >/dev/null 2>&1; echo $?; }
pbrm() {   # pbrm — deleting a reviewer receipt
  printf '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"rm .claude/reviews/feat/plan.verdicts/l1-reviewer.json"}}' \
    | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1; echo $?
}
pbss() { bash "$HOOKS_ABS/session-start.sh" </dev/null 2>/dev/null | grep -c 'exloom'; }

obrepo pbhooks
mkdir -p .claude/reviews/feat/plan.verdicts
printf '{"agent":"l1-reviewer","head":"x","verdict":"APPROVED"}\n' > .claude/reviews/feat/plan.verdicts/l1-reviewer.json
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
ok "ungated: a push is not blocked"               "$(pbpush)" "0"
ok "ungated: a reviewer may add a worktree"       "$(pbwt)" "0"
ok "ungated: a reviewer may be messaged"          "$(pbmsg)" "0"
ok "ungated: a receipt may be deleted"            "$(pbrm)" "0"
ok "ungated: the session-start note stays quiet"  "$(pbss)" "0"

optin
ok "opted in: the push is blocked"                "$(pbpush)" "2"
ok "opted in: the worktree is refused"            "$(pbwt)" "2"
ok "opted in: the message is refused"             "$(pbmsg)" "2"
ok "opted in: the receipt is protected"           "$(pbrm)" "2"
ok "opted in: the session-start note appears"     "$(pbss)" "1"

# Deleting the checklist from the working tree is the obvious way out, so every
# hook has to keep enforcing after it.
rm -f .claude/reviews/feat/plan.md
ok "the checklist deleted: the push is still blocked" "$(pbpush)" "2"
ok "...the worktree still refused"                    "$(pbwt)" "2"
ok "...the receipt still protected"                   "$(pbrm)" "2"
git checkout -q -- .claude/reviews

# The fix-loop guard holds a session that commits code over an open rejection.
obrepo pbfixloop
optin
PFV=".claude/reviews/feat/plan.verdicts"; mkdir -p "$PFV"
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
PFH="$(git rev-parse HEAD)"
printf '{"agent":"l1-reviewer","subagent_type":"exloom:l1-reviewer","head":"%s","verdict":"REJECTED","round_needed":"YES","at":"2026-01-01T10:00:00Z"}\n' "$PFH" > "$PFV/l1-reviewer.json"
printf '{"round":1,"agent":"l1-reviewer","severity":"HIGH","scope":"IN-SCOPE","cite":"src/a.go:1","fingerprint":"f","head":"%s","at":"n"}\n' "$PFH" > "$PFV/l1-reviewer.findings.jsonl"
git add -A >/dev/null 2>&1; git commit -qm rej >/dev/null 2>&1
pbfl() { printf '{"session_id":"s","hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"git commit -m fix"}}' \
           | bash "$HOOKS_ABS/guard-fix-loop.sh" >/dev/null 2>&1; echo $?; }
printf 'b\n' > src/a.go; git add src/a.go
ok "opted in: committing over an open rejection is refused" "$(pbfl)" "2"

# The verdict recorder resolves which repo a receipt belongs to by asking each
# candidate whether its gate is on, so it has to answer the per-branch question
# too — otherwise a reviewer completes and no receipt is ever written.
obrepo pbverdict
optin
printf 'a\n' > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
PVH="$(git rev-parse HEAD)"
python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'PostToolUse','tool_name':'Agent',
 'tool_use_id':'t1','tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':'Review '+sys.argv[1]},
 'tool_response':{'content':[{'type':'text','text':'VERDICT: APPROVED'}],'agentId':'ag1'}}))" "$PVH" \
  | rv_shim >/dev/null 2>&1
ok "opted in: a completed reviewer leaves a receipt" \
   "$(grep -c '"verdict":"APPROVED"' .claude/reviews/feat/plan.verdicts/l1-reviewer.json 2>/dev/null || echo 0)" "1"

# The proof's receipt is written only where the gate is on, so it follows the
# same rule.
proofrepo pbproof 'exit 0' 'echo hi'
rm -f .claude/exloom-gate.enabled; git add -A >/dev/null 2>&1; git commit -qm ungate >/dev/null 2>&1
printf 'exit 0\n# more\n' > tests/calc_test.sh; git add -A >/dev/null 2>&1; git commit -qm t >/dev/null 2>&1
bash "$PROVE" --base "$BASESHA" >/dev/null 2>&1
ok "ungated: the proof writes no receipt" \
   "$([[ -f .claude/reviews/feat/proof.verdicts/proof.json ]] && echo written || echo none)" "none"
optin feat/proof
bash "$PROVE" --base "$BASESHA" >/dev/null 2>&1
ok "opted in: the proof writes its receipt" \
   "$(grep -c '"result":"TESTS_ONLY"' .claude/reviews/feat/proof.verdicts/proof.json 2>/dev/null || echo 0)" "1"

section "/exloom asks for the branch instead of routing to setup"

# Routing to /exloom-setup whenever the gate switch was missing is what made the
# switch look mandatory. In per-branch mode the next step is the branch's own
# checklist, and the question that precedes it is asked in the init step.
obrepo pbnext
ok "per-branch mode goes to init"               "$(exloom_next_step feat/plan)" "init"
ok "setup is no longer a step the gate returns" "$(grep -c 'echo setup' "$LIB_ABS")" "0"
ok "...and /exloom no longer has a setup row"   "$(grep -c '^| `setup`' "$HOOKS_ABS/../skills/exloom/SKILL.md")" "0"
ok "the init step asks whether to use exloom on this branch" \
   "$(grep -ciE 'use exloom on this branch' "$HOOKS_ABS/../skills/exloom/SKILL.md")" "1"
ok "...and asks it only when the shared check says the gate is off" \
   "$(grep -cE 'Unless .exloom_gate_active. is already true' "$HOOKS_ABS/../skills/exloom/SKILL.md")" "1"
ok "a protected branch still goes to branch"    "$(exloom_next_step main)" "branch"

ok "/exloom-setup offers an optional and a mandatory mode" \
   "$(grep -cE 'Optional|Mandatory' "$HOOKS_ABS/../skills/exloom-setup/SKILL.md" | awk '{print ($1>1)?"yes":"no"}')" "yes"
for d in README.md HOW-IT-WORKS.md; do
  ok "$d explains both modes" \
     "$(grep -ciE 'per branch|per-branch' "$HOOKS_ABS/../$d" | awk '{print ($1>0)?"yes":"no"}')" "yes"
  ok "$d says enforcement comes from CI and branch protection" \
     "$(grep -ciE 'branch protection' "$HOOKS_ABS/../$d" | awk '{print ($1>0)?"yes":"no"}')" "yes"
  ok "$d distinguishes an uncommitted switch from a committed one" \
     "$(grep -ciE 'uncommitted' "$HOOKS_ABS/../$d" | awk '{print ($1>0)?"yes":"no"}')" "yes"
done

section "a pinned filter that leaves out the diff's tests is dropped, not blocked on"

proofrepo notcovered 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'
printf 'true\n' > tests/other_test.sh
printf 'if [ "$1" = "--tests" ]; then bash "tests/$2.sh"; else for t in tests/*.sh; do bash "$t" || exit 1; done; fi\n' > run.sh
printf 'bash run.sh --tests other_test\n' > .claude/exloom-test-command
git add -A >/dev/null 2>&1; git commit -qm pin >/dev/null 2>&1; B="$(git rev-parse HEAD)"
printf 'echo 5\n' > src/calc.sh
printf 'v=$(bash src/calc.sh); [ "$v" = "5" ]\n' > tests/calc_test.sh
git add -A >/dev/null 2>&1; git commit -qm five >/dev/null 2>&1
ok "a filter that excludes the diff's tests does not block"        "$(prove "$B")" "0"
ok "...the suite ran without it, so the change is proved"          "$(proofres)" "PROVED"
ok "...and the receipt records the command that actually ran" \
   "$(grep -c '"cmd":"bash run.sh"' .claude/reviews/feat/proof.verdicts/proof.json)" "1"

# The filter naming the diff's own test is left alone: those tests did run.
proofrepo covered 'v=$(bash src/calc.sh); [ "$v" = "4" ]' 'echo 4'
printf 'bash tests/calc_test.sh --tests calc_test\n' > .claude/exloom-test-command
git add -A >/dev/null 2>&1; git commit -qm pin >/dev/null 2>&1; B="$(git rev-parse HEAD)"
printf 'echo 5\n' > src/calc.sh
printf 'v=$(bash src/calc.sh); [ "$v" = "5" ]\n' > tests/calc_test.sh
git add -A >/dev/null 2>&1; git commit -qm five >/dev/null 2>&1
ok "a filter that names the diff's test still proves normally"     "$(prove "$B")" "0"
ok "...with a PROVED receipt"                                      "$(proofres)" "PROVED"
ok "...and the filter is kept" \
   "$(grep -c -- '--tests calc_test' .claude/reviews/feat/proof.verdicts/proof.json)" "1"

proofrepo stillweak 'v=$(bash src/calc.sh); [ -n "$v" ]' 'echo 4'; B="$BASESHA"
printf 'echo 5\n' > src/calc.sh
printf 'v=$(bash src/calc.sh); [ -n "$v" ]  # still only non-empty\n' > tests/calc_test.sh
git add -A >/dev/null 2>&1; git commit -qm five >/dev/null 2>&1
ok "an unfiltered command still reaches NOT_PROVED"                "$(prove "$B" >/dev/null; proofres)" "NOT_PROVED"

section "a reviewer records its own verdict, and only a reviewer may"

# The report-reading hook infers which commit a reviewer read and which dispatch
# its report belongs to by correlating async events. The reviewer knows both.

RV="$HOOKS_ABS/../scripts/record-verdict.sh"
subrepo selfrec
SRC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$SRC")"
SRD="$(exloom_verdict_dir "$SRC")"
printf '# checklist

**Lane:** standard

## Rulings

none
' > "$SRC"
printf 'a
' > src/sr.go; git add -A >/dev/null 2>&1; git commit -qm sr >/dev/null 2>&1
SRR="$(git rev-parse HEAD)"

bash "$RV" --agent l1-reviewer --verdict APPROVED --head "$SRR" --round-needed NO >/dev/null 2>&1
ok "the reviewer's own verdict is written"       "$(grep -c '"verdict":"APPROVED"' "$SRD/l1-reviewer.json")" "1"
ok "...marked as written by the reviewer"        "$(grep -c '"via":"reviewer"' "$SRD/l1-reviewer.json")" "1"
git add -A >/dev/null 2>&1; git commit -qm receipt >/dev/null 2>&1
exloom_check_verdicts "$SRC" 1 HEAD "$SRR" "test" 2>/dev/null
ok "...and it satisfies the gate"                "$?" "0"

bash "$RV" --agent l1-reviewer --verdict APPROVED --head "$SRR" --round-needed NO >/dev/null 2>&1
ok "the same verdict twice is one fact"          "$(grep -c '"verdict":"APPROVED"' "$SRD/l1-reviewer.json")" "1"

# A task review belongs in the task receipt, which is the routing the hook loses
# when it cannot resolve the dispatch.
bash "$RV" --agent l1-reviewer --verdict APPROVED --head "$SRR" --round-needed NO --task sf-11 >/dev/null 2>&1
ok "a task verdict goes to the task receipt"     "$(grep -c '"task":"sf-11"' "$SRD/l1-reviewer.tasks.json")" "1"
ok "...and never into the branch receipt"        "$(grep -c 'sf-11' "$SRD/l1-reviewer.json")" "0"

# The dispatch decides whether a review is per-task, not the reviewer: a
# whole-branch dispatch recorded with --task must still reach the branch receipt.
printf 'b\n' >> src/sr.go; git add -A >/dev/null 2>&1; git commit -qm sr2 >/dev/null 2>&1
srdisp() {   # srdisp <tool_use_id> <prompt>: a launched l1-reviewer dispatch, through the real hooks
  python3 -c "
import json,sys
d={'session_id':'s','tool_name':'Agent','tool_use_id':sys.argv[1],
   'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':sys.argv[2]}}
print(json.dumps(dict(d,hook_event_name='PreToolUse')))" "$1" "$2" | bash "$HOOKS_ABS/guard-reviewer-dispatch.sh" >/dev/null 2>&1
  python3 -c "
import json,sys
print(json.dumps({'session_id':'s','hook_event_name':'PostToolUse','tool_name':'Agent','tool_use_id':sys.argv[1],
 'tool_input':{'subagent_type':'exloom:l1-reviewer','prompt':sys.argv[2]},
 'tool_response':{'isAsync':True,'status':'async_launched','agentId':'ag-'+sys.argv[1]}}))" "$1" "$2" | rv_shim >/dev/null 2>&1
}
SRB="$(git rev-parse HEAD)"
srdisp srb1 'Verify fixes on branch feat/plan. Fix range: a..b' >/dev/null
bash "$RV" --agent l1-reviewer --verdict APPROVED --head "$SRB" --round-needed NO --task run-05 >/dev/null 2>&1
ok "a --task verdict on a whole-branch dispatch reaches the branch receipt" \
   "$(grep -F "\"head\":\"${SRB}\"" "$SRD/l1-reviewer.json" | grep -c '"verdict":"APPROVED"')" "1"
ok "...and not the task receipt"                 "$(grep -c 'run-05' "$SRD/l1-reviewer.tasks.json")" "0"
printf 'c\n' >> src/sr.go; git add -A >/dev/null 2>&1; git commit -qm sr3 >/dev/null 2>&1
srdisp srb2 'Review task 12 of p.md. Diff: git diff a..b' >/dev/null
bash "$RV" --agent l1-reviewer --verdict APPROVED --head "$(git rev-parse HEAD)" --round-needed NO --task 12 >/dev/null 2>&1
ok "a dispatched task review still goes to the task receipt" "$(grep -c '"task":"12"' "$SRD/l1-reviewer.tasks.json")" "1"
printf 'd\n' >> src/sr.go; git add -A >/dev/null 2>&1; git commit -qm sr4 >/dev/null 2>&1
srdisp srb3 'Review task 3 of p.md. Diff: git diff a..b' >/dev/null
bash "$RV" --agent l1-reviewer --verdict APPROVED --head "$(git rev-parse HEAD)" --round-needed NO --task task-3 >/dev/null 2>&1
ok "a task dispatch recorded with a different --task id never reaches the branch receipt" "$(grep -c "\"head\":\"$(git rev-parse HEAD)\"" "$SRD/l1-reviewer.json")" "0"
ok "...it goes to the task receipt under the dispatched id" "$(grep -c '"task":"3"' "$SRD/l1-reviewer.tasks.json")" "1"

# A head the branch does not contain is refused: a receipt naming it would vouch
# for code nobody read.
ok "a head outside the branch is refused"    "$(bash "$RV" --agent l1-reviewer --verdict APPROVED --head 0000000000000000000000000000000000000000 --round-needed NO >/dev/null 2>&1; echo $?)" "2"
ok "a verdict that is neither APPROVED nor REJECTED is refused"    "$(bash "$RV" --agent l1-reviewer --verdict MAYBE --head "$SRR" --round-needed NO >/dev/null 2>&1; echo $?)" "2"

# The guard: the authoring session cannot write its own approval, which is the
# whole reason the gate trusts a receipt.
pv() {   # pv <agent_type|-> -> exit code of protect-verdicts.sh
  local at="$1"
  python3 -c "
import json,sys
d={'tool_name':'Bash','session_id':'s',
   'tool_input':{'command':'bash .../scripts/record-verdict.sh --agent l1-reviewer --verdict APPROVED --head HEAD --round-needed NO'}}
if sys.argv[1] != '-': d['agent_type']=sys.argv[1]
print(json.dumps(d))" "$at"     | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1; echo $?
}
ok "a reviewer may record its verdict"           "$(pv exloom:l1-reviewer)" "0"
ok "the authoring session may not"               "$(pv -)" "2"
ok "another subagent may not"                    "$(pv exloom:fixer)" "2"
ok "a reviewer may not record as another agent"  "$(pv exloom:adversarial-reviewer)" "2"

# The allow is for one clean invocation, not for a command line that mentions
# the script. Otherwise a reviewer chains a hand-written receipt onto it.
pvc() {   # pvc <command> -> exit code, called as a real reviewer
  python3 -c "
import json,sys
print(json.dumps({'tool_name':'Bash','session_id':'s','agent_type':'exloom:l1-reviewer',
   'tool_input':{'command':sys.argv[1]}}))" "$1"     | bash "$HOOKS_ABS/protect-verdicts.sh" >/dev/null 2>&1; echo $?
}
RVC='bash x/scripts/record-verdict.sh --agent l1-reviewer --verdict APPROVED --head H --round-needed NO'
ok "a clean invocation is allowed"               "$(pvc "$RVC")" "0"
ok "a receipt write chained onto it is refused"    "$(pvc "$RVC ; echo forged >> .claude/reviews/feat/plan.verdicts/adversarial-reviewer.json")" "2"
ok "a receipt write && chained onto it is refused" "$(pvc "$RVC && printf x >> .claude/reviews/feat/plan.verdicts/l1-reviewer.json")" "2"
ok "the documented plugin-root form is allowed" \
   "$(pvc 'bash "${CLAUDE_PLUGIN_ROOT}/scripts/record-verdict.sh" --agent l1-reviewer --verdict APPROVED --head abc123 --round-needed NO')" "0"
# The allow skips every check below it, so anything that is not this exact shape
# must not reach it - a blocklist of punctuation does not hold that line.
ok "an interpreter writing a receipt is refused" \
   "$(pvc 'python3 -c open(.claude/reviews/feat/plan.verdicts/l1-reviewer.json,a).write(record-verdict.sh)')" "2"
ok "a second command after the flags is refused" \
   "$(pvc "$RVC --agent l1-reviewer cp forged.json .claude/reviews/feat/plan.verdicts/l1-reviewer.json")" "2"
section "a reviewer states its findings, instead of them being read out of prose"

# Severity used to be taken from the report's headings - l1 writes Critical,
# adversarial writes Blocking, security writes High - and scope from prose
# beside the cite. Stated outright, neither can be misread.

RVF="$HOOKS_ABS/../scripts/record-verdict.sh"
subrepo findrec
FRC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$FRC")"
FRD="$(exloom_verdict_dir "$FRC")"
printf '# checklist\n' > "$FRC"
printf 'a\n' > src/f.go; git add -A >/dev/null 2>&1; git commit -qm f >/dev/null 2>&1
FRR="$(git rev-parse HEAD)"
FF="$REG/findings.tsv"
printf 'HIGH\tIN-SCOPE\tsrc/f.go:3\tnil deref when the list is empty\n' > "$FF"
printf 'LOW\tIN-SCOPE\tsrc/f.go:9\tname could be clearer\n' >> "$FF"
printf 'MED\tPRE-EXISTING\tsrc/old.go:2\tpredates this branch\n' >> "$FF"
bash "$RVF" --agent l1-reviewer --verdict REJECTED --head "$FRR" --round-needed YES --findings "$FF" >/dev/null 2>&1

ok "every stated finding is recorded"        "$(grep -c '"cite":' "$FRD/l1-reviewer.findings.jsonl")" "3"
ok "the severity is the one stated"          "$(grep -c '"severity":"HIGH"' "$FRD/l1-reviewer.findings.jsonl")" "1"
ok "pre-existing scope is kept"              "$(grep -c '"scope":"PRE-EXISTING"' "$FRD/l1-reviewer.findings.jsonl")" "1"
ok "a blocking finding stays out of the ledger" \
   "$(cat .claude/reviews/feat/plan.ledger.md 2>/dev/null | grep -c 'src/f.go:3')" "0"
ok "minor and pre-existing go to the ledger" \
   "$(grep -c '^- \[ \]' .claude/reviews/feat/plan.ledger.md)" "2"

# The same finding twice is one ledger entry, not two.
bash "$RVF" --agent l1-reviewer --verdict REJECTED --head "$FRR" --round-needed YES --findings "$FF" >/dev/null 2>&1
ok "the ledger does not repeat a finding"    "$(grep -c '^- \[ \]' .claude/reviews/feat/plan.ledger.md)" "2"

# A finding with no cite is not a finding.
printf 'HIGH\tIN-SCOPE\tnot-a-cite\tno line number here\n' > "$REG/bad.tsv"
bash "$RVF" --agent adversarial-reviewer --verdict APPROVED --head "$FRR" --round-needed NO --findings "$REG/bad.tsv" >/dev/null 2>&1
ok "a finding without a cite is dropped" \
   "$(cat "$FRD/adversarial-reviewer.findings.jsonl" 2>/dev/null | grep -c '"cite":')" "0"

section "a reviewer cannot state its way past its own findings"

# Everything the reviewer states is checked. The three ways a stated fact could
# have weakened the gate: approving over open findings, narrowing scope with an
# unchecked verify range, and answering a carried-forward finding by prefix.

RVS="$HOOKS_ABS/../scripts/record-verdict.sh"
subrepo statedcheck
SCC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$SCC")"
SCD="$(exloom_verdict_dir "$SCC")"
printf '# checklist\n' > "$SCC"
printf 'a\nb\nc\nd\n' > src/s.go; git add -A >/dev/null 2>&1; git commit -qm s >/dev/null 2>&1
SC1="$(git rev-parse HEAD)"

# APPROVED over an open blocking finding is recorded as REJECTED.
printf 'HIGH\tIN-SCOPE\tsrc/s.go:2\tunchecked index\n' > "$REG/sc1.tsv"
bash "$RVS" --agent l1-reviewer --verdict APPROVED --head "$SC1" --round-needed NO --findings "$REG/sc1.tsv" >/dev/null 2>&1
ok "an APPROVED over a blocking finding is recorded REJECTED" \
   "$(sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p' "$SCD/l1-reviewer.json" | tail -1)" "REJECTED"
ok "...and another round is demanded"        "$(grep -c '"round_needed":"YES"' "$SCD/l1-reviewer.json")" "1"

# A verify range that is not where this agent last reviewed is not a verify
# pass, so it cannot demote findings to non-blocking.
printf 'e\n' >> src/s.go; git add -A >/dev/null 2>&1; git commit -qm e >/dev/null 2>&1
SC2="$(git rev-parse HEAD)"
printf 'HIGH\tIN-SCOPE\tsrc/s.go:2\tstill unchecked\n' > "$REG/sc2.tsv"
bash "$RVS" --agent l1-reviewer --verdict APPROVED --head "$SC2" --round-needed NO \
  --mode verify --from "$SC2" --findings "$REG/sc2.tsv" >/dev/null 2>&1
ok "a bogus verify range does not demote a finding" \
   "$(grep -c '"scope":"OUT-OF-SCOPE"' "$SCD/l1-reviewer.findings.jsonl")" "0"
ok "...and the verdict is still REJECTED" \
   "$(sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p' "$SCD/l1-reviewer.json" | tail -1)" "REJECTED"

# A carried-forward finding is answered only by its own cite, not by one that
# merely starts with it.
subrepo carryfwd
CFC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$CFC")"
CFD="$(exloom_verdict_dir "$CFC")"
printf '# checklist\n' > "$CFC"
printf 'a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl\nm\n' > src/c.go
git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
CF1="$(git rev-parse HEAD)"
printf 'HIGH\tIN-SCOPE\tsrc/c.go:1\tfirst defect\n' > "$REG/cf1.tsv"
bash "$RVS" --agent l1-reviewer --verdict REJECTED --head "$CF1" --round-needed YES --findings "$REG/cf1.tsv" >/dev/null 2>&1
printf 'z\n' >> src/c.go; git add -A >/dev/null 2>&1; git commit -qm z >/dev/null 2>&1
CF2="$(git rev-parse HEAD)"
printf 'HIGH\tADDRESSED\tsrc/c.go:12\tdifferent line entirely\n' > "$REG/cf2.tsv"
bash "$RVS" --agent l1-reviewer --verdict APPROVED --head "$CF2" --round-needed NO \
  --mode verify --from "$CF1" --findings "$REG/cf2.tsv" >/dev/null 2>&1
ok "src/c.go:1 is not answered by src/c.go:12" \
   "$(grep -c '"cite":"src/c.go:1","fingerprint"' "$CFD/l1-reviewer.findings.jsonl")" "2"
ok "...so the pass cannot approve"            "$(sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p' "$CFD/l1-reviewer.json" | tail -1)" "REJECTED"

# A fix that shifted the code is answered at the line where the code now is.
subrepo movedcite
MCC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$MCC")"
MCD="$(exloom_verdict_dir "$MCC")"
printf '# checklist\n' > "$MCC"
seq 1 30 > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
MC1="$(git rev-parse HEAD)"
printf 'HIGH\tIN-SCOPE\tsrc/a.go:10\tnull deref\n' > "$REG/mc1.tsv"
bash "$RVS" --agent l1-reviewer --verdict REJECTED --head "$MC1" --round-needed YES --findings "$REG/mc1.tsv" >/dev/null 2>&1
printf 'x\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm x >/dev/null 2>&1
MC2="$(git rev-parse HEAD)"
printf 'HIGH\tADDRESSED\tsrc/a.go:12\tfixed\n' > "$REG/mc2.tsv"
bash "$RVS" --agent l1-reviewer --verdict APPROVED --head "$MC2" --round-needed NO \
  --mode verify --from "$MC1" --findings "$REG/mc2.tsv" >/dev/null 2>&1
ok "a fix cited 2 lines from its finding closes it" \
   "$(sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p' "$MCD/l1-reviewer.json" | tail -1)" "APPROVED"
ok "...and is recorded against the finding's own cite" \
   "$(grep "\"head\":\"${MC2}\"" "$MCD/l1-reviewer.findings.jsonl" | grep -c '"scope":"ADDRESSED","cite":"src/a.go:10"')" "1"
git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1
ok "...so no critical stays open" "$(exloom_open_criticals "$MCC" HEAD)" "0"

subrepo movedtwo
MTC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$MTC")"
MTD="$(exloom_verdict_dir "$MTC")"
printf '# checklist\n' > "$MTC"
seq 1 30 > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
MT1="$(git rev-parse HEAD)"
printf 'HIGH\tIN-SCOPE\tsrc/a.go:10\tnull deref\nHIGH\tIN-SCOPE\tsrc/a.go:14\tleak\n' > "$REG/mt1.tsv"
bash "$RVS" --agent l1-reviewer --verdict REJECTED --head "$MT1" --round-needed YES --findings "$REG/mt1.tsv" >/dev/null 2>&1
printf 'x\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm x >/dev/null 2>&1
MT2="$(git rev-parse HEAD)"
printf 'HIGH\tADDRESSED\tsrc/a.go:12\tfixed\n' > "$REG/mt2.tsv"
bash "$RVS" --agent l1-reviewer --verdict APPROVED --head "$MT2" --round-needed NO \
  --mode verify --from "$MT1" --findings "$REG/mt2.tsv" >/dev/null 2>&1
printf 'HIGH\tIN-SCOPE\t`src/a.go:14` still leaks\nHIGH\tADDRESSED\tsrc/a.go:18\tfixed\n' > "$REG/mt3.tsv"
MT3C="$(grep -c '"scope":"ADDRESSED","cite":"src/a.go:14"' "$MTD/l1-reviewer.findings.jsonl")"
bash "$RVS" --agent l1-reviewer --verdict APPROVED --head "$MT2" --round-needed NO \
  --mode verify --from "$MT1" --findings "$REG/mt3.tsv" >/dev/null 2>&1
ok "a finding the pass names, even in backticks, is not closed by a nearby cite" \
   "$(grep -c '"scope":"ADDRESSED","cite":"src/a.go:14"' "$MTD/l1-reviewer.findings.jsonl")" "$MT3C"
ok "a fix between two nearby findings closes neither" \
   "$(sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p' "$MTD/l1-reviewer.json" | tail -1)" "REJECTED"

for d in 5 6; do
  subrepo "moveddist$d"
  MDC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$MDC")"
  MDD="$(exloom_verdict_dir "$MDC")"
  printf '# checklist\n' > "$MDC"
  seq 1 30 > src/a.go; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
  MD1="$(git rev-parse HEAD)"
  printf 'HIGH\tIN-SCOPE\tsrc/a.go:10\tnull deref\n' > "$REG/md1.tsv"
  bash "$RVS" --agent l1-reviewer --verdict REJECTED --head "$MD1" --round-needed YES --findings "$REG/md1.tsv" >/dev/null 2>&1
  printf 'x\n' >> src/a.go; git add -A >/dev/null 2>&1; git commit -qm x >/dev/null 2>&1
  MD2="$(git rev-parse HEAD)"
  printf 'HIGH\tADDRESSED\tsrc/a.go:%s\tfixed\n' "$((10 + d))" > "$REG/md2.tsv"
  bash "$RVS" --agent l1-reviewer --verdict APPROVED --head "$MD2" --round-needed NO \
    --mode verify --from "$MD1" --findings "$REG/md2.tsv" >/dev/null 2>&1
  case $d in 5) want=APPROVED ;; *) want=REJECTED ;; esac
  ok "a fix cited $d lines away: $want" \
     "$(sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p' "$MDD/l1-reviewer.json" | tail -1)" "$want"
done

# A Minor finding handed to a verify pass cannot become a rejection, however
# often the reviewer records that pass.
subrepo minorverify
MVC=".claude/reviews/feat/plan.md"; mkdir -p "$(dirname "$MVC")"
MVD="$(exloom_verdict_dir "$MVC")"
printf '# checklist\n' > "$MVC"
printf 'a\nb\nc\nd\n' > src/m.go; printf 't\n' > src/m_test.go
git add -A >/dev/null 2>&1; git commit -qm m >/dev/null 2>&1
MV1="$(git rev-parse HEAD)"
printf 'MED\tIN-SCOPE\tsrc/m.go:2\traw value\nLOW\tIN-SCOPE\tsrc/m_test.go:1\tcould test more\n' > "$REG/mv1.tsv"
bash "$RVS" --agent l1-reviewer --verdict REJECTED --head "$MV1" --round-needed YES --findings "$REG/mv1.tsv" >/dev/null 2>&1
printf 'a\nB\nc\nd\n' > src/m.go; git add -A >/dev/null 2>&1; git commit -qm fix >/dev/null 2>&1
MV2="$(git rev-parse HEAD)"
printf 'MED\tIN-SCOPE\tsrc/m_test.go:1\tstill no extra test\nMED\tADDRESSED\tsrc/m.go:2\tfixed\n' > "$REG/mv2.tsv"
mvrec() { bash "$RVS" --agent l1-reviewer --verdict REJECTED --head "$MV2" --round-needed YES \
  --mode verify --from "$MV1" --findings "$REG/mv2.tsv" >/dev/null 2>&1; }
mvopen() { grep -F "\"head\":\"$MV2\"" "$MVD/l1-reviewer.findings.jsonl" | grep -F 'm_test.go' | grep -c '"scope":"IN-SCOPE"'; }
mvrec
ok "a Minor raised again in a verify pass is not blocking" "$(mvopen)" "0"
ok "...and that pass asks for no further round" "$(tail -1 "$MVD/l1-reviewer.json" | grep -c '"round_needed":"NO"')" "1"
mvrec
ok "recording the same verify pass again keeps it a verify pass" "$(mvopen)" "0"
ok "...with nothing left to rule" \
   "$(git add -A >/dev/null 2>&1; git commit -qm r >/dev/null 2>&1; _exloom_unruled_findings "$MVC" HEAD l1-reviewer "$MV2" 0 >/dev/null; echo $?)" "0"
printf 'a\nb\n' > src/n.go; git add -A >/dev/null 2>&1; git commit -qm n >/dev/null 2>&1
printf 'MED\tIN-SCOPE\tsrc/n.go:1\tdefect\n' > "$REG/mvn.tsv"
bash "$RVS" --agent adversarial-reviewer --verdict REJECTED --head "$(git rev-parse HEAD)" --round-needed YES --findings "$REG/mvn.tsv" >/dev/null 2>&1
MVN1="$(git rev-parse HEAD)"
printf 'A\nb\n' > src/n.go; git add -A >/dev/null 2>&1; git commit -qm nfix >/dev/null 2>&1
MVN2="$(git rev-parse HEAD)"
ok "a verify approval with no findings file is refused" \
   "$(bash "$RVS" --agent adversarial-reviewer --verdict APPROVED --head "$MVN2" --round-needed NO --mode verify --from "$MVN1" >/dev/null 2>&1; echo $?)" "2"
ok "...and records nothing, so the commit can still be approved" "$(grep -c "\"head\":\"$MVN2\"" "$MVD/adversarial-reviewer.json")" "0"
printf 'MED\tADDRESSED\tsrc/n.go:1\tfixed\n' > "$REG/mvn2.tsv"
bash "$RVS" --agent adversarial-reviewer --verdict APPROVED --head "$MVN2" --round-needed NO --mode verify --from "$MVN1" --findings "$REG/mvn2.tsv" >/dev/null 2>&1
ok "...which the pass with its findings stated then does" "$(tail -1 "$MVD/adversarial-reviewer.json" | grep -c '"verdict":"APPROVED"')" "1"
printf 'MED\tIN-SCOPE\tsrc/m.go:2\tnot fixed\n' > "$REG/mv3.tsv"
printf 'x\n' >> src/m_test.go; git add -A >/dev/null 2>&1; git commit -qm t >/dev/null 2>&1
MV3="$(git rev-parse HEAD)"
bash "$RVS" --agent l1-reviewer --verdict REJECTED --head "$MV3" --round-needed YES \
  --mode verify --from "$MV2" --findings "$REG/mv3.tsv" >/dev/null 2>&1
ok "an earlier blocking finding still open keeps its round" "$(tail -1 "$MVD/l1-reviewer.json" | grep -c '"round_needed":"YES"')" "1"

section "a first pinned test command does not raise the tier, but waits for the person"

subrepo firstpin
printf 'pytest -q\n' > .claude/exloom-test-command; printf 'a\n' > src/pin.go
git add -A >/dev/null 2>&1; git commit -qm pin >/dev/null 2>&1
ok "a first test command no person confirmed -> 1" "$(exloom_derive_tier HEAD)" "1"
PCL=".claude/reviews/$(git rev-parse --abbrev-ref HEAD).md"; mkdir -p .claude/reviews/feat
unc() { exloom_test_command_unconfirmed "$PCL" HEAD 0 && echo held || echo free; }
ok "...but it is held until a person confirms it" "$(unc)" "held"
pinq() {   # pinq <answer> [pre-filled] — the person's answer to the pin question
  local q="Pin test command \`$(cat .claude/exloom-test-command)\` for branch $(git rev-parse --abbrev-ref HEAD)?" ti
  ti="$(printf '{"questions":[{"question":"%s","multiSelect":false,"options":[{"label":"Yes"},{"label":"No"}]}]%s}' "$q" "${2:-}")"
  printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$ti" | bash "$HOOKS_ABS/record-person-input.sh"
  printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"%s":"%s"}}}' "$ti" "$q" "$1" | bash "$HOOKS_ABS/record-person-input.sh"
  git add -A >/dev/null 2>&1; git commit -qm pinanswer >/dev/null 2>&1
}
pinq No
ok "...and a No does not free it" "$(unc)" "held"
printf 'pytest -q\nrm -rf x' > .claude/exloom-test-command; pinq Yes
ok "...nor a Yes to a command file with a second line" "$(unc)" "held"
printf 'pytest -q\n' > .claude/exloom-test-command; git add -A >/dev/null 2>&1; git commit -qm back >/dev/null 2>&1
pinq Yes ',"answers":{"x":"Yes"}'
ok "...nor an answer the agent filled in" "$(unc)" "held"
pinq Yes
ok "the person's Yes frees it" "$(unc)" "free"
ok "...on disk too" "$(exloom_test_command_unconfirmed "$PCL" HEAD 1 disk && echo held || echo free)" "free"
ok "a first test command the person confirmed, with one code file -> 1" "$(exloom_derive_tier HEAD)" "1"
exloom_derive_tier HEAD >/dev/null
ok "...with no gate-settings reason" "$(exloom_tier_reasons | grep -c "gate's own settings")" "0"
printf '[ -f src/pin.go ] && exit 0 || exit 1\n' > .claude/exloom-test-command
git add -A >/dev/null 2>&1; git commit -qm crafted >/dev/null 2>&1
ok "a command changed after the person confirmed it is held again" "$(unc)" "held"

git checkout -q main
printf 'bash t.sh\n' > .claude/exloom-test-command; git add -A >/dev/null 2>&1; git commit -qm basepin >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
git checkout -q -B feat/plan
printf 'true\n' > .claude/exloom-test-command; git add -A >/dev/null 2>&1; git commit -qm repin >/dev/null 2>&1
ok "changing an existing test command -> 3" "$(exloom_derive_tier HEAD)" "3"
git checkout -q -B feat/plan main
printf 'pytest -q\n' > .claude/exloom-test-command; git add -A >/dev/null 2>&1; git commit -qm stock2stock >/dev/null 2>&1
ok "changing a pinned command to another -> 3" "$(exloom_derive_tier HEAD)" "3"
git checkout -q -B feat/plan main
git rm -q .claude/exloom-test-command; git commit -qm unpin >/dev/null 2>&1
ok "deleting an existing test command -> 3" "$(exloom_derive_tier HEAD)" "3"
git checkout -q -B feat/plan main
printf '5\n' > .claude/exloom-max-rounds; git add -A >/dev/null 2>&1; git commit -qm rounds >/dev/null 2>&1
ok "adding any other gate setting -> 3" "$(exloom_derive_tier HEAD)" "3"
git checkout -q main
printf 'pytest -q\n' > .claude/exloom-test-command; git add -A >/dev/null 2>&1; git commit -qm stockbase >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD
git checkout -q -B feat/plan main
printf 'cargo test\n' > .claude/exloom-test-command; git add -A >/dev/null 2>&1; git commit -qm stock2stock >/dev/null 2>&1
ok "changing one table command to another -> 3" "$(exloom_derive_tier HEAD)" "3"

section "recorded answers only grow, and belong to this branch"

subrepo rewind
git checkout -q -B feat/rw main; RWC=.claude/reviews/feat/rw.md; mkdir -p .claude/reviews/feat; printf '# c\n' > "$RWC"
pchoose "$RWC" quick-fix Yes; git add -A >/dev/null 2>&1; git commit -qm yes >/dev/null 2>&1
pchoose "$RWC" quick-fix No; git add -A >/dev/null 2>&1; git commit -qm no >/dev/null 2>&1
git checkout -q HEAD~1 -- .claude; git commit -qm tidy >/dev/null 2>&1
ok "rewinding a recorded answer in a commit is caught" "$(_exloom_receipts_rewound "$RWC" HEAD)" ".claude/reviews/feat/rw.verdicts/person-input.jsonl"
git checkout -q -B feat/rw main; rm -rf "$(exloom_receipt_mirror feat/rw)"; printf '# c\n' > "$RWC"; pchoose "$RWC" quick-fix No; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
pchoose "$RWC" work-type "Bug fix"; git add -A >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1
git checkout -q -B feat/rw main; printf '# c\n' > "$RWC"; git add -A >/dev/null 2>&1; git commit -qm c >/dev/null 2>&1
pchoose "$RWC" quick-fix Yes; exloom_sync_receipts feat/rw; git add -A >/dev/null 2>&1; git commit -qm yes >/dev/null 2>&1
pchoose "$RWC" quick-fix No; exloom_sync_receipts feat/rw; git add -A >/dev/null 2>&1; git commit -qm no >/dev/null 2>&1
git checkout -q HEAD~1 -- .claude; git commit -q --amend --allow-empty -m amended >/dev/null 2>&1
ok "an amended commit that rewinds an answer is caught against the mirror" "$(_exloom_receipts_rewound "$RWC" HEAD)" ".claude/reviews/feat/rw.verdicts/person-input.jsonl"
git checkout -q -B feat/rw main; rm -rf "$(exloom_receipt_mirror feat/rw)"; printf '# c\n' > "$RWC"
pchoose "$RWC" quick-fix Yes; exloom_sync_receipts feat/rw; git add -A >/dev/null 2>&1; git commit -qm yes >/dev/null 2>&1
sed -i 's/$/\r/' "$(exloom_verdict_dir "$RWC")/person-input.jsonl"
pchoose "$RWC" quick-fix No; exloom_sync_receipts feat/rw
ok "a receipt checked out with CRLF still grows the mirror" "$(grep -c '"No"' "$(exloom_receipt_mirror feat/rw)/person-input.jsonl")" "1"
git add -A >/dev/null 2>&1; git commit -qm no >/dev/null 2>&1
ok "...and a CRLF copy of the same answers is not a rewind" "$(_exloom_receipts_rewound "$RWC" HEAD || echo none)" "none"
git checkout -q HEAD~1 -- .claude; git commit -q --amend --allow-empty -m amended >/dev/null 2>&1
ok "...while amending the No away is still caught" "$(_exloom_receipts_rewound "$RWC" HEAD)" ".claude/reviews/feat/rw.verdicts/person-input.jsonl"
git checkout -q -B feat/rw main; rm -rf "$(exloom_receipt_mirror feat/rw)"; printf '# c\n' > "$RWC"
pchoose "$RWC" quick-fix No; git add -A >/dev/null 2>&1; git commit -qm no >/dev/null 2>&1
sed -i 's/"No"/"N\ro"/' "$(exloom_verdict_dir "$RWC")/person-input.jsonl"; git add -A >/dev/null 2>&1; git commit -qm cr >/dev/null 2>&1
ok "a CR slipped inside a line is a change, not a line ending" "$(_exloom_receipts_rewound "$RWC" HEAD)" ".claude/reviews/feat/rw.verdicts/person-input.jsonl"
git checkout -q -B feat/rw main; rm -rf "$(exloom_receipt_mirror feat/rw)"; printf '# c\n' > "$RWC"
pchoose "$RWC" quick-fix No; exloom_sync_receipts feat/rw; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
pchoose "$RWC" work-type "Bug fix"; exloom_sync_receipts feat/rw; git add -A >/dev/null 2>&1; git commit -qm b >/dev/null 2>&1
git rm -q --cached "$RWC"; rm -f "$RWC"; exloom_next_step feat/rw >/dev/null
ok "a checklist removed from a branch with review history does not clear the mirror" "$(ls "$(exloom_receipt_mirror feat/rw)" | grep -c person-input)" "1"
git checkout -q -- . 2>/dev/null; git reset -q --hard
ok "...while answers that only grow are not" "$(_exloom_receipts_rewound "$RWC" HEAD || echo none)" "none"
git checkout -q main; git merge -q --no-ff feat/rw -m m >/dev/null 2>&1; git update-ref refs/remotes/origin/main HEAD
git checkout -q -B feat/rw main
ok "a reused branch name does not inherit the answers merged from the old one" "$(exloom_work_type "$RWC" HEAD 1)" "new feature"
printf 'certified\n' > .claude/exloom-lane; git add -A >/dev/null 2>&1; git commit -qm cert >/dev/null 2>&1; git update-ref refs/remotes/origin/main HEAD
git checkout -q -B feat/rw2 HEAD; printf 'standard\n' > .claude/exloom-lane; git add -A >/dev/null 2>&1; git commit -qm lower >/dev/null 2>&1
ok "a branch cannot lower the certified lane it started from" "$(exloom_branch_lane "$RWC" HEAD 1 '')" "certified"

section "only the person's Start over sets a branch's mirrored receipts aside"

subrepo startover
soq() {   # soq <answer> [pre-filled] — the person's answer to "Start over on branch feat/rw?"
  local q="Start over on branch feat/rw?" ti
  ti="$(printf '{"questions":[{"question":"%s","multiSelect":false,"options":[{"label":"Yes"},{"label":"No"}]}]%s}' "$q" "${2:-}")"
  printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$ti" | bash "$HOOKS_ABS/record-person-input.sh"
  printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"%s":"%s"}}}' "$ti" "$q" "$1" | bash "$HOOKS_ABS/record-person-input.sh"
}
git checkout -q -B feat/rw main; RWC=.claude/reviews/feat/rw.md; mkdir -p .claude/reviews/feat; printf '# c\n' > "$RWC"
pchoose "$RWC" quick-fix No; exloom_sync_receipts feat/rw; git add -A >/dev/null 2>&1; git commit -qm a >/dev/null 2>&1
git checkout -q -B feat/rw main
exloom_next_step feat/rw >/dev/null
ok "no step deletes the mirror, even at init" "$(ls "$(exloom_receipt_mirror feat/rw)" | grep -c person-input)" "1"
soq Yes ',"answers":{"Start over on branch feat/rw?":"Yes"}'; soq No
ok "...nor does an agent's answer or a No to starting over" "$(ls "$(exloom_receipt_mirror feat/rw)" 2>/dev/null | grep -c person-input)" "1"
soq Yes
ok "the person's Yes sets the old mirror aside" "$( [[ -d "$(exloom_receipt_mirror feat/rw)" ]] && echo kept || echo aside)" "aside"

section "answers recorded on an earlier branch of the same name do not count"

subrepo reusedname
git checkout -q -B qf main; QFC=.claude/reviews/qf.md; mkdir -p .claude/reviews; printf '# c\n' > "$QFC"; git add -A >/dev/null 2>&1; git commit -qm cl >/dev/null 2>&1
QFQ='Quick fix for branch qf?'; QFI="$(printf '{"questions":[{"question":"%s","multiSelect":false,"options":[{"label":"Yes"}]}]}' "$QFQ")"
printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":%s}' "$QFI" | bash "$HOOKS_ABS/record-person-input.sh"
printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":%s,"tool_response":{"answers":{"%s":"Yes"}}}' "$QFI" "$QFQ" | bash "$HOOKS_ABS/record-person-input.sh"
exloom_sync_receipts qf; git add -A >/dev/null 2>&1; git commit -qm qf >/dev/null 2>&1
ok "the person's Yes makes this branch sprint" "$(exloom_branch_lane "$QFC" HEAD 1 '')" "sprint"
git checkout -q main; printf 'later\n' > src/later.txt; git add -A >/dev/null 2>&1; git commit -qm later >/dev/null 2>&1
git update-ref refs/remotes/origin/main HEAD; git branch -q -D qf
git checkout -q -b qf main; printf '# c\n' > "$QFC"; exloom_sync_receipts qf; git add -A >/dev/null 2>&1; git commit -qm new >/dev/null 2>&1
ok "a new branch with the old name gets the old answer back from the mirror" "$(grep -c 'quick-fix' "$(exloom_verdict_dir "$QFC")/person-input.jsonl")" "1"
ok "...but it does not count: the new branch is standard" "$(exloom_branch_lane "$QFC" HEAD 1 '')" "standard"
git checkout -q main; git branch -q -D qf; git checkout -q -b qf "$(git rev-parse main~1)"
printf '# c\n' > "$QFC"; exloom_sync_receipts qf; git add -A >/dev/null 2>&1; git commit -qm again >/dev/null 2>&1
ok "...nor when it is recreated from the old branch's own fork point" "$(exloom_branch_lane "$QFC" HEAD 1 '')" "standard"
git checkout -q -b oldside "$(git rev-parse main~1)"; printf 'typo\n' > src/typo.txt; git add -A >/dev/null 2>&1; git commit -qm typo >/dev/null 2>&1
QFOLD="$(git rev-parse HEAD)"; git checkout -q qf; QFID="$(exloom_branch_identity HEAD)"
git merge -q --no-edit "$QFOLD" >/dev/null 2>&1
ok "merging an older commit in does not change the branch's identity" "$(exloom_branch_identity HEAD)" "$QFID"

cd "$WORK" || exit 1

echo
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
echo "All exloom review-gate tests passed."
