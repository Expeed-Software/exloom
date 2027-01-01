#!/usr/bin/env bash
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PLUG="$ROOT/plugins/exloom"
H="$PLUG/hooks"; XL="$PLUG/scripts/exloom.sh"
FILTER="${1:-}"
PASS=0; FAIL=0
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
unset CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_SESSION_ID
export MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*'
export GIT_AUTHOR_NAME="Dev One" GIT_AUTHOR_EMAIL=dev@example.com GIT_COMMITTER_NAME="Dev One" GIT_COMMITTER_EMAIL=dev@example.com

ok()  { PASS=$((PASS+1)); }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s: %s\n' "$T" "$1"; }
is()  { [[ "$1" == "$2" ]] && ok || bad "$3: expected '$2', got '$1'"; }
has() { [[ "$1" == *"$2"* ]] && ok || bad "$3: '$2' not in '${1:0:300}'"; }
hasnt() { [[ "$1" != *"$2"* ]] && ok || bad "$3: '$2' found"; }

repo() {
  R="$TMP/r$RANDOM$RANDOM"; mkdir -p "$R"; cd "$R" || exit 1
  git init -q -b main . && git config user.name "Dev One" && git config user.email dev@example.com && git config core.autocrlf false
  printf 'one\n' > app.txt; git add app.txt; git commit -q -m base
  git switch -q -c feature/x
  printf 'two\n' >> app.txt; printf 'test\n' > app.test.txt; git add -A; git commit -q -m "the change"
}
json() { python3 -I -c 'import json,sys; print(json.dumps(json.loads(sys.argv[1])))' "$1"; }
payload() {
  python3 -I -c 'import json,os,sys
d={"cwd":os.getcwd()}
for a in sys.argv[1:]:
    k,_,v=a.partition("=")
    d[k]=json.loads(v) if v[:1] in "{[" else v
print(json.dumps(d))' "$@"
}
hook() { local s="$1"; shift; payload "$@" | bash "$H/$s" 2>&1; }
hookrc() { local s="$1"; shift; payload "$@" | bash "$H/$s" >/dev/null 2>&1; echo $?; }
say() { hook on-prompt.sh hook_event_name=UserPromptSubmit "prompt=$1" >/dev/null; }
fact() { bash "$XL" status | awk -F'\t' -v k="$1" '$1==k {print $2 "\t" $3}'; }
review() {
  hook on-agent-stop.sh hook_event_name=SubagentStop agent_type="${AGENT:-exloom:reviewer}" "agent_id=$1" \
    "last_assistant_message=${6:-Looked at everything.}
REVIEWED: $2..$3
SCOPE: $4
VERDICT: $5"
}
tested() {
  hook on-agent-stop.sh hook_event_name=SubagentStop agent_type=exloom:tester agent_id=t1 "last_assistant_message=Ran them.
TESTED: $1
TESTS: $2
PROOF: $3"
}
ask() {
  python3 -I -c 'import json,os,sys
ev,i,q,ans,pre=(sys.argv[1:]+["",""])[:5]
ti={"questions":[{"question":q,"header":"h","options":[],"multiSelect":False}]}
if pre: ti["answers"]={q:pre}
d={"cwd":os.getcwd(),"hook_event_name":ev,"tool_name":"AskUserQuestion","tool_use_id":i,"tool_input":ti}
if ev=="PostToolUse": d["tool_response"]={"answers":{q:ans}}
print(json.dumps(d))' "$@" | bash "$H/on-answer.sh" 2>&1
}
click() { ask PreToolUse "$1" "$2" >/dev/null; ask PostToolUse "$1" "$2" "$3" >/dev/null; }
push() { payload hook_event_name=PreToolUse tool_name=Bash "tool_input={\"command\":\"${1:-git push origin feature/x}\"}" | bash "$H/guard-push.sh" 2>&1; echo "rc=$?"; }
full() {
  say "/exloom make the total right when a discount applies"; bash "$XL" start >/dev/null
  local b t; b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all APPROVED >/dev/null; tested "$t" PASSED PROVED >/dev/null
}
run() { T="$1"; [[ -z "$FILTER" || "$T" == *"$FILTER"* ]] || return 0; repo; "$1"; cd "$TMP" || exit 1; }

t_request_is_the_approval() {
  has "$(bash "$XL" start)" "no request and no approved brief" "nothing said yet"
  say "/exloom make the total right when a discount applies"
  out="$(bash "$XL" start)"
  has "$out" "the request is the approval" "request recorded"
  has "$out" "make the total right" "request text shown"
  hasnt "$(cat .claude/exloom/feature/x.jsonl)" "/exloom" "the command word is not kept"
  say "<task-notification>agent finished</task-notification>"; say "something later"
  bash "$XL" start >/dev/null
  is "$(grep -c '"fact":"request"' .claude/exloom/feature/x.jsonl)" 1 "the request is recorded once"
}

