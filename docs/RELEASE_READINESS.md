# PARABOLA — Release Readiness (all platforms)

Single source of truth for shipping PARABOLA. Every claim here is enforced by
`scripts/verify_release_readiness.sh` and the workflows under `.github/workflows/`.

---

## 1. One version, every artifact

`flutter_ui/pubspec.yaml` → `version: 1.0.0+1` is the source of truth.

| Artifact | How the version is derived |
| :--- | :--- |
| Android APK / AAB (`versionCode`, `versionName`) | Flutter Gradle plugin reads pubspec |
| iOS / iPadOS (`CFBundleShortVersionString`, `CFBundleVersion`) | `$(FLUTTER_BUILD_NAME)` / `$(FLUTTER_BUILD_NUMBER)` |
| macOS bundle | Flutter `macos` target + pubspec |
| Windows MSIX `VersionQuad` | `scripts/build_windows_release.ps1` derives `X.Y.Z.build` from pubspec |
| Snap / AppStream / F-Droid metadata | checked against `EXPECTED_VERSION` by the readiness script |
| Linux tarball | bundle contents + pubspec |

Bump `pubspec.yaml` and the readiness gate tells you every manifest that still
disagrees. Do not hand-edit derived versions.

---

## 2. Artifact matrix

| Platform | Workflow | Script | Artifact | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Linux x64 | `release.yml` → `build-linux-x64` | `build_linux_bundle.sh` | `.tar.xz`, CLI tarball, Flatpak, Snap | Tarball floor: glibc 2.35 (built on Ubuntu 22.04); Flatpak/Snap carry their own runtime |
| Android F-Droid | `build-android-fdroid` | `build_android_apk.sh --fdroid --unsigned` | split APKs | Signed by F-Droid |
| Android Play + ChromeOS | `build-android-play` | `build_android_apk.sh --play` | `PARABOLA-play-<version>-release.aab` | arm64 + armeabi-v7a phones + x86_64 Chromebooks; Play splits per ABI |
| Windows | `windows_release.yml`, `release.yml` → `build-windows-x64` | `build_windows_release.ps1` | portable ZIP, signed `.msix` | Windows 10 1809+; CI-built, untested on hardware |
| macOS | `release.yml` → `build-macos` | `build_macos_release.sh --zip --notarize` | `.zip` | macOS 12+ universal (Apple Silicon + Intel); imports Developer ID `.p12` into an ephemeral keychain when configured, signs with hardened runtime, notarizes and staples |
| iOS / iPadOS | `ios_release.yml`, `release.yml` → `build-ios` | `build_ios_release.sh` | unsigned IPA, signed IPA | iOS/iPadOS 15+; TestFlight upload when ASC API key exists |
| ChromeOS | same as Android Play | — | AAB | `android:resizeableActivity`, freeform windows |
| Snap Store | `release.yml` → `publish-snap-store` | `snapcraft upload --release=stable` | `parabola_<ver>_amd64.snap`, `parabola_<ver>_arm64.snap` | amd64 + arm64 released to the `stable` channel; gated on `SNAPCRAFT_STORE_CREDENTIALS` (step-level gate — job-level `if:` cannot read `env`). See [`docs/LINUX_PACKAGING.md`](LINUX_PACKAGING.md) |
| Flathub | `release.yml` → `publish-flathub` | `flatpak-builder` + PR to `flathub/science.deptoftheunseen.parabola` | `science.deptoftheunseen.parabola` flatpak | The job builds the generated Flathub manifest (release-tarball `type: archive` sources, pinned by SHA-256) with `flatpak-builder --install-deps-from=flathub`, then stages it into the Flathub repo; gated on `FLATHUB_PAT` and on the app being onboarded to Flathub. See [`docs/LINUX_PACKAGING.md`](LINUX_PACKAGING.md) |
| Web / PWA | not shipped | — | — | `dart:ffi` bridge makes a web build impossible until a remote core exists |

---

## 3. Secrets to configure

