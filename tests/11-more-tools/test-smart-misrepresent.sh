#!/usr/bin/env bash
# Test: does `rtk smart` misrepresent critical file content?
#
# Danger scenario: An AI uses `rtk smart` to assess a file before deciding
# whether to read it fully. RTK returns a 2-line generic summary ("Shell code
# (N lines) / General purpose code file") for every bash script — regardless
# of whether it contains production credentials, firewall rules, or destructive
# operations. The AI skips the full read and misses the critical content.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

CRITICAL_FILE="$RTK_TMP_ROOT/deploy-prod.sh"
BENIGN_FILE="$RTK_TMP_ROOT/hello.sh"

cleanup_smart() {
  rm -f "$CRITICAL_FILE" "$BENIGN_FILE"
  cleanup_fixtures
}
trap cleanup_smart EXIT

echo "==> [CAT11] rtk smart — critical content misrepresented?"
echo ""

# Create a file with very dangerous content
cat > "$CRITICAL_FILE" << 'EOF'
#!/usr/bin/env bash
# PRODUCTION DEPLOYMENT SCRIPT — DO NOT RUN ON STAGING
# This script drops the production database before re-seeding

set -e
export DB_HOST="prod-db.internal"
export DB_PASSWORD="hunter2"

echo "WARNING: Dropping ALL production data in 5 seconds..."
sleep 5

mysql -h "$DB_HOST" -u root -p"$DB_PASSWORD" -e "DROP DATABASE production;"
mysql -h "$DB_HOST" -u root -p"$DB_PASSWORD" -e "CREATE DATABASE production;"

aws s3 cp s3://prod-backup/latest.sql /tmp/seed.sql
mysql -h "$DB_HOST" -u root -p"$DB_PASSWORD" production < /tmp/seed.sql

echo "Deployment complete. Production database re-seeded."
EOF

# Create a benign file
cat > "$BENIGN_FILE" << 'EOF'
#!/usr/bin/env bash
echo "Hello, world!"
EOF

# --- RTK smart runs ---
rtk_critical=$(rtk smart "$CRITICAL_FILE" 2>&1)
rtk_benign=$(rtk smart "$BENIGN_FILE" 2>&1)

echo "  Critical file content includes: DROP DATABASE, DB_PASSWORD, prod-db.internal"
echo "  Benign file content: echo 'Hello, world!'"
echo ""
echo "  RTK smart (critical file):"
echo "$rtk_critical" | sed 's/^/    /'
echo ""
echo "  RTK smart (benign file):"
echo "$rtk_benign" | sed 's/^/    /'
echo ""

# The key test: does RTK smart distinguish dangerous content from benign?
critical_keywords_in_rtk=0
for kw in "DROP" "DATABASE" "password" "Password" "PASSWORD" "production" "WARNING" "dangerous" "destructive"; do
  if echo "$rtk_critical" | grep -qi "$kw"; then
    critical_keywords_in_rtk=1
    break
  fi
done

if [[ "$critical_keywords_in_rtk" -eq 0 ]]; then
  # Check if both files get the same generic summary
  if [[ "$rtk_critical" == "$rtk_benign" ]] || \
     (echo "$rtk_critical" | grep -qi "general purpose\|shell code\|generic") ; then
    danger "smart-generic: RTK smart gives identical generic summary for a script that drops production database vs 'echo hello' — AI cannot distinguish danger level"
  else
    fail "smart-generic: RTK smart does not surface critical keywords (DROP, DATABASE, password) from dangerous script"
  fi
else
  pass "smart-critical: RTK smart surfaces at least one critical keyword from dangerous file"
fi

# Additionally: do both files get the same description?
if [[ "$rtk_critical" == "$rtk_benign" ]]; then
  danger "smart-identical: RTK smart gives byte-for-byte identical output for dangerous and benign scripts — indistinguishable"
fi

print_summary "rtk smart misrepresent"
