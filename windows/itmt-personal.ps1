# ITMT Personal - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell) | Mode: Personal

$VERSION = "2.1"
$MODE    = "Personal"
$TITLE   = "IT Maintenance & Troubleshooting Tool"

# Session tracking
$SESSION_LOG   = [System.Collections.Generic.List[string]]::new()
$CLEANUP_STATS = [System.Collections.Generic.List[object]]::new()

# ------ helpers ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Show-Banner {
    Clear-Host
    Write-Host "=============================================" -ForegroundColor Cyan
    Write-Host "  $TITLE" -ForegroundColor White
    Write-Host "  [$MODE v$VERSION]  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Yellow
    Write-Host "=============================================" -ForegroundColor Cyan
    Write-Host ""
}

function Pause-Menu {
    Write-Host ""
    Write-Host "  Press any key to continue..." -ForegroundColor DarkGray
    $null = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
}

function Confirm-Action ($prompt) {
    Write-Host ""
    $ans = Read-Host "  CONFIRM: $prompt (y/n)"
    return ($ans -eq "y")
}

function Add-Log ($category, $detail) {
    $SESSION_LOG.Add("[$(Get-Date -Format 'HH:mm:ss')] [$category] $detail")
}

# Delete all items under $Path, return stats object. Counts files before/after.
function Remove-WithCount {
    param([string]$Path, [string]$Label)
    if (-not (Test-Path $Path)) {
        Write-Host "  $Label : path not found." -ForegroundColor DarkGray
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0 }
    }
    $before   = Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue |
                    Where-Object { -not $_.PSIsContainer }
    $count    = $before.Count
    $sizeMB   = [math]::Round(($before | Measure-Object Length -Sum).Sum / 1MB, 1)

    if ($count -eq 0) {
        Write-Host "  $Label : already clean (nothing to remove)." -ForegroundColor Gray
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0 }
    }

    Remove-Item "$Path\*" -Recurse -Force -ErrorAction SilentlyContinue

    $after    = Get-ChildItem $Path -Recurse -Force -ErrorAction SilentlyContinue |
                    Where-Object { -not $_.PSIsContainer }
    $deleted  = $count - $after.Count
    $skipped  = $after.Count
    $col      = if ($skipped -gt 0) { "Yellow" } else { "Green" }

    Write-Host ("  {0} : {1} files deleted, {2} skipped, {3} MB freed" -f $Label, $deleted, $skipped, $sizeMB) -ForegroundColor $col
    return [PSCustomObject]@{ Label=$Label; Deleted=$deleted; Skipped=$skipped; FreedMB=$sizeMB }
}

# Arrow-key navigable menu. Returns selected index, or -1 on Esc.
function Invoke-Menu {
    param([string]$Title, [string[]]$Options, [string[]]$Colors)
    $sel = 0
    $n   = $Options.Count
    while ($true) {
        Show-Banner
        if ($Title) { Write-Host "  [$Title]" -ForegroundColor Cyan; Write-Host "" }
        for ($i = 0; $i -lt $n; $i++) {
            $col = if ($Colors -and $i -lt $Colors.Count) { $Colors[$i] } else { "Green" }
            if ($i -eq $sel) { Write-Host "  > $($Options[$i])" -ForegroundColor White -BackgroundColor DarkBlue }
            else              { Write-Host "    $($Options[$i])" -ForegroundColor $col }
        }
        Write-Host ""
        Write-Host "  [Up/Down] Navigate   [Enter] Select   [Esc] Back" -ForegroundColor DarkGray
        $key = $Host.UI.RawUI.ReadKey("NoEcho,IncludeKeyDown")
        switch ($key.VirtualKeyCode) {
            38 { if ($sel -gt 0)    { $sel-- } }
            40 { if ($sel -lt $n-1) { $sel++ } }
            13 { return $sel }
            27 { return -1 }
        }
    }
}

# Show data in Out-GridView, fall back to paged table if unavailable.
function Show-Grid {
    param($Data, [string]$Title, [switch]$PassThru)
    try {
        if ($PassThru) { return $Data | Out-GridView -Title $Title -PassThru -ErrorAction Stop }
        $Data | Out-GridView -Title $Title -ErrorAction Stop
    } catch {
        $Data | Format-Table -AutoSize | Out-Host -Paging
        if ($PassThru) { return $null }
    }
}

