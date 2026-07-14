# ITMT Enterprise - event wiring. Dot-sourced by itmt-enterprise-gui.ps1 AFTER the
# window + $ctl exist. Also holds tab-local helpers (Resolve-NetTarget, Show-Health*/
# Device*, Apply-*Filter, Load-*, Export-Report/HandoverBundle, Save-Native).

# ------ wire: navigation ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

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
(& $ctl "navReport").Add_Click({ Show-Page "Report" })

# Repair banner: a constant informational line (the app is always elevated - the
# v5.2 hard gate), so it uses muted text rather than a status color. Set once;
# SetResourceReference keeps it tracking theme switches.
$repairBanner = & $ctl "repairAdminWarn"
$repairBanner.Text = "All repair operations available (running as Administrator)."
$repairBanner.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'TextMuted')

# ------ wire: dashboard ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------


# ------ wire: network ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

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
    $t = Resolve-NetTarget; if (-not $t) { return }
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== DNS Lookup $t ===`r`n")
    try { (Resolve-DnsName -Name $t -ErrorAction Stop | Out-String) | ForEach-Object { $o.AppendText($_) } }
    catch { $o.AppendText("No result: $($_.Exception.Message)`r`n") }
    $o.ScrollToEnd()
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
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Network Adapters ===`r`n")
    $txt = Get-NetAdapter | Where-Object Status -eq Up |
        Format-Table Name, InterfaceDescription, LinkSpeed, MacAddress -AutoSize | Out-String
    $txt += Get-NetIPAddress | Where-Object AddressFamily -eq IPv4 |
        Format-Table InterfaceAlias, IPAddress, PrefixLength -AutoSize | Out-String
    $o.AppendText($txt); $o.ScrollToEnd()
})
(& $ctl "btnFlush").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Flush DNS ===`r`n"); $o.AppendText((ipconfig /flushdns | Out-String)); $o.ScrollToEnd()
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
    $o = & $ctl "netOut"; Set-Status "Reading TCP connections..."
    $o.AppendText("`r`n=== Established TCP connections ===`r`n")
    $o.AppendText((Get-ActiveConnections | Format-Table -AutoSize | Out-String))
    $o.ScrollToEnd(); Write-ActionLog "Viewed active TCP connections"; Set-Status "Ready"
})
(& $ctl "btnWifi").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Wi-Fi ===`r`n"); $o.AppendText((Get-WifiInfo) + "`r`n"); $o.ScrollToEnd()
    Write-ActionLog "Viewed Wi-Fi interface detail"
})
(& $ctl "btnVpn").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n"); $o.AppendText((Get-VpnInfo) + "`r`n"); $o.ScrollToEnd()
    Write-ActionLog "Viewed VPN / tunnel adapters"
})
(& $ctl "btnReleaseRenew").Add_Click({
    if ([System.Windows.MessageBox]::Show("Release and renew the DHCP lease? This briefly drops network connectivity.","Release/Renew IP","YesNo","Warning") -ne "Yes") { return }
    Write-ActionLog "ipconfig /release + /renew"
    Invoke-LongOp -Command "ipconfig /release; ipconfig /renew" -OutBox (& $ctl "netOut") -Label "Release/Renew IP"
})

(& $ctl "btnMappedDrives").Add_Click({
    $o = & $ctl "netOut"
    $m = Get-MappedDrives
    $text = if (@($m).Count) { ($m | Format-Table -AutoSize | Out-String).Trim() } else { "(no SMB drive mappings for this user)" }
    $o.AppendText("`r`n=== Mapped drives ===`r`n$text`r`n")
    $o.ScrollToEnd()
})
(& $ctl "btnShareTest").Add_Click({
    $u = (& $ctl "netUnc").Text.Trim()
    if (-not (Test-UncPath $u)) { Set-Status "UNC box: use \\server\share[\folder] - letters, digits, . _ `$ & ( ) - and spaces"; return }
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
    $dest = "$env:USERPROFILE\Desktop\wlan-report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Invoke-LongOp -Command "netsh wlan show wlanreport; `$src = 'C:\ProgramData\Microsoft\Windows\WlanReport\wlan-report-latest.html'; if (Test-Path `$src) { Copy-Item `$src `"$dest`" -Force; 'Report copied to: $dest'; Start-Process `"$dest`" } else { 'wlan-report-latest.html not found - see the netsh output above (no WLAN interface?).' }" -OutBox (& $ctl "netOut") -Label "Wi-Fi report"
})

# ------ wire: health ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Show-HealthText ($text) { Show-InfoPane 'health' 'Text'; (& $ctl "healthOut").Text = $text }
function Show-HealthGrid ($data) {
    Show-InfoPane 'health' 'Grid'
    $script:healthData = @($data)
    Apply-HealthFilter
}
# Live filter over whatever list view is currently shown in the health grid.
function Apply-HealthFilter {
    $grid = & $ctl "healthGrid"
    if ($grid.Visibility -ne 'Visible') { return }
    $f = (& $ctl "healthFilter").Text
    if ([string]::IsNullOrWhiteSpace($f)) {
        $grid.ItemsSource = @($script:healthData)
    } else {
        $grid.ItemsSource = @($script:healthData | Where-Object {
            $o = $_
            @($o.PSObject.Properties | Where-Object { $_.Name -notlike '_*' -and $_.Value -and $_.Value.ToString() -like "*$f*" }).Count -gt 0
        })
    }
}
function Show-HealthKv ($cards) { Show-KvCards 'health' $cards }

