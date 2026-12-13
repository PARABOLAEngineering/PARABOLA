#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"
ensure_cargo_on_path

NDK_HOME="$(resolve_android_ndk_home)"
NDK_BIN="$(resolve_android_ndk_bin "$NDK_HOME")"
API_LEVEL="${ANDROID_API_LEVEL:-24}"
JNILIBS_DIR="$ROOT_DIR/flutter_ui/android/app/src/main/jniLibs"
REQUESTED_ABIS="${PARABOLA_ANDROID_ABIS:-armeabi-v7a,arm64-v8a,x86_64}"
CARGO_OFFLINE_ARGS=()
[ "${PARABOLA_OFFLINE:-0}" = "1" ] && CARGO_OFFLINE_ARGS+=(--offline)

# Store builds get the fully optimised `release` profile (1 codegen unit, LTO).
# Everything else (flutter run, debug/profile APKs) gets `fast-release`, about
# 3x faster to compile. Gradle sets PARABOLA_BUILD_MODE from the task it runs.
if [ -n "${PARABOLA_RUST_PROFILE:-}" ]; then
  RUST_PROFILE="$PARABOLA_RUST_PROFILE"
elif [ "${PARABOLA_FAST_BUILD:-0}" = "1" ]; then
  RUST_PROFILE="fast-release"
elif [ "${PARABOLA_BUILD_MODE:-release}" = "release" ]; then
  RUST_PROFILE="release"
else
  RUST_PROFILE="fast-release"
fi
if [ "$RUST_PROFILE" = "release" ]; then
  CARGO_PROFILE_ARGS=(--release)
else
  CARGO_PROFILE_ARGS=(--profile "$RUST_PROFILE")
fi

export PATH="$NDK_BIN:$PATH"
export PARABOLA_EPHE_PROFILE="${PARABOLA_EPHE_PROFILE:-full}"

export CC_armv7_linux_androideabi="$NDK_BIN/armv7a-linux-androideabi${API_LEVEL}-clang"
export AR_armv7_linux_androideabi="$NDK_BIN/llvm-ar"
export CARGO_TARGET_ARMV7_LINUX_ANDROIDEABI_LINKER="$CC_armv7_linux_androideabi"

export CC_aarch64_linux_android="$NDK_BIN/aarch64-linux-android${API_LEVEL}-clang"
export AR_aarch64_linux_android="$NDK_BIN/llvm-ar"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$CC_aarch64_linux_android"
export CARGO_TARGET_AARCH64_LINUX_ANDROID_RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"

export CC_x86_64_linux_android="$NDK_BIN/x86_64-linux-android${API_LEVEL}-clang"
export AR_x86_64_linux_android="$NDK_BIN/llvm-ar"
export CARGO_TARGET_X86_64_LINUX_ANDROID_LINKER="$CC_x86_64_linux_android"
export CARGO_TARGET_X86_64_LINUX_ANDROID_RUSTFLAGS="-C link-arg=-Wl,-z,max-page-size=16384"

mkdir -p "$JNILIBS_DIR"
PROFILE_MARKER="$JNILIBS_DIR/.ephe_profile"
FORCE_JNI_COPY="${PARABOLA_FORCE_JNI_COPY:-0}"
PREV_PROFILE="$(cat "$PROFILE_MARKER" 2>/dev/null || true)"
# The marker records the Rust profile too, so a store build never keeps a
# fast-release library that happens to be newer on disk.
PROFILE_STAMP="$PARABOLA_EPHE_PROFILE $RUST_PROFILE"
[ "$PREV_PROFILE" != "$PROFILE_STAMP" ] && FORCE_JNI_COPY="1"

cd "$ROOT_DIR"

rust_target_for() {
  case "$1" in
    armeabi-v7a) echo "armv7-linux-androideabi" ;;
    arm64-v8a)   echo "aarch64-linux-android" ;;
    x86_64)      echo "x86_64-linux-android" ;;
    *) echo "ERROR: Unsupported Android ABI in PARABOLA_ANDROID_ABIS: '$1'" >&2; return 1 ;;
  esac
}

ABIS=()
TARGET_ARGS=()
IFS=',' read -r -a ABI_LIST <<< "$REQUESTED_ABIS"
for raw_abi in "${ABI_LIST[@]}"; do
  abi="${raw_abi//[[:space:]]/}"
  [ -n "$abi" ] || continue
  rust_target="$(rust_target_for "$abi")"
  ensure_rust_target "$rust_target"
  ABIS+=("$abi")
  TARGET_ARGS+=(--target "$rust_target")
done

# One cargo run for every ABI: they compile side by side and share the job
# limit in .cargo/config.toml, instead of one after another. The command-line
# program is left out (--no-default-features drops the `cli` feature).
echo "==> Building libparabola.so ($RUST_PROFILE) for ${ABIS[*]}..."
"$ROOT_DIR/scripts/rust_tool.sh" build "${CARGO_PROFILE_ARGS[@]}" ${CARGO_OFFLINE_ARGS[@]+"${CARGO_OFFLINE_ARGS[@]}"} \
  -p parabola_cli --lib --no-default-features "${TARGET_ARGS[@]}"

for abi in "${ABIS[@]}"; do
  src_lib="$ROOT_DIR/target/$(rust_target_for "$abi")/$RUST_PROFILE/libparabola.so"
  dst_lib="$JNILIBS_DIR/$abi/libparabola.so"
  mkdir -p "$JNILIBS_DIR/$abi"
  if [ "$FORCE_JNI_COPY" = "1" ] || [ ! -f "$dst_lib" ] || [ "$src_lib" -nt "$dst_lib" ]; then
    cp "$src_lib" "$dst_lib"
    "$NDK_BIN/llvm-strip" --strip-unneeded "$dst_lib"
  else
    echo "==> Up to date: $dst_lib"
  fi
  ls -lh "$dst_lib"
done

printf '%s\n' "$PROFILE_STAMP" > "$PROFILE_MARKER"
echo "==> Android JNI libraries ready under $JNILIBS_DIR"
