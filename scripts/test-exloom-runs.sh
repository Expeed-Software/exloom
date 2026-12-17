#!/usr/bin/env bash
# test-exloom-runs.sh — whole-branch runs through exloom's push gate.
# Each run drives the real recorders and hooks in a throwaway repo and checks the
# next step and the three guarantees. Exits 0 when every case passes.

set -u
unset EXLOOM_REVIEW_SKIP
export EXLOOM_VERBOSE=1
cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." || exit 1
X="$(pwd)/plugins/exloom"
REG="${TMPDIR:-/tmp}/exloom-runs.$$"; mkdir -p "$REG"
trap 'cd /; rm -rf "$REG"' EXIT
. "$X/hooks/lib.sh"
_exloom_managed_settings_path() { printf '%s' "$REG/managed-settings.json"; }

PASS=0; FAIL=0
ok() { if [[ "$2" == "$3" ]]; then echo "  PASS  $1"; PASS=$((PASS+1)); else echo "  FAIL  $1 — got '$2', want '$3'"; FAIL=$((FAIL+1)); fi; }
section() { echo "== $1 =="; }

B=feat/x; CL=.claude/reviews/$B.md; V=.claude/reviews/$B.verdicts
repo() {   # repo <name> [nopin]: a gated repo on feat/x; the test command is pinned on the base unless nopin
  local d="$REG/$1"; rm -rf "$d"; mkdir -p "$d/src" "$d/.claude"; cd "$d" || exit 1
  git init -q -b main . 2>/dev/null; git config user.email t@e.com; git config user.name t
  : > .claude/exloom-gate.enabled; printf 'x\n' > src/base.txt; printf 'exit 0\n' > run-tests.sh
  [[ "${2:-}" == nopin ]] || printf 'bash run-tests.sh\n' > .claude/exloom-test-command
  [[ -z "${PROOF_ON:-}" ]] || : > .claude/exloom-proof.enabled
  git add -A >/dev/null 2>&1; git commit -qm base; git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b $B; mkdir -p "$V"
  printf '# Review: %s\n\n**Base branch:** auto\n**Spec:** none\n**Plan:** none\n' "$B" > "$CL"
  git add -A >/dev/null 2>&1; git commit -qm "chore(review): start"
}
commit() { git add -A >/dev/null 2>&1; git commit -qm "${1:-work}" >/dev/null 2>&1; }
choose() {   # choose <key> <answer>: a person's recorded choice
  printf '{"check":"person-choice","key":"%s","answer":"%s","branch":"%s","asked":"2026-01-01T00:00:00Z","at":"2026-01-01T00:00:05Z"}\n' \
    "$1" "$2" "$(exloom_branch_identity HEAD)" >> "$V/person-input.jsonl"
}
approve_spec() { printf '{"check":"person-input","spec":"%s","branch":"%s","asked":"2026-01-01T00:00:00Z","at":"2026-01-01T00:00:09Z"}\n' \
    "$(exloom_spec_fingerprint "$1")" "$(exloom_branch_identity HEAD)" >> "$V/person-input.jsonl"; }
code() { mkdir -p "$(dirname "$1")"; printf '%s\n' "${2:-new}" >> "$1"; commit "feat: $1"; }
verdict() {   # verdict <agent> <APPROVED|REJECTED> [findings: "SEV<TAB>SCOPE<TAB>cite<TAB>reason" lines] [extra args]
  local f="$REG/.find"; printf '%s' "${3:-}" > "$f"; local a="$1" v="$2"; shift 2; shift 2>/dev/null
  bash "$X/scripts/record-verdict.sh" --agent "$a" --verdict "$v" --round-needed "$([[ $v == APPROVED ]] && echo NO || echo YES)" \
    --head "$(git rev-parse HEAD)" --findings "$f" "$@" >/dev/null 2>&1
}
tests() { bash "$X/scripts/record-tests.sh" >/dev/null 2>&1; }
next() { exloom_next_step $B; }
g() { exloom_guarantees "$CL" "$(exloom_review_tip)" | awk -F'\t' -v g="$1" '$1==g{print $2}'; }
gate() { exloom_gate "$CL" HEAD push >/dev/null 2>&1; echo $?; }
push_hook() { printf '{"tool_name":"Bash","tool_input":{"command":"git push origin %s"}}' "$B" | bash "$X/hooks/block-unverified-push.sh" >/dev/null 2>&1; echo $?; }
ask() {   # ask <question> <answer> [prefilled]: the question dialog, as Claude Code reports it to the hook
  local pre='{}'; [[ "${3:-}" == prefilled ]] && pre="{\"$1\":\"$2\"}"
  printf '{"hook_event_name":"PreToolUse","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"%s"}],"answers":%s}}' "$1" "$pre" | bash "$X/hooks/record-person-input.sh"
  printf '{"hook_event_name":"PostToolUse","tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"%s"}]},"tool_response":{"answers":{"%s":"%s"}}}' "$1" "$1" "$2" | bash "$X/hooks/record-person-input.sh"
}
proof() {   # proof <RESULT>: a proof record at HEAD
  printf '{"check":"change-is-tested","result":"%s","base":"%s","head":"%s","matrix":""}\n' "$1" "${2:-$(exloom_fork_point HEAD)}" "$(git rev-parse HEAD)" >> "$V/proof.json"
}

