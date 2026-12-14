#!/usr/bin/env bash
# Packs and/or shards PARABOLA's large data files, uploads them to a GitHub
# release, and pins the manifests in the tree so any checkout (CI included) can
# fetch verified data instead of rebuilding it.
#
# What gets published:
#   * the packed ephemeris `ephe_blob.bin` (~124 MiB full span)  -> EPHE_SOURCE
#   * with --with-build-inputs: the rebuild inputs that cannot be regenerated
#     from NASA kernels (`ast300_cheb.bin`)                      -> EPHE_INPUTS
#   * with --with-derived-kernels: the ~1 GB DE441/SB441 conversion
#     intermediates, so a rebuild skips the multi-GB SPK download
#
# Usage:
#   scripts/publish_ephemeris_release.sh ephemeris-full-3
#   scripts/publish_ephemeris_release.sh --with-build-inputs ephemeris-full-3
#   scripts/publish_ephemeris_release.sh --with-build-inputs --with-derived-kernels ephemeris-full-3
#   scripts/publish_ephemeris_release.sh TAG path/to/packed/ephe_blob.bin
#   SKIP_UPLOAD=1 scripts/publish_ephemeris_release.sh --with-build-inputs TAG
#
# Uploads use `gh` when it is installed, otherwise the REST uploader
# (scripts/github_release_upload.py) with GITHUB_TOKEN / GH_TOKEN or the stored
# git credential for github.com.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EPHE_DIR="$ROOT_DIR/core/LaminarOne/ephe"
REPO="${PARABOLA_RELEASE_REPO:-PARABOLAEngineering/PARABOLA}"
PROFILE="${PARABOLA_EPHE_PROFILE:-full}"
WITH_INPUTS=0
WITH_DERIVED=0
SKIP_UPLOAD="${SKIP_UPLOAD:-0}"
TAG=""
BLOB=""

while [ $# -gt 0 ]; do
  case "$1" in
    --with-build-inputs) WITH_INPUTS=1 ;;
    --with-derived-kernels) WITH_DERIVED=1; WITH_INPUTS=1 ;;
    --profile) shift; PROFILE="${1:?--profile needs a value}" ;;
    --no-upload) SKIP_UPLOAD=1 ;;
    -h|--help)
      sed -n '2,22p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    -*) echo "ERROR: unknown option $1" >&2; exit 1 ;;
    *) if [ -z "$TAG" ]; then TAG="$1"; elif [ -z "$BLOB" ]; then BLOB="$1"; else
         echo "ERROR: unexpected argument $1" >&2; exit 1
       fi ;;
  esac
  shift
done

[ -n "$TAG" ] || { echo "Usage: $0 [--with-build-inputs] [--with-derived-kernels] TAG [packed-blob]" >&2; exit 1; }

sha_of() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}

STAGE="$(mktemp -d)"
EPHE_INPUTS_NEW="$STAGE/EPHE_INPUTS.new"
trap 'rm -rf "$STAGE"' EXIT

# --- 1. Pack the blob if the caller did not supply one ------------------------
if [ -z "$BLOB" ]; then
  BLOB="$STAGE/ephe_blob.bin"
  echo "==> Packing a fresh '$PROFILE' blob"
  python3 "$ROOT_DIR/core/LaminarOne/pack_ephe.py" --profile "$PROFILE" --output "$BLOB"
fi
[ -s "$BLOB" ] || { echo "ERROR: packed blob is empty: $BLOB" >&2; exit 1; }

# --- 2. Shard every file that goes on the release ----------------------------
FILES=()          # "<path>|<profile label>"
FILES+=("$BLOB|$PROFILE")

INPUT_STANZAS=""
add_input() {
  local file="$1" label="$2" optional="$3"
  local path="$EPHE_DIR/$file"
  [ -f "$path" ] || { echo "WARNING: $path is missing; not publishing it" >&2; return 0; }
  FILES+=("$path|$label")
  if [ -n "$optional" ]; then
    INPUT_STANZAS+="$file.optional=true"$'\n'
  fi
  INPUT_STANZAS+="@$file"$'\n'
}

if [ "$WITH_INPUTS" = "1" ]; then
  add_input "ast300_cheb.bin" "ast300-$TAG" ""
fi
if [ "$WITH_DERIVED" = "1" ]; then
  add_input "de441_cheb.bin" "de441-$TAG" "optional"
  add_input "sb441_c4_cheb.bin" "sb441-$TAG" "optional"
fi

SHARDS_ROOT="$STAGE/shards"
if [ "$SKIP_UPLOAD" = "1" ]; then
  # Keep the shards somewhere the caller can upload by hand.
  SHARDS_ROOT="$EPHE_DIR/shards/$TAG"
