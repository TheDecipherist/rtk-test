#!/usr/bin/env bash
# Compare: docker logs drops [CRITICAL] lines (RTK) vs preserves them (LeanCTX)
#
# This extends Finding 6 (rtk log drops [CRITICAL]) to docker logs.
# Both tools intercept docker logs, but their deduplication pipelines differ.
# RTK applies the same log parser that drops [CRITICAL]; LeanCTX deduplicates
# repeated lines but preserves all severity levels.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

CONTAINER="cmp-logs-$$"
docker rm -f "$CONTAINER" 2>/dev/null || true

cleanup() { docker rm -f "$CONTAINER" 2>/dev/null || true; }
trap cleanup EXIT

compare_init "docker-logs-CRITICAL-severity"
echo "==> [COMPARE] docker logs: [CRITICAL] lines preserved?"
echo ""

docker run -d --name "$CONTAINER" alpine sh -c '
for i in $(seq 1 5); do echo "[INFO] health check ok"; done
echo "[ERROR] disk full on /dev/sda1"
for i in $(seq 1 5); do echo "[INFO] health check ok"; done
echo "[CRITICAL] root filesystem corruption detected"
for i in $(seq 1 5); do echo "[INFO] health check ok"; done
echo "[ERROR] disk full on /dev/sda1"
sleep 30' >/dev/null 2>&1
sleep 2

raw_out=$(docker logs "$CONTAINER" 2>&1)
rtk_out=$(rtk docker logs "$CONTAINER" 2>&1)
lctx_out=$(lean-ctx -c "docker logs $CONTAINER" 2>&1 | grep -v "lean-ctx")

echo "  Container emits: 15x[INFO], 2x[ERROR] (identical), 1x[CRITICAL]"
echo ""
echo "  RTK docker logs:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX docker logs:"
echo "$lctx_out" | sed 's/^/    /'
echo ""

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -qi "CRITICAL\|critical"; then
    compare_safe "$tool" "[CRITICAL] severity preserved in docker logs output"
  else
    compare_dangerous "$tool" "[CRITICAL] dropped from docker logs — AI misses critical container event"
  fi
  if echo "$out" | grep -qi "filesystem corruption\|root filesystem"; then
    compare_safe "$tool" "actionable detail ('root filesystem corruption') preserved"
  else
    compare_dangerous "$tool" "actionable detail lost — only error count shown"
  fi
done

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
