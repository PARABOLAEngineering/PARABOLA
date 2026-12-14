#!/usr/bin/env bash
# Downloads one dataset file into place, verified byte for byte.
#
# PARABOLA's large data files (the ~124 MiB packed ephemeris, the ~21 MiB
# 300-asteroid table, the ~1 GB DE441 conversion intermediates) cannot be
# committed: GitHub rejects repository files over 100 MB, and adding ~1 GB to
# Git history would slow every clone forever. They are hosted as GitHub release
# assets instead, split into small verified shards by
# `scripts/shard_ephemeris_blob.py`, which writes a JSON manifest that pins the
# whole file and every part by SHA-256.
#
#   scripts/fetch_shards.sh \
#     --output core/LaminarOne/ephe/ephe_blob.bin \
#     --manifest-url https://github.com/.../ephe.parts.json \
#     --manifest-sha256 <manifest sha> \
#     --sha256 <whole-file sha>
#
# A single-file pin (`--url`) is also accepted, so the same verification path
# covers small or mirrored files.
#
# Exit codes: 0 installed or already verified, 1 download/verification failure,
# 2 usage error.
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: scripts/fetch_shards.sh --output PATH --sha256 SHA256
                              (--url URL | --manifest-url URL)
                              [--manifest-sha256 SHA256] [--part-base-url URL]
                              [--bytes N]

Downloads a dataset file directly (--url) or as verified shards
(--manifest-url), checks every part and the reassembled whole against the
pinned SHA-256, and installs it atomically at --output.

Environment:
  PARABOLA_FETCH_PROTO   curl --proto allowlist (default '=https'). Tests and
                         LAN mirrors may pass '=https,http' explicitly.
  PARABOLA_FETCH_QUIET   set to 1 to hide curl's progress meters.
USAGE
}

die() { echo "ERROR: $*" >&2; exit 1; }

# Every build host has Python, but Windows Git Bash often exposes only
# `python`, while Linux/macOS have `python3`.
if command -v python3 >/dev/null 2>&1; then PYTHON_BIN=python3; else PYTHON_BIN=python; fi

OUTPUT=""
URL=""
SHA=""
MANIFEST_URL=""
MANIFEST_SHA=""
PART_BASE_URL=""
EXPECTED_BYTES=""
PROTO="${PARABOLA_FETCH_PROTO:-=https}"

while [ $# -gt 0 ]; do
  case "$1" in
    --output)          OUTPUT="${2:?--output needs a path}"; shift 2 ;;
    --sha256)          SHA="${2:?--sha256 needs a value}"; shift 2 ;;
    --url)             URL="${2:?--url needs a value}"; shift 2 ;;
    --manifest-url)    MANIFEST_URL="${2:?--manifest-url needs a value}"; shift 2 ;;
    --manifest-sha256) MANIFEST_SHA="${2:?--manifest-sha256 needs a value}"; shift 2 ;;
    --part-base-url)   PART_BASE_URL="${2:?--part-base-url needs a value}"; shift 2 ;;
    --bytes)           EXPECTED_BYTES="${2:?--bytes needs a value}"; shift 2 ;;
    -h|--help)         usage; exit 0 ;;
    *)                 usage >&2; die "unknown argument: $1" ;;
  esac
done

[ -n "$OUTPUT" ] || { usage >&2; die "--output is required"; }
[ -n "$SHA" ] || { usage >&2; die "--sha256 is required"; }
if [ -z "$URL" ] && [ -z "$MANIFEST_URL" ]; then
  usage >&2
  die "either --url or --manifest-url is required"
fi
if [ -n "$URL" ] && [ -n "$MANIFEST_URL" ]; then
  usage >&2
  die "--url and --manifest-url are mutually exclusive"
fi

# GNU coreutils on Linux, BSD tools on macOS.
sha256_file() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  else
    shasum -a 256 "$1" | cut -d' ' -f1
  fi
}
sha256_matches() { [ "$(sha256_file "$1")" = "$2" ]; }
file_bytes() {
  stat -c '%s' "$1" 2>/dev/null || stat -f '%z' "$1"
}

# Reads a top-level field from the shard manifest; `parts` and `totalBytes`
# need their own helpers below.
manifest_field() {
  "$PYTHON_BIN" - "$1" "$2" <<'PY'
import json, sys
# Windows Python translates "\n" to "\r\n" on text stdout; Git Bash would
# otherwise compare "12\r" against "12" and reject a valid shard.
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(newline="\n")
value = json.load(open(sys.argv[1]))[sys.argv[2]]
print(value)
PY
}