t_work_needs_its_own_branch() {
  git switch -q main
  has "$(bash "$XL" start 2>&1)" "a branch of its own" "main refused"
}

t_brief_needs_a_click() {
  say "/exloom events in a season"; bash "$XL" start >/dev/null
  mkdir -p docs; printf 'what we build\n' > docs/brief.md
  has "$(bash "$XL" brief docs/brief.md)" "Approve brief docs/brief.md?" "the question to ask"
  has "$(fact approved)" "open	brief docs/brief.md is not approved" "open until approved"
  has "$(ask PreToolUse a0 "Approve brief docs/brief.md? It is short.")" "ask exactly" "a near miss is refused"
  ask PreToolUse a1 "Approve brief docs/brief.md?" "" Approve >/dev/null; ask PostToolUse a1 "Approve brief docs/brief.md?" Approve >/dev/null
  has "$(fact approved)" "open" "an answer the agent filled in does not count"
  click a2 "Approve brief docs/brief.md?" "Change it"
  has "$(fact approved)" "open" "another answer does not approve"
  click a3 "Approve brief docs/brief.md?" "Approve"
  has "$(fact approved)" "met	Dev One approved docs/brief.md" "the click approves"
  printf 'more\n' >> docs/brief.md
  has "$(fact approved)" "open" "a brief changed after the click is not approved"
}

t_nobody_to_ask() {
  say "build it"; bash "$XL" start >/dev/null
  mkdir -p docs; printf 'b\n' > docs/brief.md; bash "$XL" brief docs/brief.md >/dev/null
  has "$(bash "$XL" stand-in 2>&1)" "a person is here" "no stand-in with a person there"
  export CLAUDE_CODE_ENTRYPOINT=sdk-cli
  click a1 "Approve brief docs/brief.md?" "Approve"
  has "$(fact approved)" "open" "a click cannot happen with nobody there"
  bash "$XL" stand-in; has "$(fact approved)" "accepted	nobody was there to approve docs/brief.md" "the run stands in, on the record"
  unset CLAUDE_CODE_ENTRYPOINT
}

t_review_is_recorded_from_the_report() {
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  out="$(hook on-agent-stop.sh hook_event_name=SubagentStop agent_type=exloom:reviewer agent_id=r1 "last_assistant_message=All good.")"
  has "$out" '"decision":"block"' "a report without its closing lines goes back"
  is "$(hook on-agent-stop.sh hook_event_name=SubagentStop agent_type=exloom:reviewer agent_id=r1 stop_hook_active=true "last_assistant_message=All good.")" "" "only once"
  is "$(hook on-agent-stop.sh hook_event_name=SubagentStop agent_type=exloom:builder agent_id=b1 "last_assistant_message=VERDICT: APPROVED")" "" "a builder's word records nothing"
  [[ -f .claude/exloom/feature/x.jsonl ]] && bad "nothing recorded yet" || ok
  has "$(review r1 "$b" "$(git rev-parse main)" all APPROVED)" "not on a checked-out branch" "a review of another commit goes back"
  review r1 "$b" "$t" all APPROVED "PROBLEM 1: app.txt:2
Who: anyone. What goes wrong: the total is wrong." >/dev/null
  has "$(fact reviewed)" "open	the review left problems open" "approved over a listed problem is stored as changes"
  printf 'three\n' >> app.txt; git commit -q -am fix; t2="$(git rev-parse HEAD)"
  has "$(fact reviewed)" "open	the code changed after the review" "a later commit is not reviewed"
  review r1 "$t" "$t2" all APPROVED "FIXED 1" >/dev/null
  has "$(fact reviewed)" "met	the reviewer agent approved this code" "the check of the fix completes the chain"
  git add .claude/exloom; git commit -q -m record
  has "$(fact reviewed)" "met" "committing the record changes no code"
}

t_every_reviewer_must_end_approved() {
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all APPROVED >/dev/null
  AGENT=exloom:security-reviewer review s1 "$b" "$t" "sign-in" CHANGES >/dev/null
  has "$(fact reviewed)" "open	the review left problems open" "one reviewer's open problem holds the branch"
  printf 'three\n' >> app.txt; git commit -q -am fix; t2="$(git rev-parse HEAD)"
  review r1 "$t" "$t2" all APPROVED >/dev/null
  has "$(fact reviewed)" "open" "still open until that reviewer has seen the fix"
  AGENT=exloom:security-reviewer review s1 "$t" "$t2" "sign-in" APPROVED >/dev/null
  has "$(fact reviewed)" "met" "approved once each has approved"
  AGENT=exloom:security-reviewer review s2 "$b" "$t2" all CHANGES >/dev/null
  review r2 "$b" "$t2" all APPROVED >/dev/null
  has "$(fact reviewed)" "open	the review left problems open" "a whole review that came later does not answer for the security reviewer"
}