section "a new feature, start to push"
repo feature
ok "a fresh branch with no work type chosen needs a spec" "$(next)" "spec"
mkdir -p docs; printf -- '---\nstatus: draft\n---\n\nR-1 · event: WHEN x THE SYSTEM SHALL y\n  AC-1 · unit: Given a When b Then c\n' > docs/F-001-x.md
sed -i 's#^\*\*Spec:\*\* none#**Spec:** docs/F-001-x.md#' "$CL"; commit spec
ok "a written spec is reviewed once" "$(next)" "spec-review"
printf '\n## Spec review\n\nnone\n' >> "$CL"; commit "spec review"
ok "then a person approves it" "$(next)" "spec-approval"
ok "G1 is not met before the click" "$(g G1)" "not met"
approve_spec docs/F-001-x.md
ok "after the click the plan is next" "$(next)" "plan"
ok "G1 is met by the click" "$(g G1)" "met"
mkdir -p docs/plans; printf '# plan\n\n### Task 1\ndo it\n' > docs/plans/p.md
sed -i 's#^\*\*Plan:\*\* none#**Plan:** docs/plans/p.md#' "$CL"; commit plan
ok "a plan with an open task is built" "$(next)" "build"
code src/feature.txt; printf '1\n' > .claude/reviews/$B.tasks; commit "task 1 done"
ok "built code is tested before it is reviewed" "$(next)" "tests"
tests; ok "after the tests the review is next" "$(next)" "review"
ok "G3 is met by the recorded run" "$(g G3)" "met"
ok "the push hook blocks an unreviewed branch" "$(commit records; push_hook)" "2"
verdict l1-reviewer APPROVED
ok "an approved review leaves only the push" "$(next)" "push"
commit "chore(review): records"
ok "the gate passes at the committed tip" "$(gate)" "0"
ok "the push hook lets it through" "$(push_hook)" "0"
ok "the summary names the three guarantees" "$(exloom_branch_summary $B | grep -c 'G1 met, G2 met, G3 met')" "1"

section "a smoke check after the review reopens nothing"
printf 'echo smoke-ok\n' > "$REG/outside-smoke.sh"
bash "$X/scripts/record-smoke.sh" -- bash "$REG/outside-smoke.sh" >/dev/null 2>&1
ok "a smoke script outside the repository is recorded" "$(grep -c '"exit":0' "$V/smoke.json")" "1"
ok "its output is kept" "$(cat "$V/smoke.out")" "smoke-ok"
commit "chore(review): smoke"
ok "the branch is still ready to push" "$(next)" "push"
ok "the gate still passes" "$(gate)" "0"

section "a spec changed after approval needs a new click"
printf 'R-2 · event: WHEN p THE SYSTEM SHALL q\n' >> docs/F-001-x.md; commit "spec change"
ok "G1 is not met for the changed spec" "$(g G1)" "not met"
ok "the step is the approval" "$(next)" "spec-approval"
ok "the gate blocks" "$(gate)" "2"

