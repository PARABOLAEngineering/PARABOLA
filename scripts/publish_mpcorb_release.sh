#!/usr/bin/env bash
# Rebuilds the MPCORB asteroid catalogue DLC from the Minor Planet Center and publishes it.
#   scripts/publish_mpcorb_release.sh            # tag asteroids-mpcorb-YYYYMMDD
#   SKIP_UPLOAD=1 scripts/publish_mpcorb_release.sh   # build and pin locally only
# Then commit the re-pinned crates/parabola-store/src/asteroid_dlc.rs.
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
REPO="${PARABOLA_RELEASE_REPO:-PARABOLAEngineering/PARABOLA}"
DATE="$(date -u +%Y%m%d)"
TAG="${1:-asteroids-mpcorb-$DATE}"
EPHE="$ROOT_DIR/core/LaminarOne/ephe"
SRC="${MPCORB_SOURCE:-$EPHE/mpcorb_extended.json.gz}"
PARTS="$EPHE/shards_mpcorb"

if [[ ! -f "$SRC" || -n "${REFRESH:-}" ]]; then
  curl -fL --retry 3 -o "$SRC" https://minorplanetcenter.net/Extended_Files/mpcorb_extended.json.gz
fi
python3 "$ROOT_DIR/scripts/pack_mpcorb.py" "$SRC" --output "$EPHE/mpcorb.bin"
gzip -9 -k -f "$EPHE/mpcorb.bin"
python3 "$ROOT_DIR/scripts/shard_ephemeris_blob.py" --input "$EPHE/mpcorb.bin.gz" \
  --output-dir "$PARTS" --profile "mpcorb-$DATE" --verify
MANIFEST="$PARTS/mpcorb.parts.json"
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}
file_bytes() { stat -c '%s' "$1" 2>/dev/null || stat -f '%z' "$1"; }

MANIFEST_SHA="$(sha256_file "$MANIFEST")"
BYTES="$(file_bytes "$EPHE/mpcorb.bin.gz")"

if [[ -z "${SKIP_UPLOAD:-}" ]]; then
  gh release create "$TAG" "$PARTS"/mpcorb.bin.gz.part-* "$MANIFEST" \
    --repo "$REPO" --latest=false \
    --title "Asteroid catalogue ($TAG)" \
    --notes "Every minor planet in the IAU Minor Planet Center's MPCORB catalogue, compiled for PARABOLA (scripts/pack_mpcorb.py), gzipped and split into verified shards. Data: Minor Planet Center, Smithsonian Astrophysical Observatory. Manifest SHA-256: $MANIFEST_SHA."
fi

python3 - "$ROOT_DIR/crates/parabola-store/src/asteroid_dlc.rs" "$REPO" "$TAG" "$MANIFEST_SHA" "$BYTES" <<'PY'
import re, sys
p, repo, tag, sha, size = sys.argv[1:]
s = open(p).read()
s = re.sub(r'MANIFEST_URL: &str = "[^"]*"', f'MANIFEST_URL: &str = "https://github.com/{repo}/releases/download/{tag}/mpcorb.parts.json"', s)
s = re.sub(r'MANIFEST_SHA256: &str = "[^"]*"', f'MANIFEST_SHA256: &str = "{sha}"', s)
s = re.sub(r'DOWNLOAD_BYTES: u64 = [0-9_]+', f'DOWNLOAD_BYTES: u64 = {size}', s)
open(p, "w").write(s)
PY
echo "==> $TAG: manifest $MANIFEST_SHA, $BYTES bytes; pinned in asteroid_dlc.rs"
