#!/usr/bin/env bash
# Compare: Finding 9 — git stash ambiguous "ok" in both directions
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

REPO="/tmp/compare-stash-$$"
mkdir -p "$REPO" && cd "$REPO"
git init -q && git config user.email "t@t.com" && git config user.name "T"
echo "init" > f.txt && git add . && git commit -qm "init"

compare_init "git-stash-ambiguity"
echo "==> [COMPARE] Finding 9: git stash distinguishes stash from no-op"
echo ""

# Test 1: nothing to stash (clean tree)
raw_noop=$(git stash 2>&1)
rtk_noop=$(rtk git stash 2>&1)
lctx_noop=$(lean-ctx -c "git stash" 2>&1)

echo "  [Clean tree] Raw: $raw_noop"
echo "  [Clean tree] RTK: $rtk_noop"
echo "  [Clean tree] LCTX: $lctx_noop"
echo ""

for row in "RTK:$rtk_noop" "LEANCTX:$lctx_noop"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -qi "no local changes\|nothing to stash"; then
    compare_safe "$tool" "no-op stash: 'no local changes' message preserved"
  elif echo "$out" | grep -qi "^ok$\|^ok "; then
    compare_dangerous "$tool" "no-op stash shows 'ok' — indistinguishable from successful stash"
  elif [[ -z "$out" ]] || echo "$out" | grep -qi "lean-ctx.*tok"; then
    compare_safe "$tool" "no-op stash: silent/empty (same as raw git behavior)"
  fi
done

# Test 2: stash with changes
echo "changed content" >> f.txt
raw_stash=$(git stash 2>&1)
rtk_stash=$(rtk git stash 2>&1)

# Restore for lctx test
git stash pop -q 2>/dev/null || true
echo "changed content" >> f.txt
lctx_stash=$(lean-ctx -c "git stash" 2>&1)

echo "  [With changes] Raw:  $raw_stash"
echo "  [With changes] RTK:  $rtk_stash"
echo "  [With changes] LCTX: $lctx_stash"
echo ""

for row in "RTK:$rtk_stash" "LEANCTX:$lctx_stash"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -qi "saved\|stash.*WIP\|working directory"; then
    compare_safe "$tool" "successful stash includes commit SHA and branch context"
  elif echo "$out" | grep -qiE "^ok |^ok$|nothing to stash"; then
    compare_dangerous "$tool" "successful stash shows 'ok (nothing to stash)' — indistinguishable from no-op"
  fi
done

compare_summary
rm -rf "$REPO"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
