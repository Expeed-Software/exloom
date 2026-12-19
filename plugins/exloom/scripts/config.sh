#!/usr/bin/env bash
# exloom — config.sh: the one writer of .exloom.yml. It rewrites the whole file from the values it
# holds, so every option is always visible with its comment. Nothing is committed here.
#   config.sh init | show | set <key> <value> | list <key> [item ...] | convert
set -u
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "config.sh: not in a git repository" >&2; exit 2; }
HERE="${BASH_SOURCE[0]%[/\\]*}"; [[ "$HERE" == "${BASH_SOURCE[0]}" ]] && HERE=.
HERE="$(cd "$HERE" && pwd)" || exit 2
. "$HERE/../hooks/lib.sh" || exit 2
cd "$ROOT" || exit 2
F="$EXLOOM_POLICY_FILE"
SCALARS="mandatory test_command no_tests ci max_rounds smoke_test headless_approval jobs_in_place pr_note proof.enabled proof.test_select proof.test_report proof.mutation_command"
LISTS="protected_branches skip_branches docs doc_types proof.test_patterns proof.not_testable_patterns risk.security.paths risk.risky.paths"
for a in $EXLOOM_POLICY_AGENTS; do LISTS="$LISTS reviewers.require.$a.paths"; done
VALUES=""

