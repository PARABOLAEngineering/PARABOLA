#!/usr/bin/env bash
# Invoked automatically by Xcode's "Build Rust Core" phase in Runner.xcodeproj.
set -euo pipefail

# Bundle the DE441 ephemeris as the app resource ParabolaPlatformPlugin mounts
# (Bundle.main "ephe_blob.bin"). Runs for every build, including archives.
EPHE_SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/core/LaminarOne/ephe/ephe_blob.bin"
if [ -n "${TARGET_BUILD_DIR:-}" ] && [ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]; then
  if [ -f "$EPHE_SRC" ]; then
    mkdir -p "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
    cp -f "$EPHE_SRC" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/ephe_blob.bin"
  elif [ "${CONFIGURATION:-}" = "Release" ]; then
    echo "error: ephemeris blob missing at $EPHE_SRC; run core/LaminarOne/pack_ephe.py --profile full" >&2
    exit 1
  fi
fi

if [ "${PARABOLA_SKIP_XCODE_RUST:-0}" = "1" ]; then
  echo "==> PARABOLA_SKIP_XCODE_RUST=1; using prebuilt libparabola.a"
  exit 0
fi

export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
export IPHONEOS_DEPLOYMENT_TARGET="${IPHONEOS_DEPLOYMENT_TARGET:-15.0}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
OUT_DIR="$ROOT_DIR/flutter_ui/ios/Frameworks"
mkdir -p "$OUT_DIR"

if ! command -v cargo >/dev/null 2>&1 && ! command -v blaze >/dev/null 2>&1; then
  echo "error: neither cargo nor blaze found on PATH ($PATH). Install Rust via https://rustup.rs" >&2
  exit 1
fi
if ! command -v rustup >/dev/null 2>&1; then
  echo "error: rustup not found on PATH ($PATH)." >&2
  exit 1
fi

PLATFORM="${PLATFORM_NAME:-iphoneos}"
REQUESTED_ARCHS="${ARCHS:-arm64}"

targets_for_build=()
if [ "$PLATFORM" = "iphonesimulator" ]; then
  for arch in $REQUESTED_ARCHS; do
    case "$arch" in
      arm64)  targets_for_build+=("aarch64-apple-ios-sim") ;;
      x86_64) targets_for_build+=("x86_64-apple-ios") ;;
      *)      echo "warning: unsupported iOS simulator arch '$arch', skipping" ;;
    esac
  done
else
  targets_for_build+=("aarch64-apple-ios")
fi

if [ "${#targets_for_build[@]}" -eq 0 ]; then
  targets_for_build=("aarch64-apple-ios")
fi

# Prevent inheriting Xcode's CC/AR/CFLAGS into the C/assembly build for wrong slice
unset CC CXX AR CFLAGS CXXFLAGS LDFLAGS || true

cd "$ROOT_DIR"

BUILT_LIBS=()
for rust_target in "${targets_for_build[@]}"; do
  if ! rustup target list --installed | grep -x "$rust_target" >/dev/null; then
    echo "==> Installing Rust target $rust_target..."
    rustup target add "$rust_target"
  fi
  echo "==> Building libparabola.a for $rust_target..."
  "$ROOT_DIR/scripts/rust_tool.sh" build --release -p parabola_cli --lib --target "$rust_target"
  BUILT_LIBS+=("$ROOT_DIR/target/$rust_target/release/libparabola.a")
done

DEST_LIB="$OUT_DIR/libparabola.a"
if [ "${#BUILT_LIBS[@]}" -eq 1 ]; then
  cp "${BUILT_LIBS[0]}" "$DEST_LIB"
else
  echo "==> Creating universal Simulator fat static library with lipo..."
  lipo -create "${BUILT_LIBS[@]}" -output "$DEST_LIB"
fi

echo "==> Staged iOS Rust static core at $DEST_LIB"
ls -lh "$DEST_LIB"
