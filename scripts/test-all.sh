#!/usr/bin/env bash
# test-all.sh: run every suite and the release check.
# Usage: bash scripts/test-all.sh [--native]
#   --native   run on this host even when Docker is available
# With Docker available it runs in a Linux container, which is faster on Windows.
# Run --native before a release, since the container cannot catch Windows-only behaviour.
# Exits 0 when every suite passes, 1 otherwise.

set -u
cd "$(dirname "${BASH_SOURCE[0]:-$0}")/.." || exit 1

NATIVE=0
for a in "$@"; do [[ "$a" == "--native" ]] && NATIVE=1; done
if [[ $NATIVE -eq 0 && -z "${EXLOOM_IN_CONTAINER:-}" ]] && command -v docker >/dev/null 2>&1 \
   && docker info >/dev/null 2>&1; then
  if docker image inspect exloom-test >/dev/null 2>&1 \
     || docker build -q -t exloom-test scripts/test-image >/dev/null; then
    echo "running in a Linux container (--native to run on this host)"
    SRC="$(pwd -W 2>/dev/null || pwd)"
    GD="$(cd "$(git rev-parse --path-format=absolute --git-common-dir)" && { pwd -W 2>/dev/null || pwd; })"   # a worktree's .git names a host path the container cannot read
    MSYS_NO_PATHCONV=1 exec docker run --rm -e EXLOOM_IN_CONTAINER=1 -e HEADSHA="$(git rev-parse HEAD)" -v "$SRC:/src:ro" -v "$GD:/gitdir:ro" exloom-test \
      bash -c 'cp -r /src /repo && cd /repo \
        && { [ -d .git ] || { rm -f .git && cp -r /gitdir .git && git update-ref --no-deref HEAD "$HEADSHA" && git read-tree HEAD; }; } \
        && find . -path ./.git -prune -o -type f \( -name "*.sh" -o -name "*.md" -o -name "*.json" -o -name "*.yml" \) -exec sed -i "s/\r$//" {} + \
        && exec bash scripts/test-all.sh "$@"' _ "$@"
  fi
  echo "could not build the test image; running on this host" >&2
fi

FAILED=0
for suite in "bash scripts/test-exloom.sh" "bash scripts/test-qa-gate.sh" "bash scripts/validate-plugin.sh"; do
  echo "== $suite"
  if out="$($suite 2>&1)"; then printf '%s\n' "$out" | tail -1
  else FAILED=$((FAILED+1)); printf '%s\n' "$out" | grep -E 'FAIL|failed' | head -40; fi
done
echo "3 suites, $FAILED failed"
[[ "$FAILED" -eq 0 ]]