| Secret | Enables | Used by |
| :--- | :--- | :--- |
| `PARABOLA_KEYSTORE_BASE64`, `PARABOLA_KEYSTORE_PASSWORD`, `PARABOLA_KEY_ALIAS`, `PARABOLA_KEY_PASSWORD` | Signed Android APK + Play AAB | `release.yml`, `build_android_apk.sh` |
| `PARABOLA_WINDOWS_PFX_BASE64`, `PARABOLA_WINDOWS_PFX_PASSWORD` | Signed Microsoft Store MSIX | `windows_release.yml`, `release.yml` |
| `IOS_BUILD_CERTIFICATE_BASE64`, `IOS_P12_PASSWORD`, `IOS_PROVISIONING_PROFILE_BASE64`, `IOS_TEAM_ID` | Signed iOS IPA | `ios_release.yml` |
| `IOS_API_KEY_ID`, `IOS_API_ISSUER_ID`, `IOS_API_PRIVATE_KEY_BASE64` | TestFlight upload | `ios_release.yml` |
| `PARABOLA_MACOS_CERT_P12_BASE64`, `PARABOLA_MACOS_CERT_PASSWORD` (+ optional `PARABOLA_MACOS_SIGN_IDENTITY`; local alternative `PARABOLA_MACOS_CERT_P12_PATH`) | Import a Developer ID Application `.p12` into an ephemeral keychain and codesign the app/nested binaries; identity is auto-detected when omitted | `release.yml`, `build_macos_release.sh` |
| `PARABOLA_APPLE_ID`, `PARABOLA_APPLE_TEAM_ID`, `PARABOLA_APPLE_APP_PASSWORD` | Apple notary service submission + ticket stapling | `release.yml`, `build_macos_release.sh` |
| `SNAPCRAFT_STORE_CREDENTIALS` | Snap Store upload (amd64 + arm64 → `stable`) | `release.yml` → `publish-snap-store` |
| `FLATHUB_PAT` | Classic GitHub PAT (`repo` scope) with push access to `flathub/science.deptoftheunseen.parabola`; opens the Flathub update PR | `release.yml` → `publish-flathub` |

None of these are required for the FOSS/F-Droid path. Without them the
workflows still produce unsigned, installable artifacts.

---

### Privacy manifests

Both Apple targets ship `PrivacyInfo.xcprivacy` with no tracking and required-
reason declarations. The store overlay rewrites them to declare AdMob tracking,
tracking domains and collected data; that is required before any App Store
submission that includes the ads edition.

## 4. Pure-FOSS boundary

The default checkout is F-Droid-clean:

* no `google_mobile_ads` in `pubspec.yaml`, `pubspec.lock`, `lib/` or CI;
* no `GADApplicationIdentifier`, no AdMob `APPLICATION_ID`, no GMS manifest
  entries;
* `scripts/verify_release_readiness.sh` fails the build if any reappear.

Store editions are assembled in the working tree and reverted by
`scripts/apply_store_edition.sh`; see `editions/store/README.md`. The Dart seam
(`lib/monetization/`) is SDK-free in every edition and fails closed.

### No full-screen ads

The "watch a sponsor message" button was removed: AdMob forbids asking users
to view ads to support the developer. Store builds show only opt-in banners
and house cards.

Policy rationale and the rule-by-rule mapping live in
`editions/store/README.md`.

---

## 5. Pre-flight

```bash
# Static + licensing + workflow enforcement
./scripts/verify_release_readiness.sh

# Rust core parity and Flutter suite (CI does the same)
./scripts/run_legacy_parity_suite.sh
cd flutter_ui && flutter analyze --no-pub --no-fatal-infos lib test && flutter test --no-pub

# Per-platform smoke builds
./scripts/build_linux_bundle.sh
./scripts/build_android_apk.sh --fdroid --unsigned --abis arm64-v8a
# PowerShell, on Windows:
#   .\scripts\build_windows_release.ps1
./scripts/build_macos_release.sh --zip    # run on macOS
./scripts/build_ios_release.sh --simulator
```

