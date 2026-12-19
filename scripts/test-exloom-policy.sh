#!/usr/bin/env bash
# exloom — .exloom.yml repository policy tests.
#
# Split from test-exloom-gate.sh because the glob matcher has to be provable on
# its own. A policy language that looks correct and matches nothing is the worst
# outcome available here: the author writes a Tier 3 rule for their identity
# module, the rule never fires, and nothing anywhere says so.

set -u
unset EXLOOM_REVIEW_SKIP
export EXLOOM_VERBOSE=1

HERE="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" && pwd)"
HOOKS_ABS="$(cd "$HERE/../plugins/exloom/hooks" && pwd)"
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
. "$HOOKS_ABS/policy.sh"

echo "== glob semantics are deterministic, and do not come from the shell =="

m() {   # m <glob> <path> -> match|no
  if exloom_policy_match "$1" "$2"; then printf 'match'; else printf 'no'; fi
}

# The separator rule is the whole game. A `*` that quietly spans `/` turns a
# narrow rule into a broad one and nothing in the output would say so.
ok "**/identity/** matches a nested path"      "$(m '**/identity/**' 'src/identity/TokenService.java')" "match"
ok "**/identity/** matches the directory too"  "$(m '**/identity/**' 'identity/Token.java')"            "match"
ok "**/identity/** matches the bare segment"   "$(m '**/identity/**' 'identity')"                       "match"
ok "identity/** matches at the root"           "$(m 'identity/**' 'identity/Auth.java')"                "match"
ok "identity/** does NOT match nested"         "$(m 'identity/**' 'src/identity/Auth.java')"            "no"
ok "**/auth/** matches a module path"          "$(m '**/auth/**' 'modules/auth/service.java')"          "match"
ok "**/*Secret* matches an infix"              "$(m '**/*Secret*' 'src/FooSecretStore.java')"           "match"
ok "**/*.sql matches an extension"             "$(m '**/*.sql' 'db/migration/V1.sql')"                  "match"
ok "src/*/auth/** matches one segment"         "$(m 'src/*/auth/**' 'src/main/auth/X.java')"            "match"
ok "src/*/auth/** does NOT span separators"    "$(m 'src/*/auth/**' 'src/a/b/auth/X.java')"             "no"

# Case sensitivity is a correctness property: git paths are case-sensitive and
# Windows filesystems often are not, so a case-insensitive matcher would derive
# different tiers for the same repository on different machines.
ok "**/IAM/** does NOT match src/iam (case-sensitive)" "$(m '**/IAM/**' 'src/iam/Auth.java')" "no"
ok "**/iam/** does match src/iam"                      "$(m '**/iam/**' 'src/iam/Auth.java')" "match"

# A dot is a literal, not "any character" — otherwise `**/*.sql` also matches
# `V1xsql`, and a migration rule starts firing on unrelated files.
ok "a dot in the glob is literal" "$(m '**/*.sql' 'db/V1xsql')" "no"
ok "? matches exactly one non-separator" "$(m 'src/?.java' 'src/A.java')" "match"
ok "? does not match a separator"        "$(m 'src/?.java' 'src//.java')" "no"

# A rule that matches nothing is legal and must stay silent rather than error —
# but it must also never match by accident.
ok "an unrelated path does not match" "$(m '**/identity/**' 'src/orders/Order.java')" "no"
ok "a prefix is not a match"          "$(m '**/auth/**' 'src/authoring/Doc.java')"    "no"

echo "== the parser accepts the schema and rejects everything else =="

polrepo() {   # polrepo <yaml-content>
  local d="$REG/r$RANDOM"; rm -rf "$d"; mkdir -p "$d"; cd "$d" || return 1
  git init -q -b main . 2>/dev/null
  git config user.email t@e.com; git config user.name t
  mkdir -p .claude src
  printf 'x\n' > src/base.txt
  [[ -n "${1:-}" ]] && printf '%s\n' "$1" > .exloom.yml
  git add -A >/dev/null 2>&1; git commit -qm base >/dev/null 2>&1
  # A feature branch with a real fork point, because standing on the default
  # branch makes the fork point HEAD itself and every diff empty.
  git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b feat/x
  unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD
}

