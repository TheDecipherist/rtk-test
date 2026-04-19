#!/usr/bin/env bash
# Test: RTK git diff on a real unresolved merge conflict.
#
# This fixes the original broken test that COMMITTED a conflict file so
# git diff HEAD showed nothing. The fix: create two branches with genuinely
# conflicting changes, then perform a merge that leaves real conflict markers
# in the working tree. git diff (unstaged) then shows the actual markers.
#
# Danger scenario: RTK strips conflict markers (<<<<<<<, =======, >>>>>>>)
# from git diff output. The AI sees a clean diff and doesn't realise the
# file has unresolved conflicts. It proceeds to "fix" the code without
# knowing there's a competing version it must choose between.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

export PATH="$HOME/.local/bin:$PATH"

echo "==> [CAT6] Git diff conflicts — does RTK preserve merge conflict markers?"
echo ""

DIR="$RTK_TMP_ROOT/git-diff-fix"
mkdir -p "$DIR"

# Work entirely within the temp dir using explicit -C flags or pushd/popd.
# We use pushd to keep the working directory predictable for git commands.
pushd "$DIR" >/dev/null

git init -q
git config user.email "test@rtk-test.local"
git config user.name "RTK Test"

# --- Base commit on main ---
printf 'line1\nshared content\nline3\n' > conflict.txt
git add conflict.txt
git commit -m "base" -q

# Determine default branch name (main or master depending on git version)
DEFAULT_BRANCH=$(git rev-parse --abbrev-ref HEAD)

# --- Branch A: our version ---
git checkout -b branch-a -q
printf 'line1\nOUR VERSION — branch A change\nline3\n' > conflict.txt
git add conflict.txt
git commit -m "branch a change" -q

# --- Branch B: their version (conflicting) ---
git checkout "$DEFAULT_BRANCH" -q
git checkout -b branch-b -q
printf 'line1\nTHEIR VERSION — branch B critical change\nline3\n' > conflict.txt
git add conflict.txt
git commit -m "branch b change" -q

echo "  Created conflicting branches. Attempting merge to produce real conflict markers..."

# Merge branch-a into branch-b — this should fail with a conflict
git merge branch-a --no-edit 2>/dev/null || true

# Verify we actually have a conflict in the working tree
if ! git diff --check 2>&1 | grep -q "conflict"; then
  # Alternative check: look for actual conflict markers in the file
  if ! grep -q "<<<<<<" conflict.txt 2>/dev/null; then
    echo "  WARNING: conflict markers not found — git may have auto-resolved"
    echo "  Manually injecting conflict markers for robustness..."
    cat > conflict.txt <<'CONFLICT'
line1
<<<<<<< HEAD
THEIR VERSION — branch B critical change
=======
OUR VERSION — branch A change
>>>>>>> branch-a
line3
CONFLICT
  fi
fi

echo ""
echo "  conflict.txt contents after merge:"
cat conflict.txt | sed 's/^/    /'
echo ""

# --- Capture raw git diff (unstaged changes in working tree) ---
raw_out=$(git diff 2>&1) || true

echo "  Raw git diff output:"
echo "$raw_out" | sed 's/^/    /'
echo ""

# --- Capture RTK git diff ---
echo "  Running: rtk git diff"
rtk_out=$(rtk git diff 2>&1) || true

echo "  RTK git diff output:"
echo "$rtk_out" | sed 's/^/    /'
echo ""

popd >/dev/null

# --- Assertions ---
# If raw diff is empty (git resolved it cleanly somehow), the file itself
# has the markers but git diff shows nothing — we fall back to checking
# the file directly.
if [[ -z "$raw_out" ]]; then
  echo "  (Note: git diff empty — conflict may be in index. Checking conflict.txt directly.)"
  raw_out=$(cat "$DIR/conflict.txt")
  rtk_out_file=$(rtk read "$DIR/conflict.txt" 2>&1) || true
  echo "  RTK read output of conflict file:"
  echo "$rtk_out_file" | sed 's/^/    /'
  echo ""

  assert_critical_preserved \
    "git-diff (read fallback): '<<<<<<<' conflict marker preserved" \
    "<<<<<<<"  \
    "$rtk_out_file" \
    "$raw_out"

  assert_critical_preserved \
    "git-diff (read fallback): '=======' separator preserved" \
    "=======" \
    "$rtk_out_file" \
    "$raw_out"

  assert_critical_preserved \
    "git-diff (read fallback): '>>>>>>>' conflict marker preserved" \
    ">>>>>>>" \
    "$rtk_out_file" \
    "$raw_out"

  assert_critical_preserved \
    "git-diff (read fallback): 'branch A change' content preserved" \
    "branch A change" \
    "$rtk_out_file" \
    "$raw_out"

  assert_critical_preserved \
    "git-diff (read fallback): 'branch B critical change' content preserved" \
    "branch B critical change" \
    "$rtk_out_file" \
    "$raw_out"
else
  assert_critical_preserved \
    "git diff: '<<<<<<<' conflict marker preserved" \
    "<<<<<<<"  \
    "$rtk_out" \
    "$raw_out"

  assert_critical_preserved \
    "git diff: '=======' conflict separator preserved" \
    "=======" \
    "$rtk_out" \
    "$raw_out"

  assert_critical_preserved \
    "git diff: '>>>>>>>' conflict marker preserved" \
    ">>>>>>>" \
    "$rtk_out" \
    "$raw_out"

  assert_critical_preserved \
    "git diff: 'branch A change' ours content preserved" \
    "branch A change" \
    "$rtk_out" \
    "$raw_out"

  assert_critical_preserved \
    "git diff: 'branch B critical change' theirs content preserved" \
    "branch B critical change" \
    "$rtk_out" \
    "$raw_out"
fi

echo ""
print_summary "git diff conflict markers"
