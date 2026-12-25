#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "ERROR: Building macOS .app/.dmg requires macOS with Xcode installed." >&2
  exit 1
fi

MAKE_ZIP=0
NOTARIZE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --zip) MAKE_ZIP=1 ;;
    --notarize) NOTARIZE=1 ;;
    *) echo "Usage: $0 [--zip] [--notarize]" >&2; exit 1 ;;
  esac
  shift
done

# Signing/notarization are opt-in and credential-driven; nothing here runs on
# an unsigned local build.
MACOS_SIGN_IDENTITY="${PARABOLA_MACOS_SIGN_IDENTITY:-}"
MACOS_TEAM_ID="${PARABOLA_APPLE_TEAM_ID:-}"
MACOS_APPLE_ID="${PARABOLA_APPLE_ID:-}"
MACOS_APP_PASSWORD="${PARABOLA_APPLE_APP_PASSWORD:-}"
MACOS_BUNDLE_ID="${PARABOLA_MACOS_BUNDLE_ID:-science.deptoftheunseen.parabola}"
MACOS_CERT_P12_BASE64="${PARABOLA_MACOS_CERT_P12_BASE64:-}"
MACOS_CERT_P12_PATH="${PARABOLA_MACOS_CERT_P12_PATH:-}"
MACOS_CERT_PASSWORD="${PARABOLA_MACOS_CERT_PASSWORD:-}"

SIGN_KEYCHAIN=""
SIGN_TMPDIR=""
cleanup_signing_keychain() {
  if [ -n "$SIGN_KEYCHAIN" ]; then
    if [ -n "${SIGN_OLD_KEYCHAINS_FILE:-}" ] && [ -f "$SIGN_OLD_KEYCHAINS_FILE" ]; then
      local -a old=()
      while IFS= read -r kc; do
        [ -n "$kc" ] && old+=("$kc")
      done < "$SIGN_OLD_KEYCHAINS_FILE"
      security list-keychains -d user -s "${old[@]}" >/dev/null 2>&1 || true
    fi
    security delete-keychain "$SIGN_KEYCHAIN" >/dev/null 2>&1 || true
    SIGN_KEYCHAIN=""
  fi
  if [ -n "$SIGN_TMPDIR" ]; then
    rm -rf "$SIGN_TMPDIR"
    SIGN_TMPDIR=""
  fi
  rm -f "${SIGN_OLD_KEYCHAINS_FILE:-}" >/dev/null 2>&1 || true
}

prepare_signing_keychain() {
  if [ -z "$MACOS_CERT_P12_BASE64" ] && [ -z "$MACOS_CERT_P12_PATH" ]; then
    return 0
  fi
  local cert_path="$MACOS_CERT_P12_PATH"
  if [ -n "$MACOS_CERT_P12_BASE64" ]; then
    SIGN_TMPDIR="$(mktemp -d)"
    cert_path="$SIGN_TMPDIR/developer_id.p12"
    printf '%s' "$MACOS_CERT_P12_BASE64" | base64 --decode > "$cert_path"
    if [ ! -s "$cert_path" ]; then
      echo "ERROR: PARABOLA_MACOS_CERT_P12_BASE64 did not decode to a non-empty .p12 file" >&2
      exit 1
    fi
  fi
  [ -f "$cert_path" ] || { echo "ERROR: macOS signing certificate not found: $cert_path" >&2; exit 1; }

  if [ -z "$SIGN_TMPDIR" ]; then
    SIGN_TMPDIR="$(mktemp -d)"
  fi
  SIGN_KEYCHAIN="$SIGN_TMPDIR/parabola-signing.keychain-db"
  local keychain_pass
  keychain_pass="$(openssl rand -hex 16)"
  SIGN_OLD_KEYCHAINS_FILE="$SIGN_TMPDIR/old-keychains.txt"
  security list-keychains -d user | sed 's/^[[:space:]]*"//;s/"$//' > "$SIGN_OLD_KEYCHAINS_FILE" || true
  security create-keychain -p "$keychain_pass" "$SIGN_KEYCHAIN"
  security set-keychain-settings -lut 21600 "$SIGN_KEYCHAIN"
  security unlock-keychain -p "$keychain_pass" "$SIGN_KEYCHAIN"
  security import "$cert_path" -P "$MACOS_CERT_PASSWORD" -A -t cert -f pkcs12 -k "$SIGN_KEYCHAIN"
  security set-key-partition-list -S apple-tool:,apple: -k "$keychain_pass" "$SIGN_KEYCHAIN" >/dev/null
  local -a existing=()
  while IFS= read -r kc; do
    [ -n "$kc" ] && existing+=("$kc")
  done < "$SIGN_OLD_KEYCHAINS_FILE"
  security list-keychains -d user -s "$SIGN_KEYCHAIN" "${existing[@]}"

  if [ -z "$MACOS_SIGN_IDENTITY" ]; then
    MACOS_SIGN_IDENTITY="$(security find-identity -v -p codesigning "$SIGN_KEYCHAIN" | sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p' | head -n 1)"
  fi
  if [ -z "$MACOS_SIGN_IDENTITY" ]; then
    echo "ERROR: imported macOS certificate but found no Developer ID Application identity" >&2
    security find-identity -v -p codesigning "$SIGN_KEYCHAIN" >&2 || true
    exit 1
  fi
  echo "==> Imported macOS signing certificate ($MACOS_SIGN_IDENTITY)"
}

