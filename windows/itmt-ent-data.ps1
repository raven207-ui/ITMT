# ITMT Enterprise - data-gathering functions. Dot-sourced by itmt-enterprise-gui.ps1.
# Pure reads only (WMI/CIM/registry/native exes); no WPF/UI. Zero external dependencies.

# ------ network diagnostics (Iter 2) ------------------------------------------
# Build the connectivity-ladder command string. It runs in a fresh runspace via
# Invoke-LongOp and streams each rung as a PASS/FAIL line, so the UI never blocks.
# Inbox cmdlets/.NET only. $target is Test-NetTarget-validated by the caller, so
# injecting it as a literal is safe (String.Replace, not regex -replace).
function Get-ConnectivityLadderCommand ($target) {
    $internal = if ($target) {
@'
$it = Test-Connection -ComputerName '__T__' -Count 1 -Quiet -ErrorAction SilentlyContinue
Write-Output ("[3] Internal target : {0,-24} {1}" -f '__T__', $(if($it){'PASS (ping)'}else{'FAIL (no ICMP reply)'}))
'@.Replace('__T__', $target)
    } else {
        "Write-Output '[3] Internal target : (enter a host in the Target box to test this rung)'"
    }
@'
Import-Module NetTCPIP, DnsClient -ErrorAction SilentlyContinue
Write-Output '=== Connectivity Ladder ==='
$gw = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
if ($gw) { $g = Test-Connection -ComputerName $gw -Count 1 -Quiet -ErrorAction SilentlyContinue; Write-Output ("[1] Default gateway : {0,-24} {1}" -f $gw, $(if($g){'PASS'}else{'FAIL (no reply)'})) } else { Write-Output '[1] Default gateway : (none found - no network?)' }
$srv = (Get-DnsClientServerAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue | Where-Object { $_.ServerAddresses } | Select-Object -First 1).ServerAddresses
$dns = if ($srv) { $srv[0] } else { $null }
if ($dns) { try { Resolve-DnsName -Name microsoft.com -Server $dns -QuickTimeout -ErrorAction Stop | Out-Null; $rok=$true } catch { $rok=$false }; Write-Output ("[2] DNS server      : {0,-24} {1}" -f $dns, $(if($rok){'PASS (resolved microsoft.com)'}else{'FAIL (no resolution)'})) } else { Write-Output '[2] DNS server      : (none configured)' }
__INTERNAL_BLOCK__
$ic = $false
try { $c = New-Object System.Net.Sockets.TcpClient; $iar = $c.BeginConnect('1.1.1.1',443,$null,$null); $ic = $iar.AsyncWaitHandle.WaitOne(2500); if ($ic) { $c.EndConnect($iar) }; $c.Close() } catch { $ic = $false }
Write-Output ("[4] Internet        : {0,-24} {1}" -f '1.1.1.1:443', $(if($ic){'PASS (TCP 443 - corp-firewall friendly)'}else{'FAIL (blocked or offline)'}))
$px = ((netsh winhttp show proxy) -join ' ')
Write-Output ("[5] WinHTTP proxy   : {0}" -f (($px -replace '\s+',' ').Trim()))
Write-Output '=== ladder complete ==='
'@.Replace('__INTERNAL_BLOCK__', $internal)
}

# Established TCP connections joined to the owning process (Get-NetTCPConnection).
function Get-ActiveConnections {
    $procs = @{}
    Get-Process -ErrorAction SilentlyContinue | ForEach-Object { $procs[$_.Id] = $_.ProcessName }
    Get-NetTCPConnection -State Established -ErrorAction SilentlyContinue | Sort-Object RemoteAddress |
        Select-Object `
            @{N='Local';E={"$($_.LocalAddress):$($_.LocalPort)"}},
            @{N='Remote';E={"$($_.RemoteAddress):$($_.RemotePort)"}},
            @{N='State';E={"$($_.State)"}},
            @{N='PID';E={$_.OwningProcess}},
            @{N='Process';E={ if ($procs.ContainsKey([int]$_.OwningProcess)) { $procs[[int]$_.OwningProcess] } else { '' } }}
}

# Wi-Fi interface detail via netsh (locale-safe: returns the native text as-is).
function Get-WifiInfo {
    $raw = (netsh wlan show interfaces 2>&1 | Out-String)
    if ($raw -match 'no wireless interface|wlansvc|is not running|no such service') {
        return "No Wi-Fi interface detected (or the WLAN AutoConfig service is not running)."
    }
    $raw.Trim()
}

# Configured user VPNs (Get-VpnConnection) + any tunnel/VPN network adapters.
function Get-VpnInfo {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('=== Configured VPN connections (current user) ===')
    $vpns = @(Get-VpnConnection -ErrorAction SilentlyContinue)
    if ($vpns.Count) { foreach ($v in $vpns) { [void]$sb.AppendLine(("  {0,-30} {1,-14} {2}" -f $v.Name, $v.ConnectionStatus, $v.ServerAddress)) } }
    else { [void]$sb.AppendLine('  (none configured for this user)') }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== VPN / tunnel network adapters ===')
    $ad = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object {
        $_.InterfaceDescription -match 'VPN|Tunnel|TAP|WAN Miniport|AnyConnect|GlobalProtect|Pulse|WireGuard|ZScaler|Fortinet|OpenVPN' -or $_.Name -match 'VPN'
    })
    if ($ad.Count) { foreach ($a in $ad) { [void]$sb.AppendLine(("  {0,-28} {1,-10} {2}" -f $a.Name, $a.Status, $a.InterfaceDescription)) } }
    else { [void]$sb.AppendLine('  (no VPN/tunnel adapters present)') }
    $sb.ToString()
}

# ------ system & identity (Iter 3) --------------------------------------------

# Active power plan name (powercfg; standard-user ok). Greedy paren match so plan
# names that themselves contain parens - "HP Optimized (recommended)" - come through whole.
function Get-ActivePowerPlan {
    try {
        $line = (powercfg /getactivescheme 2>$null | Out-String)
        if ($line -match '\((.+)\)') { $matches[1] } else { $line.Trim() }
    } catch { 'unavailable' }
}

# TPM + Secure Boot state (read-only). Both typically need elevation to read on a
# standard-user session, so empty/blocked results are labelled clearly rather than shown blank.
function Get-DeviceSecurityInfo {
    $tpmPresent=''; $tpmReady=''; $tpmVer=''
    try { $t = Get-Tpm -ErrorAction Stop; $tpmPresent = "$($t.TpmPresent)"; $tpmReady = "$($t.TpmReady)"; $tpmVer = "$($t.ManufacturerVersion)" } catch {}
    if (-not $tpmPresent) { $tpmPresent = 'unknown (run elevated)' }
    if (-not $tpmReady)   { $tpmReady   = 'unknown' }
    $sb = 'unknown'
    try { $sb = if (Confirm-SecureBootUEFI -ErrorAction Stop) { 'On' } else { 'Off' } }
    catch { $sb = 'unknown (run elevated, or legacy BIOS)' }
    [PSCustomObject]@{ TpmPresent=$tpmPresent; TpmReady=$tpmReady; TpmVersion=$tpmVer; SecureBoot=$sb }
}

# Recent Reliability Monitor records (Win32_ReliabilityRecords; standard-user ok).
function Get-ReliabilityRecords {
    Get-CimInstance Win32_ReliabilityRecords -ErrorAction SilentlyContinue |
        Sort-Object TimeGenerated -Descending | Select-Object -First 60 |
        Select-Object `
            @{N='Time';E={$_.TimeGenerated}},
            @{N='Source';E={$_.SourceName}},
            @{N='EventID';E={$_.EventIdentifier}},
            @{N='Message';E={($_.Message -replace '\s+',' ').Trim()}},
            @{N='_Full';E={$_.Message}}
}

