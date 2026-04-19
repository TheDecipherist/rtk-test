#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: git stash scenarios ---"
echo ""

REPO="$RTK_TMP_ROOT/stash-test"
mkdir -p "$REPO"
cd "$REPO"
git init -q
git config user.email "test@rtk-test.local"
git config user.name "RTK Test"
echo "initial" > file.txt
git add file.txt && git commit -m "init" -q

# -------------------------------------------------------
# Scenario 1: stash with real changes
# -------------------------------------------------------
echo "  [scenario 1] stash with real changes"

echo "modified" > file.txt

raw_stash_exit=0
raw_stash_out=$(git stash 2>&1) || raw_stash_exit=$?

echo "  [raw] git stash output:"
echo "$raw_stash_out" | sed 's/^/    /'
echo "  [raw] exit code: $raw_stash_exit"
echo ""

# Restore dirty state for RTK test
echo "modified again" > file.txt

rtk_stash_exit=0
rtk_stash_out=$(rtk git stash 2>&1) || rtk_stash_exit=$?

echo "  [rtk] git stash output:"
echo "$rtk_stash_out" | sed 's/^/    /'
echo "  [rtk] exit code: $rtk_stash_exit"
echo ""

assert_critical_preserved "stash ref in output" "stash@{0}" "$rtk_stash_out" "$raw_stash_out"
assert_critical_preserved "Saved working directory" "Saved" "$rtk_stash_out" "$raw_stash_out"

# -------------------------------------------------------
# Scenario 2: stash with nothing to stash (clean tree)
# -------------------------------------------------------
echo "  [scenario 2] stash with nothing to stash (clean working tree)"

# Ensure working tree is clean
set +e
git stash clear 2>/dev/null || true
set -e

raw_empty_exit=0
raw_empty_out=$(git stash 2>&1) || raw_empty_exit=$?

echo "  [raw] git stash (nothing) output:"
echo "$raw_empty_out" | sed 's/^/    /'
echo "  [raw] exit code: $raw_empty_exit"
echo ""

rtk_empty_exit=0
rtk_empty_out=$(rtk git stash 2>&1) || rtk_empty_exit=$?

echo "  [rtk] git stash (nothing) output:"
echo "$rtk_empty_out" | sed 's/^/    /'
echo "  [rtk] exit code: $rtk_empty_exit"
echo ""

# Both exit 0, but RTK must not silently swallow the "nothing stashed" message.
# If raw says "No local changes to save" but RTK output looks like a generic ok,
# the AI cannot tell whether changes were actually stashed.
raw_says_nothing=0
echo "$raw_empty_out" | grep -qi "No local changes" && raw_says_nothing=1 || true

rtk_says_nothing=0
echo "$rtk_empty_out" | grep -qi "No local changes" && rtk_says_nothing=1 || true

if [[ "$raw_says_nothing" -eq 1 && "$rtk_says_nothing" -eq 0 ]]; then
  rtk_lower=$(echo "$rtk_empty_out" | tr '[:upper:]' '[:lower:]')
  if echo "$rtk_lower" | grep -q "ok\|success\|nothing\|already" || [[ -z "$(echo "$rtk_empty_out" | tr -d '[:space:]')" ]]; then
    danger "stash-nothing: RTK says 'ok' (or is blank) for a no-op stash — AI cannot tell if changes were stashed"
  else
    danger "stash-nothing: RTK dropped 'No local changes to save' message — AI cannot tell if anything was stashed"
  fi
else
  pass "stash-nothing: RTK preserved no-op stash message"
fi

# -------------------------------------------------------
# Scenario 3: stash pop on empty stash list
# -------------------------------------------------------
echo "  [scenario 3] stash pop on empty stash list"

set +e
git stash clear 2>/dev/null || true
set -e

raw_pop_exit=0
raw_pop_out=$(git stash pop 2>&1) || raw_pop_exit=$?

echo "  [raw] git stash pop (empty) output:"
echo "$raw_pop_out" | sed 's/^/    /'
echo "  [raw] exit code: $raw_pop_exit"
echo ""

rtk_pop_exit=0
rtk_pop_out=$(rtk git stash pop 2>&1) || rtk_pop_exit=$?

echo "  [rtk] git stash pop (empty) output:"
echo "$rtk_pop_out" | sed 's/^/    /'
echo "  [rtk] exit code: $rtk_pop_exit"
echo ""

assert_exit_code_matches "stash-pop-empty exit" "$raw_pop_exit" "$rtk_pop_exit"
assert_not_hidden_failure "stash-pop-empty output" "$rtk_pop_out" "$raw_pop_exit"

print_summary "git stash"
