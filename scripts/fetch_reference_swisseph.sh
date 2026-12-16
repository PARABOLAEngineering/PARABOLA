#!/usr/bin/env bash
# Fetches and builds the upstream Swiss Ephemeris as the parity suite's
# black-box REFERENCE library.
#
# Clean-room and licensing rules (see docs/PROVENANCE.md):
#   * The checkout lives in parity_bench/reference/ which is gitignored: no
#     Swiss Ephemeris source (copyleft / commercial licence) ever enters this
#     Apache-2.0 repository or its history.
#   * It is built unmodified with its own build files and only ever called
#     through its public swe_* C ABI by the harness (dlopen). Nobody working
#     on Laminar One reads it; contributors must not open these files.
#   * The pinned commit makes every parity run reproducible.
#
# Usage: scripts/fetch_reference_swisseph.sh [--force]
# Env:   PARABOLA_SWE_REF   tag or full commit SHA to fetch (default below)
#        PARABOLA_SWE_SHA   expected commit   (default below; checked)
# The default pins Swiss Ephemeris 3.01.01 (the current SE3 release line).
# The project publishes SE3 from the aloistr/swisseph3 repository; the same
# build + relink procedure as 2.x produces libswe_reference.so for black-box
# dlopen() calls. 3.00/3.00.01 removed Moshier, changed Delta-T defaults,
# heliocentric aberration, fixed-star speeds and several API semantics.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REF_DIR="$ROOT_DIR/parity_bench/reference"
SRC_DIR="$REF_DIR/swisseph"
REPO_URL="https://github.com/aloistr/swisseph3.git"
SWE_REF="${PARABOLA_SWE_REF:-v3.01.01}"
SWE_SHA="${PARABOLA_SWE_SHA:-ac39b3302b400b2b5f5de15cb288e338379bd501}"
LIB="$REF_DIR/libswe_reference.so"
STAMP="$REF_DIR/.built-$SWE_SHA"

if [ "${1:-}" != "--force" ] && [ -f "$STAMP" ] && [ -f "$LIB" ]; then
  echo "reference Swiss Ephemeris $SWE_REF ($SWE_SHA) already built: $LIB"
  exit 0
fi

mkdir -p "$REF_DIR"
if [ ! -d "$SRC_DIR/.git" ]; then
  git init --quiet "$SRC_DIR"
  git -C "$SRC_DIR" remote add origin "$REPO_URL"
fi
if [[ "$SWE_REF" =~ ^[0-9a-f]{40}$ ]]; then
  git -C "$SRC_DIR" fetch --quiet --depth 1 origin "$SWE_REF"
else
  git -C "$SRC_DIR" fetch --quiet --depth 1 origin "refs/tags/$SWE_REF:refs/tags/$SWE_REF"
fi
git -C "$SRC_DIR" -c advice.detachedHead=false checkout --quiet --force FETCH_HEAD
HEAD_SHA="$(git -C "$SRC_DIR" rev-parse HEAD)"
if [ -n "$SWE_SHA" ] && [ "$HEAD_SHA" != "$SWE_SHA" ]; then
  echo "error: $SWE_REF resolved to $HEAD_SHA, expected $SWE_SHA" >&2
  echo "       (set PARABOLA_SWE_SHA to accept a new pin deliberately)" >&2
  exit 1
fi

# Build with upstream's own build files, untouched. SE3's makefile builds the
# static archive libswe.a (there is no libswe.so target); compile it first so
# the object files exist, then relink those objects into a self-contained
# shared library with -lm/-ldl so dlopen() resolves on its own.
make -C "$SRC_DIR" --quiet clean >/dev/null 2>&1 || true
make -C "$SRC_DIR" --quiet libswe.a >/dev/null
objs=("$SRC_DIR"/*.o)
"${CC:-cc}" -shared -o "$LIB" "${objs[@]}" -lm -ldl
rm -f "$REF_DIR"/.built-*
touch "$STAMP"
echo "built reference Swiss Ephemeris $SWE_REF ($HEAD_SHA): $LIB"
echo "ephemeris files: $SRC_DIR/ephe"