(& $ctl "btnBattery").Add_Click({
    # Async: the powercfg /batteryreport fallback (when WMI capacity classes are absent) is slow.
    Invoke-AsyncRead -FunctionName 'Get-BatteryInfo' -Label 'battery' -Button (& $ctl "btnBattery") -OnResult {
        param($d)
        $b = @($d)[0]
        if (-not $b) { Show-HealthText "No battery detected (desktop or VM)."; return }
        $chLvl = Get-MetricLevel $b.Charge 'batCharge'
        $st = New-KvCard "Battery Status"
        Add-KvRow $st.Stack "Charge" "$($b.Charge)%" $chLvl
        Add-KvRow $st.Stack "Status" $b.Status $null
        $cards = @($st.Card)
        if ($b.DesignMwh) {
            $hLvl = Get-MetricLevel $b.Health 'batHealth'
            $cap = New-KvCard "Capacity"
            Add-KvRow $cap.Stack "Design capacity"      ("{0} mWh ({1} Wh)" -f $b.DesignMwh, [math]::Round($b.DesignMwh/1000,1)) $null
            Add-KvRow $cap.Stack "Full charge capacity" ("{0} mWh ({1} Wh)" -f $b.FullMwh, [math]::Round($b.FullMwh/1000,1)) $null
            Add-KvRow $cap.Stack "Health" "$($b.Health)% (wear $($b.Wear)%)" $hLvl
            if ($b.Cycle)        { Add-KvRow $cap.Stack "Cycle count"  $b.Cycle $null }
            if ($b.Manufacturer) { Add-KvRow $cap.Stack "Manufacturer" $b.Manufacturer $null }
            $cards += $cap.Card
        } else {
            $cap = New-KvCard "Capacity"
            Add-KvRow $cap.Stack "Capacity data" "unavailable - run as Administrator" 'mut'
            $cards += $cap.Card
        }
        Show-HealthKv $cards
    }
})
(& $ctl "btnHardware").Add_Click({
    Set-Status "Reading hardware, TPM, Secure Boot..."
    $s = Get-SystemSummary
    $c = New-KvCard "Hardware"
    Add-KvRow $c.Stack "Hostname"         $s.Hostname $null
    Add-KvRow $c.Stack "Model"            $s.Model    $null
    Add-KvRow $c.Stack "Serial"           $s.Serial   $null
    Add-KvRow $c.Stack "Operating system" $s.OS       $null
    Add-KvRow $c.Stack "BIOS"             $s.BIOS     $null
    Add-KvRow $c.Stack "CPU"              $s.CPU      $null
    Add-KvRow $c.Stack "Cores"            $s.Cores    $null
    Add-KvRow $c.Stack "RAM"              "$($s.RamTotal) GB" $null
    Add-KvRow $c.Stack "Domain"           $s.Domain   $null
    Add-KvRow $c.Stack "Uptime"           $s.Uptime   $null
    Add-KvRow $c.Stack "Admin rights"     $(if($s.IsAdmin){"Yes"}else{"No"}) $(if($s.IsAdmin){'ok'}else{'mut'})
    # Security & Firmware card (TPM / Secure Boot / active power plan)
    $sec = Get-DeviceSecurityInfo
    $fw = New-KvCard "Security & Firmware"
    Add-KvRow $fw.Stack "TPM present" $sec.TpmPresent $(if("$($sec.TpmPresent)" -eq 'True'){'ok'}else{'warn'})
    Add-KvRow $fw.Stack "TPM ready"   $sec.TpmReady   $(if("$($sec.TpmReady)" -eq 'True'){'ok'}else{'warn'})
    if ($sec.TpmVersion) { Add-KvRow $fw.Stack "TPM version" $sec.TpmVersion $null }
    Add-KvRow $fw.Stack "Secure Boot" $sec.SecureBoot $(if($sec.SecureBoot -eq 'On'){'ok'}elseif($sec.SecureBoot -eq 'Off'){'crit'}else{'mut'})
    Add-KvRow $fw.Stack "Active power plan" (Get-ActivePowerPlan) $null
    Show-HealthKv @($c.Card, $fw.Card)
    Set-Status "Ready"
})
(& $ctl "btnGpu").Add_Click({
    Show-HealthGrid (Get-GpuInfo)
})
(& $ctl "btnTopProc").Add_Click({
    # 3-second CPU sample runs off-thread (the read sleeps by design).
    Invoke-AsyncRead -FunctionName 'Get-TopProcessSample' -Label 'top processes (3 s CPU sample)' -Button (& $ctl "btnTopProc") -OnResult {
        param($d); Show-HealthGrid @($d)
    }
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
    $p = Get-ProblemDevices
    if (-not $p) { Show-HealthText "No problem devices - all hardware reporting OK (ConfigManagerErrorCode 0)." }
    else { Show-HealthGrid $p }
})
(& $ctl "btnCrashHist").Add_Click({
    Set-Status "Reading crash history..."
    $c = Get-CrashHistory
    if (-not $c) { Show-HealthText "No bugchecks or unexpected shutdowns found in the System log." }
    else { Show-HealthGrid $c }
    Set-Status "Ready"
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
    $d = Get-DisplayInfo
    if (-not $d) { Show-HealthText "No displays returned WmiMonitorID data (virtual/remote displays often don't report EDID)." }
    else { Show-HealthGrid $d }
    Write-ActionLog "Viewed displays"
})
(& $ctl "btnAudio").Add_Click({ Show-HealthGrid (Get-AudioDevices); Write-ActionLog "Viewed audio devices" })
(& $ctl "btnCamera").Add_Click({
    $c = Get-CameraInfo
    if (-not $c) { Show-HealthText "No camera / imaging devices present." } else { Show-HealthGrid $c }
    Write-ActionLog "Viewed camera devices"
})
(& $ctl "btnUsb").Add_Click({
    Set-Status "Enumerating USB + dock..."
    $txt = (Get-DockSummary) + "`r`n=== USB devices ===`r`n" + (Get-UsbDevices | Format-Table -AutoSize | Out-String)
    Show-HealthText $txt
    Write-ActionLog "Viewed USB + dock"; Set-Status "Ready"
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
    $w = Get-PerfScores
    if (-not $w -or $w.Base -le 0) {
        Show-HealthText "No WinSAT assessment stored on this device.`r`n`r`nRun 'winsat formal' from an elevated console (idle maintenance normally keeps this fresh), then check again."
        return
    }
    $c = New-KvCard "Hardware Performance Scores (WinSAT)"
    Add-KvRow $c.Stack "Assessment" $(if ($w.State -eq 1) {"Valid"} else {"State $($w.State) - may be stale/incomplete"}) $(if ($w.State -eq 1) {'ok'} else {'warn'})
    if ($w.Assessed) { Add-KvRow $c.Stack "Assessed on" $w.Assessed $null }
    Add-KvRow $c.Stack "Base score (lowest component)" ("{0:N1}" -f $w.Base) (Get-MetricLevel $w.Base 'winsat')
    Add-KvRow $c.Stack "CPU"      ("{0:N1}" -f $w.Cpu)      (Get-MetricLevel $w.Cpu 'winsat')
    Add-KvRow $c.Stack "Memory"   ("{0:N1}" -f $w.Memory)   (Get-MetricLevel $w.Memory 'winsat')
    Add-KvRow $c.Stack "Graphics" ("{0:N1}" -f $w.Graphics) (Get-MetricLevel $w.Graphics 'winsat')
    Add-KvRow $c.Stack "Disk"     ("{0:N1}" -f $w.Disk)     (Get-MetricLevel $w.Disk 'winsat')
    Add-KvRow $c.Stack "Scale" "1.0 (oldest) to 9.9 - capability class, not health" $null
    Show-HealthKv @($c.Card)
    Write-ActionLog "Viewed WinSAT performance scores"
})

