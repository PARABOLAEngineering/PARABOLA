#!/usr/bin/env bash
# Shared, bash-3.2-compatible helpers for PARABOLA release & build scripts.

ensure_cargo_on_path() {
  [ -d "${HOME:-}/.cargo/bin" ] && PATH="$HOME/.cargo/bin:$PATH"
  if [ "$(uname -s)" = "Darwin" ]; then
    [ -d /opt/homebrew/bin ] && PATH="/opt/homebrew/bin:$PATH"
    [ -d /usr/local/bin ] && PATH="/usr/local/bin:$PATH"
  fi
  export PATH
}

# Puts a real Flutter SDK on PATH. Release scripts call `flutter` directly, and
# on a self-contained portable volume the SDK lives next to the checkout.
ensure_flutter_on_path() {
  command -v flutter >/dev/null 2>&1 && return 0
  local c
  for c in "${PARABOLA_FLUTTER_ROOT:-}" "${ROOT_DIR:-}/../flutter" "${HOME:-}/flutter" "/opt/flutter"; do
    if [ -n "$c" ] && [ -x "$c/bin/flutter" ]; then
      PATH="$c/bin:$PATH"
      export PATH
      return 0
    fi
  done
}

# A CLT-only developer directory cannot build Xcode projects. When Xcode.app
# exists but xcode-select still points at the Command Line Tools, DEVELOPER_DIR
# redirects xcodebuild/xcrun/the Flutter tool without requiring a `sudo
# xcode-select` switch.
ensure_full_xcode() {
  [ "$(uname -s)" = "Darwin" ] || return 0
  local current
  current="$(xcode-select -p 2>/dev/null || true)"
  case "$current" in
    */Xcode*.app/Contents/Developer) return 0 ;;
  esac
  local c
  for c in "${PARABOLA_XCODE_DEV_DIR:-}" \
           "${ROOT_DIR:-}/../Applications/Xcode.app/Contents/Developer" \
           "/Applications/Xcode.app/Contents/Developer" \
           "${HOME:-}/Applications/Xcode.app/Contents/Developer"; do
    if [ -n "$c" ] && [ -d "$c" ]; then
      DEVELOPER_DIR="$c"
      export DEVELOPER_DIR
      return 0
    fi
  done
}

# Runs the Rust build tool: blaze when installed (much faster incremental and
# clean builds), cargo otherwise. Both accept the same build/test/check flags.
# Set PARABOLA_FORCE_CARGO=1 to bypass blaze explicitly.
parabola_rust() {
  if [ "${PARABOLA_FORCE_CARGO:-0}" != "1" ] && command -v blaze >/dev/null 2>&1; then
    blaze "$@"
  else
    cargo "$@"
  fi
}

ensure_rust_target() {
  local target="$1"
  if ! rustup target list --installed | grep -x "$target" >/dev/null; then
    echo "==> Installing Rust target $target..."
    rustup target add "$target"
  fi
}

# Portable alternatives for GNU-only coreutils flags (macOS/BSD).
install_file() {
  local mode="$1" src="$2" dst="$3"
  mkdir -p "$(dirname "$dst")"
  install -m "$mode" "$src" "$dst"
}

# Version comparison for dotted numeric strings (avoids GNU-only sort -V).
ver_le() {
  python3 -c "import sys; a=tuple(int(x) for x in sys.argv[1].split('.')); b=tuple(int(x) for x in sys.argv[2].split('.')); sys.exit(0 if a<=b else 1)" "$1" "$2"
}

sort_versions() {
  if sort -V </dev/null >/dev/null 2>&1; then
    sort -V
  else
    sort -t. -k1,1n -k2,2n -k3,3n
  fi
}

resolve_android_sdk_root() {
  local c
  for c in "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}" "${HOME:-}/Android/Sdk" "${HOME:-}/Library/Android/sdk" "${ROOT_DIR:-}/../Android" "/Volumes/portabledev/Android" "/opt/android-sdk"; do
    [ -n "$c" ] && [ -d "$c" ] && { printf '%s\n' "$c"; return 0; }
  done
  printf '%s\n' "${HOME:-/tmp}/Android/Sdk"
}

