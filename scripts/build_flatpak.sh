#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"

REUSE_BUNDLE=0
USE_BUILDER=0
APP_ID="science.deptoftheunseen.parabola"
VERSION="${PARABOLA_VERSION:-$(parabola_version_name)}"
[ -n "$VERSION" ] || VERSION="1.0.0"
FLATPAK_ARCH="$(uname -m)"  # x86_64 or aarch64: the bundle is built natively

while [ $# -gt 0 ]; do
  case "$1" in
    --reuse-bundle)        REUSE_BUNDLE=1 ;;
    --use-flatpak-builder) USE_BUILDER=1 ;;
    *) echo "Usage: $0 [--reuse-bundle] [--use-flatpak-builder]" >&2; exit 1 ;;
  esac
  shift
done

command -v desktop-file-validate >/dev/null 2>&1 && desktop-file-validate "$ROOT_DIR/packaging/linux/${APP_ID}.desktop"
command -v appstreamcli >/dev/null 2>&1 && appstreamcli validate --no-net "$ROOT_DIR/packaging/linux/${APP_ID}.metainfo.xml"

BUNDLE_ARGS=()
[ "$REUSE_BUNDLE" -eq 1 ] && BUNDLE_ARGS+=(--reuse)
"$ROOT_DIR/scripts/build_linux_bundle.sh" ${BUNDLE_ARGS[@]+"${BUNDLE_ARGS[@]}"}

BUNDLE="$ROOT_DIR/dist/linux-bundle"
if [ ! -x "$BUNDLE/flutter_ui" ] || [ ! -f "$BUNDLE/lib/libparabola.so" ] || [ ! -f "$BUNDLE/data/ephe_blob.bin" ]; then
  echo "ERROR: $BUNDLE is incomplete (need flutter_ui, lib/libparabola.so, data/ephe_blob.bin)." >&2
  echo "       Run scripts/ensure_ephemeris_blob.sh and scripts/build_linux_bundle.sh first." >&2
  exit 1
fi

OUT_DIR="$ROOT_DIR/dist/flatpak"
OUT_BUNDLE="PARABOLA-${VERSION}-${FLATPAK_ARCH}.flatpak"
mkdir -p "$OUT_DIR"

if [ "$USE_BUILDER" -eq 1 ] && command -v flatpak-builder >/dev/null 2>&1; then
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT
  flatpak-builder --force-clean --repo="$TMP_DIR/repo" "$TMP_DIR/build" \
    "$ROOT_DIR/packaging/flatpak/${APP_ID}.yml"
  flatpak build-bundle "$TMP_DIR/repo" "$OUT_DIR/$OUT_BUNDLE" "$APP_ID" stable \
    --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo
else
  for tool in flatpak ostree; do
    command -v "$tool" >/dev/null 2>&1 || { echo "ERROR: Missing required Flatpak tool '$tool'" >&2; exit 1; }
  done
  TMP_DIR="$(mktemp -d)"
  trap 'rm -rf "$TMP_DIR"' EXIT

  APP_STAGE="$TMP_DIR/app"
  REPO_DIR="$TMP_DIR/repo"
  install -d "$APP_STAGE/files/lib/parabola" "$APP_STAGE/files/bin" \
    "$APP_STAGE/files/share/applications" "$APP_STAGE/files/share/metainfo" \
    "$APP_STAGE/files/share/icons/hicolor/512x512/apps"

  cp -R "$ROOT_DIR/dist/linux-bundle/." "$APP_STAGE/files/lib/parabola/"
  install_file 0755 "$ROOT_DIR/packaging/linux/parabola-launcher.sh" "$APP_STAGE/files/bin/parabola"
  if [ -f "$APP_STAGE/files/lib/parabola/parabola-cli" ]; then
    ln -sf ../lib/parabola/parabola-cli "$APP_STAGE/files/bin/parabola-cli"
  fi
  if [ -f "$APP_STAGE/files/lib/parabola/apheliond" ]; then
    ln -sf ../lib/parabola/apheliond "$APP_STAGE/files/bin/apheliond"
  fi
  install_file 0644 "$ROOT_DIR/packaging/linux/${APP_ID}.desktop" "$APP_STAGE/files/share/applications/${APP_ID}.desktop"
  install_file 0644 "$ROOT_DIR/packaging/linux/${APP_ID}.metainfo.xml" "$APP_STAGE/files/share/metainfo/${APP_ID}.metainfo.xml"
  install_file 0644 "$ROOT_DIR/packaging/linux/${APP_ID}.png" "$APP_STAGE/files/share/icons/hicolor/512x512/apps/${APP_ID}.png"

  cat > "$APP_STAGE/metadata" <<EOF
[Application]
name=${APP_ID}
runtime=org.gnome.Platform/${FLATPAK_ARCH}/51
sdk=org.gnome.Sdk/${FLATPAK_ARCH}/51
EOF

  # Game controllers need --device=input, which Flatpak knows only from 1.15.6; older builders (Ubuntu 24.04 CI) reject it.
  INPUT_DEVICE=input
  if [ "$(printf '%s\n' "$(flatpak --version | awk '{print $2}')" 1.15.6 | sort -V | head -1)" != 1.15.6 ]; then INPUT_DEVICE=all; fi

  flatpak build-finish \
    --command=parabola \
    --share=ipc \
    --socket=wayland \
    --socket=fallback-x11 \
    --socket=pulseaudio \
    --device=dri \
    --device="$INPUT_DEVICE" \
    --share=network \
    --talk-name=org.freedesktop.Notifications \
    --filesystem=xdg-documents:create \
    "$APP_STAGE"

  flatpak build-export "$REPO_DIR" "$APP_STAGE" stable
  if ostree --repo="$REPO_DIR" ls -R "app/${APP_ID}/${FLATPAK_ARCH}/stable" | grep -i 'PARABOLA_VAULT' >/dev/null; then
    echo "ERROR: Personal PARABOLA_VAULT leaked into Flatpak OSTree export!" >&2
    exit 1
  fi
  if ! ostree --repo="$REPO_DIR" ls -R "app/${APP_ID}/${FLATPAK_ARCH}/stable" | grep -F 'files/lib/parabola/data/ephe_blob.bin' >/dev/null; then
    echo "ERROR: Missing shared files/lib/parabola/data/ephe_blob.bin inside Flatpak OSTree export!" >&2
    exit 1
  fi
  rm -f "$OUT_DIR/$OUT_BUNDLE"
  flatpak build-bundle "$REPO_DIR" "$OUT_DIR/$OUT_BUNDLE" "$APP_ID" stable \
    --runtime-repo=https://flathub.org/repo/flathub.flatpakrepo
fi

(cd "$OUT_DIR" && write_sha256_file . "SHA256SUMS.txt" "$OUT_BUNDLE")
echo "==> Built Flatpak bundle in $OUT_DIR:"
ls -lh "$OUT_DIR/$OUT_BUNDLE" "$OUT_DIR/SHA256SUMS.txt"
