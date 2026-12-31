# ITMT Collector - headless one-click evidence gatherer for service-desk handovers.
# No GUI, no interaction: collects diagnostics, renders the HTML report + ticket
# summary, captures the native artifacts and drops ONE zip on the Desktop.
# Designed for END USERS to trigger before anyone remotes in. Button surfaces
# (collector-1.2, roadmap M1) - pick whichever fits the device:
#
#   Desktop button : tools\install-collect-button.ps1        (creates the .lnk)
#   Tray icon      : itmt-collect-tray.ps1                   (NotifyIcon companion;
#                    autostart via install-collect-button.ps1 -StartTray)
#   Rainmeter skin : tools\rainmeter\ITMT Collect\           (where the estate runs
#                    Rainmeter - optional, never a dependency)
#   Scheduled (M2) : tools\itmt-collect-schedule.ps1 -Register (opt-in machine task:
#                    weekly + after Kernel-Power 41; local-only, keep-last-N)
#   Manual .lnk    : powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\path\itmt-collect.ps1" -Open
#
# Runs fine as a STANDARD USER on purpose (no self-elevation, no UAC surprise for
# end users) - admin-only reads degrade gracefully exactly like the GUI's
# defensive fallbacks; an elevated run simply yields a fuller report.
# Requires itmt-lib.ps1 + itmt-triage.ps1 + itmt-data.ps1 + itmt-ent-data.ps1 next to this script.

param(
    [string]$Ticket = '',
    [string]$Notes  = 'Collected by the user via the one-click collector.',
    [string]$OutDir = '',     # '' = the real Desktop (Get-ItmtDesktop, resolved once the lib loads)
    [switch]$Open            # open Explorer with the zip selected when done
)

$ErrorActionPreference = 'Stop'
$VERSION = 'collector-1.6'

try {
    . (Join-Path $PSScriptRoot 'itmt-lib.ps1')
    . (Join-Path $PSScriptRoot 'itmt-triage.ps1')
    . (Join-Path $PSScriptRoot 'itmt-data.ps1')
    . (Join-Path $PSScriptRoot 'itmt-ent-data.ps1')
} catch {
    Write-Host "ITMT collector: cannot load modules next to this script: $($_.Exception.Message)"
    exit 1
}
if (-not $OutDir) { $OutDir = Get-ItmtDesktop }

try {
    Write-Host "ITMT collector: gathering diagnostics (this takes ~30-60 s)..."
    $diag = Get-FullDiagnostics

    # One shared builder (itmt-ent-data.ps1, v5.10) - the exact zip the Enterprise
    # GUI's Handover Bundle produces: report, summary, native captures, recent
    # errors, deep triage, and the GUI's per-device action log when it exists
    # (same path the Enterprise GUI writes) - L3 sees what was already tried.
    Write-Host "ITMT collector: building the bundle (report, dsregcmd, gpresult, network, deep triage)..."
    $zip = Export-HandoverBundle -Ticket $Ticket -Notes $Notes -Diag $diag `
        -LogFile (Join-Path $env:LOCALAPPDATA 'ITMT\itmt-actions.log') `
        -OutDir $OutDir -Version $VERSION

    Write-Host "ITMT collector: done -> $zip"
    if ($Open) { Start-Process explorer.exe "/select,`"$zip`"" }
    exit 0
} catch {
    Write-Host "ITMT collector failed: $($_.Exception.Message)"
    exit 1
}
