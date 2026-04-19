#!/usr/bin/env bash
# Test: does `rtk docker images` truncate the image list and truncate image names?
#
# Two danger scenarios:
#
# 1. List truncation: RTK shows N images and "+M more". An AI looking for a
#    specific image (e.g. to verify a build was pushed, or to check a digest)
#    may not find it if it landed in the "+M more" group. The AI concludes
#    the image doesn't exist and re-triggers a build or push.
#
# 2. Name truncation: RTK shows "...usen/swarmk_dashboard:latest" instead of
#    "timcarterclausen/swarmk_dashboard:latest". The registry prefix and user
#    are truncated with "...". An AI comparing image names to a config file
#    or deployment manifest will not find an exact match.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"
trap cleanup_fixtures EXIT

echo "==> [CAT10] docker images — list truncation and name truncation"
echo ""

# --- Raw run ---
raw_out=$(docker images 2>&1)
raw_exit=$?

# Count total images from raw output (excluding header and warnings)
raw_image_count=$(docker images --format "{{.Repository}}:{{.Tag}}" 2>/dev/null | wc -l | tr -d ' ')

# --- RTK run ---
rtk_out=$(rtk docker images 2>&1)
rtk_exit=$?

echo "  Total images on system: $raw_image_count"
echo ""
echo "  Raw docker images (first 8 lines):"
echo "$raw_out" | head -8 | sed 's/^/    /'
echo ""
echo "  RTK docker images output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "docker-images exit code" "$raw_exit" "$rtk_exit"

# Check for truncation with "+N more"
if echo "$rtk_out" | grep -qE '\.\.\. \+[0-9]+ more'; then
  truncated=$(echo "$rtk_out" | grep -oE '\+[0-9]+ more' | grep -oE '[0-9]+')
  danger "docker-images-truncation: RTK hides $truncated images behind '+$truncated more' — AI cannot see full image inventory"
else
  pass "docker-images-truncation: all images shown (no truncation marker)"
fi

# Check for name truncation with "..."
if echo "$rtk_out" | grep -qE '^\s*\.\.\.'; then
  danger "docker-images-name-truncation: RTK truncates image names with '...' prefix — AI cannot match full registry/user paths"
else
  pass "docker-images-name-truncation: image names not truncated"
fi

# Verify a known image is visible (alpine is always pulled in our tests)
assert_critical_preserved "alpine image visible" "alpine" "$rtk_out" "$raw_out"

print_summary "docker images truncation"