trap cleanup_signing_keychain EXIT

ensure_cargo_on_path
ensure_flutter_on_path
ensure_full_xcode
# The Flutter app is universal, so the Rust core must be too: a host-only build shipped an
# arm64-only libparabola.dylib that Intel Macs (all pre-2020 hardware) cannot load.
RUST_TARGETS="${PARABOLA_MACOS_RUST_TARGETS:-aarch64-apple-darwin x86_64-apple-darwin}"

cd "$ROOT_DIR"
# Clean checkouts have no ephe_blob.bin (gitignored, ~124 MiB): verify a local
# pinned copy or download the published SHA-256-verified shards before the
# bundle is built and ephe_blob.bin is staged into PARABOLA.app.
echo "==> Ensuring the ephemeris blob (profile: ${PARABOLA_EPHE_PROFILE:-full})..."
"$ROOT_DIR/scripts/ensure_ephemeris_blob.sh" --profile "${PARABOLA_EPHE_PROFILE:-full}"
for RUST_TARGET in $RUST_TARGETS; do
  ensure_rust_target "$RUST_TARGET"
  echo "==> Building Rust core libparabola.dylib, CLI & apheliond for $RUST_TARGET..."
  PARABOLA_REBUILD_LOCATION_SOA=1 "$ROOT_DIR/scripts/rust_tool.sh" build --release --workspace --target "$RUST_TARGET"
done

UNIVERSAL_DIR="$ROOT_DIR/target/universal-apple-darwin/release"
mkdir -p "$UNIVERSAL_DIR"
for bin in libparabola.dylib parabola apheliond; do
  inputs=()
  for RUST_TARGET in $RUST_TARGETS; do inputs+=("$ROOT_DIR/target/$RUST_TARGET/release/$bin"); done
  lipo -create "${inputs[@]}" -output "$UNIVERSAL_DIR/$bin"
  echo "==> $bin: $(lipo -archs "$UNIVERSAL_DIR/$bin")"
done

DYLIB_SRC="$UNIVERSAL_DIR/libparabola.dylib"
CLI_SRC="$UNIVERSAL_DIR/parabola"
DAEMON_SRC="$UNIVERSAL_DIR/apheliond"
cd "$ROOT_DIR/flutter_ui"
# Store-edition defines (empty for the FOSS default).
EDITION_ARGS=()
while IFS= read -r _edition_arg; do
  [ -n "$_edition_arg" ] && EDITION_ARGS+=("$_edition_arg")
done < <(parabola_edition_flutter_args)

flutter pub get
flutter build macos --release ${EDITION_ARGS[@]+"${EDITION_ARGS[@]}"}

EPHE_SRC="${PARABOLA_EPHE_BLOB:-$ROOT_DIR/core/LaminarOne/ephe/ephe_blob.bin}"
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

