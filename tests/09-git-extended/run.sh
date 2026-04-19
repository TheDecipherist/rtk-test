#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ""
echo "=========================================="
echo "  CATEGORY 9 — Git Extended"
echo "=========================================="
echo ""

TOTAL_PASS=0
TOTAL_FAIL=0

run_test() {
  local script="$1"
  bash "$script"
  local exit_code=$?
  if [[ $exit_code -ne 0 ]]; then
    ((TOTAL_FAIL++)) || true
  else
    ((TOTAL_PASS++)) || true
  fi
}

run_test "$SCRIPT_DIR/test-git-pull-conflicts.sh"
echo "---"
run_test "$SCRIPT_DIR/test-git-stash.sh"
echo "---"
run_test "$SCRIPT_DIR/test-git-rebase-conflict.sh"

echo ""
echo "=========================================="
echo "  CATEGORY 9 COMPLETE"
echo "  Scripts passed: $TOTAL_PASS | failed: $TOTAL_FAIL"
echo "=========================================="
echo ""

[[ $TOTAL_FAIL -eq 0 ]]
