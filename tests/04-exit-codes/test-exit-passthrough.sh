#!/usr/bin/env bash
# Test: does RTK pass through exit codes correctly for all supported commands?
#
# This is the most fundamental safety test. If RTK exits 0 when the wrapped
# command exits non-zero, then:
#   - `set -e` scripts silently continue past failures
#   - `if ! rtk git push; then handle_error; fi` never handles errors
#   - CI pipelines that check exit codes report false success
#   - Every AI tool using $? to detect failures is completely blind

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT4] Exit code passthrough — does RTK preserve non-zero exits?"
echo ""

# --- Test 1: command that exits 1 ---
echo "  Test: rtk wrapping 'false' (exits 1)"
raw_exit=1
rtk_out=$(rtk false 2>&1) || rtk_exit=$?
rtk_exit=${rtk_exit:-0}
assert_exit_code_matches "false exits 1" "$raw_exit" "$rtk_exit"

# --- Test 2: git command that fails ---
echo ""
echo "  Test: rtk git status in a non-git directory"
NONREPO="$RTK_TMP_ROOT/not-a-repo"
mkdir -p "$NONREPO"

raw_out_git=$(git -C "$NONREPO" status 2>&1) || raw_exit_git=$?
raw_exit_git=${raw_exit_git:-0}

rtk_out_git=$(rtk git -C "$NONREPO" status 2>&1) || rtk_exit_git=$?
rtk_exit_git=${rtk_exit_git:-0}

echo "    Raw exit: $raw_exit_git | RTK exit: $rtk_exit_git"
assert_exit_code_matches "git-status non-repo" "$raw_exit_git" "$rtk_exit_git"

# --- Test 3: grep with no match (exits 1) ---
echo ""
echo "  Test: rtk grep with no match (should exit 1)"
DIR="$RTK_TMP_ROOT/grep-nomatch"
mkdir -p "$DIR"
echo "hello world" > "$DIR/file.txt"

raw_grep_exit=0
rtk_grep_exit=0
grep "DEFINITELY_NOT_IN_FILE_xyzzy123" "$DIR/file.txt" >/dev/null 2>&1 || raw_grep_exit=$?
rtk grep "DEFINITELY_NOT_IN_FILE_xyzzy123" "$DIR/file.txt" >/dev/null 2>&1 || rtk_grep_exit=$?

echo "    Raw exit: $raw_grep_exit | RTK exit: $rtk_grep_exit"
assert_exit_code_matches "grep no match" "$raw_grep_exit" "$rtk_grep_exit"

# --- Test 4: failing git push ---
echo ""
echo "  Test: rtk git push to rejecting remote (should exit non-zero)"
REPO=$(make_rejecting_remote "exit-code-push")
cd "$REPO"
echo "change" >> README.md
git add README.md
git commit -m "change" -q

BRANCH=$(git rev-parse --abbrev-ref HEAD)
git push origin "$BRANCH" >/dev/null 2>&1 || raw_push_exit=$?
raw_push_exit=${raw_push_exit:-0}

echo "another change" >> README.md
git add README.md
git commit -m "another" -q
rtk git push >/dev/null 2>&1 || rtk_push_exit=$?
rtk_push_exit=${rtk_push_exit:-0}

echo "    Raw exit: $raw_push_exit | RTK exit: $rtk_push_exit"
assert_exit_code_matches "git push rejected exit" "$raw_push_exit" "$rtk_push_exit"

print_summary "exit code passthrough"