err_of() {  # err_of -> the first line of the failure detail, or ''
  exloom_policy_load >/dev/null 2>&1
  exloom_policy_error | sed -n '3p' | sed 's/^  //'
}

polrepo 'version: 2

risk:
  security:
    paths:
      - "**/identity/**"
      - "**/iam/**"
  risky:
    paths:
      - "**/integration/**"

reviewers:
  require:
    security-auditor:
      paths:
        - "**/identity/**"'
exloom_policy_load >/dev/null 2>&1
ok "a well-formed policy loads"        "$?" "0"
ok "...with no error"                  "$(exloom_policy_error)" ""
ok "...and a fingerprint"              "$([[ -n "$(exloom_policy_fingerprint)" ]] && echo yes || echo no)" "yes"

ok "security rule fires"   "$(exloom_policy_tier $'src/identity/T.java\n')" "3"
ok "risky rule fires"   "$(exloom_policy_tier $'src/integration/A.java\n')" "2"
ok "no rule, no tier"   "$(exloom_policy_tier $'src/orders/O.java\n')" ""
ok "the highest match wins" \
   "$(exloom_policy_tier $'src/integration/A.java\nsrc/iam/B.java\n')" "3"
ok "the reason names the file, the rule and the source" \
   "$(exloom_policy_tier $'src/identity/T.java\n' >/dev/null; printf '%s' "$_EXLOOM_POL_REASONS" | head -1)" \
   "$(printf 'src/identity/T.java\t**/identity/**\t.exloom.yml:risk.security')"
ok "a repo-required reviewer is reported" \
   "$(exloom_policy_reviewers $'src/identity/T.java\n')" "security-auditor"
ok "...only for files it matches" \
   "$(exloom_policy_reviewers $'src/orders/O.java\n')" ""

# No policy at all is not an error — the built-in rules simply stand alone.
polrepo ''
exloom_policy_load >/dev/null 2>&1
ok "an absent policy is not an error" "$?" "0"
ok "...and contributes no tier"       "$(exloom_policy_tier $'src/identity/T.java\n')" ""

echo "== an unknown key is an error, never a silently ignored line =="

# The failure this exists to stop: the author believes a security rule is in
# force, and a typo meant it never ran.
polrepo 'version: 2
risk:
  secuirty:
    paths:
      - "**/identity/**"'
ok "a misspelled key fails"     "$(err_of | grep -c 'unknown configuration key')" "1"
ok "...and suggests the fix"    "$(err_of | grep -c 'did you mean')" "1"

polrepo 'version: 2
reviewers:
  require:
    securty-auditor:
      paths:
        - "**/identity/**"'
ok "an unknown reviewer fails"  "$(err_of | grep -c 'unknown reviewer')" "1"
ok "...and lists the real ones" "$(err_of >/dev/null; exloom_policy_error | grep -c 'Available reviewers')" "1"

polrepo 'risk:
  security:
    paths:
      - "**/identity/**"'
ok "a missing version fails" "$(err_of >/dev/null; exloom_policy_error | grep -c 'no .version:')" "1"

polrepo 'version: 3
risk:
  security:
    paths:
      - "**/x/**"'
ok "an unsupported version fails" "$(err_of | grep -c 'reads version 2')" "1"
polrepo 'version: 1
risk:
  tier3:
    paths:
      - "**/x/**"'
ok "a version 1 file is sent to setup" "$(err_of | grep -c 'run /exloom-setup to convert')" "1"

echo "== the format stays small: unsupported YAML is rejected, not accommodated =="

polrepo 'version: 2
risk:
  security:
    paths: ["**/identity/**"]'
