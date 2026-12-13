# PARABOLA — Platform reach & ambient mode: handoff (for Claude)

**Author:** OpenCode parity session (DeepSeek Flash), branch
`parity/orbital-edge-cases`
**Audited:** 2026-11-28 against Flutter 3.50.1 / Android SDK 36 / NDK 27.2
**Scope:** `flutter_ui/android`, `flutter_ui/ios`, `flutter_ui/macos`,
`flutter_ui/windows`, `flutter_ui/lib/services/platform_service.dart`,
`flutter_ui/lib/main.dart`, `scripts/*`, `.github/workflows/release.yml`,
`docs/PLATFORM_COMPATIBILITY.md`, `docs/RELEASE_READINESS.md`,
`docs/PARITY_ORBITAL_TODO.md`.
**Core:** one follow-up, separate from the platform work: the ΔT rewrite had
accidentally reverted three previously audited fixes (`gmst_iau1982_rad` and
its two regression tests, the Espenak–Meeus 1941–1986 coefficients, and the
IERS `L_E` constant). They are restored in the same branch with the tests that
were removed alongside them. No other core behaviour changed.

---

## 0. TL;DR

The user's queued directives (delivered just before Claude hit its 5-hour limit)
were:

1. Audit how old a device each platform can support, adjust package metadata,
   add software locks for unsupported features, and take small changes that
   widen adoption.
2. Add to TODO: an Android TV package with a much smaller ephemeris blob, and a
   desktop screensaver / TV "channel" mode with glass astrology overlays,
   relaxing CC/PD music, selectable channels, and planetary-hour theming.
3. Write a detailed handoff.

This pass **finishes (1) and (3), and (2) is written into the TODO**. The
TV/screensaver feature itself is not built yet. The core parity work is
untouched, so `scripts/run_legacy_parity_suite.sh` remains the release gate.

The authoritative floor matrix is
[`docs/PLATFORM_COMPATIBILITY.md`](PLATFORM_COMPATIBILITY.md). Read it before
changing any deployment target.

---

## 1. What changed

| Area | Change | Why |
| :--- | :--- | :--- |
| macOS | `MACOSX_DEPLOYMENT_TARGET` 11.0 → **12.0** (3 Runner configs) | Flutter 3.50's macOS template is `platform :osx, '12.0'`; the old value was below the toolchain floor. |
| Android | `minSdk = maxOf(24, flutter.minSdkVersion)` | API 24 is the real Flutter 3.50 engine floor; explicit so a future default cannot silently raise it without review. |
| Android Play | AAB now builds and audits `arm64-v8a`, **`armeabi-v7a`**, `x86_64` | Play splits per ABI, so 32-bit support costs modern phones nothing and widens installs to older/budget devices. |
| Linux | Portable tarball ceiling **glibc 2.35**; Linux release job runs on `ubuntu-22.04`; `scripts/audit_linux_glibc.sh` added | Previously the tarball inherited the newest runner's glibc (~2.39) and failed on Ubuntu 22.04/LTS distros. Flatpak/Snap were already self-contained. |
| Linux Rust fallback | `rust:1-bookworm` → `rust:1-bullseye` | Keeps the portable Rust workspace at glibc ≤ 2.31 when the host is newer. |
| Android capabilities | New `getPlatformCapabilities` channel: `sdkInt`, `hasCamera`, `hasTouchscreen`, `isTelevision`, `isLowRamDevice`, `supportedAbis` | One honest source of hardware facts for feature gates. |
| Dart gate | `PlatformCapabilities`, `refreshPlatformCapabilities()`, `supportsLiveCameraScanner` now respects `hasCamera` | A camera-less TV box hides the live QR button while image QR, paste, and bundle import stay available. Unknown shells default to permissive. |
| Docs | `docs/PLATFORM_COMPATIBILITY.md` (new), `docs/RELEASE_READINESS.md` §6, `docs/PARITY_ORBITAL_TODO.md` §H, `CHANGELOG.md` | Makes the floors and the remaining product work discoverable. |

No new runtime packages, no new assets, no FFI changes.

**Core follow-up (separate commit):** the ΔT commit `82e055a` had reverted
three formal-audit fixes that were already green on master — IAU 1982 GMST was
back to counting the daily excess twice (up to ~1° ARMC), the Espenak–Meeus
1941–1986 pieces had `t²/233, t³/2547` in place of `t/233, t²/2547` (+6.3 s
jump at 1941), and `L_E` was back to `1.753470369` instead of `1.753470314`.
All three are restored, their deleted regression tests are reinstated, and
`check_data_sync.py` now scopes the 54-row SMH-2016 check so the new 58-row
SMH-2020 table cannot masquerade as drift.

---

## 2. Files to review

