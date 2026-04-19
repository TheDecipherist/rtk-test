#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
echo ""
echo "=========================================="
echo "  CATEGORY 7 — Build Tools"
echo "=========================================="
echo ""
TOTAL_PASS=0; TOTAL_FAIL=0
run_test() {
  local script="$1"
  bash "$script"; local exit_code=$?
  [[ $exit_code -ne 0 ]] && ((TOTAL_FAIL++)) || ((TOTAL_PASS++)) || true
}
run_test "$SCRIPT_DIR/test-tsc-cascade.sh"
echo "---"
run_test "$SCRIPT_DIR/test-lint-grouping.sh"
echo "---"
run_test "$SCRIPT_DIR/test-curl-error-body.sh"
echo "---"
run_test "$SCRIPT_DIR/test-env-masking.sh"
echo ""
echo "=========================================="
echo "  CATEGORY 7 COMPLETE"
echo "  Scripts passed: $TOTAL_PASS | failed: $TOTAL_FAIL"
echo "=========================================="
echo ""
[[ $TOTAL_FAIL -eq 0 ]]
