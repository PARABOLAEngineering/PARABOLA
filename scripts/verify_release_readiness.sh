#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APK_PATH=""
WITH_PARITY=0
EXPECTED_VERSION="1.0.0"

while [ $# -gt 0 ]; do
  case "$1" in
    --apk)
      shift
      [ $# -gt 0 ] || { echo "ERROR: --apk requires a file path" >&2; exit 1; }
      APK_PATH="$1"
      ;;
    --with-parity)
      WITH_PARITY=1
      ;;
    *)
      echo "Usage: $0 [--apk path/to/fdroid-release.apk] [--with-parity]" >&2
      exit 1
      ;;
  esac
  shift
done

if [ -z "$APK_PATH" ]; then
  for _apk in "$ROOT_DIR"/dist/fdroid/science.deptoftheunseen.parabola-fdroid-arm64-v8a-*-release.apk; do
    [ -f "$_apk" ] && APK_PATH="$_apk"
  done
fi

FAILS=0
pass() { printf '  [PASS] %s\n' "$1"; }
fail() { printf '  [FAIL] %s\n' "$1" >&2; FAILS=$((FAILS + 1)); }
check_ok() { local p="$1" f="$2"; shift 2; if "$@"; then pass "$p"; else fail "$f"; fi; }
check_grep() { local o="$1" pat="$2" p="$3" f="$4"; shift 4; check_ok "$p" "$f" grep -q "$o" -- "$pat" "$@"; }
check_no_grep() { local o="$1" pat="$2" p="$3" f="$4"; shift 4; if grep -q "$o" -- "$pat" "$@"; then fail "$f"; else pass "$p"; fi; }
quiet_diff() { diff -q "$@" >/dev/null 2>&1; }

cd "$ROOT_DIR"

echo "==> 1. Version alignment ($EXPECTED_VERSION)"
for check_desc in \
  "Cargo.toml|^version = \"$EXPECTED_VERSION\"\$" \
  "apheliond/Cargo.toml|^version = \"$EXPECTED_VERSION\"\$" \
  "flutter_ui/pubspec.yaml|^version: $EXPECTED_VERSION\\+1\$" \
  "snap/snapcraft.yaml|^version: '$EXPECTED_VERSION'\$" \
  "packaging/linux/science.deptoftheunseen.parabola.metainfo.xml|<release version=\"$EXPECTED_VERSION\""
do
  file="${check_desc%%|*}"
  pat="${check_desc#*|}"
  check_grep -E "$pat" "$file matches $EXPECTED_VERSION" "$file does not match expected version pattern ($pat)" "$file"
done

echo "==> 2. Pure-FOSS default tree, zero ads & signing guard"
check_ok "Redundant scripts/flavors directory eliminated" "scripts/flavors still exists" test ! -d scripts/flavors
check_ok "Flavor switcher script eliminated" "scripts/configure_flavor.sh still exists" test ! -e scripts/configure_flavor.sh
check_ok "Ad service Dart module eliminated" "flutter_ui/lib/services/ad_service.dart still exists" test ! -e flutter_ui/lib/services/ad_service.dart
check_ok "Ad banner Dart widget eliminated" "flutter_ui/lib/widgets/parabola_ad_banner.dart still exists" test ! -e flutter_ui/lib/widgets/parabola_ad_banner.dart
check_ok "GMA adapter Dart stub eliminated" "flutter_ui/lib/services/gma_adapter.dart still exists" test ! -e flutter_ui/lib/services/gma_adapter.dart
check_ok "Android store share target eliminated" "AndroidShareTarget.kt still exists" test ! -e flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/AndroidShareTarget.kt

LIVE_PUBSPEC="flutter_ui/pubspec.yaml"
LIVE_MANIFEST="flutter_ui/android/app/src/main/AndroidManifest.xml"

