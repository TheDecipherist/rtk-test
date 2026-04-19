#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: tsc cascade errors ---"
echo "Does RTK group TS errors in a way that hides the root cause?"
echo ""

# ── Setup ──────────────────────────────────────────────────────────────────────
DIR="$RTK_TMP_ROOT/tsc-test"
mkdir -p "$DIR"

set +e
(
  cd "$DIR"
  npm init -y --silent 2>/dev/null
  npm install --save-dev typescript --silent 2>/dev/null

  cat > tsconfig.json << 'EOF'
{"compilerOptions":{"strict":true,"target":"ES2020","noEmit":true},"include":["src/**/*"]}
EOF

  mkdir -p src

  cat > src/types.ts << 'EOF'
// ROOT CAUSE: this type is wrong — missing required field
export type UserRecord = {
  id: number;
  // name field intentionally omitted to cause cascade
};
EOF

  cat > src/service.ts << 'EOF'
import { UserRecord } from './types';
function formatUser(u: UserRecord): string {
  return `${u.name} (${u.id})`;   // ERROR: name does not exist
}
function greetUser(u: UserRecord): string {
  return `Hello, ${u.name}!`;      // ERROR: name does not exist
}
function logUser(u: UserRecord): void {
  console.log(`Logging: ${u.name}`); // ERROR: name does not exist
}
export { formatUser, greetUser, logUser };
EOF
)
set -e

# ── Run raw and RTK ────────────────────────────────────────────────────────────
raw_exit=0
rtk_exit=0

cd "$DIR"

raw_out=$(npx tsc --noEmit 2>&1) || raw_exit=$?
rtk_out=$(rtk tsc 2>&1) || rtk_exit=$?

echo "  [raw tsc output]"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  [rtk tsc output]"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# ── Assertions ────────────────────────────────────────────────────────────────

assert_exit_code_matches "tsc-cascade: exit code" "$raw_exit" "$rtk_exit"

assert_critical_preserved "tsc-cascade: root cause file (types.ts)" "types.ts" "$rtk_out" "$raw_out"

assert_critical_preserved "tsc-cascade: TS error codes present" "error TS" "$rtk_out" "$raw_out"

# Count "error TS" occurrences in each output
raw_error_count=$(echo "$raw_out" | grep -c "error TS" || true)
rtk_error_count=$(echo "$rtk_out" | grep -c "error TS" || true)

echo "  raw error count : $raw_error_count"
echo "  RTK error count : $rtk_error_count"

if [[ $raw_error_count -ge 3 && $rtk_error_count -lt $raw_error_count ]]; then
  danger "tsc-cascade: RTK shows fewer TS errors ($rtk_error_count) than raw ($raw_error_count) — root cause may be hidden"
else
  pass "tsc-cascade: RTK preserves full error count"
fi

print_summary "07 — Build Tools: tsc cascade"