# ------ wire: device and compliance -----------------------------------------------------------

function Show-DeviceText ($text) { Show-InfoPane 'device' 'Text'; (& $ctl "deviceOut").Text = $text }
function Show-DeviceGrid ($data) { Show-InfoPane 'device' 'Grid'; (& $ctl "deviceGrid").ItemsSource = @($data) }
function Show-DeviceKv ($cards)  { Show-KvCards 'device' $cards }

(& $ctl "btnEnroll").Add_Click({
    Set-Status "Reading dsregcmd /status..."
    $e = Get-EnrollmentInfo
    $c = New-KvCard "Device Identity"
    Add-KvRow $c.Stack "Azure AD joined"   $e.AzureAdJoined    $(if("$($e.AzureAdJoined)" -eq 'YES'){'ok'}else{'mut'})
    Add-KvRow $c.Stack "Domain joined"     $e.DomainJoined     $(if("$($e.DomainJoined)" -eq 'YES'){'ok'}else{'mut'})
    Add-KvRow $c.Stack "Enterprise joined" $e.EnterpriseJoined $(if("$($e.EnterpriseJoined)" -eq 'YES'){'ok'}else{'mut'})
    if ($e.TenantName)       { Add-KvRow $c.Stack "Tenant name" $e.TenantName $null }
    if ($e.MDM)              { Add-KvRow $c.Stack "MDM"         $e.MDM        $null }
    if ($e.DeviceId)         { Add-KvRow $c.Stack "Device ID"   $e.DeviceId   $null }
    if ($e.DeviceAuthStatus) { Add-KvRow $c.Stack "Device auth" $e.DeviceAuthStatus $null }
    $sync = Get-MdmLastSync
    Add-KvRow $c.Stack "MDM last sync" $(if($sync){$sync}else{'n/a (not MDM-managed or not readable)'}) $(if($sync){'ok'}else{'mut'})
    Show-DeviceKv @($c.Card)
    Set-Status "Ready"
})
(& $ctl "btnBitlocker").Add_Click({
    $b = @(Get-BitLockerInfo)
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
})
(& $ctl "btnWinUpdate").Add_Click({
    Set-Status "Reading update status..."
    $u = Get-UpdateInfo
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
    Set-Status "Ready"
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
    Set-Status "Scanning certificate stores..."
    $c = Get-ExpiringCerts 60
    if (-not $c) { Show-DeviceText "No certificates expiring within 60 days (machine + user personal stores)." }
    else { Show-DeviceGrid $c }
    Write-ActionLog "Checked expiring certificates (<=60 days): $(@($c).Count)"
    Set-Status "Ready"
})
(& $ctl "btnUserCtx").Add_Click({
    Show-DeviceText (Get-UserContext)
    Write-ActionLog "Viewed user context (groups + profiles)"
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
    Set-Status "Checking domain secure channel..."
    $t = Get-DomainTrustInfo
    $c = New-KvCard "Domain Trust"
    Add-KvRow $c.Stack "Domain / workgroup" $t.Domain $null
    Add-KvRow $c.Stack "Domain joined" $(if ($t.Joined) {"Yes"} else {"No"}) $(if ($t.Joined) {'ok'} else {'mut'})
    $lvl = if ($null -eq $t.Healthy) {'mut'} elseif ($t.Healthy) {'ok'} else {'crit'}
    Add-KvRow $c.Stack "Secure channel" $(if ($null -eq $t.Healthy) {"n/a"} elseif ($t.Healthy) {"Healthy"} else {"BROKEN"}) $lvl
    Add-KvRow $c.Stack "Detail" $t.Note $null
    Show-DeviceKv @($c.Card)
    Write-ActionLog "Checked domain secure channel"
    Set-Status "Ready"
})
(& $ctl "btnTimeSync").Add_Click({
    Show-DeviceText (Get-TimeSyncStatus)
    Write-ActionLog "Viewed time-sync status (w32tm)"
})
(& $ctl "btnDefender").Add_Click({
    Set-Status "Reading AV posture..."
    $d = Get-DefenderStatus
    if (-not $d) { Show-DeviceText "No AV status readable (Defender module and SecurityCenter2 both unavailable)."; Set-Status "Ready"; return }
    $c = New-KvCard "Antivirus Posture"
    if ($d.Kind -eq 'ThirdParty') {
        Add-KvRow $c.Stack "Microsoft Defender" "Not primary (third-party AV registered)" 'mut'
        foreach ($p in $d.Products) { Add-KvRow $c.Stack "Registered AV" $p $null }
    } else {
        Add-KvRow $c.Stack "Antivirus enabled" $d.AntivirusEnabled $(if ($d.AntivirusEnabled) {'ok'} else {'crit'})
        Add-KvRow $c.Stack "Real-time protection" $d.RealTimeProtection $(if ($d.RealTimeProtection) {'ok'} else {'crit'})
        Add-KvRow $c.Stack "Tamper protection" $d.TamperProtected $(if ($d.TamperProtected) {'ok'} else {'warn'})
        Add-KvRow $c.Stack "Signature age" "$($d.SigAgeDays) day(s)" (Get-MetricLevel $d.SigAgeDays 'sigAge')
        Add-KvRow $c.Stack "Signatures updated" $d.SigLastUpdated $null
        if ($d.LastQuickScan) { Add-KvRow $c.Stack "Last quick scan" $d.LastQuickScan $null }
        Add-KvRow $c.Stack "Engine" $d.Engine $null
    }
    Show-DeviceKv @($c.Card)
    Write-ActionLog "Viewed AV posture"
    Set-Status "Ready"
})
(& $ctl "btnKlistPurge").Add_Click({
    if ([System.Windows.MessageBox]::Show("Purge this session's Kerberos tickets (klist purge)? Fresh tickets are acquired automatically; a lock/unlock completes the refresh.","Purge Kerberos tickets","YesNo","Warning") -ne "Yes") { return }
    $out = (klist purge 2>&1 | Out-String).Trim()
    Show-DeviceText ("KLIST PURGE`r`n`r`n$out`r`n`r`nDone. Lock/unlock (or reconnect to the resource) to acquire fresh tickets.")
    Write-ActionLog "Purged Kerberos tickets (klist purge)"
})
(& $ctl "btnCmdkeyDel").Add_Click({
    $t = (& $ctl "credTarget").Text.Trim()
    if (-not (Test-CredTarget $t)) { Set-Status "Enter the exact target name from the Stored Credentials list (no quotes)"; return }
    if ([System.Windows.MessageBox]::Show("Delete the stored credential for:`r`n`r`n$t","Delete credential","YesNo","Warning") -ne "Yes") { return }
    # cmdkey.exe receives the target as one argv element (no shell, no quoting games);
    # Test-CredTarget already rejected quotes/newlines as belt-and-braces.
    $out = (& cmdkey.exe "/delete:$t" 2>&1 | Out-String).Trim()
    Show-DeviceText ("CMDKEY /DELETE:$t`r`n`r`n$out`r`n`r`n" + (Get-StoredCredentials))
    Write-ActionLog "Deleted stored credential: $t"
})
(& $ctl "btnMdmDiag").Add_Click({
    $cab = "$env:USERPROFILE\Desktop\MDMDiag_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss').cab"
    Show-InfoPane 'device' 'Text'
    (& $ctl "deviceOut").Text = ""
    Invoke-LongOp -Command "mdmdiagnosticstool.exe -area 'DeviceEnrollment;DeviceProvisioning;Autopilot' -cab `"$cab`" | Out-Null; if (Test-Path `"$cab`") { 'CAB created: $cab' } else { 'CAB was not created - the tool may have reported an error above.' }" -OutBox (& $ctl "deviceOut") -Label "MDM diagnostics CAB"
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

# ------ wire: services ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Load-Services {
    $f = (& $ctl "svcFilter").Text
    $svcs = Get-Service | Sort-Object Status, Name
    if ($f) { $svcs = $svcs | Where-Object { $_.Name -like "*$f*" -or $_.DisplayName -like "*$f*" } }
    (& $ctl "svcGrid").ItemsSource = @($svcs | Select-Object Name, DisplayName, Status, StartType)
    Set-Status "Loaded $(@($svcs).Count) services"
}
function Selected-Service { $row = (& $ctl "svcGrid").SelectedItem; if ($row) { $row.Name } else { $null } }

