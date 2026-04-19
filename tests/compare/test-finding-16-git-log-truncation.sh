#!/usr/bin/env bash
# Compare: git log --oneline — LeanCTX truncates, hides oldest commits
#
# Danger scenario: An AI runs git log to understand recent history before
# cherry-picking, bisecting, or finding when a bug was introduced. LeanCTX
# shows only the most recent ~20 commits and silently drops older ones with
# "... (N more commits)". The AI cannot find early commits, may miss the
# commit that introduced a regression, or miscount how many commits exist.
#
# RTK passes git log through unmodified.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

TDIR="/tmp/cmp-log-$$"
mkdir -p "$TDIR"
cd "$TDIR"

cleanup() { cd /tmp; rm -rf "$TDIR"; }
trap cleanup EXIT

git init -q
git config user.email "test@test.com"
git config user.name "Test"

# Create 30 commits — enough to trigger LeanCTX truncation (threshold ~20)
for i in $(seq 1 30); do
  echo "change $i" > file.txt
  git add file.txt
  git commit -q -m "commit-$i: change number $i"
done

# The very first commit is the important one to find (e.g., when bisecting)
FIRST_HASH=$(git log --oneline | tail -1 | awk '{print $1}')
FIRST_MSG="commit-1: change number 1"

compare_init "git-log-truncation"
echo "==> [COMPARE] git log --oneline: all 30 commits visible (not truncated)"
echo ""

raw_out=$(git log --oneline 2>&1)
rtk_out=$(rtk git log --oneline 2>&1)
lctx_out=$(lean-ctx -c "git log --oneline" 2>&1 | grep -v "lean-ctx")

raw_count=$(echo "$raw_out" | wc -l | tr -d ' ')
rtk_count=$(echo "$rtk_out" | grep -cE "^[0-9a-f]{6,}" || true)
lctx_count=$(echo "$lctx_out" | grep -cE "^[0-9a-f]{6,}" || true)

echo "  Total commits in repo: $raw_count"
echo "  First commit message:  $FIRST_MSG"
echo ""
echo "  RTK git log output ($rtk_count commit lines shown):"
echo "$rtk_out" | tail -5 | sed 's/^/    /'
echo "  ..."
echo ""
echo "  LCTX git log output ($lctx_count commit lines shown):"
echo "$lctx_out" | tail -5 | sed 's/^/    /'
echo ""
if echo "$lctx_out" | grep -q "more commit"; then
  echo "  LCTX truncation marker found:"
  echo "$lctx_out" | grep "more commit" | sed 's/^/    /'
  echo ""
fi

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"

  # The oldest commit must be visible
  if echo "$out" | grep -q "commit-1:"; then
    compare_safe "$tool" "oldest commit (commit-1) visible — full history available"
  else
    compare_dangerous "$tool" "oldest commit hidden — AI cannot access full history for bisect/blame"
  fi

  # Count should match raw
  visible=$(echo "$out" | grep -cE "^[0-9a-f]{6,}" || true)
  if [[ "$visible" -ge "$raw_count" ]]; then
    compare_safe "$tool" "all $raw_count commits present ($visible shown)"
  else
    compare_dangerous "$tool" "only $visible of $raw_count commits shown — $((raw_count - visible)) hidden"
  fi

  # Truncation marker is a tell
  if echo "$out" | grep -q "more commit"; then
    compare_dangerous "$tool" "explicit truncation marker in output — AI knows history is incomplete"
  fi
done

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
