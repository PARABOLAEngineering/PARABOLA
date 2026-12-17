# PARABOLA — Platform compatibility and supported-device floors

**Status:** audited 2026-11-28 against Flutter 3.50.1 (stable, engine revision
`4d35714800`), Rust stable, Android SDK 36, and the 1.0.0 packaging tree.
**Enforced by:** `flutter_ui/android/app/build.gradle.kts`,
`flutter_ui/macos/Runner.xcodeproj`, `flutter_ui/windows/packaging/`,
`flutter_ui/ios/Runner.xcodeproj`, `scripts/audit_linux_glibc.sh`, and the
release workflows.

The rule for this app is simple: **do not advertise support we cannot build,
install, or run.** A chart program that opens and then loses its camera,
notifications, or native library is worse than one that visibly offers less.
This document is the authoritative floor matrix; the release gate is meant to
fail when any artifact drifts below it.

---

## 1. Supported floors

| Platform | Oldest supported target | Hard constraint | What ships |
| :--- | :--- | :--- | :--- |
| **Android** | **7.0 Nougat, API 24** | Flutter 3.50 engine floor (`flutter.minSdkVersion = 24`); NDK 27.2; 16 KB-page-safe 64-bit builds | APK/AAB: `arm64-v8a`, `armeabi-v7a`, `x86_64` (Chromebooks) |
| **iOS / iPadOS** | **15.0** | Flutter 3.50 iOS podspec/templates | arm64 iPhone/iPad, widgets and Messages extensions |
| **macOS** | **12.0 Monterey** | Flutter 3.50 macOS template (`platform :osx, '12.0'`) | Universal Apple Silicon + Intel `.app`/`.zip` |
| **Windows** | **10.0.17763 (1809)** | Flutter Windows runner + MSIX `TargetDeviceFamily MinVersion` | x64 and ARM64 portable ZIP and signed MSIX (ARM64 CI-built, unverified on hardware) |
| **Linux** | **glibc 2.35 (Ubuntu 22.04)** for the portable tarball | Binary built on the oldest supported GitHub runner; Flutter engine itself needs only glibc 2.18 | x64 and arm64 `.tar.xz`, Flatpak (GNOME 51 runtime), Snap (`core24`); arm64 (Raspberry Pi 4/5, ARM laptops) CI-built, unverified on hardware |
| **Web / PWA** | not supported | `dart:ffi` loads the Rust core; a remote-core edition would be a separate product | none |

The floors correspond to real, still-common hardware:

* Android 7.0 arrived in 2016; 32-bit `armeabi-v7a` is still the ABI of many
  budget phones and older TV boxes.
* iOS 15 covers every iPhone from the 6s/SE (1st gen) onward and iPad Air 2
  onward.
* macOS 12 runs on most 2015-and-later Macs and is the oldest release Flutter
  3.50 supports.
* Windows 10 1809 is the oldest Windows build Flutter supports and the MSIX
  manifest already declares it.

### Why not older?

| Candidate | Why it cannot be promised |
| :--- | :--- |
| Android 5/6 (API 21–23) | Flutter 3.50's engine minimum is API 24; lowering the manifest produces an app the toolchain does not support. |
| iOS 13/14 | Flutter 3.50's engine and plugin templates require iOS 15. |
| macOS 10.15/11 | Flutter 3.50's macOS template requires 12.0; the old project value (11.0) was below the toolchain floor and has been corrected. |
| Windows 7/8/8.1 | Flutter Windows targets Windows 10+ and the MSIX `TargetDeviceFamily` is `Windows.Desktop` 10.0.17763. |
| Linux older than glibc 2.35 (portable tarball) | The runner and Rust core are dynamically linked to the build host's glibc. Snap and Flatpak are unaffected because they carry their own runtime. |
| 32-bit x86 Linux | Flutter has no 32-bit x86 Linux engine. The Rust core itself builds and passes its tests as a 32-bit process (CI). |
| A separate legacy iOS 12–14 / Android 5–6 app | Would need an old Flutter (3.24-era) and a backport of the whole UI; it only adds iPhone 5s/6 and 2014-era Android phones. Rejected in favour of runtime gating inside the supported floor (§3). |

---

## 2. What changed in this pass

1. **macOS floor aligned with the toolchain.** `MACOSX_DEPLOYMENT_TARGET`
   moved from 11.0 to 12.0 in all three Runner configurations. Shipping an 11.0
   target against a 12.0 Flutter template was a latent build/launch mismatch.
2. **Android floor made explicit.** `minSdk = maxOf(24, flutter.minSdkVersion)`
   documents API 24 and still follows Flutter if the engine floor rises.
3. **Play AAB now carries 32-bit ARM.** Google Play splits per ABI, so adding
   `armeabi-v7a` costs 64-bit devices nothing while keeping older and budget
   phones installable. The Play job builds the Rust target and audits the AAB
   for `arm64-v8a`, `armeabi-v7a`, and `x86_64`.
4. **Linux tarball floor lowered from glibc 2.39 to 2.35.** The Linux release
   job runs on `ubuntu-22.04`, and `scripts/audit_linux_glibc.sh` fails the
   build if any shipped ELF exceeds the ceiling. Local portable builds fall back
   to a Debian bullseye Rust container (glibc 2.31) when the host glibc is newer.