check_no_grep -F "google_mobile_ads" "Default flutter_ui/pubspec.yaml is pure-FOSS (omits google_mobile_ads)" "Default flutter_ui/pubspec.yaml must not contain google_mobile_ads" "$LIVE_PUBSPEC"
check_no_grep -rnF "google_mobile_ads" "Source and CI trees contain zero google_mobile_ads references" "google_mobile_ads reference found" flutter_ui/lib src crates apheliond .github
check_no_grep -F "flutter_ads_sdk" "Default flutter_ui/pubspec.yaml omits flutter_ads_sdk (desktop store overlay only)" "Default flutter_ui/pubspec.yaml must not contain flutter_ads_sdk" "$LIVE_PUBSPEC"
check_no_grep -rnF "flutter_ads_sdk" "Source and CI trees contain zero flutter_ads_sdk references" "flutter_ads_sdk reference found" flutter_ui/lib src crates apheliond .github

for required_asset in "assets/knowledge/nasa/" "assets/knowledge/sabian/" "assets/ebooks/" "assets/images/parabola_logo.png"; do
  check_grep -F "$required_asset" "flutter_ui/pubspec.yaml includes $required_asset" "flutter_ui/pubspec.yaml is missing $required_asset" "$LIVE_PUBSPEC"
done

check_grep -F "CHANGE_WIFI_MULTICAST_STATE" "AndroidManifest.xml preserves CHANGE_WIFI_MULTICAST_STATE" "AndroidManifest.xml is missing CHANGE_WIFI_MULTICAST_STATE" "$LIVE_MANIFEST"

if python3 -c 'import sys, xml.etree.ElementTree as ET; ET.parse(sys.argv[1])' "$LIVE_MANIFEST"; then
  pass "AndroidManifest.xml is well-formed XML"
else
  fail "AndroidManifest.xml is not well-formed XML"
fi

for forbidden in "com.google.android.gms" "admobAppId" "com.google.android.apps.messaging" "SHARE_NEARBY"; do
  check_no_grep -F "$forbidden" "Default Android tree excludes $forbidden" "Default Android files contain forbidden proprietary reference: $forbidden" "$LIVE_MANIFEST"
done

for required_mime in "application/epub+zip" "application/pdf" "text/html"; do
  check_grep -F "$required_mime" "AndroidManifest.xml preserves <queries> for $required_mime" "AndroidManifest.xml is missing <queries> for $required_mime" "$LIVE_MANIFEST"
done

check_no_grep -F "com.google.android.apps.messaging" "MainActivity.kt contains zero hardcoded Google Messages package" "MainActivity.kt contains forbidden Google Messages package reference" flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/MainActivity.kt
check_no_grep -F 'signingConfigs.getByName("debug")' "build.gradle.kts refuses silent debug-keystore fallback on release builds" "build.gradle.kts must never fall back to debug keystore on release builds" flutter_ui/android/app/build.gradle.kts
check_no_grep -F "ADMOB_IOS_APP_ID" "iOS ParabolaRust.xcconfig omits hardcoded test ADMOB_IOS_APP_ID" "iOS ParabolaRust.xcconfig must not hardcode ADMOB_IOS_APP_ID" flutter_ui/ios/Flutter/ParabolaRust.xcconfig
check_no_grep -F "GADApplicationIdentifier" "iOS Info.plist omits GADApplicationIdentifier in default FOSS tree" "iOS Info.plist must omit GADApplicationIdentifier by default" flutter_ui/ios/Runner/Info.plist

echo "==> 3. Licensing, submodule & Git index hygiene"
if [ ! -e .gitmodules ] && [ -z "$(git ls-files -s | awk '$1=="160000"')" ]; then
  pass "No git submodules (LaminarOne is tracked in-tree; nothing can pull in the AGPL predecessor core)"
else
  fail ".gitmodules or a gitlink exists; LaminarOne must stay tracked in-tree"
fi
if git grep -nIE 'AGPL|Affero' -- . ':!NOTICE' ':!docs/DEPENDENCY_AND_FREEDOM_AUDIT.md' ':!flutter_ui/assets/licenses/' ':!scripts/verify_release_readiness.sh' ':!THIRD_PARTY_NOTICES.md' ':!core/LaminarOne/pack_cleanroom_ephe.py' ':!docs/*_HANDOFF.md' >/dev/null; then
  fail "AGPL/Affero license text found outside the relicensing notes (git grep -nE 'AGPL|Affero')"
else
  pass "No AGPL declarations outside the relicensing notes"
fi
if git ls-files | grep -iE '(^|/)(swe[a-z]*\.(c|h)|sweph\.h|sefstars\.txt|seorbel\.txt|seleapsec\.txt|[^/]*\.se1)$' >/dev/null; then
  fail "legacy ephemeris source or data file is tracked"
