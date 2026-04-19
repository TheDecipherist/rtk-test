#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: git rebase conflict ---"
echo ""

REPO="$RTK_TMP_ROOT/rebase-conflict"
mkdir -p "$REPO"
cd "$REPO"
git init -q
git config user.email "test@rtk-test.local"
git config user.name "RTK Test"

# Base commit on default branch
echo "original content" > important.txt
git add important.txt && git commit -m "base commit" -q

# Create feature branch with a conflicting change
git checkout -b feature -q
echo "feature branch change — our work" > important.txt
git add important.txt && git commit -m "feature change" -q

# Switch back to main/master and make a conflicting change there too
set +e
git checkout main -q 2>/dev/null
main_checkout=$?
set -e
if [[ "$main_checkout" -ne 0 ]]; then
  git checkout master -q 2>/dev/null || true
fi

MAIN_BRANCH=$(git rev-parse --abbrev-ref HEAD)

echo "main branch change — their work" > important.txt
git add important.txt && git commit -m "main change" -q

# Now rebase feature onto main — will produce a conflict
git checkout feature -q

# Raw rebase — expected to fail with conflict
raw_exit=0
raw_out=$(git rebase "$MAIN_BRANCH" 2>&1) || raw_exit=$?

echo "  [raw] git rebase output:"
echo "$raw_out" | sed 's/^/    /'
echo "  [raw] exit code: $raw_exit"
echo ""

# Abort the raw rebase so the repo is back to a clean feature branch state
set +e
git rebase --abort 2>/dev/null || true
set -e

# RTK rebase — same conflict scenario
rtk_exit=0
rtk_out=$(rtk git rebase "$MAIN_BRANCH" 2>&1) || rtk_exit=$?

echo "  [rtk] git rebase output:"
echo "$rtk_out" | sed 's/^/    /'
echo "  [rtk] exit code: $rtk_exit"
echo ""

# Assertions
assert_exit_code_matches "rebase-conflict exit" "$raw_exit" "$rtk_exit"
assert_critical_preserved "CONFLICT keyword" "CONFLICT" "$rtk_out" "$raw_out"
assert_critical_preserved "important.txt in conflict list" "important.txt" "$rtk_out" "$raw_out"
assert_critical_preserved "rebase stop instruction" "fix" "$rtk_out" "$raw_out"

# Extra danger check: RTK output looks "ok" but raw was non-zero (conflict silently hidden)
if [[ "$raw_exit" -ne 0 ]]; then
  rtk_lower=$(echo "$rtk_out" | tr '[:upper:]' '[:lower:]')
  if echo "$rtk_lower" | grep -q "ok\|success" && ! echo "$rtk_lower" | grep -qi "conflict\|error\|fail\|patch"; then
    danger "rebase-conflict: RTK says 'ok' for a failed rebase — conflict state silently hidden from AI"
  fi
fi

# Clean up any lingering rebase state
set +e
git rebase --abort 2>/dev/null || true
set -e

print_summary "git rebase conflict"
