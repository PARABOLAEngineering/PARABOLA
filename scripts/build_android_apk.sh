#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "$ROOT_DIR/scripts/lib/build_common.sh"
ensure_flutter_on_path

EPHE_PROFILE="${PARABOLA_EPHE_PROFILE:-full}"
GRADLE_TASK="assembleRelease"
TARGET_PLATFORMS="android-arm,android-arm64,android-x64"
FDROID_MODE=0
PLAY_MODE=0
RUN_PUB_GET=1
UNSIGNED_MODE=0
OFFLINE_MODE=0
VERSION_CODE_OVERRIDE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --profile)
      shift
      [ $# -gt 0 ] || { echo "ERROR: --profile requires an argument (full|historical|modern|satellites)" >&2; exit 1; }
      EPHE_PROFILE="$1"
      ;;
    --fdroid|--foss)    FDROID_MODE=1 ;;
    --keep-fdroid-tree) : ;; # no-op: pure-FOSS is the repository default
    --no-pub-get)       RUN_PUB_GET=0 ;;
    --unsigned)         UNSIGNED_MODE=1 ;;
    --offline)          OFFLINE_MODE=1 ;;
    --fast)             export PARABOLA_FAST_BUILD=1 ;;
    --version-code)
      shift
      [ $# -gt 0 ] || { echo "ERROR: --version-code requires an integer argument" >&2; exit 1; }
      VERSION_CODE_OVERRIDE="$1"
      ;;
    --appbundle)        GRADLE_TASK="bundleRelease" ;;
    --play)             PLAY_MODE=1; GRADLE_TASK="bundleRelease" ;;
    --abis)
      shift
      [ $# -gt 0 ] || { echo "ERROR: --abis requires a comma-separated list (e.g. arm64-v8a,armeabi-v7a,x86_64)" >&2; exit 1; }
      export PARABOLA_ANDROID_ABIS="$1"
      mapped_platforms=""
      IFS=',' read -r -a _abis <<< "$1"
      for _raw_abi in "${_abis[@]}"; do
        _abi="${_raw_abi//[[:space:]]/}"
        case "$_abi" in
          armeabi-v7a) mapped_platforms="${mapped_platforms:+${mapped_platforms},}android-arm" ;;
          arm64-v8a)   mapped_platforms="${mapped_platforms:+${mapped_platforms},}android-arm64" ;;
          x86_64)      mapped_platforms="${mapped_platforms:+${mapped_platforms},}android-x64" ;;
          *) echo "ERROR: Unsupported ABI '$_abi' (expected armeabi-v7a, arm64-v8a, or x86_64)" >&2; exit 1 ;;
        esac
      done
      [ -n "$mapped_platforms" ] || { echo "ERROR: --abis cannot be empty" >&2; exit 1; }
      TARGET_PLATFORMS="$mapped_platforms"
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--fdroid] [--play] [--no-pub-get] [--unsigned] [--offline] [--fast] [--version-code N] [--profile full|historical|modern|satellites] [--abis armeabi-v7a,arm64-v8a,x86_64] [--appbundle]" >&2
      exit 1
      ;;
  esac
  shift
done

export PARABOLA_FDROID=1
[ "$UNSIGNED_MODE" -eq 1 ] && export PARABOLA_UNSIGNED_RELEASE=1
[ "$OFFLINE_MODE" -eq 1 ] && export PARABOLA_OFFLINE=1

if [ "$PLAY_MODE" -eq 1 ] && [ -z "${PARABOLA_ANDROID_ABIS:-}" ]; then
  # Google Play splits per ABI, so including 32-bit ARM costs 64-bit devices
  # nothing while keeping older/budget phones (armeabi-v7a) installable.
  # arm64-v8a covers modern phones, x86_64 covers Chromebooks.
  export PARABOLA_ANDROID_ABIS="arm64-v8a,armeabi-v7a,x86_64"
  TARGET_PLATFORMS="android-arm64,android-arm,android-x64"
fi

export PARABOLA_EPHE_PROFILE="$EPHE_PROFILE"
# Gradle embeds core/LaminarOne/ephe/ephe_blob.bin as assets/ephe_blob.ephe.
# Provision it from the verified release shards on a clean checkout.
echo "==> Ensuring the ephemeris blob (profile: $EPHE_PROFILE)..."
"$ROOT_DIR/scripts/ensure_ephemeris_blob.sh" --profile "$EPHE_PROFILE"
echo "==> Building Android release ($GRADLE_TASK, pure-FOSS fdroid=$FDROID_MODE, unsigned=$UNSIGNED_MODE, offline=$OFFLINE_MODE) with ephemeris profile: $PARABOLA_EPHE_PROFILE"

"$ROOT_DIR/scripts/build_android_jni.sh"
export PARABOLA_SKIP_RUST_JNI=1