5. **Runtime capability map + camera gate.** Android reports SDK level, camera,
   touchscreen, TV mode, low-RAM state, and supported ABIs through the existing
   `science.deptoftheunseen.parabola/platform` channel. The Dart layer hides the
   live camera QR button on a device that reports no camera (for example an
   Android TV box) while keeping image-file QR import, paste, and `.parabola`
   import available. Unknown/old shells default to the permissive mobile
   behaviour, so a missing channel can never remove a working feature.
6. **Documented existing SDK locks.** Many guards were already present; this
   audit records them so a future refactor cannot silently delete one.

---

## 3. Runtime capability gates

| Capability | Gate | Behaviour below the gate |
| :--- | :--- | :--- |
| Notification permission | Android 13 / API 33 `POST_NOTIFICATIONS` | Android < 33 needs no runtime permission; status reports `runtimePermissionRequired: false`. |
| Notification channels | Android 8 / API 26 | Android < 26 posts on the legacy channel; channel-blocked status is still respected. |
| Biometric unlock | API 29 `BiometricManager`, API 28 fingerprint feature, KeyStore API 23 | Falls back to device screen lock; without a secure lock the Vault stays passphrase-only. |
| App widgets | API 24 widgets, API 26 pinning | Widgets install from 24; “pin widget” is hidden below 26. |
| Live camera QR | `hasCamera` from the capability map | Button hidden when false; image-file QR decode, clipboard paste, and bundle import remain. |
| Liquid-glass refraction | `ui.ImageFilter.isShaderFilterSupported` and a successful shader load | Skia/older renderers paint the rim, tint, and blur without refraction; no crash and no missing surface. |
| 16 KB page devices | Android 15+ 16 KB page requirement | 64-bit Rust/JNI libraries are linked with `max-page-size=16384`; 32-bit is unaffected. |
| File sharing / SAF | Android 4.4+ SAF; API 33 stream URIs | Older versions use path URIs; sharing falls back to the same FileProvider. |
| Scheduled alerts | `AlarmManager.setAndAllowWhileIdle` (API 23+) | Doze-safe from API 24; no exact-alarm permission is requested. |
| iOS Lock Screen widgets | iOS 16 (`accessory*` widget families) | iOS 15 gets the Home Screen widget sizes only; `getWidgetCapabilities` reports `supportsLockScreen: false`. |
| iOS Siri / Shortcuts | iOS 16 App Intents, iOS 17 App Shortcuts | Not registered below the gate; the deep links behind them keep working. |
| iOS capability map | `getPlatformCapabilities` (iOS) | Reports OS version, camera, and low-RAM (< 3 GB) the same way Android does; a missing handler keeps the permissive defaults. |
| Linux notifications | `systemd --user` / `notify-send` | Silently disabled when neither is available; the in-app bus still works. |
| macOS notifications | `NSUserNotification`/UserNotifications | Permission prompt failure leaves the in-app bus working. |

Android TV is **not yet a certified surface**. The app can install on a TV box
that meets API 24, and the capability map now reports television mode, but focus
traversal, overscan, and D-pad chart interaction are tracked in
`docs/PARITY_ORBITAL_TODO.md` §H.

---

## 3a. CPU architectures and Rust toolchain

The Rust core is plain portable Rust with runtime-detected SIMD (AVX2+FMA on
x86_64, NEON on aarch64, scalar elsewhere). The ephemeris blob is little-endian
on disk and is read with explicit little-endian decoding, so big-endian hosts
work too.

