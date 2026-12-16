#!/usr/bin/env bash
# exloom — UserPromptSubmit and PostToolUse(AskUserQuestion) hook. Records when a person spoke, never
# what they said, so the push gate can tell an approval given after the spec existed from an
# instruction given before it. Never blocks; always exits 0.
set -u
IN=""
if [[ -p /dev/stdin || ! -t 0 ]]; then IFS= read -r -d '' IN || true; fi
top="$(git rev-parse --show-toplevel 2>/dev/null)" || exit 0
cd "$top" 2>/dev/null || exit 0
b="$(git rev-parse --abbrev-ref HEAD 2>/dev/null)" || exit 0
[[ -f ".claude/reviews/$b.md" ]] || exit 0
v=".claude/reviews/$b.verdicts"
mkdir -p "$v" 2>/dev/null || exit 0
printf '{"check":"person-input","at":"%s"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" >> "$v/person-input.jsonl" 2>/dev/null
exit 0