fi
mkdir -p "$SHARDS_ROOT"
ASSETS=()
MANIFESTS=()
for entry in "${FILES[@]}"; do
  FILE="${entry%|*}"
  LABEL="${entry#*|}"
  OUTDIR="$SHARDS_ROOT/$(basename "$FILE").d"
  echo "==> Sharding $(basename "$FILE") ($(wc -c < "$FILE" | tr -d ' ') bytes)"
  python3 "$ROOT_DIR/scripts/shard_ephemeris_blob.py" \
    --input "$FILE" \
    --output-dir "$OUTDIR" \
    --profile "$LABEL" \
    --verify
  for asset in "$OUTDIR"/*; do
    ASSETS+=("$asset")
    case "$asset" in *.parts.json) MANIFESTS+=("$asset") ;; esac
  done
done

manifest_for() {  # <input file name> -> manifest path
  local stem="${1%%.*}"
  local candidate
  for candidate in "${MANIFESTS[@]}"; do
    [ "$(basename "$candidate")" = "$stem.parts.json" ] && { echo "$candidate"; return 0; }
  done
  return 1
}

BLOB_MANIFEST="$(manifest_for "$(basename "$BLOB")")" \
  || { echo "ERROR: sharder did not emit a manifest for $(basename "$BLOB")" >&2; exit 1; }
BLOB_SHA="$(python3 - "$BLOB_MANIFEST" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["sha256"])
PY
)"
BLOB_PARTS="$(python3 - "$BLOB_MANIFEST" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["partCount"])
PY
)"
BLOB_MANIFEST_SHA="$(sha_of "$BLOB_MANIFEST")"

# --- 3. Upload (unless asked only to stage & pin) ----------------------------
NOTES="$STAGE/notes.md"
{
  echo "Packed PARABOLA ephemeris data, profile \`$PROFILE\`, split into verified shards."
  echo
  echo "* Whole-blob SHA-256: \`$BLOB_SHA\`"
  echo "* Shards: $BLOB_PARTS"
  if [ "$WITH_INPUTS" = "1" ]; then
    echo "* Includes rebuild inputs listed in \`core/LaminarOne/ephe/EPHE_INPUTS\`."
  fi
  echo
  echo "Public-domain NASA/JPL DE441/DE440/SB441/CODES and USNO data; see"
  echo "\`core/LaminarOne/ephe/CLEANROOM_PROVENANCE.md\`. Fetch with"
  echo "\`scripts/ensure_ephemeris_blob.sh\` (pins: \`EPHE_SOURCE\`, \`EPHE_INPUTS\`)."
} > "$NOTES"

if [ "$SKIP_UPLOAD" = "0" ]; then
  if command -v gh >/dev/null 2>&1; then
    echo "==> Uploading ${#ASSETS[@]} assets with gh"
    gh release create "$TAG" "${ASSETS[@]}" \
      --repo "$REPO" --latest=false \
      --title "Ephemeris data ($TAG)" \
      --notes-file "$NOTES"
  else
    echo "==> Uploading ${#ASSETS[@]} assets through the GitHub REST API"
    python3 "$ROOT_DIR/scripts/github_release_upload.py" \
      --repo "$REPO" --tag "$TAG" \
      --title "Ephemeris data ($TAG)" \
      --notes-file "$NOTES" \
      "${ASSETS[@]}"
  fi
else
  echo "==> SKIP_UPLOAD=1: staged ${#ASSETS[@]} assets under $SHARDS_ROOT (not uploaded)"
fi

# --- 4. Pin the manifests so checkouts can fetch them ------------------------
cat > "$EPHE_DIR/EPHE_SOURCE" <<PIN
# Packed ephemeris for source builds that cannot regenerate it (F-Droid).
# Written by scripts/publish_ephemeris_release.sh; read by scripts/fetch_ephemeris_blob.sh.
profile=$PROFILE
manifest_url=https://github.com/$REPO/releases/download/$TAG/$(basename "$BLOB_MANIFEST")
manifest_sha256=$BLOB_MANIFEST_SHA
sha256=$BLOB_SHA
part_count=$BLOB_PARTS
PIN

if [ -n "$INPUT_STANZAS" ]; then
  {
    cat <<'HEADER'
# Rebuild inputs for `scripts/ensure_ephemeris_blob.sh --rebuild-from-sources`.
#
# PARABOLA's ephemeris is rebuilt from public-domain NASA/JPL/USNO sources, but
# one derived table has no in-tree converter: `ast300_cheb.bin` (the 300-asteroid
# Chebyshev table produced from NAIF `codes_300ast_20100725.bsp`). Publishing it
# as verified shards is what lets a fresh checkout — including GitHub Actions —
# rebuild the blob without a private copy of the file.
#
# Written by `scripts/publish_ephemeris_release.sh`; read by
# `scripts/fetch_ephemeris_inputs.sh`. Format is one stanza per file:
#
#   <file>.<field>=<value>
#
# Fields: url or manifest_url (+ optional manifest_sha256, part_base_url),
# sha256 (required), bytes (optional), optional=true (a missing/failed download
# is tolerated because the file is regenerated from the NASA kernels).
HEADER
    echo
    printf '%s' "$INPUT_STANZAS" | while IFS= read -r stanza; do
      [ -n "$stanza" ] || continue
      if [ "${stanza#@}" != "$stanza" ]; then
        FILE="${stanza#@}"
        MAN="$(manifest_for "$FILE")" || true
        printf '%s.manifest_url=https://github.com/%s/releases/download/%s/%s\n' \
          "$FILE" "$REPO" "$TAG" "$(basename "$MAN")"
        printf '%s.manifest_sha256=%s\n' "$FILE" "$(sha_of "$MAN")"
        printf '%s.sha256=%s\n' "$FILE" "$(python3 - "$MAN" <<'PY'
import json, sys
print(json.load(open(sys.argv[1]))["sha256"])
PY
)"
        printf '%s.bytes=%s\n' "$FILE" "$(wc -c < "$EPHE_DIR/$FILE" | tr -d ' ')"
      else
        printf '%s\n' "$stanza"
      fi
    done
  } > "$EPHE_INPUTS_NEW"
  mv -f "$EPHE_INPUTS_NEW" "$EPHE_DIR/EPHE_INPUTS"
fi

echo "==> Published $TAG ($BLOB_PARTS blob shards, whole-blob SHA $BLOB_SHA)."
echo "==> Commit core/LaminarOne/ephe/EPHE_SOURCE (and EPHE_INPUTS if it changed)."