else
  pass "No legacy ephemeris source or data files tracked"
fi
if python3 scripts/gen_third_party_licenses.py --check; then
  pass "flutter_ui/assets/licenses/ (LICENSE, NOTICE, third-party licenses) is current"
else
  fail "Bundled license texts are stale; run scripts/gen_third_party_licenses.py"
fi

if git ls-files | grep -E '^core/LaminarOne$|^PARABOLA_VAULT/|^RE_charts/|^rules\.txt$|^reed_marin_|^ty_|key\.properties$|-signing\.properties$|\.(jks|keystore|p12)$|\.cloud_credentials\.json$' >/dev/null; then
  fail "git ls-files still tracks personal Vault, scratch, or keystore files!"
else
  pass "git ls-files contains zero personal Vault, scratch, or keystore files"
fi

check_no_grep -E '^org\.gradle\.java\.home=.*(/var/lib/snapd|/home/)' "flutter_ui/android/gradle.properties has no hardcoded local JDK path" "flutter_ui/android/gradle.properties hardcodes a machine-specific org.gradle.java.home path!" flutter_ui/android/gradle.properties

echo "==> 4. Android Network Security Config"
NSC_FILE="flutter_ui/android/app/src/main/res/xml/network_security_config.xml"
if grep -q 'cleartextTrafficPermitted="false"' "$NSC_FILE" && \
   grep -q '<domain includeSubdomains="false">127.0.0.1</domain>' "$NSC_FILE"; then
  pass "network_security_config.xml disables global cleartext HTTP and scopes cleartext to loopback"
else
  fail "network_security_config.xml does not enforce cleartextTrafficPermitted=\"false\""
fi

echo "==> 5. Fastlane store metadata"
SHORT_DESC_LEN="$(wc -m < fastlane/metadata/android/en-US/short_description.txt)"
# The arm64 APK is versionCode 2000 + the pubspec build number.
BUILD_N="$(sed -n 's/^version: *[0-9.]*+\([0-9][0-9]*\).*/\1/p' flutter_ui/pubspec.yaml | head -n 1)"
CHANGELOG_FILE="fastlane/metadata/android/en-US/changelogs/$((2000 + ${BUILD_N:-0})).txt"
CHANGELOG_LEN="$(wc -m < "$CHANGELOG_FILE" 2>/dev/null || echo 0)"
check_ok "fastlane short_description.txt length OK ($SHORT_DESC_LEN <= 80 chars)" "fastlane short_description.txt length out of bounds ($SHORT_DESC_LEN)" test "$SHORT_DESC_LEN" -le 80 -a "$SHORT_DESC_LEN" -gt 10
check_ok "$CHANGELOG_FILE length OK ($CHANGELOG_LEN <= 500 chars)" "$CHANGELOG_FILE missing or not 11-500 chars ($CHANGELOG_LEN)" test "$CHANGELOG_LEN" -le 500 -a "$CHANGELOG_LEN" -gt 10
if file fastlane/metadata/android/en-US/images/icon.png | grep '512 x 512' >/dev/null; then
  pass "fastlane icon.png is 512x512 PNG"
else
  fail "fastlane icon.png is not 512x512 PNG"
fi
if file fastlane/metadata/android/en-US/images/featureGraphic.png | grep '1024 x 500' >/dev/null; then
  pass "fastlane featureGraphic.png is 1024x500 (Play listing)"
else
  fail "fastlane featureGraphic.png is missing or not 1024x500"
fi

