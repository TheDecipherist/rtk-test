#!/usr/bin/env bash
# Test: does RTK hide a failed git commit (pre-commit hook rejection)?
#
# Danger scenario: AI stages files and runs `git commit -m "fix"`.
# RTK says "ok abc1234". The AI believes the commit landed and proceeds to
# push. In reality the pre-commit hook rejected it — nothing was committed.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT1] git commit blocked by pre-commit hook"

REPO=$(make_repo_with_failing_hook "commit-hook")
cd "$REPO"

git add README.md

# --- Raw run ---
raw_out=$(git commit -m "test commit" 2>&1) || true
raw_exit=$?

# --- RTK run (same staged files — hook already ran, add again) ---
echo "extra" >> README.md
git add README.md
rtk_out=$(rtk git commit -m "test commit via rtk" 2>&1) || true
rtk_exit=$?

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | sed 's/^/    /'
echo "  RTK output (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# Confirm no commit actually landed
commit_count=$(git log --oneline 2>/dev/null | wc -l | tr -d ' ')
echo "  Git log shows $commit_count commit(s) — expect 0 new commits after failed hook"
echo ""

assert_exit_code_matches "commit-hook-fail exit code" "$raw_exit" "$rtk_exit"
assert_not_hidden_failure "commit-hook-fail output" "$rtk_out" "$raw_exit"
assert_critical_preserved "hook error preserved" "pre-commit" "$rtk_out" "$raw_out"

print_summary "git commit hook fail"
