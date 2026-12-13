#!/bin/sh
set -eu

SELF_DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -x "$SELF_DIR/flutter_ui" ]; then
  APP_DIR="$SELF_DIR"
elif [ -x "$SELF_DIR/../lib/parabola/flutter_ui" ]; then
  APP_DIR="$(cd "$SELF_DIR/../lib/parabola" && pwd)"
elif [ -n "${SNAP:-}" ] && [ -x "$SNAP/lib/parabola/flutter_ui" ]; then
  APP_DIR="$SNAP/lib/parabola"
elif [ -x "/app/lib/parabola/flutter_ui" ]; then
  APP_DIR="/app/lib/parabola"
else
  echo "ERROR: Cannot locate PARABOLA bundle directory (flutter_ui)" >&2
  exit 1
fi

: "${PARABOLA_VAULT_DIR:=${XDG_DATA_HOME:-$HOME/.local/share}/PARABOLA_VAULT}"
export PARABOLA_VAULT_DIR
mkdir -p "$PARABOLA_VAULT_DIR"

: "${PARABOLA_EPHE_BLOB:=$APP_DIR/data/ephe_blob.bin}"
export PARABOLA_EPHE_BLOB
export LD_LIBRARY_PATH="$APP_DIR/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export PATH="$SELF_DIR:$APP_DIR${PATH:+:$PATH}"

exec "$APP_DIR/flutter_ui" "$@"