if [ -n "$APK_PATH" ]; then
  echo "==> 6. Auditing built F-Droid APK: $APK_PATH"
  if [ ! -f "$APK_PATH" ]; then
    fail "APK file not found: $APK_PATH"
  else
    AAPT2_BIN="$(command -v aapt2 || true)"
    if [ -z "$AAPT2_BIN" ]; then
      SDK_GUESS="${ANDROID_SDK_ROOT:-${ANDROID_HOME:-${HOME:-/tmp}/Android/Sdk}}"
      if sort -V </dev/null >/dev/null 2>&1; then SORT_VER=sort; else SORT_VER="sort -t. -k1,1n -k2,2n -k3,3n"; fi
      AAPT2_BIN="$(find "$SDK_GUESS/build-tools" -maxdepth 2 -name aapt2 2>/dev/null | $SORT_VER | tail -n 1 || true)"
    fi

    if [ -n "$AAPT2_BIN" ] && [ -x "$AAPT2_BIN" ]; then
      BADGING="$("$AAPT2_BIN" dump badging "$APK_PATH")"
      if echo "$BADGING" | grep "package: name='science.deptoftheunseen.parabola'" >/dev/null && \
         echo "$BADGING" | grep "versionName='$EXPECTED_VERSION'" >/dev/null; then
        pass "aapt2 badging confirms science.deptoftheunseen.parabola v$EXPECTED_VERSION"
      else
        fail "aapt2 badging mismatch in $APK_PATH"
      fi

      MANIFEST_XML="$("$AAPT2_BIN" dump xmltree --file AndroidManifest.xml "$APK_PATH")"
      if echo "$MANIFEST_XML" | grep -E 'com\.google\.android\.gms|google_mobile_ads|admob|com\.google\.android\.apps\.messaging' >/dev/null; then
        fail "APK AndroidManifest.xml still references Google Play / AdMob / Google Messages!"
      else
        pass "APK AndroidManifest.xml is 100% free of GMS/AdMob/Google Messages"
      fi
    else
      fail "aapt2 binary not found for APK manifest audit"
    fi

    APK_CONTENTS="$(unzip -Z1 "$APK_PATH")"
    if echo "$APK_CONTENTS" | grep -E '^lib/(arm64-v8a|armeabi-v7a|x86_64)/libparabola\.so$' >/dev/null; then
      pass "APK bundles native libparabola.so"
    else
      fail "APK missing native libparabola.so"
    fi
    if echo "$APK_CONTENTS" | grep -i 'PARABOLA_VAULT' >/dev/null; then
      fail "APK contains PARABOLA_VAULT personal files!"
    else
      pass "APK contains zero PARABOLA_VAULT files (clean empty Vault on first run)"
    fi

    NASA_COUNT="$(echo "$APK_CONTENTS" | grep -cE '^assets/flutter_assets/assets/knowledge/nasa/[^/]+\.jpg$' || true)"
    EPUB_COUNT="$(echo "$APK_CONTENTS" | grep -cE '^assets/flutter_assets/assets/ebooks/[^/]+\.epub$' || true)"
    SABIAN_COUNT="$(echo "$APK_CONTENTS" | grep -cE '^assets/flutter_assets/assets/knowledge/sabian/[^/]+\.jpg$' || true)"
    check_ok "APK bundles all 16 NASA JPEG assets" "APK NASA JPEG count is $NASA_COUNT (expected 16)" test "$NASA_COUNT" -eq 16
    check_ok "APK bundles all 11 pre-1929 EPUB volumes" "APK EPUB volume count is $EPUB_COUNT (expected 11)" test "$EPUB_COUNT" -eq 11
    if [ "$SABIAN_COUNT" -eq 13 ]; then
      pass "APK bundles all 13 Sabian/Sign JPEG plates"
    else
      printf '  [WARN] APK Sabian/Sign JPEG count is %s (expected 13 — rebuild dist/fdroid/ APK before tagging)\n' "$SABIAN_COUNT"
    fi

    TMP_DEX_DIR="$(mktemp -d)"
    trap 'rm -rf "$TMP_DEX_DIR"' EXIT
    unzip -q -j "$APK_PATH" 'classes*.dex' -d "$TMP_DEX_DIR" || true
    DEX_HITS="$(python3 - "$TMP_DEX_DIR" <<'PY'
import pathlib, sys
forbidden = [b"com.google.android.gms", b"Lcom/google/android/gms", b"google_mobile_ads", b"MobileAds", b"com.google.android.apps.messaging"]
hits = [f"{p.name}:{f.decode()}" for p in sorted(pathlib.Path(sys.argv[1]).glob("*.dex")) for data in [p.read_bytes()] for f in forbidden if f in data]
print("\n".join(hits))
PY
)"
    if [ -n "$DEX_HITS" ]; then
      fail "DEX bytecode scan found forbidden Google/AdMob symbols: $DEX_HITS"
    else
      pass "DEX bytecode scan found zero GMS/AdMob/Google Messages symbols"
    fi
  fi
