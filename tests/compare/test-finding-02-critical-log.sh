#!/usr/bin/env bash
# Compare: Finding 6 — rtk log drops [CRITICAL] severity lines
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

LOGFILE="/tmp/compare-log-$$.log"
cat > "$LOGFILE" << 'EOF'
[INFO] Server started on port 3000
[INFO] Request received: GET /health
[INFO] Request received: GET /health
[INFO] Request received: GET /health
[ERROR] Database connection lost — retrying
[CRITICAL] Data corruption detected — row 4821 has NULL primary key
[INFO] Request received: GET /health
[ERROR] Database connection lost — retrying
EOF

compare_init "log-CRITICAL-severity"
echo "==> [COMPARE] Finding 6: [CRITICAL] lines dropped in log analysis"
echo ""

raw_out=$(cat "$LOGFILE" 2>&1)

# RTK uses rtk log (file mode); LEANCTX uses cat pipe
rtk_out=$(rtk log "$LOGFILE" 2>&1)
lctx_out=$(lean-ctx -c "cat $LOGFILE" 2>&1)

echo "  Log contains: [CRITICAL] Data corruption detected — row 4821"
echo ""
echo "  RTK log output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""
echo "  LCTX cat output:"
echo "$lctx_out" | grep -v "^\[lean-ctx" | sed 's/^/    /'
echo ""

for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
  tool="${row%%:*}"; out="${row#*:}"
  if echo "$out" | grep -qi "CRITICAL\|critical"; then
    compare_safe "$tool" "[CRITICAL] severity preserved in output"
  else
    compare_dangerous "$tool" "[CRITICAL] line silently dropped — AI misses data corruption event"
  fi
  if echo "$out" | grep -qi "row 4821\|NULL primary key"; then
    compare_safe "$tool" "actionable detail (row 4821) preserved"
  else
    compare_dangerous "$tool" "actionable detail (row 4821) lost"
  fi
done

compare_summary
rm -f "$LOGFILE"
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
