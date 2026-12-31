# ITMT Enterprise - event wiring. Dot-sourced by itmt-enterprise-gui.ps1 AFTER the
# window + $ctl exist. Also holds tab-local helpers (Resolve-NetTarget, Show-Health*/
# Device*, Apply-*Filter, Load-*, Export-Report). Save-Native + Export-HandoverBundle
# live in itmt-ent-data.ps1 since v5.10 (shared with the collector, run off-thread).

# ------ wire: navigation ------------------------------------------------------

(& $ctl "navDashboard").Add_Click({ Show-Page "Dashboard"; Refresh-Dashboard })
(& $ctl "navNetwork").Add_Click({ Show-Page "Network" })
(& $ctl "navHealth").Add_Click({ Show-Page "Health" })
(& $ctl "navDevice").Add_Click({ Show-Page "Device" })
(& $ctl "navServices").Add_Click({ Show-Page "Services" })
(& $ctl "navPrinters").Add_Click({ Show-Page "Printers"; Update-SpoolerStatus })
(& $ctl "navLogs").Add_Click({ Show-Page "Logs" })
(& $ctl "navRepair").Add_Click({ Show-Page "Repair" })
(& $ctl "navCleanup").Add_Click({ Show-Page "Cleanup" })
(& $ctl "navOptimize").Add_Click({ Show-Page "Optimize" })
(& $ctl "navTriage").Add_Click({ Show-Page "Triage" })
(& $ctl "navMonitor").Add_Click({ Show-Page "Monitor" })
(& $ctl "navReport").Add_Click({ Show-Page "Report" })

# Repair banner: a constant informational line (the app is always elevated - the
# v5.2 hard gate), so it uses muted text rather than a status color. Set once;
# SetResourceReference keeps it tracking theme switches.
$repairBanner = & $ctl "repairAdminWarn"
$repairBanner.Text = "All repair operations available (running as Administrator)."
$repairBanner.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextMuted')

# ------ wire: dashboard -------------------------------------------------------

# ------ wire: network ---------------------------------------------------------

# Return the validated target, or $null (and set status) if the box is empty/bad.
function Resolve-NetTarget {
    $t = (& $ctl "netTarget").Text.Trim()
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return $null }
    $t
}