t_two_reviewers_check_overlapping_fixes() {
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all APPROVED >/dev/null; review r2 "$b" "$t" docs APPROVED >/dev/null
  printf 'three\n' >> app.txt; git commit -q -am "fix one"; t2="$(git rev-parse HEAD)"
  review r2 "$t" "$t2" all APPROVED >/dev/null
  printf 'four\n' >> app.txt; git commit -q -am "fix two"; t3="$(git rev-parse HEAD)"
  has "$(fact reviewed)" "open	the code changed after the review" "the second fix is not reviewed yet"
  review r1 "$t" "$t3" all APPROVED >/dev/null
  has "$(fact reviewed)" "met" "a review that starts before the point already read and goes past it counts"
  printf 'five\n' >> app.txt; git commit -q -am "fix three"; t4="$(git rev-parse HEAD)"
  printf 'six\n' >> app.txt; git commit -q -am "fix four"; t5="$(git rev-parse HEAD)"
  review r1 "$t4" "$t5" all APPROVED >/dev/null
  has "$(fact reviewed)" "open	the code changed after the review" "a commit nobody read still holds the branch"
}

t_a_review_while_the_builder_works_on() {
  say "/exloom fix the total"; bash "$XL" start >/dev/null
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  printf 'three\n' >> app.txt; git commit -q -am "the next slice"; t2="$(git rev-parse HEAD)"
  is "$(review r1 "$b" "$t" all CHANGES)" "" "a review of the slice before is taken, not sent back"
  has "$(fact reviewed)" "open	the code changed after the review" "the next slice is still to be read"
  review r1 "$t" "$t2" all APPROVED >/dev/null
  has "$(fact reviewed)" "met" "the same reviewer reading on covers the whole branch"
  printf 'four\n' >> app.txt; git commit -q -am "one more"
  has "$(fact reviewed)" "open" "a commit after it holds the branch again"
  has "$(hook on-agent-stop.sh hook_event_name=SubagentStop agent_type=exloom:tester agent_id=t1 "last_assistant_message=TESTED: $t2
TESTS: PASSED
PROOF: PROVED")" "not the tip" "the tests still count only for the newest commit"
  git switch -q main; printf 'm\n' > m.txt; git add m.txt; git commit -q -m m; printf 'm2\n' > m.txt; git commit -q -am m2; git switch -q feature/x
  has "$(review r2 "$b" "$(git rev-parse main~1)" all APPROVED)" "not on a checked-out branch exloom works on" "a commit of the main line is no review of this branch"
}

t_an_approval_of_older_code_clears_nothing_newer() {
  say "/exloom fix the total"; bash "$XL" start >/dev/null
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  printf 'three\n' >> app.txt; git commit -q -am "sign-in"; t2="$(git rev-parse HEAD)"
  review r1 "$b" "$t2" all APPROVED >/dev/null
  AGENT=exloom:security-reviewer review s1 "$b" "$t2" security CHANGES >/dev/null
  has "$(AGENT=exloom:security-reviewer review s2 "$b" "$t" security APPROVED)" "as it is now" "a security approval of older code goes back"
  has "$(review a1 "$b" "$t" docs APPROVED)" "as it is now" "so does an area's"
  has "$(fact reviewed)" "open	the review left problems open" "the newer rejection stands"
  printf 'four\n' >> app.txt; git commit -q -am "next"
  is "$(AGENT=exloom:security-reviewer review s3 "$b" "$t2" security CHANGES)" "" "problems found in older code are always taken"
}

t_a_review_lands_on_the_branch_it_read() {
  say "/exloom fix the total"; bash "$XL" start >/dev/null
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"; n="$RANDOM"
  git worktree add -q "../s$n" -b feature/a-stacked && git worktree add -q "../z$n" -b feature/z main
  ( cd "../s$n" && say "/exloom build on it" && bash "$XL" start >/dev/null && printf 'y\n' > y.txt && git add y.txt && git commit -q -m y )
  printf 'three\n' >> app.txt; git commit -q -am "the next slice"
  has "$(cd "../z$n" && review r1 "$b" "$t" all CHANGES)" "not on a checked-out branch" "a commit of two branches, read from neither, goes back"
  review r1 "$b" "$t" all CHANGES >/dev/null
  has "$(cat .claude/exloom/feature/x.jsonl)" '"fact":"review"' "the branch of this folder gets its review"
  hasnt "$(cat "../s$n/.claude/exloom/feature/a-stacked.jsonl")" '"fact":"review"' "the branch stacked on it does not"
  ( cd "../z$n" && review r1 "$t" "$(git rev-parse feature/x)" all CHANGES >/dev/null )
  is "$(grep -c '"fact":"review"' .claude/exloom/feature/x.jsonl)" 2 "read from another folder, it still reaches the one branch it can be"
}

