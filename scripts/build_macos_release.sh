#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "ERROR: Building macOS .app/.dmg requires macOS with Xcode installed." >&2
  exit 1
fi

MAKE_ZIP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --zip) MAKE_ZIP=1 ;;
    *) echo "Usage: $0 [--zip]" >&2; exit 1 ;;
  esac
  shift
done

ensure_cargo_on_path
ARCH="$(uname -m)"
if [ "$ARCH" = "arm64" ]; then RUST_TARGET="aarch64-apple-darwin"; else RUST_TARGET="x86_64-apple-darwin"; fi

cd "$ROOT_DIR"
ensure_rust_target "$RUST_TARGET"
echo "==> Building Rust core libparabola.dylib, CLI & apheliond for $RUST_TARGET..."
PARABOLA_REBUILD_LOCATION_SOA=1 cargo build --release --workspace --target "$RUST_TARGET"

DYLIB_SRC="$ROOT_DIR/target/$RUST_TARGET/release/libparabola.dylib"
CLI_SRC="$ROOT_DIR/target/$RUST_TARGET/release/parabola"
DAEMON_SRC="$ROOT_DIR/target/$RUST_TARGET/release/apheliond"
cd "$ROOT_DIR/flutter_ui"
flutter pub get
flutter build macos --release

EPHE_SRC="${PARABOLA_EPHE_BLOB:-$ROOT_DIR/core_rust_rewrite/LaminarOne/ephe/ephe_blob.bin}"
APP_BUNDLE="$ROOT_DIR/flutter_ui/build/macos/Build/Products/Release/PARABOLA.app"
if [ -d "$APP_BUNDLE" ]; then
  mkdir -p "$APP_BUNDLE/Contents/Frameworks" "$APP_BUNDLE/Contents/Resources"
  cp "$DYLIB_SRC" "$APP_BUNDLE/Contents/Frameworks/libparabola.dylib"
  strip -x "$APP_BUNDLE/Contents/Frameworks/libparabola.dylib" || true
  install_name_tool -id "@rpath/libparabola.dylib" "$APP_BUNDLE/Contents/Frameworks/libparabola.dylib" || true
  if [ -f "$EPHE_SRC" ]; then
    cp "$EPHE_SRC" "$APP_BUNDLE/Contents/Resources/ephe_blob.bin"
  fi
  echo "==> Built PARABOLA macOS bundle at $APP_BUNDLE"
fi

if [ "$MAKE_ZIP" -eq 1 ]; then
  if [ ! -d "$APP_BUNDLE" ]; then
    echo "ERROR: Missing built PARABOLA.app at $APP_BUNDLE" >&2
    exit 1
  fi
  mkdir -p "$ROOT_DIR/dist"
  STAGE_DIR="$(mktemp -d)"
  trap 'rm -rf "$STAGE_DIR"' EXIT
  ditto "$APP_BUNDLE" "$STAGE_DIR/PARABOLA.app"
  [ -f "$CLI_SRC" ] && cp "$CLI_SRC" "$STAGE_DIR/parabola-cli"
  [ -f "$DAEMON_SRC" ] && cp "$DAEMON_SRC" "$STAGE_DIR/apheliond"
  cp "$DYLIB_SRC" "$STAGE_DIR/libparabola.dylib"
  [ -f "$EPHE_SRC" ] && cp "$EPHE_SRC" "$STAGE_DIR/ephe_blob.bin"
  ZIP_OUT="$ROOT_DIR/dist/PARABOLA-macos-${ARCH}.zip"
  rm -f "$ZIP_OUT"
  (cd "$STAGE_DIR" && zip -qry --symlinks "$ZIP_OUT" .)
  echo "==> Packaged macOS release archive at $ZIP_OUT"
fi