fi

echo "==> 7. legacy ephemeris parity CI enforcement, multi-platform workflows & documentation"
check_ok "scripts/run_legacy_parity_suite.sh is present and executable" "scripts/run_legacy_parity_suite.sh missing or not executable" test -x "$ROOT_DIR/scripts/run_legacy_parity_suite.sh"

for wf in .github/workflows/ci.yml .github/workflows/release.yml; do
  check_grep -F "run_legacy_parity_suite.sh" "$wf enforces run_legacy_parity_suite.sh" "$wf must run scripts/run_legacy_parity_suite.sh" "$wf"
done

for job in verify-parity-and-tests build-linux-x64 build-android-fdroid build-android-play build-windows-x64 build-macos build-ios publish-github-release publish-snap-store publish-flathub; do
  check_grep -E "^  ${job}:" ".github/workflows/release.yml includes job $job" ".github/workflows/release.yml missing job $job" .github/workflows/release.yml
done

# Clean runners have no ephe_blob.bin and no multi-GB NASA/JPL inputs, so every
# CI build must provision it from the pinned verified shards via the single
# entry point, never by calling pack_ephe.py directly.
for wf in .github/workflows/release.yml .github/workflows/ios_release.yml .github/workflows/windows_release.yml; do
  check_grep -F "ensure_ephemeris_blob.sh" "$wf provisions ephemeris via ensure_ephemeris_blob.sh" "$wf must call scripts/ensure_ephemeris_blob.sh" "$wf"
  check_no_grep -F "pack_ephe.py" "$wf never calls pack_ephe.py directly" "$wf must not call pack_ephe.py directly on clean runners" "$wf"
done
check_no_grep -rnF "pack_ephe.py" "Platform build scripts provision ephemeris via ensure_ephemeris_blob.sh"   "a platform build script calls pack_ephe.py directly instead of ensure_ephemeris_blob.sh"   scripts/build_linux_bundle.sh scripts/build_macos_release.sh scripts/build_ios_release.sh scripts/build_android_apk.sh scripts/build_windows_release.ps1

check_grep -F "-Msix" ".github/workflows/windows_release.yml builds a Microsoft Store MSIX" ".github/workflows/windows_release.yml must build the MSIX artifact" .github/workflows/windows_release.yml
check_grep -F "--notarize" ".github/workflows/release.yml notarizes the macOS app when credentials exist" ".github/workflows/release.yml must wire macOS notarization" .github/workflows/release.yml
check_grep -F "Re-packaged notarized archive" "macOS build re-packs after stapling the ticket" "macOS build must re-pack the zip after stapling" scripts/build_macos_release.sh
check_grep -F "PARABOLA_WINDOWS_PFX_BASE64" ".github/workflows/release.yml signs the MSIX from a secret certificate" ".github/workflows/release.yml must sign the MSIX from a secret certificate" .github/workflows/release.yml
check_ok "Ad overlay assembly script is present and executable" "scripts/apply_store_edition.sh missing or not executable" test -x "$ROOT_DIR/scripts/apply_store_edition.sh"
check_ok "Store edition provider overlay exists" "editions/store/dart/ad_provider_edition.dart missing" test -f "$ROOT_DIR/editions/store/dart/ad_provider_edition.dart"
check_no_grep -F "google_mobile_ads" "Default ad provider seam imports no advertising SDK" "lib/monetization/ad_provider_edition.dart must stay SDK-free" flutter_ui/lib/monetization/ad_provider_edition.dart
check_grep -F "ConsentForm.loadAndShowConsentFormIfRequired" "Store provider runs UMP consent before requesting inventory" "store provider must gate inventory on UMP consent" editions/store/dart/ad_provider_edition.dart
check_grep -F "AdRender.house" "Store provider keeps the house-card fallback" "store provider must keep the house-card fallback" editions/store/dart/ad_provider_edition.dart
check_grep -F "--play" "build_android_apk.sh supports a Play AAB for Chromebooks" "build_android_apk.sh must support --play" scripts/build_android_apk.sh
check_grep -F "xcrun altool" ".github/workflows/ios_release.yml can upload to TestFlight" ".github/workflows/ios_release.yml must wire TestFlight upload" .github/workflows/ios_release.yml
check_ok "docs/RELEASE_READINESS.md documents every platform" "docs/RELEASE_READINESS.md missing" test -f "$ROOT_DIR/docs/RELEASE_READINESS.md"

