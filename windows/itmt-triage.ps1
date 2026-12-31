# ITMT Triage reads - deep, text-returning diagnostics for service-desk handovers.
# Pure reads only (event log / CIM / registry / native exes); NO WPF/UI, no live
# GUI state. Dot-sourced by BOTH GUIs and by itmt-collect.ps1 - one source, both
# editions. Each function returns a readable string block for a triage console or
# report; they never throw (a failed probe reports itself as a line).

# ---- helpers ----------------------------------------------------------------
function _TriageHeader ($title) {
    $bar = '=' * 66
    "$bar`r`n  $title`r`n$bar"
}
function _XmlData ($xml, $name) {
    # Locale-proof read of an EventData <Data Name='x'> value from an event's XML.
    try { ($xml.Event.EventData.Data | Where-Object { $_.Name -eq $name }).'#text' } catch { $null }
}

# ---- 1. Boot performance (slow-startup tickets) -----------------------------
function Get-BootPerformanceText {
    # Microsoft-Windows-Diagnostics-Performance/Operational: event 100 = each boot
    # with total + main-path time (ms); 101/102/103 = the app/driver/service that
    # degraded THIS boot, by name and delay. Names the slow-startup culprit.
    $log = 'Microsoft-Windows-Diagnostics-Performance/Operational'
    $out = @(_TriageHeader 'BOOT PERFORMANCE (last boots + what slowed them)')
    $boots = @()
    try { $boots = @(Get-WinEvent -FilterHashtable @{LogName=$log; Id=100} -MaxEvents 5 -ErrorAction Stop) }
    catch {
        $out += "  Diagnostics-Performance log is empty or disabled on this device."
        $out += "  (Enable: the 'Microsoft-Windows-Diagnostics-Performance/Operational' log, or run a few reboots.)"
        return ($out -join "`r`n")
    }
    foreach ($b in $boots) {
        $x = [xml]$b.ToXml()
        $total = [int](_XmlData $x 'BootTime')
        $main  = [int](_XmlData $x 'MainPathBootTime')
        $out += ("  {0}   total {1,6:N1}s   to-desktop {2,6:N1}s" -f `
            $b.TimeCreated.ToString('yyyy-MM-dd HH:mm'), ($total/1000), ($main/1000))
    }
    # Degradation detail from the most recent boot window (101 app / 102 driver / 103 service).
    $deg = @()
    try { $deg = @(Get-WinEvent -FilterHashtable @{LogName=$log; Id=101,102,103} -MaxEvents 15 -ErrorAction Stop) } catch {}
    if ($deg.Count) {
        $out += ""
        $out += "  What delayed startup (most recent):"
        foreach ($d in $deg) {
            $x = [xml]$d.ToXml()
            $name = _XmlData $x 'Name'
            $ms   = [int](_XmlData $x 'TotalTime')
            $kind = @{'101'='app'; '102'='driver'; '103'='service'}[[string]$d.Id]
            if ($name) { $out += ("    +{0,6:N1}s  {1,-8} {2}" -f ($ms/1000), $kind, $name) }
        }
    } else {
        $out += "  No per-boot degradation events recorded (a clean, fast boot history)."
    }
    ($out -join "`r`n")
}

# ---- 2. Memory pressure (is this device actually short on RAM?) --------------
function Get-MemoryPressureText {
    # Physical usage + commit charge + pagefile + hard-fault rate. The honest
    # "is it paging?" read - proof for a RAM-upgrade case, not a guess.
    $out = @(_TriageHeader 'MEMORY PRESSURE (RAM headroom + paging)')
    $os = try { Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } catch { $null }
    if (-not $os) { return (($out + "  Not readable - WMI (Win32_OperatingSystem) did not answer.") -join "`r`n") }
    $totKB = [double]$os.TotalVisibleMemorySize; $freeKB = [double]$os.FreePhysicalMemory
    $usedPct = if ($totKB) { [math]::Round((($totKB-$freeKB)/$totKB)*100,1) } else { 0 }
    $out += ("  Physical RAM   : {0} / {1} GB used ({2}%)" -f `
        [math]::Round(($totKB-$freeKB)/1MB,1), [math]::Round($totKB/1MB,1), $usedPct)
    # Commit charge (locale-proof via CIM virtual-memory figures).
    $totVK = [double]$os.TotalVirtualMemorySize; $freeVK = [double]$os.FreeVirtualMemory
    $commitPct = if ($totVK) { [math]::Round((($totVK-$freeVK)/$totVK)*100,1) } else { 0 }
    $out += ("  Commit charge  : {0} / {1} GB ({2}%)  (physical RAM + pagefile in use)" -f `
        [math]::Round(($totVK-$freeVK)/1MB,1), [math]::Round($totVK/1MB,1), $commitPct)
    # Pagefile.
    $pf = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue)
    if ($pf.Count) {
        foreach ($p in $pf) {
            $out += ("  Pagefile       : {0}  now {1} MB / peak {2} MB / max {3} MB" -f `
                $p.Name, $p.CurrentUsage, $p.PeakUsage, $p.AllocatedBaseSize)
        }
    } else { $out += "  Pagefile       : none configured (or not readable)" }
    # Hard-fault rate - best effort (Get-Counter path is localized; skip on failure).
    $hf = $null
    try { $hf = [math]::Round((Get-Counter '\Memory\Page Reads/sec' -ErrorAction Stop).CounterSamples[0].CookedValue,0) } catch {}
    if ($null -ne $hf) { $out += ("  Hard faults/sec: {0}  (pages read from disk because RAM was full)" -f $hf) }
    # Verdict.
    $out += ""
    if ($usedPct -ge 90 -or $commitPct -ge 90 -or ($null -ne $hf -and $hf -gt 100)) {
        $out += "  VERDICT: memory is under pressure - the device is paging to disk. More RAM would help."
    } elseif ($usedPct -ge 75 -or $commitPct -ge 80) {
        $out += "  VERDICT: memory is tight - little headroom for a heavier workload."
    } else {
        $out += "  VERDICT: healthy headroom - RAM is not the bottleneck right now."
    }
    ($out -join "`r`n")
}

