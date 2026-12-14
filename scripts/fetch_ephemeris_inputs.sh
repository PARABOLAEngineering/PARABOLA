#!/usr/bin/env bash
# Downloads the rebuild inputs pinned in core/LaminarOne/ephe/EPHE_INPUTS.
#
# These are derived ephemeris tables that cannot be regenerated from the NASA
# kernels alone (most importantly `ast300_cheb.bin`, which has no in-tree
# converter) and are therefore published as verified shards on a GitHub release,
# exactly like the packed `ephe_blob.bin`.
#
# A stanza marked `optional=true` is a convenience cache (e.g. the ~1 GB DE441
# conversion intermediate that `pack_de441.rs` would rebuild in minutes); its
# download failure is reported but not fatal.
#
#   scripts/fetch_ephemeris_inputs.sh              # everything pinned
#   scripts/fetch_ephemeris_inputs.sh --required   # skip optional stanzas
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPHE_DIR="$ROOT_DIR/core/LaminarOne/ephe"
INPUTS_FILE="$EPHE_DIR/EPHE_INPUTS"

ONLY_REQUIRED=0
while [ $# -gt 0 ]; do
  case "$1" in
    --required) ONLY_REQUIRED=1 ;;
    -h|--help)
      echo "Usage: $0 [--required]"
      exit 0
      ;;
    *) echo "Usage: $0 [--required]" >&2; exit 1 ;;
  esac
  shift
done

if [ ! -f "$INPUTS_FILE" ]; then
  echo "==> No $INPUTS_FILE; every rebuild input must come from the NASA/JPL sources"
  exit 0
fi

# Prints the file name of every stanza once. Pure bash pattern removal: BSD sed
# has no `\|` alternation, so this must not depend on a GNU-only regex.
pinned_files() {
  local line file suffix
  while IFS= read -r line; do
    case "$line" in ''|'#'*'') continue ;; esac
    file="${line%%=*}"
    for suffix in .manifest_url .manifest_sha256 .part_base_url .url .sha256 .bytes .optional; do
      file="${file%$suffix}"
    done
    printf '%s\n' "$file"
  done < "$INPUTS_FILE" | sort -u
}

field() {
  local file="$1" key="$2" line
  line="$(grep -F "$file.$key=" "$INPUTS_FILE" | head -n 1 || true)"
  printf '%s' "${line#*=}"
}

sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}
sha256_matches() { [ "$(sha256_file "$1")" = "$2" ]; }

FILES="$(pinned_files)"
if [ -z "$FILES" ]; then
  echo "==> $INPUTS_FILE pins no rebuild inputs; using the NASA/JPL sources only"
  exit 0
fi

FAILED=""
for FILE in $FILES; do
  [ -n "$FILE" ] || continue
  SHA="$(field "$FILE" sha256)"
  BYTES="$(field "$FILE" bytes)"
  OPTIONAL="$(field "$FILE" optional)"
  MANIFEST_URL="$(field "$FILE" manifest_url)"
  MANIFEST_SHA="$(field "$FILE" manifest_sha256)"
  PART_BASE_URL="$(field "$FILE" part_base_url)"
  URL="$(field "$FILE" url)"
  OUT="$EPHE_DIR/$FILE"

  if [ -z "$SHA" ]; then
    echo "ERROR: $INPUTS_FILE has no sha256 for $FILE" >&2
    FAILED="$FAILED $FILE"
    continue
  fi
  if [ -f "$OUT" ] && sha256_matches "$OUT" "$SHA"; then
    echo "==> $FILE already present and verified"
    continue
  fi
  if [ -z "$URL" ] && [ -z "$MANIFEST_URL" ]; then
    echo "ERROR: $INPUTS_FILE pins no download location for $FILE" >&2
    FAILED="$FAILED $FILE"
    continue
  fi
  if [ "$ONLY_REQUIRED" = "1" ] && [ "$OPTIONAL" = "true" ]; then
    echo "==> Skipping optional $FILE"
    continue
  fi

  ARGS=(--output "$OUT" --sha256 "$SHA")
  if [ -n "$MANIFEST_URL" ]; then
    ARGS+=(--manifest-url "$MANIFEST_URL")
    [ -n "$MANIFEST_SHA" ] && ARGS+=(--manifest-sha256 "$MANIFEST_SHA")
    [ -n "$PART_BASE_URL" ] && ARGS+=(--part-base-url "$PART_BASE_URL")
  else
    ARGS+=(--url "$URL")
  fi
  [ -n "$BYTES" ] && ARGS+=(--bytes "$BYTES")

  if ! "$ROOT_DIR/scripts/fetch_shards.sh" "${ARGS[@]}"; then
    if [ "$OPTIONAL" = "true" ]; then
      echo "WARNING: could not fetch optional $FILE; it will be regenerated locally" >&2
    else
      echo "ERROR: could not fetch required rebuild input $FILE" >&2
      FAILED="$FAILED $FILE"
    fi
  fi
done

if [ -n "$FAILED" ]; then
  echo "ERROR: missing required rebuild inputs:$FAILED" >&2
  echo "       Re-pin them with 'scripts/publish_ephemeris_release.sh --with-build-inputs TAG'," >&2
  echo "       or supply the files by hand into $EPHE_DIR." >&2
  exit 1
fi
echo "==> Rebuild inputs ready"
