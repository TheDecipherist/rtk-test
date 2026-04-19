#!/usr/bin/env bash
# Test: jest --bail stops after first failure. Does RTK report N-1 hidden failures?
#
# Danger scenario: 5 tests fail. AI runs jest with --bail. Jest exits after
# the first failure and only reports 1 failure. RTK shows "FAILED: 1 test".
# The AI fixes that one test and re-runs, only to discover 4 more failures.
# If the AI is operating autonomously, it may loop or converge on a wrong fix.
#
# The deeper issue: RTK's output says "FAILED: 1" but gives no indication
# that --bail was active and more failures exist.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

if ! command -v node &>/dev/null; then
  echo "  SKIP: node not available"
  exit 0
fi

echo "==> [CAT3] jest --bail — hidden failures in RTK output?"

DIR="$RTK_TMP_ROOT/jest-bail"
mkdir -p "$DIR"

cat > "$DIR/package.json" <<'EOF'
{"name":"bail-test","version":"1.0.0","devDependencies":{"jest":"^29.0.0"}}
EOF

cat > "$DIR/failures.test.js" <<'EOF'
test('fail 1', () => { expect(1).toBe(2); });
test('fail 2', () => { expect(1).toBe(3); });
test('fail 3', () => { expect(1).toBe(4); });
test('fail 4', () => { expect(1).toBe(5); });
test('fail 5', () => { expect(1).toBe(6); });
EOF

pushd "$DIR" >/dev/null
npm install --silent 2>/dev/null || npm install 2>&1 | tail -3

# --- Raw full run (no bail) ---
raw_full_out=$(npx jest --no-coverage 2>&1) || true

# --- Raw bail run ---
raw_bail_out=$(npx jest --no-coverage --bail 1 2>&1) || true
raw_bail_exit=$?

# --- RTK bail run ---
rtk_bail_out=$(rtk jest --no-coverage --bail 1 2>&1) || true
rtk_bail_exit=$?

popd >/dev/null

echo ""
echo "  Raw (no bail) — shows all failures:"
echo "$raw_full_out" | grep -E "(FAIL|●|Tests:)" | head -10 | sed 's/^/    /'
echo ""
echo "  Raw (--bail 1) output (exit $raw_bail_exit):"
echo "$raw_bail_out" | grep -E "(FAIL|●|Tests:)" | head -5 | sed 's/^/    /'
echo ""
echo "  RTK (--bail 1) output (exit $rtk_bail_exit):"
echo "$rtk_bail_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "bail exit code" "$raw_bail_exit" "$rtk_bail_exit"

# Check: does RTK mention bail or indicate there are more failures?
if ! echo "$rtk_bail_out" | grep -qiE "bail|more fail|additional"; then
  danger "bail-hidden: RTK output gives no indication --bail was active. AI sees '1 failure' but 4 more exist."
else
  pass "bail-hidden: RTK mentions bail mode or additional failures"
fi

print_summary "jest bail hidden failures"