# ---- 3. Software / update timeline (it broke after X) ------------------------
function Get-SoftwareTimelineText {
    # Recent installs / removals / updates so 'it broke after an update' gets a date.
    $out = @(_TriageHeader 'SOFTWARE + UPDATE TIMELINE (last 30 days)')
    $since = (Get-Date).AddDays(-30)
    $rows = @()
    try {
        $rows = @(Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='MsiInstaller'; Id=11707,11708,1034; StartTime=$since} -ErrorAction Stop |
            ForEach-Object {
                $verb = @{'11707'='installed'; '11708'='install FAILED'; '1034'='removed'}[[string]$_.Id]
                $name = "$($_.Properties[0].Value)" -replace ' -- .*$',''
                [PSCustomObject]@{ When=$_.TimeCreated; What="$verb  $name" }
            })
    } catch {}
    # Windows updates (Get-HotFix has no time filter; show newest few).
    try {
        Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn -and $_.InstalledOn -ge $since } | ForEach-Object {
            $rows += [PSCustomObject]@{ When=$_.InstalledOn; What="update      $($_.HotFixID)" }
        }
    } catch {}
    if (-not $rows.Count) { $out += "  No app installs/removals or updates recorded in the last 30 days." }
    else {
        $sorted = @($rows | Sort-Object When -Descending)
        foreach ($r in ($sorted | Select-Object -First 40)) {
            $out += ("  {0}  {1}" -f $r.When.ToString('yyyy-MM-dd HH:mm'), $r.What)
        }
        if ($sorted.Count -gt 40) { $out += ("  ... and $($sorted.Count - 40) more (newest 40 shown).") }
    }
    ($out -join "`r`n")
}

# ---- 4. Recurring-error rollup (turn 100 log lines into a shortlist) ---------
function Get-ErrorRollupText {
    # Top recurring Error/Critical events over 7 days - which fault repeats most.
    $out = @(_TriageHeader 'TOP RECURRING ERRORS (System + Application, 7 days)')
    $since = (Get-Date).AddDays(-7)
    $ev = @()
    foreach ($lg in 'System','Application') {
        try { $ev += @(Get-WinEvent -FilterHashtable @{LogName=$lg; Level=1,2; StartTime=$since} -ErrorAction Stop) } catch {}
    }
    if (-not $ev.Count) { return (($out + "  No errors or critical events in the last 7 days.") -join "`r`n") }
    $groups = $ev | Group-Object { "$($_.LogName)|$($_.Id)|$($_.ProviderName)" } |
        Sort-Object Count -Descending | Select-Object -First 10
    $out += ("  {0,5}  {1,-11} {2,-6} {3}" -f 'COUNT','LOG','ID','SOURCE')
    foreach ($g in $groups) {
        $p = $g.Name -split '\|'
        $out += ("  {0,5}  {1,-11} {2,-6} {3}" -f $g.Count, $p[0], $p[1], $p[2])
    }
    $out += ""
    $out += "  Tip: use Event logs > Show around this time, or the ID above, to read the full message."
    ($out -join "`r`n")
}