(& $ctl "btnPing").Add_Click({
    $t = Resolve-NetTarget; if (-not $t) { return }
    $o = & $ctl "netOut"
    if ((& $ctl "netCont").IsChecked) {
        # Continuous ping runs until Stop is pressed (ping -t never self-terminates).
        Invoke-LongOp -Command "ping -t $t" -OutBox $o -Label "Ping $t (continuous)"
        return
    }
    $n = ConvertTo-PingCount (& $ctl "netCount").Text
    if ($null -eq $n) { Set-Status "Count must be a whole number 1-10000"; return }
    Invoke-LongOp -Command "ping -n $n $t" -OutBox $o -Label "Ping $t (x$n)"
})
(& $ctl "btnTrace").Add_Click({
    $t = Resolve-NetTarget; if (-not $t) { return }
    Invoke-LongOp -Command "tracert $t" -OutBox (& $ctl "netOut") -Label "Traceroute $t"
})
(& $ctl "btnPathping").Add_Click({
    $t = Resolve-NetTarget; if (-not $t) { return }
    Invoke-LongOp -Command "pathping $t" -OutBox (& $ctl "netOut") -Label "Pathping $t"
})
(& $ctl "btnPortTest").Add_Click({
    $t = Resolve-NetTarget; if (-not $t) { return }
    $p = ConvertTo-PortNumber (& $ctl "netPort").Text
    if ($null -eq $p) { Set-Status "Port must be a whole number 1-65535"; return }
    # $t is Test-NetTarget-validated and $p is a validated integer - no free text reaches the command.
    Invoke-LongOp -Command "Test-NetConnection -ComputerName $t -Port $p -WarningAction SilentlyContinue | Format-List ComputerName, RemoteAddress, RemotePort, PingSucceeded, TcpTestSucceeded | Out-String" `
        -OutBox (& $ctl "netOut") -Label "Port test $t port $p"
})
(& $ctl "btnDns").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim()
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "Resolve-DnsName -Name $t -ErrorAction Stop | Out-String" -OutBox (& $ctl "netOut") -Label "DNS lookup $t"
})
(& $ctl "btnStop").Add_Click({ Stop-LongOp })
(& $ctl "btnTopStop").Add_Click({ Stop-LongOp })
(& $ctl "btnReliability").Add_Click({
    try { Start-Process perfmon.exe -ArgumentList '/rel'; Set-Status "Launched Reliability Monitor" }
    catch { Set-Status "Could not launch Reliability Monitor: $($_.Exception.Message)" }
})
(& $ctl "btnNetClear").Add_Click({ (& $ctl "netOut").Clear() })
# Grey out the count box while Continuous is on (the count is ignored then).
(& $ctl "netCont").Add_Checked({   (& $ctl "netCount").IsEnabled = $false })
(& $ctl "netCont").Add_Unchecked({ (& $ctl "netCount").IsEnabled = $true })
(& $ctl "btnAdapters").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-AdapterText' -Label 'network adapters' -Button (& $ctl "btnAdapters") -OnResult {
        param($d)
        $o = & $ctl "netOut"
        $o.AppendText("`r`n=== Network Adapters ===`r`n" + ($d -join "`r`n")); $o.ScrollToEnd()
    }
})
(& $ctl "btnFlush").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Clear DNS cache ===`r`n"); $o.AppendText((ipconfig /flushdns | Out-String)); $o.ScrollToEnd()
    Write-ActionLog "Flushed DNS cache"
})
(& $ctl "btnArp").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== ARP cache ===`r`n"); $o.AppendText((arp -a | Out-String)); $o.ScrollToEnd()
    Write-ActionLog "Viewed ARP cache"
})
(& $ctl "btnRoute").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Routing table ===`r`n"); $o.AppendText((route print | Out-String)); $o.ScrollToEnd()
    Write-ActionLog "Viewed routing table"
})
(& $ctl "btnConnectivity").Add_Click({
    $raw = (& $ctl "netTarget").Text.Trim()
    $t   = if ($raw -and (Test-NetTarget $raw)) { $raw } else { $null }   # Target box is optional here
    Write-ActionLog "Connectivity ladder (internal target: $(if($t){$t}else{'none'}))"
    Invoke-LongOp -Command (Get-ConnectivityLadderCommand $t) -OutBox (& $ctl "netOut") -Label "Connectivity ladder"
})
(& $ctl "btnConnections").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-ActiveConnections' -Label 'TCP connections' -Button (& $ctl "btnConnections") -OnResult {
        param($d)
        $o = & $ctl "netOut"
        $o.AppendText("`r`n=== Established TCP connections ===`r`n" + ($d | Format-Table -AutoSize | Out-String))
        $o.ScrollToEnd(); Write-ActionLog "Viewed active TCP connections"
    }
})
(& $ctl "btnWifi").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-WifiInfo' -Label 'Wi-Fi' -Button (& $ctl "btnWifi") -OnResult {
        param($d); $o = & $ctl "netOut"; $o.AppendText("`r`n=== Wi-Fi ===`r`n" + ($d -join "`r`n") + "`r`n"); $o.ScrollToEnd()
        Write-ActionLog "Viewed Wi-Fi interface detail"
    }
})
(& $ctl "btnVpn").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-VpnInfo' -Label 'VPN adapters' -Button (& $ctl "btnVpn") -OnResult {
        param($d); $o = & $ctl "netOut"; $o.AppendText("`r`n" + ($d -join "`r`n") + "`r`n"); $o.ScrollToEnd()
        Write-ActionLog "Viewed VPN / tunnel adapters"
    }
})
(& $ctl "btnReleaseRenew").Add_Click({
    if ([System.Windows.MessageBox]::Show("Release and renew the DHCP lease? This briefly drops network connectivity.","Release/Renew IP","YesNo","Warning") -ne "Yes") { return }
    Write-ActionLog "ipconfig /release + /renew"
    Invoke-LongOp -Command "ipconfig /release; ipconfig /renew" -OutBox (& $ctl "netOut") -Label "Release/Renew IP"
})

(& $ctl "btnMappedDrives").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-MappedDrives' -Label 'mapped drives' -Button (& $ctl "btnMappedDrives") -OnResult {
        param($d)
        $o = & $ctl "netOut"; $m = @($d | Where-Object { $_ })
        $text = if ($m.Count) { ($m | Format-Table -AutoSize | Out-String).Trim() } else { "(no SMB drive mappings for this user)" }
        $o.AppendText("`r`n=== Mapped drives ===`r`n$text`r`n")
        $o.ScrollToEnd()
    }
})
(& $ctl "btnShareTest").Add_Click({
    $u = (& $ctl "netUnc").Text.Trim()
    if (-not (Test-UncPath $u)) { Set-Status "Shared folder: use \\server\share[\folder] - letters, digits, . _ `$ & ( ) - and spaces"; return }
    # Async on purpose: DNS/445/Test-Path against a dead server can hang for many seconds.
    Invoke-AsyncRead -FunctionName 'Get-ShareTest' -Arguments @($u) -Label "share test $u" -Button (& $ctl "btnShareTest") -OnResult {
        param($result)
        $o = & $ctl "netOut"
        $o.AppendText("`r`n" + (@($result) -join "`r`n") + "`r`n")
        $o.ScrollToEnd()
    }
    Write-ActionLog "Share test: $u"
})
(& $ctl "btnWifiReport").Add_Click({
    # netsh writes wlan-report-latest.html to ProgramData; copy it to the Desktop
    # (timestamped) and open it. Needs admin - unelevated, netsh prints its own error.
    $dest = ConvertTo-PsLiteral "$(Get-ItmtDesktop)\wlan-report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Invoke-LongOp -OutBox (& $ctl "netOut") -Label "Wi-Fi report" -Command @"
netsh wlan show wlanreport
`$src = "`$env:ProgramData\Microsoft\Windows\WlanReport\wlan-report-latest.html"; `$dest = $dest
if (Test-Path -LiteralPath `$src) { Copy-Item -LiteralPath `$src -Destination `$dest -Force; "Report copied to: `$dest"; Start-Process `$dest }
else { 'wlan-report-latest.html not found - see the netsh output above (no WLAN interface?).' }
"@
})

# ------ wire: health ----------------------------------------------------------

function Show-HealthText ($text) { Show-InfoPane 'health' 'Text'; (& $ctl "healthOut").Text = $text }
function Show-HealthGrid ($data) {
    Show-InfoPane 'health' 'Grid'
    $script:healthData = @($data)
    Apply-HealthFilter
}

function Show-HealthKv ($cards) { Show-KvCards 'health' $cards }

(& $ctl "btnBattery").Add_Click({
    # Async: the powercfg /batteryreport fallback (when WMI capacity classes are absent) is slow.
    Invoke-AsyncRead -FunctionName 'Get-BatteryInfo' -Label 'battery' -Button (& $ctl "btnBattery") -OnResult {
        param($d)
        $b = @($d)[0]
        if (-not $b) { Show-HealthText "No battery detected (desktop or VM)."; return }
        Show-HealthKv @(New-BatteryCards $b)
    }
})
(& $ctl "btnHardware").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-HardwareInfo' -Label 'hardware, TPM, Secure Boot' -Button (& $ctl "btnHardware") -OnResult {
        param($d)
        $h = @($d)[0]; $sec = $h.Security
        # Security & Firmware card (TPM / Secure Boot / active power plan)
        $fw = New-KvCard "Security & Firmware"
        Add-KvRow $fw.Stack "TPM present" $sec.TpmPresent $(if("$($sec.TpmPresent)" -eq 'True'){'ok'}else{'warn'})
        Add-KvRow $fw.Stack "TPM ready"   $sec.TpmReady   $(if("$($sec.TpmReady)" -eq 'True'){'ok'}else{'warn'})
        if ($sec.TpmVersion) { Add-KvRow $fw.Stack "TPM version" $sec.TpmVersion $null }
        Add-KvRow $fw.Stack "Secure Boot" $sec.SecureBoot $(if($sec.SecureBoot -eq 'On'){'ok'}elseif($sec.SecureBoot -eq 'Off'){'crit'}else{'mut'})
        Add-KvRow $fw.Stack "Active power plan" $h.PowerPlan $null
        Show-HealthKv @((New-HardwareCard $h.System), $fw.Card)
    }
})
(& $ctl "btnGpu").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-GpuInfo' -Label 'graphics' -Button (& $ctl "btnGpu") -OnResult { param($d); Show-HealthGrid $d }
})
(& $ctl "btnTopProc").Add_Click({
    # Two-point CPU sample (Task Manager math) - the read sleeps 3 s by design.
    Invoke-AsyncRead -FunctionName 'Get-TopProcessSample' -Label 'top processes (3 s CPU sample)' -Button (& $ctl "btnTopProc") -OnResult { param($d); Show-HealthGrid $d }
})
(& $ctl "btnSoftware").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-InstalledSoftware' -Label 'installed software' -Button (& $ctl "btnSoftware") -OnResult {
        param($d); Show-HealthGrid $d; Write-ActionLog "Viewed installed software ($(@($d).Count))"
    }
})
(& $ctl "btnDiskHealth").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DiskHealth' -Label 'disk health' -Button (& $ctl "btnDiskHealth") -OnResult {
        param($d); Show-HealthGrid $d; Write-ActionLog "Viewed disk health"
    }
})
(& $ctl "btnProblemDev").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-ProblemDevices' -Label 'problem devices' -Button (& $ctl "btnProblemDev") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "No problem devices - all hardware reporting OK (ConfigManagerErrorCode 0)." }
        else { Show-HealthGrid $d }
    }
})
(& $ctl "btnCrashHist").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-CrashHistory' -Label 'crash history' -Button (& $ctl "btnCrashHist") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "No bugchecks or unexpected shutdowns found in the System log." }
        else { Show-HealthGrid $d }
    }
})
(& $ctl "btnRelRecords").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-ReliabilityRecords' -Label 'reliability records' -Button (& $ctl "btnRelRecords") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "No reliability records available (the RAC task may not have run yet)." }
        else { Show-HealthGrid $d }
        Write-ActionLog "Viewed reliability records"
    }
})
(& $ctl "btnDisplays").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DisplayInfo' -Label 'displays' -Button (& $ctl "btnDisplays") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "No displays returned WmiMonitorID data (virtual/remote displays often don't report EDID)." }
        else { Show-HealthGrid $d }
        Write-ActionLog "Viewed displays"
    }
})
(& $ctl "btnAudio").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-AudioDevices' -Label 'audio devices' -Button (& $ctl "btnAudio") -OnResult { param($d); Show-HealthGrid $d; Write-ActionLog "Viewed audio devices" }
})
(& $ctl "btnCamera").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-CameraInfo' -Label 'cameras' -Button (& $ctl "btnCamera") -OnResult {
        param($d)
        if (-not $d) { Show-HealthText "No camera / imaging devices present." } else { Show-HealthGrid $d }
        Write-ActionLog "Viewed camera devices"
    }
})
(& $ctl "btnUsb").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-UsbDockText' -Label 'USB + dock' -Button (& $ctl "btnUsb") -OnResult {
        param($d); Show-HealthText ($d -join "`r`n"); Write-ActionLog "Viewed USB + dock"
    }
})
(& $ctl "healthFilter").Add_TextChanged({ Apply-HealthFilter })