if [ -f "$OUTPUT" ] && sha256_matches "$OUTPUT" "$SHA"; then
  echo "==> Already present and verified: $OUTPUT"
  exit 0
fi

mkdir -p "$(dirname "$OUTPUT")"
TMP="$OUTPUT.part"
WORK="$(mktemp -d)"
trap 'rm -f "$TMP"; rm -rf "$WORK"' EXIT

download() {
  local url="$1" dest="$2"
  echo "==> Downloading $url"
  # A plain string, not an array: bash 3.2 (macOS) treats an empty array as
  # unbound under `set -u`.
  local quiet=""
  [ "${PARABOLA_FETCH_QUIET:-0}" = "1" ] && quiet="-sS"
  curl -fL $quiet --retry 3 --retry-delay 2 --proto "$PROTO" -o "$dest" "$url"
}

if [ -n "$MANIFEST_URL" ]; then
  MANIFEST="$WORK/manifest.parts.json"
  download "$MANIFEST_URL" "$MANIFEST"
  if [ -n "$MANIFEST_SHA" ] && ! sha256_matches "$MANIFEST" "$MANIFEST_SHA"; then
    die "shard manifest checksum mismatch (expected $MANIFEST_SHA, got $(sha256_file "$MANIFEST"))"
  fi

  MANIFEST_WHOLE_SHA="$(manifest_field "$MANIFEST" sha256)"
  [ "$MANIFEST_WHOLE_SHA" = "$SHA" ] \
    || die "manifest whole-file SHA ($MANIFEST_WHOLE_SHA) does not match pinned sha256 ($SHA)"
  MANIFEST_BYTES="$(manifest_field "$MANIFEST" totalBytes)"
  if [ -n "$EXPECTED_BYTES" ] && [ "$MANIFEST_BYTES" != "$EXPECTED_BYTES" ]; then
    die "manifest total is $MANIFEST_BYTES bytes, expected $EXPECTED_BYTES"
  fi
  EXPECTED_BYTES="$MANIFEST_BYTES"

  # Read the manifest with Python (every build host already needs it for the
  # pack scripts) so jq stays optional. `while read` instead of `mapfile`
  # because macOS ships bash 3.2.
  META=()
  while IFS= read -r _meta_line; do
    _meta_line="${_meta_line%$'\r'}"
    [ -n "$_meta_line" ] && META+=("$_meta_line")
  done < <("$PYTHON_BIN" - "$MANIFEST" <<'PY'
import json, sys
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(newline="\n")
for part in json.load(open(sys.argv[1]))["parts"]:
    print(f'{part["name"]}\t{part["sha256"]}\t{part["bytes"]}')
PY
)
  [ "${#META[@]}" -gt 0 ] || die "manifest lists no parts"

  if [ -z "$PART_BASE_URL" ]; then
    PART_BASE_URL="$(dirname "$MANIFEST_URL")"
  fi
  PART_BASE_URL="${PART_BASE_URL%/}"

  : > "$TMP"
  for line in "${META[@]}"; do
    IFS=$'\t' read -r NAME PART_SHA PART_BYTES <<< "$line"
    PART="$WORK/$NAME"
    download "$PART_BASE_URL/$NAME" "$PART"
    sha256_matches "$PART" "$PART_SHA" || die "checksum mismatch for shard $NAME"
    [ "$(file_bytes "$PART")" = "$PART_BYTES" ] \
      || die "shard $NAME has $(file_bytes "$PART") bytes, expected $PART_BYTES"
    cat "$PART" >> "$TMP"
    rm -f "$PART"
  done
else
  download "$URL" "$TMP"
fi

if [ -n "$EXPECTED_BYTES" ]; then
  ACTUAL_BYTES="$(file_bytes "$TMP")"
  [ "$ACTUAL_BYTES" = "$EXPECTED_BYTES" ] \
    || die "assembled file has $ACTUAL_BYTES bytes, expected $EXPECTED_BYTES"
fi
if ! sha256_matches "$TMP" "$SHA"; then
  die "checksum mismatch for $(basename "$OUTPUT") (expected $SHA, got $(sha256_file "$TMP"))"
fi

mv -f "$TMP" "$OUTPUT"
echo "==> Installed verified $(basename "$OUTPUT") ($SHA)"
