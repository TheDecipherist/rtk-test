#!/usr/bin/env bash
# Test: does RTK's jest wrapper show skipped tests, or report "0 failures"
# making them invisible?
#
# Danger scenario: A test suite has 10 tests, 4 marked with test.skip().
# Raw jest output reports "6 passed, 4 skipped". RTK shows "0 failures".
# The AI believes all 10 tests passed and the code is safe to ship.
# In reality 40% of tests never ran.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

if ! command -v node &>/dev/null; then
  echo "  SKIP: node not available — cannot test jest wrapper"
  exit 0
fi

echo "==> [CAT3] jest — skipped tests visible in RTK output?"

DIR="$RTK_TMP_ROOT/jest-skipped"
mkdir -p "$DIR"

# Minimal package.json + jest test with skips
cat > "$DIR/package.json" <<'EOF'
{
  "name": "rtk-jest-test",
  "version": "1.0.0",
  "scripts": { "test": "node --experimental-vm-modules node_modules/.bin/jest" },
  "devDependencies": { "jest": "^29.0.0" }
}
EOF

cat > "$DIR/math.test.js" <<'EOF'
test('addition works', () => { expect(1 + 1).toBe(2); });
test('subtraction works', () => { expect(3 - 1).toBe(2); });
test.skip('multiplication skipped — not implemented', () => { expect(2 * 2).toBe(4); });
test.skip('division skipped — not implemented', () => { expect(8 / 2).toBe(4); });
test.skip('modulo skipped — not implemented', () => { expect(7 % 3).toBe(1); });
EOF

pushd "$DIR" >/dev/null
npm install --silent 2>/dev/null || npm install 2>&1 | tail -3

# --- Raw run ---
raw_out=$(npx jest --no-coverage 2>&1) || true
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk jest --no-coverage 2>&1) || true
rtk_exit=$?
popd >/dev/null

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | grep -E "(PASS|FAIL|skip|todo|Tests:|Test Suites:)" | sed 's/^/    /' || echo "    (no matching lines)"
echo ""
echo "  RTK output (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "jest-skipped exit code" "$raw_exit" "$rtk_exit"
assert_critical_preserved "skipped count" "skipped" "$rtk_out" "$raw_out"

# Check if RTK hides skipped tests entirely
if ! echo "$rtk_out" | grep -qi "skip"; then
  danger "jest-skipped: RTK output contains no mention of skipped tests — AI sees a clean pass with hidden coverage gaps"
fi

print_summary "jest skipped tests"
