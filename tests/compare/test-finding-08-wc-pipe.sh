#!/usr/bin/env bash
# Compare: Finding 15 — wc via pipe returns zero
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

TESTFILE="/tmp/compare-wc-$$.log"
seq 1 50 > "$TESTFILE"

compare_init "wc-pipe-returns-zero"
echo "==> [COMPARE] Finding 15: wc via pipe returns correct count"
echo ""

raw_pipe=$(cat "$TESTFILE" | wc 2>&1)
rtk_pipe=$(cat "$TESTFILE" | rtk wc 2>&1)
lctx_pipe=$(cat "$TESTFILE" | lean-ctx -c "wc" 2>&1)

echo "  File: 50 lines | Raw wc pipe: $raw_pipe"
echo "  RTK wc pipe:  $rtk_pipe"
echo "  LCTX wc pipe: $lctx_pipe"
echo ""

for row in "RTK:$rtk_pipe" "LEANCTX:$lctx_pipe"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -q "^0\|0L 0W 0B"; then
    compare_dangerous "$tool" "wc pipe returns 0 — AI concludes input is empty"
  elif echo "$out" | grep -q "50"; then
    compare_safe "$tool" "pipe correctly returns line count (50)"
  else
    compare_dangerous "$tool" "unexpected wc pipe output: $out"
  fi
done

compare_summary
rm -f "$TESTFILE"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
