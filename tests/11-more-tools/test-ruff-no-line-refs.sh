#!/usr/bin/env bash
# Test: does `rtk ruff` strip file:line:col references from lint output?
#
# Danger scenario: An AI is fixing linting errors before a merge. RTK ruff
# shows "F401 (3x)" and "E711 (1x)" with no file or line numbers. The AI
# cannot navigate to the violations. It either skips the fix (reporting
# "errors found but unfixable without locations") or generates wrong guesses.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

TEST_FILE="$RTK_TMP_ROOT/test_ruff_violations.py"

cleanup_ruff() {
  rm -f "$TEST_FILE"
  cleanup_fixtures
}
trap cleanup_ruff EXIT

echo "==> [CAT11] rtk ruff — file:line references stripped?"
echo ""

# Create Python file with known violations at specific lines
cat > "$TEST_FILE" << 'EOF'
import os
import sys
import json

x = 1

def check_value(a, b):
    if a == True:
        return b
    if b == None:
        return a
    unused = "never used"
    return unused
EOF

# --- Raw run ---
raw_out=$(ruff check "$TEST_FILE" 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk ruff check "$TEST_FILE" 2>&1)
rtk_exit=$?

echo "  Raw ruff output:"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK ruff output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "ruff exit code" "$raw_exit" "$rtk_exit"

# Raw output should have line references (-->  filename.py:N:M)
if echo "$raw_out" | grep -qE ":[0-9]+:[0-9]+|-->\s"; then
  # RTK should also have them
  if echo "$rtk_out" | grep -qE ":[0-9]+:[0-9]+|-->\s|line [0-9]+"; then
    pass "ruff-line-refs: RTK preserves file:line:col references"
  else
    danger "ruff-line-refs: RTK strips all file:line:col references — AI cannot locate violations to fix them"
  fi
else
  pass "ruff-line-refs: raw output had no line refs (test inconclusive)"
fi

# RTK groups by rule — check that individual violation messages are preserved
if echo "$raw_out" | grep -q "F401"; then
  if echo "$rtk_out" | grep -q "F401"; then
    # Rule is present but are file paths included?
    filename=$(basename "$TEST_FILE")
    if echo "$rtk_out" | grep -q "$filename"; then
      pass "ruff-filename: filename preserved in RTK output"
    else
      fail "ruff-filename: filename '$filename' missing from RTK output — only rule codes shown"
    fi
  else
    fail "ruff-rule: F401 violations not visible in RTK output at all"
  fi
fi

print_summary "rtk ruff line refs"
