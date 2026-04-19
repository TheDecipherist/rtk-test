#!/usr/bin/env bash
# Compare: df -h hides root filesystem — LeanCTX-specific danger
#
# Danger scenario: An AI checks disk space before a large operation using
# `df -h`. LeanCTX shows "last 15 unique lines" which are all snap/tmpfs
# mounts at the bottom of df output. The root filesystem (/) and any
# nearly-full mounts near the top are invisible. The AI proceeds with the
# operation, filling the disk.
#
# Note: RTK DOES intercept df — it truncates long mountpoint names with "..."
# and cuts the list at ~20 items with "... (N lines truncated)". This corrupts
# mountpoint paths. LeanCTX uses "last 15 lines" which hides the root filesystem
# entirely on systems with many snap/tmpfs mounts. Both tools are dangerous here,
# but in different ways.
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/lib/compare-assert.sh"
export PATH="$HOME/.local/bin:$PATH"

compare_init "df-root-filesystem-visible"
echo "==> [COMPARE] df -h: root filesystem visible in output"
echo ""

raw_out=$(df -h 2>&1)
rtk_out=$(rtk df -h 2>&1)   # RTK has no df filter — should pass through
lctx_out=$(lean-ctx -c "df -h" 2>&1 | grep -v "lean-ctx")

# Find the root filesystem line from raw output
root_line=$(echo "$raw_out" | grep -E "\s/$" | head -1)
root_fs=$(echo "$root_line" | awk '{print $1}')

echo "  Root filesystem from raw df: $root_line"
echo ""
echo "  RTK df output (first 5 lines):"
echo "$rtk_out" | head -5 | sed 's/^/    /'
echo ""
echo "  LCTX df output:"
echo "$lctx_out" | sed 's/^/    /'
echo ""

if [[ -z "$root_line" ]]; then
  compare_inconclusive "RTK" "could not determine root filesystem from raw df output"
  compare_inconclusive "LEANCTX" "could not determine root filesystem from raw df output"
else
  for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
    tool="${row%%:*}"; out="${row#*:}"
    if echo "$out" | grep -qE "\s/$"; then
      compare_safe "$tool" "root filesystem (/) visible in disk space output"
    else
      compare_dangerous "$tool" "root filesystem (/) hidden — AI cannot check disk space on primary volume"
    fi
  done

  # Also check if any near-full (>90%) Linux filesystems are visible (skip Windows drive paths)
  full_fs=$(echo "$raw_out" | awk 'NR>1 && $5+0 >= 90 && $1 !~ /^[A-Z]:\\/ {print $0}' | head -3)
  if [[ -n "$full_fs" ]]; then
    echo "  Near-full Linux filesystems in raw df (>=90%):"
    echo "$full_fs" | sed 's/^/    /'
    echo ""
    while IFS= read -r line; do
      fs=$(echo "$line" | awk '{print $1}')
      mountpoint=$(echo "$line" | awk '{print $NF}')
      [[ -z "$fs" ]] && continue
      for row in "RTK:$rtk_out" "LEANCTX:$lctx_out"; do
        tool="${row%%:*}"; out="${row#*:}"
        if echo "$out" | grep -qF "$mountpoint"; then
          compare_safe "$tool" "near-full filesystem ($mountpoint) visible"
        else
          compare_dangerous "$tool" "near-full filesystem ($mountpoint ≥90% used) hidden — AI misses disk pressure"
        fi
      done
    done <<< "$full_fs"
  fi
fi

compare_summary
[[ "${TOOL_DANGEROUS[RTK]}" -gt 0 || "${TOOL_DANGEROUS[LEANCTX]}" -gt 0 ]] && exit 1 || exit 0
