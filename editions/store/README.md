# PARABOLA — Store Edition (apt-get for ads, applied at build time)

The repository default is **pure FOSS**: no advertising SDK, no GMS dependency,
no tracking library, F-Droid-verifiable. `scripts/verify_release_readiness.sh`
enforces that on every checkout.

Store editions are *assembled*, never committed. `scripts/apply_store_edition.sh`
rewrites four tracked files in the working tree from this directory, and
`--restore` puts them back byte-for-byte. `--restore` is mandatory before
committing or running the readiness gate.

```bash
# 1. Apply the overlay (creates editions/store/.backup, then flutter pub get)
PARABOLA_ADMOB_ANDROID_APP_ID='ca-app-pub-…~…' \
PARABOLA_ADMOB_IOS_APP_ID='ca-app-pub-…~…' \
  ./scripts/apply_store_edition.sh

# 2. Build the platform you are shipping, with the edition + unit defines
PARABOLA_EDITION=store \
PARABOLA_ADMOB_ANDROID_UNIT='ca-app-pub-…/…' \
  ./scripts/build_android_apk.sh --play

# 3. Return the tree to FOSS state before committing or verifying
./scripts/apply_store_edition.sh --restore
```

`--house-only` applies the overlay without publisher app IDs: AdMob is then
never initialised and every slot shows the in-house supporter card instead.
Use it for desktop builds, review builds and App Store builds that have not
been granted inventory yet.

## What the overlay rewrites

| File | Change |
| :--- | :--- |
| `flutter_ui/pubspec.yaml` + `pubspec.lock` | adds `google_mobile_ads` (version pin via `PARABOLA_ADMOB_VERSION`) and resolves it |
| `flutter_ui/lib/monetization/ad_provider_edition.dart` | replaced by `editions/store/dart/ad_provider_edition.dart` |
| `flutter_ui/android/app/src/main/AndroidManifest.xml` | adds the AdMob `APPLICATION_ID` metadata |
| `flutter_ui/ios/Runner/Info.plist` | adds `GADApplicationIdentifier`, `NSUserTrackingUsageDescription`, Google/Meta `SKAdNetworkItems` |
| `flutter_ui/ios/Runner/PrivacyInfo.xcprivacy`, `flutter_ui/macos/Runner/PrivacyInfo.xcprivacy` | declares tracking, AdMob tracking domains and collected data |
| `flutter_ui/android/app/` (build file, manifest, `WatchSync.kt`, new `ParabolaPhoneListenerService.kt`), `flutter_ui/android/wear/` (build file, manifest, `PhoneTransportDefault.kt`, new `ParabolaDataListenerService.kt`) | phone overlay only: adds `play-services-wearable` and `wear-remote-interactions` and the Wear OS Data Layer link both ways (docs/WATCH_INTEGRATIONS.md) |

`editions/store/.backup/` and `.applied` are git-ignored. The default Dart seam
(`lib/monetization/ad_provider.dart` + `ad_bridge.dart` + `ad_banner.dart`)
never changes and never imports an SDK, so a misplaced store file can only
produce a *no-fill*, never a build failure or an SDK load in the FOSS app.

## Inventory matrix

| Platform | Placement | Provider | Status |
| :--- | :--- | :--- | :--- |
| **Android (Play / direct)** | `dashboard_footer`, `chart_footer` banner | Google AdMob (`google_mobile_ads`) | Wired |
| **ChromeOS / Android tablets** | same, x86_64 ABI | Google AdMob | Wired via the Play AAB (`build_android_apk.sh --play`) |
| **iOS / iPadOS** | same | Google AdMob + ATT description | Wired |
| **Windows** | `dashboard_footer`, `chart_footer` mini-native | Flutter Ads (`flutter_ads_sdk`, `--desktop` overlay); house card on no fill | Wired |
| **macOS** | same | Flutter Ads (`--desktop` overlay); house card on no fill | Wired |
| **Linux** | house card | in-house supporter card | Wired |

## Desktop ads (Windows, macOS): Flutter Ads

`flutter_ads_sdk` (Voyant Networks, MIT) is pure Flutter, so it runs inside the
Win32 and macOS runners. It ships as its own overlay, because its media_kit
dependency bundles libmpv and phone builds should not carry that:

```bash
./scripts/apply_store_edition.sh --desktop        # flutter_ads_sdk + desktop provider
PARABOLA_EDITION=store flutter build windows \
  --dart-define=PARABOLA_EDITION=store \
  --dart-define=PARABOLA_FLUTTERADS_ACCOUNT_ID=… \
  --dart-define=PARABOLA_FLUTTERADS_APP_ID=… \
  --dart-define=PARABOLA_FLUTTERADS_API_KEY=… \
  --dart-define=PARABOLA_FLUTTERADS_SDK_SECRET=…   # same defines for `flutter build macos`
./scripts/apply_store_edition.sh --restore
```

