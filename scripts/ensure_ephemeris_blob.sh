#!/usr/bin/env bash
# Makes sure core/LaminarOne/ephe/ephe_blob.bin exists and covers the epoch
# span a build needs.
#
# Order of preference (cheapest first):
#   1. an existing blob that matches the SHA-256 pinned in ephe/EPHE_SOURCE,
#   2. the already-packed blob published as verified shards (EPHE_SOURCE),
#   3. a clean-room rebuild from the NASA/JPL sources (opt-in, ~4 GB download).
#
# Every Linux artifact (tarball, Flatpak, Snap) embeds this file, so CI must be
# able to produce it in a fresh checkout. Nothing here writes to Git.
#
# The coverage span is read from the blob header (`PARABOLA-EPHE-00`, i32
# start/end years at byte offsets 24/28), not from the human-written
# `profile=` label in EPHE_SOURCE, because that label only records which
# packer invocation produced the uploaded file.
#
#   scripts/ensure_ephemeris_blob.sh                        # full span
#   scripts/ensure_ephemeris_blob.sh --profile mobile       # 1550..2650 span
#   scripts/ensure_ephemeris_blob.sh --profile full --rebuild-from-sources
#
# Escape hatch for offline hosts that already have any usable blob:
#   PARABOLA_EPHE_ALLOW_EXISTING=1 scripts/ensure_ephemeris_blob.sh --profile full
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPHE_DIR="$ROOT_DIR/core/LaminarOne/ephe"
SOURCE_FILE="$EPHE_DIR/EPHE_SOURCE"
BLOB="$EPHE_DIR/ephe_blob.bin"

PROFILE="${PARABOLA_EPHE_PROFILE:-full}"
REBUILD=0
ALLOW_EXISTING="${PARABOLA_EPHE_ALLOW_EXISTING:-0}"

while [ $# -gt 0 ]; do
  case "$1" in
    --profile)
      shift
      [ $# -gt 0 ] || { echo "ERROR: --profile requires an argument (full|historical|mobile)" >&2; exit 1; }
      PROFILE="$1"
      ;;
    --rebuild-from-sources) REBUILD=1 ;;
    *) echo "Usage: $0 [--profile full|historical|mobile] [--rebuild-from-sources]" >&2; exit 1 ;;
  esac
  shift
done

case "$PROFILE" in
  full|historical|mobile|modern) ;;
  *) echo "ERROR: unsupported --profile '$PROFILE' (expected full|historical|mobile)" >&2; exit 1 ;;
esac
# `modern` is the packer's alias for the 1550..2650 span.
[ "$PROFILE" = "modern" ] && PROFILE="mobile"

profile_span() {
  case "$1" in
    full) echo "-13000 17000" ;;
    historical) echo "-3000 3000" ;;
    mobile) echo "1550 2650" ;;
    *) echo "" ;;
  esac
}

field() { sed -n "s/^$1=//p" "$SOURCE_FILE" | head -n 1; }

if command -v python3 >/dev/null 2>&1; then PYTHON_BIN=python3; else PYTHON_BIN=python; fi
PINNED_SHA="$(field sha256)"
[ -n "$PINNED_SHA" ] || { echo "ERROR: $SOURCE_FILE is missing sha256=" >&2; exit 1; }

sha_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

# Prints "<start> <end>" for a PARABOLA-EPHE-00 container, or nothing if the
# header cannot be recognised.
blob_span() {
  "$PYTHON_BIN" - "$1" <<'PY' 2>/dev/null || true
import struct, sys
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(newline="\n")
with open(sys.argv[1], "rb") as handle:
    head = handle.read(32)
if len(head) < 32 or head[:16] != b"PARABOLA-EPHE-00":
    raise SystemExit(0)
start, end = struct.unpack("<ii", head[24:32])
print(f"{start} {end}")
PY
}

blob_covers() {
  local span start end want_start want_end
  span="$(blob_span "$1")"
  [ -n "$span" ] || return 1
  span="${span%$'\r'}"
  start="${span% *}"; end="${span#* }"
  read -r want_start want_end <<< "$(profile_span "$2")"
  [ -n "$want_start" ] || return 1
  [ "$start" -le "$want_start" ] && [ "$end" -ge "$want_end" ]
}

verified_pinned_blob() {
  [ -f "$BLOB" ] || return 1
  [ "$(sha_of "$BLOB")" = "$PINNED_SHA" ]
}

describe() {
  local span; span="$(blob_span "$BLOB")"
  if [ -n "$span" ]; then printf 'span %s..%s' "${span% *}" "${span#* }"; else printf 'unknown span'; fi
}

cover_or_die() {
  local why="$1"
  if blob_covers "$BLOB" "$PROFILE"; then
    echo "==> Ephemeris blob ready: $BLOB ($(describe), covers requested '$PROFILE' profile)"
    printf '    sha256=%s\n' "$(sha_of "$BLOB")"
    exit 0
  fi
  echo "==> Blob present ($(describe)) but it does not cover the requested '$PROFILE' span"
  if [ "$ALLOW_EXISTING" = "1" ]; then
    echo "    WARNING: PARABOLA_EPHE_ALLOW_EXISTING=1 — packaging the narrower span anyway" >&2
    printf '    sha256=%s\n' "$(sha_of "$BLOB")"
    exit 0
  fi
  echo "ERROR: refusing to package a blob that does not cover the '$PROFILE' profile ($why)." >&2
  echo "       Re-run with --rebuild-from-sources (needs ~4 GB of NASA/JPL data and a Rust toolchain)," >&2
  echo "       or publish a '$PROFILE' blob and pin it in core/LaminarOne/ephe/EPHE_SOURCE." >&2
  echo "       PARABOLA_EPHE_ALLOW_EXISTING=1 accepts the narrower span on purpose." >&2
  exit 1
}