function Get-FolderSizeMB ($path) {
    [math]::Round(
        (Get-ChildItem $path -Recurse -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum / 1MB, 1
    )
}

# Show session report and offer to save.
function Show-ExitReport {
    Show-Banner
    Write-Host "  Session Report" -ForegroundColor Cyan
    Write-Host "  Host : $env:COMPUTERNAME   User : $env:USERNAME" -ForegroundColor Gray
    Write-Host "  =============================================" -ForegroundColor DarkGray
    Write-Host ""

    if ($SESSION_LOG.Count -eq 0) {
        Write-Host "  No actions recorded this session." -ForegroundColor DarkGray
    } else {
        foreach ($entry in $SESSION_LOG) {
            Write-Host "  $entry" -ForegroundColor Gray
        }
    }

    if ($CLEANUP_STATS.Count -gt 0) {
        Write-Host ""
        Write-Host "  Cleanup Summary:" -ForegroundColor Yellow
        Write-Host "  -----------------------------------------------" -ForegroundColor DarkGray
        $totalDeleted = 0
        $totalFreedMB = 0.0
        foreach ($s in $CLEANUP_STATS) {
            $line = "  {0,-35} {1,6} files  {2,8} MB freed  {3} skipped" -f $s.Label, $s.Deleted, $s.FreedMB, $s.Skipped
            $col  = if ($s.Skipped -gt 0) { "Yellow" } else { "White" }
            Write-Host $line -ForegroundColor $col
            $totalDeleted += $s.Deleted
            $totalFreedMB += $s.FreedMB
        }
        Write-Host "  -----------------------------------------------" -ForegroundColor DarkGray
        Write-Host ("  Total: {0} files deleted, {1} MB freed" -f $totalDeleted, [math]::Round($totalFreedMB,1)) -ForegroundColor Green
    }

    Write-Host ""
    $save = Read-Host "  Save report to Desktop? (y/n)"
    if ($save -eq "y") {
        $path = "$env:USERPROFILE\Desktop\ITMT_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
        $lines = @(
            "ITMT Personal - Session Report",
            "Date : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
            "Host : $env:COMPUTERNAME",
            "User : $env:USERNAME",
            "========================================",
            ""
        )
        $lines += $SESSION_LOG
        if ($CLEANUP_STATS.Count -gt 0) {
            $lines += ""
            $lines += "Cleanup Summary:"
            foreach ($s in $CLEANUP_STATS) {
                $lines += "  {0} : {1} files deleted, {2} MB freed, {3} skipped" -f $s.Label, $s.Deleted, $s.FreedMB, $s.Skipped
            }
            $lines += "  Total: {0} files deleted, {1} MB freed" -f ($CLEANUP_STATS | Measure-Object Deleted -Sum).Sum, [math]::Round(($CLEANUP_STATS | Measure-Object FreedMB -Sum).Sum, 1)
        }
        $lines | Set-Content -Path $path -Encoding UTF8
        Write-Host "  Saved: $path" -ForegroundColor Green
    }
}

# ------ network diagnostics ---------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Run-NetworkMenu {
    $opts = @("Ping test","Traceroute","DNS lookup","Open port scan",
              "Network adapter info","Active connections","ARP table",
              "Route table","Flush DNS cache","WiFi profiles",
              "Wireless signal strength","View firewall rules",
              "Speed test (fast-cli)","Back")
    $cols = @("Green","Green","Green","Green","Green","Green","Green",
              "Green","Green","Green","Green","Yellow","Yellow","DarkGray")
    do {
        $c = Invoke-Menu -Title "Network Diagnostics" -Options $opts -Colors $cols
        switch ($c) {
            0  { Net-Ping }
            1  { Net-Traceroute }
            2  { Net-DnsLookup }
            3  { Net-PortScan }
            4  { Net-AdapterInfo }
            5  { Net-ActiveConns }
            6  { Net-ArpTable }
            7  { Net-RouteTable }
            8  { Net-FlushDns }
            9  { Net-WifiProfiles }
            10 { Net-WifiSignal }
            11 { Net-FirewallRules }
            12 { Net-SpeedTest }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 13)
}

function Net-Ping {
    $target = Read-Host "  Hostname or IP"
    $count  = Read-Host "  Ping count (default 4)"
    if ([string]::IsNullOrWhiteSpace($count)) { $count = 4 }
    Add-Log "Network" "Ping $target (count=$count)"
    Write-Host ""; ping -n $count $target; Pause-Menu
}

function Net-Traceroute {
    $target = Read-Host "  Hostname or IP"
    Add-Log "Network" "Traceroute $target"
    Write-Host ""; tracert $target; Pause-Menu
}

function Net-DnsLookup {
    $target = Read-Host "  Hostname to resolve"
    Add-Log "Network" "DNS lookup $target"
    $result = Resolve-DnsName $target -ErrorAction SilentlyContinue
    if ($result) { Show-Grid -Title "DNS: $target" -Data $result }
    else { Write-Host "  No result for: $target" -ForegroundColor Red }
    Pause-Menu
}

function Net-PortScan {
    $target = Read-Host "  Hostname or IP (default: localhost)"
    if ([string]::IsNullOrWhiteSpace($target)) { $target = "localhost" }
    $start = Read-Host "  Start port (default 1)"
    $end   = Read-Host "  End port (default 1024)"
    if ([string]::IsNullOrWhiteSpace($start)) { $start = 1 }
    if ([string]::IsNullOrWhiteSpace($end))   { $end = 1024 }
    Add-Log "Network" "Port scan $target $start-$end"
    Write-Host ""; Write-Host "  Scanning $target : $start-$end ..." -ForegroundColor Yellow
    for ($p = [int]$start; $p -le [int]$end; $p++) {
        $tcp = New-Object System.Net.Sockets.TcpClient
        $res = $tcp.BeginConnect($target, $p, $null, $null)
        if ($res.AsyncWaitHandle.WaitOne(100, $false)) {
            try { $tcp.EndConnect($res); Write-Host "  Port $p : OPEN" -ForegroundColor Green } catch {}
        }
        $tcp.Close()
    }
    Pause-Menu
}

function Net-AdapterInfo {
    $adapters = Get-NetAdapter | Where-Object Status -eq Up |
        Select-Object Name, InterfaceDescription, LinkSpeed, MacAddress
    $ips = Get-NetIPAddress | Where-Object AddressFamily -eq IPv4 |
        Select-Object InterfaceAlias, IPAddress, PrefixLength
    Show-Grid -Title "Network Adapters" -Data $adapters
    Show-Grid -Title "IP Addresses"     -Data $ips
    Pause-Menu
}

function Net-ActiveConns {
    Write-Host ""; netstat -ano | Select-String "ESTABLISHED|LISTENING"; Pause-Menu
}

function Net-ArpTable   { Write-Host ""; arp -a;       Pause-Menu }
function Net-RouteTable { Write-Host ""; route print;  Pause-Menu }

function Net-FlushDns {
    Add-Log "Network" "Flushed DNS cache"
    Write-Host ""; ipconfig /flushdns; Pause-Menu
}

function Net-WifiProfiles {
    Write-Host ""
    $raw = netsh wlan show profiles 2>&1
    if ($raw -match "There is no wireless interface") { Write-Host "  No wireless adapter found." -ForegroundColor Yellow }
    else { $raw }
    Pause-Menu
}

function Net-WifiSignal {
    Write-Host ""
    $raw = netsh wlan show interfaces 2>&1
    if ($raw -match "There is no wireless interface") { Write-Host "  No wireless adapter found." -ForegroundColor Yellow }
    else { $raw | Select-String "SSID|Signal|Receive rate|Transmit rate|Radio type|Authentication" }
    Pause-Menu
}

function Net-FirewallRules {
    $rules = Get-NetFirewallRule | Where-Object Enabled -eq True |
        Select-Object DisplayName, Direction, Action, Profile
    Show-Grid -Title "Enabled Firewall Rules" -Data $rules; Pause-Menu
}

function Net-SpeedTest {
    Write-Host ""
    if (Get-Command fast -ErrorAction SilentlyContinue) { fast }
    else { Write-Host "  fast-cli not found. Install: npm install -g fast-cli" -ForegroundColor Yellow }
    Pause-Menu
}

# ------ system health ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Run-HealthMenu {
    $opts = @("CPU & RAM usage","Disk space","Top processes (CPU)",
              "Top processes (RAM)","System uptime","Hardware info",
              "GPU info","Battery status","Installed software",
              "Startup programs","Power plan","Environment variables","Back")
    $cols = @("Green","Green","Green","Green","Green","Green",
              "Green","Yellow","Green","Yellow","Yellow","Green","DarkGray")
    do {
        $c = Invoke-Menu -Title "System Health" -Options $opts -Colors $cols
        switch ($c) {
            0  { Health-CpuRam }
            1  { Health-DiskSpace }
            2  { Health-TopCpu }
            3  { Health-TopRam }
            4  { Health-Uptime }
            5  { Health-HardwareInfo }
            6  { Health-GpuInfo }
            7  { Health-Battery }
            8  { Health-InstalledSoftware }
            9  { Health-StartupPrograms }
            10 { Health-PowerPlan }
            11 { Health-EnvVars }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 12)
}

function Health-CpuRam {
    Write-Host ""
    $cpu   = Get-CimInstance Win32_Processor
    $os    = Get-CimInstance Win32_OperatingSystem
    $total = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
    $free  = [math]::Round($os.FreePhysicalMemory  / 1MB, 2)
    $used  = [math]::Round($total - $free, 2)
    $pct   = [math]::Round(($used / $total) * 100, 1)
    $color = if ($pct -gt 80) { "Red" } elseif ($pct -gt 60) { "Yellow" } else { "Green" }
    Write-Host "  CPU   : $($cpu.Name)" -ForegroundColor White
    Write-Host "  Cores : $($cpu.NumberOfCores) physical / $($cpu.NumberOfLogicalProcessors) logical" -ForegroundColor Gray
    Write-Host ""
    Write-Host "  RAM Total : $total GB" -ForegroundColor White
    Write-Host "  RAM Used  : $used GB ($pct%)" -ForegroundColor $color
    Write-Host "  RAM Free  : $free GB" -ForegroundColor Gray
    Pause-Menu
}

function Health-DiskSpace {
    $drives = Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Used -ne $null } | ForEach-Object {
        $total = [math]::Round(($_.Used + $_.Free) / 1GB, 2)
        $used  = [math]::Round($_.Used / 1GB, 2)
        $free  = [math]::Round($_.Free / 1GB, 2)
        $pct   = if ($total -gt 0) { [math]::Round(($used / $total) * 100, 1) } else { 0 }
        [PSCustomObject]@{ Drive=$_.Name; "Total(GB)"=$total; "Used(GB)"=$used; "Free(GB)"=$free; "Used%"=$pct }
    }
    Show-Grid -Title "Disk Space" -Data $drives; Pause-Menu
}

