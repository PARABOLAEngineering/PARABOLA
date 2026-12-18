# PARABOLA — Release & store-edition handoff (for Claude)

**Author:** OpenCode session, branch `parity/orbital-edge-cases`
**Tip:** `5ac46c4` (see `git log --oneline f57056d..HEAD`)
**Scope:** `.github/workflows/*`, `scripts/*` (build/release), `editions/store/`,
`flutter_ui/lib/monetization/`, `flutter_ui/ios|macos|android` packaging files,
`docs/RELEASE_READINESS.md`, `fastlane/metadata/android/en-US/images/featureGraphic.png`.

The UI craft pass has its own handoff in `docs/UI_HANDOFF.md` (phases 1–2 done,
3–4 partial). This document covers the release matrix and the ads boundary that
landed after it.

---

## 1. What landed

| Commit | Contents |
| :-- | :-- |
| `bea610e` | Release matrix + edition-gated ad seam: Play AAB (phones + Chromebooks), ChromeOS manifest features, Windows MSIX signing/version derivation, macOS notarization, TestFlight upload, version unification, `docs/RELEASE_READINESS.md`, SDK-free `lib/monetization/` seam, `scripts/apply_store_edition.sh`, store overlay + docs |
| `5c187a3` | Closes the Android `<application>` tag (ChromeOS attributes) and makes the readiness gate parse the manifest |
| `b6a7121` | Store provider compiles against AdMob 8; overlay tracks `pubspec.lock` |
| `b4a6200` | Play feature graphic + readiness check |
| `63f566f` | iOS/macOS `PrivacyInfo.xcprivacy` in both Xcode projects; store overlay declares AdMob tracking |
| `c6dba67` | macOS: sign CLI/daemon/dylib, staple the ticket, re-pack the notarized zip |
| `9be6cc1` | This handoff |
| `b94be0b` | Optional volunteer "watch a sponsor message" button in the Support sheet: interstitial format (no reward claimed), UMP consent gate, 3-min cooldown, FOSS provider fails closed |

Earlier on the branch: `e353e8d` `239890c` `d70164f` `b712b14` `bbfcff1`
(UI craft pass) and the core parity work below `6253861`.

---

## 2. FOSS/store boundary (do not merge an applied overlay)

The default tree is F-Droid-clean. The store edition rewrites four/five tracked
files *in the working tree only*:

* `flutter_ui/pubspec.yaml`
* `flutter_ui/pubspec.lock`
* `flutter_ui/lib/monetization/ad_provider_edition.dart`
* `flutter_ui/android/app/src/main/AndroidManifest.xml`
* `flutter_ui/ios/Runner/Info.plist`
* `flutter_ui/ios|macos/Runner/PrivacyInfo.xcprivacy`

`scripts/apply_store_edition.sh --restore` puts all of them back from
`editions/store/.backup/` and re-runs `pub get`. Before merging, confirm:

```bash
./scripts/apply_store_edition.sh --restore   # should say "not applied"
git status --short                           # must be clean
./scripts/verify_release_readiness.sh        # must be ALL GREEN
```

The Dart seam (`lib/monetization/ad_bridge.dart`, `ad_provider.dart`,
`ad_banner.dart`) is SDK-free in every edition. In a FOSS build the provider is
never called and settings/banners render zero pixels.

---

## 3. Gates as run on this tip

```text
scripts/verify_release_readiness.sh  -> ALL RELEASE READINESS CHECKS PASSED
flutter analyze lib                  -> 0 errors, 0 warnings
flutter test                         -> +167 -61  (pre-existing red set; +5 new tests)
```

The core parity harness was not changed by these commits; re-run
`scripts/run_legacy_parity_suite.sh` as a formality. The UI gate counts
improved from `+161 -62`; the 61 failures are the pre-existing tests that need
`libparabola.so` (absent in this worktree).

Store-provider compilation is verified out-of-tree: copy `flutter_ui` to a
scratch dir, apply the overlay, `flutter pub get --offline`, and
`flutter analyze lib/monetization` → clean against `google_mobile_ads 8.0.0`.

---

## 4. Review focus

1. **Workflows.** `build-android-play` audits that both `arm64-v8a` and
   `x86_64` cores are present and the Vault is empty; it signs only when the
   existing keystore secrets exist. MSIX signing is secret-gated; the manual
   Windows workflow builds the unsigned package for sideloading.
2. **macOS notarization.** Nested dylibs/frameworks, the app, and the
   standalone CLI/daemon/dylib are signed with the hardened runtime; the zip is
   re-created from the stapled bundle. Credentials are opt-in. `build_macos_release.sh`
   imports `PARABOLA_MACOS_CERT_P12_BASE64`/`PARABOLA_MACOS_CERT_P12_PATH` with
   `PARABOLA_MACOS_CERT_PASSWORD` into an ephemeral keychain, auto-detects the
   Developer ID Application identity when `PARABOLA_MACOS_SIGN_IDENTITY` is unset,
   and deletes the keychain on exit.
3. **Privacy manifests.** FOSS: no tracking. Overlay: tracking declared with
   AdMob domains and collected data. App Store submissions need the overlay's
   version if they ship ads.
4. **Version source of truth.** `pubspec.yaml` drives Android/iOS/macOS; the
   MSIX quad is derived from it; the readiness gate checks Snap/AppStream/
   F-Droid metadata.
5. **Sponsor message removed.** The `b94be0b` "watch a sponsor message"
   button is gone (AdMob forbids asking users to view ads to support the
   developer). Do not re-add interstitial, rewarded or app-open formats.
6. **Readiness script changes.** The AGPL grep skips `docs/*_HANDOFF.md` (they
   legitimately describe provenance) and now validates the Android manifest as
   XML and the Apple privacy manifests as plists.

---

## 5. Known gaps

* Windows/macOS/iOS remain **CI-built, untested on hardware**; release notes
  and `README.md` say so.
* Linux/Windows arm64 jobs use `subosito/flutter-action`, which currently
  cannot resolve Flutter for `architecture: arm64`; those matrix entries are
  `continue-on-error` until the action supports arm64 or a pinned Flutter SDK
  tarball is used.
* Windows and macOS store builds use Flutter Ads (Voyant Networks) through the
  `--desktop` overlay, after the person opts in, and fall back to the in-house
  supporter card without credentials or an ad (`editions/store/README.md`).
* Play screenshots and Chromebook 1280×800 screenshots must be captured on
  hardware; `featureGraphic.png` and the icon are in place.
* Play Console upload is manual by design; the workflow stages and audits the
  AAB.
* No phase screenshots for the UI pass (no display/Rust bridge in this
  worktree); see `docs/UI_DESIGN_REVIEW.md` §11.
