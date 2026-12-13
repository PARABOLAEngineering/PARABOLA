#!/usr/bin/env bash
# Builds a minimal FFmpeg sidecar binary (`ffmpeg-parabola`) tailored strictly
# to PARABOLA's headless video production pipeline.
#
# Removes unused codecs, containers, libavdevice/lavfi synthetic sources,
# ffplay, network protocols, debug info, and documentation so binary size stays
# minimal (~3-6 MiB depending on static/shared libx264).
#
# Usage:
#   ./scripts/build_minimal_ffmpeg.sh [output_prefix]
#
# Optional env vars:
#   FFMPEG_VERSION=7.1.1           FFmpeg source release tarball version
#   PARABOLA_FFMPEG_ENABLE_WEBM=0  Set to 1 to include libvpx-vp9 + libopus (.webm alpha)
#   PARABOLA_FFMPEG_STATIC=0       Set to 1 to attempt static linking of core libs

set -euo pipefail

PREFIX="${1:-$PWD/target/release}"
FFMPEG_VERSION="${FFMPEG_VERSION:-7.1.1}"
ENABLE_WEBM="${PARABOLA_FFMPEG_ENABLE_WEBM:-0}"
STATIC_LINK="${PARABOLA_FFMPEG_STATIC:-0}"
JOBS="${PARABOLA_JOBS:-$(nproc 2>/dev/null || getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}"

WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/parabola_ffmpeg_build.XXXXXX")"
trap 'rm -rf "$WORKDIR"' EXIT

TARBALL="ffmpeg-${FFMPEG_VERSION}.tar.xz"
URL="https://ffmpeg.org/releases/${TARBALL}"

echo "[parabola] Workdir: $WORKDIR"
echo "[parabola] Downloading FFmpeg ${FFMPEG_VERSION}..."
curl -fsSL "$URL" -o "$WORKDIR/$TARBALL"
tar -xf "$WORKDIR/$TARBALL" -C "$WORKDIR"

SRCDIR="$WORKDIR/ffmpeg-${FFMPEG_VERSION}"
STAGE="$WORKDIR/stage"
mkdir -p "$PREFIX" "$STAGE"

CFG_FLAGS=(
  "--prefix=$STAGE"
  "--disable-everything"
  "--disable-debug"
  "--disable-doc"
  "--disable-htmlpages"
  "--disable-manpages"
  "--disable-podpages"
  "--disable-txtpages"
  "--disable-ffplay"
  "--disable-network"
  "--disable-autodetect"
  "--disable-avdevice"
  "--disable-postproc"
  "--enable-ffmpeg"
  "--enable-ffprobe"
  "--enable-gpl"
  "--enable-protocol=pipe,file"
  "--enable-demuxer=rawvideo,wav,mov,mp3,aac,ogg,flac"
  "--enable-muxer=mp4,mov,rawvideo"
  "--enable-decoder=rawvideo,pcm_s16le,pcm_f32le,qtrle,h264,aac,mp3,vorbis,flac"
  "--enable-encoder=libx264,qtrle,aac"
  "--enable-filter=format,scale,aresample,aformat,anull"
  "--enable-libx264"
)

if [[ "$ENABLE_WEBM" == "1" ]]; then
  CFG_FLAGS+=(
    "--enable-libvpx"
    "--enable-libopus"
    "--enable-muxer=webm"
    "--enable-encoder=libvpx_vp9,libopus"
  )
fi

if [[ "$STATIC_LINK" == "1" ]]; then
  CFG_FLAGS+=("--extra-ldflags=-static-libgcc")
fi

pushd "$SRCDIR" >/dev/null
./configure "${CFG_FLAGS[@]}"
make -j"$JOBS"
make install
popd >/dev/null

strip --strip-unneeded "$STAGE/bin/ffmpeg" "$STAGE/bin/ffprobe" || true
install -m 0755 "$STAGE/bin/ffmpeg" "$PREFIX/ffmpeg-parabola"
install -m 0755 "$STAGE/bin/ffprobe" "$PREFIX/ffprobe-parabola"

echo "[parabola] Minimal FFmpeg installed:"
ls -lh "$PREFIX/ffmpeg-parabola" "$PREFIX/ffprobe-parabola"
"$PREFIX/ffmpeg-parabola" -version | head -n 2
