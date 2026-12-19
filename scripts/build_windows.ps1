#!/usr/bin/env pwsh
<#
.SYNOPSIS
    Builds the full Windows version of PARABOLA on any Windows 10/11 PC.

.DESCRIPTION
    Finds Git, Python, Rust, Flutter, Visual Studio and the Windows SDK wherever
    they are installed, then runs build_windows_release.ps1 with those paths.
    Nothing is installed and your saved PATH is not changed. If something is
    missing, it lists everything missing at once and how to get it.

    Output: dist\PARABOLA-Windows-<x64|arm64>-Portable.zip (app, command-line
    tool and full ephemeris).

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build_windows.ps1
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build_windows.ps1 -CheckOnly
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File scripts\build_windows.ps1 -FlutterRoot D:\sdk\flutter -Msix
#>
param(
    # Find the tools and print them, but build nothing.
    [switch]$CheckOnly,
    # Also make the Microsoft Store package.
    [switch]$Msix,
    # Use these folders instead of searching.
    [string]$FlutterRoot = $env:FLUTTER_ROOT,
    [string]$GitRoot = "",
    [string]$PythonRoot = "",
    [string]$CargoBin = ""
)

# Keep this file plain ASCII: Windows PowerShell 5.1 misreads anything else.
$ErrorActionPreference = "Stop"
$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$Arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }
$Missing = New-Object System.Collections.Generic.List[string]

# First line a program prints, or "" if it fails. 5.1 turns any stderr output
# into an exception under "Stop", hence the local "Continue".
function Get-Output([string]$Exe, [string[]]$Arguments) {
    $ErrorActionPreference = "Continue"
    try { $out = & $Exe @Arguments 2>$null } catch { return "" }
    if ($LASTEXITCODE -ne 0) { return "" }
    return "$($out | Select-Object -First 1)".Trim()
}

# Folders holding $Name on PATH. The Store's fake python.exe is dropped later by running it.
function Get-PathFolders([string]$Name) {
    Get-Command $Name -All -CommandType Application -ErrorAction SilentlyContinue |
        ForEach-Object { Split-Path $_.Source }
}

function Get-RegistryValue([string[]]$Keys, [string]$Name) {
    foreach ($k in $Keys) {
        Get-ItemProperty -Path $k -ErrorAction SilentlyContinue | ForEach-Object { $_.$Name }
    }
}

