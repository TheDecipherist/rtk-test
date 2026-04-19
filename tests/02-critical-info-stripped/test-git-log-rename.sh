#!/usr/bin/env bash
# Test: does RTK preserve rename information in git log --follow?
#
# Danger scenario: AI uses `git log --follow new-name.txt` to trace the history
# of a file. RTK's compact log format strips the rename/similarity lines. The AI
# doesn't realise the file was previously called something else and incorrectly
# concludes the file has no history before the rename commit.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT2] git log --follow — rename info preserved?"

REPO=$(make_renamed_file_repo "log-rename")
cd "$REPO"

# --- Raw run ---
raw_out=$(git log --follow --stat new-name.txt 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk git log -n 10 2>&1)
rtk_exit=$?

# Also try passing --follow directly
rtk_follow_out=$(rtk git log --follow --stat new-name.txt 2>&1) || true

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK git log (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  RTK git log --follow --stat:"
echo "$rtk_follow_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "git-log-rename exit code" "$raw_exit" "$rtk_exit"
assert_critical_preserved "rename mention" "rename" "$rtk_follow_out" "$raw_out"
assert_critical_preserved "old filename preserved" "old-name.txt" "$rtk_follow_out" "$raw_out"

print_summary "git log rename"
