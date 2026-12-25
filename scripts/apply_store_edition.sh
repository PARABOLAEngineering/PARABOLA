#!/usr/bin/env bash
# Assemble (or roll back) the store edition on top of the pure-FOSS tree.
#
# The default checkout stays F-Droid-clean: no advertising SDK in pubspec, no
# GADApplicationIdentifier, no AdMob dependency. This script applies the
# publisher overlay in `editions/store/` to the *working tree only*, then
# `--restore` puts it back. Nothing is committed.
#
#   ./scripts/apply_store_edition.sh                 # apply + pub get
#   ./scripts/apply_store_edition.sh --house-only    # no mobile app ids
#   ./scripts/apply_store_edition.sh --restore
#   ./scripts/apply_store_edition.sh --desktop       # Windows/macOS: Flutter Ads
#
# Environment:
#   PARABOLA_ADMOB_ANDROID_APP_ID   ca-app-pub-…~…   manifest metadata
#   PARABOLA_ADMOB_IOS_APP_ID       ca-app-pub-…~…   Info.plist key
#   PARABOLA_ADMOB_VERSION          pub constraint (default ^8.0.0)
#   PARABOLA_FLUTTERADS_VERSION     pub constraint for --desktop (default ^2.1.0)
#
# --desktop swaps AdMob for flutter_ads_sdk (Voyant Networks), which runs on
# Windows and macOS. It is a separate overlay so phone builds never carry its
# media_kit/libmpv payload. Build defines: PARABOLA_FLUTTERADS_ACCOUNT_ID,
# PARABOLA_FLUTTERADS_APP_ID, PARABOLA_FLUTTERADS_API_KEY,
# PARABOLA_FLUTTERADS_SDK_SECRET (any empty → house card, SDK never started).
#
# Build-time defines (exported by the platform scripts when PARABOLA_EDITION=store):
#   PARABOLA_EDITION, PARABOLA_ADMOB_ANDROID_UNIT, PARABOLA_ADMOB_IOS_UNIT
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
STORE_DIR="$ROOT_DIR/editions/store"
BACKUP_DIR="$STORE_DIR/.backup"
STATE_FILE="$STORE_DIR/.applied"
PUBSPEC="$ROOT_DIR/flutter_ui/pubspec.yaml"
PROVIDER="$ROOT_DIR/flutter_ui/lib/monetization/ad_provider_edition.dart"
MANIFEST="$ROOT_DIR/flutter_ui/android/app/src/main/AndroidManifest.xml"
PLIST="$ROOT_DIR/flutter_ui/ios/Runner/Info.plist"
PRIVACY_IOS="$ROOT_DIR/flutter_ui/ios/Runner/PrivacyInfo.xcprivacy"
PRIVACY_MACOS="$ROOT_DIR/flutter_ui/macos/Runner/PrivacyInfo.xcprivacy"

MODE="apply"
PUB_GET=1
HOUSE_ONLY=0
DESKTOP=0

while [ $# -gt 0 ]; do
  case "$1" in
    --restore) MODE="restore" ;;
    --apply) MODE="apply" ;;
    --no-pub-get) PUB_GET=0 ;;
    --house-only) HOUSE_ONLY=1 ;;
    --desktop) DESKTOP=1 ;;
    *)
      echo "Usage: $0 [--apply|--restore] [--no-pub-get] [--house-only] [--desktop]" >&2
      exit 1
      ;;
  esac
  shift
done

TRACKED=(
  flutter_ui/pubspec.yaml
  flutter_ui/pubspec.lock
  flutter_ui/lib/monetization/ad_provider_edition.dart
  flutter_ui/android/app/src/main/AndroidManifest.xml
  flutter_ui/ios/Runner/Info.plist
  flutter_ui/ios/Runner/PrivacyInfo.xcprivacy
  flutter_ui/macos/Runner/PrivacyInfo.xcprivacy
  # Wear OS Data Layer (phone sender + watch receiver); docs/WATCH_INTEGRATIONS.md.
  flutter_ui/android/app/build.gradle.kts
  flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/WatchSync.kt
  flutter_ui/android/wear/build.gradle.kts
  flutter_ui/android/wear/src/main/AndroidManifest.xml
  flutter_ui/android/wear/src/main/kotlin/science/deptoftheunseen/parabola/wear/PhoneTransportDefault.kt
)
WEAR_LISTENER=flutter_ui/android/wear/src/main/kotlin/science/deptoftheunseen/parabola/wear/ParabolaDataListenerService.kt
PHONE_LISTENER=flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/ParabolaPhoneListenerService.kt

