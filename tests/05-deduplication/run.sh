#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ""
echo "=========================================="
echo "  CATEGORY 5 — Deduplication Danger"
echo "=========================================="
echo ""

TOTAL_PASS=0; TOTAL_FAIL=0

run_test() {
  local script="$1"
  bash "$script"
  local exit_code=$?
  [[ $exit_code -ne 0 ]] && ((TOTAL_FAIL++)) || ((TOTAL_PASS++)) || true
}

run_test "$SCRIPT_DIR/test-log-dedup.sh"
echo "---"
run_test "$SCRIPT_DIR/test-docker-logs-dedup.sh"

echo ""
echo "=========================================="
echo "  CATEGORY 5 COMPLETE"
echo "  Scripts passed: $TOTAL_PASS | failed: $TOTAL_FAIL"
echo "=========================================="

[[ $TOTAL_FAIL -eq 0 ]]
