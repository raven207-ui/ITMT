# Package each edition into a ready-to-run zip under dist\.
# Each zip is self-contained: GUI script + its modules + elevated launcher + docs.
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
    # Modules both editions dot-source (GUI script AND the async runspaces).
    foreach ($m in 'itmt-lib.ps1','itmt-triage.ps1','itmt-data.ps1','itmt-ui.ps1') {
        Copy-Item (Join-Path $root "windows\$m") $stage
    }
    if ($ed -eq 'Personal') { Copy-Item (Join-Path $root 'windows\itmt-per-data.ps1') $stage }
    Copy-Item (Join-Path $root "windows\ITMT-$ed-GUI (Admin).bat") $stage
    Copy-Item (Join-Path $root 'README.md'), (Join-Path $root 'CHANGELOG.md') $stage

    # Enterprise GUI is split into dot-sourced modules (itmt-ent-*.ps1) - bundle them all,
    # plus the headless collector (it dot-sources itmt-ent-data.ps1, so it is Enterprise-only)
    # and its button surfaces (M1): Desktop-shortcut installer, tray companion, Rainmeter skin.
    if ($ed -eq 'Enterprise') {
        Get-ChildItem (Join-Path $root 'windows') -Filter 'itmt-ent-*.ps1' |
            ForEach-Object { Copy-Item $_.FullName $stage }
        Copy-Item (Join-Path $root 'windows\itmt-collect.ps1') $stage
        Copy-Item (Join-Path $root 'windows\itmt-collect-tray.ps1') $stage
        Copy-Item (Join-Path $root 'tools\install-collect-button.ps1') $stage
        Copy-Item (Join-Path $root 'tools\itmt-collect-schedule.ps1') $stage
        Copy-Item (Join-Path $root 'tools\itmt-remote-collect.ps1') $stage
        Copy-Item (Join-Path $root 'tools\rainmeter') (Join-Path $stage 'rainmeter') -Recurse
    }

    # Integrity gate: every script the staged files load by path must be in the package.
    # Cheap insurance - a shared module added to windows\ but not to this script ships a
    # broken zip that only fails on the technician's machine.
    # Matches both  Join-Path X 'file.ps1'  and module names in a quoted list.
    $refPattern = @'
(?:Join-Path\s+\S+\s+['"]([\w.-]+\.ps1)['"])|(?:['"](itmt-[\w-]+\.ps1)['"])
'@
    $referenced = Get-ChildItem $stage -Filter *.ps1 |
        Select-String -Pattern $refPattern -AllMatches |
        ForEach-Object { $_.Matches } |
        ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } } |
        Sort-Object -Unique
    $missing = @($referenced | Where-Object { -not (Test-Path (Join-Path $stage $_)) })
    if ($missing.Count) {
        throw "ITMT $ed package is incomplete - staged scripts load these by path but they are not in the package: $($missing -join ', ')"
    }

    Compress-Archive -Path "$stage\*" -DestinationPath $zip
    $kb = [math]::Round((Get-Item $zip).Length / 1KB, 1)
    Write-Host "Packaged ITMT $ed v$ver -> $zip ($kb KB)" -ForegroundColor Green
    Get-ChildItem $stage -File | ForEach-Object { Write-Host "  $($_.Name)" -ForegroundColor Gray }
}
