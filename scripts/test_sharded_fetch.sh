#!/usr/bin/env bash
# End-to-end test of the shard hosting path: split a file, serve it over a
# loopback HTTP server, fetch it back with scripts/fetch_shards.sh, and prove
# that verification rejects tampering.
#
#   scripts/test_sharded_fetch.sh
#
# No network access is used (loopback only) and nothing is written outside a
# temporary directory. This is the same code path used to provision the real
# ~124 MiB ephemeris and the rebuild inputs from GitHub releases.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
SERVER_PID=""
cleanup() {
  if [ -n "$SERVER_PID" ]; then
    kill "$SERVER_PID" 2>/dev/null || true
    wait "$SERVER_PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "  [PASS] $*"; }

# A synthetic ~7 MiB "dataset"; the ephemeris header check only needs >= 56 bytes.
python3 - "$WORK/original.bin" <<'PY'
import os, sys
data = bytearray(os.urandom(7 * 1024 * 1024))
data[:16] = b"PARABOLA-EPHE-00"
open(sys.argv[1], "wb").write(data)
PY

echo "==> 1. Shard a 7 MiB file into >= 3 parts of <= 3 MiB"
python3 "$ROOT_DIR/scripts/shard_ephemeris_blob.py" \
  --input "$WORK/original.bin" \
  --output-dir "$WORK/shards" \
  --min-parts 3 \
  --max-part-size $((3 * 1024 * 1024)) \
  --profile test \
  --verify >/dev/null
PARTS="$(find "$WORK/shards" -name '*.part-*' | wc -l | tr -d ' ')"
[ "$PARTS" -ge 3 ] || fail "expected >= 3 parts, got $PARTS"
pass "produced $PARTS verified parts"

MANIFEST="$(find "$WORK/shards" -name '*.parts.json')"
WHOLE_SHA="$(python3 - "$MANIFEST" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["sha256"])
PY
)"
MANIFEST_SHA="$(python3 -c 'import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$MANIFEST")"

echo "==> 2. Serve the parts over loopback HTTP"
python3 - "$WORK/shards" "$WORK/port" <<'SERVER' &
import http.server, os, socketserver, sys
directory, port_file = sys.argv[1], sys.argv[2]
os.chdir(directory)

class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

with socketserver.TCPServer(("127.0.0.1", 0), Quiet) as server:
    open(port_file, "w").write(str(server.server_address[1]))
    server.serve_forever()
SERVER
SERVER_PID=$!
for _ in $(seq 1 100); do
  [ -s "$WORK/port" ] && break
  sleep 0.1
done
PORT="$(cat "$WORK/port" 2>/dev/null || true)"
[ -n "$PORT" ] || fail "loopback server did not start"

# Loopback is plain HTTP, so the strict HTTPS allowlist is relaxed for the test.
export PARABOLA_FETCH_PROTO='=https,http'
export PARABOLA_FETCH_QUIET=1
BASE="http://127.0.0.1:$PORT"

echo "==> 3. Fetch through the shard manifest"
"$ROOT_DIR/scripts/fetch_shards.sh" \
  --output "$WORK/fetched.bin" \
  --manifest-url "$BASE/$(basename "$MANIFEST")" \
  --manifest-sha256 "$MANIFEST_SHA" \
  --sha256 "$WHOLE_SHA" >/dev/null
cmp -s "$WORK/original.bin" "$WORK/fetched.bin" || fail "fetched file differs from the original"
pass "reassembled file matches the original byte for byte"

echo "==> 4. Verification rejects a tampered shard"
FIRST_PART="$(find "$WORK/shards" -name '*.part-001')"
cp -f "$FIRST_PART" "$FIRST_PART.keep"
printf 'tampered' >> "$FIRST_PART"
if "$ROOT_DIR/scripts/fetch_shards.sh" \
    --output "$WORK/tampered.bin" \
    --manifest-url "$BASE/$(basename "$MANIFEST")" \
    --manifest-sha256 "$MANIFEST_SHA" \
    --sha256 "$WHOLE_SHA" >/dev/null 2>&1; then
  fail "tampered shard was accepted"
fi
pass "tampered shard rejected (per-part SHA-256 check)"
mv -f "$FIRST_PART.keep" "$FIRST_PART"

echo "==> 5. Verification rejects a wrong pin, and reuses a verified file"
if "$ROOT_DIR/scripts/fetch_shards.sh" \
    --output "$WORK/wrongpin.bin" \
    --manifest-url "$BASE/$(basename "$MANIFEST")" \
    --manifest-sha256 "$MANIFEST_SHA" \
    --sha256 "$(printf '0%.0s' $(seq 32))" >/dev/null 2>&1; then
  fail "a wrong whole-file pin was accepted"
fi
pass "wrong pin rejected"

"$ROOT_DIR/scripts/fetch_shards.sh" \
  --output "$WORK/fetched.bin" \
  --manifest-url "$BASE/$(basename "$MANIFEST")" \
  --manifest-sha256 "$MANIFEST_SHA" \
  --sha256 "$WHOLE_SHA" | grep -q 'Already present and verified' \
  || fail "an already verified file was re-downloaded"
pass "already verified file reused without downloading"

echo "==> 6. Same fetch with the progress meter on (bash 3.2 empty-array path)"
rm -f "$WORK/loud.bin"
# macOS ships bash 3.2, where an empty array is unbound under `set -u`; fetching
# without the quiet flag used to hit exactly that. Keep this measured.
PARABOLA_FETCH_QUIET=0 "$ROOT_DIR/scripts/fetch_shards.sh" \
  --output "$WORK/loud.bin" \
  --manifest-url "$BASE/$(basename "$MANIFEST")" \
  --manifest-sha256 "$MANIFEST_SHA" \
  --sha256 "$WHOLE_SHA" 2>/dev/null | grep -q 'Installed verified' \
  || fail "fetch failed without PARABOLA_FETCH_QUIET"
cmp -s "$WORK/original.bin" "$WORK/loud.bin" || fail "non-quiet fetch produced a different file"
pass "default (non-quiet) fetch works"

echo "SHARDED FETCH TEST PASSED."
