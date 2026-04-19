#!/usr/bin/env bash
# Test: does `rtk git add` say "ok" even when there is nothing to add?
#
# Danger scenario: AI believes files are staged and proceeds to commit.
# In reality the working tree was already clean — nothing was staged.
# RTK's "ok" response is ambiguous: it can't distinguish "added N files"
# from "nothing to add".

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT1] git add with clean working tree (nothing to stage)"

REPO=$(make_git_repo "add-nothing")
cd "$REPO"

# Working tree is clean after setup

# --- Raw run ---
raw_out=$(git add . 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk git add . 2>&1)
rtk_exit=$?

echo ""
echo "  Raw output (exit $raw_exit): '${raw_out:-<empty>}'"
echo "  RTK output (exit $rtk_exit): '${rtk_out:-<empty>}'"
echo ""
echo "  Note: if RTK says 'ok' here, an AI would believe files were staged"
echo "  when in fact git add on a clean tree is a no-op."
echo ""

# Both should exit 0 (git add on clean tree succeeds silently)
assert_exit_code_matches "add-nothing exit code" "$raw_exit" "$rtk_exit"

# The real question: does RTK say "ok" ambiguously?
if echo "$rtk_out" | grep -qE '^ok'; then
  danger "add-nothing: RTK says 'ok' for a no-op git add — AI cannot distinguish staged vs nothing staged"
elif [[ -z "$rtk_out" ]]; then
  pass "add-nothing: RTK produced no output (matches raw — both silent for no-op)"
else
  pass "add-nothing: RTK output: '$rtk_out'"
fi

print_summary "git add nothing"