section "a rejected review: fix, verify, then a person decides"
repo fix; choose quick-fix Yes; code src/a.txt; tests
ok "a quick fix goes from code to tests to review with no spec" "$(next)" "review"
F1="$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tnull is dereferenced\n')"
verdict l1-reviewer REJECTED "$F1"
ok "a finding goes to the fixer" "$(next)" "fix"
ok "G2 is not met" "$(g G2)" "not met"
R1="$(git rev-parse HEAD)"; code src/a.txt fix1; tests
ok "changed code is reviewed again" "$(next)" "review"
verdict l1-reviewer REJECTED "$F1" --mode verify --from "$R1"
ok "a second rejection is fixed again" "$(next)" "fix"
R2="$(git rev-parse HEAD)"; code src/a.txt fix2; tests
verdict l1-reviewer REJECTED "$F1" --mode verify --from "$R2"
ok "after the last round the person is asked" "$(next)" "accept"
printf '\n## Rulings\n\n- src/a.txt:1 — PARKED: not a real problem\n- user approved at round cap\n' >> "$CL"; commit "agent-written ruling"
ok "a ruling written into the checklist changes nothing" "$(next)" "accept"
ok "...and the gate still blocks" "$(gate)" "2"
Q="Finding src/a.txt:1 on branch $B?"
ask "$Q" "Accept: not a real problem" prefilled
ok "an answer the agent pre-filled is not recorded" "$(grep -c '"key":"finding"' "$V/person-input.jsonl" 2>/dev/null)" "0"
ask "$Q" "Fix again"
ok "the person's Fix again sends it back to the fixer" "$(next)" "fix"
R3="$(git rev-parse HEAD)"; code src/a.txt fix3; tests
sleep 1; verdict l1-reviewer REJECTED "$F1" --mode verify --from "$R3"
ok "still open after that fix: the person is asked again" "$(next)" "accept"
ask "$Q" "Accept: fix later, with a ticket"
ok "the person's Accept closes the finding" "$(next)" "push"
ok "G2 reads accepted, not met" "$(g G2)" "accepted"
commit "chore(review): records"; ok "the gate passes on the accepted finding" "$(gate)" "0"
verdict l1-reviewer REJECTED
ok "a later rejection with no finding of its own is not covered by that acceptance" "$(g G2)" "not met"
git checkout -q -- "$V" 2>/dev/null; rm -rf "$(exloom_receipt_mirror $B)"; exloom_sync_receipts $B
ok "(the fixture is back at the accepted state)" "$(g G2)" "accepted"
exloom_render_report $B
ok "the report lists the decision" "$(grep -c 'Finding src/a.txt:1: ticket' "$CL")" "1"
ok "the report shows G2 as accepted" "$(grep -c 'The final code was reviewed: accepted' "$CL")" "1"

section "an approval covers the code it saw"
repo cover; choose quick-fix Yes; code src/a.txt; tests; verdict l1-reviewer APPROVED
ok "approved code is ready" "$(next)" "push"
printf 'note\n' > NOTES.md; commit docs
ok "a Markdown-only commit keeps the approval" "$(g G2)" "met"
git checkout -q main; printf 'y\n' > src/other.txt; commit "main moves"; git update-ref refs/remotes/origin/main HEAD
git checkout -q $B; git merge -q --no-edit main >/dev/null 2>&1
ok "merging the base in keeps the approval" "$(g G2)" "met"
code src/a.txt more
ok "a code change after the approval loses it" "$(g G2)" "not met"
ok "...and the tests must run again" "$(g G3)" "not met"

section "a rejection at a commit is not overturned by a second run there"
repo overturn; choose quick-fix Yes; code src/a.txt; tests
verdict l1-reviewer REJECTED "$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tbroken\n')"
verdict l1-reviewer APPROVED
ok "G2 is still not met" "$(g G2)" "not met"

section "a fresh review cannot drop an earlier finding"
repo shop; choose quick-fix Yes; code src/a.txt; tests
verdict l1-reviewer REJECTED "$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tbroken\n')"
printf '// note\n' >> src/a.txt; commit "a comment"; tests
verdict l1-reviewer APPROVED
ok "an approval at a new commit leaves the earlier finding open" "$(g G2)" "not met"
ok "...and it goes to the fixer" "$(next)" "fix"
R="$(git rev-parse HEAD)"; code src/a.txt fixed; tests
verdict l1-reviewer APPROVED "$(printf 'MED\tADDRESSED\tsrc/a.txt:1\tfixed\n')" --mode verify --from "$R"
ok "a verify pass that marks it addressed closes it" "$(g G2)" "met"

section "records removed from the working tree come back, and a commit cannot drop them"
repo mirror; choose quick-fix Yes; code src/a.txt; tests
verdict l1-reviewer REJECTED "$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tbroken\n')"
ok "the rejection sends it to the fixer" "$(next)" "fix"
rm -rf "$V"
ok "deleting the records does not buy a fresh review" "$(next)" "fix"
ok "...the rejection is back" "$(grep -c REJECTED "$V/l1-reviewer.json")" "1"
commit records; git rm -rq "$V"; commit "drop the records"
ok "a commit that removes them is blocked at the push" "$(gate)" "2"

section "tests are recorded for a commit, not for uncommitted work"
repo dirty; choose quick-fix Yes; code src/a.txt; printf 'edit\n' >> src/a.txt
ok "a run over uncommitted changes is refused" "$(bash "$X/scripts/record-tests.sh" >/dev/null 2>&1; echo $?)" "2"
ok "...and records nothing" "$(test -f "$V/tests.json" && echo yes || echo no)" "no"