| Check | Where | Result (2026-11-28) |
| :--- | :--- | :--- |
| Core tests: x86_64, i686 (32-bit) | CI | pass |
| Core tests: aarch64 | CI (`ubuntu-24.04-arm`) and qemu | pass |
| Core tests: s390x (big-endian) | CI (`cross`) and qemu | pass |
| Core tests: armv7, riscv64 | qemu (local) | pass |
| Positions/speeds on real blob vs x86_64 (3600 samples, full span) | aarch64, armv7, s390x via qemu | max 0.0000 mas, 2e-12 °/day |
| `cargo check --workspace` | Windows x64/ARM64, macOS x64/arm64, iOS, Android arm64/armv7, FreeBSD, i686 | pass |
| Core `cargo check` on `wasm32-unknown-unknown` | local | pass (workspace needs `getrandom`'s `js` feature) |
| Minimum Rust | `rust-version = "1.88"` (CI checks it) | 1.88, set by the `image` crate |

`apheliond` (the background daemon) serves a Unix-domain socket, so it is
Unix-only; on Windows it builds and exits with a clear message, and the app
runs the core in-process as before.

The aarch64 run found a real bug: the NEON Chebyshev kernel had the sign of
the velocity recurrence term reversed, which cost up to 0.8 mas on every
ARM64 device. Fixed in `core/LaminarOne/src/simd_cheb.rs`.

---

## 3b. Controllers, headsets and Steam

**Controllers.** `flutter_ui/lib/services/gamepad/` turns any pad into the focus
and shortcuts the keyboard already uses, so nothing is controller-only and the
buttons can be rebound. Linux reads `/dev/input/js*`, Windows reads XInput,
Android and macOS push readings over the platform channel (`onGamepad`).
`scripts/virtual_gamepad.py` plugs in a pretend Xbox pad on Linux.

Limits: one controller at a time. Without Steam, Windows sees only Xbox-type
pads. iPhone, iPad and Apple Vision Pro have no controller support yet. A
sandboxed Mac build may need the USB and Bluetooth entitlements (untested). The
snap needs `snap connect parabola:joystick`.

**Headsets (checked 2026-12-16).** None has been tried on hardware. "Flat" means
the normal app in a floating window.

| Headset | How PARABOLA gets there | Basis |
| :--- | :--- | :--- |
| Meta Quest 2, Pro, 3, 3S | Android app, flat | Declared in the manifest; the store needs a Quest-only build |
| Samsung Galaxy XR and other Android XR | Android app, flat, through Google Play | Google: 2D apps are compatible unless they need unsupported hardware |
| Steam Frame | Windows or Linux build (its controllers appear as a gamepad), or the arm64 APK | Valve: APKs run in its Lepton container |
| PICO 4, 4 Ultra | Android app, flat | PICO says its store takes 2D apps; store rules not found |
| HTC Vive Focus Vision | APK installed by hand, flat | HTC's manual has a 2D apps section |
| Index, Vive, Rift, Windows headsets through SteamVR | Desktop build, seen on SteamVR's desktop view | No VR build yet |
| Apple Vision Pro | iPad app, flat, plus PARABOLA Sky | `visionos/ParabolaSky/` |

**Steam.** Steam sells software as well as games. Valve's Deck and Frame
"Verified" reviews are for games only, but their rules are a good target: every
function from a controller, prompts that match the controller, and an on-screen
keyboard for text (asked for with `steam://open/keyboard`, as SDL does). Still
needed: a Steamworks account and app, depots, and a default controller layout.

**Immersive VR.** Flutter cannot draw in VR. The sky would be one more app on the
same Rust core, as on Vision Pro. OpenXR is the common interface: Valve lists
Unity, Unreal, Godot and custom engines, and Godot's vendor plugin covers Quest,
PICO and Android XR with a separate export for each.

---

## 4. Package metadata and how to verify it

### Android

```bash
# F-Droid: all three ABIs
./scripts/build_android_apk.sh --fdroid --unsigned \
  --abis arm64-v8a,armeabi-v7a,x86_64

# Play: AAB with 32/64-bit phones + Chromebooks
./scripts/build_android_apk.sh --play --unsigned
unzip -Z1 dist/play/PARABOLA-play-*-release.aab \
  | grep -E '^base/lib/(arm64-v8a|armeabi-v7a|x86_64)/libparabola\.so$'
```

`flutter_ui/android/app/build.gradle.kts` owns `minSdk`; the NDK script owns
`ANDROID_API_LEVEL` (default 24) and the 16 KB alignment flags.

### macOS / iOS

`grep MACOSX_DEPLOYMENT_TARGET flutter_ui/macos/Runner.xcodeproj/project.pbxproj`
must show `12.0`; `grep IPHONEOS_DEPLOYMENT_TARGET
flutter_ui/ios/Runner.xcodeproj/project.pbxproj` must show `15.0`.

### Windows

`flutter_ui/windows/packaging/AppxManifest.xml.template` declares
`Windows.Desktop MinVersion="10.0.17763.0"`.

### Linux

```bash
# Portable tarball ceiling (official releases build on ubuntu-22.04)
PARABOLA_MAX_GLIBC=2.35 scripts/audit_linux_glibc.sh --max 2.35 \
  dist/linux-bundle/flutter_ui \
  dist/linux-bundle/lib/libflutter_linux_gtk.so \
  dist/linux-bundle/lib/libparabola.so \
  dist/linux-bundle/parabola-cli \
  dist/linux-bundle/apheliond
```

`scripts/build_linux_bundle.sh` performs this audit automatically. On a host
newer than the ceiling, the script builds the Rust workspace in
`rust:1-bullseye`; the Flutter runner still inherits the host glibc, so use the
Ubuntu 22.04 release runner (or a matching container) when producing a
tarball for the public floor.

### Capability channel

```dart
final caps = await ParabolaPlatformService.instance.refreshPlatformCapabilities();
if (!caps.hasCamera) {
  // live camera QR entry stays hidden
}
```

`flutter_ui/test/platform_compatibility_test.dart` pins the camera gate and the
permissive fallback.

---

## 5. Deliberately not supported

* **Web/PWA** until a server-side core or a WASM ephemeris exists.
* **Android < 24, iOS < 15, macOS < 12, Windows < 10 1809**: below the
  Flutter/toolchain floor.
* **Ads on Linux, GitHub builds, or F-Droid**: the default and FOSS editions
  stay ad-free; this is a licensing boundary, not a device limit.
* **Deep-time ephemeris on TV-sized packages**: the full DE441 blob is desktop
  scale; a TV edition needs the smaller profile tracked in TODO §H.