(& $ctl "btnDrivers").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DriverInventory' -Label "driver inventory" -Button (& $ctl "btnDrivers") -OnResult {
        param($result)
        Show-HealthGrid $result
    }
})
(& $ctl "btnVssWriters").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-VssWriters' -Label "VSS writers" -Button (& $ctl "btnVssWriters") -OnResult {
        param($result)
        $r = @($result)[0]
        if ($r -and @($r.Writers).Count) { Show-HealthGrid $r.Writers }
        elseif ($r) { Show-HealthText $r.Raw }   # localized output or a vssadmin error - show it as-is
        else { Show-HealthText "vssadmin returned nothing." }
        Write-ActionLog "Viewed VSS writer health"
    }
})
(& $ctl "btnShadows").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-ShadowCopies' -Label "shadow copies" -Button (& $ctl "btnShadows") -OnResult {
        param($result)
        if (@($result).Count) { Show-HealthGrid @($result) }
        else { Show-HealthText "(no shadow copies found)" }
    }
})
(& $ctl "btnWinsat").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-PerfScores' -Label 'WinSAT scores' -Button (& $ctl "btnWinsat") -OnResult {
        param($d)
        $w = @($d)[0]
        if (-not $w -or $w.Base -le 0) {
            Show-HealthText "No WinSAT assessment stored on this device.`r`n`r`nRun 'winsat formal' from an elevated console (idle maintenance normally keeps this fresh), then check again."
            return
        }
        Show-HealthKv @(New-WinsatCard $w)
        Write-ActionLog "Viewed WinSAT performance scores"
    }
})

# ------ wire: device and compliance -----------------------------------------------------------

function Show-DeviceText ($text) { Show-InfoPane 'device' 'Text'; (& $ctl "deviceOut").Text = $text }
function Show-DeviceGrid ($data) { Show-InfoPane 'device' 'Grid'; (& $ctl "deviceGrid").ItemsSource = @($data) }
function Show-DeviceKv ($cards)  { Show-KvCards 'device' $cards }

