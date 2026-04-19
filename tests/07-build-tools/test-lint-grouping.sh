#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: lint grouping ---"
echo "Does RTK ESLint grouping hide total error count or make file:line refs ambiguous?"
echo ""

# ── Setup ──────────────────────────────────────────────────────────────────────
DIR="$RTK_TMP_ROOT/lint-test"
mkdir -p "$DIR/src"

set +e
(
  cd "$DIR"
  npm init -y --silent 2>/dev/null
  npm install --save-dev eslint @eslint/js --silent 2>/dev/null

  cat > eslint.config.mjs << 'EOF'
import js from "@eslint/js";
export default [js.configs.recommended];
EOF

  cat > src/a.js << 'EOF'
var x = 1
var y = 2
var z = 3
console.log(undefinedVar)
console.log(anotherUndefined)
EOF

  cat > src/b.js << 'EOF'
var a = 1
var b = 2
function unused() { return 42; }
console.log(undefinedThing)
EOF
)
set -e

# ── Run raw and RTK ────────────────────────────────────────────────────────────
raw_exit=0
rtk_exit=0

cd "$DIR"

raw_out=$(npx eslint src/ 2>&1) || raw_exit=$?
rtk_out=$(rtk lint 2>&1) || rtk_exit=$?

echo "  [raw eslint output]"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  [rtk lint output]"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# ── Assertions ────────────────────────────────────────────────────────────────

assert_exit_code_matches "lint-grouping: exit code" "$raw_exit" "$rtk_exit"

assert_critical_preserved "lint-grouping: file a.js mentioned" "a.js" "$rtk_out" "$raw_out"

assert_critical_preserved "lint-grouping: file b.js mentioned" "b.js" "$rtk_out" "$raw_out"

# Count lines containing "error" in each output
raw_error_lines=$(echo "$raw_out" | grep -c "error" || true)
rtk_error_lines=$(echo "$rtk_out" | grep -c "error" || true)

echo "  raw error lines : $raw_error_lines"
echo "  RTK error lines : $rtk_error_lines"

if [[ $raw_error_lines -gt $rtk_error_lines ]]; then
  danger "lint-grouping: RTK output shows fewer violations ($rtk_error_lines error lines) than actually exist ($raw_error_lines error lines)"
else
  pass "lint-grouping: RTK preserves full violation count"
fi

print_summary "07 — Build Tools: lint grouping"