resolve_android_ndk_home() {
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}" c latest sort_cmd="sort -t. -k1,1n -k2,2n -k3,3n"
  [ -n "$ndk" ] && [ -d "$ndk" ] && { printf '%s\n' "$ndk"; return 0; }
  sort -V </dev/null >/dev/null 2>&1 && sort_cmd="sort -V"
  for c in "${1:-}" "${ANDROID_SDK_ROOT:-}" "${ANDROID_HOME:-}" "${HOME:-}/Android/Sdk" "${HOME:-}/Library/Android/sdk" "${ROOT_DIR:-}/../Android" "/Volumes/portabledev/Android" "/opt/android-sdk"; do
    if [ -n "$c" ] && [ -d "$c/ndk" ]; then
      latest="$(ls -1 "$c/ndk" 2>/dev/null | $sort_cmd | tail -n 1 || true)"
      [ -n "$latest" ] && [ -d "$c/ndk/$latest" ] && { printf '%s\n' "$c/ndk/$latest"; return 0; }
    fi
  done
  printf '%s\n' "/opt/android-ndk"
}

resolve_android_ndk_bin() {
  local ndk="$1" host_dirs="" d
  case "$(uname -s)" in
    Darwin) host_dirs="darwin-arm64 darwin-x86_64" ;;
    Linux)  host_dirs="linux-x86_64" ;;
  esac
  for d in $host_dirs; do
    [ -d "$ndk/toolchains/llvm/prebuilt/$d/bin" ] && { printf '%s\n' "$ndk/toolchains/llvm/prebuilt/$d/bin"; return 0; }
  done
  for d in "$ndk"/toolchains/llvm/prebuilt/*/bin; do
    [ -d "$d" ] && { printf '%s\n' "$d"; return 0; }
  done
  echo "ERROR: Android NDK toolchain bin directory not found under $ndk" >&2
  return 1
}

clean_ios_flutter_plugin_state() {
  local f="$1"
  rm -rf "$f/ios/Pods" "$f/ios/Podfile.lock" "$f/ios/.symlinks" \
         "$f/ios/Runner/GeneratedPluginRegistrant.m" "$f/ios/Runner/GeneratedPluginRegistrant.h"
}

assert_fdroid_clean_plugins() {
  local f="$1"
  # Store editions are expected to carry the publisher SDK; the FOSS edition
  # is the one that must stay clean. The assembly script marks the tree.
  if [ "${PARABOLA_EDITION:-}" = "store" ] || [ -f "$1/../editions/store/.applied" ]; then
    return 0
  fi
  if [ -f "$f/pubspec.lock" ] && grep -q "google_mobile_ads" "$f/pubspec.lock"; then
    echo "ERROR: google_mobile_ads leaked into F-Droid pubspec.lock" >&2; return 1
  fi
  if [ -f "$f/ios/Runner/GeneratedPluginRegistrant.m" ] && \
     grep -qE "google_mobile_ads|webview_flutter_wkwebview" "$f/ios/Runner/GeneratedPluginRegistrant.m"; then
    echo "ERROR: Proprietary or stale iOS plugin leaked into GeneratedPluginRegistrant.m" >&2; return 1
  fi
}

check_macho_ffi_symbols() {
  local bin="$1" arch="${2:-}" info syms sym
  [ -f "$bin" ] || { echo "ERROR: Missing Mach-O binary at $bin" >&2; return 1; }
  if [ -n "$arch" ] && command -v lipo >/dev/null 2>&1; then
    info="$(lipo -info "$bin")"
    echo "    lipo -info: $info"
    echo "$info" | grep "$arch" >/dev/null || { echo "ERROR: Expected arch '$arch' in $bin, got: $info" >&2; return 1; }
  fi
  if command -v nm >/dev/null 2>&1; then
    local nm_flags=(-gU)
    if nm --help 2>&1 | grep -q -- '--no-llvm-bc'; then
      nm_flags+=(--no-llvm-bc)
    fi
    syms="$(nm "${nm_flags[@]}" "$bin" 2>/dev/null || true)"
    for sym in _dispatch_intent_json _init_astrology_engine _free_parabola_string; do
      echo "$syms" | grep "$sym" >/dev/null || { echo "ERROR: Required FFI symbol '$sym' missing from $bin" >&2; return 1; }
    done
  fi
}

# Release identity. The semantic version lives only in flutter_ui/pubspec.yaml.
# The build number is the commit count (it only goes up, and the same commit
# always gets the same number), so two APKs with different numbers come from
# different sources. PARABOLA_BUILD_NUMBER overrides it (e.g. F-Droid metadata).
# CI must check out full history (fetch-depth: 0) or the count collapses to 1.
parabola_version_name() {
  sed -n 's/^version: *\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' "$ROOT_DIR/flutter_ui/pubspec.yaml" | head -n 1
}

parabola_build_number() {
  if [ -n "${PARABOLA_BUILD_NUMBER:-}" ]; then
    printf '%s\n' "$PARABOLA_BUILD_NUMBER"
  else
    git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || printf '1\n'
  fi
}

parabola_git_sha() {
  local sha
  sha="$(git -C "$ROOT_DIR" rev-parse --short=8 HEAD 2>/dev/null)" || { printf 'unknown\n'; return 0; }
  git -C "$ROOT_DIR" diff --quiet HEAD -- 2>/dev/null || sha="$sha-dirty"
  printf '%s\n' "$sha"
}

# File-name-safe tag for artifacts, e.g. 1.0.0-120 (no '+': GitHub mangles it).
parabola_version_tag() {
  printf '%s-%s\n' "$(parabola_version_name)" "$(parabola_build_number)"
}

# Store-edition build wiring. `PARABOLA_EDITION=store` must be exported by the
# caller; the ad unit ids are optional and only used by the store provider.
# Every build also gets its version, build number and source hash from here.
parabola_edition_flutter_args() {
  printf '%s\n' "--build-name=$(parabola_version_name)" "--build-number=$(parabola_build_number)" \
    "--dart-define=PARABOLA_VERSION=$(parabola_version_name)" \
    "--dart-define=PARABOLA_BUILD_NUMBER=$(parabola_build_number)" \
    "--dart-define=PARABOLA_GIT_SHA=$(parabola_git_sha)"
  # Steam: no ads and no donation links (lib/monetization/edition.dart).
  if [ "${PARABOLA_EDITION:-}" = "steam" ]; then
    printf '%s\n' "--dart-define=PARABOLA_EDITION=steam"
    return 0
  fi
  if [ "${PARABOLA_EDITION:-}" != "store" ]; then
    return 0
  fi
  printf '%s\n' "--dart-define=PARABOLA_EDITION=store"
  local name value
  for name in PARABOLA_ADMOB_ANDROID_UNIT PARABOLA_ADMOB_IOS_UNIT; do
    eval "value=\${$name:-}"
    [ -n "$value" ] && printf '%s\n' "--dart-define=$name=$value"
  done
  return 0
}

# Gradle receives dart-defines as Base64-encoded entries joined by commas.
parabola_edition_gradle_args() {
  local entries="" name value b64
  for name in PARABOLA_VERSION PARABOLA_BUILD_NUMBER PARABOLA_GIT_SHA \
    PARABOLA_EDITION PARABOLA_ADMOB_ANDROID_UNIT PARABOLA_ADMOB_IOS_UNIT; do
    case "$name" in
      PARABOLA_VERSION) value="$(parabola_version_name)" ;;
      PARABOLA_BUILD_NUMBER) value="$(parabola_build_number)" ;;
      PARABOLA_GIT_SHA) value="$(parabola_git_sha)" ;;
      PARABOLA_EDITION)
        [ "${PARABOLA_EDITION:-}" = "store" ] || continue
        value="store" ;;
      *)
        [ "${PARABOLA_EDITION:-}" = "store" ] || continue
        eval "value=\${$name:-}"
        [ -n "$value" ] || continue ;;
    esac
    b64="$(printf '%s' "$name=$value" | base64 | tr -d '\n')"
    if [ -n "$entries" ]; then entries="$entries,$b64"; else entries="$b64"; fi
  done
  printf '%s\n' "-Pdart-defines=$entries"
}

write_sha256_file() {
  local dir="$1" out="$2" tool f; shift 2
  if command -v sha256sum >/dev/null 2>&1; then tool="sha256sum"
  elif command -v shasum >/dev/null 2>&1; then tool="shasum -a 256"
  else echo "ERROR: Neither sha256sum nor shasum found" >&2; return 1; fi
  (
    cd "$dir"
    : > "$out"
    for f in "$@"; do
      [ -e "$f" ] && $tool "$f" >> "$out"
    done
    [ -s "$out" ] || rm -f "$out"
  )
}
