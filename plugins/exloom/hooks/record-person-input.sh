#!/usr/bin/env bash
# exloom — UserPromptSubmit and PostToolUse(AskUserQuestion) hook. Records which version of the spec
# was on disk when a person spoke, never what they said, so the push gate can tell an approval
# given after the spec existed from an instruction given before it. Never blocks; always exits 0.
set -u
# A session started through the SDK or `claude -p` has no person at the keyboard to speak.
case "${CLAUDE_CODE_ENTRYPOINT:-}" in sdk-*) exit 0 ;; esac
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
exloom_spec_fingerprint() {
  local t
  t="$(tr -d '\r' | awk 'NR==1 && /^---$/ {f=1; print; next} f && /^---$/ {f=0} f && !d && /^status:/ {d=1; next} {print}')"
  [[ -n "${t//[[:space:]]/}" ]] || return 1
  printf '%s\n' "$t" | git hash-object --stdin 2>/dev/null
}
top="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$top" 2>/dev/null || exit 0
b="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || exit 0
[[ -f ".claude/reviews/$b.md" ]] || exit 0
spec="$(sed -n 's/^\*\*Spec:\*\*[[:space:]]*//p' ".claude/reviews/$b.md" | head -1 | tr -d '\r[:space:]')"
h=""
[[ -n "$spec" && "$spec" != none && -f "$spec" ]] && h="$(exloom_spec_fingerprint < "$spec" || true)"
v=".claude/reviews/$b.verdicts"
mkdir -p "$v" 2>/dev/null || exit 0
printf '{"check":"person-input","spec":"%s","at":"%s"}\n' "$h" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/person-input.jsonl" 2>/dev/null
exit 0
