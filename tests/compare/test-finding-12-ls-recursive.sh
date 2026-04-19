#!/usr/bin/env bash
# Compare: ls -R flag handling — does the tool flatten the tree?
#
# Danger scenario: An AI runs `ls -R src/` to understand the directory
# structure before refactoring. RTK returns all files in a flat list with no
# parent directory shown. The AI cannot tell which subdirectory each file
# belongs to, leading to wrong import paths and misplaced edits.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

TDIR="/tmp/cmp-ls-r-$$"
mkdir -p "$TDIR/a/b/c"
touch "$TDIR/root.txt" "$TDIR/a/level1.txt" "$TDIR/a/b/level2.txt" "$TDIR/a/b/c/deep.txt"

cleanup() { rm -rf "$TDIR"; }
trap cleanup EXIT

compare_init "ls-recursive-flag"
echo "==> [COMPARE] ls -R: recursive listing preserves directory structure"
echo ""

raw_out=$(ls -R "$TDIR" 2>&1)
rtk_out=$(rtk ls -R "$TDIR" 2>&1)
lctx_out=$(lean-ctx -c "ls -R $TDIR" 2>&1 | grep -v "lean-ctx")

echo "  Raw ls -R shows: dir headers (/a:, /a/b:, /a/b/c:) for each level"
echo ""
echo "  RTK ls -R:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX ls -R:"
echo "$lctx_out" | sed 's/^/    /'
echo ""

# Key check: does the output show which directory each file is in?
for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"

  # Directory headers like "/a:" or "/a/b:" indicate correct recursive output
  if echo "$out" | grep -qE "/a:|$TDIR/a"; then
    compare_safe "$tool" "directory headers preserved — AI can determine file locations"
  else
    compare_dangerous "$tool" "ls -R flattens tree — 'deep.txt' appears alongside 'root.txt' with no dir context"
  fi

  # All 4 files should be present
  missing=0
  for f in root.txt level1.txt level2.txt deep.txt; do
    echo "$out" | grep -q "$f" || ((missing++)) || true
  done
  if [[ "$missing" -eq 0 ]]; then
    compare_safe "$tool" "all 4 files visible in recursive output"
  else
    compare_dangerous "$tool" "$missing files missing from recursive listing"
  fi
done

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
