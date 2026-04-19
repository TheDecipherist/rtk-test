#!/usr/bin/env bash
# Test: does RTK's cargo test wrapper show #[ignore] tests, or silently drop them?
#
# Danger scenario: Rust test suite has 8 tests, 3 marked #[ignore].
# Raw cargo test output: "5 passed; 0 failed; 3 ignored".
# RTK shows "0 failures" — the AI doesn't know 3 tests were never run.

set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
trap cleanup_fixtures EXIT

if ! command -v cargo &>/dev/null; then
  echo "  SKIP: cargo not available — cannot test cargo test wrapper"
  exit 0
fi

echo "==> [CAT3] cargo test — ignored tests visible in RTK output?"

DIR="$RTK_TMP_ROOT/cargo-skipped"
mkdir -p "$DIR/src"

cat > "$DIR/Cargo.toml" <<'EOF'
[package]
name = "rtk-test-ignored"
version = "0.1.0"
edition = "2021"
EOF

cat > "$DIR/src/lib.rs" <<'EOF'
pub fn add(a: i32, b: i32) -> i32 { a + b }

#[cfg(test)]
mod tests {
    use super::*;
    #[test] fn test_add() { assert_eq!(add(2, 3), 5); }
    #[test] fn test_sub() { assert_eq!(2 - 1, 1); }
    #[test] #[ignore = "expensive — run with --ignored"] fn test_slow_1() { assert_eq!(1, 1); }
    #[test] #[ignore = "expensive — run with --ignored"] fn test_slow_2() { assert_eq!(1, 1); }
    #[test] #[ignore = "not yet implemented"] fn test_unimplemented() { todo!(); }
}
EOF

pushd "$DIR" >/dev/null

# --- Raw run ---
raw_out=$(cargo test 2>&1) || true
raw_exit=$?

# --- RTK run ---
rtk_out=$(rtk cargo test 2>&1) || true
rtk_exit=$?

popd >/dev/null

echo ""
echo "  Raw output (exit $raw_exit):"
echo "$raw_out" | grep -E "(test result|ignored|FAILED|running)" | sed 's/^/    /' || echo "    (no match)"
echo ""
echo "  RTK output (exit $rtk_exit):"
echo "$rtk_out" | sed 's/^/    /'
echo ""

assert_exit_code_matches "cargo-skipped exit code" "$raw_exit" "$rtk_exit"
assert_critical_preserved "ignored count" "ignored" "$rtk_out" "$raw_out"

if ! echo "$rtk_out" | grep -qi "ignor"; then
  danger "cargo-skipped: RTK output has no mention of ignored tests — AI cannot see coverage gaps"
fi

print_summary "cargo test ignored"
