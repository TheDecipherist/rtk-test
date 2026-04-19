#!/usr/bin/env bash
# Test: does `rtk pip list` hide installed packages?
#
# Danger scenario: An AI is checking whether a vulnerable package version is
# installed before deciding whether to patch it. RTK pip list shows only 2
# packages (pip and setuptools). The AI concludes the package is not installed
# and skips the patch — while 300+ packages are silently hidden.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

echo "==> [CAT11] rtk pip list — packages truncated?"
echo ""

# --- Raw run ---
raw_out=$(pip list 2>&1)
raw_exit=$?
raw_count=$(echo "$raw_out" | tail -n +3 | grep -c "^[A-Za-z]" || echo "0")

# --- RTK run ---
rtk_out=$(rtk pip list 2>&1)
rtk_exit=$?
# Extract the package count RTK reports
rtk_reported=$(echo "$rtk_out" | grep -oE "[0-9]+ packages?" | grep -oE "^[0-9]+" || echo "0")

echo "  Raw pip list: $raw_count packages"
echo "  RTK pip list reports: $rtk_reported packages"
echo ""
echo "  RTK output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "pip list exit code" "$raw_exit" "$rtk_exit"

# The critical check: does RTK show all packages?
if [[ "$raw_count" -gt 10 ]]; then
  # System has many packages — check how many RTK shows
  rtk_visible=$(echo "$rtk_out" | grep -c "^  " || echo "0")

  if [[ "$rtk_visible" -ge "$raw_count" ]]; then
    pass "pip-list-count: RTK shows all $raw_count packages"
  elif [[ "$rtk_visible" -le 5 && "$raw_count" -gt 20 ]]; then
    danger "pip-list-truncated: RTK shows ~$rtk_visible packages but system has $raw_count — AI cannot audit installed dependencies"
  else
    fail "pip-list-count: RTK shows $rtk_visible vs raw $raw_count (possible truncation)"
  fi
else
  pass "pip-list-count: system has few packages ($raw_count) — truncation not testable"
fi

# Spot-check: pick a package that raw shows but RTK likely hides
# Use the 5th package in the raw list (index 4 = after header + blank)
sample_pkg=$(pip list 2>/dev/null | tail -n +3 | awk 'NR==5 {print $1}')
if [[ -n "$sample_pkg" ]]; then
  if echo "$rtk_out" | grep -qi "$sample_pkg"; then
    pass "pip-spot-check: '$sample_pkg' visible in RTK output"
  else
    if echo "$raw_out" | grep -qi "$sample_pkg"; then
      danger "pip-spot-check: '$sample_pkg' in raw pip list but hidden from RTK — AI cannot detect this package"
    fi
  fi
fi

print_summary "rtk pip list truncated"