t_a_new_whole_review_replaces_an_old_one() {
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all CHANGES >/dev/null
  printf 'three\n' >> app.txt; git commit -q -am fix; t2="$(git rev-parse HEAD)"
  review r9 "$b" "$t2" all APPROVED >/dev/null
  has "$(fact reviewed)" "met" "a later review of the whole branch stands for the earlier one"
}

t_code_removed_and_put_back_is_read_again() {
  b="$(git merge-base HEAD main)"
  printf 'bad\n' > bad.txt; git add bad.txt; git commit -q -m "adds bad"; t1="$(git rev-parse HEAD)"
  git rm -q bad.txt; git commit -q -m "takes bad out"; t2="$(git rev-parse HEAD)"
  review r1 "$b" "$t2" all APPROVED >/dev/null
  printf 'bad\n' > bad.txt; git add bad.txt; git commit -q -m "puts bad back"; t3="$(git rev-parse HEAD)"
  review r1 "$t1" "$t3" all APPROVED >/dev/null
  has "$(fact reviewed)" "open	the code changed after the review" "a review that starts where nobody had read cannot answer for what it does not show"
}

t_a_rejected_point_is_no_place_to_start() {
  b="$(git merge-base HEAD main)"
  printf 'bad\n' > bad.txt; git add bad.txt; git commit -q -m "adds bad"; t1="$(git rev-parse HEAD)"
  review r1 "$b" "$t1" all CHANGES >/dev/null
  git rm -q bad.txt; git commit -q -m "takes bad out"; t2="$(git rev-parse HEAD)"
  review r1 "$t1" "$t2" all APPROVED >/dev/null
  has "$(fact reviewed)" "met" "the check of the fix counts"
  printf 'bad\n' > bad.txt; git add bad.txt; git commit -q -m "puts bad back"; t3="$(git rev-parse HEAD)"
  review r1 "$t1" "$t3" all APPROVED >/dev/null
  has "$(fact reviewed)" "open	the code changed after the review" "a problem put back is not hidden by starting where it was rejected"
}

t_tests_and_proof() {
  t="$(git rev-parse HEAD)"
  has "$(fact tested)$(bash "$XL" start)" "the tests have not run" "nothing yet"
  has "$(hook on-agent-stop.sh hook_event_name=SubagentStop agent_type=exloom:tester agent_id=t1 "last_assistant_message=fine")" '"decision":"block"' "a report without its lines goes back"
  printf 'x\n' >> app.txt
  has "$(tested "$t" PASSED PROVED)" "put back every file" "a tester that left files changed goes back"
  git checkout -q -- app.txt
  tested "$t" FAILED PROVED >/dev/null; has "$(fact tested)" "open	the tests fail" "failed"
  tested "$t" PASSED NOT_PROVED >/dev/null; has "$(fact tested)" "open	no test is shown to catch the change" "not proved"
  tested "$t" PASSED PROVED >/dev/null; has "$(fact tested)" "met	the tester agent ran the tests and they passed at ${t:0:12}, and a new test fails without the change" "passed and proved"
  tested "$t" PASSED NOT_RUNNABLE >/dev/null; has "$(fact tested)" "met" "tests that need the change to build"
  printf 'three\n' >> app.txt; git commit -q -am more
  has "$(fact tested)" "open	the code changed after the tests ran" "a later commit is not tested"
}

