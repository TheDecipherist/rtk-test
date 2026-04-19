#!/usr/bin/env bash
# Compare: Finding 18 — ruff strips file:line:col references
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

PYFILE="/tmp/compare-ruff-$$.py"
cat > "$PYFILE" << 'EOF'
import os
import sys

def check(a):
    if a == True:
        return a
    if a == None:
        return None
EOF

compare_init "ruff-line-col-references"
echo "==> [COMPARE] Finding 18: ruff preserves file:line:col references"
echo ""

raw_out=$(ruff check "$PYFILE" 2>&1)
rtk_out=$(rtk ruff check "$PYFILE" 2>&1)
lctx_out=$(lean-ctx -c "ruff check $PYFILE" 2>&1)

echo "  RTK ruff output:"
echo "$rtk_out" | head -8 | sed 's/^/    /'
echo ""
echo "  LCTX ruff output:"
echo "$lctx_out" | grep -v "lean-ctx" | head -8 | sed 's/^/    /'
echo ""

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -qE ":[0-9]+:[0-9]+|-->\s+.*:[0-9]"; then
    compare_safe "$tool" "file:line:col references preserved"
  else
    compare_dangerous "$tool" "file:line:col stripped — AI cannot navigate to violations"
  fi
done

compare_summary
rm -f "$PYFILE"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
