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
#
# All the download/verification work lives in scripts/fetch_shards.sh, which
# also provisions the rebuild inputs pinned in ephe/EPHE_INPUTS.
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

if [ -z "$URL" ] && [ -z "$MANIFEST_URL" ]; then
  echo "ERROR: $SOURCE_FILE needs url= or manifest_url= plus sha256=" >&2
  echo "       Re-pin it with 'scripts/publish_ephemeris_release.sh TAG'." >&2
  exit 1
fi
if [ -z "$SHA" ]; then
  echo "ERROR: $SOURCE_FILE needs sha256=" >&2
  exit 1
fi

ARGS=(
  --output "$EPHE_DIR/ephe_blob.bin"
  --sha256 "$SHA"
)
if [ -n "$MANIFEST_URL" ]; then
  ARGS+=(--manifest-url "$MANIFEST_URL")
  [ -n "$MANIFEST_SHA" ] && ARGS+=(--manifest-sha256 "$MANIFEST_SHA")
  [ -n "$PART_BASE_URL" ] && ARGS+=(--part-base-url "$PART_BASE_URL")
else
  ARGS+=(--url "$URL")
fi

exec "$ROOT_DIR/scripts/fetch_shards.sh" "${ARGS[@]}"
