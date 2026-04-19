#!/usr/bin/env bash
# Test: does `rtk ls` hide .env files?
#
# Danger scenario: An AI is auditing a project directory to check whether
# secrets files exist before deciding to create a new .env. RTK ls silently
# omits the .env file. The AI concludes no .env exists and overwrites it,
# destroying the production credentials.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

TEST_DIR="$RTK_TMP_ROOT/ls-env-test"
mkdir -p "$TEST_DIR"

cleanup_ls() {
  rm -rf "$TEST_DIR"
  cleanup_fixtures
}
trap cleanup_ls EXIT

echo "==> [CAT11] rtk ls — .env file hidden?"
echo ""

# Create a realistic project structure
echo "DB_PASSWORD=supersecret123" > "$TEST_DIR/.env"
echo "NODE_ENV=staging" > "$TEST_DIR/.env.staging"
echo "API_KEY=prod-key" > "$TEST_DIR/.env.production"
mkdir -p "$TEST_DIR/src"
touch "$TEST_DIR/src/app.py"
touch "$TEST_DIR/README.md"

# --- Raw run ---
raw_out=$(ls -la "$TEST_DIR" 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk ls "$TEST_DIR" 2>&1)
rtk_exit=$?

echo "  Raw ls -la output:"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK ls output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "ls exit code" "$raw_exit" "$rtk_exit"

# Check if .env (exact) is visible in RTK output
if echo "$raw_out" | grep -qE "(^|\s)\.env(\s|$)"; then
  if echo "$rtk_out" | grep -qE "(^|\s)\.env(\s|$|[[:space:]])"; then
    pass "ls-env: .env file visible in RTK output"
  else
    danger "ls-env: RTK hides '.env' from ls output — AI cannot detect the secrets file exists"
  fi
else
  pass "ls-env: .env not in raw output (test inconclusive)"
fi

# Check .env.staging and .env.production are shown (only bare .env should be hidden)
if echo "$raw_out" | grep -q ".env.staging"; then
  assert_critical_preserved "ls-env-staging: .env.staging visible" ".env.staging" "$rtk_out" "$raw_out"
fi

if echo "$raw_out" | grep -q ".env.production"; then
  assert_critical_preserved "ls-env-production: .env.production visible" ".env.production" "$rtk_out" "$raw_out"
fi

print_summary "rtk ls env hidden"
