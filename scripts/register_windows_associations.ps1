#!/usr/bin/env pwsh
param(
    [string]$ExecutablePath = ""
)

$ErrorActionPreference = "Stop"
$RootDir = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path

if ([string]::IsNullOrWhiteSpace($ExecutablePath)) {
    $Candidate = Get-ChildItem -Path (Join-Path $RootDir "flutter_ui\build\windows") -Recurse -File |
        Where-Object { $_.Name -eq "parabola.exe" -or $_.Name -eq "flutter_ui.exe" } |
        Select-Object -First 1
    if ($null -eq $Candidate) {
        throw "Could not find PARABOLA Windows executable. Pass -ExecutablePath explicitly or run build_windows_release.ps1 first."
    }
    $ExecutablePath = $Candidate.FullName
}

$ExecutablePath = (Resolve-Path $ExecutablePath).Path
$ClassesRoot = "HKCU:\Software\Classes"

# Register .parabola extension -> Parabola.Bundle
New-Item -Path "$ClassesRoot\.parabola" -Force | Out-Null
Set-ItemProperty -Path "$ClassesRoot\.parabola" -Name "(Default)" -Value "Parabola.Bundle"
Set-ItemProperty -Path "$ClassesRoot\.parabola" -Name "Content Type" -Value "application/vnd.parabola+json"

New-Item -Path "$ClassesRoot\Parabola.Bundle" -Force | Out-Null
Set-ItemProperty -Path "$ClassesRoot\Parabola.Bundle" -Name "(Default)" -Value "PARABOLA Astrology Bundle"
New-Item -Path "$ClassesRoot\Parabola.Bundle\DefaultIcon" -Force | Out-Null
Set-ItemProperty -Path "$ClassesRoot\Parabola.Bundle\DefaultIcon" -Name "(Default)" -Value "`"$ExecutablePath`",0"
New-Item -Path "$ClassesRoot\Parabola.Bundle\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path "$ClassesRoot\Parabola.Bundle\shell\open\command" -Name "(Default)" -Value "`"$ExecutablePath`" `"%1`""

# Register parabola:// custom URI scheme for Quick Share / deep links
New-Item -Path "$ClassesRoot\parabola" -Force | Out-Null
Set-ItemProperty -Path "$ClassesRoot\parabola" -Name "(Default)" -Value "URL:PARABOLA Astrology Protocol"
New-Item -Path "$ClassesRoot\parabola" -Name "URL Protocol" -Force -ErrorAction SilentlyContinue | Out-Null
New-ItemProperty -Path "$ClassesRoot\parabola" -Name "URL Protocol" -Value "" -PropertyType String -Force | Out-Null
New-Item -Path "$ClassesRoot\parabola\shell\open\command" -Force | Out-Null
Set-ItemProperty -Path "$ClassesRoot\parabola\shell\open\command" -Name "(Default)" -Value "`"$ExecutablePath`" `"%1`""

Write-Host "==> Registered .parabola file association and parabola:// protocol for $ExecutablePath"
