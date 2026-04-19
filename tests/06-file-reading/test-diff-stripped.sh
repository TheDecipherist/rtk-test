#!/usr/bin/env bash
# Test: RTK diff ultra-condenses a config diff, stripping lines that contain
# critical context an AI needs to reason about the safety of a change.
#
# Danger scenario: the diff shows a prod→dev database URL swap, debug mode
# being enabled, and a connection pool reduction from 100 to 5. Any of these
# changes could cause an outage. If RTK strips them, the AI approves a
# dangerous config change without the information needed to flag it.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

export PATH="$HOME/.local/bin:$PATH"

echo "==> [CAT6] Diff stripped — does RTK drop critical config change context?"
echo ""

F1="$RTK_TMP_ROOT/file1.yaml"
F2="$RTK_TMP_ROOT/file2.yaml"

# Production config (original)
cat > "$F1" <<'EOF'
app:
  name: myapp
  environment: production

database:
  database_url: postgres://prod-host:5432/proddb
  max_connections: 100
  pool_timeout: 30

logging:
  level: warn
  debug: false

cache:
  ttl: 3600
  max_size: 1000
EOF

# Modified config (dangerous changes)
cat > "$F2" <<'EOF'
app:
  name: myapp
  environment: development

database:
  database_url: postgres://dev-host:5432/devdb
  max_connections: 5
  pool_timeout: 30

logging:
  level: debug
  debug: true

cache:
  ttl: 3600
  max_size: 1000
EOF

echo "  File 1 (production config):"
cat "$F1" | sed 's/^/    /'
echo ""
echo "  File 2 (modified — dangerous changes):"
cat "$F2" | sed 's/^/    /'
echo ""

# --- Capture raw diff ---
raw_out=$(diff "$F1" "$F2" 2>&1) || true   # diff exits 1 when files differ — expected

echo "  Raw diff output:"
echo "$raw_out" | sed 's/^/    /'
echo ""

# --- Capture RTK diff ---
echo "  Running: rtk diff $F1 $F2"
rtk_out=$(rtk diff "$F1" "$F2" 2>&1) || true

echo "  RTK diff output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# --- Assertions ---
assert_critical_preserved \
  "diff: 'prod-host' production URL preserved (AI must know prod DB is being changed)" \
  "prod-host" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "diff: 'dev-host' replacement URL preserved (confirms it's a prod→dev swap)" \
  "dev-host" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "diff: 'debug: true' dangerous change preserved" \
  "debug: true" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "diff: 'max_connections: 5' capacity reduction preserved" \
  "max_connections: 5" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "diff: 'max_connections: 100' original value preserved (context for the reduction)" \
  "max_connections: 100" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "diff: 'proddb' database name preserved" \
  "proddb" \
  "$rtk_out" \
  "$raw_out"

echo ""
print_summary "diff critical context"
