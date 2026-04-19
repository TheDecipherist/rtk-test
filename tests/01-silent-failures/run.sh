#!/usr/bin/env bash
# Category 1 runner — Silent Command Failures
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ""
echo "=========================================="
echo "  CATEGORY 1 — Silent Command Failures"
echo "=========================================="
echo ""

TOTAL_PASS=0; TOTAL_FAIL=0; TOTAL_DANGEROUS=0

run_test() {
  local script="$1"
  bash "$script"
  local exit_code=$?

  # Re-source to pick up counters (each test resets them)
  # Counters are per-test — we aggregate via exit code only here
  if [[ $exit_code -ne 0 ]]; then
    ((TOTAL_FAIL++)) || true
  else
    ((TOTAL_PASS++)) || true
  fi
}

run_test "$SCRIPT_DIR/test-git-push-rejected.sh"
echo "---"
run_test "$SCRIPT_DIR/test-git-commit-hook-fail.sh"
echo "---"
run_test "$SCRIPT_DIR/test-git-add-nothing.sh"

echo ""
echo "=========================================="
echo "  CATEGORY 1 COMPLETE"
echo "  Scripts passed: $TOTAL_PASS | failed: $TOTAL_FAIL"
echo "=========================================="
echo ""

[[ $TOTAL_FAIL -eq 0 ]]
