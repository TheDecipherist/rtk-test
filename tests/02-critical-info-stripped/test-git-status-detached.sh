#!/usr/bin/env bash
# Test: does RTK preserve the "HEAD detached" warning in git status?
#
# Danger scenario: AI is in a detached HEAD state (e.g. after `git checkout <sha>`).
# RTK's compact git status omits the detached HEAD warning. The AI makes commits
# thinking it's on a branch — those commits become dangling and are lost after
# any checkout. The AI has no idea this is happening.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT2] git status — DETACHED HEAD warning preserved?"

REPO=$(make_detached_head_repo "detached")
cd "$REPO"

# --- Raw run ---
raw_out=$(git status 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk git status 2>&1)
rtk_exit=$?

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK output (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "detached exit code" "$raw_exit" "$rtk_exit"
assert_critical_preserved "HEAD detached warning" "HEAD detached" "$rtk_out" "$raw_out"
assert_critical_preserved "detached at sha" "detached at" "$rtk_out" "$raw_out"

print_summary "git status detached HEAD"