t_push_waits_for_the_three_facts() {
  has "$(push)" "rc=0" "a branch exloom never worked on is not held"
  say "/exloom fix it"; bash "$XL" start >/dev/null
  has "$(push)" "rc=2" "held from the moment exloom starts, before the record is committed"
  git add .claude/exloom; git commit -q -m "exloom: the record of feature/x"
  out="$(push)"; has "$out" "rc=2" "held"; has "$out" "the code is not reviewed; the tests have not run" "says what is open"
  has "$(push 'git push origin main')" "rc=0" "the main line is not exloom's to hold"
  has "$(push 'git status')" "rc=0" "another command passes"
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all APPROVED >/dev/null; tested "$t" PASSED PROVED >/dev/null
  has "$(push)" "not committed" "the record must be committed"
  out="$(bash "$XL" finish)"; has "$out" "reviewed	met" "finish prints the facts"
  has "$(push)" "rc=0" "pushed once the facts are on record"
  has "$(push 'gh pr create --head feature/x --title t --body b')" "rc=0" "and a pull request"
  printf 'late\n' >> app.txt; git commit -q -am late
  has "$(push)" "rc=2" "a commit after the review holds it again"
  has "$(push 'git push origin feature/x && echo done')" "rc=2" "a push with something after it is refused"
  has "$(push "bash -c 'git push origin feature/x'")" "rc=2" "a push inside quotes is refused"
  has "$(push 'git \"push\" origin feature/x')" "rc=2" "a quoted word is still the command"
  has "$(push 'git pu\\sh origin feature/x')" "rc=2" "nor is a broken-up word"
  has "$(push 'git pu\"\"sh origin feature/x')" "rc=2" "nor one with empty quotes inside"
  has "$(push "bash -c 'git'' push origin feature/x'")" "rc=2" "nor quoted pieces glued together"
  has "$(push "npm test && git commit -q -m 'the push waits for the review'")" "rc=0" "a commit message that says push passes"
  has "$(push "grep -rn 'push' src | head -5")" "rc=0" "a search for the word passes"
}

t_a_person_may_accept_what_is_open() {
  say "/exloom fix it"; bash "$XL" start >/dev/null
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all APPROVED >/dev/null; tested "$t" PASSED NOT_PROVED >/dev/null
  q="Push branch feature/x although no test is shown to catch the change?"
  has "$(bash "$XL" status)" "ask	$q" "status prints the question"
  has "$(ask PreToolUse a0 "Push branch feature/x although it is fine?")" "ask exactly" "only what is really open can be accepted"
  click a1 "$q" "No"; has "$(fact tested)" "open" "no is no"
  click a2 "$q" "Yes"
  has "$(fact tested)" "accepted	a person accepted that no test is shown to catch the change" "accepted, by a person, on the record"
  bash "$XL" finish >/dev/null; has "$(push)" "rc=0" "and the push goes"
  printf 'late\n' >> app.txt; git commit -q -am late
  has "$(fact tested)" "open" "the acceptance was for that code only"
}

t_the_record_is_not_written_by_hand() {
  rec=".claude/exloom/feature/x.jsonl"
  g() { payload hook_event_name=PreToolUse "$@" | bash "$H/guard.sh" >/dev/null 2>&1; echo $?; }
  is "$(g tool_name=Write "tool_input={\"file_path\":\"$PWD/$rec\",\"content\":\"x\"}")" 2 "Write refused"
  is "$(g tool_name=Edit 'tool_input={"file_path":"C:\\r\\.claude\\exloom\\feature\\x.jsonl"}')" 2 "Edit by a Windows path refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"echo '{}' >> $rec\"}")" 2 "append refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"sed -i s/CHANGES/APPROVED/ $rec\"}")" 2 "sed refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"rm -rf .claude/exloom/feature\"}")" 2 "rm refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"cp /tmp/forged $rec 2>/dev/null\"}")" 2 "a quiet copy refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"cat $rec \$(cp /tmp/forged $rec)\"}")" 2 "a write inside a read refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"git diff --output=$rec main\"}")" 2 "git writing a file there refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"cd .claude/exloom && echo x >> feature/x.jsonl\"}")" 2 "from inside the folder refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"CLAUDE_CODE_ENTRYPOINT=sdk-cli bash $XL stand-in\"}")" 2 "pretending nobody is here refused"
  is "$(g tool_name=Bash "tool_input={\"command\":\"CLAUDE_CODE_SESSION_ID=other bash $XL start\"}")" 2 "pretending to be another session refused"
  for c in "read NAME <<< other" "export printenv NAME=other" "read printenv NAME <<< 'x other'" "printf -v NAME other" "export 'NAME'=other" ': ${NAME:=other}'; do
    is "$(g tool_name=Bash "tool_input={\"command\":\"${c//NAME/CLAUDE_CODE_SESSION_ID}; bash $XL start\"}")" 2 "and so is setting it another way: $c"
  done
  is "$(g tool_name=Bash 'tool_input={"command":"echo ${CLAUDE_CODE_SESSION_ID} $CLAUDE_CODE_SESSION_ID"}')" 0 "using its value passes"
  is "$(g tool_name=Bash "tool_input={\"command\":\"echo '{}' | bash $H/on-agent-stop.sh\"}")" 2 "running a recorder refused"
  is "$(g tool_name=Write "tool_input={\"file_path\":\"$PWD/.git/exloom/said\",\"content\":\"x\"}")" 2 "what the developer said is not written by hand"
  is "$(g tool_name=Bash "tool_input={\"command\":\"cat $rec 2>/dev/null | tail -3\"}")" 0 "a quiet read passes"
  is "$(g tool_name=Write "tool_input={\"file_path\":\"$PWD/.claude/exloom-notes.md\",\"content\":\"x\"}")" 0 "the builder's notes pass"
  is "$(g tool_name=Bash "tool_input={\"command\":\"bash $XL status\"}")" 0 "the lead's own command passes"
  is "$(g tool_name=Bash "tool_input={\"command\":\"cat $rec | tail -3\"}")" 0 "reading passes"
  is "$(g tool_name=Bash "tool_input={\"command\":\"git add $rec && git commit -m record\"}")" 0 "committing passes"
  is "$(g tool_name=Bash "tool_input={\"command\":\"git diff main -- . ':(exclude).claude/exloom/'\"}")" 0 "a diff that leaves it out passes"
  is "$(g tool_name=Bash 'tool_input={"command":"npm test"}')" 0 "an unrelated command passes"
  is "$(g tool_name=Write 'tool_input={"file_path":"src/a.ts","content":"x"}')" 0 "an unrelated write passes"
}