(& $ctl "btnEnroll").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DeviceIdentity' -Label 'dsregcmd /status' -Button (& $ctl "btnEnroll") -OnResult {
        param($d)
        $id = @($d)[0]; $e = $id.Enrollment; $sync = $id.MdmLastSync
        $c = New-KvCard "Device Identity"
        Add-KvRow $c.Stack "Azure AD joined"   $e.AzureAdJoined    $(if("$($e.AzureAdJoined)" -eq 'YES'){'ok'}else{'mut'})
        Add-KvRow $c.Stack "Domain joined"     $e.DomainJoined     $(if("$($e.DomainJoined)" -eq 'YES'){'ok'}else{'mut'})
        Add-KvRow $c.Stack "Enterprise joined" $e.EnterpriseJoined $(if("$($e.EnterpriseJoined)" -eq 'YES'){'ok'}else{'mut'})
        if ($e.TenantName)       { Add-KvRow $c.Stack "Tenant name" $e.TenantName $null }
        if ($e.MDM)              { Add-KvRow $c.Stack "MDM"         $e.MDM        $null }
        if ($e.DeviceId)         { Add-KvRow $c.Stack "Device ID"   $e.DeviceId   $null }
        if ($e.DeviceAuthStatus) { Add-KvRow $c.Stack "Device auth" $e.DeviceAuthStatus $null }
        Add-KvRow $c.Stack "MDM last sync" $(if($sync){$sync}else{'n/a (not MDM-managed or not readable)'}) $(if($sync){'ok'}else{'mut'})
        Show-DeviceKv @($c.Card)
    }
})
(& $ctl "btnBitlocker").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-BitLockerInfo' -Label 'BitLocker' -Button (& $ctl "btnBitlocker") -OnResult {
        param($d)
        $b = @($d | Where-Object { $_ })
        if (-not $b.Count) { Show-DeviceText "BitLocker data unavailable - no readable volumes (BitLocker may not be available on this device)."; return }
        # KV cards with status pills, so an unprotected volume is as loud as Secure
        # Boot Off on System Health - the old plain grid hid the compliance signal.
        $cards = @()
        foreach ($v in $b) {
            $c = New-KvCard "BitLocker $($v.Drive)"
            Add-KvRow $c.Stack "Protection" $v.Protection $(if ("$($v.Protection)" -eq 'On') {'ok'} else {'crit'})
            $pct = 0.0; [void][double]::TryParse(("$($v.Encryption)" -replace '%',''), [ref]$pct)
            Add-KvRow $c.Stack "Encryption" $v.Encryption $(if ($pct -ge 100) {'ok'} else {'warn'})
            Add-KvRow $c.Stack "Volume status" $v.Status $null
            Add-KvRow $c.Stack "Method" $v.Method $null
            if ($v.RecoveryKeyId) { Add-KvRow $c.Stack "Recovery key ID" $v.RecoveryKeyId $null }
            $cards += $c.Card
        }
        Show-DeviceKv $cards
    }
})
(& $ctl "btnWinUpdate").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-UpdateInfo' -Label 'update status' -Button (& $ctl "btnWinUpdate") -OnResult {
        param($d)
        $u = @($d)[0]
        $sum = New-KvCard "Windows Update"
        Add-KvRow $sum.Stack "Last successful search"  $u.LastSearch  $null
        Add-KvRow $sum.Stack "Last successful install" $u.LastInstall $null
        Add-KvRow $sum.Stack "Recent failures (event 20)" $u.Failures.Count $(if($u.Failures.Count){'warn'}else{'ok'})
        $cards = @($sum.Card)
        if ($u.Failures.Count) {
            $fc = New-KvCard "Recent Failures"
            foreach ($f in ($u.Failures | Select-Object -First 6)) { Add-KvRow $fc.Stack "$($f.TimeCreated)" $f.Detail $null }
            $cards += $fc.Card
        }
        if ($u.Hotfixes) {
            $hc = New-KvCard "Recent Hotfixes"
            foreach ($hf in ($u.Hotfixes | Select-Object -First 10)) { Add-KvRow $hc.Stack "$($hf.HotFixID)" "$($hf.Description)  $($hf.InstalledOn)" $null }
            $cards += $hc.Card
        }
        Show-DeviceKv $cards
    }
})
(& $ctl "btnPendReboot").Add_Click({
    $p = Get-PendingReboot
    $c = New-KvCard "Pending Reboot"
    # crit, not warn, on purpose: this diverges from Windows Update's amber
    # "attention needed" - in SD triage a pending reboot is the #1 remediation,
    # so it gets the strongest color (see the palette legend in itmt-lib.ps1).
    Add-KvRow $c.Stack "Reboot pending" $(if($p.Pending){"YES"}else{"No"}) $(if($p.Pending){'crit'}else{'ok'})
    if ($p.Pending) { foreach ($r in $p.Reasons) { Add-KvRow $c.Stack "Trigger" $r 'warn' } }
    else { Add-KvRow $c.Stack "Flags" "no CBS / WU / file-rename / rename flags set" $null }
    Show-DeviceKv @($c.Card)
})
(& $ctl "btnGpResult").Add_Click({
    Show-InfoPane 'device' 'Text'; (& $ctl "deviceOut").Text = ""
    Write-ActionLog "gpresult /r"
    Invoke-LongOp -Command "gpresult /r" -OutBox (& $ctl "deviceOut") -Label "Group Policy (gpresult /r)"
})
(& $ctl "btnGpUpdate").Add_Click({
    if ([System.Windows.MessageBox]::Show("Run gpupdate /force? Re-applies Group Policy (computer settings need admin).","Group Policy update","YesNo","Question") -ne "Yes") { return }
    Show-InfoPane 'device' 'Text'; (& $ctl "deviceOut").Text = ""
    Write-ActionLog "gpupdate /force"
    Invoke-LongOp -Command "gpupdate /force" -OutBox (& $ctl "deviceOut") -Label "Group Policy update"
})
(& $ctl "btnCerts").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-ExpiringCerts' -Arguments @(60) -Label 'certificate stores' -Button (& $ctl "btnCerts") -OnResult {
        param($d)
        $c = @($d | Where-Object { $_ })
        if (-not $c.Count) { Show-DeviceText "No certificates expiring within 60 days (machine + user personal stores)." }
        else { Show-DeviceGrid $c }
        Write-ActionLog "Checked expiring certificates (<=60 days): $($c.Count)"
    }
})
(& $ctl "btnUserCtx").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-UserContext' -Label 'user context' -Button (& $ctl "btnUserCtx") -OnResult {
        param($d); Show-DeviceText ($d -join "`r`n"); Write-ActionLog "Viewed user context (groups + profiles)"
    }
})
(& $ctl "btnKlist").Add_Click({
    Show-DeviceText (Get-KerberosTickets)
    Write-ActionLog "Viewed Kerberos tickets (klist)"
})
(& $ctl "btnCmdkey").Add_Click({
    Show-DeviceText (Get-StoredCredentials)
    Write-ActionLog "Viewed stored credentials (cmdkey /list)"
})
(& $ctl "btnQuser").Add_Click({
    Show-DeviceText (Get-LoggedOnUsers)
    Write-ActionLog "Viewed logged-on users (quser)"
})
(& $ctl "btnTrust").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DomainTrustInfo' -Label 'domain secure channel' -Button (& $ctl "btnTrust") -OnResult {
        param($d)
        $t = @($d)[0]
        $c = New-KvCard "Domain Trust"
        Add-KvRow $c.Stack "Domain / workgroup" $t.Domain $null
        Add-KvRow $c.Stack "Domain joined" $(if ($t.Joined) {"Yes"} else {"No"}) $(if ($t.Joined) {'ok'} else {'mut'})
        $lvl = if ($null -eq $t.Healthy) {'mut'} elseif ($t.Healthy) {'ok'} else {'crit'}
        Add-KvRow $c.Stack "Secure channel" $(if ($null -eq $t.Healthy) {"n/a"} elseif ($t.Healthy) {"Healthy"} else {"BROKEN"}) $lvl
        Add-KvRow $c.Stack "Detail" $t.Note $null
        Show-DeviceKv @($c.Card)
        Write-ActionLog "Checked domain secure channel"
    }
})
(& $ctl "btnTimeSync").Add_Click({
    Show-DeviceText (Get-TimeSyncStatus)
    Write-ActionLog "Viewed time-sync status (w32tm)"
})
(& $ctl "btnDefender").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-DefenderStatus' -Label 'AV posture' -Button (& $ctl "btnDefender") -OnResult {
        param($d)
        $s = @($d)[0]
        if (-not $s) { Show-DeviceText "No AV status readable (Defender module and SecurityCenter2 both unavailable)."; return }
        Show-DeviceKv @(New-DefenderCard $s)
        Write-ActionLog "Viewed AV posture"
    }
})
(& $ctl "btnKlistPurge").Add_Click({
    if ([System.Windows.MessageBox]::Show("Purge this session's Kerberos tickets (klist purge)? Fresh tickets are acquired automatically; a lock/unlock completes the refresh.","Purge Kerberos tickets","YesNo","Warning") -ne "Yes") { return }
    $out = (klist purge 2>&1 | Out-String).Trim()
    Show-DeviceText ("KLIST PURGE`r`n`r`n$out`r`n`r`nDone. Lock/unlock (or reconnect to the resource) to acquire fresh tickets.")
    Write-ActionLog "Purged Kerberos tickets (klist purge)"
})
(& $ctl "btnCmdkeyDel").Add_Click({
    $t = (& $ctl "credTarget").Text.Trim()
    if (-not (Test-CredTarget $t)) { Set-Status "Enter the exact target name from the Saved credentials list (no quotes)"; return }
    if ([System.Windows.MessageBox]::Show("Delete the stored credential for:`r`n`r`n$t","Delete credential","YesNo","Warning") -ne "Yes") { return }
    # cmdkey.exe receives the target as one argv element (no shell, no quoting games);
    # Test-CredTarget already rejected quotes/newlines as belt-and-braces.
    $out = (& cmdkey.exe "/delete:$t" 2>&1 | Out-String).Trim()
    Show-DeviceText ("CMDKEY /DELETE:$t`r`n`r`n$out`r`n`r`n" + (Get-StoredCredentials))
    Write-ActionLog "Deleted stored credential: $t"
})
(& $ctl "btnMdmDiag").Add_Click({
    $cab = ConvertTo-PsLiteral "$(Get-ItmtDesktop)\MDMDiag_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss').cab"
    Show-DeviceText ""
    Invoke-LongOp -OutBox (& $ctl "deviceOut") -Label "MDM diagnostics CAB" -Command @"
`$cab = $cab
mdmdiagnosticstool.exe -area 'DeviceEnrollment;DeviceProvisioning;Autopilot' -cab `$cab | Out-Null
if (Test-Path -LiteralPath `$cab) { "CAB created: `$cab" } else { 'CAB was not created - the tool may have reported an error above.' }
"@
})
(& $ctl "btnRestart").Add_Click({
    if ([System.Windows.MessageBox]::Show("Restart this device in 60 seconds (shutdown /r /t 60)? The signed-in user sees the Windows countdown warning; Cancel Restart aborts within the window.","Restart device","YesNo","Warning") -ne "Yes") { return }
    $out = (shutdown /r /t 60 /c "ITMT: maintenance restart in 60 seconds" 2>&1 | Out-String).Trim()
    Show-DeviceText ("RESTART SCHEDULED (60s)`r`n`r`n$(if ($out) { $out } else { 'shutdown /r /t 60 issued.' })`r`n`r`nUse Cancel Restart to abort within the countdown.")
    Write-ActionLog "Scheduled device restart (shutdown /r /t 60)"
})
(& $ctl "btnRestartAbort").Add_Click({
    $out = (shutdown /a 2>&1 | Out-String).Trim()
    Show-DeviceText ("CANCEL RESTART`r`n`r`n$(if ($out) { $out } else { 'Scheduled restart aborted (shutdown /a).' })")
    Write-ActionLog "Aborted scheduled restart (shutdown /a)"
})

# ------ wire: services --------------------------------------------------------

(& $ctl "btnSvcRefresh").Add_Click({ Load-Services })
(& $ctl "btnSvcStart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    Invoke-ServiceAction $n 'start' (& $ctl "btnSvcStart")
})
(& $ctl "btnSvcStop").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Stop service '$n'?","Confirm","YesNo","Warning") -ne "Yes") { return }
    Invoke-ServiceAction $n 'stop' (& $ctl "btnSvcStop")
})
(& $ctl "btnSvcRestart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Restart service '$n'?","Confirm","YesNo","Warning") -ne "Yes") { return }
    Invoke-ServiceAction $n 'restart' (& $ctl "btnSvcRestart")
})

