#!/usr/bin/env bash
# Downloads every public-domain input PARABOLA's ephemeris is built from, from
# NASA/JPL and USNO, into core/LaminarOne/ephe/naif_cache, and refuses any file
# whose SHA-256 differs from core/LaminarOne/ephe/EPHE_SOURCES.sha256.
#
#   scripts/fetch_ephemeris_sources.sh            # everything (~4 GB)
#   scripts/fetch_ephemeris_sources.sh --small    # skip DE441 (asteroids, tables)
#
# Then rebuild: see docs/REBUILDING_EPHEMERIS.md.
# Unpinned: finals2000A.all (USNO republishes it weekly) and the Horizons
# Chiron/Pholus vectors, which pack_cleanroom_ephe.py fetches itself.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPHE_DIR="$ROOT_DIR/core/LaminarOne/ephe"
CACHE="$EPHE_DIR/naif_cache"
PINS="$EPHE_DIR/EPHE_SOURCES.sha256"
mkdir -p "$CACHE"

NAIF=https://naif.jpl.nasa.gov/pub/naif/generic_kernels
SOURCES=(
  # JPL DE441 planetary and lunar ephemeris, -13200..17191 CE (two halves)
  "$NAIF/spk/planets/de441_part-1.bsp"
  "$NAIF/spk/planets/de441_part-2.bsp"
  # JPL DE440 planetary and lunar ephemeris, 1550..2650 CE (the mobile profile)
  "$NAIF/spk/planets/de440.bsp"
  # JPL SB441-N16: Ceres, Pallas, Juno, Vesta and 12 more, integrated with DE441
  "https://ssd.jpl.nasa.gov/ftp/eph/small_bodies/asteroids_de441/sb441-n16.bsp"
  # NAIF CODES 300 asteroids (Jim Baer), with its comment and frame kernels
  "$NAIF/spk/asteroids/codes_300ast_20100725.bsp"
  "$NAIF/spk/asteroids/codes_300ast_20100725.cmt"
  "$NAIF/spk/asteroids/codes_300ast_20100725.tf"
  # USNO leap seconds
  "https://maia.usno.navy.mil/ser7/tai-utc.dat"
)
UNPINNED=("https://maia.usno.navy.mil/ser7/finals2000A.all")

small=0
[ "${1:-}" = "--small" ] && small=1

pin() { awk -v f="$1" '$2 == f { print $1 }' "$PINS"; }

# GNU coreutils on Linux; macOS ships `shasum` instead of `sha256sum`.
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}
sha256_matches() { [ "$(sha256_file "$1")" = "$2" ]; }

for url in "${SOURCES[@]}"; do
  name="$(basename "$url")"
  [ "$small" = 1 ] && [[ "$name" == de441_* ]] && continue
  want="$(pin "$name")"
  [ -n "$want" ] || { echo "ERROR: no pinned SHA-256 for $name in $PINS" >&2; exit 1; }
  out="$CACHE/$name"
  if [ -f "$out" ] && sha256_matches "$out" "$want"; then
    echo "==> $name already verified"
    continue
  fi
  echo "==> Downloading $name"
  curl -fL --retry 3 --proto '=https' -C - -o "$out.part" "$url"
  if ! sha256_matches "$out.part" "$want"; then
    echo "ERROR: $name checksum mismatch (want $want, got $(sha256_file "$out.part"))" >&2
    rm -f "$out.part"
    exit 1
  fi
  mv -f "$out.part" "$out"
  echo "==> $name verified"
done

for url in "${UNPINNED[@]}"; do
  echo "==> Downloading $(basename "$url") (changes weekly; not pinned)"
  curl -fL --retry 3 --proto '=https' -o "$CACHE/$(basename "$url")" "$url"
done
echo "==> All sources in $CACHE. Next: docs/REBUILDING_EPHEMERIS.md"

for url in "${UNPINNED[@]}"; do
  echo "==> Downloading $(basename "$url") (changes weekly; not pinned)"
  curl -fL --retry 3 --proto '=https' -o "$CACHE/$(basename "$url")" "$url"
done
echo "==> All sources in $CACHE. Next: docs/REBUILDING_EPHEMERIS.md"