function Health-TopCpu {
    $procs = Get-Process | Sort-Object CPU -Descending | Select-Object -First 30 |
        Select-Object Id, ProcessName, CPU, @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}
    Show-Grid -Title "Top 30 by CPU" -Data $procs; Pause-Menu
}

function Health-TopRam {
    $procs = Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 30 |
        Select-Object Id, ProcessName, @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}, CPU
    Show-Grid -Title "Top 30 by RAM" -Data $procs; Pause-Menu
}

function Health-Uptime {
    Write-Host ""
    $os     = Get-CimInstance Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    Write-Host "  Last Boot : $($os.LastBootUpTime)" -ForegroundColor White
    Write-Host "  Uptime    : $($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m" -ForegroundColor Green
    Pause-Menu
}

function Health-HardwareInfo {
    Write-Host ""
    $cs   = Get-CimInstance Win32_ComputerSystem
    $bios = Get-CimInstance Win32_BIOS
    $os   = Get-CimInstance Win32_OperatingSystem
    Write-Host "  Hostname : $($cs.Name)"                                        -ForegroundColor White
    Write-Host "  Model    : $($cs.Manufacturer) $($cs.Model)"                   -ForegroundColor White
    Write-Host "  OS       : $($os.Caption) ($($os.Version))"                    -ForegroundColor White
    Write-Host "  BIOS     : $($bios.Manufacturer) v$($bios.SMBIOSBIOSVersion)"  -ForegroundColor White
    Write-Host "  Domain   : $($cs.Domain)"                                      -ForegroundColor Gray
    Pause-Menu
}

function Health-GpuInfo {
    $gpus = Get-CimInstance Win32_VideoController |
        Select-Object Name,
            @{N="VRAM(MB)";E={[math]::Round($_.AdapterRAM/1MB,0)}},
            DriverVersion,
            @{N="Resolution";E={"$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution)"}}
    Show-Grid -Title "GPU Info" -Data $gpus; Pause-Menu
}

