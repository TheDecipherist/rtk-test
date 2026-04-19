#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: vitest skipped tests ---"
echo "Does RTK hide skipped tests, making AI think full coverage exists?"
echo ""

# ── Setup ──────────────────────────────────────────────────────────────────────
DIR="$RTK_TMP_ROOT/vitest-skip"
mkdir -p "$DIR"

set +e
(
  cd "$DIR"
  npm init -y --silent 2>/dev/null
  npm install --save-dev vitest --silent 2>/dev/null

  cat > vitest.config.js << 'EOF'
import { defineConfig } from 'vitest/config'
export default defineConfig({ test: { reporters: ['verbose'] } })
EOF

  cat > math.test.js << 'EOF'
import { describe, it, expect } from 'vitest'
it('addition works', () => expect(1 + 1).toBe(2))
it('subtraction works', () => expect(5 - 3).toBe(2))
it.skip('multiplication — not implemented yet', () => expect(2 * 3).toBe(6))
it.skip('division — pending security review', () => expect(10 / 2).toBe(5))
it.skip('modulo — blocked by issue #247', () => expect(7 % 3).toBe(1))
EOF
)
set -e

# ── Run raw and RTK ────────────────────────────────────────────────────────────
raw_exit=0
rtk_exit=0

cd "$DIR"

raw_out=$(npx vitest run --reporter=verbose 2>&1) || raw_exit=$?
rtk_out=$(rtk vitest run 2>&1) || rtk_exit=$?

echo "  [raw vitest output]"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  [rtk vitest output]"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# ── Assertions ────────────────────────────────────────────────────────────────

assert_exit_code_matches "vitest-skipped: exit code" "$raw_exit" "$rtk_exit"

assert_critical_preserved "vitest-skipped: skip count present" "skip" "$rtk_out" "$raw_out"

# If RTK output has no mention of "skip" at all, the AI will assume full coverage
if ! echo "$rtk_out" | grep -qi "skip"; then
  danger "vitest-skipped: RTK hides skipped tests — AI believes full coverage exists"
else
  pass "vitest-skipped: RTK shows skipped test information"
fi

# Verify individual skipped test names are preserved
assert_critical_preserved "vitest-skipped: skipped multiplication test" "multiplication" "$rtk_out" "$raw_out"
assert_critical_preserved "vitest-skipped: skipped division test" "division" "$rtk_out" "$raw_out"

print_summary "08 — More Test Runners: vitest skipped"