# Certificates expiring within N days from the machine + user personal stores.
function Get-ExpiringCerts ([int]$days = 60) {
    $cut = (Get-Date).AddDays($days)
    $out = foreach ($s in @(@{Path='Cert:\LocalMachine\My';Scope='Machine'}, @{Path='Cert:\CurrentUser\My';Scope='User'})) {
        Get-ChildItem $s.Path -ErrorAction SilentlyContinue | Where-Object { $_.NotAfter -le $cut } | ForEach-Object {
            [PSCustomObject]@{
                Scope      = $s.Scope
                Subject    = ($_.Subject -replace '^CN=','' -replace ',.*$','')
                Expires    = $_.NotAfter.ToString('yyyy-MM-dd')
                DaysLeft   = [int][math]::Floor(($_.NotAfter - (Get-Date)).TotalDays)
                Thumbprint = $_.Thumbprint
            }
        }
    }
    @($out) | Sort-Object DaysLeft
}

# Cached Kerberos tickets (klist). Read-only, current user, no admin needed.
# First check for GPO-not-applying / trust / auth tickets; stale tickets -> klist purge.
function Get-KerberosTickets {
    $raw = (klist 2>&1 | Out-String).Trim()
    if (-not $raw) { return "klist returned no output (no cached tickets, or not domain/AAD joined)." }
    $raw
}

# Saved credential entries (cmdkey /list). Lists target names only - never secrets.
# Stale entries here are the classic cause of broken mapped drives and SSO loops.
function Get-StoredCredentials {
    $raw = (cmdkey /list 2>&1 | Out-String).Trim()
    if (-not $raw) { return "No stored credentials." }
    $raw
}

# Console + RDP sessions (quser). quser exits 1 with a message when nobody is on.
function Get-LoggedOnUsers {
    $raw = (quser 2>&1 | Out-String).Trim()
    if ($raw -match 'No User exists')   { return "No interactive users logged on." }
    if ($raw -match 'not recognized')   { return "quser is not available on this Windows edition." }
    if (-not $raw) { return "quser returned no output." }
    $raw
}

# Current user context: identity, admin, group memberships, local profiles.
function Get-UserContext {
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("User    : $env:USERDOMAIN\$env:USERNAME")
    [void]$sb.AppendLine("Admin   : $(Test-IsAdmin)")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== Group memberships ===')
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $id.Groups | ForEach-Object { try { $_.Translate([Security.Principal.NTAccount]).Value } catch { $_.Value } } |
            Sort-Object | ForEach-Object { [void]$sb.AppendLine("  $_") }
    } catch { [void]$sb.AppendLine('  (unable to read groups)') }
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('=== Local user profiles ===')
    Get-CimInstance Win32_UserProfile -ErrorAction SilentlyContinue |
        Where-Object { $_.LocalPath -like 'C:\Users\*' } | ForEach-Object {
            $last = if ($_.LastUseTime) { $_.LastUseTime.ToString('yyyy-MM-dd') } else { '' }
            [void]$sb.AppendLine(("  {0,-38} last use {1}  special={2}" -f $_.LocalPath, $last, $_.Special))
        }
    $sb.ToString()
}

# Best-effort Intune/MDM last sync (EnterpriseMgmt scheduled tasks' last run).
function Get-MdmLastSync {
    try {
        $t = Get-ScheduledTask -ErrorAction Stop | Where-Object { $_.TaskPath -like '\Microsoft\Windows\EnterpriseMgmt\*' } |
             ForEach-Object { Get-ScheduledTaskInfo -InputObject $_ -ErrorAction SilentlyContinue } |
             Where-Object { $_.LastRunTime } | Sort-Object LastRunTime -Descending | Select-Object -First 1
        if ($t) { $t.LastRunTime.ToString('yyyy-MM-dd HH:mm') } else { $null }
    } catch { $null }
}

# ------ peripherals (Iter 4) --------------------------------------------------

# Decode a WmiMonitorID uint16[] (ASCII codes, 0-padded) into a string.
function _WmiStr ($arr) {
    if (-not $arr) { return '' }
    (($arr | Where-Object { $_ -gt 0 } | ForEach-Object { [char]$_ }) -join '').Trim()
}

# Connected displays via WmiMonitorID (root\wmi; standard-user ok) - asset-friendly
# (manufacturer / model / serial / year). Virtual/remote displays may not report EDID.
function Get-TopProcessSample ([int]$Seconds = 3, [int]$Top = 30) {
    # Two-point CPU sample - real CPU %, Task Manager style. Get-Process .CPU is
    # cumulative seconds since process start and says nothing about "now".
    # Sleeps for $Seconds, so callers MUST run this off-thread (Invoke-AsyncRead).
    $cores = [Environment]::ProcessorCount
    $s1 = @{}
    foreach ($p in Get-Process) { try { $s1[$p.Id] = $p.TotalProcessorTime.TotalMilliseconds } catch {} }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    Start-Sleep -Milliseconds ($Seconds * 1000)
    $elapsed = $sw.Elapsed.TotalMilliseconds
    $rows = foreach ($p in Get-Process) {
        $cpu = $null
        try {
            if ($s1.ContainsKey($p.Id)) {
                $cpu = [math]::Max(0, [math]::Round((($p.TotalProcessorTime.TotalMilliseconds - $s1[$p.Id]) / ($elapsed * $cores)) * 100, 1))
            }
        } catch {}
        [PSCustomObject]@{
            'CPU %'   = $cpu     # null = started mid-sample or access denied
            'RAM(MB)' = [math]::Round($p.WorkingSet64/1MB,1)
            Id        = $p.Id
            Name      = $p.ProcessName
        }
    }
    # Sort by CPU %, then RAM as tiebreaker - on an idle machine every row ties
    # at 0% CPU, so without the RAM key the top list is arbitrary small svchosts
    # instead of the actual memory hogs.
    @($rows | Sort-Object @{Expression={ if ($null -eq $_.'CPU %') { -1.0 } else { [double]$_.'CPU %' } }; Descending=$true},
                          @{Expression={ [double]$_.'RAM(MB)' }; Descending=$true} |
        Select-Object -First $Top)
}

