# ITMT Enterprise - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell) | Mode: Enterprise

$VERSION   = "2.0"
$MODE      = "Enterprise"
$TITLE     = "IT Maintenance & Troubleshooting Tool"
$AUDIT_LOG = "$env:USERPROFILE\Desktop\ITMT_AuditLog_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
$SESSION_LOG = [System.Collections.Generic.List[string]]::new()

# -- helpers -------------------------------------------------------------------

function Show-Banner {
    Clear-Host
    Write-Host "=============================================" -ForegroundColor DarkCyan
    Write-Host "  $TITLE" -ForegroundColor White
    Write-Host "  [$MODE v$VERSION]  $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
    Write-Host "  Host: $env:COMPUTERNAME | User: $env:USERNAME" -ForegroundColor Gray
    Write-Host "=============================================" -ForegroundColor DarkCyan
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

function Log-Action ($action) {
    $SESSION_LOG.Add("[$(Get-Date -Format 'HH:mm:ss')] $action")
}

function Save-AuditLog {
    if ($SESSION_LOG.Count -eq 0) { return }
    @("ITMT Enterprise - Session Audit Log",
      "Host   : $env:COMPUTERNAME",
      "User   : $env:USERNAME",
      "Date   : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
      "========================================") + $SESSION_LOG |
        Set-Content -Path $AUDIT_LOG -Encoding UTF8
    Write-Host "  Audit log saved: $AUDIT_LOG" -ForegroundColor Cyan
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

# Show data in Out-GridView, falling back to paged table if unavailable.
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

# -- network diagnostics -------------------------------------------------------

function Run-NetworkMenu {
    $opts = @("Ping test","Traceroute","DNS lookup","Open port scan",
              "Network adapter info","Active connections","ARP table",
              "Route table","Flush DNS cache","WiFi profiles",
              "Wireless signal strength","View firewall rules","Back")
    $cols = @("Green","Green","Green","Green","Green","Green","Green",
              "Green","Green","Green","Green","Yellow","DarkGray")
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
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 12)
}

function Net-Ping {
    $target = Read-Host "  Hostname or IP"
    $count  = Read-Host "  Ping count (default 4)"
    if ([string]::IsNullOrWhiteSpace($count)) { $count = 4 }
    Log-Action "PING $target (count=$count)"
    Write-Host ""; ping -n $count $target; Pause-Menu
}

function Net-Traceroute {
    $target = Read-Host "  Hostname or IP"
    Log-Action "TRACEROUTE $target"
    Write-Host ""; tracert $target; Pause-Menu
}

function Net-DnsLookup {
    $target = Read-Host "  Hostname to resolve"
    Log-Action "DNS LOOKUP $target"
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
    Log-Action "PORT SCAN $target $start-$end"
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
    Log-Action "VIEW adapter info"
    $adapters = Get-NetAdapter | Where-Object Status -eq Up |
        Select-Object Name, InterfaceDescription, LinkSpeed, MacAddress
    $ips = Get-NetIPAddress | Where-Object AddressFamily -eq IPv4 |
        Select-Object InterfaceAlias, IPAddress, PrefixLength
    Show-Grid -Title "Network Adapters" -Data $adapters
    Show-Grid -Title "IP Addresses"     -Data $ips
    Pause-Menu
}

function Net-ActiveConns {
    Log-Action "VIEW active connections"
    Write-Host ""; netstat -ano | Select-String "ESTABLISHED|LISTENING"; Pause-Menu
}

function Net-ArpTable { Log-Action "VIEW ARP table"; Write-Host ""; arp -a; Pause-Menu }

function Net-RouteTable { Log-Action "VIEW route table"; Write-Host ""; route print; Pause-Menu }

function Net-FlushDns {
    Log-Action "FLUSH DNS cache"
    Write-Host ""; ipconfig /flushdns; Pause-Menu
}

function Net-WifiProfiles {
    Log-Action "VIEW WiFi profiles"
    Write-Host ""
    $raw = netsh wlan show profiles 2>&1
    if ($raw -match "There is no wireless interface") { Write-Host "  No wireless adapter found." -ForegroundColor Yellow }
    else { $raw }
    Pause-Menu
}

function Net-WifiSignal {
    Log-Action "VIEW WiFi signal"
    Write-Host ""
    $raw = netsh wlan show interfaces 2>&1
    if ($raw -match "There is no wireless interface") { Write-Host "  No wireless adapter found." -ForegroundColor Yellow }
    else { $raw | Select-String "SSID|Signal|Receive rate|Transmit rate|Radio type|Authentication" }
    Pause-Menu
}

function Net-FirewallRules {
    Log-Action "VIEW firewall rules"
    $rules = Get-NetFirewallRule | Where-Object Enabled -eq True |
        Select-Object DisplayName, Direction, Action, Profile
    Show-Grid -Title "Enabled Firewall Rules (read-only)" -Data $rules
    Pause-Menu
}

# -- system health -------------------------------------------------------------

function Run-HealthMenu {
    $opts = @("CPU & RAM usage","Disk space","Top processes (CPU)",
              "Top processes (RAM)","System uptime","Hardware info",
              "GPU info","Battery status","Installed software","Back")
    $cols = @("Green","Green","Green","Green","Green","Green","Green","Yellow","Green","DarkGray")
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
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 9)
}

