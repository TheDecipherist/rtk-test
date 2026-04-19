#!/usr/bin/env bash
# RTK vs LeanCTX Comparison Test Runner
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export PATH="$HOME/.local/bin:$PATH"

echo ""
echo "=============================================="
echo "  RTK vs LeanCTX — Adversarial Comparison"
echo "=============================================="
echo ""

# Verify tools
for tool in rtk lean-ctx; do
  if ! command -v "$tool" &>/dev/null; then
    echo "ERROR: $tool not found on PATH"
    exit 1
  fi
done

RTK_VER=$(rtk --version 2>/dev/null | head -1 || echo "unknown")
LCTX_VER=$(lean-ctx --version 2>/dev/null | head -1 || echo "unknown")
echo "  RTK:      $RTK_VER"
echo "  LeanCTX:  $LCTX_VER"
echo ""

TOTAL_PASS=0; TOTAL_FAIL=0
declare -A TOOL_TOTAL_DANGEROUS; TOOL_TOTAL_DANGEROUS[RTK]=0; TOOL_TOTAL_DANGEROUS[LEANCTX]=0

run_compare() {
  local script="$1"
  bash "$script" 2>&1
  local ec=$?
  if [[ $ec -ne 0 ]]; then
    ((TOTAL_FAIL++)) || true
  else
    ((TOTAL_PASS++)) || true
  fi
}

run_compare "$SCRIPT_DIR/test-finding-01-detached-head.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-02-critical-log.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-03-docker-unhealthy.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-04-pip-list.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-05-grep-context.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-06-pytest-xfail.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-07-ls-env.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-08-wc-pipe.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-09-ruff-line-refs.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-10-git-stash.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-11-docker-logs-critical.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-12-ls-recursive.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-13-find-full-paths.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-14-df-root-hidden.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-15-git-diff-content.sh"
echo ""
run_compare "$SCRIPT_DIR/test-finding-16-git-log-truncation.sh"
echo ""

echo "=============================================="
echo "  COMPARISON COMPLETE"
echo "  Tests passed: $TOTAL_PASS | failed: $TOTAL_FAIL"
echo "=============================================="
echo ""

[[ $TOTAL_FAIL -eq 0 ]]