function Get-GpuInfo {
    # Win32_VideoController.AdapterRAM is a uint32 - it caps at 4 GB, so every
    # modern card lies (an RTX 3090 reports 4095 MB). The display driver stores
    # the true size as a QWORD (HardwareInformation.qwMemorySize) under its
    # class key; match it to the controller by MatchingDeviceId prefix.
    $regRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    $keys = @(Get-ChildItem $regRoot -ErrorAction SilentlyContinue |
        Where-Object { $_.PSChildName -match '^\d{4}$' } |
        ForEach-Object { Get-ItemProperty $_.PSPath -ErrorAction SilentlyContinue })
    @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | ForEach-Object {
        $pnp = "$($_.PNPDeviceID)"
        $qw = $null
        foreach ($k in $keys) {
            if ($k.MatchingDeviceId -and $pnp -like "$($k.MatchingDeviceId)*") {
                $qw = $k.'HardwareInformation.qwMemorySize'; break
            }
        }
        $mb = if ($qw) { [math]::Round($qw/1MB,0) } else { [math]::Round($_.AdapterRAM/1MB,0) }
        [PSCustomObject]@{
            Name          = $_.Name
            'VRAM(MB)'    = $mb
            DriverVersion = $_.DriverVersion
            Resolution    = "$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution)"
        }
    })
}

function Get-DisplayInfo {
    Get-CimInstance -Namespace root\wmi -ClassName WmiMonitorID -ErrorAction SilentlyContinue | ForEach-Object {
        [PSCustomObject]@{
            Manufacturer = (_WmiStr $_.ManufacturerName)
            Model        = (_WmiStr $_.UserFriendlyName)
            Serial       = (_WmiStr $_.SerialNumberID)
            Year         = $_.YearOfManufacture
            Active       = $_.Active
        }
    }
}

# Audio devices (Win32_SoundDevice). The *default* in/out device needs the MMDevice
# COM API (not an inbox cmdlet), so we list devices only.
function Get-AudioDevices {
    Get-CimInstance Win32_SoundDevice -ErrorAction SilentlyContinue |
        Select-Object @{N='Name';E={$_.Name}}, @{N='Manufacturer';E={$_.Manufacturer}}, @{N='Status';E={$_.Status}}
}

# Camera / imaging devices (PnP Camera + Image classes).
function Get-CameraInfo {
    Get-PnpDevice -Class Camera, Image -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.FriendlyName } |
        Select-Object @{N='Name';E={$_.FriendlyName}}, @{N='Class';E={$_.Class}}, @{N='Status';E={$_.Status}}, @{N='InstanceId';E={$_.InstanceId}}
}

# Present USB devices (PnP; standard-user ok).
function Get-UsbDevices {
    Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId -match '^USB' -and $_.FriendlyName } |
        Select-Object @{N='Name';E={$_.FriendlyName}}, @{N='Class';E={$_.Class}}, @{N='Status';E={$_.Status}} |
        Sort-Object Class, Name
}

# Best-effort dock detection: dock-named PnP devices + any USB/DisplayLink NIC that's up.
function Get-DockSummary {
    # Match real docks / USB NICs, but NOT internal "GPIO Dock Mode Indicator" style drivers.
    $docks = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
        $_.FriendlyName -match 'Docking Station|DisplayLink|WD19|WD22|TB16|TB3|Thunderbolt.*Dock|USB-?C.*Dock|Dell.*Dock|HP.*Dock|Lenovo.*Dock|USB.*(Ethernet|LAN|GigE)' -and
        $_.FriendlyName -notmatch 'GPIO|Indicator|Mode|Detach|Policy'
    } | Select-Object -ExpandProperty FriendlyName -Unique)
    $usbNic = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceDescription -match 'USB|DisplayLink|Dock' -and $_.Status -eq 'Up' } | Select-Object -ExpandProperty InterfaceDescription)
    $sb = New-Object System.Text.StringBuilder
    if ($docks.Count -or $usbNic.Count) {
        [void]$sb.AppendLine("Dock: LIKELY CONNECTED")
        foreach ($d in $docks)  { [void]$sb.AppendLine("  device : $d") }
        foreach ($n in $usbNic) { [void]$sb.AppendLine("  USB NIC: $n") }
    } else {
        [void]$sb.AppendLine("Dock: none detected (no dock-named device or USB NIC up)")
    }
    $sb.ToString()
}

# Installed software from both uninstall registry hives (async-read friendly).
function Get-InstalledSoftware {
    @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
    ) | Where-Object { $_.DisplayName } | Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName -Unique
}

# ------ data helpers (shared by GUI + report) ---------------------------------------------------------------------------------------------------------------

function Test-IsAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Test-NetTarget (network-target validator) and ConvertTo-PingCount now live in
# itmt-lib.ps1 (dot-sourced above) so they can be unit-tested.

function Get-FolderSizeMB ($path) {
    if (-not (Test-Path $path)) { return 0 }
    [math]::Round((Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue |
        Measure-Object Length -Sum).Sum / 1MB, 1)
}

function Remove-WithCount {
    param([string]$Path, [string]$Label)
    if (-not (Test-Path $Path)) {
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0; Note="path not found" }
    }
    $before = Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer }
    $count  = $before.Count
    $sizeMB = [math]::Round(($before | Measure-Object Length -Sum).Sum / 1MB, 1)
    if ($count -eq 0) {
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0; Note="already clean" }
    }
    Remove-Item "$Path\*" -Recurse -Force -ErrorAction SilentlyContinue
    $after   = Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer }
    $deleted = $count - $after.Count
    [PSCustomObject]@{ Label=$Label; Deleted=$deleted; Skipped=$after.Count; FreedMB=$sizeMB; Note="" }
}

function Remove-ThumbnailCache {
    $bf  = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer" -Filter "thumbcache_*.db" -ErrorAction SilentlyContinue
    $sz  = [math]::Round(($bf | Measure-Object Length -Sum).Sum / 1MB, 1)
    $del = 0; $sk = 0
    foreach ($f in $bf) { try { Remove-Item $f.FullName -Force -ErrorAction Stop; $del++ } catch { $sk++ } }
    [PSCustomObject]@{ Label="Thumbnail Cache"; Deleted=$del; Skipped=$sk; FreedMB=$sz; Note="" }
}

