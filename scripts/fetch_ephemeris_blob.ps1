#!/usr/bin/env pwsh
# Windows counterpart of fetch_ephemeris_blob.sh that needs only PowerShell.
# Installs the ephemeris pinned in core\LaminarOne\ephe\EPHE_SOURCE, checking the
# manifest, every part and the whole file against their SHA-256.
$ErrorActionPreference = "Stop"
# The progress bar makes downloads many times slower in Windows PowerShell 5.1,
# which may also not offer TLS 1.2 by default.
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$EpheDir = (Resolve-Path (Join-Path $PSScriptRoot "../core/LaminarOne/ephe")).ProviderPath
$Blob = Join-Path $EpheDir "ephe_blob.bin"
$Temp = "$Blob.part"
$PartFile = "$Blob.shard.part"

$Pin = @{}
foreach ($line in [IO.File]::ReadAllLines((Join-Path $EpheDir "EPHE_SOURCE"))) {
    if ($line -match '^(\w+)=(.*)$') { $Pin[$Matches[1]] = $Matches[2].Trim() }
}
foreach ($key in "manifest_url", "manifest_sha256", "sha256") {
    if (-not $Pin[$key]) { throw "EPHE_SOURCE is missing $key=" }
}
# Every build profile is a slice of the full span, so only a full pin suits them all.
if ($Pin["profile"] -ne "full") { throw "EPHE_SOURCE pins the '$($Pin["profile"])' profile; Windows builds need 'full'." }

function Get-Sha256([string]$Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $stream = [IO.File]::OpenRead($Path)
    try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace("-", "").ToLowerInvariant() }
    finally { $stream.Dispose(); $sha.Dispose() }
}

function Save-Verified([string]$Url, [string]$Path, [string]$Sha) {
    if (-not $Url.StartsWith("https://")) { throw "Refusing a download that isn't https: $Url" }
    for ($try = 1; ; $try++) {
        try {
            Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing
            $got = Get-Sha256 $Path
            if ($got -ne $Sha) { throw "checksum mismatch (expected $Sha, got $got)" }
            return
        } catch {
            if ($try -ge 3) { throw "Could not download ${Url}: $($_.Exception.Message)" }
            Start-Sleep -Seconds 2
        }
    }
}

if ((Test-Path -LiteralPath $Blob) -and (Get-Sha256 $Blob) -eq $Pin["sha256"]) {
    Write-Host "==> Ephemeris already present and verified: $Blob"
    return
}

try {
    Save-Verified $Pin["manifest_url"] $PartFile $Pin["manifest_sha256"]
    $Manifest = [IO.File]::ReadAllText($PartFile) | ConvertFrom-Json
    $BaseUrl = if ($Pin["part_base_url"]) { $Pin["part_base_url"].TrimEnd("/") } else { $Pin["manifest_url"] -replace '/[^/]*$', '' }
    $Out = [IO.File]::Create($Temp)
    try {
        $n = 0
        foreach ($part in $Manifest.parts) {
            $n++
            Write-Host "==> Downloading the ephemeris, part $n of $(@($Manifest.parts).Count)"
            Save-Verified "$BaseUrl/$($part.name)" $PartFile $part.sha256
            $bytes = [IO.File]::ReadAllBytes($PartFile)
            $Out.Write($bytes, 0, $bytes.Length)
        }
    } finally { $Out.Dispose() }
    $got = Get-Sha256 $Temp
    if ($got -ne $Pin["sha256"]) { throw "Ephemeris checksum mismatch (expected $($Pin["sha256"]), got $got)" }
    Move-Item -LiteralPath $Temp -Destination $Blob -Force
} finally {
    Remove-Item -LiteralPath $Temp, $PartFile -Force -ErrorAction SilentlyContinue
}
Write-Host "==> Installed the verified ephemeris: $Blob"
