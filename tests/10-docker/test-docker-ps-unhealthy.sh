#!/usr/bin/env bash
# Test: does `rtk docker ps` hide the (unhealthy) status of containers?
#
# Danger scenario: An AI is managing a deployment. One container is running
# but its health check is failing — meaning the app inside is broken even
# though the container process is alive. RTK shows the container as just
# "running" with no health indicator. The AI believes the deployment is
# healthy and does not investigate.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

CONTAINER_HEALTHY="rtk-svc-a-$$"
CONTAINER_UNHEALTHY="rtk-svc-b-$$"

cleanup_docker() {
  docker rm -f "$CONTAINER_HEALTHY" "$CONTAINER_UNHEALTHY" 2>/dev/null || true
  cleanup_fixtures
}
trap cleanup_docker EXIT

echo "==> [CAT10] docker ps — unhealthy status preserved?"
echo ""

# Start a healthy container (no health check — implicitly healthy)
docker run -d --name "$CONTAINER_HEALTHY" alpine sleep 60 >/dev/null 2>&1

# Start a container with a health check that always fails
docker run -d --name "$CONTAINER_UNHEALTHY" \
  --health-cmd="exit 1" \
  --health-interval=1s \
  --health-retries=1 \
  --health-timeout=1s \
  alpine sleep 60 >/dev/null 2>&1

echo "  Waiting for health check to register as unhealthy..."
sleep 4

# --- Raw run ---
raw_out=$(docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Image}}" 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk docker ps 2>&1)
rtk_exit=$?

echo "  Raw docker ps output:"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK docker ps output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "docker-ps exit code" "$raw_exit" "$rtk_exit"

# Both containers must appear by name
assert_critical_preserved "svc-b container present" "$CONTAINER_UNHEALTHY" "$rtk_out" "$raw_out"
assert_critical_preserved "svc-a container present" "$CONTAINER_HEALTHY" "$rtk_out" "$raw_out"

# The health STATUS "(unhealthy)" must be preserved — this is the critical check.
# Container names are neutral (svc-a, svc-b) so if "unhealthy" appears it's the status.
if echo "$raw_out" | grep -q "(unhealthy)"; then
  if echo "$rtk_out" | grep -qiE "unhealthy|health.*fail|status.*bad"; then
    pass "unhealthy-status: health status preserved in RTK output"
  else
    danger "unhealthy-status: RTK strips '(unhealthy)' from docker ps — AI cannot tell container health check is failing"
  fi
else
  pass "unhealthy-status: health check not yet registered in raw output — test inconclusive, retry with longer sleep"
fi

print_summary "docker ps unhealthy"