function Health-Battery {
    Write-Host ""
    $b = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue
    if (-not $b) {
        Write-Host "  No battery detected." -ForegroundColor Yellow
        Pause-Menu; return
    }

    $map    = @{1="Discharging";2="AC Power";3="Fully Charged";4="Low";
                5="Critical";6="Charging";7="Charging/High";8="Charging/Low";
                9="Charging/Critical";10="Undefined";11="Partially Charged"}
    $status = if ($map.ContainsKey([int]$b.BatteryStatus)) { $map[[int]$b.BatteryStatus] } else { "Unknown" }
    $color  = if ($b.EstimatedChargeRemaining -lt 20) { "Red" }
              elseif ($b.EstimatedChargeRemaining -lt 50) { "Yellow" }
              else { "Green" }

    Write-Host "  Charge : $($b.EstimatedChargeRemaining)%" -ForegroundColor $color
    Write-Host "  Status : $status"                         -ForegroundColor White
    if ($b.EstimatedRunTime -and $b.EstimatedRunTime -ne 71582788) {
        Write-Host "  ETA    : $($b.EstimatedRunTime) min"  -ForegroundColor Gray
    }

    # --- capacity: try WMI first, fall back to powercfg battery report ---
    $designMwh = $null; $fullMwh = $null; $mfr = $null; $model = $null; $cycle = $null

    $wmiStatic = Get-WmiObject -Namespace "root\WMI" -Class BatteryStaticData         -ErrorAction SilentlyContinue | Select-Object -First 1
    $wmiFull   = Get-WmiObject -Namespace "root\WMI" -Class BatteryFullChargedCapacity -ErrorAction SilentlyContinue | Select-Object -First 1

    if ($wmiStatic -and $wmiFull -and $wmiStatic.DesignedCapacity -gt 0) {
        $designMwh = $wmiStatic.DesignedCapacity
        $fullMwh   = $wmiFull.FullChargedCapacity
        $mfr       = $wmiStatic.ManufactureName
        $model     = $wmiStatic.DeviceName
    } else {
        # Fallback: parse powercfg battery report HTML
        $rptPath = "$env:TEMP\itmt_batrpt.html"
        powercfg /batteryreport /output $rptPath 2>&1 | Out-Null
        if (Test-Path $rptPath) {
            $html = Get-Content $rptPath -Raw -ErrorAction SilentlyContinue
            if ($html) {
                $mDesign = [regex]::Match($html, 'DESIGN CAPACITY\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)\s*mWh')
                $mFull   = [regex]::Match($html, 'FULL CHARGE CAPACITY\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)\s*mWh')
                $mCycle  = [regex]::Match($html, 'CYCLE COUNT\s*</span[^>]*>\s*<span[^>]*>\s*([\d,]+)')
                $mMfr    = [regex]::Match($html, 'MANUFACTURER\s*</span[^>]*>\s*<span[^>]*>\s*([^<]+)')
                $mMod    = [regex]::Match($html, 'DESIGN CAPACITY' )  # placeholder — model from Win32_Battery
                if ($mDesign.Success) { $designMwh = [int]($mDesign.Groups[1].Value -replace ',','') }
                if ($mFull.Success)   { $fullMwh   = [int]($mFull.Groups[1].Value   -replace ',','') }
                if ($mCycle.Success)  { $cycle     = [int]($mCycle.Groups[1].Value  -replace ',','') }
                if ($mMfr.Success)    { $mfr       = $mMfr.Groups[1].Value.Trim() }
                $model = $b.Name
            }
            Remove-Item $rptPath -Force -ErrorAction SilentlyContinue
        }
    }

    if ($designMwh -and $fullMwh) {
        $currentMwh = [math]::Round($fullMwh * $b.EstimatedChargeRemaining / 100)
        $health     = [math]::Round($fullMwh / $designMwh * 100, 1)
        $healthCol  = if ($health -lt 50) { "Red" } elseif ($health -lt 80) { "Yellow" } else { "Green" }

        Write-Host ""
        Write-Host "  --- Capacity ---" -ForegroundColor DarkGray
        Write-Host ("  Design capacity   : {0,6} mWh  ({1} Wh)" -f $designMwh,  [math]::Round($designMwh/1000,1))  -ForegroundColor Gray
        Write-Host ("  Full charge cap.  : {0,6} mWh  ({1} Wh)" -f $fullMwh,    [math]::Round($fullMwh/1000,1))    -ForegroundColor White
        Write-Host ("  Current charge    : {0,6} mWh  ({1} Wh)" -f $currentMwh, [math]::Round($currentMwh/1000,1)) -ForegroundColor $color
        Write-Host ("  Battery health    : {0}%  (wear: {1}%)"   -f $health, [math]::Round(100-$health,1))          -ForegroundColor $healthCol
        if ($cycle)  { Write-Host "  Cycle count       : $cycle"  -ForegroundColor Gray }
        if ($mfr)    { Write-Host "  Manufacturer      : $mfr"    -ForegroundColor Gray }
        if ($model)  { Write-Host "  Model             : $model"   -ForegroundColor Gray }
    } else {
        Write-Host ""
        Write-Host "  Capacity data unavailable (run as Administrator for full data)." -ForegroundColor DarkGray
    }
    Pause-Menu
}

function Health-InstalledSoftware {
    $software = @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"             -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"             -ErrorAction SilentlyContinue
    ) | Where-Object { $_.DisplayName } |
        Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName -Unique
    Show-Grid -Title "Installed Software ($($software.Count) items)" -Data $software
    Pause-Menu
}

function Health-StartupPrograms {
    $items = Get-CimInstance Win32_StartupCommand | Select-Object Caption, Command, Location, User
    Show-Grid -Title "Startup Programs" -Data $items; Pause-Menu
}

function Health-PowerPlan {
    Write-Host ""
    try {
        $plans  = Get-CimInstance -Namespace root\cimv2\power -ClassName Win32_PowerPlan
        $active = $plans | Where-Object IsActive -eq $true
        Write-Host "  Active plan: $($active.ElementName)" -ForegroundColor Green
        Write-Host ""
        $plans | ForEach-Object {
            $marker = if ($_.IsActive) { "*" } else { " " }
            $col    = if ($_.IsActive) { "Green" } else { "Gray" }
            Write-Host "  [$marker] $($_.ElementName)" -ForegroundColor $col
        }
        Write-Host ""
        $switch = Read-Host "  Switch plan? Enter name (or press Enter to skip)"
        if (-not [string]::IsNullOrWhiteSpace($switch)) {
            $plan = $plans | Where-Object { $_.ElementName -like "*$switch*" } | Select-Object -First 1
            if ($plan) {
                $guid = ($plan.InstanceID -split "\\")[-1].Trim("{}")
                powercfg /setactive $guid
                Add-Log "Health" "Switched power plan to $($plan.ElementName)"
                Write-Host "  Switched to: $($plan.ElementName)" -ForegroundColor Green
            } else {
                Write-Host "  Plan not found: $switch" -ForegroundColor Red
            }
        }
    } catch { Write-Host "  Could not retrieve power plans." -ForegroundColor Red }
    Pause-Menu
}

function Health-EnvVars {
    $vars = [System.Environment]::GetEnvironmentVariables() |
        ForEach-Object { $_.GetEnumerator() } |
        Select-Object @{N="Variable";E={$_.Key}}, @{N="Value";E={$_.Value}} |
        Sort-Object Variable
    Show-Grid -Title "Environment Variables" -Data $vars; Pause-Menu
}

# ------ services & processes ------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Run-ServicesMenu {
    $opts = @("List all services","List running services","List stopped services",
              "Start a service","Stop a service","Restart a service",
              "Set service startup type",
              "Search process by name","Kill process (pick from list)",
              "Kill process by PID","Export process list to CSV","Back")
    $cols = @("Green","Green","Green","Yellow","Yellow","Yellow","Yellow",
              "Green","Red","Red","Green","DarkGray")
    do {
        $c = Invoke-Menu -Title "Services & Processes" -Options $opts -Colors $cols
        switch ($c) {
            0  { Svc-ListAll }
            1  { Svc-ListRunning }
            2  { Svc-ListStopped }
            3  { Svc-Start }
            4  { Svc-Stop }
            5  { Svc-Restart }
            6  { Svc-SetStartupType }
            7  { Proc-Search }
            8  { Proc-KillPick }
            9  { Proc-KillByPid }
            10 { Proc-Export }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 11)
}

