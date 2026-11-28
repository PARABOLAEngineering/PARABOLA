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
#
# Environment:
#   PARABOLA_ADMOB_ANDROID_APP_ID   ca-app-pub-…~…   manifest metadata
#   PARABOLA_ADMOB_IOS_APP_ID       ca-app-pub-…~…   Info.plist key
#   PARABOLA_ADMOB_VERSION          pub constraint (default ^8.0.0)
#
# Build-time defines (exported by the platform scripts when PARABOLA_EDITION=store):
#   PARABOLA_EDITION, PARABOLA_ADMOB_ANDROID_UNIT, PARABOLA_ADMOB_IOS_UNIT,
#   PARABOLA_ADMOB_ANDROID_INTERSTITIAL_UNIT,
#   PARABOLA_ADMOB_IOS_INTERSTITIAL_UNIT
#
# Interstitial units power the voluntary "watch a sponsor message" donation
# button in the Support sheet. Leave them unset to hide that button; banners
# and house cards still work.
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

while [ $# -gt 0 ]; do
  case "$1" in
    --restore) MODE="restore" ;;
    --apply) MODE="apply" ;;
    --no-pub-get) PUB_GET=0 ;;
    --house-only) HOUSE_ONLY=1 ;;
    *)
      echo "Usage: $0 [--apply|--restore] [--no-pub-get] [--house-only]" >&2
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
)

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

  cp -f "$STORE_DIR/dart/ad_provider_edition.dart" "$PROVIDER"

  PARABOLA_ADMOB_ANDROID_APP_ID="${PARABOLA_ADMOB_ANDROID_APP_ID:-}" \
  PARABOLA_ADMOB_IOS_APP_ID="${PARABOLA_ADMOB_IOS_APP_ID:-}" \
  PARABOLA_ADMOB_VERSION="${PARABOLA_ADMOB_VERSION:-^8.0.0}" \
  PARABOLA_STORE_HOUSE_ONLY="$HOUSE_ONLY" \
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

text = pubspec.read_text()
if "google_mobile_ads" not in text:
    marker = "dependencies:\n"
    if marker not in text:
        raise SystemExit("pubspec.yaml has no dependencies: block")
    text = text.replace(
        marker,
        marker
        + "  # Store edition only (scripts/apply_store_edition.sh).\n"
        + f"  google_mobile_ads: {version}\n",
        1,
    )
    pubspec.write_text(text)

text = manifest.read_text()
if "com.google.android.gms.ads.APPLICATION_ID" not in text and android_app_id:
    anchor = 'android:supportsRtl="true">'
    if anchor not in text:
        raise SystemExit("AndroidManifest.xml application tag shape changed")
    meta = (
        "\n        <!-- Store edition only: AdMob application id. -->"
        "\n        <meta-data"
        '\n            android:name="com.google.android.gms.ads.APPLICATION_ID"'
        f'\n            android:value="{android_app_id}" />'
    )
    text = text.replace(anchor, anchor + meta, 1)
    manifest.write_text(text)

text = plist.read_text()
if "GADApplicationIdentifier" not in text and ios_app_id:
    node = (
        "\t<key>GADApplicationIdentifier</key>\n"
        f"\t<string>{ios_app_id}</string>\n"
        "\t<key>NSUserTrackingUsageDescription</key>\n"
        "\t<string>Ads in this edition are how the ephemeris stays free. "
        "Allow tracking for relevant placements, or continue with "
        "non-personalised ads.</string>\n"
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

if android_app_id or ios_app_id:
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
    for manifest_path in (privacy_ios, privacy_macos):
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
