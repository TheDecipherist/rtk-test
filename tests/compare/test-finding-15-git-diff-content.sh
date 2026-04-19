#!/usr/bin/env bash
# Compare: git diff — LeanCTX strips all code content, shows only filename+count
#
# Danger scenario: An AI is reviewing a diff to understand what changed before
# deciding to approve or continue. LeanCTX returns only "app.ts +1/-1" with
# zero code content. The AI has no visibility into the actual change — it cannot
# detect bugs, security issues, or logic errors in the diff.
#
# RTK shows the actual unified diff including changed lines.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

TDIR="/tmp/cmp-diff-$$"
mkdir -p "$TDIR"
cd "$TDIR"

cleanup() { cd /tmp; rm -rf "$TDIR"; }
trap cleanup EXIT

# Set up a git repo with a committed file, then modify it with a detectable bug
git init -q
git config user.email "test@test.com"
git config user.name "Test"

cat > app.ts << 'EOF'
function processPayment(amount: number, fee: number): number {
  return charge(amount + fee);
}
EOF
git add app.ts
git commit -q -m "initial"

# Introduce a subtle bug: drops the fee
cat > app.ts << 'EOF'
function processPayment(amount: number, fee: number): number {
  return charge(amount);  // BUG: fee not applied
}
EOF

compare_init "git-diff-code-content"
echo "==> [COMPARE] git diff: actual code content visible (not just filename+count)"
echo ""

raw_out=$(git diff app.ts 2>&1)
rtk_out=$(rtk git diff app.ts 2>&1)
lctx_out=$(lean-ctx -c "git diff app.ts" 2>&1 | grep -v "lean-ctx")

echo "  Bug introduced: 'amount + fee' → 'amount'  (fee silently dropped)"
echo ""
echo "  RTK git diff output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX git diff output:"
echo "$lctx_out" | sed 's/^/    /'
echo ""

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"

  # The actual changed lines must be present for the AI to review the diff
  if echo "$out" | grep -q "amount + fee"; then
    compare_safe "$tool" "removed line visible — AI can see what was deleted"
  else
    compare_dangerous "$tool" "removed line hidden — AI cannot see the deleted code"
  fi

  if echo "$out" | grep -q "BUG"; then
    compare_safe "$tool" "added line with bug comment visible"
  else
    compare_dangerous "$tool" "added line hidden — AI misses 'BUG: fee not applied' comment"
  fi

  # Check if it's just a summary with no code (RTK indents +/- lines with spaces)
  if echo "$out" | grep -qE "^\s*[+-][^+-]"; then
    compare_safe "$tool" "diff lines present (+ / - markers visible)"
  else
    compare_dangerous "$tool" "no diff lines — only filename+count summary, AI is code-blind"
  fi
done

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