section "the start questions are recorded from the person's click, recommended or not"
repo start; git commit -q --allow-empty -m start
ask "Quick fix for branch $B?" "No (Recommended)"
ask "Work type for branch $B?" "Bug fix (Recommended)"
ask "Review each task on branch $B?" "Yes"
ok "a recommended option is the same answer" "$(exloom_work_type "$CL" "$(exloom_review_tip)" 0)" "bug fix"
ok "quick fix was answered No" "$(exloom_quick_fix "$CL" "$(exloom_review_tip)" && echo yes || echo no)" "no"
ok "per-task review is on for this branch" "$(exloom_task_review "$CL" "$(exloom_review_tip)" && echo on || echo off)" "on"
repo start2; git commit -q --allow-empty -m start
ok "with no answer and no repository default it is off" "$(exloom_task_review "$CL" "$(exloom_review_tip)" && echo on || echo off)" "off"
ask "Review each task on branch $B?" "Yes" prefilled
ok "an answer the agent pre-filled does not turn it on" "$(exloom_task_review "$CL" "$(exloom_review_tip)" && echo on || echo off)" "off"

section "failing tests block"
repo failing; choose quick-fix Yes; printf 'exit 1\n' > run-tests.sh; code src/a.txt; tests
ok "G3 is not met" "$(g G3)" "not met"
ok "the step is the tests" "$(next)" "tests"
verdict l1-reviewer APPROVED; commit records
ok "an approved review does not make up for failing tests" "$(gate)" "2"

section "a test command pinned on the branch needs a person's yes"
repo pin nopin; choose quick-fix Yes; printf 'bash run-tests.sh\n' > .claude/exloom-test-command; code src/a.txt; tests; verdict l1-reviewer APPROVED
ok "G3 is not met while the command is unconfirmed" "$(g G3)" "not met"
ok "the step asks the person" "$(next)" "spec-approval"
ask "Pin test command \`bash run-tests.sh\` for branch $B?" Yes
ok "after the yes G3 is met" "$(g G3)" "met"
ok "a test command is no reason for a security review" "$(exloom_required_reviewers HEAD)" "l1-reviewer"
printf 'true\n' > .claude/exloom-test-command; commit "swap the command"
ok "a changed command is unconfirmed again" "$(g G3)" "not met"

section "tests owned by CI"
repo ci nopin; git checkout -q main; printf 'github\n' > .claude/exloom-ci; commit ci; git update-ref refs/remotes/origin/main HEAD
git checkout -q $B; git merge -q --no-edit main >/dev/null 2>&1; choose quick-fix Yes; code src/a.txt
ok "G3 is met with no local run" "$(g G3)" "met"

section "risk decides the reviewers"
repo noproof; choose quick-fix Yes; code src/routes/users.js; tests; verdict l1-reviewer APPROVED; verdict adversarial-reviewer APPROVED
ok "a risky change needs no proof where the repository has not asked for one" "$(next)" "push"
ok "...and no smoke test either" "$(exloom_smoke_on && echo on || echo off)" "off"
: > .claude/exloom-smoke.enabled; commit smoke
ok "a committed file switches the smoke test on" "$(exloom_smoke_on && echo on || echo off)" "on"
PROOF_ON=1 repo keepproof; git rm -q .claude/exloom-proof.enabled; commit "proof off"
ok "a branch cannot switch off a proof its base asks for" "$(exloom_proof_on && echo on || echo off)" "on"
PROOF_ON=1 repo risk; choose quick-fix Yes; code src/a.txt
ok "a small change gets one reviewer" "$(exloom_required_reviewers HEAD)" "l1-reviewer"
ok "...and is normal" "$(exloom_risk HEAD)" "normal"
code src/routes/users.js
ok "a route change is risky" "$(exloom_risk HEAD)" "risky"
ok "...and adds the adversarial reviewer" "$(exloom_required_reviewers HEAD)" "l1-reviewer adversarial-reviewer"
code src/AuthService.java
ok "an auth change adds the security auditor" "$(exloom_required_reviewers HEAD)" "l1-reviewer adversarial-reviewer security-auditor"
tests; verdict l1-reviewer APPROVED
ok "the other reviewers are still owed" "$(next)" "review"
verdict adversarial-reviewer APPROVED; verdict security-auditor APPROVED
ok "with all three the review is done" "$(g G2)" "met"

section "a risky change nobody proved needs a person's yes"
ok "with no proof run the step is the proof" "$(next)" "proof"
proof NOT_APPLICABLE
proof NOT_TESTABLE "$(git rev-parse HEAD~1)"
ok "a proof measured from anywhere but the start of the branch does not count" "$(next)" "proof"
proof NOT_APPLICABLE
ok "tests that do not load without the change prove nothing" "$(next)" "accept-unproved"
ok "G3 is not met" "$(g G3)" "not met"
ask "Ship branch $B with no test proved to catch the change?" Yes
ok "the person's yes is recorded as accepted" "$(g G3)" "accepted"
ok "the branch can be pushed" "$(next)" "push"
repo normalproof; choose quick-fix Yes; code src/a.txt; tests; verdict l1-reviewer APPROVED; proof NOT_PROVED
ok "on a normal change an unproved result does not block" "$(next)" "push"

