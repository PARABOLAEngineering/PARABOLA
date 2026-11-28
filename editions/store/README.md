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
| `flutter_ui/pubspec.yaml` | adds `google_mobile_ads` (version pin via `PARABOLA_ADMOB_VERSION`) |
| `flutter_ui/lib/monetization/ad_provider_edition.dart` | replaced by `editions/store/dart/ad_provider_edition.dart` |
| `flutter_ui/android/app/src/main/AndroidManifest.xml` | adds the AdMob `APPLICATION_ID` metadata |
| `flutter_ui/ios/Runner/Info.plist` | adds `GADApplicationIdentifier`, `NSUserTrackingUsageDescription`, Google/Meta `SKAdNetworkItems` |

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
| **Windows** | house card | in-house supporter card | Wired; Microsoft Advertising has no supported Flutter/Win32 SDK, see below |
| **macOS** | house card | in-house supporter card | Wired; Apple has no third-party in-app ad SDK for macOS |
| **Linux** | house card | in-house supporter card | Wired |

### Windows / Microsoft Advertising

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

## Policy requirements (do not ship without them)

* **Consent**: Google's UMP/GDPR consent flow must run before the first
  `AdRequest` in EEA/UK/CH. Add `google_mobile_ads`' `ConsentInformation`
  request in the store provider before `initialize()` when shipping to those
  regions.
* **ATT**: iOS shows `NSUserTrackingUsageDescription`; without an ATT prompt
  the SDK serves non-personalised ads, which is acceptable.
* **Children**: leave the ad unit at “non-child-directed” unless the store
  listing declares the app for children. The app is 13+ / 17+ per the listings.
* **No ads in paid tiers**: if a supporter purchase exists, gate the slot on
  that entitlement. The seam is `AdEditionPolicy.adsAllowed`; add an
  entitlement check there rather than in every screen.
* **Dismissal**: every placement has a session-scoped hide control.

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