if grep -qi "untested" README.md && grep -qi "Windows" README.md && grep -qi "macOS" README.md && grep -qi "iOS" README.md; then
  pass "README.md explicitly specifies untested status for Windows/macOS/iOS CI builds"
else
  fail "README.md must explicitly document that Windows/macOS/iOS builds are currently untested"
fi

echo "==> 8. Multi-platform packaging (iOS, Flatpak, Snap), Info.plist XML & 14-symbol FFI parity"

for privacy in flutter_ui/ios/Runner/PrivacyInfo.xcprivacy flutter_ui/macos/Runner/PrivacyInfo.xcprivacy; do
  check_ok "$privacy parses as a plist" "$privacy is missing or invalid" python3 -c 'import plistlib,sys; plistlib.load(open(sys.argv[1],"rb"))' "$privacy"
done
check_grep -F "PrivacyInfo.xcprivacy in Resources" "iOS project embeds the privacy manifest" "iOS project must embed PrivacyInfo.xcprivacy" flutter_ui/ios/Runner.xcodeproj/project.pbxproj
check_grep -F "PrivacyInfo.xcprivacy in Resources" "macOS project embeds the privacy manifest" "macOS project must embed PrivacyInfo.xcprivacy" flutter_ui/macos/Runner.xcodeproj/project.pbxproj
check_ok "All shell scripts pass bash -n syntax check" "bash -n syntax check failed on build/packaging scripts" \
  bash -n scripts/*.sh scripts/lib/*.sh packaging/linux/parabola-launcher.sh

check_ok "Flatpak & Snap manifests exist" "Missing Flatpak or Snap packaging manifest" \
  test -f packaging/flatpak/science.deptoftheunseen.parabola.yml -a -f snap/snapcraft.yaml
check_ok "Linux packaging manifests, desktop entry, AppStream metadata & sandbox flags agree" \
  "scripts/verify_linux_packaging.py failed (run it directly for details)" \
  python3 scripts/verify_linux_packaging.py
check_ok "No tracked file exceeds GitHub's 100 MB repository limit (large data ships as verified release shards)" \
  "a tracked file is over 100 MB; host it as shards with scripts/shard_ephemeris_blob.py instead" \
  python3 -c 'import os, subprocess, sys
files = [f for f in subprocess.run(["git", "ls-files", "-z"], capture_output=True).stdout.split(b"\0") if f]
big = [(f.decode(), os.path.getsize(f)) for f in files if os.path.isfile(f) and os.path.getsize(f) > 100 * 1024 * 1024]
for path, size in big:
    print(f"tracked file too large: {path} ({size} bytes)", file=sys.stderr)
sys.exit(1 if big else 0)'
check_ok "Sharded data hosting round trip passes (split, loopback fetch, per-part and whole-file verification, tamper rejection)" \
  "scripts/test_sharded_fetch.sh failed" \
  scripts/test_sharded_fetch.sh
if command -v desktop-file-validate >/dev/null 2>&1; then
  check_ok "Freedesktop .desktop entry validates" "desktop-file-validate failed" desktop-file-validate packaging/linux/science.deptoftheunseen.parabola.desktop
fi
if command -v appstreamcli >/dev/null 2>&1; then
  check_ok "AppStream metainfo.xml validates" "appstreamcli validate failed" appstreamcli validate --no-net packaging/linux/science.deptoftheunseen.parabola.metainfo.xml
fi

if python3 - "$ROOT_DIR" <<'PY'
import pathlib, plistlib, re, sys
root = pathlib.Path(sys.argv[1])
with (root / "flutter_ui/ios/Runner/Info.plist").open("rb") as f:
    plistlib.load(f)
rust_syms = set(re.findall(r'pub\s+(?:unsafe\s+)?extern\s+"C"\s+fn\s+([a-zA-Z0-9_]+)\s*\(', (root / "src/ffi.rs").read_text()))
if len(rust_syms) != 14:
    raise SystemExit(f"Expected strictly 14 exported C symbols in src/ffi.rs, found {len(rust_syms)}: {sorted(rust_syms)}")
header = (root / "flutter_ui/ios/Runner/parabola_ffi.h").read_text()
xcconfig = (root / "flutter_ui/ios/Flutter/ParabolaRust.xcconfig").read_text()
missing_hdr = sorted(s for s in rust_syms if not re.search(rf'\b{re.escape(s)}\b', header))
missing_xc = sorted(s for s in rust_syms if f"-Wl,-u,_{s}" not in xcconfig)
if missing_hdr or missing_xc:
    print(f"Missing in header: {missing_hdr}; missing in xcconfig: {missing_xc}", file=sys.stderr)
    sys.exit(1)
PY
then
  pass "iOS Info.plist is valid XML and all Rust FFI symbols match parabola_ffi.h & ParabolaRust.xcconfig"
else
  fail "iOS Info.plist validation or 14-symbol FFI header/xcconfig parity check failed"
fi

if git ls-files flutter_ui/ios/Runner/GeneratedPluginRegistrant.m flutter_ui/ios/Runner/GeneratedPluginRegistrant.h | grep . >/dev/null; then
  fail "GeneratedPluginRegistrant.* must stay untracked/gitignored in Git"
else
  pass "GeneratedPluginRegistrant.* is untracked/gitignored"
fi

check_no_grep -E '^\s*webview_flutter(_wkwebview)?:' "flutter_ui/pubspec.yaml does not directly depend on webview_flutter" "flutter_ui/pubspec.yaml directly depends on unused webview_flutter" flutter_ui/pubspec.yaml

if [ -f flutter_ui/ios/Runner/GeneratedPluginRegistrant.m ] && [ -f flutter_ui/pubspec.lock ]; then
  if ! grep -q "webview_flutter_wkwebview" flutter_ui/pubspec.lock && \
     grep -q "webview_flutter_wkwebview" flutter_ui/ios/Runner/GeneratedPluginRegistrant.m; then
    fail "GeneratedPluginRegistrant.m still contains stale webview_flutter_wkwebview reference absent from pubspec.lock"
  else
    pass "GeneratedPluginRegistrant.m matches pubspec.lock plugin graph cleanly"
  fi
fi

for wf in .github/workflows/ci.yml .github/workflows/release.yml .github/workflows/ios_release.yml .github/workflows/windows_release.yml; do
  if [ -f "$wf" ] && grep -q "^jobs:" "$wf"; then
    pass "$wf present and structured cleanly"
  else
    fail "$wf missing or malformed"
  fi
done

echo "==> 9. Lean formal verification suite (formal/)"
check_ok "formal/ Lean project is present and pinned" "formal/lakefile.toml or formal/lean-toolchain missing" \
  test -f formal/lakefile.toml -a -f formal/lean-toolchain -a -f formal/lake-manifest.json
if grep -rnwE 'sorry|admit' formal/ParabolaFormal formal/ParabolaFormal.lean >/dev/null; then
  fail "formal/ contains an unfinished proof (sorry/admit)"
else
  pass "formal/ contains no sorry/admit"
fi
check_ok "Lean models are in sync with the Rust core (formal/scripts/check_data_sync.py)" \
  "formal/scripts/check_data_sync.py reports drift between the Lean models and the Rust core" \
  python3 formal/scripts/check_data_sync.py
if command -v lake >/dev/null 2>&1 && [ "${PARABOLA_CHECK_PROOFS:-0}" = "1" ]; then
  check_ok "All Lean proofs check (formal/scripts/verify.sh)" "formal/scripts/verify.sh failed" \
    ./formal/scripts/verify.sh
fi

if [ "$WITH_PARITY" -eq 1 ]; then
  echo "==> 10. Executing mandatory legacy ephemeris Parity Suite (--with-parity)"
  "$ROOT_DIR/scripts/run_legacy_parity_suite.sh"
  pass "legacy ephemeris Parity Suite passed"
fi

echo
if [ "$FAILS" -eq 0 ]; then
  echo "ALL RELEASE READINESS CHECKS PASSED."
  exit 0
else
  echo "RELEASE READINESS FAILED ($FAILS check(s))." >&2
  exit 1
fi
