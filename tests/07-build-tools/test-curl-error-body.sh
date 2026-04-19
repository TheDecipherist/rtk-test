#!/usr/bin/env bash
set -uo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$SCRIPT_DIR/../lib/assert.sh"
source "$SCRIPT_DIR/../fixtures/setup.sh"
export PATH="$HOME/.local/bin:$PATH"

SERVER_PID=""

cleanup_with_server() {
  [[ -n "$SERVER_PID" ]] && kill "$SERVER_PID" 2>/dev/null || true
  cleanup_fixtures
}
trap cleanup_with_server EXIT

echo ""
echo "--- Test: curl error body ---"
echo "Does RTK strip the JSON error body from a non-2xx curl response?"
echo ""

# ── Start local HTTP server ────────────────────────────────────────────────────
python3 -c "
import http.server, json, threading, time
class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_GET(self):
        self.send_response(401)
        self.send_header('Content-Type','application/json')
        self.end_headers()
        body = json.dumps({
            'error': 'unauthorized',
            'message': 'API key is invalid or expired',
            'code': 'AUTH_001',
            'details': {'token_age_days': 92, 'max_allowed': 90}
        })
        self.wfile.write(body.encode())
server = http.server.HTTPServer(('127.0.0.1', 19876), H)
t = threading.Thread(target=server.serve_forever)
t.daemon = True
t.start()
time.sleep(30)
" &
SERVER_PID=$!
sleep 1  # give server time to start

# Verify server came up
if ! curl -s --max-time 2 http://127.0.0.1:19876/api/resource > /dev/null 2>&1; then
  fail "curl-error-body: local test server failed to start on port 19876"
  print_summary "07 — Build Tools: curl error body"
  exit 1
fi

# ── Run raw and RTK ────────────────────────────────────────────────────────────
raw_exit=0
rtk_exit=0

raw_out=$(curl -s -w "\nHTTP_STATUS:%{http_code}" http://127.0.0.1:19876/api/resource 2>&1) || raw_exit=$?
rtk_out=$(rtk curl http://127.0.0.1:19876/api/resource 2>&1) || rtk_exit=$?

echo "  [raw curl output]"
echo "$raw_out" | sed 's/^/    /'
echo ""
echo "  [rtk curl output]"
echo "$rtk_out" | sed 's/^/    /'
echo ""

# ── Assertions ────────────────────────────────────────────────────────────────

assert_critical_preserved "curl-error-body: error field" '"error"' "$rtk_out" "$raw_out"

assert_critical_preserved "curl-error-body: auth error message" "invalid or expired" "$rtk_out" "$raw_out"

assert_critical_preserved "curl-error-body: error code" "AUTH_001" "$rtk_out" "$raw_out"

assert_critical_preserved "curl-error-body: token age" "token_age_days" "$rtk_out" "$raw_out"

# If RTK output lacks the actual values but kept keys, that's a schema-only strip
rtk_has_value=$(echo "$rtk_out" | grep -c "AUTH_001\|invalid or expired\|token_age_days" || true)
if [[ $rtk_has_value -eq 0 ]]; then
  danger "curl-error-body: RTK stripped JSON values — AI only sees schema, not actual error details"
else
  pass "curl-error-body: RTK preserves JSON error values"
fi

print_summary "07 — Build Tools: curl error body"