# ---- 5. BSOD / bugcheck detail (name the crash) -----------------------------
function Get-BsodDetailText {
    # Bugcheck codes from WER (event 1001) + unexpected shutdowns (Kernel-Power 41).
    # The 0x... code + parameters point at the failing driver/subsystem.
    $out = @(_TriageHeader 'CRASH / BUGCHECK DETAIL')
    $any = $false
    try {
        $bc = @(Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WER-SystemErrorReporting'; Id=1001} -MaxEvents 10 -ErrorAction Stop)
        foreach ($e in $bc) {
            $any = $true
            $msg = ("$($e.Message)" -replace '\s+',' ').Trim()
            $out += ("  {0}  {1}" -f $e.TimeCreated.ToString('yyyy-MM-dd HH:mm'), $msg.Substring(0,[Math]::Min(180,$msg.Length)))
        }
    } catch {}
    try {
        $kp = @(Get-WinEvent -FilterHashtable @{LogName='System'; Id=41} -MaxEvents 5 -ErrorAction Stop)
        if ($kp.Count) {
            $any = $true
            $out += ""
            $out += "  Unexpected shutdowns (Kernel-Power 41 - power loss or hard hang):"
            foreach ($e in $kp) { $out += ("    {0}" -f $e.TimeCreated.ToString('yyyy-MM-dd HH:mm')) }
        }
    } catch {}
    if (-not $any) { $out += "  No bugchecks (BSOD) or unexpected shutdowns recorded. Stable." }
    else {
        $dmp = "$env:SystemRoot\Minidump"
        if (Test-Path $dmp) {
            $n = @(Get-ChildItem $dmp -Filter *.dmp -ErrorAction SilentlyContinue).Count
            $out += ""
            $out += "  Minidumps: $n file(s) in $dmp (open with WinDbg / BlueScreenView for the faulting driver)."
        }
    }
    ($out -join "`r`n")
}

# ---- 6. Network config triad (can't reach a site / SSO) ---------------------
function Get-NetworkConfigText {
    # hosts overrides + proxy + DNS servers - the quiet causes of 'this one site
    # won't load' and broken web auth.
    $out = @(_TriageHeader 'NETWORK CONFIG (hosts / proxy / DNS)')
    $hosts = "$env:SystemRoot\System32\drivers\etc\hosts"
    $entries = @()
    try { $entries = @(Get-Content $hosts -ErrorAction Stop | Where-Object { $_.Trim() -and $_.Trim() -notmatch '^#' }) } catch {}
    if ($entries.Count) {
        $out += "  hosts file overrides (normal for a VPN/Tailscale; also how malware or a"
        $out += "  leftover 'fix' can redirect a domain - check anything unexpected):"
        foreach ($e in $entries) { $out += "    $($e.Trim())" }
    } else { $out += "  hosts file: no active overrides (default)." }
    $out += ""
    $proxy = ''
    try { $proxy = (netsh winhttp show proxy 2>&1 | Out-String).Trim() } catch {}
    $out += "  WinHTTP proxy:"
    foreach ($ln in ($proxy -split "`r?`n")) { if ($ln.Trim()) { $out += "    $($ln.Trim())" } }
    $out += ""
    try {
        $dns = Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object { $_.ServerAddresses.Count } | Select-Object -First 6
        $out += "  DNS servers (per active adapter):"
        foreach ($d in $dns) { $out += ("    {0,-28} {1}" -f $d.InterfaceAlias, ($d.ServerAddresses -join ', ')) }
    } catch { $out += "  DNS servers: not readable." }
    ($out -join "`r`n")
}

# ---- Everything at once ------------------------------------------------------
function Get-FullTriageText {
    # Runs every triage read into one block - the 'collect everything' button and
    # the collector's triage section. Order = the usual diagnosis flow.
    $stamp = "ITMT Triage  -  $env:COMPUTERNAME  -  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
    @(
        $stamp, ''
        (Get-MemoryPressureText),    ''
        (Get-BootPerformanceText),   ''
        (Get-SoftwareTimelineText),  ''
        (Get-ErrorRollupText),       ''
        (Get-BsodDetailText),        ''
        (Get-NetworkConfigText)
    ) -join "`r`n"
}
