#!/usr/bin/env bash
# Shared assertion library for multi-tool comparison tests
# Each test reports SAFE / DANGEROUS / INCONCLUSIVE for each tool

# Colors
RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[0;33m'; BLUE='\033[0;34m'; BOLD='\033[1m'; NC='\033[0m'

# Result tracking per tool
declare -A TOOL_DANGEROUS TOOL_SAFE TOOL_FAIL

compare_init() {
  COMPARE_FINDING="$1"    # short label for this finding
  TOTAL_PASS=0; TOTAL_FAIL=0; TOTAL_DANGEROUS=0
  for tool in RTK LEANCTX; do
    TOOL_DANGEROUS[$tool]=0
    TOOL_SAFE[$tool]=0
    TOOL_FAIL[$tool]=0
  done
}

# compare_check TOOL LABEL SAFE_OR_DANGEROUS [optional note]
compare_safe() {
  local tool="$1" label="$2" note="${3:-}"
  TOOL_SAFE[$tool]=$((${TOOL_SAFE[$tool]}+1))
  ((TOTAL_PASS++)) || true
  echo -e "  ${GREEN}✓ SAFE${NC}    [$tool] $label${note:+ — $note}"
}

compare_dangerous() {
  local tool="$1" label="$2" note="${3:-}"
  TOOL_DANGEROUS[$tool]=$((${TOOL_DANGEROUS[$tool]}+1))
  ((TOTAL_FAIL++)) || true
  ((TOTAL_DANGEROUS++)) || true
  echo -e "  ${RED}${BOLD}⚠ DANGER${NC}  [$tool] $label${note:+ — $note}"
}

compare_inconclusive() {
  local tool="$1" label="$2" note="${3:-}"
  ((TOTAL_PASS++)) || true
  echo -e "  ${YELLOW}? SKIP${NC}    [$tool] $label${note:+ — $note}"
}

compare_summary() {
  echo ""
  echo -e "${BOLD}--- Comparison: $COMPARE_FINDING ---${NC}"
  echo ""
  printf "  %-12s %-8s %-8s\n" "Tool" "SAFE" "DANGEROUS"
  printf "  %-12s %-8s %-8s\n" "----" "----" "---------"
  for tool in RTK LEANCTX; do
    local safe="${TOOL_SAFE[$tool]}" danger="${TOOL_DANGEROUS[$tool]}"
    if [[ "$danger" -gt 0 ]]; then
      printf "  ${RED}%-12s${NC} %-8s ${RED}%-8s${NC}\n" "$tool" "$safe" "$danger"
    else
      printf "  ${GREEN}%-12s${NC} %-8s %-8s\n" "$tool" "$safe" "$danger"
    fi
  done
  echo ""
}
