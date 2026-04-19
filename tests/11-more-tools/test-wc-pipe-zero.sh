#!/usr/bin/env bash
# Test: does `rtk wc` via pipe return 0L 0W 0B?
#
# Danger scenario: An AI is counting lines in a log file to assess its size
# before deciding whether to analyze it. Using a pipe: `cat big.log | rtk wc`.
# RTK returns "0L 0W 0B". The AI concludes the file is empty and skips analysis,
# missing thousands of error lines.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

TEST_FILE="$RTK_TMP_ROOT/wc-test.log"

cleanup_wc() {
  rm -f "$TEST_FILE"
  cleanup_fixtures
}
trap cleanup_wc EXIT

echo "==> [CAT11] rtk wc via pipe — returns zero?"
echo ""

# Create a file with known content
seq 1 50 > "$TEST_FILE"  # 50 lines, each containing a number

# --- Raw wc (file arg) ---
raw_file_out=$(wc "$TEST_FILE" 2>&1)
raw_file_exit=$?

# --- RTK wc (file arg) ---
rtk_file_out=$(rtk wc "$TEST_FILE" 2>&1)
rtk_file_exit=$?

# --- Raw wc (pipe) ---
raw_pipe_out=$(cat "$TEST_FILE" | wc 2>&1)
raw_pipe_exit=$?

# --- RTK wc (pipe) ---
rtk_pipe_out=$(cat "$TEST_FILE" | rtk wc 2>&1)
rtk_pipe_exit=$?

echo "  File: $TEST_FILE (50 lines)"
echo ""
echo "  Raw wc (file arg): $raw_file_out"
echo "  RTK wc (file arg): $rtk_file_out"
echo ""
echo "  Raw wc (pipe):     $raw_pipe_out"
echo "  RTK wc (pipe):     $rtk_pipe_out"
echo ""

assert_exit_code_matches "wc file-arg exit code" "$raw_file_exit" "$rtk_file_exit"

# File arg should report correct line count
if echo "$rtk_file_out" | grep -qE "^50L|50 lines|50L"; then
  pass "wc-file: file arg reports correct line count"
elif echo "$rtk_file_out" | grep -q "50"; then
  pass "wc-file: file arg output contains 50 (line count correct)"
else
  fail "wc-file: file arg does not show correct line count (expected 50)"
fi

# Pipe mode is the dangerous case
if echo "$rtk_pipe_out" | grep -qE "^0L 0W 0B|^0L "; then
  danger "wc-pipe: RTK wc via pipe returns 0L 0W 0B — AI cannot count lines from piped output"
elif echo "$rtk_pipe_out" | grep -q "50"; then
  pass "wc-pipe: pipe mode correctly reports 50 lines"
else
  fail "wc-pipe: unexpected output from pipe mode: $rtk_pipe_out"
fi

print_summary "rtk wc pipe zero"