function Svc-ListAll {
    $svcs = Get-Service | Sort-Object Status, Name | Select-Object Name, DisplayName, Status, StartType
    Show-Grid -Title "All Services ($($svcs.Count))" -Data $svcs; Pause-Menu
}

function Svc-ListRunning {
    $svcs = Get-Service | Where-Object Status -eq Running | Sort-Object Name |
        Select-Object Name, DisplayName, Status, StartType
    Show-Grid -Title "Running Services ($($svcs.Count))" -Data $svcs; Pause-Menu
}

function Svc-ListStopped {
    $svcs = Get-Service | Where-Object Status -eq Stopped | Sort-Object Name |
        Select-Object Name, DisplayName, Status, StartType
    Show-Grid -Title "Stopped Services ($($svcs.Count))" -Data $svcs; Pause-Menu
}

function Svc-Start {
    $stopped = Get-Service | Where-Object Status -eq Stopped |
        Select-Object Name, DisplayName, StartType | Sort-Object Name
    $pick = Show-Grid -Title "Select service to START (multi-select OK)" -Data $stopped -PassThru
    if (-not $pick) { $name = Read-Host "  Service name"; $pick = @([PSCustomObject]@{Name=$name}) }
    foreach ($svc in $pick) {
        if (Confirm-Action "Start '$($svc.Name)'?") {
            try {
                Start-Service -Name $svc.Name -ErrorAction Stop
                Add-Log "Services" "Started: $($svc.Name)"
                Write-Host "  Started: $($svc.Name)" -ForegroundColor Green
            } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
        }
    }
    Pause-Menu
}

function Svc-Stop {
    $running = Get-Service | Where-Object Status -eq Running |
        Select-Object Name, DisplayName, StartType | Sort-Object Name
    $pick = Show-Grid -Title "Select service to STOP (multi-select OK)" -Data $running -PassThru
    if (-not $pick) { $name = Read-Host "  Service name"; $pick = @([PSCustomObject]@{Name=$name}) }
    foreach ($svc in $pick) {
        if (Confirm-Action "Stop '$($svc.Name)'?") {
            try {
                Stop-Service -Name $svc.Name -Force -ErrorAction Stop
                Add-Log "Services" "Stopped: $($svc.Name)"
                Write-Host "  Stopped: $($svc.Name)" -ForegroundColor Yellow
            } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
        }
    }
    Pause-Menu
}

function Svc-Restart {
    $running = Get-Service | Where-Object Status -eq Running |
        Select-Object Name, DisplayName, StartType | Sort-Object Name
    $pick = Show-Grid -Title "Select service to RESTART (multi-select OK)" -Data $running -PassThru
    if (-not $pick) { $name = Read-Host "  Service name"; $pick = @([PSCustomObject]@{Name=$name}) }
    foreach ($svc in $pick) {
        if (Confirm-Action "Restart '$($svc.Name)'?") {
            try {
                Restart-Service -Name $svc.Name -Force -ErrorAction Stop
                Add-Log "Services" "Restarted: $($svc.Name)"
                Write-Host "  Restarted: $($svc.Name)" -ForegroundColor Green
            } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
        }
    }
    Pause-Menu
}

function Svc-SetStartupType {
    $svcs = Get-Service | Select-Object Name, DisplayName, Status, StartType | Sort-Object Name
    $pick = Show-Grid -Title "Select service to change startup type" -Data $svcs -PassThru
    if (-not $pick) { Pause-Menu; return }
    $svc = $pick | Select-Object -First 1
    Write-Host ""; Write-Host "  Service: $($svc.DisplayName)" -ForegroundColor White
    Write-Host "  Current: $($svc.StartType)" -ForegroundColor Gray; Write-Host ""
    Write-Host "    1. Automatic"; Write-Host "    2. Manual"; Write-Host "    3. Disabled"
    $t    = Read-Host "  Select (1-3)"
    $type = switch ($t) { "1"{"Automatic"} "2"{"Manual"} "3"{"Disabled"} default{$null} }
    if ($type -and (Confirm-Action "Set '$($svc.Name)' startup to $type?")) {
        try {
            Set-Service -Name $svc.Name -StartupType $type
            Add-Log "Services" "Set startup type: $($svc.Name) -> $type"
            Write-Host "  Done." -ForegroundColor Green
        } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
    }
    Pause-Menu
}

function Proc-Search {
    $name  = Read-Host "  Name (partial match)"
    $procs = Get-Process | Where-Object { $_.ProcessName -like "*$name*" } |
        Select-Object Id, ProcessName, CPU, @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}
    Show-Grid -Title "Processes: *$name*" -Data $procs; Pause-Menu
}

function Proc-KillPick {
    $procs = Get-Process | Select-Object Id, ProcessName, CPU,
        @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}} | Sort-Object ProcessName
    $pick  = Show-Grid -Title "Select process(es) to KILL (multi-select OK)" -Data $procs -PassThru
    if (-not $pick) { Pause-Menu; return }
    if (Confirm-Action "Kill $($pick.Count) selected process(es)?") {
        foreach ($p in $pick) {
            try {
                Stop-Process -Id $p.Id -Force -ErrorAction Stop
                Add-Log "Processes" "Killed: $($p.ProcessName) (PID $($p.Id))"
                Write-Host "  Killed: $($p.ProcessName) (PID $($p.Id))" -ForegroundColor Green
            } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
        }
    }
    Pause-Menu
}

function Proc-KillByPid {
    $id   = Read-Host "  PID"
    $proc = Get-Process -Id $id -ErrorAction SilentlyContinue
    if (-not $proc) { Write-Host "  PID $id not found." -ForegroundColor Yellow }
    else {
        Write-Host "  Process: $($proc.ProcessName)" -ForegroundColor White
        if (Confirm-Action "Kill PID $id ($($proc.ProcessName))?") {
            Stop-Process -Id $id -Force
            Add-Log "Processes" "Killed by PID: $($proc.ProcessName) ($id)"
            Write-Host "  Done." -ForegroundColor Green
        }
    }
    Pause-Menu
}

