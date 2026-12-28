# ITMT - remote collect (roadmap M3). A TECHNICIAN-side tool: run it from your
# own machine against one or more hostnames; it pushes the collector over PS
# Remoting, runs it on every target in parallel, and copies each evidence zip
# back to your Desktop with the hostname in the filename. The 10-minute version
# of "please stay on the line while I gather logs" - for a whole name list.
#
# SECURITY POSTURE (non-negotiable, matches the roadmap):
#   - Current-context KERBEROS auth only. There is deliberately NO -Credential
#     parameter and no credential storage of any kind. If you cannot reach the
#     target as yourself, this tool is not the way in.
#   - COLLECT-ONLY. Nothing here changes the target: the collector is read-only
#     by design, pushed files land in the target's TEMP and are removed after.
#     Repairs stay local + confirm-gated in the GUI; remote repair is off the
#     roadmap on purpose.
#   - Every run is audit-logged to %LOCALAPPDATA%\ITMT\itmt-remote-collect.log
#     (who, when, which targets, what result). winrs stays rejected; PS
#     Remoting is the supported face of the same transport.
#   - -LabAuthNegotiate exists for WORKGROUP HOME LABS ONLY (WinRM TrustedHosts
#     + NTLM). Never on the estate: Kerberos is the default and stays so.
#
# ESTATE PREREQ (the M3 "validate first" risk): targets must be reachable over
# WinRM with Kerberos - true for hybrid/domain-joined fleets with PS Remoting
# enabled, NOT automatic on pure Entra-joined estates. Ask the platform team
# what the estate allows before assuming this works at work.
#
# Usage:
#   .\itmt-remote-collect.ps1 -ComputerName PC-0231
#   .\itmt-remote-collect.ps1 -ComputerName PC-0231,PC-0232 -Ticket INC0012345
#   .\itmt-remote-collect.ps1 -ComputerList .\hosts.txt -ThrottleLimit 8
#   .\itmt-remote-collect.ps1 -ComputerName PC-0231 -RemoteItmtPath 'C:\Program Files\ITMT'
#   .\itmt-remote-collect.ps1 -ComputerName PC-0231 -TriageOnly        # the 10-second look
#
# -TriageOnly (M4, remote-collect-1.1): same transport and posture, but only the
# deep-triage reads (Get-FullTriageText) - a ~10-second remote look without a
# full collect. Pushes ONE file (itmt-triage.ps1, standalone by design), the
# report text returns over the session itself (nothing is written on the
# target), and lands as ITMT_Triage_<HOST>_<stamp>.txt; a single target also
# prints straight to the console.

param(
    [string[]]$ComputerName = @(),
    [string]$ComputerList = '',            # text file: one hostname per line, # = comment
    [string]$OutDir = [Environment]::GetFolderPath('Desktop'),
    [ValidateRange(1,32)][int]$ThrottleLimit = 5,
    [string]$Ticket = '',
    [string]$Notes = 'Collected remotely by the service desk.',
    [string]$RemoteItmtPath = '',          # use a pre-deployed ITMT on the target instead of pushing
    [switch]$TriageOnly,                   # triage text only - no bundle, no remote artifacts
    [switch]$LabAuthNegotiate              # HOME-LAB ONLY: workgroup/TrustedHosts (NTLM)
)

$ErrorActionPreference = 'Stop'
$VERSION  = 'remote-collect-1.2'
$AUDIT    = Join-Path $env:LOCALAPPDATA 'ITMT\itmt-remote-collect.log'
$MODULES  = if ($TriageOnly) { ,'itmt-triage.ps1' }
            else { 'itmt-lib.ps1','itmt-triage.ps1','itmt-data.ps1','itmt-ent-data.ps1','itmt-collect.ps1' }

function Write-Audit ($line) {
    $dir = Split-Path $AUDIT -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    "{0:yyyy-MM-dd HH:mm:ss}  {1}\{2}  {3}" -f (Get-Date), $env:USERDOMAIN, $env:USERNAME, $line |
        Add-Content -Path $AUDIT -Encoding UTF8
}

# The files the collector needs, resolved from the packaged layout (flat,
# next to this script) or the repo layout (this script in tools\, files in windows\).
function Resolve-ModuleFiles {
    foreach ($base in $PSScriptRoot, (Join-Path (Split-Path $PSScriptRoot -Parent) 'windows')) {
        $paths = $MODULES | ForEach-Object { Join-Path $base $_ }
        if (-not ($paths | Where-Object { -not (Test-Path $_) })) { return $paths }
    }
    throw "collector module files not found next to this script or in ..\windows ($($MODULES -join ', '))"
}

