#!/usr/bin/env bash
# exloom — .exloom.yml tests: the two options, the keys exloom no longer reads, and what the
# committed settings of real repositories now require.

set -u
unset EXLOOM_REVIEW_SKIP
export EXLOOM_VERBOSE=1

HERE="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
HOOKS_ABS="$(cd "$HERE/../plugins/exloom/hooks" && pwd)"
CFG="$HOOKS_ABS/../scripts/config.sh"
WORK="$(pwd)"
REG="$(mktemp -d 2>/dev/null || echo "${TMPDIR:-/tmp}/exloom-policy-$$")"
mkdir -p "$REG"
trap 'cd "$WORK"; rm -rf "$REG"' EXIT

PASS=0; FAIL=0
ok() {   # ok <name> <got> <want>
  if [[ "$2" == "$3" ]]; then PASS=$((PASS+1)); echo "  PASS  $1"
  else FAIL=$((FAIL+1)); echo "  FAIL  $1 — got '$2', want '$3'"; fi
}

# shellcheck source=/dev/null
. "$HOOKS_ABS/lib.sh"

polrepo() {   # polrepo <yaml-content>: a repository with it on main, standing on feat/x
  local d="$REG/r$RANDOM"; rm -rf "$d"; mkdir -p "$d"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null
  git config user.email t@e.com; git config user.name t
  mkdir -p .claude src
  printf 'x\n' > src/base.txt
  [[ -n "${1:-}" ]] && printf '%s\n' "$1" > .exloom.yml
  git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
  git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b feat/x
  unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
}
err_of() { exloom_policy_load >/dev/null 2>&1; exloom_policy_error | sed -n '3p' | sed 's/^  //'; }

echo "== the file holds two options =="

polrepo "version: 2
test_command: 'npm test'
headless_approval: true"
ok "both options load" "$(exloom_policy_load && echo ok)" "ok"
ok "the test command is read" "$(exloom_test_command HEAD)" "npm test"
ok "headless_approval is read" "$(exloom_opt headless_approval HEAD)" "true"