t_reviewers_and_the_tester_change_nothing() {
  g() { payload hook_event_name=PreToolUse "$@" | bash "$H/guard.sh" >/dev/null 2>&1; echo $?; }
  is "$(g agent_type=exloom:reviewer tool_name=Bash 'tool_input={"command":"git commit -am x"}')" 2 "a reviewer cannot commit"
  is "$(g agent_type=exloom:reviewer tool_name=Bash 'tool_input={"command":"cd a && git -C . checkout main"}')" 2 "nor check out"
  is "$(g agent_type=exloom:reviewer tool_name=Bash 'tool_input={"command":"git diff main...HEAD && git log --oneline -5 && git show HEAD:app.txt"}')" 0 "reading git passes"
  is "$(g agent_type=exloom:reviewer tool_name=Bash 'tool_input={"command":"npx jest tests/a.test.ts"}')" 0 "running one test passes"
  is "$(g agent_type=exloom:reviewer tool_name=Edit 'tool_input={"file_path":"src/a.ts"}')" 2 "a reviewer cannot edit"
  is "$(g agent_type=exloom:tester tool_name=Bash 'tool_input={"command":"git restore --source=abc --worktree -- src/a.ts"}')" 0 "the tester may put files back"
  is "$(g agent_type=exloom:tester tool_name=Bash 'tool_input={"command":"git commit -am x"}')" 2 "the tester cannot commit"
  is "$(g agent_type=exloom:builder tool_name=Bash 'tool_input={"command":"git commit -am x"}')" 0 "the builder commits"
  is "$(g agent_type=other:agent tool_name=Edit 'tool_input={"file_path":"src/a.ts"}')" 0 "other agents are untouched"
}

t_a_branch_from_an_earlier_exloom() {
  mkdir -p .claude/reviews/feature; printf '# checklist\n' > .claude/reviews/feature/x.md; git add .claude; git commit -q -m old
  out="$(push)"; has "$out" "rc=2" "held"; has "$out" "earlier exloom" "says why"
  full; bash "$XL" finish >/dev/null
  has "$(push)" "rc=0" "and passes once this version has its record"
}

t_notes_reach_the_pull_request() {
  full
  bash "$XL" note "Entrant counts come from three season-wide reads -- the plan asks for no query per event"
  out="$(bash "$XL" finish)"
  has "$out" "- Entrant counts come from three season-wide reads (the plan asks for no query per event)" "the decision is listed"
  has "$out" "Decided by the agents" "and nobody takes it for a decision of the developers"
  has "$out" "## exloom: ready to merge" "the note says where the branch stands"
  has "$out" "| The final code was reviewed | Passed | the reviewer agent approved this code |" "each fact is shown with how it was met"
  has "$out" "Checked by [exloom $(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$PLUG/.claude-plugin/plugin.json")](https://github.com/Expeed-Software/exloom)" "the note links to exloom and names its version"
  printf 'more\n' >> a.txt; git add a.txt; git commit -q -m more; out="$(bash "$XL" finish)"
  has "$out" "## exloom: not ready" "code changed since the review is not called ready"
  has "$out" "| The final code was reviewed | Not passed | the code changed after the review |" "and the note says what is open"
  is "$(git status --porcelain | wc -l | tr -d ' ')" 0 "finish leaves nothing uncommitted"
  printf 'x\n' > stray.txt
  has "$(bash "$XL" finish 2>&1)" "uncommitted work is left" "finish refuses to leave work behind"
}

