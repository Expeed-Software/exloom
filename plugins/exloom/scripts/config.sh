#!/usr/bin/env bash
# exloom — config.sh: the one writer of .exloom.yml. Nothing is committed here but by convert --commit.
#   config.sh init | show | convert [--commit]
set -u
ROOT="$(git rev-parse --show-toplevel 2>/dev/null)" || { echo "config.sh: not in a git repository" >&2; exit 2; }
HERE="${BASH_SOURCE[0]%[/\\]*}"; [[ "$HERE" == "${BASH_SOURCE[0]}" ]] && HERE=.
HERE="$(cd "$HERE" && pwd)" || exit 2
. "$HERE/../hooks/lib.sh" || exit 2
cd "$ROOT" || exit 2
F="$EXLOOM_POLICY_FILE"

_load() {
  [[ -f "$F" ]] || return 0
  _exloom_cfg_parse "$(cat "$F")" || { printf '%s\n' "$_EXLOOM_CFG_ERR" >&2; exit 1; }
}
_write() {
  { echo "# This repository uses exloom. exloom reads the committed file."; echo "version: 2"; } > "$F" || exit 2
}

case "${1:-}" in
  init) [[ -f "$F" ]] && { echo "config.sh: $F already exists" >&2; exit 0; }; _write; echo "config.sh: wrote $F" ;;
  show) _load; for k in ${_EXLOOM_CFG_IGN:-}; do printf 'ignored\t%s\n' "$k"; done ;;
  convert)
    old="$(exloom_legacy_options)"; [[ -n "$old" ]] || { echo "config.sh: nothing to convert"; exit 0; }
    tracked=(); while IFS= read -r f; do case "$f" in .claude/exloom-*) git ls-files --error-unmatch -- "$f" >/dev/null 2>&1 && tracked+=( "$f" ) ;; esac; done <<< "$old"
    _write
    while IFS= read -r f; do
      case "$f" in .claude/exloom-*) git rm -q -f --ignore-unmatch -- "$f" 2>/dev/null; rm -f -- "$f"; echo "config.sh: removed $f" ;; esac
    done <<< "$old"
    echo "config.sh: wrote $F; exloom's checks are fixed and it keeps no option"
    if [[ " ${*:2} " == *" --commit "* ]]; then
      git add -- "$F" && git commit -q -m "chore(exloom): move the exloom 6 options into $F" -- "$F" "${tracked[@]}" \
        && echo "config.sh: committed $(git rev-parse --short HEAD)" || { echo "config.sh: could not commit the conversion" >&2; exit 1; }
    fi ;;
  *) echo "usage: config.sh init | show | convert [--commit]" >&2; exit 2 ;;
esac