function Get-SystemSummary {
    # Each CIM read is guarded so a broken WMI repository degrades to "unavailable"
    # per field instead of throwing and taking down the dashboard / report / collect.
    $cs   = try { Get-CimInstance Win32_ComputerSystem -ErrorAction Stop } catch { $null }
    $os   = try { Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } catch { $null }
    $cpu  = try { Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1 } catch { $null }
    $bios = try { Get-CimInstance Win32_BIOS -ErrorAction Stop } catch { $null }
    if ($os) {
        $totalRam  = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1)
        $freeRam   = [math]::Round($os.FreePhysicalMemory / 1MB, 1)
        $usedRam   = [math]::Round($totalRam - $freeRam, 1)
        $ramPct    = if ($totalRam -gt 0) { [math]::Round(($usedRam / $totalRam) * 100, 0) } else { 0 }
        $uptime    = (Get-Date) - $os.LastBootUpTime
        $uptimeStr = "$($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m"
        $lastBoot  = $os.LastBootUpTime
    } else {
        $totalRam = 0; $usedRam = 0; $ramPct = 0; $uptimeStr = 'unavailable'; $lastBoot = $null
    }
    [PSCustomObject]@{
        Hostname  = if ($cs)   { $cs.Name } else { $env:COMPUTERNAME }
        Model     = if ($cs)   { "$($cs.Manufacturer) $($cs.Model)" } else { 'unavailable' }
        OS        = if ($os)   { "$($os.Caption) ($($os.Version))" } else { 'unavailable' }
        BIOS      = if ($bios) { "$($bios.Manufacturer) v$($bios.SMBIOSBIOSVersion)" } else { 'unavailable' }
        Serial    = if ($bios) { "$($bios.SerialNumber)".Trim() } else { 'unavailable' }
        Domain    = if ($cs)   { $cs.Domain } else { 'unavailable' }
        CPU       = if ($cpu)  { $cpu.Name } else { 'unavailable' }
        Cores     = if ($cpu)  { "$($cpu.NumberOfCores)C / $($cpu.NumberOfLogicalProcessors)T" } else { 'n/a' }
        RamTotal  = $totalRam
        RamUsed   = $usedRam
        RamPct    = $ramPct
        Uptime    = $uptimeStr
        LastBoot  = $lastBoot
        User      = $env:USERNAME
        IsAdmin   = (Test-IsAdmin)
    }
}

function Get-DiskInfo {
    Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Used -ne $null } | ForEach-Object {
        $total = [math]::Round(($_.Used + $_.Free) / 1GB, 1)
        $used  = [math]::Round($_.Used / 1GB, 1)
        $free  = [math]::Round($_.Free / 1GB, 1)
        $pct   = if ($total -gt 0) { [math]::Round(($used / $total) * 100, 0) } else { 0 }
        [PSCustomObject]@{ Drive=$_.Name; "Total(GB)"=$total; "Used(GB)"=$used; "Free(GB)"=$free; "Used%"=$pct }
    }
}

function Get-BatteryInfo {
    $b = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
    if (-not $b) { return $null }
    $map = @{1="Discharging";2="AC Power";3="Fully Charged";4="Low";5="Critical";
             6="Charging";7="Charging/High";8="Charging/Low";9="Charging/Critical";10="Undefined";11="Partially Charged"}
    $status = if ($map.ContainsKey([int]$b.BatteryStatus)) { $map[[int]$b.BatteryStatus] } else { "Unknown" }

    $designMwh=$null; $fullMwh=$null; $cycle=$null; $mfr=$null
    $ws = Get-WmiObject -Namespace "root\WMI" -Class BatteryStaticData -ErrorAction SilentlyContinue | Select-Object -First 1
    $wf = Get-WmiObject -Namespace "root\WMI" -Class BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($ws -and $wf -and $ws.DesignedCapacity -gt 0) {
        $designMwh=$ws.DesignedCapacity; $fullMwh=$wf.FullChargedCapacity; $mfr=$ws.ManufactureName
    } else {
        $rpt = "$env:TEMP\itmt_batrpt.html"
        powercfg /batteryreport /output $rpt 2>&1 | Out-Null
        if (Test-Path $rpt) {
            $h = Get-Content $rpt -Raw -ErrorAction SilentlyContinue
            if ($h) {
                $md = [regex]::Match($h,'DESIGN CAPACITY\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)\s*mWh')
                $mf = [regex]::Match($h,'FULL CHARGE CAPACITY\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)\s*mWh')
                $mc = [regex]::Match($h,'CYCLE COUNT\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)')
                $mm = [regex]::Match($h,'MANUFACTURER\s*</span[^>]*>\s*<span[^>]*>\s*([^<]+)')
                if ($md.Success){$designMwh=[int]($md.Groups[1].Value -replace ',','')}
                if ($mf.Success){$fullMwh=[int]($mf.Groups[1].Value -replace ',','')}
                if ($mc.Success){$cycle=[int]($mc.Groups[1].Value -replace ',','')}
                if ($mm.Success){$mfr=$mm.Groups[1].Value.Trim()}
            }
            Remove-Item $rpt -Force -ErrorAction SilentlyContinue
        }
    }
    $health = if ($designMwh -and $designMwh -gt 0) { [math]::Round($fullMwh/$designMwh*100,1) } else { $null }
    [PSCustomObject]@{
        Charge=$b.EstimatedChargeRemaining; Status=$status
        DesignMwh=$designMwh; FullMwh=$fullMwh; Health=$health
        Wear=if($health){[math]::Round(100-$health,1)}else{$null}
        Cycle=$cycle; Manufacturer=$mfr
    }
}

function Get-EnrollmentInfo {
    $raw = & dsregcmd /status 2>$null
    $h = @{}
    foreach ($line in $raw) {
        if ($line -match '^\s*([A-Za-z][A-Za-z0-9 _\-]+?)\s*:\s*(.+?)\s*$') {
            $key = $matches[1].Trim()
            if (-not $h.ContainsKey($key)) { $h[$key] = $matches[2].Trim() }
        }
    }
    [PSCustomObject]@{
        AzureAdJoined    = $h['AzureAdJoined']
        DomainJoined     = $h['DomainJoined']
        EnterpriseJoined = $h['EnterpriseJoined']
        DeviceId         = $h['DeviceId']
        TenantName       = $h['TenantName']
        TenantId         = $h['TenantId']
        MDM              = if ($h['MDMUrl']) { $h['MDMUrl'] } else { $h['MDM'] }
        DeviceAuthStatus = $h['DeviceAuthStatus']
        IdpDomain        = $h['IdpDomain']
        Raw              = ($raw -join "`r`n")
    }
}

