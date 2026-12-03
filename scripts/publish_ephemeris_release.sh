#!/usr/bin/env bash
# Packs the mobile ephemeris, uploads it as a GitHub release asset under TAG
# and pins it in core/LaminarOne/ephe/EPHE_SOURCE for source builds (F-Droid).
# Usage: scripts/publish_ephemeris_release.sh ephemeris-mobile-2 [packed.bin]
# Needs the JPL inputs in core/LaminarOne/ephe unless a packed file is given.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TAG="${1:?usage: $0 TAG [packed-blob]}"
REPO="PARABOLAEngineering/PARABOLA"
BLOB="${2:-}"
if [ -z "$BLOB" ]; then
  BLOB="$(mktemp -d)/ephe_blob_mobile.bin"
  python3 "$ROOT_DIR/core/LaminarOne/pack_ephe.py" --profile mobile --output "$BLOB"
fi
NAME="ephe_blob_mobile.bin"
STAGED="$(mktemp -d)/$NAME"
cp -f "$BLOB" "$STAGED"
SHA="$(sha256sum "$STAGED" | cut -d' ' -f1)"

gh release create "$TAG" "$STAGED" --repo "$REPO" --latest=false \
  --title "Ephemeris data ($TAG)" \
  --notes "Packed PARABOLA-CZ-01 ephemeris, mobile profile (1550-2650 CE), for building PARABOLA from source. Public-domain NASA/JPL DE441/SB441/CODES and USNO data; see core/LaminarOne/ephe/CLEANROOM_PROVENANCE.md. SHA-256: $SHA"

cat > "$ROOT_DIR/core/LaminarOne/ephe/EPHE_SOURCE" <<PIN
# Packed ephemeris for source builds that cannot regenerate it (F-Droid).
# Written by scripts/publish_ephemeris_release.sh; read by scripts/fetch_ephemeris_blob.sh.
profile=mobile
url=https://github.com/$REPO/releases/download/$TAG/$NAME
sha256=$SHA
PIN
echo "==> Published $TAG ($SHA); commit core/LaminarOne/ephe/EPHE_SOURCE."