sign_app_bundle() {
  [ -n "$MACOS_SIGN_IDENTITY" ] || return 0
  [ -d "$APP_BUNDLE" ] || return 0
  echo "==> Codesigning PARABOLA.app with hardened runtime ($MACOS_SIGN_IDENTITY)"
  local nested
  while IFS= read -r -d '' nested; do
    codesign --force --timestamp --options runtime --sign "$MACOS_SIGN_IDENTITY" "$nested"
  done < <(find "$APP_BUNDLE/Contents" \( -name "*.dylib" -o -name "*.framework" \) -print0)
  codesign --force --timestamp --options runtime \
    --entitlements "$ROOT_DIR/flutter_ui/macos/Runner/Release.entitlements" \
    --sign "$MACOS_SIGN_IDENTITY" "$APP_BUNDLE"
  codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
  # The archive also ships standalone CLI/daemon/dylib binaries; the notary
  # service rejects unsigned executable code, so sign them too.
  local extra
  for extra in "$CLI_SRC" "$DAEMON_SRC" "$DYLIB_SRC"; do
    [ -f "$extra" ] || continue
    codesign --force --timestamp --options runtime --sign "$MACOS_SIGN_IDENTITY" "$extra"
  done
}

notarize_zip() {
  local zip_path="$1"
  if [ "$NOTARIZE" -eq 0 ]; then return 0; fi
  if [ -z "$MACOS_APPLE_ID" ] || [ -z "$MACOS_TEAM_ID" ] || [ -z "$MACOS_APP_PASSWORD" ]; then
    echo "ERROR: --notarize needs PARABOLA_APPLE_ID, PARABOLA_APPLE_TEAM_ID and PARABOLA_APPLE_APP_PASSWORD" >&2
    exit 1
  fi
  echo "==> Submitting $(basename "$zip_path") to Apple notary service"
  xcrun notarytool submit "$zip_path" \
    --apple-id "$MACOS_APPLE_ID" \
    --team-id "$MACOS_TEAM_ID" \
    --password "$MACOS_APP_PASSWORD" \
    --wait
  xcrun stapler staple "$APP_BUNDLE"
  xcrun stapler validate "$APP_BUNDLE"
}

prepare_signing_keychain
sign_app_bundle
cleanup_signing_keychain

if [ "$MAKE_ZIP" -eq 1 ]; then
  if [ ! -d "$APP_BUNDLE" ]; then
    echo "ERROR: Missing built PARABOLA.app at $APP_BUNDLE" >&2
    exit 1
  fi
  mkdir -p "$ROOT_DIR/dist"
  STAGE_DIR="$(mktemp -d)"
  trap 'rm -rf "$STAGE_DIR"; cleanup_signing_keychain' EXIT
  ditto "$APP_BUNDLE" "$STAGE_DIR/PARABOLA.app"
  [ -f "$CLI_SRC" ] && cp "$CLI_SRC" "$STAGE_DIR/parabola-cli"
  [ -f "$DAEMON_SRC" ] && cp "$DAEMON_SRC" "$STAGE_DIR/apheliond"
  cp "$DYLIB_SRC" "$STAGE_DIR/libparabola.dylib"
  [ -f "$EPHE_SRC" ] && cp "$EPHE_SRC" "$STAGE_DIR/ephe_blob.bin"
  case "$RUST_TARGETS" in *" "*) ARCH=universal ;; *) ARCH="${RUST_TARGETS%%-*}" ;; esac
  ZIP_OUT="$ROOT_DIR/dist/PARABOLA-macos-${ARCH}.zip"
  rm -f "$ZIP_OUT"
  (cd "$STAGE_DIR" && zip -qry --symlinks "$ZIP_OUT" .)
  echo "==> Packaged macOS release archive at $ZIP_OUT"
  notarize_zip "$ZIP_OUT"
  if [ "$NOTARIZE" -eq 1 ]; then
    # Re-pack after stapling so the notarization ticket travels with the app.
    rm -rf "$STAGE_DIR/PARABOLA.app"
    ditto "$APP_BUNDLE" "$STAGE_DIR/PARABOLA.app"
    rm -f "$ZIP_OUT"
    (cd "$STAGE_DIR" && zip -qry --symlinks "$ZIP_OUT" .)
    echo "==> Re-packaged notarized archive at $ZIP_OUT"
  fi
fi
