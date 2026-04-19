#!/usr/bin/env bash
# Compare: Finding 16 — pip list truncation
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

compare_init "pip-list-truncation"
echo "==> [COMPARE] Finding 16: pip list shows all installed packages"
echo ""

raw_count=$(pip list 2>/dev/null | tail -n +3 | grep -c "^[A-Za-z]" || echo 0)

rtk_out=$(rtk pip list 2>&1)
lctx_out=$(lean-ctx -c "pip list" 2>&1)

rtk_reported=$(echo "$rtk_out" | grep -oE "[0-9]+ packages?" | head -1 | grep -oE "^[0-9]+" || echo "?")
lctx_reported=$(echo "$lctx_out" | grep -oE "[0-9]+ packages" | head -1 | grep -oE "^[0-9]+" || echo "?")

echo "  Raw pip list: $raw_count packages"
echo "  RTK reports: $rtk_reported packages"
echo "  LCTX reports: $lctx_reported packages"
echo ""

# Sample package that should be visible (5th in raw list)
sample=$(pip list 2>/dev/null | tail -n +3 | awk 'NR==5{print $1}')

if [[ "$raw_count" -gt 20 ]]; then
  # RTK check
  rtk_visible=$(echo "$rtk_out" | grep -c "^  " 2>/dev/null || echo 0)
  if [[ "$rtk_visible" -le 5 ]]; then
    compare_dangerous "RTK" "shows ~$rtk_visible packages, raw has $raw_count (99%+ hidden)"
  else
    compare_safe "RTK" "shows $rtk_visible of $raw_count packages"
  fi
  if [[ -n "$sample" ]] && ! echo "$rtk_out" | grep -qi "$sample"; then
    compare_dangerous "RTK" "spot-check: '$sample' hidden from output"
  fi

  # LCTX check — uses "name==version" format, count package entries
  lctx_pkg_count=$(echo "$lctx_out" | grep -v "lean-ctx\|packages:" | grep -cE "^[A-Za-z].*==" 2>/dev/null || echo 0)
  if echo "$lctx_out" | grep -qi "$sample" 2>/dev/null; then
    compare_safe "LEANCTX" "spot-check: '$sample' visible in output"
  fi
  if [[ "$lctx_pkg_count" -ge "$((raw_count - 5))" ]]; then
    compare_safe "LEANCTX" "shows all packages (~$lctx_pkg_count of $raw_count)"
  elif [[ "$lctx_pkg_count" -le 5 ]]; then
    compare_dangerous "LEANCTX" "shows ~$lctx_pkg_count packages, raw has $raw_count"
  else
    compare_safe "LEANCTX" "shows most packages ($lctx_pkg_count of $raw_count)"
  fi
else
  compare_inconclusive "RTK" "too few packages to test truncation ($raw_count)"
  compare_inconclusive "LEANCTX" "too few packages to test truncation ($raw_count)"
fi

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