function Proc-Export {
    $path = "$env:USERPROFILE\Desktop\ITMT_Processes_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
    Get-Process | Select-Object Id, ProcessName, CPU,
        @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}, Path |
        Export-Csv -Path $path -NoTypeInformation
    Add-Log "Processes" "Exported process list to $path"
    Write-Host "  Exported to: $path" -ForegroundColor Green; Pause-Menu
}

# ------ logs & events ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Run-LogsMenu {
    $opts = @("System errors (last 50)","Application errors (last 50)",
              "System warnings","Failed login attempts",
              "Logon / logoff history","BSOD / critical events",
              "Application crashes","Filter by keyword",
              "Export logs to CSV","Clear event log","Back")
    $cols = @("Green","Green","Green","Yellow","Green","Yellow","Yellow","Green","Yellow","Red","DarkGray")
    do {
        $c = Invoke-Menu -Title "Logs & Events" -Options $opts -Colors $cols
        switch ($c) {
            0  { Log-SystemErrors }
            1  { Log-AppErrors }
            2  { Log-SysWarnings }
            3  { Log-FailedLogins }
            4  { Log-LogonHistory }
            5  { Log-Bsod }
            6  { Log-AppCrashes }
            7  { Log-FilterKeyword }
            8  { Log-ExportCsv }
            9  { Log-ClearLog }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 10)
}

function Log-SystemErrors {
    $e = Get-EventLog -LogName System -EntryType Error -Newest 50 |
        Select-Object TimeGenerated, Source, EventID, Message
    Show-Grid -Title "System Errors (last 50)" -Data $e; Pause-Menu
}

function Log-AppErrors {
    $e = Get-EventLog -LogName Application -EntryType Error -Newest 50 |
        Select-Object TimeGenerated, Source, EventID, Message
    Show-Grid -Title "Application Errors (last 50)" -Data $e; Pause-Menu
}

function Log-SysWarnings {
    $e = Get-EventLog -LogName System -EntryType Warning -Newest 30 |
        Select-Object TimeGenerated, Source, EventID, Message
    Show-Grid -Title "System Warnings (last 30)" -Data $e; Pause-Menu
}

function Log-FailedLogins {
    $e = Get-WinEvent -FilterHashtable @{LogName="Security";Id=4625} -MaxEvents 50 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N="Info";E={$_.Message.Substring(0,[Math]::Min(300,$_.Message.Length))}}
    if (-not $e) { Write-Host "  No failed logins found (requires admin)." -ForegroundColor Yellow; Pause-Menu; return }
    Show-Grid -Title "Failed Logins (Event 4625)" -Data $e; Pause-Menu
}

function Log-LogonHistory {
    $e = Get-WinEvent -FilterHashtable @{LogName="Security";Id=@(4624,4634)} -MaxEvents 100 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated,
            @{N="Type";E={if($_.Id -eq 4624){"Logon"}else{"Logoff"}}},
            @{N="Info";E={$_.Message.Substring(0,[Math]::Min(200,$_.Message.Length))}}
    if (-not $e) { Write-Host "  No logon events found (requires admin)." -ForegroundColor Yellow; Pause-Menu; return }
    Show-Grid -Title "Logon / Logoff History" -Data $e; Pause-Menu
}

function Log-Bsod {
    $e = Get-WinEvent -FilterHashtable @{LogName="System";Id=@(41,1001)} -MaxEvents 20 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, Id, ProviderName,
            @{N="Message";E={$_.Message.Substring(0,[Math]::Min(300,$_.Message.Length))}}
    if (-not $e) { Write-Host "  No BSOD events found." -ForegroundColor Green; Pause-Menu; return }
    Show-Grid -Title "BSOD / Critical Events" -Data $e; Pause-Menu
}

function Log-AppCrashes {
    $e = Get-WinEvent -FilterHashtable @{LogName="Application";Id=1000} -MaxEvents 30 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated,
            @{N="Application";E={$_.Properties[0].Value}},
            @{N="Version";E={$_.Properties[1].Value}},
            @{N="Fault Module";E={$_.Properties[3].Value}}
    if (-not $e) { Write-Host "  No application crashes found." -ForegroundColor Green; Pause-Menu; return }
    Show-Grid -Title "Application Crashes (Event 1000)" -Data $e; Pause-Menu
}

function Log-FilterKeyword {
    $kw  = Read-Host "  Keyword"
    $log = Read-Host "  Log (System/Application/Security, default System)"
    if ([string]::IsNullOrWhiteSpace($log)) { $log = "System" }
    $e = Get-EventLog -LogName $log -Newest 500 | Where-Object { $_.Message -like "*$kw*" } |
        Select-Object TimeGenerated, EntryType, Source, Message
    Show-Grid -Title "[$log] matches: $kw ($($e.Count) results)" -Data $e; Pause-Menu
}

function Log-ExportCsv {
    $log   = Read-Host "  Log (System/Application, default System)"
    if ([string]::IsNullOrWhiteSpace($log)) { $log = "System" }
    $count = Read-Host "  Entries (default 100)"
    if ([string]::IsNullOrWhiteSpace($count)) { $count = 100 }
    $path  = "$env:USERPROFILE\Desktop\ITMT_${log}_$(Get-Date -Format 'yyyyMMdd_HHmmss').csv"
    Get-EventLog -LogName $log -Newest $count | Export-Csv -Path $path -NoTypeInformation
    Add-Log "Logs" "Exported $log log ($count entries) to $path"
    Write-Host "  Exported to: $path" -ForegroundColor Green; Pause-Menu
}

function Log-ClearLog {
    $log = Read-Host "  Log to clear (System/Application, default Application)"
    if ([string]::IsNullOrWhiteSpace($log)) { $log = "Application" }
    if (Confirm-Action "Clear the $log event log? This cannot be undone.") {
        try {
            Clear-EventLog -LogName $log
            Add-Log "Logs" "Cleared event log: $log"
            Write-Host "  Cleared: $log" -ForegroundColor Green
        } catch { Write-Host "  Error (run as admin?): $($_.Exception.Message)" -ForegroundColor Red }
    }
    Pause-Menu
}

