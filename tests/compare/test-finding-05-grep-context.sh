#!/usr/bin/env bash
# Compare: Finding 3 — grep strips context lines by default
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

SRCFILE="/tmp/compare-grep-$$.rs"
cat > "$SRCFILE" << 'EOF'
fn calculate_tax(amount: f64) -> f64 {
    let rate = 0.15;
    // TODO: handle negative amounts
    let tax = amount * rate;
    tax
}
EOF

compare_init "grep-context-lines"
echo "==> [COMPARE] Finding 3: grep preserves surrounding context"
echo ""

raw_out=$(grep -n "TODO" "$SRCFILE" 2>&1)
rtk_out=$(rtk grep "TODO" "$SRCFILE" 2>&1)
lctx_out=$(lean-ctx -c "grep -n 'TODO' $SRCFILE" 2>&1)

echo "  Raw grep output: $raw_out"
echo ""
echo "  RTK grep output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX grep output:"
echo "$lctx_out" | grep -v "lean-ctx" | sed 's/^/    /'
echo ""

# Key test: is the function name visible without -C flag?
for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -q "calculate_tax"; then
    compare_safe "$tool" "function name (calculate_tax) visible without -C flag"
  else
    compare_dangerous "$tool" "context stripped — function name 'calculate_tax' not visible without -C flag"
  fi
  if echo "$out" | grep -q "rate = 0.15\|0\.15"; then
    compare_safe "$tool" "rate variable context preserved"
  else
    compare_dangerous "$tool" "rate variable context stripped"
  fi
done

compare_summary
rm -f "$SRCFILE"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