function Get-TargetList {
    $targets = @($ComputerName)
    if ($ComputerList) {
        if (-not (Test-Path $ComputerList)) { throw "host list not found: $ComputerList" }
        $targets += Get-Content $ComputerList | ForEach-Object { ($_ -split '#')[0].Trim() } | Where-Object { $_ }
    }
    $seen = @{}
    @($targets | Where-Object { $_ } | ForEach-Object { $k = $_.ToUpperInvariant(); if (-not $seen[$k]) { $seen[$k] = $true; $_ } })
}

# Local filename for a retrieved zip: keep the remote timestamp, add the host.
# ITMT_Bundle_20260723_190000.zip + PC-0231 -> ITMT_Bundle_PC-0231_20260723_190000.zip
function Get-LocalZipName ($remoteZipPath, $target) {
    $leaf = Split-Path $remoteZipPath -Leaf
    if ($leaf -match '^ITMT_Bundle_(\d{8}_\d{6})\.zip$') { "ITMT_Bundle_${target}_$($Matches[1]).zip" }
    else { "ITMT_Bundle_${target}_$(Get-Date -Format 'yyyyMMdd_HHmmss').zip" }
}

$targets = Get-TargetList
if (-not $targets.Count) {
    Write-Host "itmt-remote-collect.ps1 ($VERSION) - no targets. Pass -ComputerName host1,host2 and/or -ComputerList file."
    exit 2
}
$moduleFiles = if ($RemoteItmtPath) { @() } else { Resolve-ModuleFiles }
$auth  = if ($LabAuthNegotiate) { 'Negotiate' } else { 'Kerberos' }
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
if ($LabAuthNegotiate) { Write-Host "WARNING: -LabAuthNegotiate is for workgroup home labs (TrustedHosts/NTLM). The estate default is Kerberos." }
if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$mode = if ($TriageOnly) { 'triage' } else { 'collect' }
Write-Audit "START  targets=$($targets -join ',')  auth=$auth  mode=$mode$(if ($RemoteItmtPath) {'/preinstalled'} else {'/push'})"
Write-Host "ITMT remote $mode ($VERSION): $($targets.Count) target(s), auth=$auth, throttle=$ThrottleLimit"

# Per-host tracker; a host that fails a phase keeps its error and skips the rest.
$fleet = @($targets | ForEach-Object {
    [pscustomobject]@{ Target=$_; Session=$null; RemoteDir=''; RemoteZip=''; LocalZip=''; Error='' }
})

# --- phase 1: sessions (current context, no stored credentials - ever) ----------
foreach ($h in $fleet) {
    try {
        $h.Session = New-PSSession -ComputerName $h.Target -Authentication $auth -ErrorAction Stop
        Write-Host "  [connect] $($h.Target): OK"
    } catch {
        $h.Error = "connect: $(($_.Exception.Message -split "`r?`n")[0])"
        Write-Host "  [connect] $($h.Target): FAILED - $($h.Error)"
    }
}

# --- phase 2: push the collector into the target's TEMP -------------------------
$alive = @($fleet | Where-Object { $_.Session -and -not $_.Error })
foreach ($h in $alive) {
    try {
        $h.RemoteDir = Invoke-Command -Session $h.Session -ScriptBlock {
            param($stamp)
            $d = Join-Path $env:TEMP "ITMT_Remote_$stamp"
            New-Item -ItemType Directory -Path $d -Force | Out-Null
            $d
        } -ArgumentList $stamp
        if (-not $RemoteItmtPath) {
            foreach ($f in $moduleFiles) { Copy-Item -Path $f -Destination $h.RemoteDir -ToSession $h.Session }
        }
        Write-Host "  [push]    $($h.Target): $(if ($RemoteItmtPath) {'using preinstalled ' + $RemoteItmtPath} else {"$($moduleFiles.Count) files -> $($h.RemoteDir)"})"
    } catch {
        $h.Error = "push: $(($_.Exception.Message -split "`r?`n")[0])"
        Write-Host "  [push]    $($h.Target): FAILED - $($h.Error)"
    }
}

