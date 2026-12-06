#!/usr/bin/env bash
# Downloads the packed ephemeris named in core/LaminarOne/ephe/EPHE_SOURCE and
# installs it as core/LaminarOne/ephe/ephe_blob.bin.
#
# The pin may name either one file (`url=` + `sha256=`) or a shard manifest
# (`manifest_url=` + `manifest_sha256=` + `sha256=`). Shards are verified
# individually, concatenated in order, and the reassembled blob is verified
# against the pinned SHA-256 before it is installed. This is used by the
# F-Droid recipe, which cannot regenerate the ~4 GB of NASA/JPL kernels.
# The data is public domain (NASA/JPL DE441, SB441, CODES; USNO tables).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPHE_DIR="$ROOT_DIR/core/LaminarOne/ephe"
SOURCE_FILE="$EPHE_DIR/EPHE_SOURCE"

field() { sed -n "s/^$1=//p" "$SOURCE_FILE" | head -n 1; }
URL="$(field url)"
SHA="$(field sha256)"
MANIFEST_URL="$(field manifest_url)"
MANIFEST_SHA="$(field manifest_sha256)"
PART_BASE_URL="$(field part_base_url)"
[ -n "$URL" ] || [ -n "$MANIFEST_URL" ] || {
  echo "ERROR: $SOURCE_FILE needs url= or manifest_url= plus sha256=" >&2
  exit 1
}
[ -n "$SHA" ] || { echo "ERROR: $SOURCE_FILE needs sha256=" >&2; exit 1; }

OUT="$EPHE_DIR/ephe_blob.bin"
if [ -f "$OUT" ] && echo "$SHA  $OUT" | sha256sum -c --status; then
  echo "==> Ephemeris already present and verified: $OUT"
  exit 0
fi

TMP="$OUT.part"
WORK="$(mktemp -d)"
trap 'rm -f "$TMP"; rm -rf "$WORK"' EXIT

download() {
  local url="$1" dest="$2"
  echo "==> Downloading $url"
  curl -fL --retry 3 --proto '=https' -o "$dest" "$url"
}

if [ -n "$MANIFEST_URL" ]; then
  MANIFEST="$WORK/ephe_blob.parts.json"
  download "$MANIFEST_URL" "$MANIFEST"
  if [ -n "$MANIFEST_SHA" ] && ! echo "$MANIFEST_SHA  $MANIFEST" | sha256sum -c --status; then
    echo "ERROR: shard manifest checksum mismatch (expected $MANIFEST_SHA)" >&2
    exit 1
  fi

  # Read the manifest with Python (already required by the pack scripts) so we
  # do not depend on jq being installed on minimal build hosts.
  mapfile -t META < <(python3 - "$MANIFEST" <<'PY'
import json, sys
m = json.load(open(sys.argv[1]))
for p in m["parts"]:
    print(f'{p["name"]}\t{p["sha256"]}\t{p["bytes"]}')
PY
)
  MANIFEST_SHA_FROM_JSON="$(python3 - "$MANIFEST" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["sha256"])
PY
)"
  if [ "$MANIFEST_SHA_FROM_JSON" != "$SHA" ]; then
    echo "ERROR: manifest whole-blob SHA ($MANIFEST_SHA_FROM_JSON) does not match pinned sha256 ($SHA)" >&2
    exit 1
  fi

  if [ -z "$PART_BASE_URL" ]; then
    PART_BASE_URL="$(dirname "$MANIFEST_URL")"
  fi
  PART_BASE_URL="${PART_BASE_URL%/}"

  EXPECTED_BYTES="$(python3 - "$MANIFEST" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["totalBytes"])
PY
)"
  : > "$TMP"
  for line in "${META[@]}"; do
    IFS=$'\t' read -r NAME PART_SHA PART_BYTES <<< "$line"
    PART="$WORK/$NAME"
    download "$PART_BASE_URL/$NAME" "$PART"
    if ! echo "$PART_SHA  $PART" | sha256sum -c --status; then
      echo "ERROR: checksum mismatch for shard $NAME" >&2
      exit 1
    fi
    ACTUAL_BYTES="$(stat -c '%s' "$PART" 2>/dev/null || stat -f '%z' "$PART")"
    if [ "$ACTUAL_BYTES" != "$PART_BYTES" ]; then
      echo "ERROR: shard $NAME has $ACTUAL_BYTES bytes, expected $PART_BYTES" >&2
      exit 1
    fi
    cat "$PART" >> "$TMP"
  done
  ACTUAL_TOTAL="$(stat -c '%s' "$TMP" 2>/dev/null || stat -f '%z' "$TMP")"
  if [ "$ACTUAL_TOTAL" != "$EXPECTED_BYTES" ]; then
    echo "ERROR: reassembled blob has $ACTUAL_TOTAL bytes, expected $EXPECTED_BYTES" >&2
    exit 1
  fi
else
  download "$URL" "$TMP"
fi

if ! echo "$SHA  $TMP" | sha256sum -c --status; then
  echo "ERROR: ephemeris checksum mismatch (expected $SHA, got $(sha256sum "$TMP" | cut -d' ' -f1))" >&2
  exit 1
fi
mv -f "$TMP" "$OUT"
echo "==> Installed verified ephemeris: $OUT"
