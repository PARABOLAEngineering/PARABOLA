#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"

REUSE_BUNDLE=0
PACK_DIRECT=0
VERSION="${PARABOLA_VERSION:-$(parabola_version_name)}"
[ -n "$VERSION" ] || VERSION="1.0.0"
SNAP_ARCH="amd64"; [ "$(uname -m)" = "aarch64" ] && SNAP_ARCH="arm64"

while [ $# -gt 0 ]; do
  case "$1" in
    --reuse-bundle) REUSE_BUNDLE=1 ;;
    --pack-direct)  PACK_DIRECT=1 ;;
    *) echo "Usage: $0 [--reuse-bundle] [--pack-direct]" >&2; exit 1 ;;
  esac
  shift
done

BUNDLE_ARGS=()
[ "$REUSE_BUNDLE" -eq 1 ] && BUNDLE_ARGS+=(--reuse)
"$ROOT_DIR/scripts/build_linux_bundle.sh" ${BUNDLE_ARGS[@]+"${BUNDLE_ARGS[@]}"}

BUNDLE="$ROOT_DIR/dist/linux-bundle"
if [ ! -x "$BUNDLE/flutter_ui" ] || [ ! -f "$BUNDLE/lib/libparabola.so" ] || [ ! -f "$BUNDLE/data/ephe_blob.bin" ]; then
  echo "ERROR: $BUNDLE is incomplete (need flutter_ui, lib/libparabola.so, data/ephe_blob.bin)." >&2
  echo "       Run scripts/ensure_ephemeris_blob.sh and scripts/build_linux_bundle.sh first." >&2
  exit 1
fi

OUT_DIR="$ROOT_DIR/dist/snap"
SNAP_NAME="parabola_${VERSION}_${SNAP_ARCH}.snap"
mkdir -p "$OUT_DIR"

if [ "$PACK_DIRECT" -eq 0 ] && command -v snapcraft >/dev/null 2>&1; then
  cd "$ROOT_DIR"
  snapcraft pack --output "$OUT_DIR/$SNAP_NAME"
else
  command -v snap >/dev/null 2>&1 || { echo "ERROR: Missing 'snap' binary for direct Snap packaging" >&2; exit 1; }
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  PRIME="$TMP_DIR/prime"

  install -d "$PRIME/lib/parabola" "$PRIME/bin" "$PRIME/meta/gui"
  cp -R "$ROOT_DIR/dist/linux-bundle/." "$PRIME/lib/parabola/"
  install_file 0755 "$ROOT_DIR/packaging/linux/parabola-launcher.sh" "$PRIME/bin/parabola"
  for tool in parabola-cli apheliond; do
    [ -x "$PRIME/lib/parabola/$tool" ] || { echo "ERROR: dist/linux-bundle/$tool is missing" >&2; exit 1; }
    cp -f "$PRIME/lib/parabola/$tool" "$PRIME/bin/$tool"
    chmod 755 "$PRIME/bin/$tool"
  done
  chmod 755 "$PRIME/bin/parabola"

  cat > "$PRIME/bin/parabola-snap-launch" <<'EOF'
#!/bin/sh
set -eu
if [ -n "${SNAP:-}" ] && [ -x "$SNAP/gpu-2404/bin/gpu-2404-provider-wrapper" ] && [ -z "${PARABOLA_GPU_WRAPPED:-}" ]; then
  export PARABOLA_GPU_WRAPPED=1
  exec "$SNAP/gpu-2404/bin/gpu-2404-provider-wrapper" "$0" "$@"
fi
if [ -n "${SNAP:-}" ] && [ -x "$SNAP/gnome-platform/command-chain/desktop-launch" ] && [ -z "${PARABOLA_DESKTOP_LAUNCHED:-}" ]; then
  export PARABOLA_DESKTOP_LAUNCHED=1
  exec "$SNAP/gnome-platform/command-chain/desktop-launch" "$SNAP/bin/parabola" "$@"
