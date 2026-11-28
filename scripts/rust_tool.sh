#!/usr/bin/env bash
# Smart Rust build/check/test dispatcher that uses `blaze` where supported
# and automatically falls back to `cargo` for cross-targets, staticlibs, or
# upstream blaze codegen gaps.
set -euo pipefail

if [ -d "${HOME:-}/.cargo/bin" ]; then
  export PATH="$HOME/.cargo/bin:$PATH"
fi

if [ $# -lt 1 ]; then
  echo "Usage: $0 <cargo-subcommand> [args...]" >&2
  exit 1
fi

subcmd="$1"
shift

use_blaze=1
if [ "${PARABOLA_USE_BLAZE:-1}" = "0" ] || [ "${CI:-}" = "true" ] || [ "${CI:-}" = "1" ]; then
  use_blaze=0
elif ! command -v blaze >/dev/null 2>&1; then
  use_blaze=0
else
  for arg in "$@"; do
    case "$arg" in
      --target|--target=*|--manifest-path|--manifest-path=*|--offline)
        use_blaze=0
        break
        ;;
    esac
  done
fi

attempt_blaze_codegen() {
  if [ "${PARABOLA_BLAZE_CODEGEN:-1}" = "1" ]; then
    return 0
  fi
  local blaze_ver blaze_date
  blaze_ver="$(blaze --version 2>/dev/null | head -n 1 || true)"
  blaze_date="$(printf '%s\n' "$blaze_ver" | sed -n 's/^blaze [0-9][0-9]*\.\([0-9]\{8\}\)\..*/\1/p')"
  if [ -n "$blaze_date" ] && [ "$blaze_date" -ge 20261027 ] 2>/dev/null; then
    return 0
  fi
  return 1
}

case "$subcmd" in
  check)
    if [ "$use_blaze" -eq 1 ] && attempt_blaze_codegen; then
      tmp_log="$(mktemp)"
      trap 'rm -f "$tmp_log"' EXIT
      set +e
      blaze check "$@" 2>&1 | tee "$tmp_log"
      rc=${PIPESTATUS[0]}
      set -e
      if [ "$rc" -eq 0 ]; then
        rm -f "$tmp_log"
        trap - EXIT
        exit 0
      fi
      if grep -Eq 'does not link the .staticlib\.|#262|reaches .*functions blaze could not compile|writable static|is not the nightly-' "$tmp_log"; then
        echo "==> blaze cannot check this target yet; falling back to cargo..." >&2
        rm -f "$tmp_log"
        trap - EXIT
        exec cargo check "$@"
      fi
      rm -f "$tmp_log"
      trap - EXIT
      exit "$rc"
    fi
    exec cargo check "$@"
    ;;
  build|test|run)
    if [ "$use_blaze" -eq 1 ] && attempt_blaze_codegen; then
      tmp_log="$(mktemp)"
      trap 'rm -f "$tmp_log"' EXIT
      set +e
      blaze "$subcmd" "$@" 2>&1 | tee "$tmp_log"
      rc=${PIPESTATUS[0]}
      set -e
      if [ "$rc" -eq 0 ]; then
        rm -f "$tmp_log"
        trap - EXIT
        exit 0
      fi
      if grep -Eq 'does not link the .staticlib\.|#262|reaches .*functions blaze could not compile|writable static|is not the nightly-' "$tmp_log"; then
        echo "==> blaze cannot codegen this target yet; falling back to cargo..." >&2
        rm -f "$tmp_log"
        trap - EXIT
        exec cargo "$subcmd" "$@"
      fi
      rm -f "$tmp_log"
      trap - EXIT
      exit "$rc"
    fi
    exec cargo "$subcmd" "$@"
    ;;
  *)
    exec cargo "$subcmd" "$@"
    ;;
esac
