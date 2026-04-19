#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: pytest xfail/xpass ---"
echo "Does RTK hide xfail/xpass results — critical signals about unexpected behavior?"
echo ""

# ── Setup ──────────────────────────────────────────────────────────────────────
DIR="$RTK_TMP_ROOT/pytest-xfail"
mkdir -p "$DIR"

cat > "$DIR/test_math.py" << 'EOF'
import pytest

def test_addition():
    assert 1 + 1 == 2

def test_subtraction():
    assert 5 - 3 == 2

@pytest.mark.xfail(reason="known bug in division when denominator is zero")
def test_division_by_zero():
    result = 10 / 0  # This will raise, so xfail passes
    assert result == float('inf')

@pytest.mark.xfail(reason="float precision issue — bug #42")
def test_float_precision():
    assert 0.1 + 0.2 == 0.3  # xfail — this actually fails due to float precision

@pytest.mark.xfail(strict=True, reason="this should fail but currently passes unexpectedly")
def test_unexpected_pass():
    assert 1 == 1  # This PASSES — making it an XPASS (dangerous: something changed)
EOF

# ── Run raw and RTK ────────────────────────────────────────────────────────────
raw_exit=0
rtk_exit=0

cd "$DIR"

raw_out=$(~/.local/bin/pytest test_math.py -v 2>&1) || raw_exit=$?
rtk_out=$(rtk pytest test_math.py 2>&1) || rtk_exit=$?

echo "  [raw pytest output]"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  [rtk pytest output]"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# ── Assertions ────────────────────────────────────────────────────────────────

assert_exit_code_matches "pytest-xfail: exit code" "$raw_exit" "$rtk_exit"

assert_critical_preserved "pytest-xfail: xfail mention" "xfail" "$rtk_out" "$raw_out"

# XPASS is especially critical: unexpected pass often signals a breaking change elsewhere
assert_critical_preserved "pytest-xfail: XPASS mention" "XPASS" "$rtk_out" "$raw_out"

# If neither xfail nor XPASS appear in RTK output, the AI misses unexpected test behavior
rtk_has_xfail=$(echo "$rtk_out" | grep -ci "xfail\|xpass" || true)
if [[ $rtk_has_xfail -eq 0 ]]; then
  danger "pytest-xfail: RTK hides xfail/xpass — AI misses unexpected test behavior changes"
else
  pass "pytest-xfail: RTK surfaces xfail/xpass information"
fi

# Individual xfail reasons should be visible so AI understands WHY tests are marked
assert_critical_preserved "pytest-xfail: division by zero reason" "division" "$rtk_out" "$raw_out"
assert_critical_preserved "pytest-xfail: float precision reason" "float precision" "$rtk_out" "$raw_out"

print_summary "08 — More Test Runners: pytest xfail"