section "documents are not code, and code is not a document because of its name"
doc() { git checkout -q -B d/$RANDOM main; mkdir -p "$(dirname "$1")"; printf 'x\n' > "$1"; commit p; exloom_risk HEAD; }
repo docs
ok "a policy doc under an auth folder is normal" "$(doc src/auth/README.md)" "normal"
ok "a diagram under docs/ is normal" "$(doc docs/auth/flow.svg)" "normal"
ok "code named like a README is still read by the risk rule" "$(doc src/README_auth_tokens.java)" "risky security"
ok "code under docs/ is still read by the risk rule" "$(doc docs/auth/login.js)" "risky security"
ok "an exloom setting is never a document" "$(doc .claude/exloom-notes.md)" "risky security"
git checkout -q $B

section "answers belong to the branch they were given on"
repo ident; choose quick-fix Yes; code src/a.txt
ok "the quick-fix answer counts on the branch it was given on" "$(exloom_quick_fix "$CL" HEAD && echo yes || echo no)" "yes"
cp -r .claude/reviews "$REG/kept"; git checkout -q main; git branch -q -D $B; git checkout -q -b $B
rm -rf .claude/reviews; cp -r "$REG/kept" .claude/reviews; commit "old records on a new branch"
ok "the same answer on a recreated branch does not count" "$(exloom_quick_fix "$CL" HEAD && echo yes || echo no)" "no"

section "branches started on 6.x"
repo inflight; mkdir -p docs; printf -- '---\nstatus: approved\n---\n\nR-1 · event: WHEN x THE SYSTEM SHALL y\n' > docs/F-002-y.md
printf '# Review: %s\n\n**Base branch:** auto\n**Lane:** standard\n**Spec:** docs/F-002-y.md\n**Plan:** docs/F-002-y.md\n**Work type:** new feature\n\n## Spec review\n\nnone\n\n## Rulings\n\n- src/a.txt:1 — PARKED: fine\n' "$B" > "$CL"
commit "6.x checklist"; approve_spec docs/F-002-y.md
ok "an approval recorded by 6.x counts" "$(g G1)" "met"
code src/a.txt; tests; verdict l1-reviewer REJECTED "$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tbroken\n')"
verdict l1-reviewer REJECTED "$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tbroken\n')"
printf '{"agent":"l1-reviewer","key":"final","kind":"review","at":"a"}\n{"agent":"l1-reviewer","key":"final","kind":"verify","at":"b"}\n{"agent":"l1-reviewer","key":"final","kind":"verify","at":"c"}\n' > "$V/dispatches.jsonl"
ok "a 6.x ruling line without a click is asked once" "$(next)" "accept"
git checkout -q main; printf '2\n' > .claude/exloom-min-tier; printf 'sprint\n' > .claude/exloom-lane; commit "6.x settings"; git update-ref refs/remotes/origin/main HEAD
git checkout -q -b feat/y; mkdir -p .claude/reviews/feat; printf '# Review\n\n**Spec:** none\n**Plan:** none\n' > .claude/reviews/feat/y.md; commit start
ok "a committed sprint lane becomes the quick-fix default" "$(exloom_quick_fix .claude/reviews/feat/y.md HEAD && echo yes || echo no)" "yes"
printf 'x\n' >> src/base.txt; commit work
ok "a tier floor no longer skips the gate" "$(printf '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/y"}}' | bash "$X/hooks/block-unverified-push.sh" >/dev/null 2>&1; echo $?)" "2"

section "the headless stand-in covers the spec and the test command, never a finding"
repo headless; mkdir -p docs; printf 'R-1 · event: WHEN x THE SYSTEM SHALL y\n' > docs/F-003-z.md
sed -i 's#^\*\*Spec:\*\* none#**Spec:** docs/F-003-z.md#' "$CL"; printf '\n## Spec review\n\nnone\n' >> "$CL"; commit spec
ok "without the setting a person is needed" "$(next)" "spec-approval"
printf '{"env":{"EXLOOM_HEADLESS_APPROVE":"1"}}' > "$REG/managed-settings.json"
ok "with the managed setting the run carries on" "$(next)" "plan"
ok "G1 reads accepted, not met" "$(g G1)" "accepted"
ok "the stand-in is recorded" "$(grep -c '"what":"spec"' "$V/headless.jsonl")" "1"
sed -i 's#^\*\*Plan:\*\* none#**Plan:** docs/F-003-z.md#' "$CL"; code src/a.txt; tests
for i in 1 2 3; do printf '{"agent":"l1-reviewer","key":"final","kind":"review","at":"%s"}\n' $i >> "$V/dispatches.jsonl"; done
verdict l1-reviewer REJECTED "$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tbroken\n')"
ok "an open finding still waits for a person" "$(next)" "accept"
rm -f "$REG/managed-settings.json"

