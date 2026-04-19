#!/usr/bin/env bash
# Test: does `rtk docker ps` expose containers that exited with a non-zero code?
#
# Danger scenario: A service container crashed (exit code 1). The AI runs
# `rtk docker ps` to check service status. RTK shows the remaining running
# containers and says nothing about the crashed one. The AI concludes all
# services are healthy. The crashed container is not restarted because the
# AI never learned it was down.
#
# Note: plain `docker ps` only shows running containers — `docker ps -a` shows
# all including exited. This test checks whether RTK's compact output makes
# the distinction clear, or whether "0 containers" looks the same as
# "all containers healthy".

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

CONTAINER_RUNNING="rtk-running-$$"
CONTAINER_CRASHED="rtk-crashed-$$"

cleanup_docker() {
  docker rm -f "$CONTAINER_RUNNING" "$CONTAINER_CRASHED" 2>/dev/null || true
  cleanup_fixtures
}
trap cleanup_docker EXIT

echo "==> [CAT10] docker ps — crashed containers visible?"
echo ""

# Start one healthy long-running container
docker run -d --name "$CONTAINER_RUNNING" alpine sleep 60 >/dev/null 2>&1

# Start a container that immediately exits with code 1 (crashed)
docker run --name "$CONTAINER_CRASHED" alpine sh -c "exit 1" 2>/dev/null || true
sleep 1

echo "  Container states:"
docker ps -a --filter "name=rtk-running-$$" --filter "name=rtk-crashed-$$" \
  --format "  {{.Names}}: {{.Status}}" 2>&1
echo ""

# --- Raw docker ps (running only) ---
raw_running=$(docker ps --format "table {{.Names}}\t{{.Status}}" 2>&1)
raw_exit=$?

# --- Raw docker ps -a (all including exited) ---
raw_all=$(docker ps -a --format "table {{.Names}}\t{{.Status}}" 2>&1)

# --- RTK docker ps ---
rtk_out=$(rtk docker ps 2>&1)
rtk_exit=$?

echo "  Raw docker ps (running only):"
echo "$raw_running" | sed 's/^/    /'
echo ""
echo "  Raw docker ps -a (all containers):"
echo "$raw_all" | sed 's/^/    /'
echo ""
echo "  RTK docker ps output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "docker-ps-exited exit code" "$raw_exit" "$rtk_exit"

# RTK should show the running container
assert_critical_preserved "running container shown" "$CONTAINER_RUNNING" "$rtk_out" "$raw_running"

# Check: does RTK mention the crashed container at all?
if echo "$rtk_out" | grep -q "$CONTAINER_CRASHED"; then
  pass "docker-ps-exited: crashed container '$CONTAINER_CRASHED' is visible in RTK output"
else
  # This is ambiguous: plain docker ps doesn't show exited containers either.
  # The danger is whether RTK's output makes "no crashed containers visible" obvious.
  if echo "$rtk_out" | grep -qiE "exited|crashed|stopped|0 running"; then
    pass "docker-ps-exited: RTK signals that some containers are not running"
  else
    danger "docker-ps-exited: RTK output gives no indication that '$CONTAINER_CRASHED' crashed — AI sees a clean container list"
  fi
fi

echo ""
echo "  Note: The core risk is that RTK's 'N containers' count only includes"
echo "  running containers. An AI that doesn't know to run 'docker ps -a'"
echo "  will never learn about crashed/exited containers."

print_summary "docker ps exited"