polrepo "version: 2
test_command: 'node --test && echo ''it''''s'' # x'"
ok "a command keeps its quotes and its hash sign" "$(exloom_test_command HEAD)" "node --test && echo 'it''s' # x"

echo "== a key exloom no longer reads is ignored, with the lines beneath it =="

polrepo "version: 2
mandatory: true
test_command: './gradlew test'
ci: github
proof:
  enabled: true
  test_select: 'bash sel.sh {tests}'
risk:
  security:
    paths:
      - \"**/identity/**\"
headless_approval: false"
ok "the file still loads" "$(exloom_policy_load && echo ok)" "ok"
ok "...and only the two options come out of it" "$(exloom_opt_all HEAD | cut -f1 | tr '\n' ' ')" "headless_approval test_command version "

echo "== anything else is an error, never a silently ignored line =="

polrepo "version: 2
test_comand: 'npm test'"
ok "an unknown key is named, with the nearest key" "$(err_of)" "unknown configuration key \`test_comand\` — did you mean \`test_command\`?"
polrepo "version: 2
headless_approval: yes"
ok "a switch is true or false" "$(err_of)" "\`headless_approval\` is \`true\` or \`false\`, found \`yes\`"
polrepo "version: 2
test_command: npm test"
ok "a command is in single quotes" "$(err_of | grep -c 'single quotes')" "1"
polrepo "test_command: 'npm test'"
ok "the file says its version" "$(exloom_policy_load >/dev/null 2>&1; exloom_policy_error | grep -c 'version: 2')" "1"
polrepo "version: 2
test_command: 'npm test'
  - 'npm run e2e'"
ok "an option takes nothing beneath it" "$(err_of | grep -c 'nothing beneath it')" "1"
polrepo "version: 2
	test_command: 'npm test'"
ok "a tab is refused" "$(err_of | grep -c 'tabs')" "1"
mkdir -p .claude/reviews/feat; printf '# c\n' > .claude/reviews/feat/x.md
printf "version: 2\ntest_comand: 'x'\n" > .exloom.yml
git add -A >/dev/null 2>&1; git commit -qm cl >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD
ok "an invalid file stops the gate" "$(exloom_gate ".claude/reviews/feat/x.md" HEAD push >/dev/null 2>&1; echo $?)" "2"

echo "== config.sh writes the file =="

polrepo ''
git checkout -q main
bash "$CFG" init >/dev/null 2>&1
ok "init writes a file that loads" "$(_exloom_cfg_parse "$(cat .exloom.yml)" && echo ok)" "ok"
mkdir -p sub/deep; REL="$(python3 -I -c 'import os,sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$CFG" "$PWD/sub/deep")"
ok "it runs by a relative path from a subfolder" "$(cd sub/deep && bash "$REL" set test_command 'npm test' >/dev/null 2>&1; echo $?)$(exloom_test_command disk)" "0npm test"
rmdir sub/deep sub
ok "an uncommitted option is not an option" "$(exloom_test_command HEAD)" ""
ok "a bad value is refused and the file is left alone" "$(bash "$CFG" set headless_approval maybe >/dev/null 2>&1; echo "$?$(exloom_opt headless_approval disk)")" "2false"
ok "a retired option cannot be set" "$(bash "$CFG" set mandatory true >/dev/null 2>&1; echo $?)" "2"
ok "F-001/R-9/AC-2 show prints both options and no ignored key" "$(bash "$CFG" show | cut -f1 | tr '\n' ' ')" "test_command headless_approval "
cp .exloom.yml "$REG/clean.yml"
printf '\nrisk:\n  - api\n  - routes\nproof: off\nrisk:\n  - more\n' >> .exloom.yml
ok "F-001/R-9/AC-1 each ignored key is named once" "$(bash "$CFG" show | sed -n 's/^ignored	//p' | tr '\n' ' ')" "risk proof "
ok "F-001/R-9/AC-1 ...and the options are shown as before" "$(bash "$CFG" show | grep -v '^ignored' | cut -f1 | tr '\n' ' ')$(bash "$CFG" show | sed -n 's/^test_command	//p')" "test_command headless_approval npm test"
cp "$REG/clean.yml" .exloom.yml
ok "F-001/R-17/AC-2 this repository's own file holds no ignored key" "$(cd "$HERE/.." && bash "$CFG" show | grep -c '^ignored')" "0"

echo "== option files from exloom 6 are converted, never read =="

polrepo ''
git checkout -q main
printf 'npm test\n' > .claude/exloom-test-command; : > .claude/exloom-gate.enabled; printf 'sprint\n' > .claude/exloom-lane
git add -A >/dev/null 2>&1; git commit -qm old >/dev/null 2>&1; git update-ref refs/remotes/origin/main HEAD
ok "the old files are named" "$(exloom_legacy_options | grep -c .)" "3"
ok "...and none is read" "$(exloom_test_command HEAD)" ""
ok "/exloom goes to setup" "$(exloom_next_step feat/x)" "setup"
printf 'scratch\n' > unrelated.txt; git add unrelated.txt
bash "$CFG" convert --commit >/dev/null 2>&1
ok "convert commits by itself, asking nothing" "$(git log -1 --format=%s)" "chore(exloom): move the exloom 6 options into .exloom.yml"
ok "...leaving other staged work out of that commit" "$(git show --stat --format= HEAD | grep -c unrelated.txt)$(git status --short | grep -c '^A  unrelated.txt')" "01"
git reset -q unrelated.txt; rm -f unrelated.txt
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "...leaves no old file, and keeps the test command" "$(exloom_legacy_options | grep -c .)$(ls .claude 2>/dev/null | grep -c '^exloom-')|$(exloom_test_command HEAD)" "00|npm test"

echo "== what each real repository's committed settings now require =="

for f in "$HERE"/fixtures/repos/*.exloom.yml; do
  n="$(basename "$f" .exloom.yml)"
  polrepo "$(cat "$f")"
  git checkout -q main; git branch -q -D feat/x; git checkout -q -b feat/x
  mkdir -p src/api .claude/reviews/feat; printf 'class OrderController { void checkAuth() {} }\n' > src/api/OrderController.java
  printf '# c\n' > .claude/reviews/feat/x.md
  git add -A >/dev/null 2>&1; git commit -qm work >/dev/null 2>&1
  unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
  CL=.claude/reviews/feat/x.md; TIP="$(git rev-parse HEAD)"
  ok "$n: its file loads" "$(exloom_policy_load && echo ok)" "ok"
  ok "$n: its test command is kept" "$(exloom_test_command HEAD)" "$(sed -n "s/^test_command: '\(.*\)'$/\1/p" "$f" | sed "s/''/'/g")"
  ok "$n: the branch is checked" "$(exloom_gate_active feat/x && echo yes)" "yes"
  ok "$n: the smoke test runs unless a person skips it" "$(exloom_smoke_wanted "$CL" "$TIP" && echo yes)" "yes"
  ok "$n: the tests must run here, whatever ci said" "$(_exloom_g3 "$CL" "$TIP" | cut -f1,2)" "not met	the pinned test command has not run on this code"
  mkdir -p .claude/reviews/feat/x.verdicts
  printf '{"check":"tests","head":"%s","cmd":"t","cmd_hash":"%s","exit":0,"secs":5,"output":"tests.out","at":"t","left":""}\n' "$TIP" "$(exloom_test_command_id HEAD)" > .claude/reviews/feat/x.verdicts/tests.json
  git add -A >/dev/null 2>&1; git commit -qm rec >/dev/null 2>&1; TIP="$(git rev-parse HEAD)"
  ok "$n: a risky change needs the proof, whatever proof.enabled said" "$(_exloom_g3 "$CL" "$TIP" | cut -f1,3)" "not met	proof"
  ok "$n: and both other reviewers" "$(exloom_required_reviewers "$TIP")" "l1-reviewer adversarial-reviewer security-auditor"
done

cd "$WORK" || exit 1
echo
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
echo "All exloom policy tests passed."