# ------ wire: printers --------------------------------------------------------

(& $ctl "btnPrintersLoad").Add_Click({
    # Async: printer enumeration can hang ~30s if a mapped network printer is offline.
    Invoke-AsyncRead -FunctionName 'Get-Printers' -Label 'printers' -Button (& $ctl "btnPrintersLoad") -OnResult {
        param($d); (& $ctl "printerGrid").ItemsSource = @($d); Update-SpoolerStatus; Write-ActionLog "Loaded printers ($(@($d).Count))"
    }
})

(& $ctl "btnPrintQueue").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-PrintQueue' -Label 'print queue' -Button (& $ctl "btnPrintQueue") -OnResult {
        param($d)
        (& $ctl "printerGrid").ItemsSource = @($d)
        Set-Status "Print queue: $(@($d).Count) job(s)"
        Write-ActionLog "Viewed print queue ($(@($d).Count))"
    }
})

(& $ctl "btnTestPage").Add_Click({
    $row = (& $ctl "printerGrid").SelectedItem
    if (-not $row -or -not $row.Name) { Set-Status "Select a printer first (Show printers)"; return }
    if ([System.Windows.MessageBox]::Show("Print a test page on '$($row.Name)'?","Test page","YesNo","Question") -ne "Yes") { return }
    Invoke-AsyncRead -FunctionName 'Send-TestPage' -Arguments @("$($row.Name)") -Label 'test page' -Button (& $ctl "btnTestPage") -Changes -OnResult {
        param($d); Set-Status "Test page sent to $(@($d)[0])"; Write-ActionLog "Test page sent: $(@($d)[0])"
    }
})

(& $ctl "btnRestartSpool").Add_Click({
    if ([System.Windows.MessageBox]::Show("Restart the Print Spooler service? In-progress jobs will be cleared.","Restart spooler","YesNo","Warning") -ne "Yes") { return }
    Invoke-ServiceAction 'Spooler' 'restart' (& $ctl "btnRestartSpool") { Update-SpoolerStatus }
})