* Register the app at https://console.voyantnetworks.com to get the four
  credentials. Apps start in *Pending Approval*; once the store listing is
  public, email sdk@voyantnetworks.com (app name, store URL, app ID) to move it
  to production. The platform keeps a flat 25% fee.
* Any credential empty → house card, and the SDK is never started.
* Debug builds show the SDK's offline demo ads; release builds fetch from
  `core.voyantnetworks.com`.
* What the SDK sends: an app-scoped random ID (stored in a Hive box named
  `flutter_ads_sdk_settings`), the platform, the device class and the package name. It does
  no cross-app tracking, so the macOS privacy manifest declares Device ID and
  advertising data for third-party advertising with `NSPrivacyTracking` false.
* The credentials are compiled into the binary and can be extracted from it;
  that is how this SDK works, so treat them as publishable.
* No full-screen ads on desktop either (see below).

## Ads are opt-in (every platform)

Placements are **off until the user says yes**. The first run (or the first
launch after updating) asks once: "No thanks" is the default and focused, and
closing the question counts as no (`lib/monetization/sponsor_opt_in.dart`).
Until the answer is yes, `AdEditionPolicy.adsAllowed` is false: no provider
is reached, no ad SDK starts and no request leaves the device. On Android and
iOS the overlay also sets `DELAY_APP_MEASUREMENT_INIT` / `GADDelayAppMeasurementInit`,
because the Google Mobile Ads SDK otherwise starts app measurement at launch,
before any app code runs.

Support PARABOLA → **Show sponsor placements** changes the answer at any time,
and every banner and house card has a hide menu with *Hide for now* (this
session) and *Turn off sponsor placements* (saved). Preferences:
`sponsorOptIn` and `sponsorPromptAnswered` in workspace preferences.

### Windows / Microsoft Advertising (historical)

Microsoft Advertising's SDK targets UWP/WinUI (`Microsoft.Advertising.WinRT.UI`).
Flutter's Windows runner is Win32, so there is no supported in-process ad view.
The store edition therefore serves the house card, which is a real, functional
placement. If a WinUI shell is added later, register a `FlutterPlatformView`
that hosts `Microsoft.Advertising.WinRT.UI.AdControl` and return
`AdRender.banner` from a Windows branch of the store provider — the Dart seam
already supports it.

### macOS / App Store

Mac App Store builds may not host third-party ad SDKs that fingerprint the
device; the house card is compliant. A future Apple Search Ads attribution
integration belongs in the App Store build metadata, not in this slot.

## No full-screen or "watch to support us" ads

There is deliberately no "watch a sponsor message" button. AdMob policy
forbids asking users to view or click ads to support the developer, and
interstitials may only appear at natural breaks in app flow, not on demand.
The only placements are opt-in banners and house cards. Do not add an
interstitial, rewarded or app-open format, and do not word any copy as
"view ads to support us". `test/monetization_ad_edition_test.dart` checks
that the Support sheet offers no sponsor message.

## Policy requirements (do not ship without them)

* **Consent**: the store provider runs Google's UMP flow
  (`ConsentInformation` + `ConsentForm.loadAndShowConsentFormIfRequired`)
  before the first `AdRequest`. If `canRequestAds()` is false, banners
  fall back to house cards.
* **ATT**: iOS shows `NSUserTrackingUsageDescription`; without an ATT prompt
  the SDK serves non-personalised ads, which is acceptable.
* **Children**: leave the ad unit at “non-child-directed” unless the store
  listing declares the app for children. The app is 13+ / 17+ per the listings.
* **No ads in paid tiers**: if a supporter purchase exists, gate the slot on
  that entitlement. The seam is `AdEditionPolicy.adsAllowed`; add an
  entitlement check there rather than in every screen.
* **Dismissal**: every placement has a hide menu (for now, or off for good), and the Support sheet has the saved switch.

## Verification checklist before uploading

```bash
# FOSS default must stay clean:
./scripts/verify_release_readiness.sh

# After applying + building:
PARABOLA_EDITION=store ./scripts/build_android_apk.sh --play
unzip -Z1 dist/play/PARABOLA-play-release.aab | grep google_mobile_ads   # plugin present
# F-Droid build from the restored tree must not contain it:
./scripts/apply_store_edition.sh --restore
./scripts/build_android_apk.sh --fdroid --unsigned --abis arm64-v8a
unzip -Z1 dist/fdroid/*.apk | grep -c google_mobile_ads                  # must be 0
```

Then: Play Console → Internal testing → verify a test ad renders on a real
device, and only afterwards switch the unit IDs to production inventory.
