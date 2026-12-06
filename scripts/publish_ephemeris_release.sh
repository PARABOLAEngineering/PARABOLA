#!/usr/bin/env bash
# Packs the mobile ephemeris, splits it into GitHub-friendly shards, uploads
# the shards + manifest as a GitHub release, and pins the manifest in
# core/LaminarOne/ephe/EPHE_SOURCE for source builds (F-Droid).
# Usage: scripts/publish_ephemeris_release.sh ephemeris-mobile-2 [packed.bin]
# Needs the JPL inputs in core/LaminarOne/ephe unless a packed file is given.
set -euo pipefail

# Every temp directory we create is removed on exit, including when an upload
# fails halfway; the parts can be hundreds of megabytes.
WORK_DIRS=()
cleanup() {
  if [ "${#WORK_DIRS[@]}" -gt 0 ]; then
    rm -rf "${WORK_DIRS[@]}"
  fi
}
trap cleanup EXIT

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="${1:?usage: $0 TAG [packed-blob]}"
REPO="${PARABOLA_RELEASE_REPO:-PARABOLAEngineering/PARABOLA}"
PROFILE="${PARABOLA_EPHE_PROFILE:-mobile}"
BLOB="${2:-}"
if [ -z "$BLOB" ]; then
  PACK_DIR="$(mktemp -d)"
  WORK_DIRS+=("$PACK_DIR")
  BLOB="$PACK_DIR/ephe_blob.bin"
  python3 "$ROOT_DIR/core/LaminarOne/pack_ephe.py" \
    --profile "$PROFILE" --output "$BLOB"
fi

PARTS_ROOT="$(mktemp -d)"
WORK_DIRS+=("$PARTS_ROOT")
PARTS_DIR="$PARTS_ROOT/ephe_blob.parts"
python3 "$ROOT_DIR/scripts/shard_ephemeris_blob.py" \
  --input "$BLOB" \
  --output-dir "$PARTS_DIR" \
  --profile "$PROFILE" \
  --verify

MANIFEST="$PARTS_DIR/ephe_blob.parts.json"
SHA="$(python3 - "$MANIFEST" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["sha256"])
PY
)"
COUNT="$(python3 - "$MANIFEST" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["partCount"])
PY
)"
MANIFEST_SHA="$(sha256sum "$MANIFEST" | cut -d' ' -f1)"

gh release create "$TAG" \
  "$PARTS_DIR"/ephe_blob.bin.part-* \
  "$MANIFEST" \
  --repo "$REPO" --latest=false \
  --title "Ephemeris data ($TAG)" \
  --notes "Packed PARABOLA-CZ-01 ephemeris, profile $PROFILE, split into $COUNT verified shards for GitHub hosting. Public-domain NASA/JPL DE441/SB441/CODES and USNO data; see core/LaminarOne/ephe/CLEANROOM_PROVENANCE.md. Whole-blob SHA-256: $SHA. Manifest SHA-256: $MANIFEST_SHA."

cat > "$ROOT_DIR/core/LaminarOne/ephe/EPHE_SOURCE" <<PIN
# Packed ephemeris for source builds that cannot regenerate it (F-Droid).
# Written by scripts/publish_ephemeris_release.sh; read by scripts/fetch_ephemeris_blob.sh.
profile=$PROFILE
manifest_url=https://github.com/$REPO/releases/download/$TAG/ephe_blob.parts.json
manifest_sha256=$MANIFEST_SHA
sha256=$SHA
part_count=$COUNT
PIN
echo "==> Published $TAG ($COUNT parts, whole-blob SHA $SHA)."
echo "==> Commit core/LaminarOne/ephe/EPHE_SOURCE."