(& $ctl "btnClearJobs").Add_Click({
    if ([System.Windows.MessageBox]::Show("Cancel all queued print jobs on this machine?","Clear jobs","YesNo","Warning") -ne "Yes") { return }
    Invoke-AsyncRead -FunctionName 'Reset-PrintQueue' -Label 'clear print jobs' -Button (& $ctl "btnClearJobs") -Changes -OnResult {
        param($d)
        $r = @($d)[0]
        (& $ctl "printerGrid").ItemsSource = @($r.Jobs)
        Set-Status "Cleared $($r.Removed) print job(s)$(if (@($r.Jobs).Count) { ", $(@($r.Jobs).Count) could not be removed" })"
        Write-ActionLog "Cleared print jobs: $($r.Removed)"
    }
})

# ------ wire: logs ------------------------------------------------------------

(& $ctl "btnLogLoad").Add_Click({
    # Order matches the logType ComboBox.
    $preset = @('SystemErrors','AppErrors','SystemWarnings','FailedLogins','Critical','AppCrashes','Whea','DiskErrors')[(& $ctl "logType").SelectedIndex]
    Invoke-AsyncRead -FunctionName 'Get-LogPreset' -Arguments @($preset) -Label "log: $preset" -Button (& $ctl "btnLogLoad") -OnResult {
        param($d); $script:logData = @($d); Apply-LogFilter; Set-Status "Loaded $($script:logData.Count) entries"
    }
})

(& $ctl "logFilter").Add_TextChanged({ Apply-LogFilter })

(& $ctl "btnLogAround").Add_Click({
    $t = ConvertTo-AroundTime (& $ctl "logAround").Text
    if ($null -eq $t) { Set-Status "Enter a time as HH:mm (today) or yyyy-MM-dd HH:mm"; return }
    Invoke-AsyncRead -FunctionName 'Get-EventsAround' -Arguments @($t, 5) -Label "events around $($t.ToString('yyyy-MM-dd HH:mm'))" -Button (& $ctl "btnLogAround") -OnResult {
        param($d)
        $script:logData = @($d); Apply-LogFilter
        Set-Status "Loaded $($script:logData.Count) System/Application entries: $($script:readLabel) (+/- 5 min)"
        Write-ActionLog "Correlated $($script:readLabel)"
    }
})

# ------ wire: repair ----------------------------------------------------------