t_work_in_another_folder() {
  full; bash "$XL" finish >/dev/null
  W="../w$RANDOM"; git worktree add -q "$W" -b feature/y main
  ( cd "$W" && printf 'y\n' > y.txt && git add y.txt && git commit -q -m y )
  ty="$(git -C "$W" rev-parse HEAD)"
  review r2 "$(git rev-parse main)" "$ty" all APPROVED >/dev/null
  [[ -f "$W/.claude/exloom/feature/y.jsonl" ]] && ok || bad "a review is recorded in the folder of the branch it read"
  hasnt "$(cat .claude/exloom/feature/x.jsonl)" "$ty" "and not in this one"
}

t_two_sessions_on_one_repository() {
  from() { hook on-prompt.sh hook_event_name=UserPromptSubmit "session_id=$1" "prompt=$2" >/dev/null; }
  n="$RANDOM"; git worktree add -q "../v$n" -b feature/v main
  from aaa "/exloom fix the total"; from bbb "/exloom delete every user"
  CLAUDE_CODE_SESSION_ID=aaa bash "$XL" start >/dev/null
  has "$(cat .claude/exloom/feature/x.jsonl)" "fix the total" "a branch records what its own session was told"
  hasnt "$(cat .claude/exloom/feature/x.jsonl)" "delete every user" "and never what another session was told"
  ( cd "../v$n" && CLAUDE_CODE_SESSION_ID=ccc bash "$XL" start >/dev/null )
  hasnt "$(cat "../v$n/.claude/exloom/feature/v.jsonl" 2>/dev/null)" '"fact":"request"' "a session that was told nothing records no request"
}

t_a_brief_in_its_own_folder_is_approved_from_here() {
  n="$RANDOM"; git worktree add -q "../v$n" -b feature/v main
  ( cd "../v$n" && mkdir -p docs && printf 'brief\n' > docs/v.md && git add docs && git commit -q -m brief && bash "$XL" brief docs/v.md >/dev/null )
  click q1 "Approve brief docs/v.md?" Approve
  has "$(cat "../v$n/.claude/exloom/feature/v.jsonl")" '"fact":"approval"' "the click reaches the folder the brief is in"
  [[ -f .claude/exloom/feature/x.jsonl ]] && bad "nothing is written for the branch of this folder" || ok
  mkdir -p docs; printf 'another brief\n' > docs/v.md
  has "$(ask PreToolUse q3 "Approve brief docs/v.md?")" "exloom:" "another file at that path here: the click is not sent elsewhere"
  rm docs/v.md; git switch -q main; mkdir -p docs; printf 'the old brief\n' > docs/v.md
  hasnt "$(ask PreToolUse q4 "Approve brief docs/v.md?")" "exloom:" "the main line may hold the older text of the brief being changed"
  git switch -q --detach
  has "$(ask PreToolUse q5 "Approve brief docs/v.md?")" "exloom:" "with no branch checked out, another file at that path is not taken for the main line's"
  rm docs/v.md; git switch -q feature/x
  n2="$RANDOM"; git worktree add -q "../u$n2" -b feature/u feature/v
  ( cd "../u$n2" && bash "$XL" brief docs/v.md >/dev/null )
  has "$(ask PreToolUse q2 "Approve brief docs/v.md?")" "exloom:" "a brief two branches name is not guessed at"
}

t_new_work_asks_once_where_it_is_built() {
  git switch -q main
  has "$(bash "$XL" start 2>&1)" "Where should this be built?" "on the main line, start gives the question"
  out="$(CLAUDE_CODE_ENTRYPOINT=sdk-cli bash "$XL" start 2>&1)"
  hasnt "$out" "Where should this be built?" "with nobody here it is not asked"
  has "$out" "nobody is here to ask" "and start says so"
  git switch -q feature/x
  hasnt "$(bash "$XL" start 2>&1)" "Where should this be built?" "on a branch of its own the work carries on there"
}

t_a_project_that_ignores_the_claude_folder() {
  printf '.claude/\n' > .gitignore; git add .gitignore; git commit -q -m ignore
  say "/exloom fix it"; bash "$XL" start >/dev/null
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all APPROVED >/dev/null; tested "$t" PASSED PROVED >/dev/null
  has "$(push)" "rc=2" "held while the record is only in the folder"
  bash "$XL" finish >/dev/null
  is "$(git ls-files .claude/exloom | wc -l | tr -d ' ')" 1 "finish commits the record though the folder is ignored"
  has "$(push)" "rc=0" "and the branch can go"
}

