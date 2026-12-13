#!/usr/bin/env bash
# Opens the real PARABOLA Xcode workspace (never create a new Xcode project).
#
#   scripts/open_xcode_project.sh          # iOS workspace (Runner.xcworkspace)
#   scripts/open_xcode_project.sh macos    # macOS workspace
#
# Uses the Xcode installed on the portable volume when the system-wide
# xcode-select still points at the Command Line Tools.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=lib/build_common.sh
source "$ROOT_DIR/scripts/lib/build_common.sh"
PLATFORM="${1:-ios}"

case "$PLATFORM" in
  ios|iphone|ipad)
    WORKSPACE="$ROOT_DIR/flutter_ui/ios/Runner.xcworkspace"
    ;;
  macos|mac)
    WORKSPACE="$ROOT_DIR/flutter_ui/macos/Runner.xcworkspace"
    ;;
  *)
    echo "Usage: $0 [ios|macos]" >&2
    exit 1
    ;;
esac

if [ ! -d "$WORKSPACE" ]; then
  echo "ERROR: Workspace not found at $WORKSPACE" >&2
  exit 1
fi

# Flutter's Swift Package Manager integration generates
# ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage during
# `flutter pub get` / the first build. Opening Xcode before that produces
# "Missing package product 'FlutterGeneratedPluginSwiftPackage'".
if [ "$PLATFORM" != "macos" ] && [ "$PLATFORM" != "mac" ]; then
  SPM_PKG="$ROOT_DIR/flutter_ui/ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage/Package.swift"
  if [ ! -f "$SPM_PKG" ]; then
    ensure_flutter_on_path
    if command -v flutter >/dev/null 2>&1; then
      echo "==> Generating Flutter iOS Swift package (first run)..."
      (cd "$ROOT_DIR/flutter_ui" && flutter pub get) || true
    fi
  fi
  if [ ! -f "$SPM_PKG" ]; then
    echo "WARNING: $SPM_PKG is missing." >&2
    echo "         Run 'cd flutter_ui && flutter build ios --simulator' once," >&2
    echo "         then reopen this workspace (do not create a new project)." >&2
  fi
fi

# Find a full Xcode.app (a CLT-only developer dir cannot open/build projects).
XCODE_APP="${PARABOLA_XCODE_APP:-}"
if [ -z "$XCODE_APP" ]; then
  for candidate in \
    "$ROOT_DIR/../Applications/Xcode.app" \
    "/Applications/Xcode.app" \
    "$HOME/Applications/Xcode.app"; do
    if [ -d "$candidate" ]; then
      XCODE_APP="$candidate"
      break
    fi
  done
fi

if [ -z "$XCODE_APP" ] || [ ! -d "$XCODE_APP" ]; then
  echo "ERROR: Could not find Xcode.app. Set PARABOLA_XCODE_APP=/path/to/Xcode.app." >&2
  exit 1
fi

# xcodebuild/Flutter use DEVELOPER_DIR; `open` needs the app bundle path.
export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"

echo "==> Opening $WORKSPACE"
echo "    Xcode: $XCODE_APP"
echo "    In Xcode: choose the 'Runner' scheme (do not create a new project)."
open -a "$XCODE_APP" "$WORKSPACE"