fi
exec "$SNAP/bin/parabola" "$@"
EOF
  chmod 755 "$PRIME/bin/parabola-snap-launch"

  install_file 0644 "$ROOT_DIR/packaging/linux/science.deptoftheunseen.parabola.png" "$PRIME/meta/gui/icon.png"
  install_file 0644 "$ROOT_DIR/packaging/linux/science.deptoftheunseen.parabola.png" "$PRIME/meta/gui/parabola.png"
  sed 's|^Icon=.*|Icon=${SNAP}/meta/gui/parabola.png|' \
    "$ROOT_DIR/packaging/linux/science.deptoftheunseen.parabola.desktop" \
    > "$PRIME/meta/gui/parabola.desktop"

  cat > "$PRIME/meta/snap.yaml" <<EOF
name: parabola
title: PARABOLA
version: '${VERSION}'
icon: meta/gui/icon.png
contact: https://github.com/PARABOLAEngineering/PARABOLA/issues
summary: Offline FOSS astrology suite with JPL DE441 ephemeris, case vault & library
description: |
  PARABOLA is a free, libre, open-source astrological computation and research
  suite engineered in Rust (Laminar One) and Flutter under Apache-2.0.
architectures:
  - ${SNAP_ARCH}
base: core24
license: Apache-2.0
grade: stable
confinement: strict
assumes:
  - snapd2.43
environment:
  SNAP_DESKTOP_RUNTIME: \$SNAP/gnome-platform
  GTK_USE_PORTAL: '1'
  PARABOLA_EPHE_BLOB: \$SNAP/lib/parabola/data/ephe_blob.bin
  LD_LIBRARY_PATH: \$SNAP/lib/parabola/lib\${LD_LIBRARY_PATH:+:\$LD_LIBRARY_PATH}
apps:
  parabola:
    command: bin/parabola-snap-launch
    desktop: meta/gui/parabola.desktop
    plugs:
      - desktop
      - desktop-legacy
      - wayland
      - x11
      - opengl
      - gsettings
      - home
      - removable-media
      - network
      - network-bind
      - audio-playback
  cli:
    command: bin/parabola-cli
    plugs:
      - home
      - network
  apheliond:
    command: bin/apheliond
    plugs:
      - network
      - network-bind
plugs:
  gnome-46-2404:
    interface: content
    target: \$SNAP/gnome-platform
    default-provider: gnome-46-2404
  gpu-2404:
    interface: content
    target: \$SNAP/gpu-2404
    default-provider: mesa-2404
  gtk-3-themes:
    interface: content
    target: \$SNAP/data-dir/themes
    default-provider: gtk-common-themes
  icon-themes:
    interface: content
    target: \$SNAP/data-dir/icons
    default-provider: gtk-common-themes
layout:
  /usr/share/libdrm:
    bind: \$SNAP/gpu-2404/libdrm
EOF

  snap pack --check-skeleton "$PRIME"
  rm -f "$OUT_DIR/$SNAP_NAME"
  snap pack "$PRIME" "$OUT_DIR" --filename="$SNAP_NAME"
fi

if command -v unsquashfs >/dev/null 2>&1; then
  SNAP_LIST="$(unsquashfs -l "$OUT_DIR/$SNAP_NAME")"
  if echo "$SNAP_LIST" | grep -i 'PARABOLA_VAULT' >/dev/null; then
    echo "ERROR: Personal PARABOLA_VAULT leaked into $OUT_DIR/$SNAP_NAME!" >&2
    exit 1
  fi
  for req in "meta/snap.yaml" "bin/parabola" "bin/parabola-cli" "bin/apheliond" "lib/parabola/lib/libparabola.so" "lib/parabola/data/ephe_blob.bin"; do
    echo "$SNAP_LIST" | grep -F "$req" >/dev/null || { echo "ERROR: Missing '$req' inside $SNAP_NAME" >&2; exit 1; }
  done
fi

(cd "$OUT_DIR" && write_sha256_file . "SHA256SUMS.txt" "$SNAP_NAME")
echo "==> Built Snap package in $OUT_DIR:"
ls -lh "$OUT_DIR/$SNAP_NAME" "$OUT_DIR/SHA256SUMS.txt"