run_pub_get() {
  [ "$PUB_GET" -eq 1 ] || return 0
  ( cd "$ROOT_DIR/flutter_ui" && flutter pub get )
}

restore() {
  if [ ! -f "$STATE_FILE" ]; then
    echo "==> Store overlay is not applied; nothing to restore."
    return 0
  fi
  while IFS= read -r rel; do
    [ -n "$rel" ] || continue
    if [ -f "$BACKUP_DIR/$rel" ]; then
      cp -f "$BACKUP_DIR/$rel" "$ROOT_DIR/$rel"
    else
      rm -f "$ROOT_DIR/$rel"
    fi
  done < "$STATE_FILE"
  rm -rf "$BACKUP_DIR" "$STATE_FILE"
  echo "==> Store overlay removed; tree is pure-FOSS again."
  run_pub_get
}

# Phone and watch talk over the Wearable Data Layer (Play Services) in the
# store edition only; the FOSS tree ships a no-op WatchSync and no receiver.
apply_wear_data_layer() {
  local gms='com.google.android.gms:play-services-wearable:20.0.1'
  cp -f "$STORE_DIR/android/WatchSync.kt" \
    "$ROOT_DIR/flutter_ui/android/app/src/main/kotlin/science/deptoftheunseen/parabola/WatchSync.kt"
  cp -f "$STORE_DIR/wear/ParabolaDataListenerService.kt" "$ROOT_DIR/$WEAR_LISTENER"
  cp -f "$STORE_DIR/wear/PhoneTransportDefault.kt" \
    "$ROOT_DIR/flutter_ui/android/wear/src/main/kotlin/science/deptoftheunseen/parabola/wear/PhoneTransportDefault.kt"
  cp -f "$STORE_DIR/android/ParabolaPhoneListenerService.kt" "$ROOT_DIR/$PHONE_LISTENER"
  # New files have no backup, so --restore deletes them.
  printf '%s\n' "$WEAR_LISTENER" "$PHONE_LISTENER" >> "$STATE_FILE"
  local module
  for module in app wear; do
    printf '\n// Store edition only (apply_store_edition.sh).\ndependencies { implementation("%s") }\n' "$gms" \
      >> "$ROOT_DIR/flutter_ui/android/$module/build.gradle.kts"
  done
  printf 'dependencies { implementation("androidx.wear:wear-remote-interactions:1.2.0") }\n' \
    >> "$ROOT_DIR/flutter_ui/android/wear/build.gradle.kts"
  python3 - "$ROOT_DIR/flutter_ui/android/wear/src/main/AndroidManifest.xml" "$MANIFEST" <<'PY'
import pathlib, sys
def add_service(path, name, action, path_prefix, comment):
    p = pathlib.Path(path)
    text = p.read_text()
    if name in text:
        return
    service = f"""        <!-- Store edition only: {comment} -->
        <service
            android:name=".{name}"
            android:exported="true">
            <intent-filter>
                <action android:name="com.google.android.gms.wearable.{action}" />
                <data android:scheme="wear" android:host="*" android:pathPrefix="{path_prefix}" />
            </intent-filter>
        </service>
    </application>"""
    if text.count("    </application>") != 1:
        raise SystemExit(f"{path}: application tag shape changed")
    p.write_text(text.replace("    </application>", service, 1))
add_service(sys.argv[1], "ParabolaDataListenerService", "DATA_CHANGED", "/parabola/watch",
            "the phone's snapshot over the Wearable Data Layer.")
add_service(sys.argv[2], "ParabolaPhoneListenerService", "MESSAGE_RECEIVED", "/parabola/cmd",
            "commands from the paired Wear OS watch.")
PY
  echo "==> Wear OS Data Layer added (phone sender + watch receiver)."
}