function Health-CpuRam {
    Log-Action "VIEW CPU/RAM"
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
    Log-Action "VIEW disk space"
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
    Log-Action "VIEW top CPU processes"
    $procs = Get-Process | Sort-Object CPU -Descending | Select-Object -First 30 |
        Select-Object Id, ProcessName, CPU, @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}
    Show-Grid -Title "Top 30 by CPU" -Data $procs; Pause-Menu
}

function Health-TopRam {
    Log-Action "VIEW top RAM processes"
    $procs = Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 30 |
        Select-Object Id, ProcessName, @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}, CPU
    Show-Grid -Title "Top 30 by RAM" -Data $procs; Pause-Menu
}

function Health-Uptime {
    Log-Action "VIEW uptime"
    Write-Host ""
    $os     = Get-CimInstance Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    Write-Host "  Last Boot : $($os.LastBootUpTime)" -ForegroundColor White
    Write-Host "  Uptime    : $($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m" -ForegroundColor Green
    Pause-Menu
}

function Health-HardwareInfo {
    Log-Action "VIEW hardware info"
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
    Log-Action "VIEW GPU info"
    $gpus = Get-CimInstance Win32_VideoController |
        Select-Object Name,
            @{N="VRAM(MB)";E={[math]::Round($_.AdapterRAM/1MB,0)}},
            DriverVersion,
            @{N="Resolution";E={"$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution)"}}
    Show-Grid -Title "GPU Info" -Data $gpus; Pause-Menu
}

function Health-Battery {
    Log-Action "VIEW battery status"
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
    Log-Action "VIEW installed software"
    $software = @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"              -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*"  -ErrorAction SilentlyContinue
        Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*"              -ErrorAction SilentlyContinue
    ) | Where-Object { $_.DisplayName } |
        Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName -Unique
    Show-Grid -Title "Installed Software ($($software.Count) items)" -Data $software
    Pause-Menu
}

# -- services & processes ------------------------------------------------------

function Run-ServicesMenu {
    $opts = @("List all services","List running services","List stopped services",
              "Start a service","Stop a service","Restart a service",
              "Search process by name","Kill process (pick from list)","Back")
    $cols = @("Green","Green","Green","Yellow","Yellow","Yellow","Green","Red","DarkGray")
    do {
        $c = Invoke-Menu -Title "Services & Processes" -Options $opts -Colors $cols
        switch ($c) {
            0  { Svc-ListAll }
            1  { Svc-ListRunning }
            2  { Svc-ListStopped }
            3  { Svc-Start }
            4  { Svc-Stop }
            5  { Svc-Restart }
            6  { Proc-Search }
            7  { Proc-KillPick }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 8)
}

function Svc-ListAll {
    Log-Action "VIEW all services"
    $svcs = Get-Service | Sort-Object Status, Name |
        Select-Object Name, DisplayName, Status, StartType
    Show-Grid -Title "All Services ($($svcs.Count))" -Data $svcs; Pause-Menu
}

function Svc-ListRunning {
    Log-Action "VIEW running services"
    $svcs = Get-Service | Where-Object Status -eq Running | Sort-Object Name |
        Select-Object Name, DisplayName, Status, StartType
    Show-Grid -Title "Running Services ($($svcs.Count))" -Data $svcs; Pause-Menu
}

function Svc-ListStopped {
    Log-Action "VIEW stopped services"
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
                Log-Action "STARTED service: $($svc.Name)"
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
                Log-Action "STOPPED service: $($svc.Name)"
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
                Log-Action "RESTARTED service: $($svc.Name)"
                Write-Host "  Restarted: $($svc.Name)" -ForegroundColor Green
            } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
        }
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
                Log-Action "KILLED process: $($p.ProcessName) (PID $($p.Id))"
                Write-Host "  Killed: $($p.ProcessName) (PID $($p.Id))" -ForegroundColor Green
            } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
        }
    }
    Pause-Menu
}

