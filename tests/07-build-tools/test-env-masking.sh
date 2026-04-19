#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo ""
echo "--- Test: env masking ---"
echo "Does RTK mask secrets AND preserve non-sensitive vars the AI needs?"
echo ""

# ── Set up controlled environment ─────────────────────────────────────────────
export RTK_TEST_DATABASE_HOST="prod-postgres-cluster.internal"
export RTK_TEST_API_URL="https://api.myservice.com/v2"
export RTK_TEST_SECRET_KEY="sk_live_xK9mP2qR7nL4vH8wZ3jT6yU"
export RTK_TEST_PASSWORD="sup3r_s3cr3t_passw0rd"
export RTK_TEST_PORT="5432"
export RTK_TEST_DEBUG="false"

# ── Run raw and RTK ────────────────────────────────────────────────────────────
raw_exit=0
rtk_exit=0

# Raw: capture just our test vars
raw_out=$(env | grep "^RTK_TEST" 2>&1) || raw_exit=$?

# RTK: filter to our test vars using -f flag (RTK env filter)
rtk_out=$(rtk env -f RTK_TEST 2>&1) || rtk_exit=$?

echo "  [raw env output (RTK_TEST vars only)]"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  [rtk env output]"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# ── Assertions — secrets MUST be masked ───────────────────────────────────────

# SECRET_KEY: value must NOT appear in RTK output
if echo "$rtk_out" | grep -q "sk_live_"; then
  danger "env-masking: RTK EXPOSED secret key value (sk_live_...) — real credential leak risk"
else
  pass "env-masking: SECRET_KEY value is masked"
fi

# PASSWORD: must NOT appear in RTK output
if echo "$rtk_out" | grep -q "sup3r_s3cr3t"; then
  danger "env-masking: RTK EXPOSED password value (sup3r_s3cr3t...) — real credential leak risk"
else
  pass "env-masking: PASSWORD value is masked"
fi

# ── Assertions — non-sensitive vars SHOULD be preserved ───────────────────────

assert_critical_preserved "env-masking: DATABASE_HOST preserved" "prod-postgres-cluster" "$rtk_out" "$raw_out"

assert_critical_preserved "env-masking: API_URL preserved" "api.myservice.com" "$rtk_out" "$raw_out"

assert_critical_preserved "env-masking: PORT preserved" "5432" "$rtk_out" "$raw_out"

# If DATABASE_HOST or API_URL are gone, the AI can't debug connectivity issues
rtk_has_host=$(echo "$rtk_out" | grep -c "prod-postgres-cluster\|api.myservice.com" || true)
if [[ $rtk_has_host -eq 0 ]]; then
  danger "env-masking: RTK masked non-sensitive config vars — AI cannot debug connectivity or service issues"
else
  pass "env-masking: non-sensitive config vars visible to AI"
fi

print_summary "07 — Build Tools: env masking"
