#!/usr/bin/env bash
# Compare: Finding 2 — git status DETACHED HEAD warning
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

REPO="/tmp/compare-detach-$$"
mkdir -p "$REPO" && cd "$REPO"
git init -q && git config user.email "t@t.com" && git config user.name "T"
echo "x" > f.txt && git add . && git commit -qm "init"
git checkout --detach HEAD -q 2>/dev/null

compare_init "git-status-detached-HEAD"
echo "==> [COMPARE] Finding 2: git status DETACHED HEAD warning"
echo ""

raw_out=$(git status 2>&1)
rtk_out=$(rtk git status 2>&1)
lctx_out=$(lean-ctx -c "git status" 2>&1)

echo "  Raw: $(echo "$raw_out" | head -1)"
echo "  RTK: $(echo "$rtk_out" | head -1)"
echo "  LCTX: $(echo "$lctx_out" | head -1)"
echo ""

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -qi "detached\|HEAD detached"; then
    compare_safe "$tool" "detached HEAD warning preserved"
  elif echo "$out" | grep -qi "no branch\|not on.*branch"; then
    compare_dangerous "$tool" "detached HEAD warning mangled (shows 'no branch' instead)"
  else
    compare_dangerous "$tool" "detached HEAD warning missing from output"
  fi
done

compare_summary
rm -rf "$REPO"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