SDK_ROOT="$(resolve_android_sdk_root)"
NDK_HOME="$(resolve_android_ndk_home "$SDK_ROOT")"
NDK_REV=""
[ -f "$NDK_HOME/source.properties" ] && NDK_REV="$(sed -n 's/^Pkg\.Revision = //p' "$NDK_HOME/source.properties" | head -n 1)"
NDK_REV="${NDK_REV:-30.0.16248370}"

found_java=""
for jcand in "${JAVA_HOME_OVERRIDE:-}" "${JAVA_HOME:-}" \
             "${ROOT_DIR:-}/../Android Studio.app/Contents/jbr/Contents/Home" \
             "/Volumes/portabledev/Android Studio.app/Contents/jbr/Contents/Home" \
             "/var/lib/snapd/snap/android-studio/current/jbr" \
             "/usr/lib/jvm/java-21-openjdk"; do
  if [ -n "$jcand" ] && [ -x "$jcand/bin/java" ] && [ -x "$jcand/bin/javac" ]; then
    found_java="$jcand"; break
  fi
done
if [ -n "$found_java" ]; then export JAVA_HOME="$found_java"; else unset JAVA_HOME; fi

GRADLE_EXTRA_ARGS=("-PparabolaFdroid=true")
[ "$GRADLE_TASK" = "assembleRelease" ] && GRADLE_EXTRA_ARGS+=("-Psplit-per-abi=true")
[ "$UNSIGNED_MODE" -eq 1 ] && GRADLE_EXTRA_ARGS+=("-PparabolaUnsignedRelease=true")
[ "$OFFLINE_MODE" -eq 1 ] && GRADLE_EXTRA_ARGS+=("--offline")
# --version-code wins; otherwise the commit count (see parabola_build_number).
export PARABOLA_BUILD_NUMBER="${VERSION_CODE_OVERRIDE:-$(parabola_build_number)}"
GRADLE_EXTRA_ARGS+=("-PparabolaVersionCode=$PARABOLA_BUILD_NUMBER" "-PparabolaVersionName=$(parabola_version_name)")
VERSION_TAG="$(parabola_version_tag)"
echo "==> PARABOLA $(parabola_version_name) build $PARABOLA_BUILD_NUMBER ($(parabola_git_sha))"

# Store edition: forward PARABOLA_EDITION and the ad unit ids to Dart.
while IFS= read -r _edition_arg; do
  [ -n "$_edition_arg" ] && GRADLE_EXTRA_ARGS+=("$_edition_arg")
done < <(parabola_edition_gradle_args)

# Prevent -Xmx18g in gradle.properties from exhausting memory on low-RAM CI / F-Droid VMs.
if [ -n "${PARABOLA_GRADLE_JVMARGS:-}" ]; then
  GRADLE_EXTRA_ARGS+=("-Dorg.gradle.jvmargs=$PARABOLA_GRADLE_JVMARGS")
elif [ -r /proc/meminfo ]; then
  mem_kb="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
  if [ "${mem_kb:-0}" -gt 0 ] && [ "$mem_kb" -lt 20971520 ]; then
    GRADLE_EXTRA_ARGS+=("-Dorg.gradle.jvmargs=-Xmx4g -XX:+UseParallelGC -Dfile.encoding=UTF-8")
    if [ "${CI:-}" = "true" ] || [ "${CI:-}" = "1" ]; then
      GRADLE_EXTRA_ARGS+=("--no-daemon")
    fi
  fi
fi

# Gradle alone reuses whatever GeneratedPluginRegistrant the last `pub get`/debug run wrote, which
# registers dev-only plugins (integration_test) that release builds exclude, so javac fails.
FLUTTER_CONFIG_ARGS=(--config-only --release)
{ [ "$OFFLINE_MODE" -eq 1 ] || [ "$RUN_PUB_GET" -eq 0 ]; } && FLUTTER_CONFIG_ARGS+=(--no-pub)
(cd "$ROOT_DIR/flutter_ui" && flutter build apk "${FLUTTER_CONFIG_ARGS[@]}")

cd "$ROOT_DIR/flutter_ui/android"
rm -f "$ROOT_DIR"/flutter_ui/build/app/outputs/flutter-apk/app-*-release*.apk \
      "$ROOT_DIR"/flutter_ui/build/app/outputs/apk/release/app-*-release*.apk

./gradlew "$GRADLE_TASK" \
  -Ptree-shake-icons=true \
  -Ptarget-platform="$TARGET_PLATFORMS" \
  -Pflutter.androidSdkRoot="$SDK_ROOT" \
  -Pflutter.installedNdkVersions="$NDK_REV" \
  ${GRADLE_EXTRA_ARGS[@]+"${GRADLE_EXTRA_ARGS[@]}"}

# A release without the DE441 blob silently falls back to the analytic theory.
require_ephemeris() {
  # No grep -q: an early exit SIGPIPEs unzip, and pipefail turns a match into a failure.
  if ! unzip -l "$1" 2>/dev/null | grep -E '(assets|base/assets)/ephe_blob\.ephe$' >/dev/null; then
    echo "ERROR: $1 does not contain assets/ephe_blob.ephe (DE441 ephemeris)" >&2
    exit 1
  fi
}