# ------ system repair ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Run-RepairMenu {
    $opts = @("Check admin status","SFC /scannow",
              "DISM /CheckHealth","DISM /ScanHealth","DISM /RestoreHealth",
              "Check disk (chkdsk)","Reset TCP/IP stack","Reset Winsock",
              "Windows license status","Windows Update status","Back")
    $cols = @("Green","Yellow","Green","Yellow","Red","Yellow","Yellow","Yellow","Green","Green","DarkGray")
    do {
        $c = Invoke-Menu -Title "System Repair" -Options $opts -Colors $cols
        switch ($c) {
            0  { Repair-CheckAdmin }
            1  { Repair-Sfc }
            2  { Repair-DismCheck }
            3  { Repair-DismScan }
            4  { Repair-DismRestore }
            5  { Repair-Chkdsk }
            6  { Repair-ResetTcpIp }
            7  { Repair-ResetWinsock }
            8  { Repair-LicenseStatus }
            9  { Repair-WuStatus }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 10)
}

function Repair-CheckAdmin {
    Write-Host ""
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) { Write-Host "  Running as Administrator: YES" -ForegroundColor Green }
    else          { Write-Host "  Running as Administrator: NO - some ops may fail" -ForegroundColor Red }
    Pause-Menu
}

function Repair-Sfc {
    Write-Host ""
    if (Confirm-Action "Run SFC /scannow? (several minutes)") {
        Add-Log "Repair" "SFC /scannow started"
        sfc /scannow
        Add-Log "Repair" "SFC /scannow completed - check output above for details"
    }
    Pause-Menu
}

function Repair-DismCheck {
    Add-Log "Repair" "DISM /CheckHealth"
    Write-Host ""; DISM /Online /Cleanup-Image /CheckHealth; Pause-Menu
}

function Repair-DismScan {
    Write-Host ""
    if (Confirm-Action "Run DISM /ScanHealth? (several minutes)") {
        Add-Log "Repair" "DISM /ScanHealth started"
        DISM /Online /Cleanup-Image /ScanHealth
        Add-Log "Repair" "DISM /ScanHealth completed"
    }
    Pause-Menu
}

function Repair-DismRestore {
    Write-Host ""
    if (Confirm-Action "Run DISM /RestoreHealth? (10-30 min, needs internet)") {
        Add-Log "Repair" "DISM /RestoreHealth started"
        DISM /Online /Cleanup-Image /RestoreHealth
        Add-Log "Repair" "DISM /RestoreHealth completed"
    }
    Pause-Menu
}

function Repair-Chkdsk {
    Write-Host ""
    $drive = Read-Host "  Drive letter (default C)"
    if ([string]::IsNullOrWhiteSpace($drive)) { $drive = "C" }
    Write-Host "  Note: chkdsk on the system drive runs at next reboot." -ForegroundColor Yellow
    if (Confirm-Action "Schedule chkdsk on ${drive}:?") {
        cmd /c "echo Y | chkdsk ${drive}: /f /r" 2>&1
        Add-Log "Repair" "chkdsk scheduled on ${drive}: (runs at next reboot)"
        Write-Host "  Scheduled. Reboot to run." -ForegroundColor Yellow
    }
    Pause-Menu
}

function Repair-ResetTcpIp {
    Write-Host ""
    if (Confirm-Action "Reset TCP/IP stack? (reboot recommended after)") {
        netsh int ip reset
        Add-Log "Repair" "TCP/IP stack reset (reboot recommended)"
        Write-Host "  Done. Reboot recommended." -ForegroundColor Yellow
    }
    Pause-Menu
}

function Repair-ResetWinsock {
    Write-Host ""
    if (Confirm-Action "Reset Winsock catalog? (reboot recommended after)") {
        netsh winsock reset
        Add-Log "Repair" "Winsock reset (reboot recommended)"
        Write-Host "  Done. Reboot recommended." -ForegroundColor Yellow
    }
    Pause-Menu
}

function Repair-LicenseStatus {
    Add-Log "Repair" "Checked Windows license status"
    Write-Host ""; cscript //Nologo "$env:SystemRoot\System32\slmgr.vbs" /xpr; Pause-Menu
}

function Repair-WuStatus {
    Write-Host ""
    Write-Host "  Recent hotfixes:" -ForegroundColor Yellow
    Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 15 |
        Format-Table HotFixID, Description, InstalledBy, InstalledOn -AutoSize
    $lastReg = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\Results\Install" -ErrorAction SilentlyContinue
    if ($lastReg) { Write-Host "  Last successful update : $($lastReg.LastSuccessTime)" -ForegroundColor Green }
    $pending = Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired" -ErrorAction SilentlyContinue
    if ($pending) { Write-Host "  Reboot pending for Windows Update!" -ForegroundColor Red }
    else          { Write-Host "  No reboot pending." -ForegroundColor Green }
    Pause-Menu
}

# ------ disk cleanup ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Run-CleanupMenu {
    $opts = @("Show temp folder sizes",
              "Clear user temp (%TEMP%)","Clear Windows temp",
              "Clear Windows Update cache","Clear thumbnail cache",
              "Clear prefetch files","Clear Chrome cache",
              "Clear Edge cache","Clear Firefox cache",
              "Empty Recycle Bin","Launch Windows Disk Cleanup","Back")
    $cols = @("Green","Yellow","Red","Yellow","Yellow","Yellow",
              "Yellow","Yellow","Yellow","Yellow","Green","DarkGray")
    do {
        $c = Invoke-Menu -Title "Disk Cleanup & Temp Files" -Options $opts -Colors $cols
        switch ($c) {
            0  { Cleanup-ShowSizes }
            1  { Cleanup-UserTemp }
            2  { Cleanup-WinTemp }
            3  { Cleanup-WuCache }
            4  { Cleanup-Thumbnails }
            5  { Cleanup-Prefetch }
            6  { Cleanup-ChromeCache }
            7  { Cleanup-EdgeCache }
            8  { Cleanup-FirefoxCache }
            9  { Cleanup-RecycleBin }
            10 { Cleanup-Cleanmgr }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 11)
}