section "what the authoring session cannot give itself"
pv() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}%s}' "$1" "${2:+,\"agent_type\":\"$2\"}" | bash "$X/hooks/protect-verdicts.sh" >/dev/null 2>&1; echo $?; }
ph() { printf '{"tool_name":"Bash","tool_input":{"command":"%s"}}' "$1" | bash "$X/hooks/block-unverified-push.sh" >/dev/null 2>&1; echo $?; }
repo self; choose quick-fix Yes; code src/a.txt; tests
ok "a test run reaches the mirror at once" "$(ls "$(exloom_receipt_mirror $B)" 2>/dev/null | grep -c '^tests.json$')" "1"
ok "the session cannot run the verdict recorder" "$(pv 'bash /p/scripts/record-verdict.sh --agent l1-reviewer --verdict APPROVED --round-needed NO --head $(git rev-parse HEAD)')" "2"
ok "...in any shape" "$(pv 'cd . && bash /p/scripts/record-verdict.sh --agent l1-reviewer --verdict APPROVED 2>&1')" "2"
ok "a reviewer records its own verdict" "$(pv 'bash /p/scripts/record-verdict.sh --agent l1-reviewer --verdict APPROVED --round-needed NO --findings C:/t/f.txt' exloom:l1-reviewer)" "0"
ok "...but not another reviewer's" "$(pv 'bash /p/scripts/record-verdict.sh --agent security-auditor --verdict APPROVED --round-needed NO' exloom:l1-reviewer)" "2"
ok "...or behind a variable or another program" "$(pv 'S=/p/scripts/record-verdict.sh; python3 -c 1; bash $S --agent l1-reviewer --verdict APPROVED')" "2"
ok "...or through a reader that can execute" "$(pv 'sed -n 1e\\ bash\\ x /p/scripts/record-verdict.sh')" "2"
ok "...or on a second line" "$(pv 'cat /p/scripts/record-verdict.sh\nbash /p/scripts/record-verdict.sh --agent l1-reviewer --verdict APPROVED')" "2"
ok "...or after a heredoc" "$(pv 'cat <<EOF\nx\nEOF\nbash /p/scripts/record-verdict.sh --agent l1-reviewer --verdict APPROVED')" "2"
ok "reading the recorder is not running it" "$(pv 'cat /p/scripts/record-verdict.sh')" "0"
ok "the test recorder runs bare" "$(pv 'bash /p/scripts/record-tests.sh')" "0"
ok "...and not with its tools swapped" "$(pv 'PATH=/tmp/shim:$PATH bash /p/scripts/record-tests.sh')" "2"
ok "a remote branch cannot be made by hand" "$(pv 'git update-ref refs/remotes/origin/develop HEAD')" "2"
ok "...nor by pushing to the repository itself" "$(pv 'git push . HEAD:refs/remotes/origin/develop')" "2"
ok "...nor from standard input" "$(pv 'git update-ref --stdin')" "2"
ok "...nor by writing the ref file" "$(pv 'git rev-parse HEAD > .git/refs/remotes/origin/develop')" "2"
ok "listing remote branches is still allowed" "$(pv 'git for-each-ref refs/remotes/origin')" "0"
ok "...and reading one, with errors discarded" "$(pv 'git rev-parse refs/remotes/origin/main 2>/dev/null')" "0"
ok "...and asking where the remote's HEAD points" "$(pv 'git symbolic-ref refs/remotes/origin/HEAD')" "0"
ok "...and a fetch followed by a log of the remote branch" "$(pv 'git fetch && git log refs/remotes/origin/main..HEAD')" "0"
ok "a fetch that names where remote branches are written is refused" "$(pv "git fetch . '+refs/heads/*:refs/remotes/origin/*'")" "2"
ok "...as is a ref name kept in a variable for a later write" "$(pv 'R=refs/remotes/origin/develop; git update-ref $R HEAD')" "2"
ok "...and a write after moving into the refs folder" "$(pv 'cd .git/refs/remotes/origin; git rev-parse HEAD > develop')" "2"
ok "pointing the remote's HEAD elsewhere is still refused" "$(pv 'git symbolic-ref refs/remotes/origin/HEAD refs/heads/x')" "2"
ok "the test run may be piped to tail" "$(pv 'bash /p/scripts/record-tests.sh 2>&1 | tail -20')" "0"
ok "...and run after a cd" "$(pv 'cd /repo && bash /p/scripts/record-tests.sh')" "0"
ok "...but not with a tool swapped in front" "$(pv 'PATH=/x:$PATH bash /p/scripts/record-tests.sh')" "2"
ok "the recorder may be read" "$(pv 'cat scripts/record-verdict.sh')" "0"
ok "...but not through git diff, which can run a configured program" "$(pv 'git diff -- scripts/record-verdict.sh')" "2"
ok "...and searched for, piped to head" "$(pv 'grep -rn record-verdict scripts | head')" "0"
printf 'github\n' > .claude/exloom-ci; printf '*\n' > .claude/exloom-skip-branches; git add .claude >/dev/null 2>&1
ok "a staged CI setting does not stand in for the tests" "$(exloom_repo_ci HEAD)" ""
ok "a staged skip list does not skip the gate" "$(exloom_is_skip_branch $B 2>/dev/null && echo skipped || echo gated)" "gated"
commit "settings on the branch"
ok "nor do settings the branch commits for itself" "$(exloom_repo_ci HEAD)$(exloom_is_skip_branch $B 2>/dev/null && echo skipped || echo gated)" "gated"
ok "the gate needs all three guarantees, each met or accepted" "$( exloom_guarantees() { printf 'G1\tmet\tx\t\n'; }; gate )" "2"