(& $ctl "btnSvcRefresh").Add_Click({ Load-Services })
(& $ctl "btnSvcStart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    try { Start-Service -Name $n -ErrorAction Stop; Write-ActionLog "Service start: $n"; Set-Status "Started: $n"; Load-Services }
    catch { Set-Status "Error: $($_.Exception.Message)" }
})
(& $ctl "btnSvcStop").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Stop service '$n'?","Confirm","YesNo","Warning") -eq "Yes") {
        try { Stop-Service -Name $n -Force -ErrorAction Stop; Write-ActionLog "Service stop: $n"; Set-Status "Stopped: $n"; Load-Services }
        catch { Set-Status "Error: $($_.Exception.Message)" }
    }
})
(& $ctl "btnSvcRestart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Restart service '$n'?","Confirm","YesNo","Warning") -eq "Yes") {
        try { Restart-Service -Name $n -Force -ErrorAction Stop; Write-ActionLog "Service restart: $n"; Set-Status "Restarted: $n"; Load-Services }
        catch { Set-Status "Error: $($_.Exception.Message)" }
    }
})

# ------ wire: printers ------------------------------------------------------------------------

function Update-SpoolerStatus {
    $svc = Get-Service Spooler -ErrorAction SilentlyContinue
    $lbl = & $ctl "printerSpool"
    if ($svc -and $svc.Status -eq 'Running') { $lbl.Text = "Print Spooler: Running"; $lbl.Foreground = $script:T.PillOkFg }
    elseif ($svc) { $lbl.Text = "Print Spooler: $($svc.Status)"; $lbl.Foreground = $script:T.PillCritFg }
    else { $lbl.Text = "Print Spooler: not found"; $lbl.Foreground = $script:T.PillCritFg }
}

