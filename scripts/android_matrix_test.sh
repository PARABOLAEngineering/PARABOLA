#!/usr/bin/env bash
# Runs a Flutter integration test on headless Android emulators, one API level
# at a time: by default the oldest we support (24, Android 7.0) and the newest
# (36.1, Android 16). Add middle levels when a change targets them, e.g. 34.
#
#   scripts/android_matrix_test.sh                    # smoke test on 24 and 36.1
#   scripts/android_matrix_test.sh 24 30              # pick API levels
#   PARABOLA_ANDROID_TEST=integration_test/x_test.dart scripts/android_matrix_test.sh
#   PARABOLA_ANDROID_GPU=host scripts/android_matrix_test.sh 34   # emulator dies in software rendering
#
# Missing system images and AVDs (parabola_api<N>) are created on first use.
# Logs: flutter_ui/build/android_matrix/api<N>.log. Exits non-zero if any level fails.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SDK="${ANDROID_HOME:-$HOME/Android/Sdk}"
export ANDROID_HOME="$SDK" ANDROID_SDK_ROOT="$SDK"
export JAVA_HOME="${JAVA_HOME:-/usr/lib/jvm/java-17-openjdk}"
# Use this SDK's tools, never another SDK that happens to be on PATH.
export PATH="$SDK/emulator:$SDK/platform-tools:$SDK/cmdline-tools/latest/bin:$PATH"

# Body in main() so bash parses it all before running: editing this file mid-run is then safe.
main() {
TEST="${PARABOLA_ANDROID_TEST:-integration_test/android_smoke_test.dart}"
BOOT_TIMEOUT="${PARABOLA_EMULATOR_BOOT_TIMEOUT:-420}"
if [ $# -gt 0 ]; then APIS=("$@"); else read -r -a APIS <<< "${PARABOLA_ANDROID_APIS:-24 36.1}"; fi
LOG_DIR="$ROOT_DIR/flutter_ui/build/android_matrix"
mkdir -p "$LOG_DIR"

[ -w /dev/kvm ] || { echo "error: /dev/kvm is not writable; emulators would be unusably slow" >&2; exit 2; }

image_for() { # prints the sdkmanager package id of an installed x86_64 image, installing google_apis if none
  local api="$1" dir
  for dir in "$SDK/system-images/android-$api"/*/x86_64; do
    [ -d "$dir" ] || continue
    echo "system-images;android-$api;$(basename "$(dirname "$dir")");x86_64"
    return
  done
  local pkg="system-images;android-$api;google_apis;x86_64"
  yes | sdkmanager --sdk_root="$SDK" "$pkg" >&2
  echo "$pkg"
}

declare -A RESULT
EMU_PID=""
SERIAL=""
cleanup() {
  [ -n "$SERIAL" ] && adb -s "$SERIAL" emu kill >/dev/null 2>&1 || true
  [ -n "$EMU_PID" ] && kill "$EMU_PID" 2>/dev/null || true
  # The launcher's qemu child outlives it and would block the next boot of this AVD.
  [ -n "${avd:-}" ] && pkill -f "qemu-system.* -avd $avd( |\$)" 2>/dev/null || true
}
trap cleanup EXIT

port=5560
for api in "${APIS[@]}"; do
  avd="parabola_api${api//./_}"
  log="$LOG_DIR/api$api.log"
  if ! emulator -list-avds | grep -x "$avd" >/dev/null; then
    echo "==> Creating AVD $avd"
    avdmanager create avd -n "$avd" -k "$(image_for "$api")" -d pixel_5 <<< no >/dev/null 2>&1 || true
    emulator -list-avds | grep -x "$avd" >/dev/null || { RESULT[$api]="FAIL (could not create AVD $avd)"; port=$((port + 2)); continue; }
  fi

  pkill -f "qemu-system.* -avd $avd( |\$)" 2>/dev/null && sleep 3 # leftover from an interrupted run
  SERIAL="emulator-$port"
  echo "==> API $api: booting $avd on $SERIAL"
  emulator -avd "$avd" -port "$port" -no-window -no-audio -no-boot-anim -no-snapshot -read-only \
    -gpu "${PARABOLA_ANDROID_GPU:-swiftshader_indirect}" -accel on -memory 4096 -cores 4 >"$LOG_DIR/api$api.emulator.log" 2>&1 &
  EMU_PID=$!

  booted=0
  for _ in $(seq 1 "$BOOT_TIMEOUT"); do
    # boot_completed comes before the package manager accepts installs on newer images.
    if [ "$(adb -s "$SERIAL" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] &&
      adb -s "$SERIAL" shell pm list packages android 2>/dev/null | tr -d '\r' | grep -x 'package:android' >/dev/null; then
      booted=1; break
    fi
    kill -0 "$EMU_PID" 2>/dev/null || break
    sleep 1
  done

  if [ "$booted" = 1 ]; then
    adb -s "$SERIAL" shell input keyevent 82 >/dev/null 2>&1 || true # dismiss lock screen
    # A slow emulator's "System UI isn't responding" box would cover the app and hang the test.
    adb -s "$SERIAL" shell settings put global hide_error_dialogs 1 >/dev/null 2>&1 || true
    echo "==> API $api: running $TEST (log: $log)"
    if (cd "$ROOT_DIR/flutter_ui" && timeout 15m flutter test "$TEST" -d "$SERIAL" --no-pub) >"$log" 2>&1; then
      RESULT[$api]=pass
    else
      RESULT[$api]=FAIL
      tail -25 "$log"
    fi
  else
    RESULT[$api]="FAIL (no boot in ${BOOT_TIMEOUT}s; see api$api.emulator.log)"
  fi

  cleanup
  wait "$EMU_PID" 2>/dev/null || true
  EMU_PID="" SERIAL=""
  port=$((port + 2))
done

echo
echo "Android matrix: $TEST"
status=0
for api in "${APIS[@]}"; do
  printf '  API %-5s %s\n' "$api" "${RESULT[$api]}"
  [ "${RESULT[$api]}" = pass ] || status=1
done
exit $status
}

main "$@"