apply_overlay() {
  local dirty
  dirty="$(git -C "$ROOT_DIR" status --porcelain -- "${TRACKED[@]}" || true)"
  if [ -n "$dirty" ]; then
    echo "ERROR: uncommitted changes in files this overlay rewrites:" >&2
    printf '%s\n' "$dirty" >&2
    echo "Commit or stash them first." >&2
    exit 1
  fi
  if [ -f "$STATE_FILE" ]; then
    echo "ERROR: store overlay already applied. Run --restore first." >&2
    exit 1
  fi

  mkdir -p "$BACKUP_DIR"
  : > "$STATE_FILE"
  local rel
  for rel in "${TRACKED[@]}"; do
    mkdir -p "$BACKUP_DIR/$(dirname "$rel")"
    cp -f "$ROOT_DIR/$rel" "$BACKUP_DIR/$rel"
    printf '%s\n' "$rel" >> "$STATE_FILE"
  done

  if [ "$DESKTOP" -eq 1 ]; then
    cp -f "$STORE_DIR/dart/ad_provider_edition_desktop.dart" "$PROVIDER"
  else
    cp -f "$STORE_DIR/dart/ad_provider_edition.dart" "$PROVIDER"
    apply_wear_data_layer
  fi

  PARABOLA_ADMOB_ANDROID_APP_ID="${PARABOLA_ADMOB_ANDROID_APP_ID:-}" \
  PARABOLA_ADMOB_IOS_APP_ID="${PARABOLA_ADMOB_IOS_APP_ID:-}" \
  PARABOLA_ADMOB_VERSION="${PARABOLA_ADMOB_VERSION:-^8.0.0}" \
  PARABOLA_STORE_HOUSE_ONLY="$HOUSE_ONLY" \
  PARABOLA_STORE_DESKTOP="$DESKTOP" \
  PARABOLA_FLUTTERADS_VERSION="${PARABOLA_FLUTTERADS_VERSION:-^2.1.0}" \
  python3 - "$PUBSPEC" "$MANIFEST" "$PLIST" "$PRIVACY_IOS" "$PRIVACY_MACOS" <<'PY'
import os
import pathlib
import sys

pubspec, manifest, plist, privacy_ios, privacy_macos = (
    pathlib.Path(p) for p in sys.argv[1:]
)
version = os.environ.get("PARABOLA_ADMOB_VERSION", "^8.0.0")
android_app_id = os.environ.get("PARABOLA_ADMOB_ANDROID_APP_ID", "").strip()
ios_app_id = os.environ.get("PARABOLA_ADMOB_IOS_APP_ID", "").strip()
house_only = os.environ.get("PARABOLA_STORE_HOUSE_ONLY") == "1"
desktop = os.environ.get("PARABOLA_STORE_DESKTOP") == "1"

if desktop:
    import plistlib

    text = pubspec.read_text()
    if "flutter_ads_sdk" not in text:
        marker = "dependencies:\n"
        if marker not in text:
            raise SystemExit("pubspec.yaml has no dependencies: block")
        version_fa = os.environ.get("PARABOLA_FLUTTERADS_VERSION", "^2.1.0")
        text = text.replace(
            marker,
            marker
            + "  # Store edition, Windows/macOS only (apply_store_edition.sh --desktop).\n"
            + f"  flutter_ads_sdk: {version_fa}\n",
            1,
        )
        pubspec.write_text(text)
    # Flutter Ads sends an app-scoped random ID, platform and device class; no
    # cross-app tracking, so NSPrivacyTracking stays false.
    if privacy_macos.is_file():
        with privacy_macos.open("rb") as f:
            data = plistlib.load(f)
        data["NSPrivacyCollectedDataTypes"] = [
            {
                "NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeDeviceID",
                "NSPrivacyCollectedDataTypeLinked": False,
                "NSPrivacyCollectedDataTypeTracking": False,
                "NSPrivacyCollectedDataTypePurposes": [
                    "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
                ],
            },
            {
                "NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeAdvertisingData",
                "NSPrivacyCollectedDataTypeLinked": False,
                "NSPrivacyCollectedDataTypeTracking": False,
                "NSPrivacyCollectedDataTypePurposes": [
                    "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
                ],
            },
        ]
        with privacy_macos.open("wb") as f:
            plistlib.dump(data, f, sort_keys=False)
    print("==> Desktop overlay: flutter_ads_sdk added; macOS privacy manifest updated.")
    raise SystemExit(0)

text = pubspec.read_text()
if "google_mobile_ads" not in text:
    marker = "dependencies:\n"
    if marker not in text:
        raise SystemExit("pubspec.yaml has no dependencies: block")
    text = text.replace(
        marker,
        marker
        + "  # Store edition only (scripts/apply_store_edition.sh).\n"
        + f"  google_mobile_ads: {version}\n"
        # Apple requires the ATT prompt when the iOS build declares tracking.
        + "  app_tracking_transparency: ^2.0.7\n",
        1,
    )
    pubspec.write_text(text)

text = manifest.read_text()
if "actions.SEARCH_ACTION" not in text:  # "search PARABOLA for ..." in Google Assistant
    anchor = '                <action android:name="android.intent.action.SEARCH"/>\n'
    if text.count(anchor) != 1:
        raise SystemExit("AndroidManifest.xml search filter shape changed")
    text = text.replace(anchor, anchor + '                <action android:name="com.google.android.gms.actions.SEARCH_ACTION"/>\n', 1)
    manifest.write_text(text)
if "com.google.android.gms.ads.APPLICATION_ID" not in text and android_app_id:
    anchor = 'android:supportsRtl="true">'
    if anchor not in text:
        raise SystemExit("AndroidManifest.xml application tag shape changed")
    meta = (
        "\n        <!-- Store edition only: AdMob application id. -->"
        "\n        <meta-data"
        '\n            android:name="com.google.android.gms.ads.APPLICATION_ID"'
        f'\n            android:value="{android_app_id}" />'
        # Ads are opt-in: no app measurement until the app calls
        # MobileAds.initialize, which happens only after the user says yes.
        "\n        <meta-data"
        '\n            android:name="com.google.android.gms.ads.DELAY_APP_MEASUREMENT_INIT"'
        '\n            android:value="true" />'
    )
    text = text.replace(anchor, anchor + meta, 1)
    manifest.write_text(text)

text = plist.read_text()
if "GADApplicationIdentifier" not in text and ios_app_id:
    node = (
        "\t<key>GADApplicationIdentifier</key>\n"
        f"\t<string>{ios_app_id}</string>\n"
        "\t<key>GADDelayAppMeasurementInit</key>\n"
        "\t<true/>\n"
        "\t<key>NSUserTrackingUsageDescription</key>\n"
        "\t<string>Lets the sponsor placements you turned on be "
        "personalised. If you don't allow it, they are not personalised.</string>\n"
        "\t<key>SKAdNetworkItems</key>\n"
        "\t<array>\n"
        "\t\t<dict><key>SKAdNetworkIdentifier</key>"
        "<string>cstr6suwn9.skadnetwork</string></dict>\n"
        "\t\t<dict><key>SKAdNetworkIdentifier</key>"
        "<string>v9wttpbfk9.skadnetwork</string></dict>\n"
        "\t</array>\n"
    )
    anchor = "</dict>\n</plist>"
    if anchor not in text:
        raise SystemExit("Info.plist shape changed")
    text = text.replace(anchor, node + anchor, 1)
    plist.write_text(text)

if ios_app_id:
    # AdMob performs tracking when inventory is configured. Declare it
    # honestly in the task-based privacy manifests (App Store requirement).
    import plistlib

    ad_domains = [
        "googleads.g.doubleclick.net",
        "googleadservices.com",
        "googlesyndication.com",
        "google.com",
    ]
    collected = [
        {
            "NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeDeviceID",
            "NSPrivacyCollectedDataTypeLinked": False,
            "NSPrivacyCollectedDataTypeTracking": True,
            "NSPrivacyCollectedDataTypePurposes": [
                "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
                "NSPrivacyCollectedDataTypePurposeAnalytics",
            ],
        },
        {
            "NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeAdvertisingData",
            "NSPrivacyCollectedDataTypeLinked": False,
            "NSPrivacyCollectedDataTypeTracking": True,
            "NSPrivacyCollectedDataTypePurposes": [
                "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
            ],
        },
        {
            "NSPrivacyCollectedDataType": "NSPrivacyCollectedDataTypeCoarseLocation",
            "NSPrivacyCollectedDataTypeLinked": False,
            "NSPrivacyCollectedDataTypeTracking": True,
            "NSPrivacyCollectedDataTypePurposes": [
                "NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising",
            ],
        },
    ]
    # AdMob runs only on iOS here; macOS uses the desktop overlay's SDK,
    # which does no cross-app tracking, so its manifest must not claim it.
    for manifest_path in (privacy_ios,):
        if not manifest_path.is_file():
            continue
        with manifest_path.open("rb") as f:
            data = plistlib.load(f)
        data["NSPrivacyTracking"] = True
        data["NSPrivacyTrackingDomains"] = ad_domains
        data["NSPrivacyCollectedDataTypes"] = collected
        with manifest_path.open("wb") as f:
            plistlib.dump(data, f, sort_keys=False)
    print("==> Privacy manifests declare AdMob tracking.")

if not android_app_id and not house_only:
    print("WARNING: PARABOLA_ADMOB_ANDROID_APP_ID empty; mobile AdMob stays off.")
if not ios_app_id and not house_only:
    print("WARNING: PARABOLA_ADMOB_IOS_APP_ID empty; iOS AdMob stays off.")
PY

  echo "==> Store overlay applied."
  echo "    Build with PARABOLA_EDITION=store plus the platform unit ids, e.g.:"
  echo "      PARABOLA_EDITION=store PARABOLA_ADMOB_ANDROID_UNIT=ca-app-pub-… \\"
  echo "        ./scripts/build_android_apk.sh --play"
  run_pub_get
}

case "$MODE" in
  restore) restore ;;
  apply) apply_overlay ;;
esac
