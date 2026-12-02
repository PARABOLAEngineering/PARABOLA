#!/usr/bin/env bash
# Builds PARABOLA's Windows targets from Linux with MSVC under Wine
# (https://github.com/mstorsjo/msvc-wine), so Windows-only breakage is caught
# without a Windows machine:
#   1. the Flutter Windows runner (all runner/*.cpp + the C++ client wrapper)
#      with the same flags as windows/CMakeLists.txt (/W4 /WX), linked
#      against flutter_windows.dll.lib;
#   2. the Rust CLI + core for x86_64-pc-windows-msvc.
#
# Env: MSVC_WINE_BIN   msvc-wine wrapper dir (default ~/dev/msvc-wine/msvc-tools/bin/x64)
#      FLUTTER_ROOT    Flutter SDK (default: from `flutter` on PATH); needs
#                      `flutter precache --windows` once.
# Usage: scripts/check_windows_build.sh [--runner-only|--rust-only]
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MSVC_WINE_BIN="${MSVC_WINE_BIN:-$HOME/dev/msvc-wine/msvc-tools/bin/x64}"
export PATH="$MSVC_WINE_BIN:$PATH"
OUT="$ROOT_DIR/target-win/runner"
MODE="${1:-all}"
# Short by default: deep target paths overflow MAX_PATH under Wine (LNK1104).
WIN_TARGET="${PARABOLA_WIN_TARGET_DIR:-$HOME/.cache/ptw}"

if [ "$MODE" != "--rust-only" ]; then
  if [ -z "${FLUTTER_ROOT:-}" ]; then
    FLUTTER_ROOT="$(dirname "$(dirname "$(readlink -f "$(command -v flutter)")")")"
  fi
  ENGINE="$FLUTTER_ROOT/bin/cache/artifacts/engine/windows-x64"
  if [ ! -f "$ENGINE/flutter_windows.dll.lib" ]; then
    # Some distro wrappers keep the real SDK elsewhere.
    ENGINE="$(dirname "$(find "$HOME/.cache" "$FLUTTER_ROOT" -path '*engine/windows-x64/flutter_windows.dll.lib' 2>/dev/null | head -1)")"
  fi
  [ -f "$ENGINE/flutter_windows.dll.lib" ] || {
    echo "Flutter Windows engine artifacts missing; run: flutter precache --windows" >&2
    exit 1
  }
  WIN="$ROOT_DIR/flutter_ui/windows"
  rm -rf "$OUT" && mkdir -p "$OUT"
  FLAGS=(/nologo /c /std:c++17 /O2 /MD /W4 /WX /wd4100 /EHsc /D_HAS_EXCEPTIONS=0
         /DNOMINMAX /DUNICODE /D_UNICODE "/I$ENGINE" "/I$ENGINE/cpp_client_wrapper/include"
         "/I$WIN" "/I$WIN/runner")
  echo "==> Windows runner (MSVC /W4 /WX)"
  for f in core_implementations standard_codec plugin_registrar flutter_engine flutter_view_controller; do
    cl "${FLAGS[@]}" /Tp "$ENGINE/cpp_client_wrapper/$f.cc" "/Fo$OUT/w_$f.obj" | grep -v -E "^\S+\.cc$" || true
  done
  for f in "$WIN"/runner/*.cpp "$WIN/flutter/generated_plugin_registrant.cc"; do
    cl "${FLAGS[@]}" /Tp "$f" "/Fo$OUT/$(basename "${f%.*}").obj" | grep -v -E "^\S+\.(cpp|cc)$" || true
  done
  rc /nologo "/I$WIN/runner" '/DFLUTTER_VERSION="0.0.0"' /fo "$OUT/Runner.res" "$WIN/runner/Runner.rc"
  link /nologo /SUBSYSTEM:WINDOWS "/OUT:$OUT/parabola.exe" "$OUT"/*.obj "$OUT/Runner.res" \
    "$ENGINE/flutter_windows.dll.lib" dwmapi.lib ole32.lib runtimeobject.lib shell32.lib \
    crypt32.lib advapi32.lib propsys.lib user32.lib gdi32.lib kernel32.lib
  [ -f "$OUT/parabola.exe" ] || { echo "runner link failed" >&2; exit 1; }
  echo "    ok: $OUT/parabola.exe"
fi

if [ "$MODE" != "--runner-only" ]; then
  echo "==> Rust CLI + core (x86_64-pc-windows-msvc)"
  rustup target list --installed | grep x86_64-pc-windows-msvc >/dev/null ||
    rustup target add x86_64-pc-windows-msvc
  CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER=link \
  CC_x86_64_pc_windows_msvc=cl CXX_x86_64_pc_windows_msvc=cl AR_x86_64_pc_windows_msvc=lib \
  CARGO_TARGET_DIR="$WIN_TARGET" \
    cargo build --release --target x86_64-pc-windows-msvc -p parabola_cli
  echo "    ok: $WIN_TARGET/x86_64-pc-windows-msvc/release/parabola.exe"
fi
