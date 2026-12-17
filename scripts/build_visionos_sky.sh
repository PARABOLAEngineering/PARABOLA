#!/usr/bin/env bash
# Builds PARABOLA Sky, the native Apple Vision Pro companion, for the visionOS simulator with
# simbox on Linux, and checks its sky math against the Rust core.
#   scripts/build_visionos_sky.sh [simulator-name]   # also installs and opens it there
# shortcut: simulator only. A device build needs target aarch64-apple-visionos and Apple signing on a Mac.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT/visionos/ParabolaSky"
TARGET=aarch64-apple-visionos-sim
WORK="$(mktemp -d)"; trap 'rm -rf "$WORK"' EXIT

SDKROOT="${VISIONOS_SIM_SDK:-$HOME/.swiftpm/swift-sdks/darwin.artifactbundle/Developer/Platforms/XRSimulator.platform/Developer/SDKs/XRSimulator.sdk}"
[ -d "$SDKROOT" ] || { echo "ERROR: no visionOS simulator SDK at $SDKROOT (set VISIONOS_SIM_SDK)" >&2; exit 1; }
BLOB="$ROOT/core/LaminarOne/ephe/ephe_blob.bin"
[ -f "$BLOB" ] || { echo "ERROR: missing $BLOB" >&2; exit 1; }

cat > "$WORK/cc" <<EOF
#!/bin/sh
exec clang -target arm64-apple-xros2.0-simulator -isysroot "$SDKROOT" -fuse-ld=lld "\$@"
EOF
chmod +x "$WORK/cc"

# frame.json is a GetPlanetariumFrame reply from the core (Reykjavik, JD 2461390.4).
swiftc -o "$WORK/check" "$APP_DIR/Sources/ParabolaSky/SkyMath.swift" "$APP_DIR/Tests/SkyMathCheck/main.swift"
"$WORK/check" "$APP_DIR/Tests/SkyMathCheck/frame.json"

cd "$ROOT"
XROS_DEPLOYMENT_TARGET=2.0 SDKROOT="$SDKROOT" \
CARGO_TARGET_AARCH64_APPLE_VISIONOS_SIM_LINKER="$WORK/cc" CC_aarch64_apple_visionos_sim="$WORK/cc" \
  cargo rustc --profile fast-release -p parabola_cli --lib --no-default-features --target "$TARGET" \
  --crate-type cdylib -- -C link-arg=-Wl,-install_name,@rpath/libparabola.dylib
DYLIB="$ROOT/target/$TARGET/fast-release/libparabola.dylib"

PARABOLA_CORE_DYLIB="$DYLIB" simbox dev build --platform visionos "$APP_DIR"
APP="$APP_DIR/xtool/ParabolaSky.app"
mkdir -p "$APP/Frameworks"
cp "$DYLIB" "$APP/Frameworks/"
cp --reflink=auto "$BLOB" "$APP/"
echo "Built $APP"

if [ $# -gt 0 ]; then
  simbox native install "$1" "$APP"
  simbox native launch "$1" science.deptoftheunseen.parabola.sky
fi
