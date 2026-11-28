#!/usr/bin/env bash
# Fail when a release ELF needs a newer glibc than the advertised Linux floor.
# The portable tarball is built on Ubuntu 22.04 (glibc 2.35); Snap and Flatpak
# bundle their own runtime and are not subject to the host glibc.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"

MAX_GLIBC="${PARABOLA_MAX_GLIBC:-2.39}"
if [ "${1:-}" = "--max" ]; then
  [ $# -ge 3 ] || { echo "Usage: $0 [--max X.Y] <elf> [elf...]" >&2; exit 2; }
  MAX_GLIBC="$2"
  shift 2
fi
[ $# -gt 0 ] || { echo "Usage: $0 [--max X.Y] <elf> [elf...]" >&2; exit 2; }

fail=0
for elf in "$@"; do
  if [ ! -f "$elf" ]; then
    echo "ERROR: missing ELF $elf" >&2
    fail=1
    continue
  fi
  if command -v objdump >/dev/null 2>&1; then
    syms="$(objdump -T "$elf" 2>/dev/null || true)"
  elif command -v readelf >/dev/null 2>&1; then
    syms="$(readelf -sW "$elf" 2>/dev/null || true)"
  else
    syms="$(nm -D "$elf" 2>/dev/null || true)"
  fi
  max_sym="$(printf '%s\n' "$syms" | grep -oE 'GLIBC_[0-9]+\.[0-9]+' | sed 's/^GLIBC_//' | sort_versions | tail -n 1 || true)"
  max_sym="${max_sym:-0.0}"
  echo "    $(basename "$elf"): max GLIBC_$max_sym (ceiling $MAX_GLIBC)"
  if ! ver_le "$max_sym" "$MAX_GLIBC"; then
    echo "ERROR: $(basename "$elf") requires GLIBC_$max_sym (> $MAX_GLIBC);" >&2
    echo "       it will not run on the advertised Linux floor." >&2
    fail=1
  fi
done
exit "$fail"