# --- phase 3: run on every target in parallel -----------------------------------
# One Invoke-Command over all healthy sessions: -ThrottleLimit gives real
# concurrency for the slow part (collect ~30-60 s, triage ~10 s per host). Each
# host derives its own paths from the shared stamp, so no per-host arguments.
# Triage mode dot-sources the pushed itmt-triage.ps1 (standalone by design) and
# returns the TEXT over the session - no zip, nothing written on the target.
$alive = @($fleet | Where-Object { $_.Session -and -not $_.Error })
if ($alive.Count) {
    Write-Host "  [$mode] running on $($alive.Count) host(s) ($(if ($TriageOnly) {'~10 s'} else {'~60 s'}) part)..."
    $results = Invoke-Command -Session $alive.Session -ThrottleLimit $ThrottleLimit -ScriptBlock {
        param($stamp, $preinstalled, $ticket, $notes, $triageOnly)
        $base = Join-Path $env:TEMP "ITMT_Remote_$stamp"
        if ($triageOnly) {
            $mod = if ($preinstalled) { Join-Path $preinstalled 'itmt-triage.ps1' } else { Join-Path $base 'itmt-triage.ps1' }
            try {
                . $mod
                [pscustomobject]@{ Exit = 0; Zip = ''; Text = (Get-FullTriageText | Out-String) }
            } catch {
                [pscustomobject]@{ Exit = 1; Zip = ''; Text = "triage failed: $($_.Exception.Message)" }
            }
        } else {
            $out = Join-Path $base 'out'
            New-Item -ItemType Directory -Path $out -Force | Out-Null
            $script = if ($preinstalled) { Join-Path $preinstalled 'itmt-collect.ps1' } else { Join-Path $base 'itmt-collect.ps1' }
            & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass `
                -File $script -OutDir $out -Ticket $ticket -Notes $notes | Out-Null
            $zip = Get-ChildItem (Join-Path $out 'ITMT_Bundle_*.zip') -ErrorAction SilentlyContinue | Select-Object -First 1
            [pscustomobject]@{ Exit = $LASTEXITCODE; Zip = if ($zip) { $zip.FullName } else { '' }; Text = '' }
        }
    } -ArgumentList $stamp, $RemoteItmtPath, $Ticket, $Notes, [bool]$TriageOnly
    foreach ($r in @($results)) {
        $h = $fleet | Where-Object { $_.Target -eq $r.PSComputerName } | Select-Object -First 1
        if (-not $h) { continue }
        if ($TriageOnly) {
            if ($r.Exit -eq 0 -and $r.Text) {
                # The text is already local - write it out here; there is no fetch phase.
                $local = Join-Path $OutDir "ITMT_Triage_$($h.Target)_$stamp.txt"
                $r.Text | Set-Content -Path $local -Encoding UTF8
                $h.LocalZip = $local
                Write-Host "  [triage]  $($h.Target): OK -> $local"
            } else { $h.Error = "triage: $($r.Text)"; Write-Host "  [triage]  $($h.Target): FAILED - $($h.Error)" }
        } elseif ($r.Exit -eq 0 -and $r.Zip) { $h.RemoteZip = $r.Zip; Write-Host "  [collect] $($h.Target): OK" }
        else { $h.Error = "collect: collector exit $($r.Exit)"; Write-Host "  [collect] $($h.Target): FAILED - $($h.Error)" }
    }
    # A host that returned nothing at all (session died mid-run) gets marked too.
    foreach ($h in $alive) {
        if (-not $h.RemoteZip -and -not $h.LocalZip -and -not $h.Error) { $h.Error = "${mode}: no result returned" }
    }
}

# --- phase 4: retrieve the zips (collect mode only - triage came back inline) ----
foreach ($h in @($fleet | Where-Object { $_.RemoteZip -and -not $_.Error })) {
    try {
        $local = Join-Path $OutDir (Get-LocalZipName $h.RemoteZip $h.Target)
        Copy-Item -Path $h.RemoteZip -Destination $local -FromSession $h.Session
        $h.LocalZip = $local
        Write-Host "  [fetch]   $($h.Target): $local"
    } catch {
        $h.Error = "fetch: $(($_.Exception.Message -split "`r?`n")[0])"
        Write-Host "  [fetch]   $($h.Target): FAILED - $($h.Error)"
    }
}

# --- phase 5: leave no trace on the targets, close sessions ---------------------
foreach ($h in @($fleet | Where-Object { $_.Session })) {
    try {
        Invoke-Command -Session $h.Session -ScriptBlock {
            param($stamp)
            Remove-Item (Join-Path $env:TEMP "ITMT_Remote_$stamp") -Recurse -Force -ErrorAction SilentlyContinue
        } -ArgumentList $stamp
    } catch {}
    try { Remove-PSSession $h.Session } catch {}
}

# --- summary + audit ------------------------------------------------------------
Write-Host ""
$ok = @($fleet | Where-Object LocalZip)
foreach ($h in $fleet) {
    $status = if ($h.LocalZip) { "OK  $($h.LocalZip)" } else { "FAILED  $($h.Error)" }
    Write-Audit "RESULT $($h.Target)  $status"
    Write-Host ("  {0,-20} {1}" -f $h.Target, $status)
}
Write-Audit "END    ok=$($ok.Count)/$($fleet.Count)"
# The single-target quick look prints the whole triage right here - that IS the feature.
if ($TriageOnly -and $fleet.Count -eq 1 -and $ok.Count -eq 1) {
    Write-Host ""
    Get-Content $ok[0].LocalZip | Write-Host
}
Write-Host ""
Write-Host "Done: $($ok.Count)/$($fleet.Count) $(if ($TriageOnly) {'triage report(s)'} else {'bundle(s)'}) on $OutDir. Audit: $AUDIT"
if ($ok.Count -eq $fleet.Count) { exit 0 } elseif ($ok.Count) { exit 1 } else { exit 2 }