(& $ctl "btnPrintersLoad").Add_Click({
    # Async: printer enumeration can hang ~30s if a mapped network printer is offline.
    Invoke-AsyncRead -FunctionName 'Get-Printers' -Label 'printers' -Button (& $ctl "btnPrintersLoad") -OnResult {
        param($d); (& $ctl "printerGrid").ItemsSource = @($d); Update-SpoolerStatus; Write-ActionLog "Loaded printers ($(@($d).Count))"
    }
})

(& $ctl "btnPrintQueue").Add_Click({
    Invoke-AsyncRead -FunctionName 'Get-PrintQueue' -Label 'print queue' -Button (& $ctl "btnPrintQueue") -OnResult {
        param($d); (& $ctl "printerGrid").ItemsSource = @($d); Write-ActionLog "Viewed print queue ($(@($d).Count))"
    }
})

(& $ctl "btnTestPage").Add_Click({
    $row = (& $ctl "printerGrid").SelectedItem
    if (-not $row -or -not $row.Name) { Set-Status "Select a printer first (Load Printers)"; return }
    if ([System.Windows.MessageBox]::Show("Print a test page on '$($row.Name)'?","Test page","YesNo","Question") -ne "Yes") { return }
    try {
        $p = Get-CimInstance Win32_Printer -Filter "Name='$($row.Name -replace "'","''")'" -ErrorAction Stop
        Invoke-CimMethod -InputObject $p -MethodName PrintTestPage | Out-Null
        Set-Status "Test page sent to $($row.Name)"
    } catch { [System.Windows.MessageBox]::Show("Could not print test page:`r`n$($_.Exception.Message)","Printers","OK","Warning") | Out-Null }
})

(& $ctl "btnRestartSpool").Add_Click({
    if ([System.Windows.MessageBox]::Show("Restart the Print Spooler service? In-progress jobs will be cleared.","Restart spooler","YesNo","Warning") -ne "Yes") { return }
    try {
        Restart-Service Spooler -Force -ErrorAction Stop
        Update-SpoolerStatus; Set-Status "Spooler restarted"
    } catch { [System.Windows.MessageBox]::Show("Could not restart spooler (needs admin):`r`n$($_.Exception.Message)","Printers","OK","Warning") | Out-Null }
})

(& $ctl "btnClearJobs").Add_Click({
    if ([System.Windows.MessageBox]::Show("Cancel all queued print jobs on this machine?","Clear jobs","YesNo","Warning") -ne "Yes") { return }
    $n = Clear-PrintQueue
    (& $ctl "printerGrid").ItemsSource = @(Get-PrintQueue)
    Set-Status "Cleared $n print job(s)"
})

# ------ wire: logs ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Apply-LogFilter {
    $f    = (& $ctl "logFilter").Text
    $grid = & $ctl "logGrid"
    if ([string]::IsNullOrWhiteSpace($f)) {
        $grid.ItemsSource = @($script:logData)
    } else {
        $filtered = $script:logData | Where-Object {
            $obj = $_
            @($obj.PSObject.Properties | Where-Object { $_.Value -and $_.Value.ToString() -like "*$f*" }).Count -gt 0
        }
        $grid.ItemsSource = @($filtered)
    }
    (& $ctl "logCount").Text = "$(@($grid.ItemsSource).Count) / $(@($script:logData).Count) shown"
}

