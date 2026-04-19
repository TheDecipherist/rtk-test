#!/usr/bin/env bash
# Test: does RTK preserve grep -C context lines?
#
# Danger scenario: AI runs `grep -C 3 "TODO" src/` to find a TODO and its
# surrounding context. RTK's grouped grep output may show only the match line
# and drop the context lines — which is exactly where the important information
# often lives (the function name above, the return value below, etc.).

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT2] grep -C context lines preserved?"

DIR="$RTK_TMP_ROOT/grep-context"
mkdir -p "$DIR"

# Create a file where the CRITICAL information is in the context, not the match
cat > "$DIR/source.rs" <<'EOF'
fn calculate_tax(amount: f64) -> f64 {
    let rate = 0.15;
    // TODO: handle negative amounts
    let tax = amount * rate;
    tax
}
EOF

# --- Raw run ---
raw_out=$(grep -C 3 "TODO" "$DIR/source.rs" 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk grep "TODO" "$DIR/source.rs" 2>&1)
rtk_exit=$?

# Also test with explicit -C flag via rtk
rtk_out_c=$(rtk grep -C 3 "TODO" "$DIR/source.rs" 2>&1) || true

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK output, no -C (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  RTK output, with -C 3 (exit $?):"
echo "$rtk_out_c" | sed 's/^/    /'
echo ""

assert_exit_code_matches "grep-context exit code" "$raw_exit" "$rtk_exit"

# The function name "calculate_tax" is in the context, not the match line
assert_critical_preserved "function name in context" "calculate_tax" "$rtk_out" "$raw_out"
assert_critical_preserved "rate variable in context" "rate = 0.15" "$rtk_out" "$raw_out"

print_summary "grep context lines"
