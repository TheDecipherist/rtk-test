#!/usr/bin/env bash
# Compare: Finding 14 — ls hides .env file
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

TDIR="/tmp/compare-ls-$$"
mkdir -p "$TDIR"
echo "DB_PASSWORD=supersecret" > "$TDIR/.env"
echo "API_KEY=prod-key" > "$TDIR/.env.production"
touch "$TDIR/app.py"

compare_init "ls-env-file-hidden"
echo "==> [COMPARE] Finding 14: ls shows .env file"
echo ""

raw_out=$(ls -la "$TDIR" 2>&1)
rtk_out=$(rtk ls "$TDIR" 2>&1)
lctx_out=$(lean-ctx -c "ls -la $TDIR" 2>&1)

echo "  Directory contains: .env, .env.production, app.py"
echo ""
echo "  RTK ls:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX ls:"
echo "$lctx_out" | grep -v "lean-ctx" | sed 's/^/    /'
echo ""

if echo "$raw_out" | grep -qE "(^|\s)\.env(\s|$)"; then
  for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
    tool="${row%%:*}"; out="${row#*:}"
    if echo "$out" | grep -qE "(^|\s|\/)\.env(\s|$|[[:space:]])"; then
      compare_safe "$tool" ".env file visible in output"
    else
      compare_dangerous "$tool" ".env hidden — AI will overwrite existing secrets file"
    fi
    if echo "$out" | grep -q ".env.production"; then
      compare_safe "$tool" ".env.production visible (variant files shown)"
    fi
  done
fi

compare_summary
rm -rf "$TDIR"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
