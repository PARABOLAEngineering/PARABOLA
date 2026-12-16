#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"
ensure_cargo_on_path

EPHE_PROFILE="${PARABOLA_EPHE_PROFILE:-full}"
REUSE_BUNDLE=0
MAX_GLIBC="${PARABOLA_MAX_GLIBC:-2.39}"

while [ $# -gt 0 ]; do
  case "$1" in
    --profile)
      shift
      [ $# -gt 0 ] || { echo "ERROR: --profile requires an argument (full|historical|modern|satellites)" >&2; exit 1; }
      EPHE_PROFILE="$1"
      ;;
    --reuse) REUSE_BUNDLE=1 ;;
    *) echo "Usage: $0 [--profile full|historical|modern|satellites] [--reuse]" >&2; exit 1 ;;
  esac
  shift
done

BUNDLE_DIR="$ROOT_DIR/dist/linux-bundle"
# Kept apart so the Snap and Flatpak scripts can never reuse a Steam build.
[ "${PARABOLA_EDITION:-}" = "steam" ] && BUNDLE_DIR="$ROOT_DIR/dist/steam/linux-$(uname -m)"
if [ "$REUSE_BUNDLE" -eq 1 ] && [ -x "$BUNDLE_DIR/flutter_ui" ] && [ -f "$BUNDLE_DIR/lib/libparabola.so" ] && [ -x "$BUNDLE_DIR/parabola-cli" ] && [ -x "$BUNDLE_DIR/apheliond" ] && [ -f "$BUNDLE_DIR/data/ephe_blob.bin" ]; then
  echo "==> Reusing existing Linux bundle at $BUNDLE_DIR"
  exit 0
fi

cd "$ROOT_DIR"
export PARABOLA_EPHE_PROFILE="$EPHE_PROFILE"
export PARABOLA_EMBED_EPHE="${PARABOLA_EMBED_EPHE:-0}"

if grep -qE '^\s*google_mobile_ads:' "$ROOT_DIR/flutter_ui/pubspec.yaml"; then
  echo "ERROR: flutter_ui/pubspec.yaml contains google_mobile_ads; desktop Linux builds must use pure-FOSS defaults." >&2
  exit 1
fi

# Clean checkouts carry no ephe_blob.bin (it is gitignored and ~124 MiB).
# ensure_ephemeris_blob.sh verifies an existing pinned blob or downloads the
# published, SHA-256-verified shards; only --rebuild-from-sources packs from
# NASA/JPL data. This also rejects a blob whose epoch span is too narrow.
echo "==> Ensuring the ephemeris blob (profile: $EPHE_PROFILE)..."
"$ROOT_DIR/scripts/ensure_ephemeris_blob.sh" --profile "$EPHE_PROFILE"

HOST_GLIBC="$(python3 -c 'import re,subprocess; s=subprocess.run(["ldd","--version"],capture_output=True,text=True); txt=(s.stdout+s.stderr).splitlines(); m=re.search(r"(\d+\.\d+)", txt[0] if txt else ""); print(m.group(1) if m else "9.99")')"
echo "==> Host glibc detected: $HOST_GLIBC (portable target max: $MAX_GLIBC)"

if ver_le "$HOST_GLIBC" "$MAX_GLIBC"; then
  echo "==> Building Rust workspace natively on glibc $HOST_GLIBC..."
  NO_NATIVE=1 PARABOLA_REBUILD_LOCATION_SOA=1 "$ROOT_DIR/scripts/rust_tool.sh" build --release --workspace
  RUST_OUT="$ROOT_DIR/target/release"
else
  CONTAINER_CMD=""
  if command -v podman >/dev/null 2>&1 && podman info >/dev/null 2>&1; then
    CONTAINER_CMD="podman"
  elif command -v docker >/dev/null 2>&1 && docker info >/dev/null 2>&1; then
    CONTAINER_CMD="docker"
  else
    echo "ERROR: Host glibc is $HOST_GLIBC (> $MAX_GLIBC) and neither podman nor docker is available to compile portable glibc<=$MAX_GLIBC Rust binaries." >&2
    exit 1
  fi
  echo "==> Building portable Rust workspace (glibc<=2.31) inside $CONTAINER_CMD rust:1-bullseye..."
  CARGO_ARGS=()
  [ "$CONTAINER_CMD" = "podman" ] && CARGO_ARGS+=(--userns=keep-id)
  mkdir -p "$ROOT_DIR/target/linux-portable"
  CACHE_ARGS=()
  [ -d "${HOME:-}/.cargo/registry" ] && CACHE_ARGS+=(-v "$HOME/.cargo/registry:/tmp/cargo-home/registry")
  [ -d "${HOME:-}/.cargo/git" ] && CACHE_ARGS+=(-v "$HOME/.cargo/git:/tmp/cargo-home/git")
  "$CONTAINER_CMD" run --rm \
    ${CARGO_ARGS[@]+"${CARGO_ARGS[@]}"} \
    -v "$ROOT_DIR:/work" \
    ${CACHE_ARGS[@]+"${CACHE_ARGS[@]}"} \
    -w /work \
    -e CARGO_HOME=/tmp/cargo-home \
    -e NO_NATIVE=1 \
    -e PARABOLA_REBUILD_LOCATION_SOA=1 \
    -e PARABOLA_EPHE_PROFILE="$PARABOLA_EPHE_PROFILE" \
    -e PARABOLA_EMBED_EPHE="$PARABOLA_EMBED_EPHE" \
    docker.io/library/rust:1-bullseye \
    bash -c 'mkdir -p /tmp/cargo-home && if command -v blaze >/dev/null 2>&1; then blaze build --release --workspace --target-dir target/linux-portable; else cargo build --release --workspace --target-dir target/linux-portable; fi'
  RUST_OUT="$ROOT_DIR/target/linux-portable/release"