# -- logs & events -------------------------------------------------------------

function Run-LogsMenu {
    $opts = @("System errors (last 50)","Application errors (last 50)",
              "System warnings","Failed login attempts",
              "Logon / logoff history","BSOD / critical events",
              "Application crashes","Filter by keyword","Back")
    $cols = @("Green","Green","Green","Yellow","Green","Yellow","Yellow","Green","DarkGray")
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
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 8)
}

function Log-SystemErrors {
    Log-Action "VIEW system errors"
    $e = Get-EventLog -LogName System -EntryType Error -Newest 50 |
        Select-Object TimeGenerated, Source, EventID, Message
    Show-Grid -Title "System Errors (last 50)" -Data $e; Pause-Menu
}

function Log-AppErrors {
    Log-Action "VIEW application errors"
    $e = Get-EventLog -LogName Application -EntryType Error -Newest 50 |
        Select-Object TimeGenerated, Source, EventID, Message
    Show-Grid -Title "Application Errors (last 50)" -Data $e; Pause-Menu
}

function Log-SysWarnings {
    Log-Action "VIEW system warnings"
    $e = Get-EventLog -LogName System -EntryType Warning -Newest 30 |
        Select-Object TimeGenerated, Source, EventID, Message
    Show-Grid -Title "System Warnings (last 30)" -Data $e; Pause-Menu
}

function Log-FailedLogins {
    Log-Action "VIEW failed logins"
    $e = Get-WinEvent -FilterHashtable @{LogName="Security";Id=4625} -MaxEvents 50 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N="Info";E={$_.Message.Substring(0,[Math]::Min(300,$_.Message.Length))}}
    if (-not $e) { Write-Host "  No failed logins found (requires admin)." -ForegroundColor Yellow; Pause-Menu; return }
    Show-Grid -Title "Failed Logins (Event 4625)" -Data $e; Pause-Menu
}

function Log-LogonHistory {
    Log-Action "VIEW logon history"
    $e = Get-WinEvent -FilterHashtable @{LogName="Security";Id=@(4624,4634)} -MaxEvents 100 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated,
            @{N="Type";E={if($_.Id -eq 4624){"Logon"}else{"Logoff"}}},
            @{N="Info";E={$_.Message.Substring(0,[Math]::Min(200,$_.Message.Length))}}
    if (-not $e) { Write-Host "  No logon events found (requires admin)." -ForegroundColor Yellow; Pause-Menu; return }
    Show-Grid -Title "Logon / Logoff History" -Data $e; Pause-Menu
}

function Log-Bsod {
    Log-Action "VIEW BSOD events"
    $e = Get-WinEvent -FilterHashtable @{LogName="System";Id=@(41,1001)} -MaxEvents 20 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, Id, ProviderName,
            @{N="Message";E={$_.Message.Substring(0,[Math]::Min(300,$_.Message.Length))}}
    if (-not $e) { Write-Host "  No BSOD events found." -ForegroundColor Green; Pause-Menu; return }
    Show-Grid -Title "BSOD / Critical Events" -Data $e; Pause-Menu
}

function Log-AppCrashes {
    Log-Action "VIEW application crashes"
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
    Log-Action "SEARCH $log for '$kw'"
    $e = Get-EventLog -LogName $log -Newest 500 | Where-Object { $_.Message -like "*$kw*" } |
        Select-Object TimeGenerated, EntryType, Source, Message
    Show-Grid -Title "[$log] matches: $kw ($($e.Count) results)" -Data $e; Pause-Menu
}