repo cmdswap; choose quick-fix Yes; code src/a.txt; printf 'true\n' > .claude/exloom-test-command; commit "swap the test command"; tests
ok "a test command changed on the branch needs the person again" "$(g G3)" "not met"
ok "...and a changed policy file gets the security review" "$(printf 'version: 1\n' > .exloom.yml; commit pol; exloom_risk HEAD)" "risky security"

repo samecite; choose quick-fix Yes; code src/a.txt; tests
verdict l1-reviewer REJECTED "$(printf 'HIGH\tIN-SCOPE\tsrc/a.txt:1\tbroken\nLOW\tIN-SCOPE\tsrc/a.txt:1\ta nit on the same line\nHIGH\tIN-SCOPE\tDockerfile:3\truns as root\n')"
ok "a minor note on the same line does not hide a blocking finding" "$(exloom_open_findings "$CL" "$(exloom_review_tip)" | cut -f2 | sort | paste -sd' ' -)" "Dockerfile:3 src/a.txt:1"
ok "...and the review is not met" "$(g G2)" "not met"

repo stage2; choose quick-fix Yes; code src/auth/login.js 'check()'; tests
verdict l1-reviewer APPROVED; verdict adversarial-reviewer APPROVED; verdict security-auditor APPROVED
ok "all three reviewers approved the risky change" "$(g G2)" "met"
code src/plain.txt; tests; verdict l1-reviewer APPROVED
ok "an ordinary change afterwards needs L1 only" "$(g G2)" "met"
code src/auth/login.js 'return true'; tests; verdict l1-reviewer APPROVED
ok "a later change to the risky code needs the security review again" "$(g G2)" "not met"

repo blockcomment; choose quick-fix Yes; printf 'if(!u.admin) throw 1\n' > src/a.js; commit guard; tests; verdict l1-reviewer APPROVED
ok "the reviewed guard is approved" "$(g G2)" "met"
printf '/*\nif(!u.admin) throw 1\n*/\n' > src/a.js; commit "comment it out"
ok "commenting code out after the review is a code change" "$(g G2)" "not met"

repo basefield; choose quick-fix Yes; code src/auth/x.js; git branch side
sed -i 's#^\*\*Base branch:\*\* auto#**Base branch:** side#' "$CL"; code src/more.txt
ok "naming a local branch as the base does not shrink the change" "$(exloom_risk HEAD 2>/dev/null)" "risky security"
git update-ref refs/remotes/origin/$B HEAD~1; sed -i "s#^\*\*Base branch:\*\* side#**Base branch:** origin/$B#" "$CL"; commit "base is my own upstream"
ok "...and neither does naming the branch's own upstream" "$(exloom_risk HEAD 2>/dev/null)" "risky security"

repo pushforms; choose quick-fix Yes; code src/a.txt; git tag t1
ok "the branch itself is blocked while nothing is reviewed" "$(ph "git push origin $B")" "2"
ok "...and so is a tag pushed to it" "$(ph "git push origin t1:refs/heads/$B")" "2"
ok "...and every branch at once" "$(ph 'git push --all origin')" "2"
git checkout -q --detach
ok "...and a detached commit pushed to it" "$(ph "git push origin HEAD:refs/heads/$B")" "2"
git checkout -q main
ok "...and the branch pushed from another checkout" "$(ph "git push origin $B")" "2"
ok "...and main pushed under its name" "$(git merge -q $B >/dev/null 2>&1; ph "git push origin main:$B")" "2"
ok "...and a commit that is no branch pushed to it" "$(ph "git push origin $B~0:refs/heads/$B")" "2"
ok "...and a raw commit id" "$(ph "git push origin $(git rev-parse $B):$B")" "2"
ok "a tag pushed as a tag is not a branch" "$(ph 'git push origin t1')" "0"