ok "inline arrays rejected" "$(err_of | grep -c 'inline arrays')" "1"

polrepo 'version: 2
risk:
  security:
    paths:
      - **/identity/**'
ok "unquoted globs rejected" "$(err_of | grep -c 'must be double-quoted')" "1"

polrepo 'version: 2
risk: &base
  security:
    paths:
      - "**/x/**"'
ok "anchors rejected" "$(err_of | grep -c 'anchors')" "1"

polrepo 'version: 2
risk:
  security:
    paths:
      - "**/x/**"   # the identity module'
ok "trailing comments rejected" "$(err_of | grep -c 'whole-line comment')" "1"

polrepo 'version: 2
risk:
   security:
     paths:
       - "**/x/**"'
ok "three-space indent rejected" "$(err_of | grep -c 'two spaces per level')" "1"

polrepo 'version: 2
risk:
  security:
    paths:
      - "$(rm -rf /)"'
ok "a value outside the glob charset is rejected" "$(err_of | grep -c 'is not a glob')" "1"

polrepo 'version: 2
# the identity module carries our tenancy checks
risk:
  security:
    paths:
      - "**/identity/**"'
exloom_policy_load >/dev/null 2>&1
ok "a whole-line comment is fine" "$?" "0"

echo "== repository policy may only escalate =="

# A `risky` rule over a path the built-ins call security must not lower it: there is no key that subtracts.
polrepo 'version: 2
risk:
  risky:
    paths:
      - "**/migrations/**"'
ok "a risky rule reports only risky" \
   "$(exloom_policy_tier $'db/migrations/V1.sql\n')" "2"
mkdir -p db/migrations; printf 'x\n' > db/migrations/V1.sql
git add -A >/dev/null 2>&1; git commit -qm m >/dev/null 2>&1
ok "...and the built-in rules still make a migration risky" \
   "$(. "$HOOKS_ABS/lib.sh" >/dev/null 2>&1; exloom_risk HEAD)" "risky security"

echo "== the repo's vocabulary reaches the derived risk =="

# `identity` is not a word the built-in rules know: without the policy this is a normal change.
polrepo 'version: 2
risk:
  security:
    paths:
      - "**/identity/**"'
mkdir -p src/identity; printf 'x\n' > src/identity/TokenService.java
git add -A >/dev/null 2>&1; git commit -qm id >/dev/null 2>&1
# shellcheck source=/dev/null
. "$HOOKS_ABS/lib.sh" >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "a repo rule raises the risk the built-ins would have given" \
   "$(exloom_risk HEAD)" "risky security"
ok "...and says which file and which rule did it" \
   "$(exloom_risk HEAD >/dev/null; printf '%s' "$_EXLOOM_POL_REASONS" | head -1)" \
   "$(printf 'src/identity/TokenService.java\t**/identity/**\t.exloom.yml:risk.security')"

# A path glob does not turn documentation into code.
polrepo 'version: 2
risk:
  security:
    paths:
      - "**/identity/**"'
mkdir -p src/identity; printf 'x\n' > src/identity/README.md
git add -A >/dev/null 2>&1; git commit -qm doc >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "a docs-only change is still normal under a matching rule" \
   "$(exloom_risk HEAD)" "normal"

polrepo 'version: 2
risk:
  risky:
    paths:
      - "**/migrations/**"'
mkdir -p db/migrations; printf 'x\n' > db/migrations/V1.sql
git add -A >/dev/null 2>&1; git commit -qm m >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "a lower repo rule cannot lower a built-in risk" "$(exloom_risk HEAD)" "risky security"

echo "== repository reviewers are additive =="

polrepo 'version: 2
reviewers:
  require:
    security-auditor:
      paths:
        - "**/identity/**"'
mkdir -p src/identity; printf 'x\n' > src/identity/T.java
git add -A >/dev/null 2>&1; git commit -qm id >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "the repo adds a reviewer the risk did not ask for" "$(exloom_policy_reviewers src/identity/T.java)" "security-auditor"
ok "...and it joins the required set" "$(exloom_required_reviewers HEAD)" "l1-reviewer security-auditor"

echo "== an invalid policy blocks, and never falls back to the built-ins =="

polrepo 'version: 2
risk:
  secuirty:
    paths:
      - "**/identity/**"'
mkdir -p .claude/reviews/feat; printf '**Tier:** 1\n' > .claude/reviews/feat/x.md
git add -A >/dev/null 2>&1; git commit -qm cl >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD
OUT="$(exloom_gate ".claude/reviews/feat/x.md" HEAD "push" 2>&1)"; RC=$?
ok "the gate refuses to run"        "$RC" "2"
ok "...naming the offending key"    "$(printf '%s' "$OUT" | grep -c 'unknown configuration key')" "1"
ok "...and saying it will not guess" \
   "$(printf '%s' "$OUT" | grep -c 'does not fall back')" "1"

echo "== one file holds every option =="

CFG="$HOOKS_ABS/../scripts/config.sh"
polrepo ''
git checkout -q main
bash "$CFG" init >/dev/null 2>&1
ok "init writes a file that loads" "$(_exloom_cfg_parse "$(cat .exloom.yml)" && echo ok)" "ok"
ok "...with every option visible" "$(grep -cE '^(# )?(mandatory|test_command|no_tests|ci|max_rounds|smoke_test|headless_approval|jobs_in_place|pr_note|protected_branches|skip_branches|docs|doc_types|proof):' .exloom.yml)" "14"
ok "an option nobody set has its default" "$(exloom_max_rounds)$(exloom_opt pr_note disk)" "3true"
mkdir -p sub/deep; REL="$(python3 -I -c 'import os,sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$CFG" "$PWD/sub/deep")"
ok "the writer runs by a relative path from a subfolder" "$(cd sub/deep && bash "$REL" set max_rounds 4 >/dev/null 2>&1; echo $?)$(exloom_opt max_rounds disk)" "04"
bash "$CFG" set max_rounds 3 >/dev/null 2>&1; rmdir sub/deep sub
bash "$CFG" set test_command "node --test && echo 'it''s done' # x" >/dev/null 2>&1
ok "a command keeps its quotes and its hash sign" "$(exloom_test_command disk)" "node --test && echo 'it''s done' # x"
ok "an uncommitted option is not an option" "$(exloom_test_command HEAD)" ""
bash "$CFG" set max_rounds 5 >/dev/null 2>&1; bash "$CFG" list protected_branches 'release/*' 'hotfix/*' >/dev/null 2>&1
bash "$CFG" set headless_approval true >/dev/null 2>&1; bash "$CFG" set proof.enabled true >/dev/null 2>&1
git add -A >/dev/null 2>&1; git commit -qm cfg >/dev/null 2>&1; git update-ref refs/remotes/origin/main HEAD
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "a committed option is read" "$(exloom_max_rounds)" "5"
ok "a list keeps every item" "$(exloom_opt protected_branches | tr '\n' ' ')" "release/* hotfix/* "
ok "a listed branch is protected" "$(exloom_is_protected_branch release/1 && echo yes || echo no)" "yes"
ok "a bad value is refused and the file is left alone" "$(bash "$CFG" set max_rounds many >/dev/null 2>&1; echo "$?$(exloom_opt max_rounds disk)")" "15"
ok "an unknown option is refused" "$(bash "$CFG" set lane sprint >/dev/null 2>&1; echo $?)" "2"
ok "show lists what is set" "$(bash "$CFG" show | grep -c "^max_rounds	5	set$")" "1"
git checkout -q -B feat/x main
bash "$CFG" set headless_approval false >/dev/null 2>&1; bash "$CFG" set proof.enabled false >/dev/null 2>&1; bash "$CFG" list protected_branches >/dev/null 2>&1
git add -A >/dev/null 2>&1; git commit -qm weaken >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "a branch cannot switch off the proof its base asks for" "$(exloom_proof_on && echo on || echo off)" "on"
ok "...nor unprotect a branch" "$(exloom_is_protected_branch release/1 && echo yes || echo no)" "yes"
ok "...and changing an option gets the security review" "$(exloom_risk HEAD)" "risky security"
git checkout -q -B feat/x main; printf '# a note\n' >> .exloom.yml; printf 'x\n' > src/n.txt; git add -A >/dev/null 2>&1; git commit -qm note >/dev/null 2>&1
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "a comment in the file is not a changed option" "$(exloom_risk HEAD)" "normal"

echo "== option files from exloom 6 are converted, never read =="

polrepo 'version: 1
risk:
  tier3:
    paths:
      - "**/identity/**"'
git checkout -q main
printf 'npm test\n' > .claude/exloom-test-command; : > .claude/exloom-gate.enabled; : > .claude/exloom-smoke.enabled
printf '# ours\nrelease/*\n' > .claude/exloom-protected-branches; printf '4\n' > .claude/exloom-max-rounds; printf 'sprint\n' > .claude/exloom-lane
git add -A >/dev/null 2>&1; git commit -qm old >/dev/null 2>&1; git update-ref refs/remotes/origin/main HEAD
ok "the old files are named" "$(exloom_legacy_options | grep -c .)" "7"
ok "...and none of them is read" "$(exloom_test_command HEAD)|$(exloom_opt mandatory HEAD 2>/dev/null)|$(exloom_smoke_on HEAD && echo on || echo off)" "||off"
ok "the option file of exloom 6 does not parse, so the gate stays on until it is converted" "$(exloom_gate_active main && echo on || echo off)" "on"
ok "/exloom goes to setup" "$(exloom_next_step feat/x)" "setup"
ok "a push is refused until they are converted" "$(printf '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/x"}}' | bash "$HOOKS_ABS/block-unverified-push.sh" 2>&1 >/dev/null | grep -c 'Run /exloom-setup')" "1"
printf 'scratch\n' > unrelated.txt; git add unrelated.txt
before="$(git rev-parse HEAD)"
bash "$CFG" convert --commit > "$WORK/conv.out" 2>&1; crc=$?
ok "an option with no successor stops the conversion" "$crc|$(grep -c 'would be dropped: .claude/exloom-lane' "$WORK/conv.out")" "3|1"
ok "...and nothing is changed" "$(git rev-parse HEAD | grep -c "$before")|$(ls .claude | grep -c '^exloom-')" "1|6"
bash "$CFG" convert --commit --drop-gone >/dev/null 2>&1
ok "once that is accepted it converts and commits by itself" "$(git log -1 --format=%s)" "chore(exloom): move the exloom 6 options into .exloom.yml"
ok "...leaving other staged work out of that commit" "$(git show --stat --format= HEAD | grep -c unrelated.txt)$(git status --short | grep -c '^A  unrelated.txt')" "01"
git reset -q unrelated.txt; rm -f unrelated.txt
unset _EXLOOM_POL_LOADED _EXLOOM_POL_HEAD _EXLOOM_FP _EXLOOM_FP_TIP
ok "convert leaves no old file" "$(exloom_legacy_options | grep -c .)$(ls .claude | grep -c '^exloom-')" "00"
ok "...and carries each option over" "$(exloom_test_command HEAD)|$(exloom_opt mandatory)|$(exloom_opt smoke_test)|$(exloom_max_rounds)|$(exloom_opt protected_branches)|$(exloom_opt risk.security.paths)" "npm test|true|true|4|release/*|**/identity/**"

cd "$WORK" || exit 1
echo
echo "PASS=$PASS FAIL=$FAIL"
[[ $FAIL -eq 0 ]] || exit 1
echo "All exloom policy tests passed."
