# PARABOLA — iOS Release & Verification Guide

All iOS native integrations, Rust static-library linking (`libparabola.a`), deep links (`parabola://`), launcher/splash assets, Camera/Photos/Files QR scanning, Case Media picking, QuickLook preview, and OS Share Sheet support are wired under `flutter_ui/ios/`. Because Apple's iOS SDK and code-signing toolchain only run on macOS, compile and archive from macOS using the steps below.

---

## 1. Prerequisites on macOS

1. **Xcode** (15+ recommended) with Command Line Tools accepted:
   ```bash
   sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
   sudo xcodebuild -runFirstLaunch
   ```
   If you cannot use `sudo` (for example a portable toolchain), point the
   build at a full Xcode instead of the Command Line Tools:
   ```bash
   export DEVELOPER_DIR=/path/to/Xcode.app/Contents/Developer
   ```
   The release scripts also detect a full Xcode automatically.
2. **Rust toolchain** (`rustup` + `cargo`) with iOS targets installed:
   ```bash
   rustup target add aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
   ```
3. **Flutter SDK** on `PATH` (`flutter doctor -v` passing for iOS toolchain).

No CocoaPods (`pod install`) are required when Swift Package Manager is enabled (Flutter's default in 3.50+). PARABOLA's default iOS build uses zero ad SDKs or proprietary tracking libraries.

**Never create a new Xcode project.** All native targets already live in
`flutter_ui/ios/Runner.xcodeproj`; a new project inside the repo produces an
empty app without the Runner target, Rust core, or plugins. Open the existing
workspace instead — on a portable toolchain use the helper script:
```bash
./scripts/open_xcode_project.sh ios    # opens the real Runner.xcworkspace
```

---

## 2. Running on iOS Simulator or Physical iPhone

- **Simulator**:
  ```bash
  ./scripts/build_ios_release.sh --simulator
  cd flutter_ui && flutter run
  ```
- **Physical iPhone (USB/Wi-Fi)**:
  1. Open `flutter_ui/ios/Runner.xcworkspace` in Xcode (or run `./scripts/open_xcode_project.sh ios`).
  2. Signing is already wired: target **Runner** -> **Signing & Capabilities** shows
     `CODE_SIGN_STYLE = Automatic` and the Personal Team `UKRJKWK53L`. If you
     switch Apple IDs, change **Team** there (or edit `DEVELOPMENT_TEAM` in
     `flutter_ui/ios/Runner.xcodeproj/project.pbxproj`).
     `science.deptoftheunseen.parabola` is the bundle identifier (reverse-DNS
     organization prefix + app name). The displayed name is `PARABOLA`
     (`CFBundleDisplayName`); the identifier itself stays lowercase because
     Android namespaces are lowercase Java packages.
  3. Run from Xcode or CLI:
     ```bash
     cd flutter_ui && flutter run --release
     ```

Free (Personal Team) signing expires after 7 days and supports only a small
number of App IDs; a paid Apple Developer membership removes both limits and
is required for TestFlight/App Store uploads.

**Troubleshooting — "Missing package product 'FlutterGeneratedPluginSwiftPackage'"**:
Xcode was opened before Flutter generated
`ios/Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage` (it is
gitignored and rebuilt by Flutter), or its package cache is stale. Close Xcode,
remove stale DerivedData (`rm -rf ~/Library/Developer/Xcode/DerivedData/Runner-*`),
run `cd flutter_ui && flutter build ios --simulator` once, then reopen
`flutter_ui/ios/Runner.xcworkspace` via `./scripts/open_xcode_project.sh ios`.
Never create a new Xcode project.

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

## 5. Sustainability & Support
- The default build, made with the steps above, has **no ads and no ad code**.
- An App Store build made with the store edition ([`editions/store/README.md`](editions/store/README.md)) adds Google AdMob. Its placements are off until the person says yes and can be turned off again at any time; [`PRIVACY.md`](PRIVACY.md) says what is sent if they do.
- Users can optionally support development from **Support PARABOLA** via Patreon, Ko-fi, Strike, Cash App (`$horrorpunkwizard`), or GitHub Sponsors (`SupportService` / `GetSupportLinks`).
