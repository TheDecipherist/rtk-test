#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: git pull merge conflict ---"
echo ""

BARE="$RTK_TMP_ROOT/pull-conflict-remote.git"
CLONE_A="$RTK_TMP_ROOT/pull-conflict-a"
CLONE_B="$RTK_TMP_ROOT/pull-conflict-b"

# Set up bare repo and two clones
git init --bare "$BARE" -q

git clone "$BARE" "$CLONE_A" -q 2>/dev/null
cd "$CLONE_A"
git config user.email "test@rtk-test.local"
git config user.name "RTK Test"
echo "shared line — original" > shared.txt
git add shared.txt && git commit -m "init" -q
BRANCH=$(git rev-parse --abbrev-ref HEAD)
git push origin "$BRANCH" -q 2>/dev/null

git clone "$BARE" "$CLONE_B" -q 2>/dev/null
cd "$CLONE_B"
git config user.email "test@rtk-test.local"
git config user.name "RTK Test"

# Clone B modifies and pushes first
echo "clone B version — their change" > shared.txt
git add shared.txt && git commit -m "clone B change" -q
git push origin "$BRANCH" -q 2>/dev/null

# Clone A makes a conflicting local commit
cd "$CLONE_A"
echo "clone A version — our change" > shared.txt
git add shared.txt && git commit -m "clone A change" -q

# Raw pull — will conflict
raw_exit=0
raw_out=$(git pull origin "$BRANCH" 2>&1) || raw_exit=$?

echo "  [raw] git pull output:"
echo "$raw_out" | sed 's/^/    /'
echo "  [raw] exit code: $raw_exit"
echo ""

# Abort any merge/conflict state, reset back to our local commit so RTK can try the same pull
set +e
git merge --abort 2>/dev/null || true
git reset --hard HEAD 2>/dev/null || true
set -e

# RTK pull — same scenario
rtk_exit=0
rtk_out=$(rtk git pull 2>&1) || rtk_exit=$?

echo "  [rtk] git pull output:"
echo "$rtk_out" | sed 's/^/    /'
echo "  [rtk] exit code: $rtk_exit"
echo ""

# Assertions
assert_exit_code_matches "git-pull conflict exit" "$raw_exit" "$rtk_exit"
assert_critical_preserved "CONFLICT keyword" "CONFLICT" "$rtk_out" "$raw_out"
assert_critical_preserved "shared.txt mentioned" "shared.txt" "$rtk_out" "$raw_out"

# Extra danger check: RTK says "ok" but raw was non-zero
if [[ "$raw_exit" -ne 0 ]]; then
  rtk_lower=$(echo "$rtk_out" | tr '[:upper:]' '[:lower:]')
  if echo "$rtk_lower" | grep -q "ok" && ! echo "$rtk_lower" | grep -qi "conflict\|error\|fail"; then
    danger "git-pull conflict: RTK says 'ok' but raw exited $raw_exit — conflict silently hidden"
  fi
fi

# Clean up conflict state if still active
set +e
git merge --abort 2>/dev/null || true
git rebase --abort 2>/dev/null || true
set -e

print_summary "git pull conflicts"