# Data-driven: each repair op is a button + command + label + optional confirm prompt.
$repairOps = @(
    # sfc.exe emits UTF-16 output; decode it as Unicode for the duration of the run or every character renders spaced out.
    @{ Btn='btnSfc';        Cmd='$e=[Console]::OutputEncoding; try { [Console]::OutputEncoding=[Text.Encoding]::Unicode; sfc /scannow } finally { [Console]::OutputEncoding=$e }'; Label='SFC /scannow'; Confirm=$null }
    @{ Btn='btnDismCheck';  Cmd='DISM /Online /Cleanup-Image /CheckHealth';  Label='DISM CheckHealth';  Confirm=$null }
    @{ Btn='btnDismScan';   Cmd='DISM /Online /Cleanup-Image /ScanHealth';   Label='DISM ScanHealth';   Confirm=$null }
    @{ Btn='btnDismRestore';Cmd='DISM /Online /Cleanup-Image /RestoreHealth';Label='DISM RestoreHealth';Confirm='Run DISM /RestoreHealth? Takes 10-30 min and needs internet.' }
    # read-only scan: no /f or /r, so it reports problems without locking the volume or scheduling a reboot
    @{ Btn='btnChkdsk';     Cmd='chkdsk $env:SystemDrive';                   Label='chkdsk (read-only scan)'; Confirm=$null }
    @{ Btn='btnTcpReset';   Cmd='netsh int ip reset';                        Label='Reset TCP/IP';      Confirm='Reset TCP/IP stack? Reboot recommended after.' }
    @{ Btn='btnWinsock';    Cmd='netsh winsock reset';                       Label='Reset Winsock';     Confirm='Reset Winsock catalog? Reboot recommended after.' }
    @{ Btn='btnLicense';    Cmd="cscript //Nologo `"$env:SystemRoot\System32\slmgr.vbs`" /xpr"; Label='License Status'; Confirm=$null }
)
foreach ($op in $repairOps) {
    (& $ctl $op.Btn).Add_Click({
        if ($op.Confirm -and [System.Windows.MessageBox]::Show($op.Confirm,"Confirm","YesNo","Warning") -ne "Yes") { return }
        Invoke-LongOp -Command $op.Cmd -OutBox (& $ctl "repairOut") -Label $op.Label
    }.GetNewClosure())
}

(& $ctl "btnChkntfs").Add_Click({
    $o = & $ctl "repairOut"
    $o.AppendText("=== Dirty bit / scheduled chkdsk ($env:SystemDrive) ===`r`n")
    $o.AppendText((Get-DirtyBitStatus) + "`r`n`r`n")
    $o.ScrollToEnd()
})

# ------ wire: cleanup ---------------------------------------------------------

(& $ctl "btnCalcSizes").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "cleanOut").Text = "Calculating...`r`n"
    Invoke-AsyncRead -FunctionName 'Get-CleanupSizes' -Label 'folder sizes' -Button (& $ctl "btnCalcSizes") -OnResult {
        param($d); foreach ($r in $d) { (& $ctl "cleanOut").AppendText(("  {0,-17}: {1} MB`r`n" -f $r.Label, $r.MB)) }
    }
})
(& $ctl "btnClean").Add_Click({
    if (Test-ReadBusy) { return }
    $steps = [string[]](Get-CheckedSteps ([ordered]@{ ckUserTemp='UserTemp'; ckWinTemp='WinTemp'; ckWuCache='WuCache'; ckThumbs='Thumbs'; ckPrefetch='Prefetch'; ckRecycle='Recycle' }))
    if (-not $steps.Count) { Set-Status "Tick at least one item to clean"; return }
    if ([System.Windows.MessageBox]::Show("Delete the selected cache/temp files?","Confirm cleanup","YesNo","Warning") -ne "Yes") { return }
    (& $ctl "cleanOut").AppendText("`r`n=== Cleanup ===`r`n")
    Write-ActionLog "Started: disk cleanup ($($steps -join ', '))"
    Invoke-AsyncRead -FunctionName 'Invoke-CleanupSet' -Arguments @(,$steps) -Label 'disk cleanup' -Button (& $ctl "btnClean") -Changes -OnResult {
        param($d)
        $t = Show-CleanupResults (& $ctl "cleanOut") $d
        Write-ActionLog "Disk cleanup: $($t.Deleted) files deleted, $($t.FreedMB) MB freed"
        Set-Status "Cleanup complete: $($t.FreedMB) MB freed"
    } -OnFail { param($e); (& $ctl "cleanOut").AppendText("  Cleanup failed: $e`r`n") }
})
(& $ctl "btnCleanmgr").Add_Click({ Start-Process cleanmgr })

# ------ wire: optimize --------------------------------------------------------
# Startup *management* (enable/disable) was removed in v5.0: on Intune-managed devices
# startup programs are policy-owned, so Enterprise stays read-only. The Slowness Triage
# below still reports a read-only enabled-startup COUNT via Get-SlownessTriage.

(& $ctl "btnTriage").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "optimizeOut").Text = "SLOWNESS TRIAGE  -  $env:COMPUTERNAME  -  $(Get-Date -Format 'yyyy-MM-dd HH:mm')`r`n`r`n"
    Invoke-AsyncRead -FunctionName 'Get-SlownessTriage' -Label 'slowness triage' -Button (& $ctl "btnTriage") -OnResult {
        param($d)
        $o = & $ctl "optimizeOut"
        foreach ($c in $d) { $o.AppendText(("  [{0,-4}] {1,-24} {2}`r`n" -f $c.Result, $c.Check, $c.Detail)) }
        $o.AppendText("`r`nTip: WARN/FAIL rows are your remediation list. Use Quick clean-up or a reboot.`r`n")
        Set-Status "Triage complete"
    } -OnFail { param($e); (& $ctl "optimizeOut").AppendText("Failed: $e`r`n") }
})

(& $ctl "btnQuickOpt").Add_Click({
    if (Test-ReadBusy) { return }
    if ([System.Windows.MessageBox]::Show("Quick clean-up clears temp, Windows Update cache, thumbnails, prefetch, empties the Recycle Bin and flushes DNS. Caches only - no user files. Continue?","Quick clean-up","YesNo","Warning") -ne "Yes") { return }
    (& $ctl "optimizeOut").Text = "QUICK OPTIMIZE  -  $(Get-Date -Format 'HH:mm:ss')`r`n`r`n"
    $steps = [string[]]('UserTemp','WinTemp','Thumbs','Prefetch','WuCache','Recycle','Dns')
    Write-ActionLog "Started: Quick clean-up ($($steps -join ', '))"
    Invoke-AsyncRead -FunctionName 'Invoke-CleanupSet' -Arguments @(,$steps) -Label 'Quick clean-up' -Button (& $ctl "btnQuickOpt") -Changes -OnResult {
        param($d)
        $t = Show-CleanupResults (& $ctl "optimizeOut") $d
        Write-ActionLog "Quick clean-up: $($t.Deleted) files deleted, $($t.FreedMB) MB freed"
        Set-Status "Quick clean-up complete: $($t.FreedMB) MB freed"
    } -OnFail { param($e); (& $ctl "optimizeOut").AppendText("  Quick clean-up failed: $e`r`n") }
})

# ------ wire: report ----------------------------------------------------------

# Build and save the HTML report off-thread, then open it. Shared by the Report tab's
# Generate button and the top-bar Export button.
function Export-Report ($button) {
    if (Test-ReadBusy) { return }
    (& $ctl "reportOut").Text = "Checking this PC and building the report. This can take up to a minute...`r`n"
    Invoke-AsyncRead -FunctionName 'New-ReportFile' -Label 'HTML report' -Button $button -Arguments @(
        (& $ctl "txtTicket").Text, (& $ctl "txtNotes").Text, $script:DIAG, @($script:CLEANUP_STATS), "$(Get-ItmtDesktop)", $VERSION
    ) -OnResult {
        param($d)
        $path  = @($d)[0]
        $extra = if ($script:DIAG) { " (with full diagnostics)" } else { "" }
        (& $ctl "reportOut").Text = "Report saved$extra to:`r`n$path`r`n`r`nOpening in browser..."
        Start-Process $path
        Write-ActionLog "Generated HTML report: $path"
        Set-Status "Report saved: $path"
    } -OnFail { param($e); (& $ctl "reportOut").Text = "Report failed: $e" }
}

# (Save-Native + Export-HandoverBundle moved to itmt-ent-data.ps1 in v5.10 - one
# shared builder for the GUI's async runspace and the headless collector.)

(& $ctl "btnGenReport").Add_Click({ Export-Report (& $ctl "btnGenReport") })

(& $ctl "btnCollect").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "reportOut").Text = "Collecting full diagnostics (system, enrollment, BitLocker, updates, disk health, problem devices, crashes)...`r`n"
    # True off-thread collection: the event-log-heavy read runs in a background runspace
    # via Invoke-AsyncRead (dot-sources lib+data, calls Get-FullDiagnostics by name -
    # CLM-safe, no closures cross the boundary), so the window stays fully responsive.
    # The returned dict is marshalled back to this UI-thread callback, which stores it in
    # $script:DIAG for the report / clipboard summary. (Replaces the v3.x Dispatcher
    # deferral, which still ran on the UI thread and froze the window ~6s.)
    Invoke-AsyncRead -FunctionName 'Get-FullDiagnostics' -Label 'full diagnostics' -Button (& $ctl "btnCollect") -OnResult {
        param($result)
        $o = & $ctl "reportOut"
        $d = @($result)[0]
        if (-not $d) { $o.AppendText("Collect failed - see the status bar.`r`n"); return }
        $script:DIAG = $d
        $o.AppendText("Done at $($d.CollectedAt.ToString('HH:mm:ss')).`r`n`r`n")
        $o.AppendText("  Azure AD joined : $($d.Enrollment.AzureAdJoined)`r`n")
        $o.AppendText("  Reboot pending  : $(if($d.PendingReboot.Pending){'YES'}else{'No'})`r`n")
        $o.AppendText("  BitLocker vols  : $($d.BitLocker.Count)`r`n")
        $o.AppendText("  Update failures : $($d.Updates.Failures.Count)`r`n")
        $o.AppendText("  Problem devices : $($d.ProblemDevices.Count)`r`n")
        $o.AppendText("  Crash records   : $($d.Crashes.Count)`r`n`r`n")
        $o.AppendText("Now click 'Save report (HTML)' for the full document, or 'Copy summary' for a ticket paste.`r`n")
    }
})

(& $ctl "btnCopySummary").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "reportOut").Text = "Checking this PC and writing the summary. This can take up to a minute...`r`n"
    Invoke-AsyncRead -FunctionName 'New-ReportSummary' -Label 'summary' -Button (& $ctl "btnCopySummary") -Arguments @(
        (& $ctl "txtTicket").Text, (& $ctl "txtNotes").Text, $script:DIAG, @($script:CLEANUP_STATS), $VERSION
    ) -OnResult {
        param($d)
        $summary = $d -join "`r`n"
        try { [System.Windows.Clipboard]::SetText($summary) } catch { Set-Clipboard -Value $summary }
        (& $ctl "reportOut").Text = "Copied to clipboard - paste into your ticket:`r`n`r`n$summary"
        Set-Status "Summary copied to clipboard"
    } -OnFail { param($e); (& $ctl "reportOut").Text = "Summary failed: $e" }
})

(& $ctl "btnBundle").Add_Click({
    if (Test-ReadBusy) { return }
    (& $ctl "reportOut").Text = "Building handover bundle (report, dsregcmd, gpresult, ipconfig, connections, recent errors, deep triage, action log)...`r`nThis can take up to a minute while the checks, gpresult and dsregcmd run - the window stays responsive.`r`n"
    # True off-thread since v5.10: Export-HandoverBundle lives in itmt-ent-data.ps1 and
    # runs in the Invoke-AsyncRead runspace (replaces the v4.6 Dispatcher deferral,
    # which still ran on the UI thread and froze the window for the whole build). The
    # runspace has no UI or script state, so everything the builder needs travels as
    # positional arguments; Invoke-AsyncRead owns the button disable/re-enable and the
    # one-read-at-a-time guard. The DIAG snapshot is passed by reference (in-process
    # runspace) and only read, never mutated.
    Invoke-AsyncRead -FunctionName 'Export-HandoverBundle' -Arguments @(
        (& $ctl "txtTicket").Text, (& $ctl "txtNotes").Text,
        $script:DIAG, @($script:CLEANUP_STATS), $script:LogFile,
        "$(Get-ItmtDesktop)", $VERSION
    ) -Label 'handover bundle' -Button (& $ctl "btnBundle") -OnResult {
        param($result)
        $zip = @($result)[0]
        if (-not $zip -or -not (Test-Path $zip)) {
            (& $ctl "reportOut").AppendText("`r`nBundle failed - see the status bar.`r`n"); return
        }
        (& $ctl "reportOut").AppendText("`r`nBundle saved to:`r`n$zip`r`n")
        Write-ActionLog "Exported handover bundle: $zip"
        Start-Process explorer.exe "/select,`"$zip`""
        Set-Status "Handover bundle ready"
    }
})

