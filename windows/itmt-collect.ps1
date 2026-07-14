# ITMT Collector - headless one-click evidence gatherer for service-desk handovers.
# No GUI, no interaction: collects diagnostics, renders the HTML report + ticket
# summary, captures the native artifacts and drops ONE zip on the Desktop.
# Designed for END USERS to trigger before anyone remotes in:
#
#   Desktop shortcut target:
#     powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "C:\path\itmt-collect.ps1" -Open
#
#   Rainmeter skin (button meter):
#     LeftMouseUpAction=["powershell.exe" "-NoProfile" "-ExecutionPolicy" "Bypass" "-WindowStyle" "Hidden" "-File" "C:\path\itmt-collect.ps1" "-Open"]
#
# Runs fine as a STANDARD USER on purpose (no self-elevation, no UAC surprise for
# end users) - admin-only reads degrade gracefully exactly like the GUI's
# defensive fallbacks; an elevated run simply yields a fuller report.
# Requires itmt-lib.ps1 + itmt-ent-data.ps1 next to this script.

param(
    [string]$Ticket = '',
    [string]$Notes  = 'Collected by the user via the one-click collector.',
    [string]$OutDir = "$env:USERPROFILE\Desktop",
    [switch]$Open            # open Explorer with the zip selected when done
)

$ErrorActionPreference = 'Stop'
$VERSION = 'collector-1.0'

try {
    . (Join-Path $PSScriptRoot 'itmt-lib.ps1')
    . (Join-Path $PSScriptRoot 'itmt-triage.ps1')
    . (Join-Path $PSScriptRoot 'itmt-ent-data.ps1')
} catch {
    Write-Host "ITMT collector: cannot load modules next to this script: $($_.Exception.Message)"
    exit 1
}

function Save-Native ($path, [scriptblock]$cmd) {
    try { (& $cmd 2>&1 | Out-String).Trim() | Set-Content -Path $path -Encoding UTF8 }
    catch { "capture failed: $($_.Exception.Message)" | Set-Content -Path $path -Encoding UTF8 }
}

try {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $work  = Join-Path $env:TEMP "ITMT_Bundle_$stamp"
    New-Item -ItemType Directory -Path $work -Force | Out-Null

    Write-Host "ITMT collector: gathering diagnostics (this takes ~15-30 s)..."
    $script:DIAG = Get-FullDiagnostics
    $script:CLEANUP_STATS = @()

    $D = Build-ReportData $Ticket $Notes
    (New-ItmtHtmlReport    $D) | Set-Content -Path (Join-Path $work 'report.html') -Encoding UTF8
    (New-ItmtTicketSummary $D) | Set-Content -Path (Join-Path $work 'summary.txt') -Encoding UTF8

    Write-Host "ITMT collector: capturing native artifacts (dsregcmd, gpresult, network)..."
    Save-Native (Join-Path $work 'dsregcmd.txt')        { dsregcmd /status }
    Save-Native (Join-Path $work 'gpresult.txt')        { gpresult /r }
    Save-Native (Join-Path $work 'ipconfig-all.txt')    { ipconfig /all }
    Save-Native (Join-Path $work 'tcp-connections.txt') { netstat -ano }
    Save-Native (Join-Path $work 'route.txt')           { route print }

    foreach ($lg in 'System','Application') {
        try {
            Get-WinEvent -FilterHashtable @{LogName=$lg; Level=1,2} -MaxEvents 100 -ErrorAction Stop |
                Select-Object TimeCreated, Id, ProviderName, LevelDisplayName, Message |
                Format-List | Out-String |
                Set-Content -Path (Join-Path $work "$($lg.ToLower())-errors.txt") -Encoding UTF8
        } catch {}
    }

    Write-Host "ITMT collector: running deep triage (memory, boot, errors, crashes)..."
    try { (Get-FullTriageText) | Set-Content -Path (Join-Path $work 'triage.txt') -Encoding UTF8 } catch {}

    # Ride the GUI's per-device action log along when it exists (same path the
    # Enterprise GUI writes) - L3 sees what was already tried.
    $guiLog = Join-Path $env:LOCALAPPDATA 'ITMT\itmt-actions.log'
    if (Test-Path $guiLog) { Copy-Item $guiLog (Join-Path $work 'itmt-actions.log') -ErrorAction SilentlyContinue }

    if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $zip = Join-Path $OutDir "ITMT_Bundle_$stamp.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue

    Write-Host "ITMT collector: done -> $zip"
    if ($Open) { Start-Process explorer.exe "/select,`"$zip`"" }
    exit 0
} catch {
    Write-Host "ITMT collector failed: $($_.Exception.Message)"
    exit 1
}
