#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -d "${HOME:-}/.cargo/bin" ]; then
  export PATH="$HOME/.cargo/bin:$PATH"
fi

if ! command -v zig >/dev/null 2>&1; then
  echo "ERROR: 'zig' is required to cross-compile Windows x64 binaries from Linux." >&2
  exit 1
fi

RUST_TARGET="${PARABOLA_WINDOWS_RUST_TARGET:-x86_64-pc-windows-gnullvm}"
EPHE_PROFILE="${PARABOLA_EPHE_PROFILE:-full}"
export PARABOLA_EPHE_PROFILE="$EPHE_PROFILE"

INSTALLED_TARGETS="$(rustup target list --installed)"
if ! printf '%s\n' "$INSTALLED_TARGETS" | grep -x "$RUST_TARGET" >/dev/null; then
  echo "==> Installing Rust target $RUST_TARGET..."
  rustup target add "$RUST_TARGET"
fi

WRAPPER_DIR="$ROOT_DIR/target/.zig-win-wrappers"
ZIG_GLOBAL="$ROOT_DIR/target/.zig-cache/global"
ZIG_LOCAL="$ROOT_DIR/target/.zig-cache/local"
mkdir -p "$WRAPPER_DIR" "$ZIG_GLOBAL" "$ZIG_LOCAL"

ZIG_BIN="$(command -v zig)"

write_zig_wrapper() {
  local wrapper_path="$1"
  local zig_mode="$2"
  cat > "$wrapper_path" <<EOF
#!/usr/bin/env bash
export ZIG_GLOBAL_CACHE_DIR="$ZIG_GLOBAL"
export ZIG_LOCAL_CACHE_DIR="$ZIG_LOCAL"
args=()
skip=0
for arg in "\$@"; do
  if [ "\$skip" = "1" ]; then
    skip=0
    continue
  fi
  case "\$arg" in
    --target=*) ;;
    --target|-target) skip=1 ;;
    -nolibc|-nostdlib|--unwindlib=*|-static-libgcc) ;;
    -Wl,-Bdynamic|-Wl,-Bstatic) ;;
    -Wl,--nxcompat|-Wl,--dynamicbase|-Wl,--high-entropy-va|-Wl,--large-address-aware|-Wl,-O1) ;;
    -lsynchronization) args+=("-lapi-ms-win-core-synch-l1-2-0") ;;
    -lmsvcrt|-lmingw32|-lmingwex) ;;
    */self-contained/*crt*.o) ;;
    -Wl,*.def) args+=("\${arg#-Wl,}") ;;
    *) args+=("\$arg") ;;
  esac
done
exec "$ZIG_BIN" $zig_mode -target x86_64-windows-gnu "\${args[@]}"
EOF
  chmod +x "$wrapper_path"
}

write_zig_wrapper "$WRAPPER_DIR/zig-cc-win64" "cc"
write_zig_wrapper "$WRAPPER_DIR/zig-ld-win64" "c++"

cat > "$WRAPPER_DIR/zig-ar-win64" <<EOF
#!/usr/bin/env bash
export ZIG_GLOBAL_CACHE_DIR="$ZIG_GLOBAL"
export ZIG_LOCAL_CACHE_DIR="$ZIG_LOCAL"
exec "$ZIG_BIN" ar "\$@"
EOF

chmod +x "$WRAPPER_DIR/zig-ar-win64"

TARGET_UPPER="$(printf '%s' "$RUST_TARGET" | tr '[:lower:]-' '[:upper:]_')"
TARGET_UNDER="$(printf '%s' "$RUST_TARGET" | tr '-' '_')"

export "CC_${TARGET_UNDER}=$WRAPPER_DIR/zig-cc-win64"
export "AR_${TARGET_UNDER}=$WRAPPER_DIR/zig-ar-win64"
export "CARGO_TARGET_${TARGET_UPPER}_LINKER=$WRAPPER_DIR/zig-ld-win64"
export "CARGO_TARGET_${TARGET_UPPER}_RUSTFLAGS=-C link-self-contained=no"

echo "==> Cross-compiling Windows x64 core ($RUST_TARGET) with ephemeris profile: $PARABOLA_EPHE_PROFILE..."
cd "$ROOT_DIR"
"$ROOT_DIR/scripts/rust_tool.sh" build --release -p parabola_cli --lib --target "$RUST_TARGET"
"$ROOT_DIR/scripts/rust_tool.sh" build --release -p parabola_cli --bin parabola --target "$RUST_TARGET"

TARGET_RELEASE_DIR="$ROOT_DIR/target/$RUST_TARGET/release"
DLL_SRC="$TARGET_RELEASE_DIR/parabola.dll"
EXE_SRC="$TARGET_RELEASE_DIR/parabola.exe"

[ -f "$DLL_SRC" ] || { echo "ERROR: Expected $DLL_SRC not found" >&2; exit 1; }
[ -f "$EXE_SRC" ] || { echo "ERROR: Expected $EXE_SRC not found" >&2; exit 1; }

PREBUILT_DIR="$ROOT_DIR/flutter_ui/windows/prebuilt/x64"
DIST_DIR="$ROOT_DIR/dist/windows-x64-core"
mkdir -p "$PREBUILT_DIR" "$DIST_DIR"

cp -f "$DLL_SRC" "$PREBUILT_DIR/parabola.dll"
cp -f "$DLL_SRC" "$DIST_DIR/parabola.dll"
cp -f "$EXE_SRC" "$DIST_DIR/parabola-cli.exe"

STRIP_BIN=""
if command -v llvm-strip >/dev/null 2>&1; then
  STRIP_BIN="$(command -v llvm-strip)"
elif [ -x "/opt/android-ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip" ]; then
  STRIP_BIN="/opt/android-ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"
fi

if [ -n "$STRIP_BIN" ]; then
  "$STRIP_BIN" --strip-unneeded "$PREBUILT_DIR/parabola.dll" "$DIST_DIR/parabola.dll" "$DIST_DIR/parabola-cli.exe" 2>/dev/null || true
fi

cat > "$DIST_DIR/README.txt" <<'EOF'
PARABOLA Windows x64 Native Core (Cross-Compiled via Rust + zig)
================================================================

Contents:
  - parabola.dll     Laminar One legacy ephemeris + Aphelion Intent Bus + Case Vault FFI library
  - parabola-cli.exe Standalone Windows CLI (with embedded DE441 ephemeris blob)

Next Steps for Full Windows GUI (.exe / Portable .zip / Microsoft Store .msix):
  See ../../WINDOWS_RELEASE.md or run on Windows 10/11:
    .\scripts\build_windows_release.ps1         (Portable pure-FOSS ZIP + executable)
    .\scripts\build_windows_release.ps1 -Msix   (Signed .msix bundle)
EOF

echo "==> Staged Windows x64 core artifacts:"
ls -lh "$PREBUILT_DIR/parabola.dll" "$DIST_DIR/parabola.dll" "$DIST_DIR/parabola-cli.exe"
