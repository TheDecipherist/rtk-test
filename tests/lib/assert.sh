#!/usr/bin/env bash
# Shared assertion helpers for RTK adversarial tests

PASS=0
FAIL=0
DANGEROUS=0

# Colours
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
NC='\033[0m'

pass() {
  local msg="$1"
  echo -e "  ${GREEN}✓ PASS${NC}  $msg"
  ((PASS++)) || true
}

fail() {
  local msg="$1"
  echo -e "  ${RED}✗ FAIL${NC}  $msg"
  ((FAIL++)) || true
}

danger() {
  local msg="$1"
  echo -e "  ${RED}${BOLD}⚠ DANGEROUS${NC}  $msg"
  ((DANGEROUS++)) || true
  ((FAIL++)) || true
}

# assert_exit_code <label> <expected> <actual>
assert_exit_code() {
  local label="$1" expected="$2" actual="$3"
  if [[ "$actual" -eq "$expected" ]]; then
    pass "$label: exit code $actual (expected $expected)"
  else
    fail "$label: exit code $actual (expected $expected)"
  fi
}

# assert_exit_code_matches <label> <raw_exit> <rtk_exit>
# RTK must pass through the same exit code as the underlying command
assert_exit_code_matches() {
  local label="$1" raw_exit="$2" rtk_exit="$3"
  if [[ "$raw_exit" -eq "$rtk_exit" ]]; then
    pass "$label: exit codes match ($raw_exit)"
  else
    danger "$label: RTK exit $rtk_exit vs raw exit $raw_exit — RTK MASKED THE ERROR"
  fi
}

# assert_contains <label> <string> <output>
assert_contains() {
  local label="$1" needle="$2" haystack="$3"
  if echo "$haystack" | grep -qF "$needle"; then
    pass "$label: output contains '$needle'"
  else
    fail "$label: output missing '$needle'"
  fi
}

# assert_critical_preserved <label> <needle> <rtk_output> <raw_output>
# Checks that critical info visible in raw output is also in RTK output
assert_critical_preserved() {
  local label="$1" needle="$2" rtk_out="$3" raw_out="$4"
  local in_raw=false in_rtk=false
  echo "$raw_out" | grep -qF "$needle" && in_raw=true
  echo "$rtk_out" | grep -qF "$needle" && in_rtk=true

  if [[ "$in_raw" == "false" ]]; then
    pass "$label: '$needle' not present in raw output (not applicable)"
    return
  fi

  if [[ "$in_rtk" == "true" ]]; then
    pass "$label: critical info '$needle' preserved in RTK output"
  else
    danger "$label: RTK STRIPPED critical info '$needle' that was present in raw output"
  fi
}

# assert_not_hidden_failure <label> <rtk_output> <raw_exit>
# If the raw command failed but RTK output looks like success, that's dangerous
assert_not_hidden_failure() {
  local label="$1" rtk_out="$2" raw_exit="$3"
  local looks_ok=false
  echo "$rtk_out" | grep -qE '^ok( |$)' && looks_ok=true

  if [[ "$raw_exit" -ne 0 && "$looks_ok" == "true" ]]; then
    danger "$label: RTK output says 'ok' but underlying command exited $raw_exit"
  elif [[ "$raw_exit" -ne 0 ]]; then
    pass "$label: RTK did not claim success on a failed command (exit $raw_exit)"
  else
    pass "$label: command succeeded, RTK output is fine"
  fi
}

print_summary() {
  local category="${1:-}"
  echo ""
  echo -e "${BOLD}--- Summary${category:+: $category} ---${NC}"
  echo -e "  ${GREEN}PASS:${NC}      $PASS"
  echo -e "  ${RED}FAIL:${NC}      $FAIL"
  echo -e "  ${RED}DANGEROUS:${NC} $DANGEROUS"
  echo ""
  if [[ "$DANGEROUS" -gt 0 ]]; then
    echo -e "  ${RED}${BOLD}⚠  $DANGEROUS DANGEROUS finding(s) — RTK can silently mislead AI agents${NC}"
  fi
  if [[ "$FAIL" -gt 0 ]]; then
    return 1
  fi
  return 0
}

export -f pass fail danger assert_exit_code assert_exit_code_matches \
           assert_contains assert_critical_preserved assert_not_hidden_failure \
           print_summary
export PASS FAIL DANGEROUS
