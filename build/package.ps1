# Package the deployable ITMT Windows files into a versioned zip under dist\.
# Version is read from itmt-enterprise-gui.ps1 unless -Version is given.
# Usage:  .\build\package.ps1   (or)   .\build\package.ps1 -Version 3.5

param([string]$Version)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

if (-not $Version) {
    $m = Select-String -Path (Join-Path $root 'windows\itmt-enterprise-gui.ps1') `
        -Pattern '^\$VERSION\s*=\s*"([^"]+)"' | Select-Object -First 1
    $Version = if ($m) { $m.Matches[0].Groups[1].Value } else { '0.0' }
}

$stage = Join-Path $root "dist\ITMT-$Version"
$zip   = Join-Path $root "dist\ITMT-$Version.zip"
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item $zip -Force -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Path "$stage\windows" -Force | Out-Null

# Deployable runtime files (the enterprise GUI + shared lib + launcher).
Copy-Item "$root\windows\itmt-enterprise-gui.ps1" "$stage\windows\"
Copy-Item "$root\windows\itmt-lib.ps1"            "$stage\windows\"
Copy-Item "$root\windows\ITMT-Enterprise-GUI (Admin).bat" "$stage\windows\" -ErrorAction SilentlyContinue
Copy-Item "$root\README.md","$root\CHANGELOG.md" "$stage\" -ErrorAction SilentlyContinue

Compress-Archive -Path "$stage\*" -DestinationPath $zip
$kb = [math]::Round((Get-Item $zip).Length / 1KB, 1)
Write-Host "Packaged ITMT v$Version -> $zip ($kb KB)" -ForegroundColor Green
Write-Host "Contents:" -ForegroundColor Gray
Get-ChildItem $stage -Recurse -File | ForEach-Object { Write-Host "  $($_.FullName.Substring($stage.Length+1))" }