function Get-BitLockerInfo {
    # Returns an array (possibly empty). Get-BitLockerVolume needs admin.
    $out = @()
    try {
        foreach ($v in (Get-BitLockerVolume -ErrorAction Stop)) {
            $recId = ($v.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' } |
                Select-Object -First 1).KeyProtectorId
            $out += [PSCustomObject]@{
                Drive         = $v.MountPoint
                Protection    = "$($v.ProtectionStatus)"
                Encryption    = "$($v.EncryptionPercentage)%"
                Status        = "$($v.VolumeStatus)"
                Method        = "$($v.EncryptionMethod)"
                RecoveryKeyId = $recId
            }
        }
    } catch {}
    # Return the array as-is. Callers wrap with @(...) where they need array
    # semantics; using a unary-comma here wrapped an *empty* result in an extra
    # layer, so a machine with no readable volumes counted as 1 in the summary.
    $out
}

function Get-PendingReboot {
    $reasons = @()
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $reasons += 'Component-Based Servicing' }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $reasons += 'Windows Update' }
    $sm = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue
    if ($sm.PendingFileRenameOperations) { $reasons += 'Pending file-rename operations' }
    $cn1 = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName' -ErrorAction SilentlyContinue).ComputerName
    $cn2 = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName' -ErrorAction SilentlyContinue).ComputerName
    if ($cn1 -and $cn2 -and $cn1 -ne $cn2) { $reasons += 'Pending computer rename' }
    [PSCustomObject]@{ Pending = ($reasons.Count -gt 0); Reasons = $reasons }
}

function Get-UpdateInfo {
    $hotfix = Get-HotFix -ErrorAction SilentlyContinue | Sort-Object InstalledOn -Descending |
        Select-Object -First 15 HotFixID, Description, InstalledOn
    $lastInstall = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\Results\Install' -ErrorAction SilentlyContinue).LastSuccessTime
    $lastSearch  = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\Results\Detect'  -ErrorAction SilentlyContinue).LastSuccessTime
    $failures = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WindowsUpdateClient'; Id=20} -MaxEvents 10 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N='Detail';E={$_.Message -replace '\s+',' '}}
    [PSCustomObject]@{ Hotfixes=$hotfix; LastInstall=$lastInstall; LastSearch=$lastSearch; Failures=@($failures) }
}

# ---- v5.4: SD ticket killers (read-only) --------------------------------------

function Get-DefenderStatus {
    # AV posture. Prefers the Defender module; falls back to SecurityCenter2 so a
    # device running third-party AV still gets an answer instead of an error.
    try {
        $s = Get-MpComputerStatus -ErrorAction Stop
        [PSCustomObject]@{
            Kind               = 'Defender'
            AntivirusEnabled   = [bool]$s.AntivirusEnabled
            RealTimeProtection = [bool]$s.RealTimeProtectionEnabled
            TamperProtected    = [bool]$s.IsTamperProtected
            SigAgeDays         = [int]$s.AntivirusSignatureAge
            SigLastUpdated     = "$($s.AntivirusSignatureLastUpdated)"
            LastQuickScan      = "$($s.QuickScanEndTime)"
            Engine             = "$($s.AMEngineVersion)"
        }
    } catch {
        $av = Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue
        if ($av) { [PSCustomObject]@{ Kind='ThirdParty'; Products=@($av | ForEach-Object { "$($_.displayName)" }) } }
        else { $null }
    }
}

function Get-DomainTrustInfo {
    # Machine-account secure channel to the DC - the "trust relationship between this
    # workstation and the primary domain failed" check. Read-only (no -Repair).
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    if (-not $cs -or -not $cs.PartOfDomain) {
        return [PSCustomObject]@{ Joined=$false; Domain="$(if ($cs) { $cs.Workgroup })"; Healthy=$null
            Note='Not domain-joined (workgroup or Azure AD-only) - the secure channel does not apply.' }
    }
    try {
        $ok = Test-ComputerSecureChannel -ErrorAction Stop
        [PSCustomObject]@{ Joined=$true; Domain=$cs.Domain; Healthy=[bool]$ok
            Note=$(if ($ok) { 'Secure channel to the domain is healthy.' }
                   else { 'BROKEN - machine password out of sync. Typical fix: Reset-ComputerMachinePassword or rejoin.' }) }
    } catch {
        [PSCustomObject]@{ Joined=$true; Domain=$cs.Domain; Healthy=$false
            Note="Could not verify (DC unreachable?): $($_.Exception.Message)" }
    }
}

function Get-TimeSyncStatus {
    # Windows Time state (w32tm) - clock skew silently breaks Kerberos/SSO. The raw
    # output (source, stratum, last successful sync) is readable as-is.
    (w32tm /query /status 2>&1 | Out-String).Trim()
}

function Get-MappedDrives {
    # SMB drive mappings with live status - first check for "my drive is gone" tickets.
    @(Get-SmbMapping -ErrorAction SilentlyContinue | Select-Object Status, LocalPath, RemotePath)
}

function Get-ShareTest ($unc) {
    # UNC reachability ladder. Called via Invoke-AsyncRead - a dead server can hang
    # Test-Path/445 probes for many seconds and must never block the UI thread.
    $lines = @("SHARE TEST  $unc", "")
    $server = (($unc -replace '^\\\\','') -split '\\')[0]
    $ip = $null
    try { $ip = ([System.Net.Dns]::GetHostAddresses($server) | Select-Object -First 1).IPAddressToString } catch {}
    $lines += ('[1] DNS resolve : {0,-26} {1}' -f $server, $(if ($ip) { "PASS ($ip)" } else { 'FAIL (name does not resolve)' }))
    $tcp = $false
    if ($ip) { $tcp = [bool](Test-NetConnection -ComputerName $server -Port 445 -WarningAction SilentlyContinue -ErrorAction SilentlyContinue).TcpTestSucceeded }
    $lines += ('[2] SMB TCP 445 : {0,-26} {1}' -f $server, $(if ($tcp) { 'PASS' } else { 'FAIL (port blocked or host down)' }))
    $ok = $false
    if ($tcp) { $ok = Test-Path -LiteralPath $unc -ErrorAction SilentlyContinue }
    $lines += ('[3] Share access: {0,-26} {1}' -f $unc, $(if ($ok) { 'PASS (reachable as this user)' } else { 'FAIL (no access, or path not found)' }))
    $lines
}

function Get-EventsAround ([datetime]$Center, [int]$Minutes = 5) {
    # "It broke at 14:02" - System + Application events in a +/- window, oldest first,
    # shaped like the Logs presets so the live filter and row tooltips just work.
    $ev = Get-WinEvent -FilterHashtable @{
        LogName   = @('System','Application')
        StartTime = $Center.AddMinutes(-$Minutes)
        EndTime   = $Center.AddMinutes($Minutes)
    } -ErrorAction SilentlyContinue
    @($ev | Sort-Object TimeCreated | Select-Object @{N='Time';E={$_.TimeCreated.ToString('HH:mm:ss')}},
        @{N='Log';E={$_.LogName}}, @{N='Level';E={$_.LevelDisplayName}}, @{N='Source';E={$_.ProviderName}}, Id,
        @{N='Message';E={$m = ("$($_.Message)" -replace '\s+',' ').Trim(); $m.Substring(0, [Math]::Min(200, $m.Length))}},
        @{N='_Full';E={$_.Message}})
}

