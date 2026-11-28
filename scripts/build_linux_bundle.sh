#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"
ensure_cargo_on_path

EPHE_PROFILE="${PARABOLA_EPHE_PROFILE:-full}"
REUSE_BUNDLE=0
MAX_GLIBC="2.39"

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

if [ ! -f "$ROOT_DIR/core/LaminarOne/ephe/ephe_blob.bin" ]; then
  echo "==> Packing DE441 ephemeris blob (profile: $PARABOLA_EPHE_PROFILE)..."
  python3 "$ROOT_DIR/core/LaminarOne/pack_ephe.py" --profile "$EPHE_PROFILE"
fi

ver_le() {
  python3 -c "import sys; a=tuple(int(x) for x in sys.argv[1].split('.')); b=tuple(int(x) for x in sys.argv[2].split('.')); sys.exit(0 if a<=b else 1)" "$1" "$2"
}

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
  echo "==> Building portable Rust workspace (glibc<=2.36) inside $CONTAINER_CMD rust:1-bookworm..."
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
    docker.io/library/rust:1-bookworm \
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
flutter build linux --release ${EDITION_ARGS[@]+"${EDITION_ARGS[@]}"}

rm -rf "$BUNDLE_DIR"
mkdir -p "$BUNDLE_DIR"
cp -R "$ROOT_DIR/flutter_ui/build/linux/x64/release/bundle/." "$BUNDLE_DIR/"
cp -f "$RUST_OUT/libparabola.so" "$BUNDLE_DIR/lib/libparabola.so"
cp -f "$RUST_OUT/parabola" "$BUNDLE_DIR/parabola-cli"
cp -f "$RUST_OUT/apheliond" "$BUNDLE_DIR/apheliond"
mkdir -p "$BUNDLE_DIR/data"
cp -f "$ROOT_DIR/core/LaminarOne/ephe/ephe_blob.bin" "$BUNDLE_DIR/data/ephe_blob.bin"
chmod 644 "$BUNDLE_DIR/data/ephe_blob.bin"
chmod 755 "$BUNDLE_DIR/flutter_ui" "$BUNDLE_DIR/lib/libparabola.so" "$BUNDLE_DIR/parabola-cli" "$BUNDLE_DIR/apheliond"

if find "$BUNDLE_DIR" -iname '*PARABOLA_VAULT*' | grep -q .; then
  echo "ERROR: Personal PARABOLA_VAULT leaked into $BUNDLE_DIR!" >&2
  exit 1
fi

echo "==> Auditing Linux bundle ELF GLIBC ceilings (<= $MAX_GLIBC)..."
for elf in "$BUNDLE_DIR/flutter_ui" "$BUNDLE_DIR/lib/libflutter_linux_gtk.so" "$BUNDLE_DIR/lib/libparabola.so" "$BUNDLE_DIR/parabola-cli" "$BUNDLE_DIR/apheliond"; do
  if command -v objdump >/dev/null 2>&1; then
    syms="$(objdump -T "$elf" 2>/dev/null || true)"
  elif command -v readelf >/dev/null 2>&1; then
    syms="$(readelf -sW "$elf" 2>/dev/null || true)"
  else
    syms="$(nm -D "$elf" 2>/dev/null || true)"
  fi
  max_sym="$(printf '%s\n' "$syms" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sed 's/^GLIBC_//' | sort_versions | tail -n 1 || true)"
  max_sym="${max_sym:-0.0}"
  echo "    $(basename "$elf"): max GLIBC_$max_sym"
  if ! ver_le "$max_sym" "$MAX_GLIBC"; then
    echo "ERROR: $(basename "$elf") requires GLIBC_$max_sym (> $MAX_GLIBC) and will fail on Snap core24 / older distros" >&2
    exit 1
  fi
done

echo "==> Portable Linux bundle ready at $BUNDLE_DIR"
