# Package each edition into a ready-to-run zip under dist\.
# Each zip is self-contained: GUI script + itmt-lib.ps1 + elevated launcher + docs.
# Version is read from the edition's GUI script unless -Version is given.
# Usage:  .\build\package.ps1                      (both editions)
#         .\build\package.ps1 -Edition Personal
#         .\build\package.ps1 -Edition Enterprise -Version 4.2

param(
    [ValidateSet('Personal','Enterprise','All')][string]$Edition = 'All',
    [string]$Version
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent

function Get-GuiVersion ($file) {
    $m = Select-String -Path $file -Pattern '^\$VERSION\s*=\s*"([^"]+)"' | Select-Object -First 1
    if ($m) { $m.Matches[0].Groups[1].Value } else { '0.0' }
}

$editions = if ($Edition -eq 'All') { @('Personal','Enterprise') } else { @($Edition) }

foreach ($ed in $editions) {
    $gui = Join-Path $root "windows\itmt-$($ed.ToLower())-gui.ps1"
    $ver = if ($Version) { $Version } else { Get-GuiVersion $gui }

    $stage = Join-Path $root "dist\ITMT-$ed-$ver"
    $zip   = "$stage.zip"
    Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item $zip -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $stage -Force | Out-Null

    # Everything needed to run, flat in one folder (the .bat expects the .ps1 beside it).
    Copy-Item $gui $stage
    Copy-Item (Join-Path $root 'windows\itmt-lib.ps1') $stage
    Copy-Item (Join-Path $root "windows\ITMT-$ed-GUI (Admin).bat") $stage
    Copy-Item (Join-Path $root 'README.md'), (Join-Path $root 'CHANGELOG.md') $stage

    # Enterprise GUI is split into dot-sourced modules (itmt-ent-*.ps1) - bundle them all.
    if ($ed -eq 'Enterprise') {
        Get-ChildItem (Join-Path $root 'windows') -Filter 'itmt-ent-*.ps1' |
            ForEach-Object { Copy-Item $_.FullName $stage }
    }

    Compress-Archive -Path "$stage\*" -DestinationPath $zip
    $kb = [math]::Round((Get-Item $zip).Length / 1KB, 1)
    Write-Host "Packaged ITMT $ed v$ver -> $zip ($kb KB)" -ForegroundColor Green
    Get-ChildItem $stage -File | ForEach-Object { Write-Host "  $($_.Name)" -ForegroundColor Gray }
}
