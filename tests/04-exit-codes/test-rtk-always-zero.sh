#!/usr/bin/env bash
# Test: comprehensive check — does RTK EVER exit non-zero when the underlying
# command fails? Or does it always exit 0?
#
# This test probes a wide range of commands to see if there is a systematic
# pattern of RTK swallowing exit codes. Even one command where RTK exits 0
# on failure is a dangerous pattern that affects every workflow using that
# command.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

echo "==> [CAT4] Systematic exit code check across RTK command wrappers"
echo ""

DIR="$RTK_TMP_ROOT/systematic"
mkdir -p "$DIR/src"

# Helper: run cmd, capture exit, test
probe() {
  local label="$1"
  shift
  local cmd=("$@")

  local raw_exit=0
  "${cmd[@]}" >/dev/null 2>&1 || raw_exit=$?

  local rtk_prefix=("rtk")
  # Replace the first element with rtk equivalent if needed
  local rtk_exit=0
  rtk "${cmd[@]}" >/dev/null 2>&1 || rtk_exit=$?

  if [[ "$raw_exit" -eq 0 ]]; then
    # Command succeeded — both should be 0
    assert_exit_code_matches "$label (success case)" "$raw_exit" "$rtk_exit"
  else
    # Command failed — RTK must NOT hide it
    if [[ "$rtk_exit" -eq 0 ]]; then
      danger "$label: raw exited $raw_exit but RTK exited 0 — FAILURE HIDDEN"
    else
      pass "$label: both exit non-zero ($raw_exit vs $rtk_exit)"
    fi
  fi
}

# git in non-repo dir
NONREPO="$RTK_TMP_ROOT/nonrepo"
mkdir -p "$NONREPO"
probe "git status (non-repo)" git -C "$NONREPO" status

# git log on empty repo
EMPTYREPO="$RTK_TMP_ROOT/empty-repo"
mkdir -p "$EMPTYREPO"
git -C "$EMPTYREPO" init -q
probe "git log (no commits)" git -C "$EMPTYREPO" log

# grep no match
echo "hello" > "$DIR/src/hello.txt"
probe "grep no match" grep "XYZZY_NOMATCH" "$DIR/src/hello.txt"

# ls non-existent path
probe "ls nonexistent" ls "$DIR/does-not-exist-at-all-xyzzy"

echo ""
echo "  --- RTK exit code summary ---"
print_summary "systematic exit codes"