```text
flutter_ui/android/app/build.gradle.kts                 minSdk
flutter_ui/android/app/src/main/kotlin/.../MainActivity.kt
                                                         getPlatformCapabilities()
flutter_ui/macos/Runner.xcodeproj/project.pbxproj       12.0
flutter_ui/lib/services/platform_service.dart           PlatformCapabilities + gate
flutter_ui/lib/main.dart                                refresh call
flutter_ui/test/platform_compatibility_test.dart        new gate tests
scripts/audit_linux_glibc.sh                            new ELF ceiling gate
scripts/build_linux_bundle.sh                           env ceiling + bullseye + audit
scripts/lib/build_common.sh                             shared ver_le
scripts/build_android_apk.sh                            Play ABIs
.github/workflows/release.yml                           Linux runner/audit + Play ABIs
```

---

## 3. Existing software locks that are now documented, not removed

These were already correct; the audit records them so a refactor cannot silently
delete one:

* `POST_NOTIFICATIONS` runtime permission is requested only on API 33+;
  notification channels are created only on API 26+; the `AlarmManager`
  `setAndAllowWhileIdle` path is Doze-safe from API 24 and requests no exact-
  alarm permission.
* Biometrics use `BiometricManager` on API 29, the fingerprint feature on API
  28, and fall back to device screen lock; without a secure lock the Vault is
  passphrase-only.
* Widget pinning is hidden below API 26; widgets themselves work from API 24.
* Camera is `required=false` in the manifest and the scanner activity already
  offers an image-pick fallback; the new capability map hides the camera entry.
* Liquid glass checks `ImageFilter.isShaderFilterSupported` and catches shader
  load failures, painting rim/tint/blur on Skia and in tests.
* 64-bit Rust/JNI libraries are linked with `max-page-size=16384` for Android
  15's 16 KB page devices.

---

## 4. What is deliberately not done

* **Android TV package** (TODO §H1): leanback launcher, TV banner, D-pad focus
  traversal, overscan, no touch-only affordances, and a small ephemeris profile.
  The capability map's `isTelevision`/`hasTouchscreen` is the hook, but no TV
  flavor exists yet.
* **Desktop ambient / screensaver** (TODO §H2–H4): idle scene, channels,
  planetary-hour theming, CC/PD audio.
* **TV channel shell** (TODO §H5).
* **Web/PWA**, Android < 24, iOS < 15, macOS < 12, Windows < 10 1809.
* **Linux arm64 / Windows ARM64**: not in the current build matrix; would need
  separate CI targets, not a metadata tweak.

---

## 5. Verification

```bash
# Core parity (unchanged by this pass; use the mounted blob for full coverage)
PARABOLA_EPHE_BLOB_PATH=/path/to/ephe_blob.bin \
  scripts/run_legacy_parity_suite.sh

# Linux portable bundle + glibc audit
PARABOLA_MAX_GLIBC=2.35 scripts/build_linux_bundle.sh
PARABOLA_MAX_GLIBC=2.35 scripts/audit_linux_glibc.sh --max 2.35 \
  dist/linux-bundle/flutter_ui \
  dist/linux-bundle/lib/libflutter_linux_gtk.so \
  dist/linux-bundle/lib/libparabola.so \
  dist/linux-bundle/parabola-cli \
  dist/linux-bundle/apheliond

# Flutter
cd flutter_ui
flutter analyze --no-pub --no-fatal-infos lib test
flutter test --no-pub test/platform_compatibility_test.dart

# Play AAB shape (needs Android SDK/NDK)
./scripts/build_android_apk.sh --play --unsigned
unzip -Z1 dist/play/PARABOLA-play-*-release.aab \
  | grep -E '^base/lib/(arm64-v8a|armeabi-v7a|x86_64)/libparabola\.so$'
```

Native Android Kotlin compilation and real-device installation still need an
Android SDK/NDK; the capability method uses only stable platform APIs
(`ActivityManager.isLowRamDevice`, `PackageManager.hasSystemFeature`,
`UiModeManager.currentModeType`).

---

## 6. Decisions / open questions for the user

1. **TV package identity:** separate application ID/store listing, or the same
   app with a TV launcher entry? Separate is cleaner for a small blob but
   doubles store metadata.
2. **Small blob profile:** current-era only (e.g. 1800–2200), or current-era
   plus analytical fallback outside it? The core already supports profiles;
   the edition needs a user-visible range label.
3. **Ambient audio:** ship only original/CC0 tracks, or also public-domain
   performances? Every track needs a provenance entry in
   `THIRD_PARTY_NOTICES.md`.
4. **Screensaver integration:** an in-app idle mode first, or OS-level
   screensaver adapters (Linux XScreenSaver, Windows lock-screen, macOS
   ScreenSaver) as well?
