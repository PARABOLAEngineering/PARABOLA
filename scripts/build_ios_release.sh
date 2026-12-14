#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"
IOS_FRAMEWORKS="$ROOT_DIR/flutter_ui/ios/Frameworks"
mkdir -p "$IOS_FRAMEWORKS"

if [ "$(uname -s)" != "Darwin" ]; then
  echo "ERROR: Building iOS/IPA requires macOS with Xcode installed." >&2
  echo "See $ROOT_DIR/IOS_RELEASE.md for macOS setup & archive instructions." >&2
  exit 1
fi

MODE="ipa"
NO_CODESIGN=0
UNSIGNED_IPA=0
MAKE_XCFRAMEWORK=0
EXPORT_OPTIONS_PLIST=""

while [ $# -gt 0 ]; do
  case "$1" in
    --ipa)          MODE="ipa" ;;
    --unsigned-ipa) MODE="ipa"; NO_CODESIGN=1; UNSIGNED_IPA=1 ;;
    --simulator)    MODE="simulator" ;;
    --xcframework)  MAKE_XCFRAMEWORK=1 ;;
    --no-codesign)  NO_CODESIGN=1 ;;
    --export-options)
      shift
      [ $# -gt 0 ] || { echo "ERROR: --export-options requires a plist path" >&2; exit 1; }
      EXPORT_OPTIONS_PLIST="$1"
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--ipa | --unsigned-ipa | --simulator] [--xcframework] [--no-codesign] [--export-options <plist>]" >&2
      exit 1
      ;;
  esac
  shift
done

export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-15.0}"
ensure_cargo_on_path
ensure_flutter_on_path
ensure_full_xcode
EPHE_PROFILE="${PARABOLA_EPHE_PROFILE:-full}"

# Clear host compiler env variables so Rust/cc-rs targets the iOS SDK cleanly.
unset CC CXX AR CFLAGS CXXFLAGS LDFLAGS || true

_CLEANUP_DIRS=()
cleanup() {
  local d
  for d in ${_CLEANUP_DIRS[@]+"${_CLEANUP_DIRS[@]}"}; do
    rm -rf "$d"
  done
}
trap cleanup EXIT

prep_fdroid_ios_flavor() {
  clean_ios_flutter_plugin_state "$ROOT_DIR/flutter_ui"
}

cd "$ROOT_DIR"

# Guarantee the packed DE441 ephemeris blob exists before compiling LaminarOne.
# A clean checkout has no ephe_blob.bin, so provision it from the published
# verified shards (or reuse/verify a local pinned copy) instead of trying to
# repack from multi-GB NASA/JPL sources.
echo "==> Ensuring the ephemeris blob (profile: $EPHE_PROFILE)..."
"$ROOT_DIR/scripts/ensure_ephemeris_blob.sh" --profile "$EPHE_PROFILE"

echo "==> Validating iOS Info.plist..."
plutil -lint "$ROOT_DIR/flutter_ui/ios/Runner/Info.plist"

if [ "$MAKE_XCFRAMEWORK" -eq 1 ]; then
  echo "==> Building multi-slice ParabolaCore.xcframework (iOS + Simulator)..."
  for t in aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios; do
    ensure_rust_target "$t"
    PARABOLA_REBUILD_LOCATION_SOA=1 "$ROOT_DIR/scripts/rust_tool.sh" build --release -p parabola_cli --lib --no-default-features --target "$t"
  done

  SIM_FAT="$IOS_FRAMEWORKS/libparabola_sim_universal.a"
  lipo -create \
    "$ROOT_DIR/target/aarch64-apple-ios-sim/release/libparabola.a" \
    "$ROOT_DIR/target/x86_64-apple-ios/release/libparabola.a" \
    -output "$SIM_FAT"

  rm -rf "$IOS_FRAMEWORKS/ParabolaCore.xcframework"
  HDR_DIR="$(mktemp -d)"
  _CLEANUP_DIRS+=("$HDR_DIR")
  cp "$ROOT_DIR/flutter_ui/ios/Runner/parabola_ffi.h" "$HDR_DIR/parabola_ffi.h"
  xcodebuild -create-xcframework \
    -library "$ROOT_DIR/target/aarch64-apple-ios/release/libparabola.a" -headers "$HDR_DIR" \
    -library "$SIM_FAT" -headers "$HDR_DIR" \
    -output "$IOS_FRAMEWORKS/ParabolaCore.xcframework"
  rm -rf "$SIM_FAT"
  echo "==> Created $IOS_FRAMEWORKS/ParabolaCore.xcframework"
fi

if [ "$MODE" = "simulator" ]; then
  if [ "$(uname -m)" = "arm64" ]; then
    SIM_TARGET="aarch64-apple-ios-sim"; EXPECTED_SIM_ARCH="arm64"
  else
    SIM_TARGET="x86_64-apple-ios"; EXPECTED_SIM_ARCH="x86_64"
  fi
  echo "==> Building Rust core for iOS Simulator ($SIM_TARGET)..."
  ensure_rust_target "$SIM_TARGET"
  PARABOLA_REBUILD_LOCATION_SOA=1 "$ROOT_DIR/scripts/rust_tool.sh" build --release -p parabola_cli --lib --no-default-features --target "$SIM_TARGET"
  cp "$ROOT_DIR/target/$SIM_TARGET/release/libparabola.a" "$IOS_FRAMEWORKS/libparabola.a"
  check_macho_ffi_symbols "$IOS_FRAMEWORKS/libparabola.a" "$EXPECTED_SIM_ARCH"

  prep_fdroid_ios_flavor
  cd "$ROOT_DIR/flutter_ui"
  EDITION_ARGS=()
  while IFS= read -r _edition_arg; do
    [ -n "$_edition_arg" ] && EDITION_ARGS+=("$_edition_arg")
  done < <(parabola_edition_flutter_args)

  flutter pub get
  PARABOLA_SKIP_XCODE_RUST=1 flutter build ios --simulator --no-codesign ${EDITION_ARGS[@]+"${EDITION_ARGS[@]}"}
  SIM_APP="$ROOT_DIR/flutter_ui/build/ios/iphonesimulator/Runner.app"
  [ -f "$SIM_APP/Runner" ] || { echo "ERROR: Expected iOS Simulator executable missing at $SIM_APP/Runner" >&2; exit 1; }
  echo "==> Verified iOS Simulator app at $SIM_APP"
  exit 0
