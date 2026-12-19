#!/usr/bin/env pwsh
param(
    [ValidateSet("full", "historical", "modern", "satellites")]
    [string]$EpheProfile = "full",
    [switch]$Msix,
    [switch]$SkipRustBuild,
    [string]$PackageName = "DeptOfTheUnseen.PARABOLA",
    [string]$Publisher = "CN=Department of the Unseen",
    [string]$PublisherDisplayName = "Department of the Unseen",
    [string]$VersionQuad = "",
    [string]$CertPfxPath = "",
    [string]$CertPassword = "",
    [string]$DonateUrl = "",
    # The SDK's bin\<version> folder; build_windows.ps1 passes the one it found.
    [string]$WindowsKitBin = "${env:ProgramFiles(x86)}\Windows Kits\10\bin"
)

$ErrorActionPreference = "Stop"

$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
# Native build: cargo and Flutter both target the host CPU (x64 or ARM64).
$Arch = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "arm64" } else { "x64" }
$env:PARABOLA_EPHE_PROFILE = $EpheProfile
Set-Location $RootDir

# MSIX version must track pubspec.yaml (`version: 1.0.0+1` -> 1.0.0.1) so the
# Store package and the app itself never disagree.
if ([string]::IsNullOrWhiteSpace($VersionQuad)) {
    $PubspecLine = Select-String -Path (Join-Path $RootDir "flutter_ui\pubspec.yaml") -Pattern '^version:\s*([0-9][^\s]*)' | Select-Object -First 1
    if ($null -eq $PubspecLine) { throw "Could not read version from flutter_ui/pubspec.yaml" }
    $Semver = $PubspecLine.Matches[0].Groups[1].Value
    $Core = $Semver
    $Build = "0"
    if ($Semver -match '^([0-9.]+)\+(\d+)$') {
        $Core = $Matches[1]
        $Build = $Matches[2]
    }
    $VersionQuad = "$Core.$Build"
    Write-Host "==> MSIX package version derived from pubspec: $VersionQuad"
}

if (-not $SkipRustBuild) {
    Write-Host "==> Building Rust core parabola.dll & parabola.exe (profile: $EpheProfile)..."
    # blaze first when installed; cargo otherwise. Both accept the same flags.
    $RustTool = if (Get-Command blaze -ErrorAction SilentlyContinue) { "blaze" } else { "cargo" }
    # Stop on failure: an older parabola.dll in target\ would be packaged instead.
    & $RustTool build --release -p parabola_cli --lib
    if ($LASTEXITCODE -ne 0) { throw "Building parabola.dll failed with exit code $LASTEXITCODE" }
    & $RustTool build --release -p parabola_cli --bin parabola
    if ($LASTEXITCODE -ne 0) { throw "Building parabola.exe failed with exit code $LASTEXITCODE" }
}

$DllCandidates = @(
    (Join-Path $RootDir "target\release\parabola.dll"),
    (Join-Path $RootDir "flutter_ui\windows\prebuilt\$Arch\parabola.dll")
)
$DllSource = $DllCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($null -eq $DllSource) {
    throw "Expected parabola.dll not found. Run cargo build --release -p parabola_cli --lib or ./scripts/cross_build_windows_core.sh first."
}

$PrebuiltDir = Join-Path $RootDir "flutter_ui\windows\prebuilt\$Arch"
New-Item -ItemType Directory -Path $PrebuiltDir -Force | Out-Null
Copy-Item -Path $DllSource -Destination (Join-Path $PrebuiltDir "parabola.dll") -Force

# Same release identity as scripts/lib/build_common.sh: pubspec version,
# commit-count build number, short source hash.
$VersionName = (Select-String -Path (Join-Path $RootDir "flutter_ui\pubspec.yaml") -Pattern '^version:\s*(\d+\.\d+\.\d+)').Matches[0].Groups[1].Value
$BuildNumber = if ($env:PARABOLA_BUILD_NUMBER) { $env:PARABOLA_BUILD_NUMBER } else { (git -C $RootDir rev-list --count HEAD).Trim() }
$GitSha = (git -C $RootDir rev-parse --short=8 HEAD).Trim()
$DartDefines = @(
    "--build-name=$VersionName", "--build-number=$BuildNumber",
    "--dart-define=PARABOLA_VERSION=$VersionName",
    "--dart-define=PARABOLA_BUILD_NUMBER=$BuildNumber",
    "--dart-define=PARABOLA_GIT_SHA=$GitSha"
)
if (-not [string]::IsNullOrWhiteSpace($DonateUrl)) {
    $DartDefines += "--dart-define=PARABOLA_DONATE_URL=$DonateUrl"
}
if ($env:PARABOLA_EDITION -in @("store", "steam")) {
    $DartDefines += "--dart-define=PARABOLA_EDITION=$($env:PARABOLA_EDITION)"
}

