#!/usr/bin/env bash
# Runs each task in bench/tasks.tsv through /exloom, a scripted person taking every recommended answer
# in a throwaway clone, and records the agents it started, the time and the final status for this plugin tree.
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"; PLUGIN="$R/plugins/exloom"
[[ -z "$(git -C "$R" status --porcelain -- plugins/exloom)" ]] || { echo "bench: commit plugins/exloom first; the record is named by its tree" >&2; exit 1; }
OUT="$R/bench/results/$(git -C "$R" rev-parse HEAD:plugins/exloom).tsv"
PY="${BENCH_PYTHON:-python}"; CLI="${BENCH_CLAUDE:-$(command -v claude)}"
"$PY" -c 'import claude_agent_sdk' 2>/dev/null || { echo "bench: $PY needs claude-agent-sdk: pip install -r bench/requirements.txt" >&2; exit 1; }
L="$(mktemp -d)"; mkdir -p "$R/bench/results"; : > "$OUT.part"
git -C "$R" archive HEAD plugins/exloom | tar -x -C "$L" && PLUGIN="$L/plugins/exloom"   # a session under test cannot edit the code being measured
while IFS=$'\t' read -r name src base most prompt || [[ -n "$name" ]]; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  printf '/exloom:exloom %s\n' "$prompt" > "$L/$name.prompt"
  t0=$(date +%s)
  "$PY" "$R/bench/person.py" "$src" "$base" "$name" "$PLUGIN" "$L/$name.prompt" "$L/$name.log" "$CLI" > "$L/$name.out" 2> "$L/$name.err"
  cwd="$(head -1 "$L/$name.out" | cut -d' ' -f2-)"   # the branch's own record, not what the session said
  st="$( (cd "$cwd" && . "$PLUGIN/hooks/lib.sh" && exloom_status_line "bench/$name") 2>/dev/null | grep -o 'G1 [a-z]*, G2 [a-z]*, G3 [a-z]* · next: [a-z-]*' | tail -1)"
  w="$(grep -o '^agents=[0-9]* asking=[0-9]* suites=[0-9]*' "$L/$name.out" | tail -1)"; a="${w#agents=}"; a="${a%% *}"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$(head -1 "$L/$name.out" | cut -d' ' -f1)" "$(( $(date +%s) - t0 ))s" "${a:-0}" "$most" "${st:-no status}" "$w" | tee -a "$OUT.part"
done < "$R/bench/tasks.tsv"
mv "$OUT.part" "$OUT"; echo "bench: $OUT; logs in $L"