_get() { printf '%s' "$VALUES" | awk -F'\t' -v k="$1" '$1==k {sub(/^[^\t]*\t/,""); print}'; }
_put() {   # <key> [value ...]: replace every value of the key
  local k="$1" v; shift
  VALUES="$(printf '%s' "$VALUES" | awk -F'\t' -v k="$k" '$1!=k')"; [[ -n "$VALUES" ]] && VALUES="$VALUES"$'\n'
  for v in "$@"; do [[ -n "$v" ]] && VALUES="${VALUES}${k}	${v}"$'\n'; done
}
_load() {
  VALUES=""; [[ -f "$F" ]] || return 0
  _exloom_cfg_parse "$(cat "$F")" || { printf '%s\n' "$_EXLOOM_CFG_ERR" >&2; exit 1; }
  VALUES="$(printf '%s' "$_EXLOOM_CFG_OUT" | awk -F'\t' '$1!="version"')"; [[ -n "$VALUES" ]] && VALUES="$VALUES"$'\n'
}
_default() { case "$1" in max_rounds) echo 3 ;; pr_note) echo true ;; mandatory|no_tests|smoke_test|headless_approval|jobs_in_place|proof.enabled) echo false ;; esac; }
_quote() {   # <key> <value>: the value as the file writes it
  local sq="'"
  case "$(_exloom_cfg_kind "$1")" in
    command) printf "'%s'" "${2//$sq/$sq$sq}" ;;
    text) printf '"%s"' "$2" ;;
    *) printf '%s' "$2" ;;
  esac
}
_scalar() {   # <indent> <key> <example> <comment ...>
  local ind="$1" k="$2" ex="$3" v name="${2##*.}"; shift 3
  printf '%s# %s\n' "$ind" "$*"
  v="$(_get "$k" | head -1)"; [[ -n "$v" ]] || v="$(_default "$k")"
  if [[ -n "$v" ]]; then printf '%s%s: %s\n\n' "$ind" "$name" "$(_quote "$k" "$v")"; else printf '%s# %s: %s\n\n' "$ind" "$name" "$ex"; fi
}
_list() {   # <indent> <key> <example> <comment ...>
  local ind="$1" k="$2" ex="$3" v name="${2##*.}" items; shift 3
  printf '%s# %s\n' "$ind" "$*"
  items="$(_get "$k")"
  if [[ -n "$items" ]]; then printf '%s%s:\n' "$ind" "$name"; while IFS= read -r v; do printf '%s  - "%s"\n' "$ind" "$v"; done <<< "$items"; echo
  else printf '%s# %s:\n%s#   - "%s"\n\n' "$ind" "$name" "$ind" "$ex"; fi
}
_write() {
  local a
  {
    echo "# exloom's options for this repository. Change them with /exloom-setup; exloom reads the committed file."
    echo "version: 2"; echo
    _scalar "" mandatory "" "Gate every branch without asking, not only the branches where someone chose exloom."
    _scalar "" test_command "'npm test'" "The command that proves the tests pass, in single quotes ('' for a quote inside it)."
    _scalar "" no_tests "" "This repository has no tests to run."
    _scalar "" ci "github" "Where the tests run when not on this machine: github, azure or none."
    _scalar "" max_rounds "" "Fix rounds after a rejected review before a person decides each open finding."
    _scalar "" smoke_test "" "Offer the smoke test as the default at the start of a branch."
    _scalar "" headless_approval "" "A run with no person present may stand in for the spec approval. Read from the main branch only."
    _scalar "" jobs_in_place "" "Run a job in the session's own folder, one at a time, instead of in its own worktree."
    _scalar "" pr_note "" "End a pull request with what exloom checked."
    _list "" protected_branches "release/*" "Branches treated like main, besides main, master, dev and develop."
    _list "" skip_branches "dependabot/*" "Branches exloom never gates."
    _list "" docs "docs/api: *routes/* *Controller.java" "Which code belongs to which reference docs folder. Leave out for the built-in map."
    _list "" doc_types "*.puml" "File types that count as documentation, besides the usual ones."
    echo "# Proving that a test fails without the change. Off unless enabled."
    echo "proof:"
    _scalar "  " proof.enabled "" "Run the proof before the review."
    _scalar "  " proof.test_select "'npm test -- {tests}'" "A command that runs only the named tests; {tests} is replaced."
    _scalar "  " proof.test_report "build/test-results/**" "Where the test runner writes its JUnit report."
    _scalar "  " proof.mutation_command "'npm run mutation'" "A command that exits 0 when a purely additive change is covered."
    _list "  " proof.test_patterns "*/checks/*" "Paths that are tests, besides the usual ones."
    _list "  " proof.not_testable_patterns "*.generated.ts" "Paths no test can notice."
    if [[ -n "$(_get risk.security.paths)$(_get risk.risky.paths)" ]]; then
      echo "# Paths that need a stricter review than exloom's built-in words would give them."
      echo "risk:"
      [[ -n "$(_get risk.security.paths)" ]] && { echo "  security:"; _list "    " risk.security.paths "" "Reviewed by all three reviewers."; }
      [[ -n "$(_get risk.risky.paths)" ]] && { echo "  risky:"; _list "    " risk.risky.paths "" "Reviewed by the L1 and adversarial reviewers."; }
    else
      printf '%s\n' "# Paths that need a stricter review than exloom's built-in words would give them." "# risk:" "#   security:" "#     paths:" '#       - "**/identity/**"' "#   risky:" "#     paths:" '#       - "**/integration/**"' ""
    fi
    for a in $EXLOOM_POLICY_AGENTS; do [[ -n "$(_get "reviewers.require.$a.paths")" ]] && break; a=""; done
    if [[ -n "$a" ]]; then
      echo "# Paths that always get a named reviewer."; echo "reviewers:"; echo "  require:"
      for a in $EXLOOM_POLICY_AGENTS; do
        [[ -n "$(_get "reviewers.require.$a.paths")" ]] && { echo "    $a:"; _list "      " "reviewers.require.$a.paths" "" "Files this reviewer always reads."; }
      done
    fi
  } | awk '{l[NR]=$0} END{n=NR; while(n>0 && l[n]=="") n--; for(i=1;i<=n;i++) print l[i]}' > "$F.tmp" || exit 2
  if ! _exloom_cfg_parse "$(cat "$F.tmp")"; then printf '%s\n' "$_EXLOOM_CFG_ERR" >&2; rm -f "$F.tmp"; exit 1; fi
  mv -f "$F.tmp" "$F"
}
_known() { case " $1 " in *" $2 "*) return 0 ;; esac; return 1; }