# First folder that passes the test. Empty and unreadable ones are skipped.
function Find-Folder([string[]]$Folders, [scriptblock]$Test) {
    foreach ($f in $Folders) {
        if ([string]::IsNullOrWhiteSpace($f) -or -not (Test-Path -LiteralPath $f)) { continue }
        if (& $Test $f) { return (Resolve-Path -LiteralPath $f).ProviderPath.TrimEnd('\') }
    }
    return ""
}

# Places people unpack SDKs, on every fixed drive.
function Get-SdkParents {
    $drives = [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq "Fixed" -and $_.IsReady } |
        ForEach-Object { $_.RootDirectory.FullName }
    foreach ($base in @($env:USERPROFILE, $env:LOCALAPPDATA, $env:ProgramFiles, (Split-Path $RootDir)) + $drives) {
        if ([string]::IsNullOrWhiteSpace($base)) { continue }
        $base
        foreach ($sub in "src", "dev", "develop", "development", "tools", "sdk", "sdks", "Documents", "Downloads") {
            Join-Path $base $sub
        }
    }
}

Write-Host "==> Looking for build tools ($Arch)..."

# Git: also provides the bash that fetches the ephemeris. System32\bash.exe is WSL, not this one.
$git = Find-Folder (@($GitRoot) +
    (Get-RegistryValue "HKLM:\SOFTWARE\GitForWindows", "HKCU:\SOFTWARE\GitForWindows" "InstallPath") +
    (Get-PathFolders "git.exe" | ForEach-Object { Split-Path $_; Split-Path (Split-Path $_ ) }) +
    "$env:ProgramFiles\Git" + "$env:LOCALAPPDATA\Programs\Git" + "$env:USERPROFILE\scoop\apps\git\current") {
    param($f) (Test-Path "$f\bin\bash.exe") -and (Test-Path "$f\cmd\git.exe") }
if (-not $git) {
    $Missing.Add("Git for Windows:    winget install --id Git.Git -e")
} elseif (-not (Get-Output "$git\cmd\git.exe" "-C", $RootDir, "rev-parse", "HEAD")) {
    $Missing.Add("Git history:        use 'git clone', not a ZIP download. If this is a clone another user made, run: git config --global --add safe.directory '$($RootDir.Replace('\', '/'))'")
}

# Python: run each one, because the Microsoft Store puts a fake python.exe on PATH.
$python = Find-Folder (@($PythonRoot) +
    (Get-PathFolders "python.exe") +
    (Get-RegistryValue "HKCU:\SOFTWARE\Python\PythonCore\*\InstallPath", "HKLM:\SOFTWARE\Python\PythonCore\*\InstallPath" "(default)") +
    (Get-ChildItem "$env:LOCALAPPDATA\Programs\Python\Python3*", "$env:ProgramFiles\Python3*" -Directory -ErrorAction SilentlyContinue |
        Sort-Object Name -Descending | ForEach-Object { $_.FullName })) {
    param($f) (Test-Path "$f\python.exe") -and (Get-Output "$f\python.exe" "-c", "import sys; print(sys.version_info[0])") -eq "3" }
if (-not $python) { $Missing.Add("Python 3:           winget install --id Python.Python.3.12 -e") }

# Rust: needs the Microsoft toolchain, and at least the version in Cargo.toml.
$needRust = [version](Select-String -Path (Join-Path $RootDir "Cargo.toml") -Pattern '^rust-version\s*=\s*"([\d.]+)"').Matches[0].Groups[1].Value
$cargoHome = if ($env:CARGO_HOME) { "$env:CARGO_HOME\bin" } else { "$env:USERPROFILE\.cargo\bin" }
$cargo = Find-Folder (@($CargoBin, $cargoHome) + (Get-PathFolders "cargo.exe")) {
    param($f) (Test-Path "$f\cargo.exe") -and (Test-Path "$f\rustc.exe") }
$rustVersion = ""
if (-not $cargo) {
    $Missing.Add("Rust:               winget install --id Rustlang.Rustup -e")
} else {
    $rustArch = if ($Arch -eq "arm64") { "aarch64" } else { "x86_64" }
    $toolchain = "stable-$rustArch-pc-windows-msvc"
    # Ask rustup what it has: running rustc could make it download a toolchain.
    if (Test-Path "$cargo\rustup.exe") {
        $rustVersion = Get-Output "$cargo\rustup.exe" "run", $toolchain, "rustc", "--version"
    } elseif ((Get-Output "$cargo\rustc.exe" "--print", "sysroot") -notmatch 'windows-gnu') {
        $rustVersion = Get-Output "$cargo\rustc.exe" "--version"
    }
    if ($rustVersion -notmatch '^rustc (\d+\.\d+\.\d+)' -or [version]$Matches[1] -lt $needRust) {
        $Missing.Add("Rust $needRust+ (MSVC):  rustup toolchain install $toolchain   (found: $(if ($rustVersion) { $rustVersion } else { 'none' }))")
    }
}

# Flutter: a package manager's shim has no bin\flutter.bat beside its engine folder, so test for both.
$isFlutter = { param($f) (Test-Path "$f\bin\flutter.bat") -and (Test-Path "$f\packages\flutter\pubspec.yaml") }
$flutter = Find-Folder (@($FlutterRoot) +
    (Get-PathFolders "flutter.bat" | ForEach-Object { Split-Path $_ }) +
    "$env:USERPROFILE\fvm\default" + "$env:USERPROFILE\scoop\apps\flutter\current" + "$env:SystemDrive\tools\flutter" +
    (Get-SdkParents | ForEach-Object { Join-Path $_ "flutter" })) $isFlutter
if (-not $flutter) { $Missing.Add("Flutter:            https://docs.flutter.dev/install (or pass -FlutterRoot <folder>)") }

# Visual Studio: its installer always puts vswhere here, whatever drive VS itself is on.
$vc = if ($Arch -eq "arm64") { "Microsoft.VisualStudio.Component.VC.Tools.ARM64" } else { "Microsoft.VisualStudio.Component.VC.Tools.x86.x64" }
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$vs = if (Test-Path $vswhere) {
    Get-Output $vswhere "-latest", "-products", "*", "-requires", $vc, "Microsoft.VisualStudio.Component.VC.CMake.Project", "-property", "installationPath"
}
if (-not $vs) { $Missing.Add("Visual Studio C++:  winget install --id Microsoft.VisualStudio.2022.BuildTools -e --override ""--passive --add Microsoft.VisualStudio.Workload.VCTools --add $vc --includeRecommended""") }

# Windows SDK: the registry knows the folder. Use the newest version with headers, and makeappx for -Msix.
$kitRoots = @(Get-RegistryValue "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows Kits\Installed Roots", "HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots" "KitsRoot10") +
    "${env:ProgramFiles(x86)}\Windows Kits\10"
$kitVersions = foreach ($k in $kitRoots) {
    if ($k -and (Test-Path "$k\bin")) {
        Get-ChildItem "$k\bin" -Directory | Where-Object { $_.Name -match '^10\.[\d.]+$' } |
            Sort-Object { [version]$_.Name } -Descending | ForEach-Object { $_.FullName }
    }
}
$kitBin = Find-Folder $kitVersions {
    param($f) ((Test-Path "$f\x64\makeappx.exe") -or -not $Msix) -and (Test-Path (Join-Path (Split-Path (Split-Path $f)) "Include\$(Split-Path $f -Leaf)\um\windows.h")) }
if (-not $kitBin) { $Missing.Add("Windows SDK:        winget install --id Microsoft.WindowsSDK.10.0.26100 -e") }

foreach ($t in @(("Git", $git), ("Python", $python), ("Rust", $cargo), ("Flutter", $flutter), ("Visual Studio", $vs), ("Windows SDK", $kitBin))) {
    Write-Host ("    {0,-14} {1}" -f $t[0], $(if ($t[1]) { $t[1] } else { "NOT FOUND" }))
}

if ($RootDir.StartsWith("\\")) { $Missing.Add("A local copy:       Flutter can't build from a network path. Clone the project onto a local drive.") }
if ($RootDir -match '[^\x20-\x7E]') { Write-Warning "The project path has non-English characters, which can break the C++ build: $RootDir" }
if ($RootDir.Length -gt 90) { Write-Warning "The project path is long ($($RootDir.Length) characters). If files go missing during the build, move it somewhere short, such as C:\src\parabola." }

if ($Missing.Count -gt 0) {
    Write-Host "`nMissing. Install these, open a new PowerShell window, and run this again:"
    $Missing | ForEach-Object { Write-Host "  - $_" }
    exit 1
}
if ($CheckOnly) { Write-Host "==> Everything needed is here."; exit 0 }

# Undone at the end. Git\bin goes first so `bash` is Git's, and the Store's
# fake python3 is dropped unless the real Python lives there.
$rest = $env:PATH -split ';' | Where-Object { $_ -and ($_ -notlike '*\Microsoft\WindowsApps*' -or $_.TrimEnd('\') -eq $python) }
$oldPath = $env:PATH
$oldToolchain = $env:RUSTUP_TOOLCHAIN
$env:PATH = (@("$git\bin", "$git\cmd", $python, $cargo, "$flutter\bin") + $rest) -join ';'
if (Test-Path "$cargo\rustup.exe") { $env:RUSTUP_TOOLCHAIN = $toolchain }

# Clones made before .gitattributes have Windows line endings here, which bash rejects.
Get-ChildItem (Join-Path $RootDir "scripts\*.sh"), (Join-Path $RootDir "scripts\lib\*.sh"), (Join-Path $RootDir "core\LaminarOne\ephe\EPHE_*") |
    ForEach-Object {
        $text = [IO.File]::ReadAllText($_.FullName)
        if ($text.Contains("`r`n")) { [IO.File]::WriteAllText($_.FullName, $text.Replace("`r`n", "`n")) }
    }

$here = Get-Location
try {
    & (Join-Path $PSScriptRoot "build_windows_release.ps1") -EpheProfile full -Msix:$Msix -WindowsKitBin $kitBin
} finally {
    $env:PATH = $oldPath
    $env:RUSTUP_TOOLCHAIN = $oldToolchain
    Set-Location $here
}