# -- system repair -------------------------------------------------------------

function Run-RepairMenu {
    $opts = @("Check admin status","SFC /scannow",
              "DISM /CheckHealth","DISM /ScanHealth","DISM /RestoreHealth",
              "Check disk (chkdsk)","Reset TCP/IP stack","Reset Winsock",
              "Windows license status","Back")
    $cols = @("Green","Yellow","Green","Yellow","Red","Yellow","Yellow","Yellow","Green","DarkGray")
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
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 9)
}

function Repair-CheckAdmin {
    Write-Host ""
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($isAdmin) { Write-Host "  Running as Administrator: YES" -ForegroundColor Green }
    else          { Write-Host "  Running as Administrator: NO  - some ops may fail" -ForegroundColor Red }
    Pause-Menu
}

function Repair-Sfc {
    Write-Host ""
    if (Confirm-Action "Run SFC /scannow? (several minutes)") {
        Log-Action "RAN SFC /scannow"; sfc /scannow
    }
    Pause-Menu
}

function Repair-DismCheck {
    Log-Action "RAN DISM /CheckHealth"
    Write-Host ""; DISM /Online /Cleanup-Image /CheckHealth; Pause-Menu
}

function Repair-DismScan {
    Write-Host ""
    if (Confirm-Action "Run DISM /ScanHealth? (several minutes)") {
        Log-Action "RAN DISM /ScanHealth"; DISM /Online /Cleanup-Image /ScanHealth
    }
    Pause-Menu
}

function Repair-DismRestore {
    Write-Host ""
    if (Confirm-Action "Run DISM /RestoreHealth? (10-30 min, needs internet)") {
        Log-Action "RAN DISM /RestoreHealth"; DISM /Online /Cleanup-Image /RestoreHealth
    }
    Pause-Menu
}

function Repair-Chkdsk {
    Write-Host ""
    $drive = Read-Host "  Drive letter (default C)"
    if ([string]::IsNullOrWhiteSpace($drive)) { $drive = "C" }
    Write-Host "  Note: chkdsk on the system drive runs at next reboot." -ForegroundColor Yellow
    if (Confirm-Action "Schedule chkdsk on ${drive}:?") {
        Log-Action "SCHEDULED chkdsk on ${drive}:"
        cmd /c "echo Y | chkdsk ${drive}: /f /r" 2>&1
        Write-Host "  Scheduled. Reboot to run." -ForegroundColor Yellow
    }
    Pause-Menu
}

function Repair-ResetTcpIp {
    Write-Host ""
    if (Confirm-Action "Reset TCP/IP stack? (reboot recommended after)") {
        Log-Action "RESET TCP/IP stack"
        netsh int ip reset; Write-Host "  Done. Reboot recommended." -ForegroundColor Yellow
    }
    Pause-Menu
}

function Repair-ResetWinsock {
    Write-Host ""
    if (Confirm-Action "Reset Winsock catalog? (reboot recommended after)") {
        Log-Action "RESET Winsock"
        netsh winsock reset; Write-Host "  Done. Reboot recommended." -ForegroundColor Yellow
    }
    Pause-Menu
}

function Repair-LicenseStatus {
    Log-Action "VIEW license status"
    Write-Host ""
    cscript //Nologo "$env:SystemRoot\System32\slmgr.vbs" /xpr
    Pause-Menu
}

# -- disk cleanup --------------------------------------------------------------

function Run-CleanupMenu {
    $opts = @("Show temp folder sizes",
              "Clear user temp (%TEMP%)","Clear Windows temp",
              "Clear Windows Update cache","Clear thumbnail cache",
              "Clear prefetch files","Empty Recycle Bin",
              "Launch Windows Disk Cleanup","Back")
    $cols = @("Green","Yellow","Red","Yellow","Yellow","Yellow","Yellow","Green","DarkGray")
    do {
        $c = Invoke-Menu -Title "Disk Cleanup & Temp Files" -Options $opts -Colors $cols
        switch ($c) {
            0  { Cleanup-ShowSizes }
            1  { Cleanup-UserTemp }
            2  { Cleanup-WinTemp }
            3  { Cleanup-WuCache }
            4  { Cleanup-Thumbnails }
            5  { Cleanup-Prefetch }
            6  { Cleanup-RecycleBin }
            7  { Cleanup-Cleanmgr }
            default { return }
        }
    } while ($c -ne -1 -and $c -ne 8)
}

