#!/usr/bin/env bash
# Downloads the packed ephemeris named in core/LaminarOne/ephe/EPHE_SOURCE and
# installs it as core/LaminarOne/ephe/ephe_blob.bin, refusing any file whose
# SHA-256 differs. Used by the F-Droid recipe, which cannot regenerate it:
# that takes ~4 GB of NASA/JPL kernels (see pack_de441.rs, pack_ephe.py).
# The data is public domain (NASA/JPL DE441, SB441, CODES; USNO tables).
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPHE_DIR="$ROOT_DIR/core/LaminarOne/ephe"
SOURCE_FILE="$EPHE_DIR/EPHE_SOURCE"

field() { sed -n "s/^$1=//p" "$SOURCE_FILE" | head -n 1; }
URL="$(field url)"
SHA="$(field sha256)"
[ -n "$URL" ] && [ -n "$SHA" ] || { echo "ERROR: $SOURCE_FILE needs url= and sha256=" >&2; exit 1; }

OUT="$EPHE_DIR/ephe_blob.bin"
if [ -f "$OUT" ] && echo "$SHA  $OUT" | sha256sum -c --status; then
  echo "==> Ephemeris already present and verified: $OUT"
  exit 0
fi

TMP="$OUT.part"
trap 'rm -f "$TMP"' EXIT
echo "==> Downloading ephemeris: $URL"
curl -fL --retry 3 --proto '=https' -o "$TMP" "$URL"
if ! echo "$SHA  $TMP" | sha256sum -c --status; then
  echo "ERROR: ephemeris checksum mismatch (expected $SHA, got $(sha256sum "$TMP" | cut -d' ' -f1))" >&2
  exit 1
fi
mv -f "$TMP" "$OUT"
echo "==> Ephemeris verified: $OUT"
