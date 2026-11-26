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

if [ -n "${PARABOLA_RUST_PROFILE:-}" ]; then
  RUST_PROFILE="$PARABOLA_RUST_PROFILE"
elif [ "${PARABOLA_FAST_BUILD:-0}" = "1" ]; then
  RUST_PROFILE="fast-release"
else
  RUST_PROFILE="release"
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
[ "$PREV_PROFILE" != "$PARABOLA_EPHE_PROFILE" ] && FORCE_JNI_COPY="1"

cd "$ROOT_DIR"

build_abi() {
  local rust_target="$1" abi_dir="$2"
  local src_lib="$ROOT_DIR/target/$rust_target/$RUST_PROFILE/libparabola.so"
  local dst_lib="$JNILIBS_DIR/$abi_dir/libparabola.so"

  ensure_rust_target "$rust_target"
  echo "==> Building libparabola.so ($RUST_PROFILE) for $rust_target ($abi_dir)..."
  "$ROOT_DIR/scripts/rust_tool.sh" build "${CARGO_PROFILE_ARGS[@]}" ${CARGO_OFFLINE_ARGS[@]+"${CARGO_OFFLINE_ARGS[@]}"} -p parabola_cli --lib --target "$rust_target"

  mkdir -p "$JNILIBS_DIR/$abi_dir"
  if [ "$FORCE_JNI_COPY" = "1" ] || [ ! -f "$dst_lib" ] || [ "$src_lib" -nt "$dst_lib" ]; then
    cp "$src_lib" "$dst_lib"
    "$NDK_BIN/llvm-strip" --strip-unneeded "$dst_lib"
  else
    echo "==> Up to date: $dst_lib"
  fi
  ls -lh "$dst_lib"
}

IFS=',' read -r -a ABI_LIST <<< "$REQUESTED_ABIS"
for raw_abi in "${ABI_LIST[@]}"; do
  abi="${raw_abi//[[:space:]]/}"
  [ -n "$abi" ] || continue
  case "$abi" in
    armeabi-v7a) build_abi "armv7-linux-androideabi" "armeabi-v7a" ;;
    arm64-v8a)   build_abi "aarch64-linux-android" "arm64-v8a" ;;
    x86_64)      build_abi "x86_64-linux-android" "x86_64" ;;
    *) echo "ERROR: Unsupported Android ABI in PARABOLA_ANDROID_ABIS: '$abi'" >&2; exit 1 ;;
  esac
done

printf '%s\n' "$PARABOLA_EPHE_PROFILE" > "$PROFILE_MARKER"
echo "==> Android JNI libraries ready under $JNILIBS_DIR"