fi

echo "==> Building Rust core for iOS device (aarch64-apple-ios)..."
ensure_rust_target "aarch64-apple-ios"
PARABOLA_REBUILD_LOCATION_SOA=1 "$ROOT_DIR/scripts/rust_tool.sh" build --release -p parabola_cli --lib --no-default-features --target aarch64-apple-ios
cp "$ROOT_DIR/target/aarch64-apple-ios/release/libparabola.a" "$IOS_FRAMEWORKS/libparabola.a"
check_macho_ffi_symbols "$IOS_FRAMEWORKS/libparabola.a" "arm64"

[ "$UNSIGNED_IPA" -eq 1 ] && prep_fdroid_ios_flavor

cd "$ROOT_DIR/flutter_ui"
EDITION_ARGS=()
while IFS= read -r _edition_arg; do
  [ -n "$_edition_arg" ] && EDITION_ARGS+=("$_edition_arg")
done < <(parabola_edition_flutter_args)

flutter pub get
[ "$UNSIGNED_IPA" -eq 1 ] && assert_fdroid_clean_plugins "$ROOT_DIR/flutter_ui"

if [ "$NO_CODESIGN" -eq 1 ]; then
  PARABOLA_SKIP_XCODE_RUST=1 flutter build ios --release --no-codesign ${EDITION_ARGS[@]+"${EDITION_ARGS[@]}"}
  APP_PATH="$ROOT_DIR/flutter_ui/build/ios/iphoneos/Runner.app"
  echo "==> Auditing built Runner.app binary, frameworks & FFI exports..."
  check_macho_ffi_symbols "$APP_PATH/Runner" "arm64"
  plutil -lint "$APP_PATH/Info.plist"
  if [ ! -d "$APP_PATH/Frameworks/App.framework" ] || [ ! -d "$APP_PATH/Frameworks/Flutter.framework" ]; then
    echo "ERROR: Runner.app missing Flutter.framework or App.framework" >&2
    exit 1
  fi
  if [ ! -f "$APP_PATH/ephe_blob.bin" ]; then
    echo "ERROR: Runner.app is missing ephe_blob.bin (DE441 ephemeris)" >&2
    exit 1
  fi
  if find "$APP_PATH" -iname '*PARABOLA_VAULT*' | grep . >/dev/null; then
    echo "ERROR: Personal PARABOLA_VAULT leaked into Runner.app!" >&2
    exit 1
  fi
  echo "==> Built & audited unsigned Release Runner.app under flutter_ui/build/ios/iphoneos/"

  if [ "$UNSIGNED_IPA" -eq 1 ]; then
    mkdir -p "$ROOT_DIR/dist"
    STAGE_DIR="$(mktemp -d)"
    _CLEANUP_DIRS+=("$STAGE_DIR")
    mkdir -p "$STAGE_DIR/Payload"
    ditto "$APP_PATH" "$STAGE_DIR/Payload/Runner.app"
    IPA_NAME="PARABOLA-ios-arm64-unsigned.ipa"
    IPA_OUT="$ROOT_DIR/dist/$IPA_NAME"
    rm -f "$IPA_OUT"
    (cd "$STAGE_DIR" && zip -qry --symlinks "$IPA_OUT" Payload)
    if unzip -Z1 "$IPA_OUT" | grep -i 'PARABOLA_VAULT' >/dev/null; then
      echo "ERROR: PARABOLA_VAULT leaked into $IPA_OUT" >&2
      exit 1
    fi
    write_sha256_file "$ROOT_DIR/dist" "${IPA_NAME}.sha256" "$IPA_NAME"
    echo "==> Packaged unsigned iOS IPA (AltStore/SideStore/TrollStore) at $IPA_OUT"
  fi
else
  IPA_ARGS=(build ipa --release)
  [ -n "$EXPORT_OPTIONS_PLIST" ] && IPA_ARGS+=(--export-options-plist="$EXPORT_OPTIONS_PLIST")
  PARABOLA_SKIP_XCODE_RUST=1 flutter "${IPA_ARGS[@]}"
  mkdir -p "$ROOT_DIR/dist"
  SIGNED_IPA="$(find "$ROOT_DIR/flutter_ui/build/ios/ipa" -maxdepth 1 -name '*.ipa' | head -n 1 || true)"
  if [ -n "$SIGNED_IPA" ] && [ -f "$SIGNED_IPA" ]; then
    cp "$SIGNED_IPA" "$ROOT_DIR/dist/PARABOLA-ios-arm64-signed.ipa"
    write_sha256_file "$ROOT_DIR/dist" "PARABOLA-ios-arm64-signed.ipa.sha256" "PARABOLA-ios-arm64-signed.ipa"
    echo "==> Built signed IPA at $ROOT_DIR/dist/PARABOLA-ios-arm64-signed.ipa"
  else
    echo "==> Built signed IPA under flutter_ui/build/ios/ipa/"
  fi
fi