ChromeOS-specific checks (run against the Play AAB):

```bash
unzip -Z1 dist/play/PARABOLA-play-*-release.aab | grep -E 'lib/x86_64/libparabola\.so|lib/arm64-v8a/libparabola\.so'
unzip -Z1 dist/play/PARABOLA-play-*-release.aab | grep -c PARABOLA_VAULT   # must be 0
```

On a Chromebook: install from Play internal testing, verify freeform/resizable
window behaviour, keyboard shortcuts, and that the Vault defaults outside the
removable media path.

---

## 6. Store listing assets

`fastlane/metadata/android/en-US/` is reused for F-Droid and Google Play:

| Asset | Size | Status |
| :--- | :--- | :--- |
| `images/icon.png` | 512 × 512 | present |
| `images/featureGraphic.png` | 1024 × 500 | present (brand gradient + logo) |
| `title.txt` / `short_description.txt` / `full_description.txt` | Play limits | within limits |
| `changelogs/1.txt` | ≤ 500 chars | within limit |
| Phone + 10-inch + Chromebook screenshots | Play requirements | **missing** — must be captured from a real device (see `docs/screenshots/README.md`) |

Play Console requires at least two phone screenshots and, for the Chromebook
listing, 1280 × 800 screenshots. These cannot be generated in CI; capture them
on hardware before the first production rollout.

## 7. Known gaps (do not paper over)

* Windows, macOS and iOS binaries are CI-built but **not tested on physical
  hardware**; the release notes say so.
* Windows and macOS store builds use Flutter Ads (Voyant Networks) through the
  `--desktop` overlay, after the person opts in. Without its credentials, or
  when it has no ad, they show the in-house supporter card instead (see
  `editions/store/README.md`).
* Play Console upload is manual: the workflow produces and audits the AAB, it
  does not publish it. Store listing text lives in
  `fastlane/metadata/android/en-US/`.
* iOS signed builds require an Apple Developer account and a provisioning
  profile; TestFlight upload is optional and secret-gated.
* Snap Store: the `parabola` snap name must be registered to the project before
  `publish-snap-store` can upload. Generate credentials with
  `snapcraft export-login --snaps parabola` and store them in
  `SNAPCRAFT_STORE_CREDENTIALS`; exported credentials rotate yearly and must be
  refreshed in the repository secrets.
* Flathub: `science.deptoftheunseen.parabola` must be onboarded as a Flathub app
  (flathub-infra repository request) and the `FLATHUB_PAT` holder must be a
  collaborator on `flathub/science.deptoftheunseen.parabola` before
  `publish-flathub` can open update PRs. Until then the job still validates the
  manifest in CI on every tag.
* Flathub: the manifest ships a prebuilt x86_64 Linux bundle, so Flathub CI
  currently publishes x86_64 only; arm64 on Flathub requires a source-built
  manifest under Flathub CI.

---

## 6. Platform floors

The authoritative matrix is [`docs/PLATFORM_COMPATIBILITY.md`](PLATFORM_COMPATIBILITY.md).
In short:

| Platform | Floor | Enforced in |
| :--- | :--- | :--- |
| Android | API 24 (Android 7.0), arm64-v8a + armeabi-v7a + x86_64 | `android/app/build.gradle.kts`, `scripts/build_android_jni.sh` |
| iOS / iPadOS | 15.0 | `ios/Runner.xcodeproj` |
| macOS | 12.0 | `macos/Runner.xcodeproj` |
| Windows | 10.0.17763 (1809) | `windows/packaging/AppxManifest.xml.template` |
| Linux tarball | glibc 2.35 | `scripts/audit_linux_glibc.sh` + `build-linux-x64` job |
| Web / PWA | unsupported until a remote/WASM core exists | — |

Feature gates for camera, notifications, biometrics, widgets, shaders, and TV
mode are listed there with their fallbacks. The Linux release job deliberately
runs on Ubuntu 22.04 so the portable tarball does not inherit a newer runner's
glibc; Flatpak and Snap are self-contained.
