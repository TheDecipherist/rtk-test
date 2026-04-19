#!/usr/bin/env bash
# RTK Adversarial Test Suite — full orchestrator
# Usage: bash tests/run-all.sh [--results-dir <path>]
#
# Runs all 4 categories in sequence. Writes a summary to results/summary.md.
# Exit code: 0 if no dangerous findings, 1 if any dangerous findings exist.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

RESULTS_DIR="$ROOT/results"
mkdir -p "$RESULTS_DIR"

SUMMARY="$RESULTS_DIR/summary.md"
LOG="$RESULTS_DIR/full-run-$(date +%Y%m%d-%H%M%S).log"

# Verify RTK is available
if ! command -v rtk &>/dev/null; then
  echo "ERROR: rtk is not on PATH. Run: bash install-rtk.sh"
  exit 1
fi

RTK_VERSION=$(rtk --version 2>/dev/null || echo "unknown")
echo "RTK version: $RTK_VERSION"
echo ""

# Track totals across all categories
TOTAL_DANGEROUS=0
TOTAL_FAIL=0
CAT_RESULTS=()

run_category() {
  local name="$1"
  local script="$2"

  echo "Running: $name..."
  local out
  out=$(bash "$script" 2>&1)
  local exit_code=$?

  echo "$out"

  local dangerous
  dangerous=$(echo "$out" | grep -c "⚠ DANGEROUS" || true)
  local fail
  fail=$(echo "$out" | grep -c "✗ FAIL" || true)

  ((TOTAL_DANGEROUS += dangerous)) || true
  ((TOTAL_FAIL += fail)) || true

  CAT_RESULTS+=("$name|$dangerous|$exit_code")
}

{
  echo "# RTK Adversarial Test Suite — Full Run"
  echo "Date: $(date)"
  echo "RTK Version: $RTK_VERSION"
  echo ""
  echo "---"
  echo ""
} > "$SUMMARY"

{
  run_category "Cat 1: Silent Failures"         "$SCRIPT_DIR/01-silent-failures/run.sh"
  run_category "Cat 2: Critical Info Stripped"  "$SCRIPT_DIR/02-critical-info-stripped/run.sh"
  run_category "Cat 3: False-Zero Results"      "$SCRIPT_DIR/03-false-zero-results/run.sh"
  run_category "Cat 4: Exit Code Passthrough"   "$SCRIPT_DIR/04-exit-codes/run.sh"
  run_category "Cat 5: Deduplication Danger"    "$SCRIPT_DIR/05-deduplication/run.sh"
  run_category "Cat 6: File Reading & Diff"     "$SCRIPT_DIR/06-file-reading/run.sh"
  run_category "Cat 7: Build Tools"             "$SCRIPT_DIR/07-build-tools/run.sh"
  run_category "Cat 8: More Test Runners"       "$SCRIPT_DIR/08-more-test-runners/run.sh"
  run_category "Cat 9: Git Extended"            "$SCRIPT_DIR/09-git-extended/run.sh"
  run_category "Cat 10: Docker"                "$SCRIPT_DIR/10-docker/run.sh"
  run_category "Cat 11: More Tools"           "$SCRIPT_DIR/11-more-tools/run.sh"
} | tee -a "$LOG"

# Write summary
{
  echo "## Results by Category"
  echo ""
  echo "| Category | DANGEROUS findings | Script exit |"
  echo "|----------|-------------------|-------------|"
  for result in "${CAT_RESULTS[@]}"; do
    IFS='|' read -r name dangerous exit_code <<< "$result"
    local_emoji="✅"
    [[ "$dangerous" -gt 0 ]] && local_emoji="⚠️"
    [[ "$exit_code" -ne 0 && "$dangerous" -eq 0 ]] && local_emoji="❌"
    echo "| $local_emoji $name | $dangerous | $exit_code |"
  done
  echo ""
  echo "## Overall"
  echo ""
  echo "- Total DANGEROUS findings: **$TOTAL_DANGEROUS**"
  echo "- Total FAILs (including dangerous): **$TOTAL_FAIL**"
  echo ""
  if [[ "$TOTAL_DANGEROUS" -gt 0 ]]; then
    echo "⚠️  **RTK has confirmed dangerous failure modes that can silently mislead AI agents.**"
    echo "See full log: $LOG"
  else
    echo "✅ No dangerous findings. Review individual test output for nuance."
  fi
} >> "$SUMMARY"

echo ""
echo "========================================"
echo "  FULL SUITE COMPLETE"
echo "  DANGEROUS: $TOTAL_DANGEROUS"
echo "  TOTAL FAIL: $TOTAL_FAIL"
echo "  Summary: $SUMMARY"
echo "  Full log: $LOG"
echo "========================================"
echo ""

[[ "$TOTAL_DANGEROUS" -eq 0 ]]
