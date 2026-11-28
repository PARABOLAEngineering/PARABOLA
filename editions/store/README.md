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

## Voluntary sponsor message (donation-style ad)

The Support sheet can offer a single, user-initiated sponsor message. It is
**not** a reward and never gates anything:

* The control only exists when the provider can actually present inventory:
  store edition + Android/iOS + an interstitial unit configured. The FOSS
  build draws no button at all.
* Format is an **interstitial**, not rewarded. Google's rewarded contract
  requires a delivered in-app reward; this placement promises none, so
  borrowing rewarded inventory would misrepresent it. A user-initiated
  interstitial is the honest match for "watch this so the network pays us".
* Copy states the trade plainly: *Optional · a full-screen sponsor message
  (about 30 s) pays us a few cents. No unlock, no paywall, nothing gated —
  close it whenever you like.*
* Three-minute cooldown (`AdEditionPolicy.sponsorMessageCooldown`) and one
  in-flight message at a time, so a double tap cannot stack placements.
* Any failure or no-fill returns `SponsorStatus.unavailable`/`failed` and the
  sheet shows a neutral toast. Nothing is charged, nothing is locked.

### Configure

```bash
export PARABOLA_ADMOB_ANDROID_INTERSTITIAL_UNIT='ca-app-pub-…/…'
export PARABOLA_ADMOB_IOS_INTERSTITIAL_UNIT='ca-app-pub-…/…'
```

Leave either unset and that platform hides the button (banners and house
cards still work). The unit IDs are compile-time `--dart-define`s emitted by
`parabola_edition_flutter_args` / `parabola_edition_gradle_args`.

### Why this is policy-safe

| Rule | How it is satisfied |
| :--- | :--- |
| AdMob: no incentivized *clicks* | The copy asks nobody to click or install; the CTA is an explicit "watch a message" opt-in. |
| AdMob: interstitials must not block or surprise | Presented only after a deliberate tap in the Support sheet, never on launch, never between chart actions. |
| AdMob: rewarded inventory needs a reward | Not using rewarded inventory. |
| Google Play ads policy | Clearly labelled, optional, dismissible, no impersonation of app UI. |
| App Store 3.2.2 | No incentivized installs or reviews; user-initiated ad is allowed. |
| GDPR/ePrivacy + ATT | UMP consent runs before the first request on both banners and the sponsor message; if `canRequestAds()` is false the app serves house cards and hides the button. |
| Families / child-directed | Units stay non-child-directed; the listings are 13+/17+. |
| F-Droid | Not in the default tree at all. |

Advertising revenue is not a charitable donation: there is no receipt and
nothing is tax-deductible. The copy says "pays us a few cents", not "donate".

## Policy requirements (do not ship without them)

* **Consent**: the store provider runs Google's UMP flow
  (`ConsentInformation` + `ConsentForm.loadAndShowConsentFormIfRequired`)
  before the first `AdRequest` and before the first sponsor message. If
  `canRequestAds()` is false, banners fall back to house cards and the
  sponsor message reports `unavailable`.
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