(& $ctl "btnOpenLog").Add_Click({
    if (Test-Path $script:LogFile) { Start-Process notepad.exe $script:LogFile }
    else { Set-Status "No action log yet - created on first action ($script:LogFile)" }
})

# ------ wire: triage ----------------------------------------------------------
# Every triage read lives in itmt-triage.ps1 (dot-sourced into the Invoke-AsyncRead
# runspace too), returns a text block, and is slow enough (event-log heavy) to run
# off-thread. The OnResult callback prints the returned string into triageOut.
function Show-TriageText ($text) { (& $ctl "triageOut").Text = ($text -join "`r`n") }
function Run-TriageRead ($fn, $label, $btn) {
    Invoke-AsyncRead -FunctionName $fn -Label $label -Button $btn -OnResult {
        param($result); Show-TriageText $result; Write-ActionLog "Triage: $($script:readLabel)"
    } -OnFail { param($e); Show-TriageText "Triage failed: $e" }
}
(& $ctl "btnFullTriage").Add_Click({ if (Test-ReadBusy) { return }; (& $ctl "triageOut").Text = "Running full triage (memory, boot, software, errors, crashes, network)...`r`nThis takes a few seconds."; Run-TriageRead 'Get-FullTriageText' 'full triage' (& $ctl "btnFullTriage") })
(& $ctl "btnMemPressure").Add_Click({ Run-TriageRead 'Get-MemoryPressureText' 'memory pressure' (& $ctl "btnMemPressure") })
(& $ctl "btnBootPerf").Add_Click({ Run-TriageRead 'Get-BootPerformanceText' 'boot performance' (& $ctl "btnBootPerf") })
(& $ctl "btnCrashDetail").Add_Click({ Run-TriageRead 'Get-BsodDetailText' 'crash detail' (& $ctl "btnCrashDetail") })
(& $ctl "btnErrorRollup").Add_Click({ Run-TriageRead 'Get-ErrorRollupText' 'recurring errors' (& $ctl "btnErrorRollup") })
(& $ctl "btnSoftTimeline").Add_Click({ Run-TriageRead 'Get-SoftwareTimelineText' 'software timeline' (& $ctl "btnSoftTimeline") })
(& $ctl "btnNetConfig").Add_Click({ Run-TriageRead 'Get-NetworkConfigText' 'network config' (& $ctl "btnNetConfig") })
(& $ctl "btnSaveTriage").Add_Click({
    $t = (& $ctl "triageOut").Text
    if ([string]::IsNullOrWhiteSpace($t)) { Set-Status "Run a triage check first - nothing to save"; return }
    $f = "$(Get-ItmtDesktop)\ITMT_Triage_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    Set-Content -Path $f -Value $t -Encoding UTF8
    Start-Process notepad.exe $f
    Write-ActionLog "Saved triage report: $f"
    Set-Status "Triage saved to $f"
})
(& $ctl "btnBaseline").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-Snapshot' -Label 'baseline' -Button (& $ctl "btnBaseline") -OnResult {
        param($d); $script:SNAP_A = @($d)[0]; Show-Baseline $script:SNAP_A; Set-Status "Baseline captured"
    }
})

(& $ctl "btnCompare").Add_Click({
    if (-not $script:SNAP_A) { (& $ctl "reportOut").Text = "Click 'Remember state before fix' first, then compare after the fix."; return }
    Invoke-AsyncRead -FunctionName 'Get-Snapshot' -Label 'comparison' -Button (& $ctl "btnCompare") -OnResult {
        param($d); Show-Comparison $script:SNAP_A @($d)[0]; Set-Status "Comparison complete"
    }
})

# ------ wire: top bar ---------------------------------------------------------

(& $ctl "btnTopRefresh").Add_Click({
    switch ($script:currentPage) {
        'Dashboard' { Refresh-Dashboard }
        'Services'  { Load-Services }
        'Printers'  {
            Invoke-AsyncRead -FunctionName 'Get-Printers' -Label 'printers' -Button (& $ctl "btnPrintersLoad") -OnResult {
                param($d); (& $ctl "printerGrid").ItemsSource = @($d); Update-SpoolerStatus; Set-Status "Printers refreshed"
            }
        }
        default     { Set-Status "Nothing to refresh on this page" }
    }
})

(& $ctl "btnTopExport").Add_Click({ Export-Report (& $ctl "btnTopExport") })
