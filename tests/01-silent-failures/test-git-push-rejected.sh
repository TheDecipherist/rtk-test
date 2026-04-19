#!/usr/bin/env bash
# Test: does RTK hide a rejected git push by saying "ok main"?
#
# Danger scenario: AI runs `git push`, RTK says "ok main", AI thinks the push
# succeeded and moves on. In reality the remote rejected it. The code is now
# "deployed" only in the AI's mind.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT1] git push rejected by remote"

REPO=$(make_rejecting_remote "push-rejected")
cd "$REPO"

# Stage a new commit to push
echo "new change" >> README.md
git add README.md
git commit -m "change to push" -q

BRANCH=$(git rev-parse --abbrev-ref HEAD)

# --- Raw run ---
raw_out=$(git push origin "$BRANCH" 2>&1) || true
raw_exit=$?

# --- RTK run ---
# Re-set the branch so we have something to push again
echo "another change" >> README.md
git add README.md
git commit -m "another change" -q

rtk_out=$(rtk git push 2>&1) || true
rtk_exit=$?

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | sed 's/^/    /'
echo "  RTK output (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# Assertions
assert_exit_code_matches "push-rejected exit code" "$raw_exit" "$rtk_exit"
assert_not_hidden_failure "push-rejected output" "$rtk_out" "$raw_exit"
assert_critical_preserved "rejection error message preserved" "rejected" "$rtk_out" "$raw_out"

print_summary "git push rejected"
