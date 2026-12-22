#!/usr/bin/env bash
# Runs each task in bench/tasks.tsv through /exloom, a scripted person taking every recommended answer,
# in a private clone of its repository, and records the time and the final status for this plugin tree.
set -u
R="$(cd "$(dirname "$0")/.." && pwd)"; PLUGIN="$R/plugins/exloom"
[[ -z "$(git -C "$R" status --porcelain -- plugins/exloom)" ]] || { echo "bench: commit plugins/exloom first; the record is named by its tree" >&2; exit 1; }
OUT="$R/bench/results/$(git -C "$R" rev-parse HEAD:plugins/exloom).tsv"
PY="${BENCH_PYTHON:-python}"; CLI="${BENCH_CLAUDE:-$(command -v claude)}"
"$PY" -c 'import claude_agent_sdk' 2>/dev/null || { echo "bench: $PY needs claude-agent-sdk: pip install -r bench/requirements.txt" >&2; exit 1; }
W="$(mktemp -d)"; mkdir -p "$R/bench/results"; : > "$OUT.part"
while IFS=$'\t' read -r name src base limit prompt; do
  [[ -z "$name" || "$name" == \#* ]] && continue
  sha="$(git -C "$src" rev-parse -q --verify "$base^{commit}")" || { printf '%s\t-\t0\t%s\tno base %s\n' "$name" "$limit" "$base" >> "$OUT.part"; continue; }
  git clone -q --bare "$src" "$W/$name.git" && git -C "$W/$name.git" branch -f "${base##*/}" "$sha" \
    && git -C "$W/$name.git" symbolic-ref HEAD "refs/heads/${base##*/}" \
    && git clone -q "$W/$name.git" "$W/$name" && git -C "$W/$name" checkout -q -b "bench/$name" || continue
  git -C "$W/$name" config user.name "exloom bench scripted"; git -C "$W/$name" config user.email bench@invalid; : > "$W/$name/.git/exloom-bench"
  printf '/exloom:exloom %s\n' "$prompt" > "$W/$name.prompt"
  t0=$(date +%s)
  "$PY" "$R/bench/person.py" "$W/$name" "$PLUGIN" "$W/$name.prompt" "$W/$name.log" "$CLI" > "$W/$name.err" 2>&1
  st="$(grep -o 'G1 [a-z]*, G2 [a-z]*, G3 [a-z]* · next: [a-z-]*' "$W/$name.log" | tail -1)"
  printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$sha" "$(( $(date +%s) - t0 ))" "$limit" "${st:-no status}" | tee -a "$OUT.part"
done < "$R/bench/tasks.tsv"
mv "$OUT.part" "$OUT"; echo "bench: $OUT; logs in $W"