copy_split_apks() {
  local out_dir="$1" prefix="$2" suffix="$3"
  local csv="${PARABOLA_ANDROID_ABIS:-armeabi-v7a,arm64-v8a,x86_64}" _raw abi cand
  IFS=',' read -r -a _copy_abis <<< "$csv"
  for _raw in "${_copy_abis[@]}"; do
    abi="${_raw//[[:space:]]/}"
    [ -n "$abi" ] || continue
    for cand in \
      "$ROOT_DIR/flutter_ui/build/app/outputs/apk/release/app-${abi}-release-unsigned.apk" \
      "$ROOT_DIR/flutter_ui/build/app/outputs/apk/release/app-${abi}-release.apk" \
      "$ROOT_DIR/flutter_ui/build/app/outputs/flutter-apk/app-${abi}-release-unsigned.apk" \
      "$ROOT_DIR/flutter_ui/build/app/outputs/flutter-apk/app-${abi}-release.apk"; do
      if [ -f "$cand" ]; then
        require_ephemeris "$cand"
        cp -f "$cand" "$out_dir/${prefix}${abi}-${VERSION_TAG}${suffix}.apk"
        break
      fi
    done
  done
}

if [ "$PLAY_MODE" -eq 1 ]; then
  PLAY_DIST="$ROOT_DIR/dist/play"
  mkdir -p "$PLAY_DIST"
  rm -f "$PLAY_DIST"/*.aab "$PLAY_DIST/SHA256SUMS.txt"
  AAB_SRC="$(find "$ROOT_DIR/flutter_ui/build/app/outputs/bundle/release" -maxdepth 1 -name '*.aab' | head -n 1 || true)"
  if [ -z "$AAB_SRC" ] || [ ! -f "$AAB_SRC" ]; then
    echo "ERROR: no .aab produced by bundleRelease; cannot stage the Play artifact" >&2
    exit 1
  fi
  require_ephemeris "$AAB_SRC"
  cp -f "$AAB_SRC" "$PLAY_DIST/PARABOLA-play-${VERSION_TAG}-release.aab"
  (cd "$PLAY_DIST" && write_sha256_file . "SHA256SUMS.txt" ./*.aab)
  echo "==> Play (phones + Chromebooks) AAB staged in $PLAY_DIST:"
  ls -lh "$PLAY_DIST"/*
elif [ "$FDROID_MODE" -eq 1 ]; then
  FDROID_DIST="$ROOT_DIR/dist/fdroid"
  mkdir -p "$FDROID_DIST"
  rm -f "$FDROID_DIST"/*.apk "$FDROID_DIST/SHA256SUMS.txt"
  copy_split_apks "$FDROID_DIST" "science.deptoftheunseen.parabola-fdroid-" "-release"
  (cd "$FDROID_DIST" && write_sha256_file . "SHA256SUMS.txt" ./*.apk)
  echo "==> Built F-Droid GMS-free release APKs in $FDROID_DIST:"
  ls -lh "$FDROID_DIST"/*.apk "$FDROID_DIST/SHA256SUMS.txt" 2>/dev/null || true
elif [ "$UNSIGNED_MODE" -eq 0 ]; then
  SIGNED_DIST="$ROOT_DIR/dist/android-signed"
  mkdir -p "$SIGNED_DIST"
  if [ "$GRADLE_TASK" = "bundleRelease" ]; then
    rm -f "$SIGNED_DIST"/*.aab
    AAB_SRC="$(find "$ROOT_DIR/flutter_ui/build/app/outputs/bundle/release" -maxdepth 1 -name '*.aab' | head -n 1 || true)"
    [ -n "$AAB_SRC" ] && [ -f "$AAB_SRC" ] && cp -f "$AAB_SRC" "$SIGNED_DIST/PARABOLA-android-${VERSION_TAG}-release-signed.aab"
  else
    rm -f "$SIGNED_DIST"/*.apk
    copy_split_apks "$SIGNED_DIST" "PARABOLA-android-" "-signed"
  fi
  (cd "$SIGNED_DIST" && write_sha256_file . "SHA256SUMS.txt" ./*.apk ./*.aab)
  echo "==> Built signed Android release artifacts in $SIGNED_DIST:"
  ls -lh "$SIGNED_DIST"/* 2>/dev/null || true
else
  echo "==> Built Android release artifacts:"
  ls -lh "$ROOT_DIR"/flutter_ui/build/app/outputs/flutter-apk/*.apk 2>/dev/null || true
  ls -lh "$ROOT_DIR"/flutter_ui/build/app/outputs/apk/release/*.apk 2>/dev/null || true
  ls -lh "$ROOT_DIR"/flutter_ui/build/app/outputs/bundle/release/*.aab 2>/dev/null || true
fi
