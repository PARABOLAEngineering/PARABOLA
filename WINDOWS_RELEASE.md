# PARABOLA — Windows Build & Microsoft Store Packaging Guide

PARABOLA ships for Windows as a portable `.exe`/`.zip` and as a Microsoft Store `.msix`.

Whether a copy can show ads depends on the edition it is built as, not on how it is packaged:

- **Default build** (either package): **no ads and no ad code**.
- **Store edition** (`PARABOLA_EDITION=store` with the overlay from [`editions/store/README.md`](editions/store/README.md)): can show small sponsor placements. They are **off until the person says yes**, and can be turned off again at any time under `♥ Support PARABOLA` or from the menu on each placement.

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
Start here. This finds Git, Python, Rust, Flutter, Visual Studio and the Windows SDK wherever they are installed, lists anything missing, then builds:
```powershell
powershell -ExecutionPolicy Bypass -File scripts\build_windows.ps1              # add -Msix for the Store package
powershell -ExecutionPolicy Bypass -File scripts\build_windows.ps1 -CheckOnly   # only look for the tools
```
If it picks the wrong copy of a tool, pass `-FlutterRoot`, `-GitRoot`, `-PythonRoot` or `-CargoBin`.

When every tool is already on `PATH` (as in CI), call the release script directly:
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
- **Ads**: default `.zip` and `.msix` builds contain no ads and no ad or tracking SDKs. Only the store edition can show them, after the person says yes; [`PRIVACY.md`](PRIVACY.md) says what is sent.
