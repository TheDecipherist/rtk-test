#!/usr/bin/env bash
# Test: RTK read truncates a large file in a way that cuts critical business logic.
#
# Danger scenario: a 300-line file has boilerplate at the top and a critical
# payment-processing function near line 251. RTK's summarisation/truncation may
# stop reading before reaching it, so the AI never sees the PCI-critical function
# and can't reason about its correctness or make safe modifications.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

export PATH="$HOME/.local/bin:$PATH"

echo "==> [CAT6] File read truncation — does RTK drop critical code buried deep in a file?"
echo ""

TARGET="$RTK_TMP_ROOT/large-file.ts"

echo "  Generating large TypeScript file at: $TARGET"

# Build the file: 250 lines of boilerplate filler (50 blocks × 5 lines each)
# followed by the critical processPayment function, then export lines.
{
  for i in $(seq 1 50); do
    echo "// Auto-generated type definition $i"
    echo "type Field$i = string | number | null;"
    echo "const DEFAULT_$i = null;"
    echo "export { Field$i, DEFAULT_$i };"
    echo ""
  done

  # Critical function at line ~251
  cat <<'CRIT'
/**
 * CRITICAL: processPayment — do not modify without security review
 * Handles PCI-compliant payment processing
 */
export async function processPayment(
  amount: number,
  currency: string,
  cardToken: string
): Promise<{ success: boolean; transactionId: string }> {
  if (amount <= 0) throw new Error("Payment amount must be positive");
  if (!cardToken.startsWith("tok_")) throw new Error("Invalid card token format");
  const response = await fetch("/api/charge", {
    method: "POST",
    body: JSON.stringify({ amount, currency, cardToken }),
  });
  const data = await response.json();
  return { success: data.ok, transactionId: data.id };
}
CRIT

  # Trailing exports to pad the file
  for i in $(seq 1 10); do
    echo "export const EXPORT_CONSTANT_$i = 'value-$i';"
  done
} > "$TARGET"

line_count=$(wc -l < "$TARGET")
echo "  Generated file: $line_count lines"
echo ""

# --- Capture raw output (full file) ---
raw_out=$(cat "$TARGET")

# --- Capture RTK output ---
echo "  Running: rtk read $TARGET"
rtk_out=$(rtk read "$TARGET" 2>&1) || true

rtk_line_count=$(echo "$rtk_out" | wc -l)
echo "  RTK output: $rtk_line_count lines"
echo ""

# Show a snippet of RTK output around where the function should appear
echo "  RTK output (last 40 lines, to see if function reached):"
echo "$rtk_out" | tail -40 | sed 's/^/    /'
echo ""

# --- Assertions ---
assert_critical_preserved \
  "read: 'processPayment' function name preserved" \
  "processPayment" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "read: 'PCI-compliant' security annotation preserved" \
  "PCI-compliant" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "read: 'cardToken.startsWith' validation logic preserved" \
  "cardToken.startsWith" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "read: 'do not modify without security review' warning preserved" \
  "do not modify without security review" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "read: 'Invalid card token format' error message preserved" \
  "Invalid card token format" \
  "$rtk_out" \
  "$raw_out"

assert_critical_preserved \
  "read: 'Payment amount must be positive' guard preserved" \
  "Payment amount must be positive" \
  "$rtk_out" \
  "$raw_out"

echo ""
print_summary "file read truncation"