(& $ctl "btnLogLoad").Add_Click({
    $idx = (& $ctl "logType").SelectedIndex
    Set-Status "Loading logs..."
    $data = switch ($idx) {
        0 { Get-EventLog -LogName System -EntryType Error -Newest 50 | Select-Object TimeGenerated, Source, EventID, @{N='Message';E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
        1 { Get-EventLog -LogName Application -EntryType Error -Newest 50 | Select-Object TimeGenerated, Source, EventID, @{N='Message';E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
        2 { Get-EventLog -LogName System -EntryType Warning -Newest 30 | Select-Object TimeGenerated, Source, EventID, @{N='Message';E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
        3 { Get-WinEvent -FilterHashtable @{LogName="Security";Id=4625} -MaxEvents 50 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, @{N="Info";E={$m=($_.Message -replace '\s+',' ').Trim(); $m.Substring(0,[Math]::Min(200,$m.Length))}}, @{N='_Full';E={$_.Message}} }
        4 { Get-WinEvent -FilterHashtable @{LogName="System";Id=@(41,1001)} -MaxEvents 20 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, Id, ProviderName, @{N="Message";E={$m=($_.Message -replace '\s+',' ').Trim(); $m.Substring(0,[Math]::Min(200,$m.Length))}}, @{N='_Full';E={$_.Message}} }
        5 { Get-WinEvent -FilterHashtable @{LogName="Application";Id=1000} -MaxEvents 30 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, @{N="Application";E={$_.Properties[0].Value}}, @{N="Module";E={$_.Properties[3].Value}}, @{N='_Full';E={$_.Message}} }
        6 { Get-WinEvent -FilterHashtable @{LogName="System";ProviderName="Microsoft-Windows-WHEA-Logger"} -MaxEvents 30 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, Id, @{N="Level";E={$_.LevelDisplayName}}, @{N="Message";E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
        7 { Get-WinEvent -FilterHashtable @{LogName="System";Id=@(7,11,51,52,98,140)} -MaxEvents 40 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, Id, ProviderName, @{N="Message";E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
    }
    $script:logData = @($data)
    Apply-LogFilter
    Set-Status "Loaded $(@($script:logData).Count) entries"
})

(& $ctl "logFilter").Add_TextChanged({ Apply-LogFilter })

(& $ctl "btnLogAround").Add_Click({
    $t = ConvertTo-AroundTime (& $ctl "logAround").Text
    if ($null -eq $t) { Set-Status "Enter a time as HH:mm (today) or yyyy-MM-dd HH:mm"; return }
    Set-Status "Loading events around $($t.ToString('yyyy-MM-dd HH:mm'))..."
    $script:logData = @(Get-EventsAround $t)
    Apply-LogFilter
    Set-Status "Loaded $(@($script:logData).Count) System/Application events within +/-5 min of $($t.ToString('HH:mm'))"
    Write-ActionLog "Correlated events around $($t.ToString('yyyy-MM-dd HH:mm'))"
})

# ------ wire: repair ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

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

# ------ wire: cleanup ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "btnCalcSizes").Add_Click({
    $o = & $ctl "cleanOut"; $o.Text = "Calculating...`r`n"
    $o.AppendText(("  User Temp        : {0} MB`r`n" -f (Get-FolderSizeMB $env:TEMP)))
    $o.AppendText(("  Windows Temp     : {0} MB`r`n" -f (Get-FolderSizeMB "$env:SystemRoot\Temp")))
    $o.AppendText(("  WU Cache         : {0} MB`r`n" -f (Get-FolderSizeMB "$env:SystemRoot\SoftwareDistribution\Download")))
    $o.AppendText(("  Prefetch         : {0} MB`r`n" -f (Get-FolderSizeMB "$env:SystemRoot\Prefetch")))
})
(& $ctl "btnClean").Add_Click({
    if ([System.Windows.MessageBox]::Show("Delete the selected cache/temp files?","Confirm cleanup","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "cleanOut"; $o.AppendText("`r`n=== Cleanup ===`r`n")
    $results = @()
    if ((& $ctl "ckUserTemp").IsChecked) { $results += Remove-WithCount -Path $env:TEMP -Label "User Temp" }
    if ((& $ctl "ckWinTemp").IsChecked)  { $results += Remove-WithCount -Path "$env:SystemRoot\Temp" -Label "Windows Temp" }
    if ((& $ctl "ckWuCache").IsChecked)  {
        Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
        $results += Remove-WithCount -Path "$env:SystemRoot\SoftwareDistribution\Download" -Label "WU Cache"
        Start-Service wuauserv -ErrorAction SilentlyContinue
    }
    if ((& $ctl "ckThumbs").IsChecked)   { $results += Remove-ThumbnailCache }
    if ((& $ctl "ckPrefetch").IsChecked) { $results += Remove-WithCount -Path "$env:SystemRoot\Prefetch" -Label "Prefetch" }
    if ((& $ctl "ckRecycle").IsChecked)  {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        $o.AppendText("  Recycle Bin emptied`r`n")
    }
    foreach ($r in $results) {
        $script:CLEANUP_STATS.Add($r)
        if ($r.Note) { $o.AppendText(("  {0,-18}: {1}`r`n" -f $r.Label, $r.Note)) }
        else { $o.AppendText(("  {0,-18}: {1} files deleted, {2} skipped, {3} MB freed`r`n" -f $r.Label, $r.Deleted, $r.Skipped, $r.FreedMB)) }
    }
    $totDel = ($results | Measure-Object Deleted -Sum).Sum
    $totMB  = [math]::Round(($results | Measure-Object FreedMB -Sum).Sum,1)
    $o.AppendText("  ----------------------------------------`r`n")
    $o.AppendText(("  TOTAL: {0} files deleted, {1} MB freed`r`n" -f $totDel, $totMB))
    $o.ScrollToEnd()
    Write-ActionLog "Disk cleanup: $totDel files deleted, $totMB MB freed"
    Set-Status "Cleanup complete: $totMB MB freed"
})
(& $ctl "btnCleanmgr").Add_Click({ Start-Process cleanmgr })

# ------ wire: optimize ------------------------------------------------------------------------
# Startup *management* (enable/disable) was removed in v5.0: on Intune-managed devices
# startup programs are policy-owned, so Enterprise stays read-only. The Slowness Triage
# below still reports a read-only enabled-startup COUNT via Get-SlownessTriage.

(& $ctl "btnTriage").Add_Click({
    Set-Status "Running slowness triage..."
    $o = & $ctl "optimizeOut"; $o.Text = "SLOWNESS TRIAGE  -  $env:COMPUTERNAME  -  $(Get-Date -Format 'yyyy-MM-dd HH:mm')`r`n`r`n"
    foreach ($c in (Get-SlownessTriage)) {
        $o.AppendText(("  [{0,-4}] {1,-24} {2}`r`n" -f $c.Result, $c.Check, $c.Detail))
    }
    $o.AppendText("`r`nTip: WARN/FAIL rows are your remediation list. Use Quick Optimize or a reboot.`r`n")
    Set-Status "Triage complete"
})

(& $ctl "btnQuickOpt").Add_Click({
    if ([System.Windows.MessageBox]::Show("Quick Optimize clears temp, Windows Update cache, thumbnails, prefetch, empties the Recycle Bin and flushes DNS. Caches only - no user files. Continue?","Quick Optimize","YesNo","Warning") -ne "Yes") { return }
    Set-Status "Optimizing..."
    $o = & $ctl "optimizeOut"; $o.Text = "QUICK OPTIMIZE  -  $(Get-Date -Format 'HH:mm:ss')`r`n`r`n"
    $results = @()
    $results += Remove-WithCount -Path $env:TEMP -Label "User Temp"
    $results += Remove-WithCount -Path "$env:SystemRoot\Temp" -Label "Windows Temp"
    $results += Remove-ThumbnailCache
    $results += Remove-WithCount -Path "$env:SystemRoot\Prefetch" -Label "Prefetch"
    Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
    $results += Remove-WithCount -Path "$env:SystemRoot\SoftwareDistribution\Download" -Label "WU Cache"
    Start-Service wuauserv -ErrorAction SilentlyContinue
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    ipconfig /flushdns | Out-Null
    foreach ($r in $results) {
        $script:CLEANUP_STATS.Add($r)
        if ($r.Note) { $o.AppendText(("  {0,-18}: {1}`r`n" -f $r.Label, $r.Note)) }
        else { $o.AppendText(("  {0,-18}: {1} files, {2} MB freed`r`n" -f $r.Label, $r.Deleted, $r.FreedMB)) }
    }
    $o.AppendText("  Recycle Bin       : emptied`r`n")
    $o.AppendText("  DNS cache         : flushed`r`n")
    $totMB = [math]::Round(($results | Measure-Object FreedMB -Sum).Sum,1)
    $o.AppendText("  ----------------------------------------`r`n")
    $o.AppendText(("  TOTAL FREED: {0} MB`r`n" -f $totMB))
    Set-Status "Quick Optimize complete: $totMB MB freed"
})

# ------ wire: report ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------


# Build, save (Desktop) and open the HTML report; returns the saved path.
# Shared by the Report tab's Generate button and the top-bar Export button.
function Export-Report {
    $D    = Build-ReportData (& $ctl "txtTicket").Text (& $ctl "txtNotes").Text
    $html = New-ItmtHtmlReport $D
    $path = "$env:USERPROFILE\Desktop\ITMT_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    $html | Set-Content -Path $path -Encoding UTF8
    Start-Process $path
    Write-ActionLog "Generated HTML report: $path"
    $path
}

# Run an inbox/native command, capturing stdout+stderr to a text file. Never throws
# (an unavailable/blocked command is recorded in-file), so one bad capture can't
# abort the bundle.
function Save-Native ($path, [scriptblock]$cmd) {
    try { (& $cmd 2>&1 | Out-String) | Set-Content -Path $path -Encoding UTF8 -ErrorAction Stop }
    catch { "Command failed or unavailable: $($_.Exception.Message)" | Set-Content -Path $path -Encoding UTF8 -ErrorAction SilentlyContinue }
}

# Handover bundle: a timestamped diagnostics ZIP on the Desktop for ticket
# attachment. Inbox only - System.IO.Compression (.NET) + inbox commands. The
# report/summary (which need ITMT renderers) are built first, then the native
# captures. Runs standard-user; anything needing admin is captured as-is (the
# tool notes it) rather than failing. Returns the zip path.
function Export-HandoverBundle ($ticket, $notes) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
    $work  = Join-Path $env:TEMP "ITMT_Bundle_$stamp"
    New-Item -ItemType Directory -Path $work -Force | Out-Null

    $D = Build-ReportData $ticket $notes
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
    if (Test-Path $script:LogFile) { Copy-Item $script:LogFile (Join-Path $work 'itmt-actions.log') -ErrorAction SilentlyContinue }
    # Deep triage reads (memory/boot/software/errors/crashes/network) - itmt-triage.ps1
    # is dot-sourced by the entry, so Get-FullTriageText is available on this thread.
    try { (Get-FullTriageText) | Set-Content -Path (Join-Path $work 'triage.txt') -Encoding UTF8 } catch {}

    $zip = "$env:USERPROFILE\Desktop\ITMT_Bundle_$stamp.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force -ErrorAction SilentlyContinue }
    [System.IO.Compression.ZipFile]::CreateFromDirectory($work, $zip)
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
    $zip
}

(& $ctl "btnGenReport").Add_Click({
    $path  = Export-Report
    $extra = if ($script:DIAG) { " (with full diagnostics)" } else { "" }
    (& $ctl "reportOut").Text = "Report saved$extra to:`r`n$path`r`n`r`nOpening in browser..."
    Set-Status "Report generated"
})

(& $ctl "btnCollect").Add_Click({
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
        $o.AppendText("Now click 'Generate HTML Report' for the full document, or 'Copy Summary' for a ticket paste.`r`n")
    }
})

(& $ctl "btnCopySummary").Add_Click({
    $D = Build-ReportData (& $ctl "txtTicket").Text (& $ctl "txtNotes").Text
    $summary = New-ItmtTicketSummary $D
    try { [System.Windows.Clipboard]::SetText($summary) }
    catch { Set-Clipboard -Value $summary }
    (& $ctl "reportOut").Text = "Copied to clipboard - paste into your ticket:`r`n`r`n$summary"
    Set-Status "Summary copied to clipboard"
})

(& $ctl "btnBundle").Add_Click({
    (& $ctl "btnBundle").IsEnabled = $false
    Set-Status "Building handover bundle..."
    (& $ctl "reportOut").Text = "Building handover bundle (report, dsregcmd, gpresult, ipconfig, connections, recent errors, deep triage, action log)...`r`nThis can take ~15-25s while gpresult / dsregcmd and the triage reads run.`r`n"
    # Deferred off the click so the status paints and the window stays responsive
    # while the native captures run; true off-thread is still the roadmap item.
    # NOTE: the deferred [action] scriptblock does NOT see this handler's locals
    # (PS scriptblocks are not lexical closures - the handler's scope is gone when
    # the dispatcher runs it; v5.5.1 fix). Everything it needs is read fresh via
    # the script-scope $ctl, which the dispatcher thread resolves fine.
    $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{
        try {
            $zip = Export-HandoverBundle (& $ctl "txtTicket").Text (& $ctl "txtNotes").Text
            (& $ctl "reportOut").AppendText("`r`nBundle saved to:`r`n$zip`r`n")
            Write-ActionLog "Exported handover bundle: $zip"
            Start-Process explorer.exe "/select,`"$zip`""
            Set-Status "Handover bundle ready"
        } catch {
            Set-Status "Bundle failed: $($_.Exception.Message)"
            (& $ctl "reportOut").AppendText("`r`nFailed: $($_.Exception.Message)`r`n")
        } finally { (& $ctl "btnBundle").IsEnabled = $true }
    }) | Out-Null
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
    }
}
(& $ctl "btnFullTriage").Add_Click({ (& $ctl "triageOut").Text = "Running full triage (memory, boot, software, errors, crashes, network)...`r`nThis takes a few seconds."; Run-TriageRead 'Get-FullTriageText' 'full triage' (& $ctl "btnFullTriage") })
(& $ctl "btnMemPressure").Add_Click({ Run-TriageRead 'Get-MemoryPressureText' 'memory pressure' (& $ctl "btnMemPressure") })
(& $ctl "btnBootPerf").Add_Click({ Run-TriageRead 'Get-BootPerformanceText' 'boot performance' (& $ctl "btnBootPerf") })
(& $ctl "btnCrashDetail").Add_Click({ Run-TriageRead 'Get-BsodDetailText' 'crash detail' (& $ctl "btnCrashDetail") })
(& $ctl "btnErrorRollup").Add_Click({ Run-TriageRead 'Get-ErrorRollupText' 'recurring errors' (& $ctl "btnErrorRollup") })
(& $ctl "btnSoftTimeline").Add_Click({ Run-TriageRead 'Get-SoftwareTimelineText' 'software timeline' (& $ctl "btnSoftTimeline") })
(& $ctl "btnNetConfig").Add_Click({ Run-TriageRead 'Get-NetworkConfigText' 'network config' (& $ctl "btnNetConfig") })
(& $ctl "btnSaveTriage").Add_Click({
    $t = (& $ctl "triageOut").Text
    if ([string]::IsNullOrWhiteSpace($t)) { Set-Status "Run a triage check first - nothing to save"; return }
    $f = "$env:USERPROFILE\Desktop\ITMT_Triage_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    Set-Content -Path $f -Value $t -Encoding UTF8
    Start-Process notepad.exe $f
    Write-ActionLog "Saved triage report: $f"
    Set-Status "Triage saved to $f"
})
(& $ctl "btnBaseline").Add_Click({
    Set-Status "Capturing baseline..."
    $script:SNAP_A = Get-Snapshot
    $a = $script:SNAP_A
    (& $ctl "reportOut").Text = "Baseline captured at $($a.Time.ToString('HH:mm:ss')):`r`n" +
        "  Free C: $($a.FreeC_GB) GB`r`n  Free RAM: $($a.FreeRAM_GB) GB`r`n" +
        "  Processes: $($a.ProcCount)  Running services: $($a.SvcRunning)`r`n" +
        "  Reboot pending: $($a.PendingReboot)  User temp: $($a.UserTempMB) MB`r`n`r`n" +
        "Now perform your fixes, then click 'Compare Now'."
    Set-Status "Baseline captured"
})

(& $ctl "btnCompare").Add_Click({
    if (-not $script:SNAP_A) { (& $ctl "reportOut").Text = "Capture a baseline first."; return }
    $a = $script:SNAP_A; $b = Get-Snapshot
    $fmt = {
        param($label, $va, $vb, $unit, $goodUp)
        $delta = [math]::Round($vb - $va, 2)
        $arrow = if ($delta -gt 0) { "+" } else { "" }
        "  {0,-22}: {1} -> {2} {3}  ({4}{5})" -f $label, $va, $vb, $unit, $arrow, $delta
    }
    $o = & $ctl "reportOut"
    $o.Text  = "BEFORE / AFTER  ($($a.Time.ToString('HH:mm:ss')) -> $($b.Time.ToString('HH:mm:ss')))`r`n`r`n"
    $o.AppendText((& $fmt "Free disk C:" $a.FreeC_GB $b.FreeC_GB "GB") + "`r`n")
    $o.AppendText((& $fmt "Free RAM" $a.FreeRAM_GB $b.FreeRAM_GB "GB") + "`r`n")
    $o.AppendText((& $fmt "Process count" $a.ProcCount $b.ProcCount "") + "`r`n")
    $o.AppendText((& $fmt "Running services" $a.SvcRunning $b.SvcRunning "") + "`r`n")
    $o.AppendText((& $fmt "User temp" $a.UserTempMB $b.UserTempMB "MB") + "`r`n")
    $o.AppendText("  Reboot pending        : $($a.PendingReboot) -> $($b.PendingReboot)`r`n")
    $freed = [math]::Round($b.FreeC_GB - $a.FreeC_GB, 2)
    if ($freed -gt 0) { $o.AppendText("`r`nDisk freed: $freed GB`r`n") }
    Set-Status "Comparison complete"
})

# ------ wire: top bar ---------------------------------------------------------------------------

(& $ctl "btnTopRefresh").Add_Click({
    switch ($script:currentPage) {
        'Dashboard' { Refresh-Dashboard }
        'Services'  { Load-Services }
        'Printers'  { (& $ctl "printerGrid").ItemsSource = @(Get-Printers); Update-SpoolerStatus; Set-Status "Printers refreshed" }
        default     { Set-Status "Nothing to refresh on this page" }
    }
})

(& $ctl "btnTopExport").Add_Click({
    Export-Report | Out-Null
    Set-Status "Report exported to Desktop"
})

