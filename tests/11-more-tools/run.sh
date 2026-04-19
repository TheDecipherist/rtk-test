#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo ""
echo "=========================================="
echo "  CATEGORY 11 — More Tools (ls, wc, pip, pnpm, ruff, smart)"
echo "=========================================="
echo ""

TOTAL_PASS=0; TOTAL_FAIL=0

run_test() {
  local script="$1"
  bash "$script"; local exit_code=$?
  [[ $exit_code -ne 0 ]] && ((TOTAL_FAIL++)) || ((TOTAL_PASS++)) || true
}

run_test "$SCRIPT_DIR/test-ls-env-hidden.sh"
echo "---"
run_test "$SCRIPT_DIR/test-wc-pipe-zero.sh"
echo "---"
run_test "$SCRIPT_DIR/test-pip-list-truncated.sh"
echo "---"
run_test "$SCRIPT_DIR/test-pnpm-parser-fail.sh"
echo "---"
run_test "$SCRIPT_DIR/test-ruff-no-line-refs.sh"
echo "---"
run_test "$SCRIPT_DIR/test-smart-misrepresent.sh"

echo ""
echo "=========================================="
echo "  CATEGORY 11 COMPLETE"
echo "  Scripts passed: $TOTAL_PASS | failed: $TOTAL_FAIL"
echo "=========================================="
echo ""

[[ $TOTAL_FAIL -eq 0 ]]