fi

for f in "$RUST_OUT/libparabola.so" "$RUST_OUT/parabola" "$RUST_OUT/apheliond"; do
  [ -f "$f" ] || { echo "ERROR: Missing compiled Rust artifact $f" >&2; exit 1; }
done

echo "==> Building Flutter Linux release bundle..."
cd "$ROOT_DIR/flutter_ui"
# Store-edition defines (empty for the FOSS default).
EDITION_ARGS=()
while IFS= read -r _edition_arg; do
  [ -n "$_edition_arg" ] && EDITION_ARGS+=("$_edition_arg")
done < <(parabola_edition_flutter_args)

flutter pub get
# Snap, Flatpak and Steam runtimes have no libgtk-layer-shell: an app linked to
# it would not start there. The chart widget falls back to a plain window.
export PARABOLA_DISABLE_LAYER_SHELL=1
flutter build linux --release ${EDITION_ARGS[@]+"${EDITION_ARGS[@]}"}

rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR"
# Flutter names its Linux output dir after the host CPU (x64 or arm64).
FLUTTER_ARCH="x64"; [ "$(uname -m)" = "aarch64" ] && FLUTTER_ARCH="arm64"
cp -R "$ROOT_DIR/flutter_ui/build/linux/$FLUTTER_ARCH/release/bundle/." "$BUNDLE_DIR/"
cp -f "$RUST_OUT/libparabola.so" "$BUNDLE_DIR/lib/libparabola.so"
cp -f "$RUST_OUT/parabola" "$BUNDLE_DIR/parabola-cli"
cp -f "$RUST_OUT/apheliond" "$BUNDLE_DIR/apheliond"
mkdir -p "$BUNDLE_DIR/data"
cp -f "$ROOT_DIR/core/LaminarOne/ephe/ephe_blob.bin" "$BUNDLE_DIR/data/ephe_blob.bin"
chmod 644 "$BUNDLE_DIR/data/ephe_blob.bin"
chmod 755 "$BUNDLE_DIR/flutter_ui" "$BUNDLE_DIR/lib/libparabola.so" "$BUNDLE_DIR/parabola-cli" "$BUNDLE_DIR/apheliond"

if readelf -d "$BUNDLE_DIR/flutter_ui" | grep 'gtk-layer-shell' >/dev/null; then
  echo "ERROR: flutter_ui links libgtk-layer-shell, which Snap, Flatpak and Steam do not provide." >&2
  exit 1
fi

if readelf -Ws --dyn-syms "$BUNDLE_DIR/flutter_ui" | grep 'g_once_init_enter_pointer' >/dev/null; then
  echo "ERROR: flutter_ui needs GLib 2.80; Steam's runtime has 2.66 (see linux/CMakeLists.txt)." >&2
  exit 1
fi

if find "$BUNDLE_DIR" -iname '*PARABOLA_VAULT*' | grep . >/dev/null; then
  echo "ERROR: Personal PARABOLA_VAULT leaked into $BUNDLE_DIR!" >&2
  exit 1
fi

echo "==> Auditing Linux bundle ELF GLIBC ceilings (<= $MAX_GLIBC)..."
"$ROOT_DIR/scripts/audit_linux_glibc.sh" --max "$MAX_GLIBC" \
  "$BUNDLE_DIR/flutter_ui" \
  "$BUNDLE_DIR/lib/libflutter_linux_gtk.so" \
  "$BUNDLE_DIR/lib/libparabola.so" \
  "$BUNDLE_DIR/parabola-cli" \
  "$BUNDLE_DIR/apheliond"

if [ "${PARABOLA_EDITION:-}" = "steam" ]; then
  # The CLI has a donation menu, and nothing in the app starts it.
  rm -f "$BUNDLE_DIR/parabola-cli"
  install -m 755 "$ROOT_DIR/packaging/linux/parabola-launcher.sh" "$BUNDLE_DIR/parabola"
fi

echo "==> Portable Linux bundle ready at $BUNDLE_DIR"
