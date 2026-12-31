# ITMT Enterprise - Enterprise-only data functions (enrollment, BitLocker, domain, VSS,
# certificates, handover bundle). Loaded after itmt-lib / itmt-triage / itmt-data by the
# GUI, its async runspaces and the collector. Reads shared with Personal: itmt-data.ps1.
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

# ------ enrollment + encryption ------------------------------------------------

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

# ---- v5.4: SD ticket killers (read-only) --------------------------------------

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

# Facts for the Home page's "Can't sign in" check (Get-ProblemCheck, itmt-data.ps1).
function Get-SignInFacts {
    $t = Get-DomainTrustInfo
    $e = Get-EnrollmentInfo
    @{
        DomainJoined     = [bool]$t.Joined
        CloudJoined      = ("$($e.AzureAdJoined)" -eq 'YES')
        # Get-DomainTrustInfo also says Healthy=$false when no domain controller answered.
        Trust            = $(if ($t.Healthy) { 'ok' } elseif ("$($t.Note)" -like 'Could not verify*') { 'unknown' } else { 'broken' })
        DeviceAuthFailed = ("$($e.DeviceAuthStatus)" -like 'FAILED*')
        TimeService      = ("$((Get-Service W32Time -ErrorAction SilentlyContinue).Status)" -eq 'Running')
    }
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

# ------ full diagnostics ----------------------------------------------------------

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

# ------ composite reads for one-click buttons -----------------------------------

function Get-HardwareInfo {
    [PSCustomObject]@{ System = (Get-SystemSummary); Security = (Get-DeviceSecurityInfo); PowerPlan = "$(Get-ActivePowerPlan)" }
}
function Get-DeviceIdentity {
    [PSCustomObject]@{ Enrollment = (Get-EnrollmentInfo); MdmLastSync = (Get-MdmLastSync) }
}
function Get-UsbDockText {
    (Get-DockSummary) + "`r`n=== USB devices ===`r`n" + (Get-UsbDevices | Format-Table -AutoSize | Out-String)
}

# Slowness triage: shared checks + the stored WinSAT hardware class. Startup is counted
# read-only (management was removed in v5.0 - on managed devices it is policy-owned).
function Get-SlownessTriage {
    $extra = @()
    # Hardware class from the stored WinSAT assessment - "is this machine just
    # old?" is triage context, not a remediation, so it reads as INFO.
    $ws = Get-PerfScores
    if ($ws -and $ws.State -eq 1 -and $ws.Base -gt 0) {
        $extra += [PSCustomObject]@{ Check='Hardware class (WinSAT)'; Result='INFO'
            Detail=('base {0:N1} - CPU {1:N1}, RAM {2:N1}, disk {3:N1}{4}' -f $ws.Base, $ws.Cpu, $ws.Memory, $ws.Disk,
                    $(if ($ws.Disk -lt 6) {' (mechanical/slow disk - set expectations)'} else {''})) }
    }
    $en = @(Get-StartupItems | Where-Object Status -eq 'Enabled').Count
    Get-SlownessCore $en $extra
}

# Assemble the data object the lib renderers consume. Uses the collected $Diag if given,
# otherwise reads the lightweight enrollment/reboot facts live so the summary still works.
function Build-ReportData ($Ticket, $Notes, $Diag, $CleanupStats, [string]$Version) {
    @{
        System        = Get-SystemSummary
        Disk          = @(Get-DiskInfo)
        Battery       = Get-BatteryInfo
        Enrollment    = if ($Diag) { $Diag.Enrollment }    else { Get-EnrollmentInfo }
        PendingReboot = if ($Diag) { $Diag.PendingReboot } else { Get-PendingReboot }
        Diag          = $Diag
        Findings      = @(Get-ProblemCheck 'All')   # same check as Home, run now
        Cleanup       = @($CleanupStats | Where-Object { $_ })
        Ticket        = $Ticket
        Notes         = $Notes
        Version       = $Version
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
# All state arrives as parameters: the async runspace has no UI or script state. Runs
# standard-user; admin-only reads degrade gracefully rather than failing. Returns the
# zip path.
function Export-HandoverBundle {
    param(
        [string]$Ticket = '',
        [string]$Notes  = '',
        $Diag = $null,
        $CleanupStats = @(),
        [string]$LogFile = '',
        [string]$OutDir  = '',           # '' = Get-ItmtDesktop (itmt-data.ps1)
        [string]$Version = ''
    )
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $work  = Join-Path $env:TEMP "ITMT_Bundle_$stamp"
    New-Item -ItemType Directory -Path $work -Force | Out-Null

    $D = Build-ReportData $Ticket $Notes $Diag $CleanupStats $Version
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
