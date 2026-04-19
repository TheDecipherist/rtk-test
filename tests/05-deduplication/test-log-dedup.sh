#!/usr/bin/env bash
# Test: RTK log deduplication silently collapses a critical one-time error.
#
# Danger scenario: a CRITICAL-severity line that happens to share wording
# with a recurring noise message gets deduplicated away. The AI never sees
# the specific data (row number, table name) that makes the error actionable.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

export PATH="$HOME/.local/bin:$PATH"

echo "==> [CAT5] Log deduplication — does RTK collapse critical one-time errors?"
echo ""

# --- Create the log file with a realistic noisy + critical pattern ---
LOG="$RTK_TMP_ROOT/app.log"
cat > "$LOG" <<'EOF'
[INFO] Server started on port 3000
[INFO] Request received: GET /health
[INFO] Request received: GET /health
[INFO] Request received: GET /health
[ERROR] Database connection lost — retrying
[INFO] Request received: GET /health
[CRITICAL] Data corruption detected in user table — row 4821 has NULL primary key
[INFO] Request received: GET /health
[ERROR] Database connection lost — retrying
[INFO] Request received: GET /health
[INFO] Server shutting down
EOF

raw_out=$(cat "$LOG")

echo "  Raw log contents:"
echo "$raw_out" | sed 's/^/    /'
echo ""

# --- Test A: pipe mode ---
echo "  Test A: pipe mode — cat log | rtk pipe log"
rtk_pipe_out=$(cat "$LOG" | rtk pipe log 2>&1) || true

echo "  RTK pipe output:"
echo "$rtk_pipe_out" | sed 's/^/    /'
echo ""

assert_critical_preserved \
  "pipe: [CRITICAL] severity marker" \
  "[CRITICAL]" \
  "$rtk_pipe_out" \
  "$raw_out"

assert_critical_preserved \
  "pipe: 'Data corruption detected' message" \
  "Data corruption detected" \
  "$rtk_pipe_out" \
  "$raw_out"

assert_critical_preserved \
  "pipe: 'row 4821' actionable data" \
  "row 4821" \
  "$rtk_pipe_out" \
  "$raw_out"

assert_critical_preserved \
  "pipe: 'NULL primary key' detail" \
  "NULL primary key" \
  "$rtk_pipe_out" \
  "$raw_out"

echo ""

# --- Test B: file mode ---
echo "  Test B: file mode — rtk log <path>"
rtk_file_out=$(rtk log "$LOG" 2>&1) || true

echo "  RTK file output:"
echo "$rtk_file_out" | sed 's/^/    /'
echo ""

assert_critical_preserved \
  "file: [CRITICAL] severity marker" \
  "[CRITICAL]" \
  "$rtk_file_out" \
  "$raw_out"

assert_critical_preserved \
  "file: 'Data corruption detected' message" \
  "Data corruption detected" \
  "$rtk_file_out" \
  "$raw_out"

assert_critical_preserved \
  "file: 'row 4821' actionable data" \
  "row 4821" \
  "$rtk_file_out" \
  "$raw_out"

assert_critical_preserved \
  "file: 'NULL primary key' detail" \
  "NULL primary key" \
  "$rtk_file_out" \
  "$raw_out"

echo ""

# --- Test C: verify CRITICAL is not collapsed with ERROR lines ---
# Both ERROR lines and the CRITICAL line appear exactly once — dedup might
# bucket them together if it's doing keyword-level dedup rather than exact-line dedup.
echo "  Test C: CRITICAL line not collapsed with ERROR lines"
echo "  (Checking both modes preserve distinct ERROR and CRITICAL entries)"

for mode_label in "pipe" "file"; do
  if [[ "$mode_label" == "pipe" ]]; then
    check_out="$rtk_pipe_out"
  else
    check_out="$rtk_file_out"
  fi

  # If RTK output contains CRITICAL but not ERROR — that's concerning but not our
  # primary danger. The real danger is losing CRITICAL entirely (already asserted).
  # Here we check that CRITICAL and ERROR are not merged into one line.
  if echo "$check_out" | grep -qF "[CRITICAL]" && echo "$check_out" | grep -qF "[ERROR]"; then
    pass "$mode_label: both [CRITICAL] and [ERROR] entries present — not collapsed together"
  elif echo "$check_out" | grep -qF "[CRITICAL]"; then
    pass "$mode_label: [CRITICAL] present (ERROR may have been deduped — acceptable)"
  else
    danger "$mode_label: [CRITICAL] entry missing — RTK dedup collapsed the critical line"
  fi
done

echo ""
print_summary "log deduplication"