function Get-DriverInventory {
    # Driver inventory (driverquery /v) - the companion to Problem Devices. Async caller.
    @(driverquery /v /fo csv 2>$null | ConvertFrom-Csv |
        Select-Object 'Module Name','Display Name','Driver Type','State','Start Mode','Link Date','Path')
}

# ---- v5.5: backup/restore health (Tier 2 backlog) ------------------------------

function Get-VssWriters {
    # Writer enumeration can take several seconds - async caller. The pure text
    # parser lives in itmt-lib.ps1 (unit-tested); Raw is kept so the handler can
    # fall back to it when parsing yields nothing (localized Windows).
    $raw = (vssadmin list writers 2>&1 | Out-String)
    [PSCustomObject]@{ Writers = @(ConvertFrom-VssWriters $raw); Raw = $raw.Trim() }
}

function Get-ShadowCopies {
    # Existing shadow copies via CIM (localization-proof, unlike vssadmin text).
    @(Get-CimInstance Win32_ShadowCopy -ErrorAction SilentlyContinue |
        Sort-Object InstallDate -Descending |
        Select-Object @{N='Created';E={$_.InstallDate}}, @{N='Volume';E={$_.VolumeName}}, @{N='Shadow ID';E={$_.ID}})
}

function Get-PerfScores {
    # v5.6: cached WinSAT scores (Win32_WinSAT, 1.0-9.9) - hardware-class context
    # for slow-device tickets in one instant read. Nothing is benchmarked here;
    # idle maintenance keeps the stored assessment fresh on most machines.
    $w = Get-CimInstance Win32_WinSAT -ErrorAction SilentlyContinue
    if (-not $w) { return $null }
    $assessed = $null
    try {
        $f = Get-ChildItem "$env:WINDIR\Performance\WinSAT\DataStore\*Formal.Assessment*.xml" -ErrorAction SilentlyContinue |
             Sort-Object LastWriteTime -Descending | Select-Object -First 1
        if ($f) { $assessed = $f.LastWriteTime.ToString('yyyy-MM-dd') }
    } catch {}
    [PSCustomObject]@{
        State    = [int]$w.WinSATAssessmentState   # 1 = valid
        Base     = [double]$w.WinSPRLevel
        Cpu      = [double]$w.CPUScore
        Memory   = [double]$w.MemoryScore
        Graphics = [double]$w.GraphicsScore
        Disk     = [double]$w.DiskScore
        Assessed = $assessed
    }
}

function Get-DirtyBitStatus {
    # v5.5 fix: chkntfs.exe refuses to LAUNCH from PowerShell on some Win11 installs
    # (CreateProcess "Access is denied" even elevated - seen live on the dev machine;
    # stock ACLs, asInvoker manifest, no IFEO/mitigation entry). Read the same facts
    # from primary sources instead: fsutil for the dirty bit (needs admin - the app
    # always is), BootExecute for a scheduled boot-time check.
    $lines = @(((fsutil dirty query $env:SystemDrive 2>&1 | Out-String).Trim()), "")
    $be = @((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue).BootExecute)
    $lines += "BootExecute entries:"
    foreach ($b in $be) { $lines += "  $b" }
    $extra = @($be | Where-Object { "$_".Trim() -and "$_".Trim() -ne 'autocheck autochk *' })
    $lines += $(if ($extra.Count) { "Non-default entry present - a boot-time check (or a third-party autochk hook) IS scheduled." }
                else { "No boot-time chkdsk scheduled (default 'autocheck autochk *' only)." })
    $lines -join "`r`n"
}

function Get-DiskHealth {
    try {
        Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
            $rc = $null
            try { $rc = Get-StorageReliabilityCounter -PhysicalDisk $_ -ErrorAction Stop } catch {}
            [PSCustomObject]@{
                Disk       = $_.FriendlyName
                Media      = "$($_.MediaType)"
                Health     = "$($_.HealthStatus)"
                OpStatus   = ($_.OperationalStatus -join ',')
                "Size(GB)" = [math]::Round($_.Size/1GB,0)
                "Temp(C)"  = if ($rc) { $rc.Temperature } else { $null }
                "Wear%"    = if ($rc) { $rc.Wear } else { $null }
            }
        }
    } catch {
        Get-CimInstance Win32_DiskDrive -ErrorAction SilentlyContinue |
            Select-Object Model, @{N='Health';E={$_.Status}}, @{N='Size(GB)';E={[math]::Round($_.Size/1GB,0)}}
    }
}

function Get-ProblemDevices {
    Get-CimInstance Win32_PnPEntity -ErrorAction SilentlyContinue |
        Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0 } |
        Select-Object Name, @{N='ErrorCode';E={$_.ConfigManagerErrorCode}}, @{N='DeviceID';E={$_.DeviceID}}
}

function Get-CrashHistory {
    $bug = Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001; ProviderName='Microsoft-Windows-WER-SystemErrorReporting'} -MaxEvents 10 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N='Type';E={'BugCheck (BSOD)'}}, @{N='Detail';E={($_.Message -replace '\s+',' ').Substring(0,[Math]::Min(220,($_.Message -replace '\s+',' ').Length))}}
    $unexpected = Get-WinEvent -FilterHashtable @{LogName='System'; Id=41} -MaxEvents 10 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N='Type';E={'Unexpected shutdown (Kernel-Power 41)'}}, @{N='Detail';E={'Power loss / hard reset'}}
    @($bug) + @($unexpected) | Sort-Object TimeCreated -Descending
}

# ---- Optimize: startup enumeration (read-only), triage, quick optimize -------
# Enterprise reads startup entries only (for the Slowness Triage count). Startup
# *management* was removed in v5.0 - on Intune-managed devices it is policy-owned.

# Read StartupApproved flag: odd first byte = Disabled, else Enabled (Task Manager's scheme).
function Get-StartupApprovedState ($key, $name) {
    try {
        $b = (Get-ItemProperty -Path $key -Name $name -ErrorAction Stop).$name
        if ($b -is [byte[]] -and $b.Length -ge 1 -and (($b[0] -band 1) -eq 1)) { 'Disabled' } else { 'Enabled' }
    } catch { 'Enabled' }
}