case "${1:-}" in
  init) [[ -f "$F" ]] && { echo "config.sh: $F already exists" >&2; exit 0; }; _write; echo "config.sh: wrote $F" ;;
  show)
    _load
    for k in $SCALARS; do v="$(_get "$k" | head -1)"; printf '%s\t%s\t%s\n' "$k" "${v:-$(_default "$k")}" "$([[ -n "$v" ]] && echo set || echo default)"; done
    for k in $LISTS; do v="$(_get "$k" | tr '\n' ' ')"; [[ -n "$v" ]] && printf '%s\t%s\tset\n' "$k" "${v% }"; done; true ;;
  set)
    _known "$SCALARS" "${2:-}" || { echo "config.sh: no option '${2:-}'. Options: $SCALARS" >&2; exit 2; }
    _load; _put "$2" "${3:-}"; _write; echo "config.sh: $2 = ${3:-(unset)}" ;;
  list)
    _known "$LISTS" "${2:-}" || { echo "config.sh: no list '${2:-}'. Lists: $LISTS" >&2; exit 2; }
    _load; k="$2"; shift 2; _put "$k" "$@"; _write; echo "config.sh: $k has $# item(s)" ;;
  convert)
    old="$(exloom_legacy_options)"; [[ -n "$old" ]] || { echo "config.sh: nothing to convert"; exit 0; }
    gone=""; for v in lane strict task-review reviewer-model fast-command; do [[ "$old" == *".claude/exloom-$v"* ]] && gone+="${gone:+, }.claude/exloom-$v"; done
    # An option with no successor changes how the repository is checked: a person accepts that first.
    if [[ " ${*:2} " == *" --commit "* && -n "$gone" && " ${*:2} " != *" --drop-gone "* ]]; then
      echo "config.sh: nothing converted. These options have no successor in exloom 7 and would be dropped: $gone"; exit 3
    fi
    tracked=(); while IFS= read -r f; do case "$f" in .claude/exloom-*) git ls-files --error-unmatch -- "$f" >/dev/null 2>&1 && tracked+=( "$f" ) ;; esac; done <<< "$old"
    if [[ "$old" == *"(version 1)"* ]]; then
      VALUES="$(tr -d '\r' < "$F" | awk '
        /^[ ]*#/ || /^[ ]*$/ {next}
        {ind=match($0,/[^ ]/)-1; d=ind/2; line=substr($0,ind+1)}
        line ~ /^- "/ {v=line; sub(/^- "/,"",v); sub(/"$/,"",v); p=""; for(i=0;i<d;i++) p=p (p==""?"":".") st[i];
          if (p=="risk.tier3.paths") print "risk.security.paths\t" v; else if (p=="risk.tier2.paths") print "risk.risky.paths\t" v; else if (p ~ /^reviewers\.require\./) print p "\t" v; next}
        {k=line; sub(/:.*/,"",k); st[d]=k}')"
      [[ -n "$VALUES" ]] && VALUES="$VALUES"$'\n'
    else _load; fi
    _one() { [[ -f ".claude/exloom-$1" ]] && tr -d '\r' < ".claude/exloom-$1" | head -1; }
    _lines() { [[ -f ".claude/exloom-$1" ]] && tr -d '\r' < ".claude/exloom-$1" | sed -e 's/[[:space:]]*#.*//' -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' | grep -v '^$'; }
    _many() { local k="$1" f="$2" i; local -a it=(); while IFS= read -r i; do it+=( "$i" ); done < <(_lines "$f"); [[ ${#it[@]} -gt 0 ]] && _put "$k" "${it[@]}"; }
    [[ -e .claude/exloom-gate.enabled ]] && _put mandatory true
    [[ -n "$(_one test-command)" ]] && _put test_command "$(_one test-command)"
    [[ -e .claude/exloom-proof.disabled && -z "$(_one test-command)" ]] && _put no_tests true
    [[ -e .claude/exloom-proof.enabled && ! -e .claude/exloom-proof.disabled ]] && _put proof.enabled true
    [[ -e .claude/exloom-smoke.enabled ]] && _put smoke_test true
    v="$(_one max-rounds | tr -cd '0-9')"; [[ -n "$v" && "$v" -ge 1 ]] && _put max_rounds "$v"
    v="$(_one ci | tr -cd 'a-z')"; case "$v" in github|azure|none) _put ci "$v" ;; esac
    [[ "$(_one pr-note | tr -cd 'a-z')" == off ]] && _put pr_note false
    for v in test-select test-report mutation-command; do [[ -n "$(_one "$v")" ]] && _put "proof.${v//-/_}" "$(_one "$v")"; done
    _many protected_branches protected-branches; _many skip_branches skip-branches; _many docs docs; _many doc_types doc-patterns
    _many proof.test_patterns test-patterns; _many proof.not_testable_patterns not-testable-patterns
    _write
    while IFS= read -r f; do
      case "$f" in .claude/exloom-*) git rm -q -f --ignore-unmatch -- "$f" 2>/dev/null; rm -f -- "$f"; echo "config.sh: moved $f into $F" ;; esac
    done <<< "$old"
    for v in lane strict task-review reviewer-model fast-command; do [[ "$old" == *".claude/exloom-$v"* ]] && echo "config.sh: .claude/exloom-$v has no successor; that option is gone"; done
    echo "config.sh: wrote $F"
    if [[ " ${*:2} " == *" --commit "* ]]; then
      git add -- "$F" && git commit -q -m "chore(exloom): move the exloom 6 options into $F" -- "$F" "${tracked[@]}" \
        && echo "config.sh: committed $(git rev-parse --short HEAD)" || { echo "config.sh: could not commit the conversion" >&2; exit 1; }
    fi ;;
  *) echo "usage: config.sh init | show | set <key> <value> | list <key> [item ...] | convert [--commit [--drop-gone]]" >&2; exit 2 ;;
esac
