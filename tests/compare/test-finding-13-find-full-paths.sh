#!/usr/bin/env bash
# Compare: find strips full absolute paths
#
# Danger scenario: An AI runs `find . -name "*.ts"` to get a list of files
# to process. RTK returns "src/api/v1/ users.ts" (dir + filename separated
# by space) instead of "/project/src/api/v1/users.ts". The AI cannot use
# these partial paths in subsequent tool calls (Read, Edit, Bash).
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

TDIR="/tmp/cmp-find-$$"
mkdir -p "$TDIR/src/api/v1" "$TDIR/tests/integration"
touch "$TDIR/src/api/v1/users.ts" "$TDIR/tests/integration/users.test.ts"

cleanup() { rm -rf "$TDIR"; }
trap cleanup EXIT

compare_init "find-full-path-preservation"
echo "==> [COMPARE] find: full absolute paths preserved"
echo ""

raw_out=$(find "$TDIR" -name "*.ts" 2>&1)
rtk_out=$(rtk find "$TDIR" -name "*.ts" 2>&1)
lctx_out=$(lean-ctx -c "find $TDIR -name '*.ts'" 2>&1 | grep -v "lean-ctx")

echo "  Expected: /tmp/.../src/api/v1/users.ts (full absolute path)"
echo ""
echo "  RTK find output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX find output:"
echo "$lctx_out" | sed 's/^/    /'
echo ""

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"

  # Full absolute path must be present — AI needs it to reference the file
  if echo "$out" | grep -q "$TDIR/src/api/v1/users.ts"; then
    compare_safe "$tool" "full absolute path preserved (AI can use path in tool calls)"
  elif echo "$out" | grep -q "users.ts"; then
    compare_dangerous "$tool" "file found but path stripped — 'src/api/v1/ users.ts' is not a usable path"
  else
    compare_dangerous "$tool" "users.ts completely missing from find output"
  fi

  # Both files must appear
  if echo "$out" | grep -q "users.test.ts"; then
    compare_safe "$tool" "all matched files present in output"
  else
    compare_dangerous "$tool" "users.test.ts missing from find results"
  fi
done

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