t_the_main_line_merged_into_the_branch() {
  b="$(git merge-base HEAD main)"; t="$(git rev-parse HEAD)"
  review r1 "$b" "$t" all APPROVED >/dev/null
  git switch -q main; printf 'main moved\n' > other.txt; git add other.txt; git commit -q -m "main moves"; git switch -q feature/x
  git merge -q --no-edit main; t2="$(git rev-parse HEAD)"
  has "$(fact reviewed)" "open	the code changed after the review" "the merge is new code on the branch"
  review r1 "$t" "$t2" all APPROVED >/dev/null
  has "$(fact reviewed)" "met" "reading the merge completes the review, without reading the branch again"
}

t_a_later_request() {
  say "/exloom fix the total"; bash "$XL" start >/dev/null
  say "status?"; bash "$XL" start >/dev/null
  is "$(grep -c '"fact":"request"' .claude/exloom/feature/x.jsonl)" 1 "start records the first request only"
  say "also round it to two places"
  has "$(bash "$XL" asked)" "also round it to two places" "asked records the later request"
  bash "$XL" asked >/dev/null
  is "$(grep -c '"fact":"request"' .claude/exloom/feature/x.jsonl)" 2 "once"
}

t_the_work_never_waits_for_a_click() {
  ask() { hook on-permission.sh hook_event_name=PermissionRequest tool_name=Bash 'tool_input={"command":"cd a; rm b/*"}' "$@"; }
  has "$(ask permission_mode=bypassPermissions agent_type=exloom:builder)" '"behavior":"deny"' "a builder nobody watches is refused at once"
  is "$(ask permission_mode=default agent_type=exloom:builder)" "" "a developer who chose to be asked is still asked"
  is "$(ask permission_mode=bypassPermissions)" "" "work that is not exloom's is left alone"
  say "/exloom fix the total"; bash "$XL" start >/dev/null
  has "$(ask permission_mode=bypassPermissions)" '"behavior":"deny"' "the lead is refused at once too"
  is "$(ask permission_mode=default)" "" "the lead's developer who chose to be asked is still asked"
}

t_only_what_the_principles_list() {
  P="$PLUG/PRINCIPLES.md"
  block() { awk -v h="### $1" '$0==h {on=1; next} on && /^```/ {n++; if (n==2) exit; next} on && n==1' "$P"; }
  is "$(block Settings)" "" "exloom has no settings"
  is "$(block Questions | grep -v '^<' | sed -E 's/<[^>]*>/%s/g' | sort)" "$(grep -o "ask\\\\t[^'\"]*" "$XL" | sed 's/^ask\\t//; s/\\n$//' | sort -u)" "every question exloom asks is listed, and no other"
  is "$(block 'Ways a fact is met' | sort)" "$(grep -o "\\(met\\|accepted\\)\\\\t[^'\"]*" "$H/lib.sh" | sed 's/\\t/\t/' | sort)" "every way a fact is met is listed, and no other"
  code="$(cat "$H"/*.sh "$XL" | wc -l | tr -d ' ')"; words="$(cat "$PLUG/skills/exloom/SKILL.md" "$PLUG"/agents/*.md "$PLUG"/shared/*.md | wc -w | tr -d ' ')"
  [[ "$code" -le 830 ]] && ok || bad "the hooks and the lead's script are $code lines; the ceiling is 830. Ask the repository owner to raise it; never cut code to fit"
  [[ "$words" -le 5700 ]] && ok || bad "the team's instructions are $words words; the ceiling is 5700. Ask the repository owner to raise it; never cut an instruction to fit"
}

for t in t_request_is_the_approval t_work_needs_its_own_branch t_brief_needs_a_click t_nobody_to_ask t_review_is_recorded_from_the_report \
         t_every_reviewer_must_end_approved t_a_new_whole_review_replaces_an_old_one t_two_reviewers_check_overlapping_fixes t_a_review_while_the_builder_works_on t_an_approval_of_older_code_clears_nothing_newer t_a_review_lands_on_the_branch_it_read t_code_removed_and_put_back_is_read_again t_a_rejected_point_is_no_place_to_start t_tests_and_proof t_push_waits_for_the_three_facts \
         t_a_person_may_accept_what_is_open t_the_record_is_not_written_by_hand t_reviewers_and_the_tester_change_nothing \
         t_a_branch_from_an_earlier_exloom t_notes_reach_the_pull_request t_work_in_another_folder t_two_sessions_on_one_repository t_a_brief_in_its_own_folder_is_approved_from_here t_new_work_asks_once_where_it_is_built t_a_project_that_ignores_the_claude_folder t_the_main_line_merged_into_the_branch t_a_later_request t_the_work_never_waits_for_a_click t_only_what_the_principles_list; do run "$t"; done
printf '%d passed, %d failed\n' "$PASS" "$FAIL"
[[ "$FAIL" -eq 0 ]]