Set-Location (Join-Path $RootDir "flutter_ui")
flutter pub get
if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed with exit code $LASTEXITCODE" }
flutter build windows --release @DartDefines
if ($LASTEXITCODE -ne 0) { throw "flutter build windows failed with exit code $LASTEXITCODE" }

$RunnerReleaseDir = Get-ChildItem -Path (Join-Path $RootDir "flutter_ui\build\windows") -Recurse -Directory -Filter "Release" |
    Where-Object { (Test-Path (Join-Path $_.FullName "parabola.exe")) -or (Test-Path (Join-Path $_.FullName "flutter_ui.exe")) } |
    Select-Object -First 1

if ($null -eq $RunnerReleaseDir) {
    throw "Could not locate Windows Release output directory under flutter_ui\build\windows."
}

Copy-Item -Path $DllSource -Destination (Join-Path $RunnerReleaseDir.FullName "parabola.dll") -Force
Write-Host "==> Staged parabola.dll in $($RunnerReleaseDir.FullName)"

$CliSource = @(
    (Join-Path $RootDir "target\release\parabola.exe"),
    (Join-Path $RootDir "dist\windows-x64-core\parabola-cli.exe")
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($null -ne $CliSource) {
    Copy-Item -Path $CliSource -Destination (Join-Path $RunnerReleaseDir.FullName "parabola-cli.exe") -Force
}

# Clean checkouts carry no ephe_blob.bin (gitignored, ~124 MiB). Provision it
# from the published SHA-256-verified shards with ensure_ephemeris_blob.sh,
# which runs under Git Bash on Windows runners.
$EpheBlobSource = Join-Path $RootDir "core\LaminarOne\ephe\ephe_blob.bin"
Write-Host "==> Ensuring the ephemeris blob (profile: $EpheProfile)..."
$EnsureScript = (Join-Path $RootDir "scripts\ensure_ephemeris_blob.sh").Replace("\", "/")
try {
    & bash $EnsureScript --profile $EpheProfile
    if ($LASTEXITCODE -ne 0) { throw "ensure_ephemeris_blob.sh exited with $LASTEXITCODE" }
} catch {
    throw "Could not provision the pinned ephemeris blob: $($_.Exception.Message)"
}
if (Test-Path $EpheBlobSource) {
    # External ephe_blob.bin ensures MSVC-built parabola.dll also resolves full DE441 zero-copy mmap.
    Copy-Item -Path $EpheBlobSource -Destination (Join-Path $RunnerReleaseDir.FullName "ephe_blob.bin") -Force
    Write-Host "==> Copied ephe_blob.bin ($([math]::Round((Get-Item $EpheBlobSource).Length / 1MB, 2)) MiB)"
}

$DistDir = Join-Path $RootDir "dist"
New-Item -ItemType Directory -Path $DistDir -Force | Out-Null

if ($env:PARABOLA_EDITION -eq "steam") {
    # SteamPipe uploads a plain folder. The CLI stays out: it has a donation menu.
    $SteamDir = Join-Path $DistDir "steam\windows-$Arch"
    if (Test-Path $SteamDir) { Remove-Item $SteamDir -Recurse -Force }
    New-Item -ItemType Directory -Path $SteamDir -Force | Out-Null
    Copy-Item -Path (Join-Path $RunnerReleaseDir.FullName "*") -Destination $SteamDir -Recurse -Force
    Remove-Item (Join-Path $SteamDir "parabola-cli.exe") -Force -ErrorAction SilentlyContinue
    Write-Host "==> Steam folder ready: $SteamDir"
    exit 0
}

$ZipOut = Join-Path $DistDir "PARABOLA-Windows-$Arch-Portable.zip"
if (Test-Path $ZipOut) { Remove-Item $ZipOut -Force }
Compress-Archive -Path (Join-Path $RunnerReleaseDir.FullName "*") -DestinationPath $ZipOut
Write-Host "==> Portable ad-free ZIP ready: $ZipOut"

if ($Msix) {
    $ExeItem = Get-ChildItem -Path $RunnerReleaseDir.FullName -Filter "*.exe" |
        Where-Object { $_.Name -ne "parabola-cli.exe" } |
        Select-Object -First 1
    if ($null -eq $ExeItem) {
        throw "Could not determine main Flutter runner .exe inside $($RunnerReleaseDir.FullName)."
    }

    $MsixStage = Join-Path $DistDir "msix_stage"
    if (Test-Path $MsixStage) { Remove-Item $MsixStage -Recurse -Force }
    New-Item -ItemType Directory -Path $MsixStage -Force | Out-Null
    Copy-Item -Path (Join-Path $RunnerReleaseDir.FullName "*") -Destination $MsixStage -Recurse -Force

    $PackAssetsSrc = Join-Path $RootDir "flutter_ui\windows\packaging\Assets"
    $PackAssetsDst = Join-Path $MsixStage "Assets"
    if (Test-Path $PackAssetsSrc) {
        Copy-Item -Path $PackAssetsSrc -Destination $MsixStage -Recurse -Force
    } else {
        New-Item -ItemType Directory -Path $PackAssetsDst -Force | Out-Null
    }

    $TemplatePath = Join-Path $RootDir "flutter_ui\windows\packaging\AppxManifest.xml.template"
    $ManifestContent = Get-Content -Path $TemplatePath -Raw
    $ManifestContent = $ManifestContent `
        -replace "__PACKAGE_NAME__", $PackageName `
        -replace "__PUBLISHER__", $Publisher `
        -replace "__PUBLISHER_DISPLAY_NAME__", $PublisherDisplayName `
        -replace "__VERSION_QUAD__", $VersionQuad `
        -replace "__EXECUTABLE_NAME__", $ExeItem.Name `
        -replace "__PROCESSOR_ARCH__", $Arch
    Set-Content -Path (Join-Path $MsixStage "AppxManifest.xml") -Value $ManifestContent -Encoding UTF8

    $MakeAppx = Get-ChildItem -Path $WindowsKitBin -Recurse -Filter "makeappx.exe" -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match "\\x64\\" } |
        Sort-Object FullName -Descending |
        Select-Object -First 1
    if ($null -eq $MakeAppx) {
        throw "Windows 10/11 SDK makeappx.exe not found under Program Files (x86)\Windows Kits\10\bin."
    }

    $MsixOut = Join-Path $DistDir "PARABOLA-Windows-$Arch-Store.msix"
    if (Test-Path $MsixOut) { Remove-Item $MsixOut -Force }
    & $MakeAppx.FullName pack /d $MsixStage /p $MsixOut /o
    if ($LASTEXITCODE -ne 0) {
        throw "makeappx pack failed with exit code $LASTEXITCODE"
    }

    if (-not [string]::IsNullOrWhiteSpace($CertPfxPath) -and (Test-Path $CertPfxPath)) {
        $SignTool = Get-ChildItem -Path $WindowsKitBin -Recurse -Filter "signtool.exe" -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match "\\x64\\" } |
            Sort-Object FullName -Descending |
            Select-Object -First 1
        if ($null -eq $SignTool) {
            throw "Windows SDK signtool.exe not found."
        }
        $SignArgs = @("sign", "/fd", "SHA256", "/f", $CertPfxPath)
        if (-not [string]::IsNullOrWhiteSpace($CertPassword)) {
            $SignArgs += @("/p", $CertPassword)
        }
        $SignArgs += $MsixOut
        & $SignTool.FullName @SignArgs
        if ($LASTEXITCODE -ne 0) {
            throw "signtool failed with exit code $LASTEXITCODE"
        }
    }

    Write-Host "==> Microsoft Store MSIX ready: $MsixOut"
}

Write-Host "==> Windows release complete. Optional portable associations: .\scripts\register_windows_associations.ps1"