function Cleanup-ShowSizes {
    Log-Action "VIEW temp folder sizes"
    Write-Host ""; Write-Host "  Calculating..." -ForegroundColor DarkGray
    $rows = @(
        [PSCustomObject]@{ Location="User Temp (%TEMP%)";         "Size(MB)"=(Get-FolderSizeMB $env:TEMP) }
        [PSCustomObject]@{ Location="Windows Temp";               "Size(MB)"=(Get-FolderSizeMB "C:\Windows\Temp") }
        [PSCustomObject]@{ Location="WU Cache (SoftwareDistrib)"; "Size(MB)"=(Get-FolderSizeMB "C:\Windows\SoftwareDistribution\Download") }
        [PSCustomObject]@{ Location="Prefetch";                   "Size(MB)"=(Get-FolderSizeMB "C:\Windows\Prefetch") }
    )
    Show-Grid -Title "Temp Folder Sizes" -Data $rows; Pause-Menu
}

function Cleanup-UserTemp {
    if (Confirm-Action "Delete all files in %TEMP%?") {
        Log-Action "CLEARED user temp"
        Remove-Item "$env:TEMP\*" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "  Cleared." -ForegroundColor Green
    }
    Pause-Menu
}

function Cleanup-WinTemp {
    if (Confirm-Action "Delete all files in C:\Windows\Temp?") {
        Log-Action "CLEARED Windows temp"
        Remove-Item "C:\Windows\Temp\*" -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "  Cleared." -ForegroundColor Green
    }
    Pause-Menu
}

function Cleanup-WuCache {
    if (Confirm-Action "Clear Windows Update download cache? (WU will re-download as needed)") {
        try {
            Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
            Remove-Item "C:\Windows\SoftwareDistribution\Download\*" -Recurse -Force -ErrorAction SilentlyContinue
            Start-Service wuauserv -ErrorAction SilentlyContinue
            Log-Action "CLEARED Windows Update cache"
            Write-Host "  Cleared." -ForegroundColor Green
        } catch { Write-Host "  Error: $($_.Exception.Message)" -ForegroundColor Red }
    }
    Pause-Menu
}

function Cleanup-Thumbnails {
    if (Confirm-Action "Clear thumbnail cache? (Windows rebuilds automatically)") {
        Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer" -Filter "thumbcache_*.db" -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
        Log-Action "CLEARED thumbnail cache"
        Write-Host "  Cleared." -ForegroundColor Green
    }
    Pause-Menu
}

function Cleanup-Prefetch {
    if (Confirm-Action "Clear prefetch files? (Windows rebuilds over time)") {
        Remove-Item "C:\Windows\Prefetch\*" -Force -ErrorAction SilentlyContinue
        Log-Action "CLEARED prefetch"
        Write-Host "  Cleared." -ForegroundColor Green
    }
    Pause-Menu
}

function Cleanup-RecycleBin {
    if (Confirm-Action "Empty the Recycle Bin?") {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        Log-Action "EMPTIED Recycle Bin"
        Write-Host "  Done." -ForegroundColor Green
    }
    Pause-Menu
}

function Cleanup-Cleanmgr {
    Write-Host ""; Write-Host "  Launching Windows Disk Cleanup..." -ForegroundColor Yellow
    Log-Action "LAUNCHED cleanmgr"
    Start-Process cleanmgr; Pause-Menu
}

# -- main loop -----------------------------------------------------------------

Write-Host ""; Write-Host "  Session audit log will be saved on exit." -ForegroundColor DarkGray
Log-Action "SESSION STARTED on $env:COMPUTERNAME by $env:USERNAME"

$mainOpts = @("Network Diagnostics","System Health","Services & Processes",
              "Logs & Events","System Repair","Disk Cleanup & Temp Files",
              "Exit & Save Audit Log")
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
            Log-Action "SESSION ENDED"
            Save-AuditLog
            Write-Host ""; Write-Host "  Goodbye." -ForegroundColor Cyan
            exit 0
        }
        -1 { }
    }
} while ($true)
