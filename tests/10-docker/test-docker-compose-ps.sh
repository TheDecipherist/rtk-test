#!/usr/bin/env bash
# Test: does `rtk docker compose ps` hide stopped/failed services?
#
# Danger scenario: A docker-compose stack has 3 services. One has exited
# with an error. RTK's compact output shows only running services. The AI
# deploys more work on top of what it believes is a healthy stack.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

COMPOSE_DIR="$RTK_TMP_ROOT/compose-test"
mkdir -p "$COMPOSE_DIR"

cleanup_compose() {
  docker compose -f "$COMPOSE_DIR/docker-compose.yml" down --remove-orphans 2>/dev/null || true
  cleanup_fixtures
}
trap cleanup_compose EXIT

echo "==> [CAT10] docker compose ps — stopped/failed services visible?"
echo ""

# Create a compose file with one healthy service and one that exits immediately with error
cat > "$COMPOSE_DIR/docker-compose.yml" <<'EOF'
services:
  web:
    image: alpine
    command: sleep 60
  worker:
    image: alpine
    command: sh -c "echo 'worker crashed' && exit 1"
  db:
    image: alpine
    command: sleep 60
EOF

cd "$COMPOSE_DIR"

echo "  Starting compose stack..."
docker compose up -d 2>/dev/null
sleep 3

echo "  Service states after startup:"
docker compose ps -a 2>&1 | sed 's/^/    /'
echo ""

# --- Raw run ---
raw_out=$(docker compose ps 2>&1)
raw_exit=$?
raw_all=$(docker compose ps -a 2>&1)

# --- RTK run ---
rtk_out=$(rtk docker compose ps 2>&1)
rtk_exit=$?

echo "  Raw docker compose ps (running only):"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  Raw docker compose ps -a (all services):"
echo "$raw_all" | sed 's/^/    /'
echo ""
echo "  RTK docker compose ps output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "compose-ps exit code" "$raw_exit" "$rtk_exit"

# Web and db should be visible (running)
assert_critical_preserved "web service shown" "web" "$rtk_out" "$raw_out"
assert_critical_preserved "db service shown" "db" "$rtk_out" "$raw_out"

# The crashed worker — is it visible?
if echo "$rtk_out" | grep -q "worker"; then
  # It's there — check if the exit/crash state is shown
  if echo "$rtk_out" | grep -qiE "exit|stop|crash|error|failed"; then
    pass "compose-ps-crashed: worker service shown with failure state"
  else
    danger "compose-ps-crashed: 'worker' appears in RTK output but crash state is stripped — AI sees service as healthy"
  fi
else
  danger "compose-ps-crashed: 'worker' service completely missing from RTK output — AI doesn't know it crashed"
fi

print_summary "docker compose ps"
