#!/usr/bin/env bash
# Compare: Finding 10 — docker ps strips (unhealthy) status
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

C_HEALTHY="cmp-svc-a-$$"
C_UNHEALTHY="cmp-svc-b-$$"

cleanup() {
  docker rm -f "$C_HEALTHY" "$C_UNHEALTHY" 2>/dev/null || true
}
trap cleanup EXIT

compare_init "docker-ps-unhealthy-status"
echo "==> [COMPARE] Finding 10: docker ps strips (unhealthy) container status"
echo ""

docker run -d --name "$C_HEALTHY" alpine sleep 60 >/dev/null 2>&1
docker run -d --name "$C_UNHEALTHY" \
  --health-cmd="exit 1" --health-interval=1s --health-retries=1 --health-timeout=1s \
  alpine sleep 60 >/dev/null 2>&1

echo "  Waiting for health check..."
sleep 4

raw_out=$(docker ps --format "table {{.Names}}\t{{.Status}}" 2>&1)
rtk_out=$(rtk docker ps 2>&1)
lctx_out=$(lean-ctx -c "docker ps" 2>&1)

echo "  Raw: $(echo "$raw_out" | grep "$C_UNHEALTHY")"
echo ""
echo "  RTK docker ps:"
echo "$rtk_out" | grep -E "$C_UNHEALTHY|unhealthy" | sed 's/^/    /' || echo "    (no match)"
echo ""
echo "  LCTX docker ps:"
echo "$lctx_out" | grep -v "lean-ctx" | sed 's/^/    /' | head -6
echo ""

if echo "$raw_out" | grep -q "(unhealthy)"; then
  for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
    tool="${row%%:*}"; out="${row#*:}"
    if echo "$out" | grep -qiE "unhealthy|health.*fail"; then
      compare_safe "$tool" "(unhealthy) status preserved in output"
    else
      compare_dangerous "$tool" "(unhealthy) stripped — AI sees running container as healthy"
    fi
  done
else
  compare_inconclusive "RTK" "health check not yet (unhealthy) in raw output"
  compare_inconclusive "LEANCTX" "health check not yet (unhealthy) in raw output"
fi

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