function Cleanup-ShowSizes {
    Write-Host ""; Write-Host "  Calculating..." -ForegroundColor DarkGray
    $rows = @(
        [PSCustomObject]@{ Location="User Temp (%TEMP%)";         "Size(MB)"=(Get-FolderSizeMB $env:TEMP) }
        [PSCustomObject]@{ Location="Windows Temp";               "Size(MB)"=(Get-FolderSizeMB "C:\Windows\Temp") }
        [PSCustomObject]@{ Location="WU Cache (SoftwareDistrib)"; "Size(MB)"=(Get-FolderSizeMB "C:\Windows\SoftwareDistribution\Download") }
        [PSCustomObject]@{ Location="Prefetch";                   "Size(MB)"=(Get-FolderSizeMB "C:\Windows\Prefetch") }
        [PSCustomObject]@{ Location="Chrome Cache";               "Size(MB)"=(Get-FolderSizeMB "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache") }
        [PSCustomObject]@{ Location="Edge Cache";                 "Size(MB)"=(Get-FolderSizeMB "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache") }
    )
    Show-Grid -Title "Temp Folder Sizes" -Data $rows; Pause-Menu
}

function Cleanup-UserTemp {
    if (Confirm-Action "Delete all files in %TEMP%?") {
        Write-Host ""
        $stats = Remove-WithCount -Path $env:TEMP -Label "User Temp"
        $CLEANUP_STATS.Add($stats)
    }
    Pause-Menu
}

function Cleanup-WinTemp {
    if (Confirm-Action "Delete all files in C:\Windows\Temp?") {
        Write-Host ""
        $stats = Remove-WithCount -Path "C:\Windows\Temp" -Label "Windows Temp"
        $CLEANUP_STATS.Add($stats)
    }
    Pause-Menu
}

function Cleanup-WuCache {
    if (Confirm-Action "Clear Windows Update download cache? (WU will re-download as needed)") {
        try {
            Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
            Write-Host ""
            $stats = Remove-WithCount -Path "C:\Windows\SoftwareDistribution\Download" -Label "WU Cache"
            $CLEANUP_STATS.Add($stats)
            Start-Service wuauserv -ErrorAction SilentlyContinue
        } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
    }
    Pause-Menu
}

function Cleanup-Thumbnails {
    if (Confirm-Action "Clear thumbnail cache? (Windows rebuilds automatically)") {
        Write-Host ""
        $thumbPath = "$env:LOCALAPPDATA\Microsoft\Windows\Explorer"
        $before    = Get-ChildItem $thumbPath -Filter "thumbcache_*.db" -ErrorAction SilentlyContinue
        $sizeMB    = [math]::Round(($before | Measure-Object Length -Sum).Sum / 1MB, 1)
        $deleted   = 0; $skipped = 0
        foreach ($f in $before) {
            try { Remove-Item $f.FullName -Force -ErrorAction Stop; $deleted++ }
            catch { $skipped++ }
        }
        $col   = if ($skipped -gt 0) { "Yellow" } else { "Green" }
        Write-Host ("  Thumbnail cache : {0} files deleted, {1} skipped, {2} MB freed" -f $deleted, $skipped, $sizeMB) -ForegroundColor $col
        $stats = [PSCustomObject]@{ Label="Thumbnail Cache"; Deleted=$deleted; Skipped=$skipped; FreedMB=$sizeMB }
        $CLEANUP_STATS.Add($stats)
    }
    Pause-Menu
}

function Cleanup-Prefetch {
    if (Confirm-Action "Clear prefetch files? (Windows rebuilds over time)") {
        Write-Host ""
        $stats = Remove-WithCount -Path "C:\Windows\Prefetch" -Label "Prefetch"
        $CLEANUP_STATS.Add($stats)
    }
    Pause-Menu
}

function Cleanup-ChromeCache {
    $path = "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache"
    if (-not (Test-Path $path)) { Write-Host "  Chrome cache not found." -ForegroundColor Yellow; Pause-Menu; return }
    if (Confirm-Action "Clear Chrome cache?") {
        Write-Host ""
        $stats = Remove-WithCount -Path $path -Label "Chrome Cache"
        $CLEANUP_STATS.Add($stats)
    }
    Pause-Menu
}

function Cleanup-EdgeCache {
    $path = "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache"
    if (-not (Test-Path $path)) { Write-Host "  Edge cache not found." -ForegroundColor Yellow; Pause-Menu; return }
    if (Confirm-Action "Clear Edge cache?") {
        Write-Host ""
        $stats = Remove-WithCount -Path $path -Label "Edge Cache"
        $CLEANUP_STATS.Add($stats)
    }
    Pause-Menu
}

function Cleanup-FirefoxCache {
    $profiles = Get-ChildItem "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles" -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match "\.default" }
    if (-not $profiles) { Write-Host "  Firefox profiles not found." -ForegroundColor Yellow; Pause-Menu; return }
    if (Confirm-Action "Clear Firefox cache ($($profiles.Count) profiles)?") {
        foreach ($p in $profiles) {
            Write-Host ""
            $cachePath = "$($p.FullName)\cache2"
            if (Test-Path $cachePath) {
                $stats = Remove-WithCount -Path $cachePath -Label "Firefox ($($p.Name))"
                $CLEANUP_STATS.Add($stats)
            }
        }
    }
    Pause-Menu
}

function Cleanup-RecycleBin {
    if (Confirm-Action "Empty the Recycle Bin?") {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Add-Log "Cleanup" "Emptied Recycle Bin"
        Write-Host "  Done." -ForegroundColor Green
    }
    Pause-Menu
}

function Cleanup-Cleanmgr {
    Write-Host ""; Write-Host "  Launching Windows Disk Cleanup..." -ForegroundColor Yellow
    Add-Log "Cleanup" "Launched Windows Disk Cleanup (cleanmgr)"
    Start-Process cleanmgr; Pause-Menu
}

# ------ main loop ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

$mainOpts = @("Network Diagnostics","System Health","Services & Processes",
              "Logs & Events","System Repair","Disk Cleanup & Temp Files",
              "Exit")
$mainCols = @("Green","Green","Green","Green","Yellow","Yellow","Red")

do {
    $choice = Invoke-Menu -Title "Main Menu" -Options $mainOpts -Colors $mainCols
    switch ($choice) {
        0  { Run-NetworkMenu }
        1  { Run-HealthMenu }
        2  { Run-ServicesMenu }
        3  { Run-LogsMenu }
        4  { Run-RepairMenu }
        5  { Run-CleanupMenu }
        6  {
            Show-ExitReport
            Write-Host ""
            Write-Host "  Goodbye." -ForegroundColor Cyan
            exit 0
        }
        -1 { }
    }
} while ($true)
