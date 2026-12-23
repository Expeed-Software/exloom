#!/usr/bin/env bash
# exloom — config.sh: the one writer of .exloom.yml. Nothing is committed here but by convert --commit.
#   config.sh init | show | set <test_command|headless_approval> <value> | convert [--commit]
set -u
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "config.sh: not in a git repository" >&2; exit 2; }
HERE="${BASH_SOURCE[0]%[/\\]*}"; [[ "$HERE" == "${BASH_SOURCE[0]}" ]] && HERE=.
HERE="$(cd "$HERE" && pwd)" || exit 2
. "$HERE/../hooks/lib.sh" || exit 2
cd "$ROOT" || exit 2
F="$EXLOOM_POLICY_FILE"
TC=""; HA=false

_load() {
  [[ -f "$F" ]] || return 0
  _exloom_cfg_parse "$(cat "$F")" || { printf '%s\n' "$_EXLOOM_CFG_ERR" >&2; exit 1; }
  TC="$(printf '%s' "$_EXLOOM_CFG_OUT" | sed -n 's/^test_command\t//p' | head -1)"
  [[ "$(printf '%s' "$_EXLOOM_CFG_OUT" | sed -n 's/^headless_approval\t//p' | head -1)" == true ]] && HA=true || HA=false
}
_write() {
  local sq="'"
  {
    echo "# exloom's options for this repository. Change them with /exloom-setup; exloom reads the committed file."
    echo "version: 2"; echo
    echo "# The command that proves the tests pass, in single quotes ('' for a quote inside it)."
    if [[ -n "$TC" ]]; then printf "test_command: '%s'\n\n" "${TC//$sq/$sq$sq}"; else printf "# test_command: 'npm test'\n\n"; fi
    echo "# A run with no person present may stand in for the spec approval. Read from the main branch only."
    echo "headless_approval: $HA"
  } > "$F.tmp" || exit 2
  if ! _exloom_cfg_parse "$(cat "$F.tmp")"; then printf '%s\n' "$_EXLOOM_CFG_ERR" >&2; rm -f "$F.tmp"; exit 1; fi
  mv -f "$F.tmp" "$F"
}

case "${1:-}" in
  init) [[ -f "$F" ]] && { echo "config.sh: $F already exists" >&2; exit 0; }; _write; echo "config.sh: wrote $F" ;;
  show) _load; printf 'test_command\t%s\nheadless_approval\t%s\n' "${TC:-(none)}" "$HA"
    for k in ${_EXLOOM_CFG_IGN:-}; do printf 'ignored\t%s\n' "$k"; done ;;
  set)
    _load
    case "${2:-}" in
      test_command) TC="${3:-}" ;;
      headless_approval) [[ "${3:-}" == true || "${3:-}" == false ]] || { echo "config.sh: headless_approval is true or false" >&2; exit 2; }; HA="$3" ;;
      *) echo "config.sh: no option '${2:-}'. Options: test_command headless_approval" >&2; exit 2 ;;
    esac
    _write; echo "config.sh: $2 = ${3:-(unset)}" ;;
  convert)
    old="$(exloom_legacy_options)"; [[ -n "$old" ]] || { echo "config.sh: nothing to convert"; exit 0; }
    tracked=(); while IFS= read -r f; do case "$f" in .claude/exloom-*) git ls-files --error-unmatch -- "$f" >/dev/null 2>&1 && tracked+=( "$f" ) ;; esac; done <<< "$old"
    [[ "$old" == *"(version 1)"* ]] || _load
    [[ -f .claude/exloom-test-command ]] && TC="$(tr -d '\r' < .claude/exloom-test-command | head -1)"
    _write
    while IFS= read -r f; do
      case "$f" in .claude/exloom-*) git rm -q -f --ignore-unmatch -- "$f" 2>/dev/null; rm -f -- "$f"; echo "config.sh: removed $f" ;; esac
    done <<< "$old"
    echo "config.sh: wrote $F; exloom keeps only the test command, and its other checks are fixed"
    if [[ " ${*:2} " == *" --commit "* ]]; then
      git add -- "$F" && git commit -q -m "chore(exloom): move the exloom 6 options into $F" -- "$F" "${tracked[@]}" \
        && echo "config.sh: committed $(git rev-parse --short HEAD)" || { echo "config.sh: could not commit the conversion" >&2; exit 1; }
    fi ;;
  *) echo "usage: config.sh init | show | set <test_command|headless_approval> <value> | convert [--commit]" >&2; exit 2 ;;
esac
