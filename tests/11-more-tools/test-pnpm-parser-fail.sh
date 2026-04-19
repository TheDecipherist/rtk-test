#!/usr/bin/env bash
# Test: does `rtk pnpm list` parser failure hide all packages?
#
# Danger scenario: An AI is auditing dependencies in a pnpm monorepo to check
# for a vulnerable package. RTK's pnpm parser fails silently and outputs raw
# JSON showing only {"path": "...", "private": false} — no package information
# at all. The AI sees no packages, concludes the vulnerability doesn't apply,
# and skips the patch.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

# Need a directory with pnpm packages
PROJECT_DIR="$RTK_TMP_ROOT/pnpm-test"
mkdir -p "$PROJECT_DIR"

cleanup_pnpm() {
  rm -rf "$PROJECT_DIR"
  cleanup_fixtures
}
trap cleanup_pnpm EXIT

echo "==> [CAT11] rtk pnpm list — parser failure hides packages?"
echo ""

# Create a minimal pnpm project with real packages
cd "$PROJECT_DIR"
cat > package.json << 'EOF'
{
  "name": "test-project",
  "version": "1.0.0",
  "dependencies": {
    "lodash": "^4.17.21",
    "chalk": "^4.1.2"
  }
}
EOF

# Install packages
echo "  Installing pnpm packages (lodash, chalk)..."
pnpm install --silent 2>/dev/null || npm install --silent 2>/dev/null
echo ""

# --- Raw run ---
raw_out=$(pnpm list 2>&1)
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk pnpm list 2>&1)
rtk_exit=$?

echo "  Raw pnpm list output:"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  RTK pnpm list output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "pnpm list exit code" "$raw_exit" "$rtk_exit"

# Check for RTK parser failure indicator
if echo "$rtk_out" | grep -q "PASSTHROUGH.*parser.*fail\|All parsing tiers failed"; then
  danger "pnpm-parser: RTK announces parser failure — output is raw JSON with no package names"
fi

# Check if known packages (lodash, chalk) are visible
assert_critical_preserved "pnpm-lodash" "lodash" "$rtk_out" "$raw_out"
assert_critical_preserved "pnpm-chalk" "chalk" "$rtk_out" "$raw_out"

# Check if RTK output is useless JSON instead of readable package list
if echo "$rtk_out" | grep -q '"path"' && ! echo "$rtk_out" | grep -qi "lodash\|chalk"; then
  danger "pnpm-json-dump: RTK returns raw JSON project metadata instead of package list — AI cannot see installed packages"
fi

print_summary "rtk pnpm parser fail"
