# PARABOLA — iOS Release & Verification Guide

All iOS native integrations, Rust static-library linking (`libparabola.a`), deep links (`parabola://`), launcher/splash assets, Camera/Photos/Files QR scanning, Case Media picking, QuickLook preview, and OS Share Sheet support are wired under `flutter_ui/ios/`. Because Apple's iOS SDK and code-signing toolchain only run on macOS, compile and archive from macOS using the steps below.

---

## 1. Prerequisites on macOS

1. **Xcode** (15+ recommended) with Command Line Tools accepted:
   ```bash
   sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -runFirstLaunch
   ```
2. **Rust toolchain** (`rustup` + `cargo`) with iOS targets installed:
   ```bash
   rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
   ```
3. **Flutter SDK** on `PATH` (`flutter doctor -v` passing for iOS toolchain).

No CocoaPods (`pod install`) are required when Swift Package Manager is enabled (Flutter's default in 3.50+). PARABOLA's iOS build uses zero ad SDKs or proprietary tracking libraries.

---

## 2. Running on iOS Simulator or Physical iPhone

- **Simulator**:
  ```bash
  ./scripts/build_ios_release.sh --simulator
  cd flutter_ui && flutter run
  ```
- **Physical iPhone (USB/Wi-Fi)**:
  1. Open `flutter_ui/ios/Runner.xcworkspace` in Xcode.
  2. Select target **Runner** -> **Signing & Capabilities** -> pick your **Team** (`science.deptoftheunseen.parabola` is preconfigured as the bundle identifier; change it only if your Apple Developer account requires a unique bundle ID).
  3. Run from Xcode or CLI:
     ```bash
     cd flutter_ui && flutter run --release
     ```

Xcode automatically invokes `scripts/xcode_build_rust_ios.sh` (via the **Build Rust Core** build phase) to compile the matching `aarch64-apple-ios` or simulator slice into `flutter_ui/ios/Frameworks/libparabola.a` and force-loads all 14 FFI symbols (`Flutter/ParabolaRust.xcconfig`).

---

## 3. Building the Release `.ipa` Archive (TestFlight / App Store / Ad-Hoc)

- **Signed IPA (requires Apple Team configured in Xcode)**:
  ```bash
  ./scripts/build_ios_release.sh --ipa
  ```
  Outputs to `flutter_ui/build/ios/ipa/*.ipa` (upload via Transporter app or `xcrun altool` / Xcode Organizer).
- **Unsigned Release `.app` Verification (before setting signing credentials)**:
  ```bash
  ./scripts/build_ios_release.sh --ipa --no-codesign
  ```
- **Optional Universal `ParabolaCore.xcframework`**:
  ```bash
  ./scripts/build_ios_release.sh --xcframework --no-codesign
  ```

---

## 4. Testing PARABOLA Integrations on iOS

- **QR Share & Live Scan**:
  - Open any chart or case and tap the QR icon to display single or animated multipart `parabola://v1/...` QR codes, export a `1024×1180` QR PNG card (`Share QR Image`), or share/copy the URI (`Share Link` / `Copy Code`).
  - Tap the QR scanner icon on the Dashboard or Case Workspace menu to open `ParabolaQrScannerViewController` (`AVFoundation` live camera + `CoreImage` / Rust `rqrr` photo/file fallback; on Simulator, where no camera exists, the fallback sheet opens directly so you can test **Pick QR Image**).
- **`parabola://` Deep Links (Simulator CLI test)**:
  ```bash
  xcrun simctl openurl booted "parabola://v1/s/<hash8>/<encoded>"
  ```
- **Case Media Picker, QuickLook & Files App**:
  - Inside any Case -> **Media** -> **Attach File** -> **Choose Files from Device** lets you pick multiple images (`Photo Library`) or PDFs/documents (`Browse Files`), open them natively in-app via Apple `QuickLook`, and share them via the iOS Share Sheet.
  - Vault data persists inside `<App Documents>/PARABOLA_VAULT/cases` (`UIFileSharingEnabled = YES` exposes it in Finder and the iOS Files app).

---

## 5. Pure-FOSS Sustainability & Support
- PARABOLA iOS ships **100% ad-free** across App Store, TestFlight, AltStore, and sideload builds.
- Users can optionally support development from **Support PARABOLA** via Patreon, Ko-fi, Strike, Cash App (`$horrorpunkwizard`), or GitHub Sponsors (`SupportService` / `GetSupportLinks`).