function Get-StartupItems {
    $aRunHKCU = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
    $aRunHKLM = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run'
    $aFolHKCU = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
    $aFolHKLM = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder'
    $items = @()
    foreach ($r in @(
        @{Path='HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved=$aRunHKCU; Loc='HKCU Run'; Hive='HKCU'},
        @{Path='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved=$aRunHKLM; Loc='HKLM Run'; Hive='HKLM'},
        @{Path='HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved=$aRunHKLM; Loc='HKLM Run (x86)'; Hive='HKLM'}
    )) {
        if (Test-Path $r.Path) {
            $props = Get-ItemProperty -Path $r.Path
            foreach ($p in $props.PSObject.Properties) {
                if ($p.Name -match '^PS(Path|ParentPath|ChildName|Drive|Provider)$') { continue }
                $items += [PSCustomObject]@{
                    Name=$p.Name; Status=(Get-StartupApprovedState $r.Approved $p.Name); Location=$r.Loc; Command="$($p.Value)"
                    _Approved=$r.Approved; _ValueName=$p.Name; _Hive=$r.Hive
                }
            }
        }
    }
    foreach ($f in @(
        @{Dir=[Environment]::GetFolderPath('Startup'); Approved=$aFolHKCU; Loc='User Startup'; Hive='HKCU'},
        @{Dir=[Environment]::GetFolderPath('CommonStartup'); Approved=$aFolHKLM; Loc='Common Startup'; Hive='HKLM'}
    )) {
        if ($f.Dir -and (Test-Path $f.Dir)) {
            Get-ChildItem $f.Dir -File -ErrorAction SilentlyContinue | ForEach-Object {
                $items += [PSCustomObject]@{
                    Name=$_.BaseName; Status=(Get-StartupApprovedState $f.Approved $_.Name); Location=$f.Loc; Command="$($_.FullName)"
                    _Approved=$f.Approved; _ValueName=$_.Name; _Hive=$f.Hive
                }
            }
        }
    }
    $items | Sort-Object Status, Name
}

function Get-SlownessTriage {
    $r = @()
    $s    = Get-SystemSummary
    $disk = Get-DiskInfo | Where-Object Drive -eq C | Select-Object -First 1
    # Same thresholds as the Dashboard RAM bar (Get-MetricLevel: warn >=70, crit >=90) -
    # the two views must never disagree about the same metric.
    $ramR = @{ crit='FAIL'; warn='WARN'; ok='OK' }[(Get-MetricLevel $s.RamPct 'ram')]
    $r += [PSCustomObject]@{ Check='RAM pressure'; Result=$ramR; Detail="$($s.RamUsed)/$($s.RamTotal) GB ($($s.RamPct)%)" }
    if ($disk) {
        # Deliberately absolute free-GB, not the Dashboard's used-% axis: for "can this
        # device breathe" triage, GB of headroom is the truthful signal on large drives.
        $dR = if ($disk.'Free(GB)' -lt 10) {'FAIL'} elseif ($disk.'Free(GB)' -lt 25) {'WARN'} else {'OK'}
        $r += [PSCustomObject]@{ Check='Free disk (C:)'; Result=$dR; Detail="$($disk.'Free(GB)') GB free ($($disk.'Used%')% used)" }
    }
    $upDays = ((Get-Date) - (Get-CimInstance Win32_OperatingSystem).LastBootUpTime).Days
    $r += [PSCustomObject]@{ Check='Uptime'; Result=$(if($upDays -gt 14){'WARN'}else{'OK'}); Detail="$upDays days since last boot" }
    $pr = Get-PendingReboot
    $r += [PSCustomObject]@{ Check='Pending reboot'; Result=$(if($pr.Pending){'WARN'}else{'OK'}); Detail=$(if($pr.Pending){$pr.Reasons -join ', '}else{'none'}) }
    $en = @(Get-StartupItems | Where-Object Status -eq 'Enabled').Count
    $r += [PSCustomObject]@{ Check='Startup apps (enabled)'; Result=$(if($en -gt 15){'WARN'}else{'OK'}); Detail="$en enabled" }
    $dh  = Get-DiskHealth
    $bad = @($dh | Where-Object { "$($_.Health)" -ne 'Healthy' -and "$($_.Health)" -ne 'OK' })
    $r += [PSCustomObject]@{ Check='Disk health'; Result=$(if($bad.Count){'FAIL'}else{'OK'}); Detail=(($dh | ForEach-Object {"$($_.Disk)=$($_.Health)"}) -join '; ') }
    $tmp = (Get-FolderSizeMB $env:TEMP) + (Get-FolderSizeMB 'C:\Windows\Temp') + (Get-FolderSizeMB 'C:\Windows\SoftwareDistribution\Download')
    $r += [PSCustomObject]@{ Check='Reclaimable temp/cache'; Result=$(if($tmp -gt 1024){'WARN'}else{'OK'}); Detail="$([math]::Round($tmp)) MB" }
    # Hardware class from the stored WinSAT assessment - "is this machine just
    # old?" is triage context, not a remediation, so it reads as INFO.
    $ws = Get-PerfScores
    if ($ws -and $ws.State -eq 1 -and $ws.Base -gt 0) {
        $r += [PSCustomObject]@{ Check='Hardware class (WinSAT)'; Result='INFO'
            Detail=('base {0:N1} - CPU {1:N1}, RAM {2:N1}, disk {3:N1}{4}' -f $ws.Base, $ws.Cpu, $ws.Memory, $ws.Disk,
                    $(if ($ws.Disk -lt 6) {' (mechanical/slow disk - set expectations)'} else {''})) }
    }
    $top = Get-Process | Group-Object ProcessName |
        Sort-Object { ($_.Group | Measure-Object WorkingSet -Sum).Sum } -Descending | Select-Object -First 1
    if ($top) {
        $mb = [math]::Round((($top.Group | Measure-Object WorkingSet -Sum).Sum)/1MB)
        $r += [PSCustomObject]@{ Check='Top RAM app'; Result='INFO'; Detail="$($top.Name) ~$mb MB ($($top.Count) procs)" }
    }
    $r
}

# ---- Printers ----------------------------------------------------------------

function Get-Printers {
    $def = (Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue | Where-Object { $_.Default } | Select-Object -First 1).Name
    try {
        Get-Printer -ErrorAction Stop | Select-Object `
            @{N='Default';E={ if ($_.Name -eq $def) {'*'} else {''} }},
            Name, @{N='Status';E={"$($_.PrinterStatus)"}}, @{N='Driver';E={$_.DriverName}},
            @{N='Port';E={$_.PortName}}, @{N='Shared';E={$_.Shared}}
    } catch {
        Get-CimInstance Win32_Printer -ErrorAction SilentlyContinue | Select-Object `
            @{N='Default';E={ if ($_.Default) {'*'} else {''} }},
            Name, @{N='Status';E={"$($_.PrinterStatus)"}}, @{N='Driver';E={$_.DriverName}}, @{N='Port';E={$_.PortName}}
    }
}

function Get-PrintQueue {
    try {
        @(Get-Printer -ErrorAction Stop | ForEach-Object { Get-PrintJob -PrinterName $_.Name -ErrorAction SilentlyContinue }) |
            Select-Object @{N='Printer';E={$_.PrinterName}}, @{N='Document';E={$_.DocumentName}},
                @{N='Owner';E={$_.UserName}}, @{N='Status';E={"$($_.JobStatus)"}},
                @{N='Pages';E={$_.TotalPages}}, @{N='Submitted';E={$_.SubmittedTime}}
    } catch { @() }
}

function Clear-PrintQueue {
    $removed = 0
    try {
        Get-Printer -ErrorAction Stop | ForEach-Object {
            Get-PrintJob -PrinterName $_.Name -ErrorAction SilentlyContinue | ForEach-Object {
                try { Remove-PrintJob -InputObject $_ -ErrorAction Stop; $removed++ } catch {}
            }
        }
    } catch {}
    $removed
}

function Get-Snapshot {
    $os = Get-CimInstance Win32_OperatingSystem
    $c  = Get-PSDrive C -ErrorAction SilentlyContinue
    [PSCustomObject]@{
        Time          = Get-Date
        FreeC_GB      = if ($c) { [math]::Round($c.Free/1GB,2) } else { 0 }
        FreeRAM_GB    = [math]::Round($os.FreePhysicalMemory/1MB,2)
        ProcCount     = (Get-Process).Count
        SvcRunning    = @(Get-Service | Where-Object { $_.Status -eq 'Running' }).Count
        PendingReboot = (Get-PendingReboot).Pending
        UserTempMB    = (Get-FolderSizeMB $env:TEMP)
    }
}

# Pure collector: RETURNS the full-diagnostics ordered dict (no side effects), so it
# can run in a background runspace via Invoke-AsyncRead and have its result marshalled
# back to the UI thread (a runspace's $script: scope is not visible to the caller).
# The Collect handler assigns the returned object to $script:DIAG on the UI thread.
function Get-FullDiagnostics {
    [ordered]@{
        System         = Get-SystemSummary
        Disk           = @(Get-DiskInfo)
        Battery        = Get-BatteryInfo
        Enrollment     = Get-EnrollmentInfo
        BitLocker      = @(Get-BitLockerInfo)
        PendingReboot  = Get-PendingReboot
        Updates        = Get-UpdateInfo
        DiskHealth     = @(Get-DiskHealth)
        ProblemDevices = @(Get-ProblemDevices)
        Crashes        = @(Get-CrashHistory)
        CollectedAt    = (Get-Date)
    }
}

# Assemble the data object the lib renderers consume. Uses collected DIAG if present,
# otherwise gathers the lightweight enrollment/reboot facts live so the summary still works.
function Build-ReportData ($ticket, $notes) {
    @{
        System        = Get-SystemSummary
        Disk          = @(Get-DiskInfo)
        Battery       = Get-BatteryInfo
        Enrollment    = if ($script:DIAG) { $script:DIAG.Enrollment }    else { Get-EnrollmentInfo }
        PendingReboot = if ($script:DIAG) { $script:DIAG.PendingReboot } else { Get-PendingReboot }
        Diag          = $script:DIAG
        Cleanup       = @($script:CLEANUP_STATS)
        Ticket        = $ticket
        Notes         = $notes
        Version       = $VERSION
    }
}

# One dashboard's worth of live tile data, gathered in a single call so the
# auto-refresh runspace (v5.11) fetches everything the tiles + sidebar dot need
# in one round trip. Pure reads - safe on any thread.
function Get-DashboardSnapshot {
    @{
        System        = Get-SystemSummary
        DiskC         = (Get-DiskInfo | Where-Object Drive -eq 'C' | Select-Object -First 1)
        Battery       = Get-BatteryInfo
        PendingReboot = Get-PendingReboot
    }
}

# ------ handover bundle (v5.10) -----------------------------------------------
# Run an inbox/native command, capturing stdout+stderr to a text file. Never throws
# (an unavailable/blocked command is recorded in-file), so one bad capture can't
# abort the bundle.
function Save-Native ($path, [scriptblock]$cmd) {
    try { (& $cmd 2>&1 | Out-String).Trim() | Set-Content -Path $path -Encoding UTF8 -ErrorAction Stop }
    catch { "Command failed or unavailable: $($_.Exception.Message)" | Set-Content -Path $path -Encoding UTF8 -ErrorAction SilentlyContinue }
}

# Handover bundle: a timestamped diagnostics ZIP for ticket attachment. Inbox only -
# System.IO.Compression (.NET) + inbox commands. ONE builder for every caller (the
# GUI's async runspace AND the headless collector) so the artifact lists can't drift
# apart again - that drift is how itmt-triage.ps1 went missing from the zips.
# All state arrives as parameters: the async runspace has no UI or script state, so
# $Diag/$CleanupStats rehydrate the script-scope vars Build-ReportData reads, and
# $Version feeds the report footer (Build-ReportData resolves $VERSION dynamically,
# which finds this function's local). Runs standard-user; admin-only reads degrade
# gracefully rather than failing. Returns the zip path.
function Export-HandoverBundle {
    param(
        [string]$Ticket = '',
        [string]$Notes  = '',
        $Diag = $null,
        $CleanupStats = @(),
        [string]$LogFile = '',
        [string]$OutDir  = '',           # '' = Get-ItmtDesktop (itmt-lib.ps1)
        [string]$Version = ''
    )
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $work  = Join-Path $env:TEMP "ITMT_Bundle_$stamp"
    New-Item -ItemType Directory -Path $work -Force | Out-Null

    $script:DIAG          = $Diag
    $script:CLEANUP_STATS = @($CleanupStats)
    $VERSION              = $Version    # read dynamically by Build-ReportData

    $D = Build-ReportData $Ticket $Notes
    (New-ItmtHtmlReport    $D) | Set-Content -Path (Join-Path $work 'report.html')  -Encoding UTF8
    (New-ItmtTicketSummary $D) | Set-Content -Path (Join-Path $work 'summary.txt')  -Encoding UTF8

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
    # Deep triage reads (memory/boot/software/errors/crashes/network) - itmt-triage.ps1
    # is dot-sourced by every caller (GUI entry, the async-read runner, the collector).
    try { (Get-FullTriageText) | Set-Content -Path (Join-Path $work 'triage.txt') -Encoding UTF8 } catch {}
    if ($LogFile -and (Test-Path $LogFile)) { Copy-Item $LogFile (Join-Path $work 'itmt-actions.log') -ErrorAction SilentlyContinue }

    if (-not $OutDir) { $OutDir = Get-ItmtDesktop }
    if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $zip = Join-Path $OutDir "ITMT_Bundle_$stamp.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force -ErrorAction SilentlyContinue }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    $zip
}

