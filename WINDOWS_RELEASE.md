# PARABOLA — Windows Build & Microsoft Store Packaging Guide

PARABOLA supports two Windows distribution modes while keeping portable installs, unpacked executables, and sideloaded MSIX installs **100% ad-free**:

- **Portable / Standalone `.exe` & `.zip`**: Detected via `GetCurrentPackageFullName` returning `APPMODEL_ERROR_NO_PACKAGE` (`windows_standalone`) -> **never displays ads**.
- **Microsoft Store `.msix`**: Detected via Windows Runtime `Package::Current.SignatureKind == PackageSignatureKind::Store` (`microsoft_store`) -> enables a single non-personalized Dashboard supporter/ad banner that **users can turn off for free at any time** via the banner `×` button or `♥ Support PARABOLA`.

---

## 1. Cross-Compiled Native Core (Built from Linux via Zig)

On Linux, you can cross-compile the complete native Windows x64 Rust core (`parabola.dll` + standalone `parabola-cli.exe` with the full DE441 ephemeris embedded via `ephe_blob.S`):

```bash
./scripts/cross_build_windows_core.sh
```

This outputs:
- `dist/windows-x64-core/parabola.dll` (staged automatically into `flutter_ui/windows/prebuilt/x64/parabola.dll` for CMake bundling)
- `dist/windows-x64-core/parabola-cli.exe`

---

## 2. Full Flutter Windows Desktop GUI & Packaging (Run on Windows 10/11)

Because Flutter's Windows desktop runner (`flutter build windows`) links the MSVC Flutter Win32 embedding (`flutter_windows.dll` / C++20/17 runner), run the release script on Windows 10/11 with **Visual Studio 2022 ("Desktop development with C++")**, **Flutter**, and the **Windows 10/11 SDK** installed:

### Portable Ad-Free Build (`.exe` + `.zip`)
```powershell
.\scripts\build_windows_release.ps1
```
- Or skip native Rust compilation on Windows by using the Linux cross-compiled `flutter_ui\windows\prebuilt\x64\parabola.dll`:
```powershell
.\scripts\build_windows_release.ps1 -SkipRustBuild
```
Output: `dist\PARABOLA-Windows-x64-Portable.zip`

Register `.parabola` bundle files and `parabola://` deep links locally:
```powershell
.\scripts\register_windows_associations.ps1
```

### Microsoft Store MSIX Build (`.msix`)
1. Replace `-Publisher` and `-PackageName` with your Partner Center Store Identity values:
   ```powershell
   .\scripts\build_windows_release.ps1 `
     -Msix `
     -PackageName "DeptOfTheUnseen.PARABOLA" `
     -Publisher "CN=YOUR-PARTNER-CENTER-SUBJECT-ID" `
     -VersionQuad "1.0.0.0"
   ```
   Output: `dist\PARABOLA-Windows-x64-Store.msix` (Microsoft Partner Center re-signs uploaded `.msix` packages with `PackageSignatureKind_Store` automatically upon Store submission).
2. Optional local sideload test signing: pass `-CertPfxPath .\dev_cert.pfx -CertPassword ...`.

---

## 3. Pure-FOSS Sponsorship & Support Links

- **Donate / Sponsor Button**: Defaults to `https://patreon.com/departmentoftheunseen` alongside Ko-fi, Strike, Cash App (`$horrorpunkwizard`), and GitHub Sponsors (`SupportService` / `GetSupportLinks` intent).
- **100% Pure-FOSS & Ad-Free**: Windows portable `.zip` and `.msix` builds contain zero ads, zero ad-feed polling, and zero tracking SDKs.