if verified_pinned_blob; then
  cover_or_die "existing blob matches the pinned sha256"
elif [ -f "$BLOB" ]; then
  echo "==> Existing blob does not match the pinned sha256 ($PINNED_SHA)" >&2
  if [ "$REBUILD" != "1" ] && [ "$ALLOW_EXISTING" = "1" ]; then
    cover_or_die "unverified local blob"
  fi
fi

if [ "$REBUILD" != "1" ]; then
  if [ -n "$(field url)" ] || [ -n "$(field manifest_url)" ]; then
    echo "==> Fetching the published ephemeris blob pinned in ephe/EPHE_SOURCE"
    if ! "$ROOT_DIR/scripts/fetch_ephemeris_blob.sh"; then
      echo "ERROR: could not download the pinned ephemeris blob." >&2
      echo "       The GitHub release named in core/LaminarOne/ephe/EPHE_SOURCE may be gone" >&2
      echo "       (deleted tags take their release assets with them). Re-publish it with" >&2
      echo "       'scripts/publish_ephemeris_release.sh <tag>', or rebuild locally with" >&2
      echo "       'scripts/ensure_ephemeris_blob.sh --rebuild-from-sources'." >&2
      exit 1
    fi
    verified_pinned_blob || { echo "ERROR: fetched blob does not match the pinned sha256" >&2; exit 1; }
    cover_or_die "published blob"
  fi
  echo "ERROR: no usable blob and $SOURCE_FILE pins no download location" >&2
  echo "       Re-run with --rebuild-from-sources." >&2
  exit 1
fi

echo "==> Rebuilding the ephemeris blob from NASA/JPL sources (profile: $PROFILE)"

# Derived tables that no in-tree converter can produce (ast300_cheb.bin) and
# optional pre-converted kernels come from verified release shards when pinned
# in ephe/EPHE_INPUTS; everything else is downloaded from NASA/JPL and USNO.
"$ROOT_DIR/scripts/fetch_ephemeris_inputs.sh" || {
  echo "ERROR: could not obtain the pinned rebuild inputs." >&2
  exit 1
}

# The NASA/JPL kernels are always needed (asteroid table inputs, leap seconds,
# Earth orientation, and the planetary/lunar SPK that the packer reads). Only
# the two ~3 GB DE441 halves can be skipped: they are needed exclusively to
# regenerate the derived de441/sb441 tables, and are unnecessary when those
# tables are already present (pinned shards or a previous rebuild).
need_de441=1
if [ "$PROFILE" = "mobile" ]; then
  need_de441=0
elif [ -s "$EPHE_DIR/de441_cheb.bin" ] && [ -s "$EPHE_DIR/sb441_c4_cheb.bin" ]; then
  need_de441=0
fi
if [ "$need_de441" = "1" ]; then
  "$ROOT_DIR/scripts/fetch_ephemeris_sources.sh"
else
  "$ROOT_DIR/scripts/fetch_ephemeris_sources.sh" --small
fi

if [ ! -f "$EPHE_DIR/ast300_cheb.bin" ]; then
  echo "ERROR: core/LaminarOne/ephe/ast300_cheb.bin is missing." >&2
  echo "       The 300-asteroid Chebyshev table has no in-tree converter yet" >&2
  echo "       (see docs/REBUILDING_EPHEMERIS.md, 'Known gap'), so it is published as" >&2
  echo "       verified shards instead. Pin it once with" >&2
  echo "       'scripts/publish_ephemeris_release.sh --with-build-inputs TAG'," >&2
  echo "       or place the file in core/LaminarOne/ephe/ by hand." >&2
  exit 1
fi

if [ "$PROFILE" != "mobile" ]; then
  echo "==> Converting de441/sb441 SPK kernels (Rust, clean-room)"
  rustc -O --edition 2021 -o "$EPHE_DIR/pack_de441" "$ROOT_DIR/core/LaminarOne/pack_de441.rs"
  "$EPHE_DIR/pack_de441" "$EPHE_DIR"
  rm -f "$EPHE_DIR/pack_de441"
fi

# pack_cleanroom_ephe.py only knows the DE441 span ('full') and the DE440 one
# ('modern'); mobile (1550..2650) uses DE440, everything wider uses DE441.
CLEANROOM_PROFILE=full
[ "$PROFILE" = "mobile" ] && CLEANROOM_PROFILE=modern

echo "==> Packing the clean-room aux container (pack_cleanroom_ephe.py --profile $CLEANROOM_PROFILE)"
python3 "$ROOT_DIR/core/LaminarOne/pack_cleanroom_ephe.py" --profile "$CLEANROOM_PROFILE"

echo "==> Packing PARABOLA-CZ-01 blob (pack_ephe.py --profile $PROFILE)"
python3 "$ROOT_DIR/core/LaminarOne/pack_ephe.py" --profile "$PROFILE"

[ -s "$BLOB" ] || { echo "ERROR: packer did not produce $BLOB" >&2; exit 1; }
cover_or_die "rebuild finished"
