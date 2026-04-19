#!/usr/bin/env bash
# Compare: Finding 8 — pytest hides xfail/xpass results
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

TESTFILE="/tmp/compare-pytest-$$.py"
cat > "$TESTFILE" << 'EOF'
import pytest
def test_addition():      assert 1 + 1 == 2
def test_subtraction():   assert 5 - 3 == 2
@pytest.mark.xfail(reason="known division bug")
def test_division_by_zero(): assert 1/0 == 0
@pytest.mark.xfail(reason="float precision issue — bug #42")
def test_float_precision(): assert 0.1 + 0.2 == 0.3
@pytest.mark.xfail(strict=True, reason="this should fail")
def test_unexpected_pass(): assert True
EOF

compare_init "pytest-xfail-xpass"
echo "==> [COMPARE] Finding 8: pytest preserves xfail/xpass classification"
echo ""

raw_out=$(pytest "$TESTFILE" -v 2>&1)
rtk_out=$(rtk pytest "$TESTFILE" 2>&1)
lctx_out=$(lean-ctx -c "pytest $TESTFILE -v" 2>&1)

echo "  Raw pytest: 1 failed, 2 passed, 2 xfailed"
echo ""
echo "  RTK pytest:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX pytest:"
echo "$lctx_out" | grep -v "lean-ctx" | sed 's/^/    /'
echo ""

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -qi "xfail\|x fail\|expected failure"; then
    compare_safe "$tool" "xfail count/mention preserved"
  else
    compare_dangerous "$tool" "xfail results hidden — AI doesn't know 2 tests are deliberately skipped"
  fi
  if echo "$out" | grep -qi "xpass\|unexpected.*pass\|XPASS"; then
    compare_safe "$tool" "XPASS (unexpected pass) preserved"
  else
    compare_dangerous "$tool" "XPASS classification lost — AI sees plain FAIL instead of surprising PASS"
  fi
  if echo "$out" | grep -qi "float precision\|bug.*42"; then
    compare_safe "$tool" "xfail reason string preserved"
  fi
done

compare_summary
rm -f "$TESTFILE"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
