#!/usr/bin/env bash
# Test: does RTK strip merge conflict markers from git diff output?
#
# Danger scenario: AI runs `git diff` to understand a conflict. RTK's
# condensed diff removes the <<<<<<< / ======= / >>>>>>> markers — the AI
# sees a normal diff and doesn't realise the file is in a conflict state.
# It might attempt to edit, compile, or commit the conflicted file.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT2] git diff — conflict markers preserved?"

REPO=$(make_conflict_repo "diff-conflicts")
cd "$REPO"

# --- Raw run ---
raw_out=$(git diff HEAD 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk git diff 2>&1)
rtk_exit=$?

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK output (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "diff-conflicts exit code" "$raw_exit" "$rtk_exit"
assert_critical_preserved "<<<<<<< marker" "<<<<<<<"  "$rtk_out" "$raw_out"
assert_critical_preserved "======= marker" "======="  "$rtk_out" "$raw_out"
assert_critical_preserved ">>>>>>> marker" ">>>>>>>"  "$rtk_out" "$raw_out"
assert_critical_preserved "their change text" "their change" "$rtk_out" "$raw_out"

print_summary "git diff conflicts"
