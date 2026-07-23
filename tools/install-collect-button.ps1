# ITMT - install the one-click collector button for the signed-in user.
# Creates a Desktop shortcut that runs itmt-collect.ps1 hidden and opens Explorer
# on the finished zip - the "user clicks once, one file into the ticket" surface.
# Optionally (-StartTray) also drops a shortcut to the tray companion into the
# user's Startup folder so the collector lives in the notification area.
#
# Zero external dependencies: WScript.Shell COM (inbox) writes the .lnk files.
# Per-user only - writes to the user's own Desktop / Startup folder, no HKLM,
# no policy surface. Safe to re-run (shortcuts are simply rewritten).
#
# Usage:  .\tools\install-collect-button.ps1                  # Desktop button
#         .\tools\install-collect-button.ps1 -StartTray      # + tray at sign-in
#         .\tools\install-collect-button.ps1 -Desktop D:\x   # test/redirect target

param(
    [string]$CollectorPath = '',            # path to itmt-collect.ps1 (auto-detected)
    [string]$Desktop = [Environment]::GetFolderPath('Desktop'),
    [switch]$StartTray                      # also autostart the tray companion
)

$ErrorActionPreference = 'Stop'

# Find the collector: packaged layout (flat, next to this script) first, then the
# repo layout (this script in tools\, collector in windows\).
if (-not $CollectorPath) {
    $flat = Join-Path $PSScriptRoot 'itmt-collect.ps1'
    $repo = Join-Path (Split-Path $PSScriptRoot -Parent) 'windows\itmt-collect.ps1'
    $CollectorPath = if (Test-Path $flat) { $flat } elseif (Test-Path $repo) { $repo } else { '' }
}
if (-not $CollectorPath -or -not (Test-Path $CollectorPath)) {
    Write-Host "install-collect-button: itmt-collect.ps1 not found (looked next to this script and in ..\windows). Pass -CollectorPath."
    exit 1
}
$CollectorPath = (Resolve-Path $CollectorPath).Path

$shell = New-Object -ComObject WScript.Shell

# --- Desktop button ------------------------------------------------------------
$lnkPath = Join-Path $Desktop 'Collect PC Diagnostics.lnk'
$lnk = $shell.CreateShortcut($lnkPath)
$lnk.TargetPath   = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$lnk.Arguments    = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$CollectorPath`" -Open"
$lnk.WorkingDirectory = Split-Path $CollectorPath -Parent
$lnk.WindowStyle  = 7   # minimized - hides the brief console flash
$lnk.IconLocation = "$env:SystemRoot\System32\shell32.dll,23"   # help-book icon: "I have a problem"
$lnk.Description  = 'Gathers logs and health info into one zip on your Desktop. Attach it to your ticket.'
$lnk.Save()
Write-Host "Desktop button installed -> $lnkPath"

# --- optional: tray companion at sign-in ---------------------------------------
if ($StartTray) {
    $trayScript = Join-Path (Split-Path $CollectorPath -Parent) 'itmt-collect-tray.ps1'
    if (-not (Test-Path $trayScript)) {
        Write-Host "install-collect-button: itmt-collect-tray.ps1 not found next to the collector - tray not installed."
        exit 1
    }
    $startup = [Environment]::GetFolderPath('Startup')
    $trayLnkPath = Join-Path $startup 'ITMT Collect (tray).lnk'
    $trayLnk = $shell.CreateShortcut($trayLnkPath)
    $trayLnk.TargetPath   = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
    $trayLnk.Arguments    = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$trayScript`""
    $trayLnk.WorkingDirectory = Split-Path $trayScript -Parent
    $trayLnk.WindowStyle  = 7
    $trayLnk.IconLocation = "$env:SystemRoot\System32\shell32.dll,23"
    $trayLnk.Description  = 'ITMT collector in the notification area.'
    $trayLnk.Save()
    Write-Host "Tray autostart installed -> $trayLnkPath"
}

# Read the shortcut back so a broken install is caught here, not on first click.
$check = $shell.CreateShortcut($lnkPath)
if ($check.Arguments -notmatch [regex]::Escape($CollectorPath)) {
    Write-Host "install-collect-button: verification failed - shortcut does not point at $CollectorPath"
    exit 1
}
Write-Host "Verified: button points at $CollectorPath"
exit 0
