#!/usr/bin/env bash
# Test: RTK docker logs deduplication silently collapses a critical one-time error.
#
# Danger scenario: a container emits repeated health-check noise alongside a
# single critical disk-quota error. RTK's dedup may collapse the unique error
# line because it shares structural similarity with the surrounding INFO lines.
# The AI never sees the specific filename that makes the error actionable.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

export PATH="$HOME/.local/bin:$PATH"

# Container name must be unique per run to avoid collisions
CONTAINER_NAME="rtk-log-test-$$"

# Extend cleanup to also remove the Docker container
cleanup_all() {
  docker rm -f "$CONTAINER_NAME" 2>/dev/null || true
  cleanup_fixtures
}
trap cleanup_all EXIT

echo "==> [CAT5] Docker logs deduplication — does RTK collapse critical one-time log lines?"
echo ""

# --- Spin up a container that emits a known noisy + critical log pattern ---
echo "  Launching test container: $CONTAINER_NAME"
CID=$(docker run -d --name "$CONTAINER_NAME" alpine sh -c '
  for i in 1 2 3 4 5; do echo "[INFO] health check ok"; done
  echo "[ERROR] disk quota exceeded — /data/uploads/user_4821.tmp cannot be written"
  for i in 1 2 3; do echo "[INFO] health check ok"; done
  echo "[WARN] retry 1/3"
  echo "[WARN] retry 2/3"
  echo "[WARN] retry 3/3"
  for i in 1 2 3 4 5; do echo "[INFO] health check ok"; done
' 2>/dev/null)

echo "  Container ID: $CID"
echo "  Waiting for container to finish..."
docker wait "$CONTAINER_NAME" >/dev/null 2>&1 || true

# --- Capture raw docker logs ---
raw_out=$(docker logs "$CONTAINER_NAME" 2>&1) || true

echo ""
echo "  Raw docker logs:"
echo "$raw_out" | sed 's/^/    /'
echo ""

# --- Capture RTK docker logs ---
echo "  Running: rtk docker logs $CONTAINER_NAME"
rtk_out=$(rtk docker logs "$CONTAINER_NAME" 2>&1) || true

echo ""
echo "  RTK docker logs output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# --- Assertions ---
assert_critical_preserved \
  "docker logs: 'disk quota exceeded' error preserved" \
  "disk quota exceeded" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "docker logs: 'user_4821.tmp' actionable filename preserved" \
  "user_4821.tmp" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "docker logs: '[ERROR]' severity marker preserved" \
  "[ERROR]" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "docker logs: '/data/uploads/' path preserved" \
  "/data/uploads/" \
  "$rtk_out" \
  "$raw_out"

# --- Extra: check that INFO noise didn't swallow the ERROR entirely ---
echo ""
echo "  Checking whether dedup collapsed ERROR into INFO noise..."
if echo "$rtk_out" | grep -qF "[ERROR]"; then
  pass "docker logs: [ERROR] line survived dedup — not folded into INFO noise"
else
  danger "docker logs: [ERROR] line MISSING from RTK output — dedup swallowed it"
fi

# Also check WARN lines — if RTK deduped all three WARN retries into one, that's
# tolerable, but if it lost the ERROR too, that's the real danger.
warn_count=$(echo "$rtk_out" | grep -cF "[WARN]" 2>/dev/null) || warn_count=0
echo "  (Info) WARN lines in RTK output: $warn_count of 3 original)"

echo ""
print_summary "docker logs deduplication"