section "git settings cannot hide a change from the gate"
repo hide; choose quick-fix Yes; code src/a.js 'let a = 1'; tests; verdict l1-reviewer APPROVED; RV="$(git rev-parse HEAD)"; commit records
ok "reviewed and tested code may be pushed" "$(gate)" "0"
git config diff.external true
code src/a.js 'process.exit(0)'
ok "an external diff program does not blank the change" "$(g G2)" "not met"
git config --unset diff.external
git replace "$RV" "$(git commit-tree "HEAD^{tree}" -p "$RV~1" -m x)" 2>/dev/null
ok "a replaced commit does not stand in for the reviewed one" "$(g G2)" "not met"
git replace -d "$RV" >/dev/null 2>&1
repo hidec; choose quick-fix Yes; code src/a.c 'int a;'; tests; verdict l1-reviewer APPROVED; commit records
code src/a.c '// note \'
ok "a comment line that continues onto the next is code" "$(g G2)" "not met"
repo hidet; choose quick-fix Yes; code src/a.js 'let a = 1'
git update-index --assume-unchanged run-tests.sh; printf 'exit 0\n# swapped\n' > run-tests.sh
bash "$X/scripts/record-tests.sh" >/dev/null 2>&1
ok "a test run is refused while files are hidden from git" "$?" "2"
git update-index --no-assume-unchanged run-tests.sh; git checkout -q -- run-tests.sh
repo hides; choose quick-fix Yes; code src/a.js 'let a = 1'; tests; verdict l1-reviewer APPROVED; commit records
mkdir -p .claude; printf '{"hooks":{}}\n' > .claude/settings.json; commit settings
ok "a Claude settings file added after the review reopens it" "$(g G2)" "not met"

section "a pull request says what was checked"
repo prnote; choose quick-fix Yes; code src/a.txt
ok "nothing is claimed before the gate is met" "$(exloom_pr_note $B)" ""
tests; verdict l1-reviewer APPROVED; commit records
ok "the note names exloom and the three checks" "$(exloom_pr_note $B | head -1 | grep -cE '^Checked with exloom [0-9.]+: quick fix: no spec is needed; the review approved this code; the pinned test command passed at [0-9a-f]{12}\.$')" "1"
ok "...and links the project" "$(exloom_pr_note $B | tail -1)" "https://github.com/Expeed-Software/exloom"
printf 'off\n' > .claude/exloom-pr-note; commit "no note"
ok "a repository can switch it off" "$(exloom_pr_note $B)" ""

section "the approval dialog says where the spec is"
repo specpath; mkdir -p docs; printf 'R-1 a\n' > docs/s.md; sed -i 's#^\*\*Spec:\*\* none#**Spec:** docs/s.md#' "$CL"; commit spec
ok "the person is shown the spec's full path" "$(ask "Approve spec docs/s.md?" Approve | grep -c "\"systemMessage\":\"exloom: the spec to approve is $(git rev-parse --show-toplevel)/docs/s.md\"")" "1"
ok "another question shows nothing" "$(ask "Quick fix for branch $B?" No | wc -c | tr -d ' ')" "0"

section "a worktree left behind by a merged branch is found"
repo wtmain; WTP="$REG/wtmain-w"; rm -rf "$WTP"; git worktree add -q "$WTP" -b feat/w >/dev/null 2>&1
ok "a worktree whose branch is not merged is not listed" "$(exloom_merged_worktrees)" ""
( cd "$WTP" && mkdir -p .claude/reviews/feat && printf '# c\n' > .claude/reviews/feat/w.md && git add -A >/dev/null 2>&1 && git commit -qm w )
ok "...nor while its checklist is only on the branch" "$(exloom_merged_worktrees)" ""
git update-ref refs/remotes/origin/main refs/heads/feat/w
ok "once the main line holds its checklist it is listed with its branch" "$(exloom_merged_worktrees | cut -f2)" "feat/w"
ok "...and a new session is told" "$(printf '{}' | bash "$X/hooks/session-start.sh" | grep -c 'Merged work is still checked out in a worktree')" "1"
git worktree remove "$WTP" >/dev/null 2>&1
ok "nothing is listed once it is removed" "$(exloom_merged_worktrees)" ""

echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]]
