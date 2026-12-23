# ITMT Personal GUI - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell + WPF) | Mode: Personal
# Zero external dependencies - WPF ships with .NET Framework on every Win10/11.
# Built on the Enterprise GUI foundation, minus managed-device features
# (no Intune/dsregcmd/BitLocker), plus home-user extras: browser-cache cleanup,
# app debloat, WiFi passwords / speed test / public IP, power plans & quick fixes.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml | Out-Null
# Microsoft.VisualBasic ships in the .NET Framework GAC on every Windows (inbox) -
# its InputBox is the guarded trio's simple path/drive prompt (v1.15).
Add-Type -AssemblyName Microsoft.VisualBasic | Out-Null

# Shared renderers (report + ticket summary) + deep triage reads. Live next to this script.
. (Join-Path $PSScriptRoot "itmt-lib.ps1")
. (Join-Path $PSScriptRoot "itmt-triage.ps1")

$VERSION   = "1.16"
$MODE      = "Personal GUI"

# ------ theme state ------------------------------------------------------------
# The shared palette ($script:THEMES), the level->color mappers (Get-PillColors /
# Get-LevelColor) and the threshold classifier (Get-MetricLevel) all live in
# itmt-lib.ps1 - one unit-tested source for both editions.
$script:T         = $script:THEMES.Dark
$script:ThemeName = 'Dark'
$script:ThemeFile = Join-Path $env:APPDATA 'ITMT\theme.txt'

# Brushes that the XAML references via DynamicResource and we swap at runtime.
$script:ThemeBrushKeys = 'ContentBg','CardBg','CardBorder','TextPrimary','TextMuted','Divider','StatusBg','GridBg','GridAltRow','GridLine'

$script:BrushConv = New-Object System.Windows.Media.BrushConverter

function Apply-Theme ($name) {
    if (-not $script:THEMES.ContainsKey($name)) { $name = 'Dark' }
    $script:ThemeName = $name
    $script:T = $script:THEMES[$name]
    foreach ($k in $script:ThemeBrushKeys) {
        $win.Resources[$k] = $script:BrushConv.ConvertFromString($script:T[$k])
    }
    try {
        $dir = Split-Path $script:ThemeFile
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Set-Content -Path $script:ThemeFile -Value $name -ErrorAction SilentlyContinue
    } catch {}
    if ((& $ctl "btnTheme")) { (& $ctl "btnTheme").Content = if ($name -eq 'Dark') { 'Light' } else { 'Dark' } }
    if ($script:currentPage -eq 'Dashboard') { Refresh-Dashboard }
}

# Cleanup results feed the HTML report; log grid cache backs the live filter.
$script:CLEANUP_STATS = [System.Collections.Generic.List[object]]::new()
$script:logData       = @()
$script:DIAG          = $null   # populated by Collect-PersonalDiagnostics; feeds report
$script:SNAP_A        = $null   # before/after baseline snapshot
$script:startupItems  = @()     # Optimize tab: startup manager cache
$script:appxItems     = @()     # Apps tab: installed packages cache

# Async job state
$script:jobPs = $null; $script:jobRs = $null; $script:jobOut = $null
$script:jobIdx = 0; $script:jobTimer = $null; $script:jobLabel = ""; $script:jobBox = $null; $script:jobHandle = $null

# ------ data helpers (shared by GUI + report) ---------------------------------

function Test-IsAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Validate a user-supplied network target (ping/traceroute/DNS). Allows only the
# characters a hostname, FQDN or IPv4/IPv6 literal can contain - no quotes, spaces
# or shell metacharacters - so the value can never break out into the command.
function Test-NetTarget ($t) {
    if ([string]::IsNullOrWhiteSpace($t)) { return $false }
    $t = $t.Trim()
    ($t.Length -le 253) -and ($t -match '^[A-Za-z0-9._:\-]+$')
}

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

# Browser caches (personal - enterprise deliberately skips these on managed devices)
function Clear-BrowserCache ($which) {
    $results = @()
    switch ($which) {
        'Chrome' {
            $results += Remove-WithCount -Path "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache"      -Label "Chrome Cache"
            $results += Remove-WithCount -Path "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Code Cache" -Label "Chrome Code Cache"
        }
        'Edge' {
            $results += Remove-WithCount -Path "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache"      -Label "Edge Cache"
            $results += Remove-WithCount -Path "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Code Cache" -Label "Edge Code Cache"
        }
        'Firefox' {
            $root = "$env:LOCALAPPDATA\Mozilla\Firefox\Profiles"
            if (Test-Path $root) {
                Get-ChildItem $root -Directory -ErrorAction SilentlyContinue | ForEach-Object {
                    $cp = Join-Path $_.FullName 'cache2'
                    if (Test-Path $cp) { $results += Remove-WithCount -Path $cp -Label "Firefox ($($_.Name))" }
                }
            }
            if (-not $results.Count) { $results += [PSCustomObject]@{ Label='Firefox Cache'; Deleted=0; Skipped=0; FreedMB=0; Note='no profiles found' } }
        }
    }
    $results
}

function Get-DownloadsSizeMB { Get-FolderSizeMB "$env:USERPROFILE\Downloads" }

function Get-SystemSummary {
    # Each CIM read is guarded so a broken WMI repository degrades to "unavailable"
    # per field instead of throwing and taking down the dashboard / report
    # (ported from itmt-ent-data.ps1 - keep the two in step).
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

# ---- v1.5 parity reads: mirrored from itmt-ent-data.ps1 (Enterprise v5.4-v5.6).
# The Personal GUI is a self-contained monolith by design, so these are copies,
# not dot-sources - keep them in sync with the Enterprise originals.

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

function Get-PerfScores {
    # Cached WinSAT scores (Win32_WinSAT, 1.0-9.9) - hardware-class context for
    # slow-device complaints in one instant read. Nothing is benchmarked here.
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
    # chkntfs.exe refuses to LAUNCH from PowerShell on some Win11 installs
    # (CreateProcess "Access is denied" even elevated). Read the same facts from
    # primary sources: fsutil for the dirty bit (needs admin - unelevated shows
    # the fsutil error as-is), BootExecute for a scheduled boot-time check.
    $lines = @(((fsutil dirty query $env:SystemDrive 2>&1 | Out-String).Trim()), "")
    $be = @((Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -ErrorAction SilentlyContinue).BootExecute)
    $lines += "BootExecute entries:"
    foreach ($b in $be) { $lines += "  $b" }
    $extra = @($be | Where-Object { "$_".Trim() -and "$_".Trim() -ne 'autocheck autochk *' })
    $lines += $(if ($extra.Count) { "Non-default entry present - a boot-time check (or a third-party autochk hook) IS scheduled." }
                else { "No boot-time chkdsk scheduled (default 'autocheck autochk *' only)." })
    $lines -join "`r`n"
}

# ---- Personal extras: WiFi, public IP, power plans, app debloat --------------

function Get-WifiPasswords {
    $out = @()
    $profiles = (netsh wlan show profiles) 2>$null | Select-String 'All User Profile\s*:\s*(.+)$'
    foreach ($m in $profiles) {
        $name   = $m.Matches[0].Groups[1].Value.Trim()
        $detail = (& netsh wlan show profile "name=$name" key=clear) 2>$null
        $keyLn  = $detail | Select-String 'Key Content\s*:\s*(.+)$'
        $authLn = $detail | Select-String 'Authentication\s*:\s*(.+)$'
        $pw     = if ($keyLn)  { $keyLn.Matches[0].Groups[1].Value.Trim() }  else { '(open / not stored)' }
        $auth   = if ($authLn) { $authLn.Matches[0].Groups[1].Value.Trim() } else { '' }
        $out += [PSCustomObject]@{ SSID=$name; Security=$auth; Password=$pw }
    }
    $out
}

function Get-PublicIP {
    foreach ($u in @('https://api.ipify.org','https://ifconfig.me/ip','https://icanhazip.com')) {
        try {
            $r = Invoke-RestMethod -Uri $u -TimeoutSec 6 -ErrorAction Stop
            if ($r) { return ("$r").Trim() }
        } catch {}
    }
    $null
}

function Get-PowerPlans {
    # Parse `powercfg /list` - reliable everywhere (Win32_PowerPlan is missing on some OEM images).
    $out = @()
    foreach ($line in (powercfg /list 2>$null)) {
        $m = [regex]::Match($line, 'Power Scheme GUID:\s*([0-9a-fA-F-]+)\s*\((.*)\)\s*(\*)?\s*$')
        if ($m.Success) {
            $out += [PSCustomObject]@{
                ElementName = $m.Groups[2].Value.Trim()
                IsActive    = [bool]$m.Groups[3].Value
                Guid        = $m.Groups[1].Value
            }
        }
    }
    $out
}
function Set-PowerPlanByGuid ($guid) { powercfg /setactive $guid 2>&1 | Out-Null }

# Installed Store / UWP apps the current user can remove (skip frameworks + non-removable).
function Get-AppxList {
    Get-AppxPackage -ErrorAction SilentlyContinue |
        Where-Object { -not $_.IsFramework -and -not $_.NonRemovable } |
        Select-Object @{N='Name';E={$_.Name}},
            @{N='Publisher';E={ ($_.Publisher -replace '^CN=','') }},
            @{N='Version';E={"$($_.Version)"}},
            @{N='PackageFullName';E={$_.PackageFullName}} |
        Sort-Object Name
}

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
    # Packaged-app (UWP/MSIX) startup tasks - Task Manager's extra rows that Run
    # keys never see (EarTrumpet, 1Password, TranslucentTB...). State enum:
    # 0/1/3 = disabled (default/by user/by policy), 2/4 = enabled.
    $sysAppData = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
    foreach ($pkg in (Get-ChildItem $sysAppData -ErrorAction SilentlyContinue)) {
        foreach ($t in (Get-ChildItem $pkg.PSPath -ErrorAction SilentlyContinue)) {
            $st = (Get-ItemProperty $t.PSPath -ErrorAction SilentlyContinue).State
            if ($null -eq $st) { continue }
            $items += [PSCustomObject]@{
                Name=$t.PSChildName
                Status=$(if ($st -in 2,4) { 'Enabled' } else { 'Disabled' })
                Location='Packaged app'
                Command=$pkg.PSChildName
                _Approved=$null; _ValueName=$null; _Hive='HKCU'; _TaskKey=$t.PSPath
            }
        }
    }
    $items | Sort-Object Status, Name
}

function Set-StartupItemState ($item, [bool]$enable) {
    if ($item.PSObject.Properties['_TaskKey'] -and $item._TaskKey) {
        # Packaged-app task: State DWORD (2 = enabled, 1 = disabled by user) -
        # the same values Task Manager writes.
        Set-ItemProperty -Path $item._TaskKey -Name State -Value $(if ($enable) { 2 } else { 1 }) -Type DWord
        return
    }
    if (-not (Test-Path $item._Approved)) { New-Item -Path $item._Approved -Force | Out-Null }
    $bytes = if ($enable) { [byte[]](2,0,0,0,0,0,0,0,0,0,0,0) } else { [byte[]](3,0,0,0,0,0,0,0,0,0,0,0) }
    New-ItemProperty -Path $item._Approved -Name $item._ValueName -Value $bytes -PropertyType Binary -Force | Out-Null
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
    $dl = Get-DownloadsSizeMB
    $r += [PSCustomObject]@{ Check='Downloads folder'; Result=$(if($dl -gt 10240){'WARN'}else{'INFO'}); Detail="$([math]::Round($dl/1024,1)) GB (review manually)" }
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

function Collect-PersonalDiagnostics {
    $script:DIAG = [ordered]@{
        System         = Get-SystemSummary
        Disk           = @(Get-DiskInfo)
        Battery        = Get-BatteryInfo
        PendingReboot  = Get-PendingReboot
        Updates        = Get-UpdateInfo
        DiskHealth     = @(Get-DiskHealth)
        ProblemDevices = @(Get-ProblemDevices)
        Crashes        = @(Get-CrashHistory)
        CollectedAt    = (Get-Date)
    }
}

# Assemble the data object the lib renderers consume (Personal edition: no enrollment/BitLocker).
function Build-ReportData ($notes) {
    @{
        System        = Get-SystemSummary
        Disk          = @(Get-DiskInfo)
        Battery       = Get-BatteryInfo
        Enrollment    = $null
        PendingReboot = Get-PendingReboot
        Diag          = $script:DIAG
        Cleanup       = @($script:CLEANUP_STATS)
        Ticket        = ''
        Notes         = $notes
        Version       = $VERSION
        Edition       = 'Personal'
    }
}

# ------ XAML ------------------------------------------------------------------

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ITMT Personal" Height="700" Width="1040" MinHeight="560" MinWidth="900"
        WindowStartupLocation="CenterScreen" Background="{DynamicResource ContentBg}">
  <Window.Resources>
    <!-- design tokens. Type ramp: 10.5 section labels / 11 grid headers / 12 body,
         consoles, status bar / 13 controls, KV rows / 15 nav icons / 18 titles /
         21 stat-card values. Status colors live in itmt-lib.ps1 ($script:THEMES). -->
    <!-- nav rail: static - the rail stays dark in both themes -->
    <SolidColorBrush x:Key="SideBg"        Color="#0F1117"/>
    <SolidColorBrush x:Key="SideText"      Color="#8B93A7"/>
    <SolidColorBrush x:Key="SideTextOn"    Color="#E6ECF7"/>
    <SolidColorBrush x:Key="SideHover"     Color="#161A22"/>
    <SolidColorBrush x:Key="SideDivider"   Color="#1B1F2A"/>
    <SolidColorBrush x:Key="Accent"        Color="#4F8EF7"/>
    <SolidColorBrush x:Key="AccentTint"    Color="#172238"/>
    <!-- button fills: darker than Accent so 13px white text passes WCAG 4.5:1.
         The three fills ARE the safety code the Dashboard legend documents:
         BtnGhost = supporting, BtnPrimary = primary action, BtnDanger = changes your PC. -->
    <SolidColorBrush x:Key="BtnPrimary"    Color="#3565D6"/>
    <SolidColorBrush x:Key="BtnDanger"     Color="#C0392B"/>
    <SolidColorBrush x:Key="BtnGhost"      Color="#5B6472"/>
    <!-- sidebar dot states (on the always-dark rail, so they stay static) -->
    <SolidColorBrush x:Key="Ok"            Color="#2D9D78"/>
    <SolidColorBrush x:Key="Warn"          Color="#C08A1E"/>
    <!-- consoles: deliberately terminal-dark in BOTH themes -->
    <SolidColorBrush x:Key="ConsoleBg"     Color="#0B0F19"/>
    <SolidColorBrush x:Key="ConsoleFg"     Color="#E0E7FF"/>
    <!-- content-zone tokens: dark defaults; Apply-Theme swaps these at runtime -->
    <SolidColorBrush x:Key="ContentBg"     Color="#0E1016"/>
    <SolidColorBrush x:Key="CardBg"        Color="#171A23"/>
    <SolidColorBrush x:Key="CardBorder"    Color="#242938"/>
    <SolidColorBrush x:Key="Divider"       Color="#242938"/>
    <SolidColorBrush x:Key="TextPrimary"   Color="#E6E9EF"/>
    <SolidColorBrush x:Key="TextMuted"     Color="#9AA3B5"/>
    <SolidColorBrush x:Key="StatusBg"      Color="#0B0D12"/>
    <SolidColorBrush x:Key="GridBg"        Color="#171A23"/>
    <SolidColorBrush x:Key="GridAltRow"    Color="#1B1F2A"/>
    <SolidColorBrush x:Key="GridLine"      Color="#242938"/>
    <FontFamily x:Key="UiFont">Segoe UI</FontFamily>

    <Style x:Key="Nav" TargetType="Button">
      <Setter Property="Height" Value="42"/>
      <Setter Property="ToolTipService.InitialShowDelay" Value="400"/>
      <Setter Property="ToolTipService.ShowDuration" Value="20000"/>
      <Setter Property="Foreground" Value="{StaticResource SideText}"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderThickness="3,0,0,0" BorderBrush="{TemplateBinding BorderBrush}">
              <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="17,0,0,0">
                <TextBlock Text="{TemplateBinding Tag}" FontFamily="Segoe MDL2 Assets" FontSize="15" Width="26"
                           Foreground="{TemplateBinding Foreground}" VerticalAlignment="Center"/>
                <ContentPresenter VerticalAlignment="Center"/>
              </StackPanel>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{StaticResource SideHover}"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="NavActive" TargetType="Button" BasedOn="{StaticResource Nav}">
      <Setter Property="Foreground" Value="{StaticResource SideTextOn}"/>
      <Setter Property="Background" Value="{StaticResource AccentTint}"/>
      <Setter Property="BorderBrush" Value="{StaticResource Accent}"/>
    </Style>
    <Style x:Key="NavSection" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#7A8296"/>
      <Setter Property="FontSize" Value="10.5"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Margin" Value="20,16,0,6"/>
    </Style>
    <!-- toolbar category caption: left column of the grouped button rows -->
    <Style x:Key="ToolCap" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="FontSize" Value="10.5"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Margin" Value="0,9,14,0"/>
      <Setter Property="VerticalAlignment" Value="Top"/>
    </Style>

    <Style x:Key="Action" TargetType="Button">
      <Setter Property="Background" Value="{StaticResource BtnPrimary}"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="14,8,14,8"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
      <Setter Property="ToolTipService.InitialShowDelay" Value="400"/>
      <Setter Property="ToolTipService.ShowDuration" Value="20000"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.88"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Background" Value="#9CA3AF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Danger" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="{StaticResource BtnDanger}"/>
    </Style>
    <Style x:Key="Ghost" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="{StaticResource BtnGhost}"/>
    </Style>
    <!-- themed tooltip: dark/light card following Apply-Theme via DynamicResource tokens.
         Implicit style, so grid full-text tooltips pick it up too. (Ported from Enterprise v4.13.) -->
    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="{DynamicResource CardBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource CardBorder}"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Padding" Value="10,7,10,7"/>
      <Setter Property="HasDropShadow" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToolTip">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter>
                <ContentPresenter.Resources>
                  <Style TargetType="TextBlock">
                    <Setter Property="TextWrapping" Value="Wrap"/>
                    <Setter Property="MaxWidth" Value="340"/>
                  </Style>
                </ContentPresenter.Resources>
              </ContentPresenter>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="GridHeader" TargetType="DataGridColumnHeader">
      <Setter Property="Background" Value="{DynamicResource GridAltRow}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextMuted}"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="11"/>
      <Setter Property="Padding" Value="10,6,10,6"/>
      <Setter Property="BorderBrush" Value="{DynamicResource GridLine}"/>
      <Setter Property="BorderThickness" Value="0,0,0,1"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
    </Style>
    <Style TargetType="DataGrid">
      <Setter Property="Background" Value="{DynamicResource GridBg}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource CardBorder}"/>
      <Setter Property="RowBackground" Value="{DynamicResource GridBg}"/>
      <Setter Property="AlternatingRowBackground" Value="{DynamicResource GridAltRow}"/>
      <Setter Property="GridLinesVisibility" Value="Horizontal"/>
      <Setter Property="HorizontalGridLinesBrush" Value="{DynamicResource GridLine}"/>
      <Setter Property="ColumnHeaderStyle" Value="{StaticResource GridHeader}"/>
      <Setter Property="IsReadOnly" Value="True"/>
      <Setter Property="AutoGenerateColumns" Value="True"/>
      <Setter Property="HeadersVisibility" Value="Column"/>
      <Setter Property="CanUserAddRows" Value="False"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="RowHeight" Value="26"/>
    </Style>
    <Style TargetType="CheckBox">
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="13"/>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.RowDefinitions>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <Border Grid.Row="0" Background="{StaticResource SideBg}" Padding="18,12">
      <Grid>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
          <TextBlock Text="ITMT" FontSize="18" FontWeight="Medium" Foreground="{StaticResource Accent}"/>
          <TextBlock Text="Personal" FontSize="18" FontWeight="Normal" Foreground="White" Margin="6,0,0,0"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock x:Name="hdrInfo" VerticalAlignment="Center" Foreground="{StaticResource SideText}" FontSize="12"/>
          <Button x:Name="btnTheme" Content="Light" Style="{StaticResource Ghost}" Margin="14,0,0,0" ToolTip="Switch between dark and light theme. Your choice is remembered."/>
          <Button x:Name="btnElevate" Content="Run as Admin" Style="{StaticResource Action}"
                  Margin="8,0,0,0" Visibility="Collapsed"
                  ToolTip="Relaunch ITMT elevated (UAC prompt). Needed for SFC/DISM, chkdsk, Winsock/TCP-IP reset, WiFi passwords and the powercfg battery fallback."/>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Body -->
    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="208"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>

      <!-- Sidebar -->
      <Border Grid.Column="0" Background="{StaticResource SideBg}">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <ScrollViewer Grid.Row="0" VerticalScrollBarVisibility="Auto">
            <StackPanel Margin="0,8,0,0">
              <Button x:Name="navDashboard" Style="{StaticResource Nav}" Content="Dashboard" Tag="&#xE80F;" ToolTip="At-a-glance stat cards: host, OS, CPU, RAM, disk C:, battery health, uptime, admin rights."/>
              <TextBlock Style="{StaticResource NavSection}" Text="DIAGNOSTICS"/>
              <Button x:Name="navNetwork"   Style="{StaticResource Nav}" Content="Network" Tag="&#xE701;" ToolTip="Ping, traceroute, DNS, pathping, port test, ARP, routes, adapters, WiFi passwords, public IP, speed test."/>
              <Button x:Name="navHealth"    Style="{StaticResource Nav}" Content="System Health" Tag="&#xE95E;" ToolTip="Battery, hardware, GPU, disk SMART, problem devices, crashes, processes, software, power plan, env vars."/>
              <TextBlock Style="{StaticResource NavSection}" Text="MANAGE"/>
              <Button x:Name="navServices"  Style="{StaticResource Nav}" Content="Services" Tag="&#xE713;" ToolTip="List and filter Windows services; start, stop or restart the selected one."/>
              <Button x:Name="navApps"      Style="{StaticResource Nav}" Content="Apps" Tag="&#xECAA;" ToolTip="List installed Store / UWP apps and remove selected ones (debloat)."/>
              <Button x:Name="navPrinters"  Style="{StaticResource Nav}" Content="Printers" Tag="&#xE749;" ToolTip="Printers and queues, test page, spooler restart, stuck-job cleanup."/>
              <Button x:Name="navLogs"      Style="{StaticResource Nav}" Content="Logs and Events" Tag="&#xE7C3;" ToolTip="Event-log presets: errors, warnings, failed logins, BSOD, app crashes."/>
              <TextBlock Style="{StaticResource NavSection}" Text="MAINTAIN"/>
              <Button x:Name="navRepair"    Style="{StaticResource Nav}" Content="System Repair" Tag="&#xE90F;" ToolTip="SFC, DISM, chkdsk, TCP/IP and Winsock reset, license status. Most actions need admin."/>
              <Button x:Name="navCleanup"   Style="{StaticResource Nav}" Content="Disk Cleanup" Tag="&#xE74D;" ToolTip="Reclaim disk space: temp files, WU cache, thumbnails, prefetch, browser caches, recycle bin."/>
              <Button x:Name="navOptimize"  Style="{StaticResource Nav}" Content="Optimize" Tag="&#xE945;" ToolTip="Slowness triage, one-click cleanup, restart Explorer, and the startup manager."/>
              <TextBlock Style="{StaticResource NavSection}" Text="REPORT"/>
              <Button x:Name="navTriage"    Style="{StaticResource Nav}" Content="Triage" Tag="&#xE9D9;" ToolTip="Guided deep diagnostics: memory pressure, slow-boot, software timeline, recurring errors, crash detail, network config - or collect everything at once."/>
              <Button x:Name="navReport"    Style="{StaticResource Nav}" Content="Report" Tag="&#xE9F9;" ToolTip="Collect diagnostics, generate the HTML report, copy a ticket summary, before/after baseline."/>
            </StackPanel>
          </ScrollViewer>
          <Border Grid.Row="1" BorderBrush="{StaticResource SideDivider}" BorderThickness="0,1,0,0" Padding="20,12">
            <StackPanel Orientation="Horizontal">
              <Ellipse x:Name="sideDot" Width="8" Height="8" Fill="{StaticResource Ok}" VerticalAlignment="Center"
                       ToolTip="Health beacon: green = all clear, amber = reboot pending. Updated with the dashboard."/>
              <TextBlock x:Name="sideHost" Margin="9,0,0,0" Foreground="{StaticResource SideText}" FontSize="12" VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
        </Grid>
      </Border>

      <!-- Content -->
      <Grid Grid.Column="1" Background="{DynamicResource ContentBg}">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>

        <!-- Top bar -->
        <Border Grid.Row="0" Padding="24,16,24,8">
          <DockPanel>
            <TextBlock x:Name="pageTitle" Text="Dashboard" DockPanel.Dock="Left" VerticalAlignment="Center"
                       FontSize="18" FontWeight="Medium" Foreground="{DynamicResource TextPrimary}"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <Button x:Name="btnTopRefresh" Style="{StaticResource Ghost}"  Content="Refresh" Margin="0,0,8,0" ToolTip="Refresh the current tab (dashboard cards, services, apps, printers or the startup list)."/>
              <Button x:Name="btnTopExport"  Style="{StaticResource Action}" Content="Export Report" Margin="0" ToolTip="Collect diagnostics and save the HTML report to the Desktop."/>
            </StackPanel>
          </DockPanel>
        </Border>

        <Grid Grid.Row="1" Margin="24,4,24,16">

        <!-- Dashboard -->
        <Grid x:Name="pgDashboard">
          <ScrollViewer VerticalScrollBarVisibility="Auto">
            <StackPanel>
              <DockPanel Margin="4,0,4,8" LastChildFill="False">
                <CheckBox x:Name="chkDashAuto" IsChecked="True" DockPanel.Dock="Left" VerticalAlignment="Center"
                          Foreground="{DynamicResource TextMuted}" FontSize="12"
                          Content="Auto-refresh (every ~5 s while this page is visible)"
                          ToolTip="Re-polls the tiles in a background runspace - never blocks the window. Untick to freeze the numbers."/>
                <TextBlock x:Name="dashUpdated" DockPanel.Dock="Right" VerticalAlignment="Center"
                           Foreground="{DynamicResource TextMuted}" FontSize="12" Text=""/>
              </DockPanel>
              <WrapPanel x:Name="dashCards"/>
              <TextBlock Text="Quick diagnostic guides" FontSize="15" FontWeight="SemiBold"
                         Foreground="{DynamicResource TextPrimary}" Margin="4,18,0,2"/>
              <TextBlock Text="Not sure where to look? Follow a checklist - each step names the exact tab and button."
                         FontSize="12" Foreground="{DynamicResource TextMuted}" Margin="4,0,0,10"/>

              <Expander x:Name="guideSlow" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="Slow PC / performance">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Triage tab &#8594; Run Full Triage - one report: memory, boot, recurring errors, crashes.
2.  Optimize tab &#8594; Run Slowness Triage - the OK / WARN / FAIL checklist (RAM, disk, uptime, startup count).
3.  System Health &#8594; Top Processes - what is actually eating CPU and RAM right now.
4.  Triage tab &#8594; Memory Pressure - is the PC paging to disk? (a sign it needs more RAM)
5.  Triage tab &#8594; Boot Performance - the app / driver / service that slows startup.
6.  Optimize tab &#8594; Startup Manager - disable what you don't need at boot.</TextBlock>
              </Expander>

              <Expander x:Name="guideSignin" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="Can't reach a website / network drive">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Network tab &#8594; Ping (try 1.1.1.1) - is the internet reachable at all?
2.  Network tab &#8594; DNS Lookup - can names resolve? (works by IP but not by name = DNS)
3.  Triage tab &#8594; Network Config - proxy / DNS / hosts overrides behind 'one site won't load'.
4.  Network tab &#8594; Mapped Drives, then Share Test - for a missing network drive.
5.  Network tab &#8594; Flush DNS - clear stale / wrong cached lookups.
6.  Network tab &#8594; Time Sync - a wrong clock breaks HTTPS and sign-in.</TextBlock>
              </Expander>

              <Expander x:Name="guideCrash" Foreground="{DynamicResource TextPrimary}" Margin="4,0,4,8"
                        Header="App crashing / freezing / BSOD">
                <TextBlock Foreground="{DynamicResource TextMuted}" FontSize="13" TextWrapping="Wrap" Margin="26,6,0,10"
                           xml:space="preserve">1.  Triage tab &#8594; Crash / Bugcheck Detail - the 0x bugcheck code + minidump count names the culprit.
2.  Triage tab &#8594; Recurring Errors - which error event repeats most over the last 7 days.
3.  Logs and Events &#8594; Events Around - type the crash time, read what happened around it.
4.  Triage tab &#8594; Software Timeline - did it start right after an install or update?
5.  System Repair &#8594; SFC, then DISM - repair corrupted system files if Windows itself is suspect.
6.  System Health &#8594; Disk Health / Disk Wear - a failing disk causes freezes and crashes.</TextBlock>
              </Expander>

              <!-- Button colour legend: the three button fills are a safety code.
                   Swatches bind the same StaticResource brushes the buttons use,
                   so this legend cannot drift from the real buttons. -->
              <TextBlock Text="Button colours" FontSize="15" FontWeight="SemiBold"
                         Foreground="{DynamicResource TextPrimary}" Margin="4,10,0,2"/>
              <TextBlock Text="Every button is coloured by what clicking it does to your PC."
                         FontSize="12" Foreground="{DynamicResource TextMuted}" Margin="4,0,0,10"/>
              <Border Background="{DynamicResource CardBg}" BorderBrush="{DynamicResource CardBorder}"
                      BorderThickness="1" CornerRadius="8" Padding="16,14,16,14" Margin="4,0,4,12">
                <StackPanel>
                  <Grid Margin="0,0,0,13">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border Grid.Column="0" Background="{StaticResource BtnGhost}" CornerRadius="8"
                            Width="54" Height="26" Margin="0,2,14,0" VerticalAlignment="Top"/>
                    <StackPanel Grid.Column="1">
                      <TextBlock Text="Gray - supporting" FontSize="13" FontWeight="SemiBold"
                                 Foreground="{DynamicResource TextPrimary}"/>
                      <TextBlock TextWrapping="Wrap" FontSize="12" Margin="0,3,0,0"
                                 Foreground="{DynamicResource TextMuted}"
                                 Text="Read-only look-ups and low-impact helpers - Adapters, Top Processes, Firewall, Flush DNS, Clear, theme. Safe to click: they show you things, they don't change your PC."/>
                    </StackPanel>
                  </Grid>
                  <Grid Margin="0,0,0,13">
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border Grid.Column="0" Background="{StaticResource BtnPrimary}" CornerRadius="8"
                            Width="54" Height="26" Margin="0,2,14,0" VerticalAlignment="Top"/>
                    <StackPanel Grid.Column="1">
                      <TextBlock Text="Blue - primary action" FontSize="13" FontWeight="SemiBold"
                                 Foreground="{DynamicResource TextPrimary}"/>
                      <TextBlock TextWrapping="Wrap" FontSize="12" Margin="0,3,0,0"
                                 Foreground="{DynamicResource TextMuted}"
                                 Text="The main step of each group - what you came to run: Ping, Battery, Disk Health, SFC, Collect Full Diagnostics, Generate Report. Most only read; a few act on the spot (Start a service, Restart Spooler) - none destructive."/>
                    </StackPanel>
                  </Grid>
                  <Grid>
                    <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                    <Border Grid.Column="0" Background="{StaticResource BtnDanger}" CornerRadius="8"
                            Width="54" Height="26" Margin="0,2,14,0" VerticalAlignment="Top"/>
                    <StackPanel Grid.Column="1">
                      <TextBlock Text="Red - changes your PC, think first" FontSize="13" FontWeight="SemiBold"
                                 Foreground="{DynamicResource TextPrimary}"/>
                      <TextBlock TextWrapping="Wrap" FontSize="12" Margin="0,3,0,0"
                                 Foreground="{DynamicResource TextMuted}"
                                 Text="Removes, resets or rewrites something - stop or restart a service, Remove Selected (apps), Reset TCP/IP, Reset Winsock, DISM RestoreHealth, Component Cleanup, Clean Selected, Quick Optimize, Update All Apps, Clear Stuck Jobs. Every one asks for confirmation first, and several need a reboot afterwards."/>
                    </StackPanel>
                  </Grid>
                </StackPanel>
              </Border>
            </StackPanel>
          </ScrollViewer>
        </Grid>

        <!-- Network -->
        <Grid x:Name="pgNetwork" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Grid.Row="0" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="TARGET"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <TextBlock Text="Target:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="netTarget" Width="180" Height="30" VerticalContentAlignment="Center" Text="8.8.8.8" Margin="0,0,8,8"
                       ToolTip="Hostname, FQDN or IP for ping / traceroute / DNS / pathping / port test. Validated: letters, digits, dots, dashes and colons only."/>
              <TextBlock Text="Port:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="netPort" Width="52" Height="30" VerticalContentAlignment="Center" Text="443" Margin="0,0,8,8"
                       ToolTip="TCP port for Port Test, 1-65535. Empty defaults to 443 (HTTPS)."/>
              <TextBlock Text="UNC:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="shareUnc" Width="200" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,8"
                       ToolTip="UNC path for Share Test, e.g. \\server\share or \\nas.local\media\films. Validated."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="TEST"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnPing"  Style="{StaticResource Action}" Content="Ping" ToolTip="Ping the target 4 times (ping -n 4). Runs in the background."/>
              <Button x:Name="btnTrace" Style="{StaticResource Action}" Content="Traceroute" ToolTip="Trace the route to the target (tracert). Can take a minute or two."/>
              <Button x:Name="btnPathping" Style="{StaticResource Action}" Content="Pathping"
                      ToolTip="Per-hop latency AND packet loss to the target (pathping) - the tool for intermittent drops. Takes several minutes."/>
              <Button x:Name="btnDns"   Style="{StaticResource Action}" Content="DNS Lookup" ToolTip="Resolve the target name, or reverse-lookup an IP (Resolve-DnsName)."/>
              <Button x:Name="btnPortTest" Style="{StaticResource Action}" Content="Port Test"
                      ToolTip="TCP reachability of the target on the Port box's port (Test-NetConnection). Filtered ports take ~20s to time out."/>
              <Button x:Name="btnShareTest" Style="{StaticResource Action}" Content="Share Test"
                      ToolTip="UNC reachability ladder for the UNC box: DNS resolve, SMB port 445, share access - PASS/FAIL per step. Runs in the background (a dead server can hang for many seconds)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="INSPECT"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnAdapters" Style="{StaticResource Ghost}" Content="Adapters" ToolTip="IP configuration for all up adapters: IP, gateway, DNS, MAC."/>
              <Button x:Name="btnArp" Style="{StaticResource Ghost}" Content="ARP"
                      ToolTip="ARP cache - IP-to-MAC mappings on the local subnet (arp -a)."/>
              <Button x:Name="btnRoute" Style="{StaticResource Ghost}" Content="Routes"
                      ToolTip="IPv4 / IPv6 routing table (route print)."/>
              <Button x:Name="btnMapped" Style="{StaticResource Ghost}" Content="Mapped Drives"
                      ToolTip="SMB drive mappings with live status (Get-SmbMapping) - first check when a network drive is gone."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="TOOLS"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <Button x:Name="btnFlush" Style="{StaticResource Ghost}" Content="Flush DNS" ToolTip="Clear the DNS resolver cache (ipconfig /flushdns). Safe; no admin needed."/>
              <Button x:Name="btnWifiPw" Style="{StaticResource Ghost}" Content="WiFi Passwords" ToolTip="Show saved WiFi network names and their passwords (netsh wlan). Home-use convenience."/>
              <Button x:Name="btnWifiReport" Style="{StaticResource Ghost}" Content="Wi-Fi Report" ToolTip="Generate the deep Windows WLAN report (netsh wlan show wlanreport) - roams, disconnects, signal and session history for the last 3 days - then copy it to the Desktop and open it. Needs admin; takes a few seconds."/>
              <Button x:Name="btnTimeSync" Style="{StaticResource Ghost}" Content="Time Sync"
                      ToolTip="Windows Time status (w32tm /query /status): source, stratum, last successful sync. Clock skew silently breaks logins and HTTPS."/>
              <Button x:Name="btnPublicIP" Style="{StaticResource Ghost}" Content="Public IP" ToolTip="Look up this machine's public IP address."/>
              <Button x:Name="btnSpeed" Style="{StaticResource Ghost}" Content="Speed Test" ToolTip="Internet speed test via fast.com (needs Node.js/fast-cli). Personal only."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="1" x:Name="netOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Health -->
        <Grid x:Name="pgHealth" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Grid.Row="0" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="DIAGNOSE"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnBattery"   Style="{StaticResource Action}" Content="Battery and Capacity" ToolTip="Charge, design vs full-charge capacity, health and wear %. powercfg fallback needs admin."/>
              <Button x:Name="btnHardware"  Style="{StaticResource Action}" Content="Hardware" ToolTip="Model, serial, CPU, RAM, BIOS."/>
              <Button x:Name="btnGpu"       Style="{StaticResource Action}" Content="GPU" ToolTip="Video adapters: name, driver, VRAM, resolution."/>
              <Button x:Name="btnDiskHealth" Style="{StaticResource Action}" Content="Disk Health (SMART)" ToolTip="SMART predictive-failure status per physical disk."/>
              <Button x:Name="btnDiskWear"   Style="{StaticResource Action}" Content="Disk Wear" ToolTip="Reliability counters per physical disk (Get-StorageReliabilityCounter): SSD wear %, temperature, read/write errors, power-on hours. Needs admin; some consumer disks report blanks."/>
              <Button x:Name="btnProblemDev" Style="{StaticResource Action}" Content="Problem Devices" ToolTip="Devices reporting driver errors (Device Manager yellow-bang list)."/>
              <Button x:Name="btnCrashHist"  Style="{StaticResource Action}" Content="Crash History" ToolTip="Recent BSOD / critical and application-crash events."/>
              <Button x:Name="btnDefender"   Style="{StaticResource Action}" Content="Antivirus Status" ToolTip="Defender posture: real-time protection, tamper protection, signature age, last scan. Third-party AV listed via SecurityCenter2."/>
              <Button x:Name="btnFirewall"   Style="{StaticResource Action}" Content="Firewall" ToolTip="Windows Firewall per-profile status (Domain / Private / Public) - a profile switched off by an 'optimizer' or malware is a common home find."/>
              <Button x:Name="btnBatReport"  Style="{StaticResource Ghost}"  Content="Battery Report" ToolTip="Full battery report (powercfg /batteryreport): capacity history, usage and drain over time - HTML to the Desktop, opened in the browser."/>
              <Button x:Name="btnWinsat"     Style="{StaticResource Action}" Content="Performance Scores" ToolTip="Cached WinSAT hardware scores (1.0-9.9): CPU, memory, graphics, disk - is this machine slow, or just old? Instant read; benchmarks nothing."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="SYSTEM"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnTopProc"   Style="{StaticResource Ghost}"  Content="Top Processes" ToolTip="3-second CPU sample: real CPU % right now (Task Manager math), plus RAM - not cumulative CPU seconds. Runs in the background."/>
              <Button x:Name="btnSoftware"  Style="{StaticResource Ghost}"  Content="Installed Software" ToolTip="Installed software with version and publisher."/>
              <Button x:Name="btnHotfix"    Style="{StaticResource Ghost}"  Content="Recent Updates" ToolTip="Installed Windows updates (Get-HotFix), newest first - 'it broke after an update' correlation; pairs with Logs > Events Around."/>
              <Button x:Name="btnPowerPlan" Style="{StaticResource Ghost}"  Content="Power Plan" ToolTip="View and switch the active Windows power plan. Personal only (policy-managed on Enterprise)."/>
              <Button x:Name="btnEnvVars"   Style="{StaticResource Ghost}"  Content="Env Vars" ToolTip="View user and system environment variables. Personal only."/>
              <Button x:Name="btnDrivers"   Style="{StaticResource Ghost}"  Content="Drivers" ToolTip="Driver inventory (driverquery /v): module, type, state, link date. Takes a few seconds; runs in the background."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="BENCHMARK"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnBenchDisk" Style="{StaticResource Action}" Content="Benchmark Disk" ToolTip="Run a fresh disk speed benchmark (winsat disk) - sequential/random read-write MB/s. This is the RUN behind Performance Scores' cached read; proof of 'is my disk actually slow?' before/after a cleanup or SSD swap. Needs admin; ~1 min."/>
              <Button x:Name="btnBenchMem"  Style="{StaticResource Action}" Content="Benchmark Memory" ToolTip="Run a fresh memory-bandwidth benchmark (winsat mem) - GB/s. Needs admin; ~30 s."/>
              <Button x:Name="btnEnergyReport" Style="{StaticResource Ghost}" Content="Energy Report" ToolTip="60-second power trace (powercfg /energy): the drivers and devices that block sleep or drain the battery. HTML to the Desktop, opened. Needs admin; takes ~70 s."/>
              <Button x:Name="btnSleepStudy"   Style="{StaticResource Ghost}" Content="Sleep Study" ToolTip="Modern-standby drain report (powercfg /sleepstudy) - the 'laptop died in my bag overnight' ticket. HTML to the Desktop, opened. Needs admin; only meaningful on Modern Standby laptops."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="FILTER"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <TextBox x:Name="healthFilter" Width="200" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,8"
                       ToolTip="Filters the rows of the list views (software, processes, env vars, GPU, disk, devices, crashes)."/>
            </WrapPanel>
          </Grid>
          <Grid Grid.Row="1">
            <TextBox x:Name="healthOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
            <DataGrid x:Name="healthGrid" Visibility="Collapsed"/>
            <ScrollViewer x:Name="healthKvScroll" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="healthKv"/>
            </ScrollViewer>
          </Grid>
        </Grid>

        <!-- Services -->
        <Grid x:Name="pgServices" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="0" Margin="0,0,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="svcFilter" Width="200" Height="30" VerticalContentAlignment="Center"/>
            <Button x:Name="btnSvcRefresh" Style="{StaticResource Ghost}"  Content="Load" Margin="10,0,8,0" ToolTip="Load or reload the services list."/>
            <Button x:Name="btnSvcStart"   Style="{StaticResource Action}" Content="Start" ToolTip="Start the selected service."/>
            <Button x:Name="btnSvcStop"    Style="{StaticResource Danger}" Content="Stop" ToolTip="Stop the selected service (disruptive - asks for confirmation)."/>
            <Button x:Name="btnSvcRestart" Style="{StaticResource Danger}" Content="Restart" ToolTip="Restart the selected service (disruptive - asks for confirmation)."/>
          </WrapPanel>
          <DataGrid Grid.Row="1" x:Name="svcGrid"/>
        </Grid>

        <!-- Apps (debloat) -->
        <Grid x:Name="pgApps" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" Margin="0,0,0,8" Foreground="{DynamicResource TextMuted}" FontSize="12" TextWrapping="Wrap"
                     Text="Installed Microsoft Store / UWP apps for the current user. Select one or more and Remove. User-scope only; frameworks and non-removable system apps are hidden."/>
          <WrapPanel Grid.Row="0" Margin="0,28,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="appsFilter" Width="220" Height="30" VerticalContentAlignment="Center"/>
            <Button x:Name="btnAppsLoad"   Style="{StaticResource Ghost}"  Content="Load" Margin="10,0,8,0" ToolTip="List installed Store / UWP (AppX) packages."/>
            <Button x:Name="btnAppsRemove" Style="{StaticResource Danger}" Content="Remove Selected" ToolTip="Remove the selected Store/UWP apps for the current user (debloat; asks for confirmation). Personal only."/>
            <TextBlock x:Name="appsCount" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
          </WrapPanel>
          <DataGrid Grid.Row="1" x:Name="appsGrid" AutoGenerateColumns="False" SelectionMode="Extended">
            <DataGrid.Columns>
              <DataGridTextColumn Header="Name"      Binding="{Binding Name}"      Width="2*"/>
              <DataGridTextColumn Header="Publisher" Binding="{Binding Publisher}" Width="*"/>
              <DataGridTextColumn Header="Version"   Binding="{Binding Version}"   Width="120"/>
            </DataGrid.Columns>
          </DataGrid>
        </Grid>

        <!-- Printers -->
        <Grid x:Name="pgPrinters" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" x:Name="printerSpool" Margin="0,0,0,10" FontSize="13" Foreground="{DynamicResource TextPrimary}"/>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnPrintersLoad" Style="{StaticResource Action}" Content="Load Printers" ToolTip="List printers with default flag and status."/>
            <Button x:Name="btnPrintQueue"   Style="{StaticResource Action}" Content="Print Queue" ToolTip="Jobs waiting in the selected printer's queue."/>
            <Button x:Name="btnTestPage"     Style="{StaticResource Ghost}"  Content="Print Test Page" ToolTip="Send a Windows test page to the selected printer."/>
            <Button x:Name="btnRestartSpool" Style="{StaticResource Action}" Content="Restart Spooler" ToolTip="Restart the Print Spooler service (asks for confirmation)."/>
            <Button x:Name="btnClearJobs"    Style="{StaticResource Danger}" Content="Clear Stuck Jobs" ToolTip="Stop the spooler, delete every queued job, start it again (asks for confirmation)."/>
          </WrapPanel>
          <DataGrid Grid.Row="2" x:Name="printerGrid"/>
        </Grid>

        <!-- Logs -->
        <Grid x:Name="pgLogs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="0" Margin="0,0,0,10">
            <ComboBox x:Name="logType" Width="220" Height="30" SelectedIndex="0" VerticalContentAlignment="Center">
              <ComboBoxItem Content="System errors (last 50)"/>
              <ComboBoxItem Content="Application errors (last 50)"/>
              <ComboBoxItem Content="System warnings (last 30)"/>
              <ComboBoxItem Content="Logon / logoff history"/>
              <ComboBoxItem Content="BSOD / critical (41,1001)"/>
              <ComboBoxItem Content="Application crashes (1000)"/>
            </ComboBox>
            <Button x:Name="btnLogLoad" Style="{StaticResource Action}" Content="Load" Margin="10,0,16,0" ToolTip="Load the selected event-log preset into the grid. Failed logins need admin."/>
            <TextBlock Text="Around:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="logAroundTime" Width="70" Height="30" VerticalContentAlignment="Center" Margin="0,0,8,0"
                     ToolTip="'It broke at 14:02' - a time like 14:02 (today) or 2026-07-12 14:02."/>
            <Button x:Name="btnEventsAround" Style="{StaticResource Action}" Content="Events Around" Margin="0,0,16,0"
                    ToolTip="System + Application events +/- 5 minutes around the Around box's time, oldest first - correlate a crash with what happened around it."/>
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="logFilter" Width="240" Height="30" VerticalContentAlignment="Center"/>
            <TextBlock x:Name="logCount" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
          </WrapPanel>
          <DataGrid Grid.Row="1" x:Name="logGrid"/>
        </Grid>

        <!-- Repair -->
        <Grid x:Name="pgRepair" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="0" x:Name="repairAdminWarn" Margin="0,0,0,10" FontSize="12"/>
          <Grid Grid.Row="1" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="CHECK"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnDismCheck"  Style="{StaticResource Action}" Content="DISM CheckHealth" ToolTip="Quick component-store corruption flag check. Needs admin; seconds."/>
              <Button x:Name="btnDismScan"   Style="{StaticResource Action}" Content="DISM ScanHealth" ToolTip="Deeper component-store scan (detect only). Needs admin; several minutes."/>
              <Button x:Name="btnChkdsk"     Style="{StaticResource Action}" Content="chkdsk (scan)"
                      ToolTip="Read-only chkdsk scan of the system drive - reports problems, fixes nothing, schedules no reboot. Needs admin; a few minutes."/>
              <Button x:Name="btnLicense"    Style="{StaticResource Ghost}"  Content="License Status" ToolTip="Windows activation and license status (slmgr /xpr)."/>
              <Button x:Name="btnDirtyBit"   Style="{StaticResource Ghost}"  Content="Dirty Bit Check" ToolTip="Is the system volume flagged dirty / is a boot-time chkdsk scheduled? (fsutil dirty query + BootExecute). Needs admin for the dirty bit."/>
              <Button x:Name="btnDismAnalyze" Style="{StaticResource Action}" Content="DISM AnalyzeStore" ToolTip="Analyze the Windows component store (WinSxS): actual size and a 'cleanup recommended: yes/no' verdict. Read-only; a minute or two."/>
              <Button x:Name="btnMemDiag"    Style="{StaticResource Ghost}"  Content="Memory Diagnostic" ToolTip="Open Windows Memory Diagnostic (mdsched) - its own dialog offers to test RAM at the next restart. For random freezes / BSODs; pairs with Crash History."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="REPAIR"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnSfc"        Style="{StaticResource Action}" Content="SFC /scannow" ToolTip="System File Checker: scans and repairs protected system files. Needs admin; 5-15 min."/>
              <Button x:Name="btnDismRestore" Style="{StaticResource Danger}" Content="DISM RestoreHealth" ToolTip="Repairs the component store; may download from Windows Update. Needs admin; 10-30 min (asks for confirmation)."/>
              <Button x:Name="btnDismCleanup" Style="{StaticResource Danger}" Content="Component Cleanup" ToolTip="DISM /StartComponentCleanup: reclaim WinSxS space (often gigabytes on old installs) - the only Microsoft-sanctioned way. No /ResetBase, so update uninstall stays possible. 10-30 min (asks for confirmation)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="RESET"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnTcpReset"   Style="{StaticResource Danger}" Content="Reset TCP/IP" ToolTip="netsh int ip reset - rebuilds the TCP/IP stack. Needs admin and a reboot (asks for confirmation)."/>
              <Button x:Name="btnWinsock"    Style="{StaticResource Danger}" Content="Reset Winsock" ToolTip="netsh winsock reset - clears the Winsock catalog. Needs admin and a reboot (asks for confirmation)."/>
              <Button x:Name="btnRestartTimer" Style="{StaticResource Danger}" Content="Restart in 1 hour" ToolTip="Schedule a restart 60 minutes from now (shutdown /r /t 3600) - a convenient 'reboot after I've left' with a countdown. Asks for confirmation; use Cancel Restart to call it off."/>
              <Button x:Name="btnCancelRestart" Style="{StaticResource Ghost}" Content="Cancel Restart" ToolTip="Cancel a pending scheduled restart (shutdown /a)."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="2" x:Name="repairOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Cleanup -->
        <Grid x:Name="pgCleanup" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="0" Margin="0,0,0,10">
            <CheckBox x:Name="ckUserTemp" Content="User temp (%TEMP%)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWinTemp"  Content="Windows temp (C:\Windows\Temp)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWuCache"  Content="Windows Update cache" Margin="0,3"/>
            <CheckBox x:Name="ckThumbs"   Content="Thumbnail cache" Margin="0,3"/>
            <CheckBox x:Name="ckPrefetch" Content="Prefetch files" Margin="0,3"/>
            <CheckBox x:Name="ckChrome"   Content="Chrome cache" Margin="0,3"/>
            <CheckBox x:Name="ckEdge"     Content="Edge cache" Margin="0,3"/>
            <CheckBox x:Name="ckFirefox"  Content="Firefox cache (all profiles)" Margin="0,3"/>
            <CheckBox x:Name="ckRecycle"  Content="Empty Recycle Bin" Margin="0,3"/>
          </StackPanel>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <Button x:Name="btnCalcSizes" Style="{StaticResource Ghost}"  Content="Calculate Sizes" ToolTip="Measure how much space each ticked category would free. Read-only."/>
            <Button x:Name="btnClean"     Style="{StaticResource Danger}" Content="Clean Selected" ToolTip="Delete the ticked categories and report files removed / MB freed (asks for confirmation)."/>
            <Button x:Name="btnCleanmgr"  Style="{StaticResource Ghost}"  Content="Windows Disk Cleanup" ToolTip="Open the built-in Windows Disk Cleanup tool (cleanmgr)."/>
          </StackPanel>
          <TextBox Grid.Row="2" x:Name="cleanOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Optimize -->
        <Grid x:Name="pgOptimize" Visibility="Collapsed">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="150"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <WrapPanel Grid.Row="0" Margin="0,0,0,10">
            <Button x:Name="btnTriage"   Style="{StaticResource Action}" Content="Run Slowness Triage" ToolTip="Read-only checklist for slow-device tickets: RAM, disk, uptime, pending reboot, startup count, disk health, reclaimable space - each OK / WARN / FAIL."/>
            <Button x:Name="btnQuickOpt" Style="{StaticResource Danger}" Content="Quick Optimize (clean caches)" ToolTip="One-click safe cleanup (temp, WU cache, thumbnails, prefetch, recycle bin) plus DNS flush (asks for confirmation)."/>
            <Button x:Name="btnRestartExplorer" Style="{StaticResource Ghost}" Content="Restart Explorer" ToolTip="Restart Windows Explorer (explorer.exe) - fixes a hung taskbar / shell. Personal only."/>
            <Button x:Name="btnFlushDns2" Style="{StaticResource Ghost}" Content="Flush DNS" ToolTip="Clear the DNS resolver cache (ipconfig /flushdns)."/>
            <Button x:Name="btnWingetList" Style="{StaticResource Action}" Content="Check App Updates" ToolTip="List installed apps with an update available (winget upgrade). Read-only. Outdated apps are the #1 home security gap."/>
            <Button x:Name="btnWingetAll"  Style="{StaticResource Danger}" Content="Update All Apps" ToolTip="winget upgrade --all: update every app winget can update (asks for confirmation). Installers stream into the console; can take a while."/>
            <Button x:Name="btnWsreset"    Style="{StaticResource Ghost}"  Content="Reset Store Cache" ToolTip="wsreset.exe - clears the Microsoft Store cache (fixes a broken Store / stuck app installs). Store opens when done, ~30 s (asks for confirmation)."/>
            <Button x:Name="btnSchTasks"   Style="{StaticResource Ghost}"  Content="Scheduled-Task Autoruns" ToolTip="Non-Microsoft scheduled tasks that are enabled to run - the persistence spot crapware uses that the Startup Manager never shows. Read-only list: name, state, next run. Complements the debloat + startup story."/>
            <Button x:Name="btnDiskAnalyze" Style="{StaticResource Ghost}" Content="Analyze Disk (defrag/TRIM)" ToolTip="Read-only disk analysis: fragmentation level (defrag /A - HDDs still common on home machines) and whether SSD TRIM is enabled. Reports only; defrags nothing."/>
          </WrapPanel>
          <Grid Grid.Row="1" Margin="0,0,0,10">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <TextBlock Grid.Column="0" Style="{StaticResource ToolCap}" Text="CAREFUL" VerticalAlignment="Center"/>
            <WrapPanel Grid.Column="1">
              <Button x:Name="btnPermFix"   Style="{StaticResource Danger}" Content="Fix Permissions" ToolTip="Take ownership and reset NTFS permissions on a folder you own but can't open/delete (common after a reinstall or on an external drive). Prompts for the folder; refuses system locations; asks for confirmation. Needs admin."/>
              <Button x:Name="btnProfileBackup" Style="{StaticResource Danger}" Content="Backup Profile" ToolTip="Mirror your user profile to an external/other-drive folder (robocopy /MIR). WARNING: /MIR makes the destination an exact copy - anything already in it that isn't in your profile is deleted. Prompts for the destination; refuses drive roots and system folders; asks for confirmation."/>
              <Button x:Name="btnFreeWipe"  Style="{StaticResource Danger}" Content="Wipe Free Space" ToolTip="Overwrite the already-deleted files on a drive so they can't be recovered (cipher /w) - privacy before selling or gifting a device. Existing files are untouched. Prompts for the drive; can take a long time; asks for confirmation."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="2" x:Name="optimizeOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10" Margin="0,0,0,14"/>
          <DockPanel Grid.Row="3" Margin="0,0,0,8" LastChildFill="False">
            <TextBlock Text="Startup Manager" DockPanel.Dock="Left" VerticalAlignment="Center"
                       Foreground="{DynamicResource TextPrimary}" FontWeight="SemiBold" FontSize="15"/>
            <TextBox x:Name="startupFilter" DockPanel.Dock="Left" Width="180" Height="28" Margin="14,0,0,0"
                     VerticalContentAlignment="Center" ToolTip="Filter startup entries by name, location or command."/>
            <Button x:Name="btnStartupEnable"  Style="{StaticResource Ghost}"  Content="Enable Selected"  DockPanel.Dock="Right" ToolTip="Re-enable the selected startup entries."/>
            <Button x:Name="btnStartupDisable" Style="{StaticResource Action}" Content="Disable Selected" DockPanel.Dock="Right" ToolTip="Disable the selected startup entries - reversible (Task Manager's mechanism). HKLM entries need admin."/>
            <Button x:Name="btnStartupLoad"    Style="{StaticResource Ghost}"  Content="Load"             DockPanel.Dock="Right" ToolTip="Load all auto-start entries (Run keys and Startup folders)."/>
          </DockPanel>
          <DataGrid Grid.Row="4" x:Name="startupGrid" AutoGenerateColumns="False" SelectionMode="Extended">
            <DataGrid.Columns>
              <DataGridTextColumn Header="Name"     Binding="{Binding Name}"     Width="190"/>
              <DataGridTextColumn Header="Status"   Binding="{Binding Status}"   Width="90"/>
              <DataGridTextColumn Header="Location" Binding="{Binding Location}" Width="140"/>
              <DataGridTextColumn Header="Command"  Binding="{Binding Command}"  Width="*"/>
            </DataGrid.Columns>
          </DataGrid>
        </Grid>

        <!-- Triage -->
        <Grid x:Name="pgTriage" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <Grid Grid.Row="0" Margin="0,0,0,2">
            <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="COLLECT"/>
            <WrapPanel Grid.Row="0" Grid.Column="1">
              <Button x:Name="btnFullTriage" Style="{StaticResource Action}" Content="Run Full Triage"
                      ToolTip="Run every check below in order and print one readable report - the fastest way to understand this PC. Runs in the background."/>
              <Button x:Name="btnSaveTriage" Style="{StaticResource Ghost}" Content="Save to Desktop"
                      ToolTip="Save the current triage output to a timestamped .txt on the Desktop, ready to attach to a support request."/>
            </WrapPanel>
            <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="PERFORMANCE"/>
            <WrapPanel Grid.Row="1" Grid.Column="1">
              <Button x:Name="btnMemPressure" Style="{StaticResource Action}" Content="Memory Pressure"
                      ToolTip="RAM headroom, commit charge, pagefile use and hard-fault rate - the honest 'is this PC short on RAM / paging to disk?' read."/>
              <Button x:Name="btnBootPerf" Style="{StaticResource Action}" Content="Boot Performance"
                      ToolTip="Recent boot times and the exact app / driver / service that slowed the last startup (Diagnostics-Performance log)."/>
            </WrapPanel>
            <TextBlock Grid.Row="2" Grid.Column="0" Style="{StaticResource ToolCap}" Text="STABILITY"/>
            <WrapPanel Grid.Row="2" Grid.Column="1">
              <Button x:Name="btnCrashDetail" Style="{StaticResource Action}" Content="Crash / Bugcheck Detail"
                      ToolTip="BSOD bugcheck codes + unexpected shutdowns, with minidump count - names the crash instead of just noting one happened."/>
              <Button x:Name="btnErrorRollup" Style="{StaticResource Action}" Content="Recurring Errors"
                      ToolTip="Top 10 error/critical event IDs by count over 7 days - which fault repeats most, instead of scrolling raw logs."/>
              <Button x:Name="btnSoftTimeline" Style="{StaticResource Ghost}" Content="Software Timeline"
                      ToolTip="Installs, removals and updates in the last 30 days - 'it broke after X' gets a date to correlate."/>
            </WrapPanel>
            <TextBlock Grid.Row="3" Grid.Column="0" Style="{StaticResource ToolCap}" Text="NETWORK"/>
            <WrapPanel Grid.Row="3" Grid.Column="1">
              <Button x:Name="btnNetConfig" Style="{StaticResource Ghost}" Content="Network Config"
                      ToolTip="hosts-file overrides, WinHTTP proxy and DNS servers - the quiet causes of 'one site won't load' and broken web sign-in."/>
            </WrapPanel>
          </Grid>
          <TextBox Grid.Row="1" x:Name="triageOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        <!-- Report -->
        <Grid x:Name="pgReport" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="0">
            <TextBlock Text="Notes (included in the report and clipboard summary):" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,4"/>
            <TextBox x:Name="txtNotes" Height="64" TextWrapping="Wrap" AcceptsReturn="True"
                     VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
            <Grid Margin="0,0,0,2">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <TextBlock Grid.Row="0" Grid.Column="0" Style="{StaticResource ToolCap}" Text="TICKET"/>
              <WrapPanel Grid.Row="0" Grid.Column="1">
                <Button x:Name="btnCollect"     Style="{StaticResource Action}" Content="Collect Full Diagnostics" ToolTip="Gather the full snapshot: system, disk health, updates, crashes, etc."/>
                <Button x:Name="btnGenReport"   Style="{StaticResource Action}" Content="Generate HTML Report" ToolTip="Build the styled HTML report on the Desktop and open it in the browser."/>
                <Button x:Name="btnCopySummary" Style="{StaticResource Action}" Content="Copy Summary to Clipboard" ToolTip="Copy a plain-text, ticket-ready summary of the collected diagnostics."/>
              </WrapPanel>
              <TextBlock Grid.Row="1" Grid.Column="0" Style="{StaticResource ToolCap}" Text="VERIFY"/>
              <WrapPanel Grid.Row="1" Grid.Column="1">
                <Button x:Name="btnBaseline"    Style="{StaticResource Ghost}"  Content="Capture Baseline" ToolTip="Snapshot disk, RAM, processes, services, temp size and reboot state - for a before/after comparison."/>
                <Button x:Name="btnCompare"     Style="{StaticResource Ghost}"  Content="Compare Now" ToolTip="Compare the current state against the captured baseline - proof the fix worked."/>
              </WrapPanel>
            </Grid>
          </StackPanel>
          <TextBox Grid.Row="1" x:Name="reportOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="{StaticResource ConsoleBg}" Foreground="{StaticResource ConsoleFg}" Padding="10"/>
        </Grid>

        </Grid>
      </Grid>
    </Grid>

    <!-- Status bar -->
    <Border Grid.Row="2" Background="{DynamicResource StatusBg}" Padding="16,6">
      <DockPanel>
        <TextBlock x:Name="statusText" Text="Ready" Foreground="{DynamicResource TextMuted}" FontSize="12" VerticalAlignment="Center"/>
        <TextBlock x:Name="statusRight" DockPanel.Dock="Right" HorizontalAlignment="Right"
                   Foreground="{DynamicResource TextMuted}" FontSize="12" VerticalAlignment="Center"/>
      </DockPanel>
    </Border>
  </Grid>
</Window>
'@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win    = [Windows.Markup.XamlReader]::Load($reader)

# Resolve controls
$ctl = {param($n) $win.FindName($n)}
$pages = @{
    Dashboard = & $ctl "pgDashboard"; Network = & $ctl "pgNetwork"; Health = & $ctl "pgHealth"
    Services  = & $ctl "pgServices";  Apps    = & $ctl "pgApps";    Logs   = & $ctl "pgLogs"
    Repair    = & $ctl "pgRepair";    Cleanup = & $ctl "pgCleanup"; Report = & $ctl "pgReport"
    Optimize  = & $ctl "pgOptimize";  Printers = & $ctl "pgPrinters"; Triage = & $ctl "pgTriage"
}

# ------ grid detail: full-text hover tooltips + hidden helper columns ----------
# Grid cells are single-line for scannability, so long/multi-line values get
# clipped. Enable-GridDetail gives every row a wrapped tooltip with the full
# text of all its fields (plus the original multi-line message via a hidden
# "_Full" property), and keeps any "_"-prefixed helper columns out of the grid.
function Enable-GridDetail ($grid) {
    $grid.add_AutoGeneratingColumn({ param($s,$e)
        if ($e.PropertyName -like '_*') { $e.Cancel = $true }
    })
    $grid.add_LoadingRow({ param($s,$e)
        try {
            $it = $e.Row.Item
            if (-not $it) { return }
            $full  = $it.PSObject.Properties['_Full']
            $lines = @()
            foreach ($p in $it.PSObject.Properties) {
                if ($p.Name -like '_*') { continue }
                if ($full -and $p.Name -in @('Message','Info','Detail')) { continue }  # shown in full below
                $lines += ("{0}: {1}" -f $p.Name, $p.Value)
            }
            $text = $lines -join "`r`n"
            if ($full -and $full.Value) { $text = ($text + "`r`n`r`n" + [string]$full.Value).Trim() }
            if ([string]::IsNullOrWhiteSpace($text)) { $e.Row.ToolTip = $null; return }
            $tb = New-Object System.Windows.Controls.TextBlock
            $tb.Text = $text; $tb.TextWrapping = 'Wrap'; $tb.MaxWidth = 620
            $e.Row.ToolTip = $tb
        } catch {}
    })
}
foreach ($gn in 'healthGrid','svcGrid','appsGrid','printerGrid','logGrid','startupGrid') {
    $g = & $ctl $gn; if ($g) { Enable-GridDetail $g }
}

# ------ UI helpers ------------------------------------------------------------

function Set-Status ($text) { (& $ctl "statusText").Text = $text }

$script:navMap = @{
    Dashboard=(& $ctl "navDashboard"); Network=(& $ctl "navNetwork"); Health=(& $ctl "navHealth")
    Services=(& $ctl "navServices"); Apps=(& $ctl "navApps"); Printers=(& $ctl "navPrinters")
    Logs=(& $ctl "navLogs"); Repair=(& $ctl "navRepair"); Cleanup=(& $ctl "navCleanup")
    Optimize=(& $ctl "navOptimize"); Report=(& $ctl "navReport"); Triage=(& $ctl "navTriage")
}
$script:titleMap = @{
    Dashboard='Dashboard'; Network='Network'; Health='System Health'; Services='Services'
    Apps='Apps'; Printers='Printers'; Logs='Logs and Events'; Repair='System Repair'
    Cleanup='Disk Cleanup'; Optimize='Optimize'; Report='Report'; Triage='Triage'
}
$script:currentPage = 'Dashboard'

function Show-Page ($name) {
    $script:currentPage = $name
    foreach ($k in $pages.Keys) {
        $pages[$k].Visibility = if ($k -eq $name) { "Visible" } else { "Collapsed" }
    }
    foreach ($k in $script:navMap.Keys) {
        $script:navMap[$k].Style = if ($k -eq $name) { $win.Resources["NavActive"] } else { $win.Resources["Nav"] }
    }
    (& $ctl "pageTitle").Text = $script:titleMap[$name]
}

function Add-StatCard ($title, $value, $subtitle, $pct, $level) {
    $border = New-Object System.Windows.Controls.Border
    $border.Background = $script:T.CardBg; $border.BorderBrush = $script:T.CardBorder; $border.BorderThickness = 1
    $border.CornerRadius = 12; $border.Width = 234; $border.Height = 106
    $border.Margin = "0,0,14,14"; $border.Padding = "16,13"
    $sp = New-Object System.Windows.Controls.StackPanel

    $t1 = New-Object System.Windows.Controls.TextBlock
    $t1.Text = ([string]$title).ToUpper(); $t1.FontSize = 10.5; $t1.Foreground = $script:T.TextMuted; $t1.FontFamily = "Segoe UI"
    $sp.Children.Add($t1) | Out-Null

    $t2 = New-Object System.Windows.Controls.TextBlock
    $t2.Text = [string]$value; $t2.FontSize = 21; $t2.FontWeight = "Medium"; $t2.Foreground = $script:T.TextPrimary
    $t2.Margin = "0,5,0,0"; $t2.TextTrimming = "CharacterEllipsis"
    $sp.Children.Add($t2) | Out-Null

    if ($subtitle) {
        $t3 = New-Object System.Windows.Controls.TextBlock
        $t3.Text = [string]$subtitle; $t3.FontSize = 12; $t3.Foreground = $script:T.TextMuted; $t3.Margin = "0,2,0,0"
        $t3.TextTrimming = "CharacterEllipsis"
        $sp.Children.Add($t3) | Out-Null
    }

    if ($null -ne $pct) {
        $p = [math]::Max(0, [math]::Min(100, [double]$pct))
        $track = New-Object System.Windows.Controls.Border
        $track.Background = $script:T.TrackBg; $track.CornerRadius = 3; $track.Height = 5; $track.Margin = "0,11,0,0"
        $grid = New-Object System.Windows.Controls.Grid
        $c1 = New-Object System.Windows.Controls.ColumnDefinition
        $c2 = New-Object System.Windows.Controls.ColumnDefinition
        $c1.Width = New-Object System.Windows.GridLength($p,       ([System.Windows.GridUnitType]::Star))
        $c2.Width = New-Object System.Windows.GridLength((100 - $p),([System.Windows.GridUnitType]::Star))
        $grid.ColumnDefinitions.Add($c1); $grid.ColumnDefinitions.Add($c2)
        $fill = New-Object System.Windows.Controls.Border
        $fill.Background = (Get-LevelColor $level); $fill.CornerRadius = 3
        [System.Windows.Controls.Grid]::SetColumn($fill, 0)
        $grid.Children.Add($fill) | Out-Null
        $track.Child = $grid
        $sp.Children.Add($track) | Out-Null
    }

    $border.Child = $sp
    (& $ctl "dashCards").Children.Add($border) | Out-Null
}

# One dashboard's worth of tile data in a single call - the shape the v1.13
# auto-refresh poll marshals back (mirrors Enterprise's ent-data function).
function Get-DashboardSnapshot {
    @{
        System        = Get-SystemSummary
        DiskC         = (Get-DiskInfo | Where-Object Drive -eq 'C' | Select-Object -First 1)
        Battery       = Get-BatteryInfo
        PendingReboot = Get-PendingReboot
    }
}

# One renderer for both data paths (v1.13): the synchronous nav-click refresh
# and the background auto-refresh poll both hand their snapshot here.
function Update-DashboardTiles ($snap) {
    $s = $snap.System; $disk = $snap.DiskC; $bat = $snap.Battery
    (& $ctl "dashCards").Children.Clear()
    Add-StatCard "Hostname"         $s.Hostname                       $s.Model  $null $null
    Add-StatCard "Operating System" (($s.OS -split '\(')[0].Trim())   $s.BIOS   $null $null
    Add-StatCard "CPU"              $s.Cores  (($s.CPU -replace '\(R\)|\(TM\)','').Trim()) $null $null
    Add-StatCard "RAM Used"  "$($s.RamPct)%"  "$($s.RamUsed) / $($s.RamTotal) GB"  $s.RamPct (Get-MetricLevel $s.RamPct 'ram')
    if ($disk) {
        Add-StatCard "Disk C:" "$($disk.'Used%')%" "$($disk.'Free(GB)') GB free" $disk.'Used%' (Get-MetricLevel $disk.'Used%' 'diskUsed')
    }
    if ($bat) {
        if ($bat.Health) {
            Add-StatCard "Battery Health" "$($bat.Health)%" "$($bat.Charge)% charge - $($bat.Status)" $bat.Health (Get-MetricLevel $bat.Health 'batHealth')
        } else {
            Add-StatCard "Battery" "$($bat.Charge)%" $bat.Status $bat.Charge (Get-MetricLevel $bat.Charge 'batCharge')
        }
    }
    Add-StatCard "Uptime"       $s.Uptime  "since $($s.LastBoot)"  $null $null
    Add-StatCard "Admin Rights" $(if ($s.IsAdmin){"Yes"}else{"No"})  ""  $null $null
    Update-SideDot $snap.PendingReboot
    (& $ctl "dashUpdated").Text = "updated $(Get-Date -Format 'HH:mm:ss')"
}

function Refresh-Dashboard {
    Set-Status "Loading dashboard..."
    Update-DashboardTiles (Get-DashboardSnapshot)
    Set-Status "Ready"
}

# Sidebar dot = tiny health beacon (the rail is always dark, so it uses the
# static Ok/Warn XAML brushes): green = all clear, amber = a reboot is pending.
# Refreshed with the dashboard; a static always-green dot said nothing.
# Takes the poll's snapshot when given one; falls back to a live read.
function Update-SideDot ($pr = $null) {
    $dot = & $ctl "sideDot"
    if (-not $dot) { return }
    if (-not $pr) { $pr = Get-PendingReboot }
    if ($pr.Pending) { $dot.Fill = $win.Resources['Warn']; $dot.ToolTip = "Reboot pending: $($pr.Reasons -join ', ')" }
    else             { $dot.Fill = $win.Resources['Ok'];   $dot.ToolTip = "No reboot pending" }
}

# ------ key-value cards + pills (info panels) ---------------------------------

function New-Pill ($text, $level) {
    $c = Get-PillColors $level
    $b = New-Object System.Windows.Controls.Border
    $b.Background = $c[0]; $b.CornerRadius = 9; $b.Padding = "10,2,10,3"; $b.HorizontalAlignment = "Right"
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = "$text"; $tb.Foreground = $c[1]; $tb.FontSize = 12; $tb.FontFamily = "Segoe UI"
    $b.Child = $tb; $b
}

function New-KvCard ($title) {
    $card = New-Object System.Windows.Controls.Border
    $card.Background = $script:T.CardBg; $card.BorderBrush = $script:T.CardBorder; $card.BorderThickness = 1
    $card.CornerRadius = 12; $card.Padding = "18,6,18,10"; $card.Margin = "0,0,0,14"
    $sp = New-Object System.Windows.Controls.StackPanel
    if ($title) {
        $h = New-Object System.Windows.Controls.TextBlock
        $h.Text = "$title"; $h.FontSize = 13; $h.FontWeight = "Medium"; $h.Foreground = $script:T.TextPrimary
        $h.FontFamily = "Segoe UI"; $h.Margin = "0,8,0,4"
        $sp.Children.Add($h) | Out-Null
    }
    $card.Child = $sp
    [PSCustomObject]@{ Card = $card; Stack = $sp }
}

function Add-KvRow ($stack, $key, $value, $level) {
    $wrap = New-Object System.Windows.Controls.Border
    $wrap.BorderBrush = $script:T.Divider; $wrap.BorderThickness = "0,0,0,0.5"; $wrap.Padding = "0,9,0,9"
    $row = New-Object System.Windows.Controls.DockPanel; $row.LastChildFill = $true
    $k = New-Object System.Windows.Controls.TextBlock
    $k.Text = "$key"; $k.Foreground = $script:T.TextMuted; $k.FontSize = 13; $k.FontFamily = "Segoe UI"; $k.VerticalAlignment = "Center"
    [System.Windows.Controls.DockPanel]::SetDock($k, "Left")
    $row.Children.Add($k) | Out-Null
    if ($level) {
        $row.Children.Add((New-Pill $value $level)) | Out-Null
    } else {
        $v = New-Object System.Windows.Controls.TextBlock
        $v.Text = "$value"; $v.Foreground = $script:T.TextPrimary; $v.FontSize = 13; $v.FontFamily = "Segoe UI"
        $v.HorizontalAlignment = "Right"; $v.TextAlignment = "Right"; $v.TextWrapping = "Wrap"
        $row.Children.Add($v) | Out-Null
    }
    $wrap.Child = $row
    $stack.Children.Add($wrap) | Out-Null
}

function Show-KvCards ($scrollName, $hostName, $textName, $gridName, $cards) {
    (& $ctl $textName).Visibility = "Collapsed"
    (& $ctl $gridName).Visibility = "Collapsed"
    $h = & $ctl $hostName; $h.Children.Clear()
    foreach ($c in $cards) { $h.Children.Add($c) | Out-Null }
    (& $ctl $scrollName).Visibility = "Visible"
}

# Append one line of streamed job output to the job box. Consecutive progress
# lines that differ only in numbers / bar fill (sfc "Verification 12% complete.",
# DISM "[=== 10.0% ===]") overwrite the previous one in place instead of stacking;
# runs of blank lines collapse to one.
function Add-JobLine {
    param([string]$Text)
    $line = "$Text".TrimEnd()
    if ($line -match '\d\s*%') {
        $key = ($line -replace '[\s=\d.,]+', '#')
        if ($key -eq $script:jobProgKey -and $script:jobProgPos -ge 0) {
            $script:jobBox.Text = $script:jobBox.Text.Substring(0, $script:jobProgPos)
        } else {
            $script:jobProgPos = $script:jobBox.Text.Length
        }
        $script:jobProgKey = $key
    } else {
        $script:jobProgKey = $null; $script:jobProgPos = -1
        if ($line -eq '' -and $script:jobLastBlank) { return }
    }
    $script:jobLastBlank = ($line -eq '')
    $script:jobBox.AppendText($line + "`r`n")
}

# Async runner for long ops (keeps UI responsive)
function Invoke-LongOp {
    param([string]$Command, $OutBox, [string]$Label)
    if ($script:jobPs) { Set-Status "A task is already running..."; return }
    $OutBox.AppendText("`r`n=== $Label ===`r`n")
    Set-Status "Running: $Label ..."
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $ps.AddScript($Command) | Out-Null
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:jobOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $script:jobIdx = 0; $script:jobBox = $OutBox; $script:jobLabel = $Label
    $script:jobProgKey = $null; $script:jobProgPos = -1; $script:jobLastBlank = $false
    $script:jobPs = $ps; $script:jobRs = $rs
    $script:jobHandle = $ps.BeginInvoke($inp, $script:jobOut)
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(350)
    $t.Add_Tick({
        while ($script:jobIdx -lt $script:jobOut.Count) {
            $line = $script:jobOut[$script:jobIdx]
            if ($null -ne $line) { Add-JobLine $line.ToString() }
            $script:jobIdx++
        }
        $script:jobBox.ScrollToEnd()
        if ($script:jobHandle.IsCompleted) {
            $script:jobTimer.Stop()
            $jobErr = $null
            try { $script:jobPs.EndInvoke($script:jobHandle) } catch { $jobErr = $_.Exception.Message }
            # Surface anything the background command wrote to its error stream (native
            # stderr / cmdlet terminating errors) so a failed op never shows a bare "complete".
            if ($script:jobPs.Streams.Error.Count) {
                foreach ($e in $script:jobPs.Streams.Error) { Add-JobLine "ERROR: $($e.ToString())" }
            }
            if ($jobErr) { Add-JobLine "ERROR: $jobErr" }
            $script:jobPs.Dispose(); $script:jobRs.Close()
            $script:jobPs = $null
            $script:jobBox.AppendText("=== $($script:jobLabel) complete ===`r`n`r`n")
            Set-Status "Ready"
        }
    })
    $script:jobTimer = $t; $t.Start()
}

# Async runner for reads that return OBJECTS (Invoke-LongOp streams text).
# The script string must be self-contained - the runspace has none of this
# monolith's functions. Timer tick reads only script-scope state (PS scriptblocks
# are not lexical closures - the v5.5.1 lesson).
function Invoke-AsyncGrid {
    param([string]$Script, $Button, [string]$Label, [scriptblock]$OnResult)
    if ($script:agPs) { Set-Status "Another background read is running - please wait..."; return }
    Set-Status "Loading: $Label ..."
    if ($Button) { $Button.IsEnabled = $false }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $ps.AddScript($Script) | Out-Null
    $script:agPs = $ps; $script:agRs = $rs; $script:agBtn = $Button
    $script:agCb = $OnResult; $script:agLabel = $Label
    $script:agHandle = $ps.BeginInvoke()
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(250)
    $t.Add_Tick({
        if (-not $script:agHandle.IsCompleted) { return }
        $script:agTimer.Stop()
        $result = $null; $err = $null
        try { $result = $script:agPs.EndInvoke($script:agHandle) } catch { $err = $_.Exception.Message }
        if (-not $err -and $script:agPs.Streams.Error.Count) { $err = $script:agPs.Streams.Error[0].ToString() }
        $script:agPs.Dispose(); $script:agRs.Close(); $script:agPs = $null
        if ($script:agBtn) { $script:agBtn.IsEnabled = $true }
        if ($err) { Set-Status "Error loading $($script:agLabel): $err" }
        else { & $script:agCb $result; Set-Status "Ready" }
    })
    $script:agTimer = $t; $t.Start()
}

# ------ wire: navigation ------------------------------------------------------

(& $ctl "navDashboard").Add_Click({ Show-Page "Dashboard"; Refresh-Dashboard })
(& $ctl "navNetwork").Add_Click({ Show-Page "Network" })
(& $ctl "navHealth").Add_Click({ Show-Page "Health" })
(& $ctl "navServices").Add_Click({ Show-Page "Services" })
(& $ctl "navApps").Add_Click({ Show-Page "Apps" })
(& $ctl "navPrinters").Add_Click({ Show-Page "Printers"; Update-SpoolerStatus })
(& $ctl "navLogs").Add_Click({ Show-Page "Logs" })
(& $ctl "navRepair").Add_Click({
    Show-Page "Repair"
    $w = & $ctl "repairAdminWarn"
    if (Test-IsAdmin) { $w.Text = "Running as Administrator - repair operations available."; $w.Foreground = $script:T.PillOkFg }
    else { $w.Text = "NOT running as Administrator - SFC/DISM and resets will fail. Relaunch elevated."; $w.Foreground = $script:T.PillCritFg }
})
(& $ctl "navCleanup").Add_Click({ Show-Page "Cleanup" })
(& $ctl "navOptimize").Add_Click({ Show-Page "Optimize" })
(& $ctl "navTriage").Add_Click({ Show-Page "Triage" })
(& $ctl "navReport").Add_Click({ Show-Page "Report" })

# ------ wire: triage ----------------------------------------------------------
# The triage reads live in itmt-triage.ps1. Invoke-AsyncGrid runs a self-contained
# script in a background runspace (no monolith functions available), so the script
# dot-sources the triage file by absolute path, then calls the read - which returns
# a text block the callback prints into triageOut.
$script:TriagePath = Join-Path $PSScriptRoot 'itmt-triage.ps1'
function Run-Triage ($fn, $label, $btn) {
    $s = ". '$script:TriagePath'`r`n$fn"
    Invoke-AsyncGrid -Script $s -Button $btn -Label $label -OnResult {
        param($result); (& $ctl "triageOut").Text = ($result -join "`r`n")
    }
}
(& $ctl "btnFullTriage").Add_Click({ (& $ctl "triageOut").Text = "Running full triage (memory, boot, software, errors, crashes, network)...`r`nThis takes a few seconds."; Run-Triage 'Get-FullTriageText' 'full triage' (& $ctl "btnFullTriage") })
(& $ctl "btnMemPressure").Add_Click({ Run-Triage 'Get-MemoryPressureText' 'memory pressure' (& $ctl "btnMemPressure") })
(& $ctl "btnBootPerf").Add_Click({ Run-Triage 'Get-BootPerformanceText' 'boot performance' (& $ctl "btnBootPerf") })
(& $ctl "btnCrashDetail").Add_Click({ Run-Triage 'Get-BsodDetailText' 'crash detail' (& $ctl "btnCrashDetail") })
(& $ctl "btnErrorRollup").Add_Click({ Run-Triage 'Get-ErrorRollupText' 'recurring errors' (& $ctl "btnErrorRollup") })
(& $ctl "btnSoftTimeline").Add_Click({ Run-Triage 'Get-SoftwareTimelineText' 'software timeline' (& $ctl "btnSoftTimeline") })
(& $ctl "btnNetConfig").Add_Click({ Run-Triage 'Get-NetworkConfigText' 'network config' (& $ctl "btnNetConfig") })
(& $ctl "btnSaveTriage").Add_Click({
    $t = (& $ctl "triageOut").Text
    if ([string]::IsNullOrWhiteSpace($t)) { Set-Status "Run a triage check first - nothing to save"; return }
    $f = "$(Get-ItmtDesktop)\ITMT_Triage_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    Set-Content -Path $f -Value $t -Encoding UTF8
    Start-Process notepad.exe $f
    Set-Status "Triage saved to $f"
})

# ------ wire: network ---------------------------------------------------------

(& $ctl "btnPing").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "ping -n 4 $t" -OutBox $o -Label "Ping $t"
})
(& $ctl "btnTrace").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "tracert $t" -OutBox $o -Label "Traceroute $t"
})
(& $ctl "btnDns").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    $o.AppendText("`r`n=== DNS Lookup $t ===`r`n")
    try { (Resolve-DnsName -Name $t -ErrorAction Stop | Out-String) | ForEach-Object { $o.AppendText($_) } }
    catch { $o.AppendText("No result: $($_.Exception.Message)`r`n") }
    $o.ScrollToEnd()
})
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
(& $ctl "btnPathping").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    Invoke-LongOp -Command "pathping $t" -OutBox $o -Label "Pathping $t"
})
(& $ctl "btnPortTest").Add_Click({
    $t = (& $ctl "netTarget").Text.Trim(); $o = & $ctl "netOut"
    if (-not (Test-NetTarget $t)) { Set-Status "Invalid target - use a host name or IP (letters, digits, . : -)"; return }
    $p = ConvertTo-PortNumber (& $ctl "netPort").Text
    if ($null -eq $p) { Set-Status "Port must be a whole number 1-65535"; return }
    # $t is Test-NetTarget-validated and $p is a validated integer - no free text reaches the command.
    Invoke-LongOp -Command "Test-NetConnection -ComputerName $t -Port $p -WarningAction SilentlyContinue | Format-List ComputerName, RemoteAddress, RemotePort, PingSucceeded, TcpTestSucceeded | Out-String" `
        -OutBox $o -Label "Port test $t port $p"
})
(& $ctl "btnArp").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== ARP cache ===`r`n"); $o.AppendText((arp -a | Out-String)); $o.ScrollToEnd()
})
(& $ctl "btnRoute").Add_Click({
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Routing table ===`r`n"); $o.AppendText((route print | Out-String)); $o.ScrollToEnd()
})
(& $ctl "btnWifiPw").Add_Click({
    Set-Status "Reading saved WiFi profiles..."
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Saved WiFi Networks ===`r`n")
    $wifi = @(Get-WifiPasswords)
    if (-not $wifi.Count) { $o.AppendText("No saved wireless profiles (or no WiFi adapter).`r`n") }
    else { $o.AppendText(($wifi | Format-Table SSID, Security, Password -AutoSize | Out-String)) }
    $o.ScrollToEnd()
    Set-Status "WiFi profiles: $($wifi.Count)"
})
(& $ctl "btnWifiReport").Add_Click({
    # netsh writes wlan-report-latest.html to ProgramData; copy it to the Desktop
    # (timestamped) and open it. Needs admin - unelevated, netsh prints its own error.
    $dest = "$(Get-ItmtDesktop)\wlan-report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Invoke-LongOp -Command "netsh wlan show wlanreport; `$src = 'C:\ProgramData\Microsoft\Windows\WlanReport\wlan-report-latest.html'; if (Test-Path `$src) { Copy-Item `$src `"$dest`" -Force; 'Report copied to: $dest'; Start-Process `"$dest`" } else { 'wlan-report-latest.html not found - see the netsh output above (needs admin, or no WLAN adapter).' }" -OutBox (& $ctl "netOut") -Label "Wi-Fi report"
})
(& $ctl "btnMapped").Add_Click({
    $o = & $ctl "netOut"
    $m = @(Get-SmbMapping -ErrorAction SilentlyContinue | Select-Object Status, LocalPath, RemotePath)
    if ($m.Count) { $o.Text = "MAPPED DRIVES`r`n" + ($m | Format-Table -AutoSize | Out-String).TrimEnd() + "`r`n" }
    else { $o.Text = "No mapped network drives (Get-SmbMapping returned nothing)." }
})
(& $ctl "btnTimeSync").Add_Click({
    Set-Status "Querying Windows Time..."
    (& $ctl "netOut").Text = "TIME SYNC (w32tm /query /status)`r`n`r`n" + (w32tm /query /status 2>&1 | Out-String).Trim()
    Set-Status "Ready"
})
(& $ctl "btnShareTest").Add_Click({
    $unc = (& $ctl "shareUnc").Text.Trim()
    if (-not (Test-UncPath $unc)) { Set-Status "Enter a UNC path like \\server\share (letters, digits, dots, dashes, spaces)"; return }
    # Ladder runs in the background runspace - a dead server can hang the SMB
    # probes for many seconds and must never block the UI thread. $unc is safe to
    # embed in the single-quoted literal below: Test-UncPath whitelists
    # [A-Za-z0-9._$&() -] only - no quotes, backticks or newlines get through.
    $cmd = @"
`$unc = '$unc'
`$server = ((`$unc -replace '^\\\\','') -split '\\')[0]
`$ip = `$null
try { `$ip = ([System.Net.Dns]::GetHostAddresses(`$server) | Select-Object -First 1).IPAddressToString } catch {}
'[1] DNS resolve : {0,-26} {1}' -f `$server, `$(if (`$ip) { "PASS (`$ip)" } else { 'FAIL (name does not resolve)' })
`$tcp = `$false
if (`$ip) { `$tcp = [bool](Test-NetConnection -ComputerName `$server -Port 445 -WarningAction SilentlyContinue -ErrorAction SilentlyContinue).TcpTestSucceeded }
'[2] SMB TCP 445 : {0,-26} {1}' -f `$server, `$(if (`$tcp) { 'PASS' } else { 'FAIL (port blocked or host down)' })
`$ok = `$false
if (`$tcp) { `$ok = Test-Path -LiteralPath `$unc -ErrorAction SilentlyContinue }
'[3] Share access: {0,-26} {1}' -f `$unc, `$(if (`$ok) { 'PASS (reachable as this user)' } else { 'FAIL (no access, or path not found)' })
"@
    Invoke-LongOp -Command $cmd -OutBox (& $ctl "netOut") -Label "Share test $unc"
})
(& $ctl "btnPublicIP").Add_Click({
    Set-Status "Looking up public IP..."
    $o = & $ctl "netOut"
    $o.AppendText("`r`n=== Public IP ===`r`n")
    $ip = Get-PublicIP
    if ($ip) { $o.AppendText("Your public IP address: $ip`r`n") }
    else { $o.AppendText("Could not reach a public-IP service (no internet?).`r`n") }
    $o.ScrollToEnd()
    Set-Status "Ready"
})
(& $ctl "btnSpeed").Add_Click({
    $o = & $ctl "netOut"
    if (Get-Command fast -ErrorAction SilentlyContinue) {
        Invoke-LongOp -Command "fast" -OutBox $o -Label "Speed Test (fast.com)"
    } else {
        $o.AppendText("`r`n=== Speed Test ===`r`nfast-cli not installed. Install with:  npm install -g fast-cli`r`nOr use https://fast.com in a browser.`r`n")
        $o.ScrollToEnd()
    }
})

# ------ wire: health ----------------------------------------------------------

function Show-HealthText ($text) {
    (& $ctl "healthGrid").Visibility = "Collapsed"; (& $ctl "healthKvScroll").Visibility = "Collapsed"
    $b = & $ctl "healthOut"; $b.Visibility = "Visible"; $b.Text = $text
}
function Show-HealthGrid ($data) {
    (& $ctl "healthOut").Visibility = "Collapsed"; (& $ctl "healthKvScroll").Visibility = "Collapsed"
    (& $ctl "healthGrid").Visibility = "Visible"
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
function Show-HealthKv ($cards) { Show-KvCards "healthKvScroll" "healthKv" "healthOut" "healthGrid" $cards }

(& $ctl "btnBattery").Add_Click({
    $b = Get-BatteryInfo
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
})
(& $ctl "btnHardware").Add_Click({
    $s = Get-SystemSummary
    $c = New-KvCard "Hardware"
    Add-KvRow $c.Stack "Hostname"         $s.Hostname $null
    Add-KvRow $c.Stack "Model"            $s.Model    $null
    Add-KvRow $c.Stack "Operating system" $s.OS       $null
    Add-KvRow $c.Stack "BIOS"             $s.BIOS     $null
    Add-KvRow $c.Stack "CPU"              $s.CPU      $null
    Add-KvRow $c.Stack "Cores"            $s.Cores    $null
    Add-KvRow $c.Stack "RAM"              "$($s.RamTotal) GB" $null
    Add-KvRow $c.Stack "Domain"           $s.Domain   $null
    Add-KvRow $c.Stack "Uptime"           $s.Uptime   $null
    Add-KvRow $c.Stack "Admin rights"     $(if($s.IsAdmin){"Yes"}else{"No"}) $(if($s.IsAdmin){'ok'}else{'mut'})
    Show-HealthKv @($c.Card)
})
(& $ctl "btnGpu").Add_Click({
    Show-HealthGrid (Get-GpuInfo)
})
(& $ctl "btnPowerPlan").Add_Click({
    $plans = @(Get-PowerPlans)
    $active = $plans | Where-Object IsActive | Select-Object -First 1
    $c = New-KvCard "Power Plans"
    Add-KvRow $c.Stack "Active plan" $(if($active){$active.ElementName}else{'unknown'}) 'ok'
    foreach ($p in $plans) {
        if (-not $p.IsActive) { Add-KvRow $c.Stack $p.ElementName "available" 'mut' }
    }
    Add-KvRow $c.Stack "Set plan" "use the buttons below" $null
    $cards = @($c.Card)
    $set = New-KvCard "Quick Switch"
    Add-KvRow $set.Stack "Tip" "High Performance speeds up; Power Saver extends battery." $null
    $cards += $set.Card
    Show-HealthKv $cards
    Set-Status "Active power plan: $(if($active){$active.ElementName}else{'unknown'})"
})
(& $ctl "btnEnvVars").Add_Click({
    $vars = [System.Environment]::GetEnvironmentVariables().GetEnumerator() |
        Select-Object @{N="Variable";E={$_.Key}}, @{N="Value";E={$_.Value}} | Sort-Object Variable
    Show-HealthGrid $vars
})
(& $ctl "btnTopProc").Add_Click({
    # Two-point CPU sample - real CPU % (Task Manager math), not cumulative CPU
    # seconds. Mirrors Get-TopProcessSample in itmt-ent-data.ps1; inlined because
    # the Invoke-AsyncGrid runspace cannot dot-source this monolith.
    $sample = @'
$cores = [Environment]::ProcessorCount
$s1 = @{}
foreach ($p in Get-Process) { try { $s1[$p.Id] = $p.TotalProcessorTime.TotalMilliseconds } catch {} }
$sw = [System.Diagnostics.Stopwatch]::StartNew()
Start-Sleep -Milliseconds 3000
$elapsed = $sw.Elapsed.TotalMilliseconds
$rows = foreach ($p in Get-Process) {
    $cpu = $null
    try {
        if ($s1.ContainsKey($p.Id)) {
            $cpu = [math]::Max(0, [math]::Round((($p.TotalProcessorTime.TotalMilliseconds - $s1[$p.Id]) / ($elapsed * $cores)) * 100, 1))
        }
    } catch {}
    [PSCustomObject]@{
        'CPU %'   = $cpu
        'RAM(MB)' = [math]::Round($p.WorkingSet64/1MB,1)
        Id        = $p.Id
        Name      = $p.ProcessName
    }
}
@($rows | Sort-Object @{Expression={ if ($null -eq $_.'CPU %') { -1.0 } else { [double]$_.'CPU %' } }; Descending=$true},
                      @{Expression={ [double]$_.'RAM(MB)' }; Descending=$true} |
    Select-Object -First 30)
'@
    Invoke-AsyncGrid -Script $sample -Button (& $ctl "btnTopProc") -Label "top processes (3 s CPU sample)" -OnResult {
        param($result)
        Show-HealthGrid @($result)
    }
})
(& $ctl "btnSoftware").Add_Click({
    $sw = @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
    ) | Where-Object { $_.DisplayName } | Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName -Unique
    Show-HealthGrid $sw
})
(& $ctl "btnDiskHealth").Add_Click({
    Set-Status "Reading disk health..."
    $d = Get-DiskHealth
    Show-HealthGrid $d
    Set-Status "Ready"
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
(& $ctl "btnDefender").Add_Click({
    Set-Status "Reading AV posture..."
    $d = Get-DefenderStatus
    if (-not $d) { Show-HealthText "No AV status readable (Defender module and SecurityCenter2 both unavailable)."; Set-Status "Ready"; return }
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
    Show-HealthKv @($c.Card)
    Set-Status "Ready"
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
})
(& $ctl "btnDiskWear").Add_Click({
    Set-Status "Reading disk reliability counters..."
    $rows = @()
    foreach ($pd in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)) {
        $c = $pd | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        $rows += [PSCustomObject]@{
            Disk            = $pd.FriendlyName
            Media           = "$($pd.MediaType)"
            'Wear %'        = $(if ($null -ne $c.Wear) { $c.Wear } else { 'n/a' })
            'Temp C'        = $(if ($c.Temperature) { $c.Temperature } else { 'n/a' })
            'Max Temp C'    = $(if ($c.TemperatureMax) { $c.TemperatureMax } else { 'n/a' })
            'Power-on hrs'  = $(if ($c.PowerOnHours) { $c.PowerOnHours } else { 'n/a' })
            'Read errors'   = $(if ($null -ne $c.ReadErrorsTotal) { $c.ReadErrorsTotal } else { 'n/a' })
            'Write errors'  = $(if ($null -ne $c.WriteErrorsTotal) { $c.WriteErrorsTotal } else { 'n/a' })
        }
    }
    if ($rows.Count) { Show-HealthGrid $rows }
    else { Show-HealthText "No physical disks readable - reliability counters need Administrator rights." }
    Set-Status "Ready"
})
(& $ctl "btnFirewall").Add_Click({
    $profiles = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue)
    if (-not $profiles.Count) { Show-HealthText "Could not read firewall profiles (Get-NetFirewallProfile returned nothing)."; return }
    $c = New-KvCard "Windows Firewall"
    foreach ($p in $profiles) {
        $on = "$($p.Enabled)" -eq 'True'
        Add-KvRow $c.Stack "$($p.Name) profile" $(if ($on) { "On" } else { "OFF" }) $(if ($on) { 'ok' } else { 'crit' })
    }
    Add-KvRow $c.Stack "Healthy default" "all three profiles On" $null
    Show-HealthKv @($c.Card)
})
(& $ctl "btnBatReport").Add_Click({
    if (-not (Get-BatteryInfo)) { Show-HealthText "No battery detected (desktop or VM) - report skipped."; return }
    Set-Status "Generating battery report..."
    $f = "$(Get-ItmtDesktop)\ITMT_BatteryReport_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    $out = (powercfg /batteryreport /output "$f" 2>&1 | Out-String).Trim()
    if (Test-Path $f) { Start-Process $f; Show-HealthText "Battery report saved and opened:`r`n$f`r`n`r`n$out" }
    else { Show-HealthText "powercfg /batteryreport failed:`r`n$out" }
    Set-Status "Ready"
})
# Benchmark & power (v1.14). winsat streams text; energy/sleepstudy write HTML to
# a path (like batteryreport/wlanreport) - copied to the Desktop and opened.
(& $ctl "btnBenchDisk").Add_Click({
    Invoke-LongOp -Command 'winsat disk' -OutBox (& $ctl "healthOut") -Label 'Disk benchmark (winsat disk)'
})
(& $ctl "btnBenchMem").Add_Click({
    Invoke-LongOp -Command 'winsat mem' -OutBox (& $ctl "healthOut") -Label 'Memory benchmark (winsat mem)'
})
(& $ctl "btnEnergyReport").Add_Click({
    Set-Status "Running energy trace (~70 s)..."
    $f = "$(Get-ItmtDesktop)\ITMT_EnergyReport_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Invoke-LongOp -Command "powercfg /energy /output `"$f`" /duration 60; if (Test-Path `"$f`") { Start-Process `"$f`"; 'Energy report saved and opened:`r`n$f' } else { 'powercfg /energy produced no file - needs an elevated session.' }" `
        -OutBox (& $ctl "healthOut") -Label 'Energy report (powercfg /energy)'
})
(& $ctl "btnSleepStudy").Add_Click({
    Set-Status "Generating sleep study..."
    $f = "$(Get-ItmtDesktop)\ITMT_SleepStudy_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    Invoke-LongOp -Command "powercfg /sleepstudy /output `"$f`"; if (Test-Path `"$f`") { Start-Process `"$f`"; 'Sleep study saved and opened:`r`n$f' } else { 'powercfg /sleepstudy produced no file - needs admin, and only Modern Standby laptops have data.' }" `
        -OutBox (& $ctl "healthOut") -Label 'Sleep study (powercfg /sleepstudy)'
})
(& $ctl "btnHotfix").Add_Click({
    Set-Status "Reading installed updates..."
    $h = @(Get-HotFix -ErrorAction SilentlyContinue | Sort-Object InstalledOn -Descending |
        Select-Object @{N='Installed';E={if ($_.InstalledOn) { $_.InstalledOn.ToString('yyyy-MM-dd') } else { '' }}},
                      HotFixID, Description, InstalledBy)
    if ($h.Count) { Show-HealthGrid $h } else { Show-HealthText "Get-HotFix returned nothing." }
    Set-Status "Ready"
})
(& $ctl "btnDrivers").Add_Click({
    # driverquery /v takes several seconds - stream it into the console pane instead
    # of blocking the UI. CSV -> table keeps the columns aligned and readable.
    Show-HealthText ""
    Invoke-LongOp -Command 'driverquery /v /fo csv 2>$null | ConvertFrom-Csv | Select-Object ''Module Name'',''Display Name'',''Driver Type'',State,''Start Mode'',''Link Date'' | Format-Table -AutoSize | Out-String -Width 220' `
                  -OutBox (& $ctl "healthOut") -Label "Driver inventory (driverquery /v)"
})
(& $ctl "healthFilter").Add_TextChanged({ Apply-HealthFilter })

# ------ wire: services --------------------------------------------------------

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
    try { Start-Service -Name $n -ErrorAction Stop; Set-Status "Started: $n"; Load-Services }
    catch { Set-Status "Error: $($_.Exception.Message)" }
})
(& $ctl "btnSvcStop").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Stop service '$n'?","Confirm","YesNo","Warning") -eq "Yes") {
        try { Stop-Service -Name $n -Force -ErrorAction Stop; Set-Status "Stopped: $n"; Load-Services }
        catch { Set-Status "Error: $($_.Exception.Message)" }
    }
})
(& $ctl "btnSvcRestart").Add_Click({
    $n = Selected-Service; if (-not $n) { Set-Status "Select a service first"; return }
    if ([System.Windows.MessageBox]::Show("Restart service '$n'?","Confirm","YesNo","Warning") -eq "Yes") {
        try { Restart-Service -Name $n -Force -ErrorAction Stop; Set-Status "Restarted: $n"; Load-Services }
        catch { Set-Status "Error: $($_.Exception.Message)" }
    }
})

# ------ wire: apps (debloat) --------------------------------------------------

function Load-Apps {
    Set-Status "Loading installed apps..."
    $script:appxItems = @(Get-AppxList)
    $f = (& $ctl "appsFilter").Text
    $view = $script:appxItems
    if ($f) { $view = $view | Where-Object { $_.Name -like "*$f*" -or $_.Publisher -like "*$f*" } }
    (& $ctl "appsGrid").ItemsSource = @($view)
    (& $ctl "appsCount").Text = "$(@($view).Count) / $(@($script:appxItems).Count) shown"
    Set-Status "Installed apps: $(@($script:appxItems).Count)"
}

(& $ctl "btnAppsLoad").Add_Click({ Load-Apps })
(& $ctl "appsFilter").Add_TextChanged({
    if (-not $script:appxItems.Count) { return }
    $f = (& $ctl "appsFilter").Text
    $view = $script:appxItems
    if ($f) { $view = $view | Where-Object { $_.Name -like "*$f*" -or $_.Publisher -like "*$f*" } }
    (& $ctl "appsGrid").ItemsSource = @($view)
    (& $ctl "appsCount").Text = "$(@($view).Count) / $(@($script:appxItems).Count) shown"
})
(& $ctl "btnAppsRemove").Add_Click({
    $sel = @((& $ctl "appsGrid").SelectedItems)
    if (-not $sel.Count) { Set-Status "Select app(s) to remove first"; return }
    $names = ($sel | ForEach-Object { $_.Name }) -join "`r`n"
    if ([System.Windows.MessageBox]::Show("Remove these $($sel.Count) app(s) for the current user?`r`n`r`n$names","Remove apps","YesNo","Warning") -ne "Yes") { return }
    $ok = 0; $fail = 0
    foreach ($it in $sel) {
        try { Remove-AppxPackage -Package $it.PackageFullName -ErrorAction Stop; $ok++ }
        catch { $fail++ }
    }
    Load-Apps
    Set-Status "Removed $ok app(s)$(if($fail){"; $fail failed (may be provisioned/system)"})"
})

# ------ wire: printers --------------------------------------------------------

function Update-SpoolerStatus {
    $svc = Get-Service Spooler -ErrorAction SilentlyContinue
    $lbl = & $ctl "printerSpool"
    if ($svc -and $svc.Status -eq 'Running') { $lbl.Text = "Print Spooler: Running"; $lbl.Foreground = $script:T.PillOkFg }
    elseif ($svc) { $lbl.Text = "Print Spooler: $($svc.Status)"; $lbl.Foreground = $script:T.PillCritFg }
    else { $lbl.Text = "Print Spooler: not found"; $lbl.Foreground = $script:T.PillCritFg }
}

(& $ctl "btnPrintersLoad").Add_Click({
    Set-Status "Loading printers..."
    (& $ctl "printerGrid").ItemsSource = @(Get-Printers)
    Update-SpoolerStatus
    Set-Status "Printers loaded"
})
(& $ctl "btnPrintQueue").Add_Click({
    Set-Status "Reading print queue..."
    $jobs = @(Get-PrintQueue)
    (& $ctl "printerGrid").ItemsSource = $jobs
    Set-Status "Print queue: $($jobs.Count) job(s)"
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

# ------ wire: logs ------------------------------------------------------------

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
        0 { Get-WinEvent -FilterHashtable @{LogName='System'; Level=1,2} -MaxEvents 50 -ErrorAction SilentlyContinue | Select-Object @{N='TimeGenerated';E={$_.TimeCreated}}, @{N='Source';E={$_.ProviderName}}, @{N='EventID';E={$_.Id}}, @{N='Message';E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
        1 { Get-WinEvent -FilterHashtable @{LogName='Application'; Level=1,2} -MaxEvents 50 -ErrorAction SilentlyContinue | Select-Object @{N='TimeGenerated';E={$_.TimeCreated}}, @{N='Source';E={$_.ProviderName}}, @{N='EventID';E={$_.Id}}, @{N='Message';E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
        2 { Get-WinEvent -FilterHashtable @{LogName='System'; Level=3} -MaxEvents 30 -ErrorAction SilentlyContinue | Select-Object @{N='TimeGenerated';E={$_.TimeCreated}}, @{N='Source';E={$_.ProviderName}}, @{N='EventID';E={$_.Id}}, @{N='Message';E={($_.Message -replace '\s+',' ').Trim()}}, @{N='_Full';E={$_.Message}} }
        3 { Get-WinEvent -FilterHashtable @{LogName="Security";Id=@(4624,4634)} -MaxEvents 100 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, @{N="Type";E={if($_.Id -eq 4624){"Logon"}else{"Logoff"}}}, @{N="Info";E={$m=($_.Message -replace '\s+',' ').Trim(); $m.Substring(0,[Math]::Min(160,$m.Length))}}, @{N='_Full';E={$_.Message}} }
        4 { Get-WinEvent -FilterHashtable @{LogName="System";Id=@(41,1001)} -MaxEvents 20 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, Id, ProviderName, @{N="Message";E={$m=($_.Message -replace '\s+',' ').Trim(); $m.Substring(0,[Math]::Min(200,$m.Length))}}, @{N='_Full';E={$_.Message}} }
        5 { Get-WinEvent -FilterHashtable @{LogName="Application";Id=1000} -MaxEvents 30 -ErrorAction SilentlyContinue |
              Select-Object TimeCreated, @{N="Application";E={$_.Properties[0].Value}}, @{N="Module";E={$_.Properties[3].Value}} }
    }
    $script:logData = @($data)
    Apply-LogFilter
    Set-Status "Loaded $(@($script:logData).Count) entries"
})
(& $ctl "btnEventsAround").Add_Click({
    $t = ConvertTo-AroundTime (& $ctl "logAroundTime").Text
    if (-not $t) { Set-Status "Enter a time like 14:02 (today) or 2026-07-12 14:02"; return }
    Set-Status "Loading events around $($t.ToString('HH:mm'))..."
    $script:logData = @(Get-EventsAround $t 5)
    Apply-LogFilter
    Set-Status "Loaded $(@($script:logData).Count) events +/- 5 min around $($t.ToString('yyyy-MM-dd HH:mm'))"
})
(& $ctl "logFilter").Add_TextChanged({ Apply-LogFilter })

# ------ wire: repair ----------------------------------------------------------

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
    @{ Btn='btnDismAnalyze';Cmd='DISM /Online /Cleanup-Image /AnalyzeComponentStore'; Label='DISM AnalyzeComponentStore'; Confirm=$null }
    # No /ResetBase on purpose: it makes installed updates permanent (uninstall impossible).
    @{ Btn='btnDismCleanup';Cmd='DISM /Online /Cleanup-Image /StartComponentCleanup'; Label='DISM StartComponentCleanup'; Confirm='Clean up the Windows component store (WinSxS)? Often reclaims gigabytes on older installs. Needs admin; 10-30 min.' }
)
foreach ($op in $repairOps) {
    (& $ctl $op.Btn).Add_Click({
        if ($op.Confirm -and [System.Windows.MessageBox]::Show($op.Confirm,"Confirm","YesNo","Warning") -ne "Yes") { return }
        Invoke-LongOp -Command $op.Cmd -OutBox (& $ctl "repairOut") -Label $op.Label
    }.GetNewClosure())
}
(& $ctl "btnMemDiag").Add_Click({
    # mdsched shows its own restart-now-or-later dialog - no ITMT gate needed.
    try { Start-Process mdsched.exe; Set-Status "Windows Memory Diagnostic opened - it offers to test RAM at the next restart" }
    catch { Set-Status "Could not open mdsched: $($_.Exception.Message)" }
})
# Restart timer (v1.14): schedule a reboot 60 min out, with a cancel. Confirm-gated.
(& $ctl "btnRestartTimer").Add_Click({
    if ([System.Windows.MessageBox]::Show("Schedule a restart in 1 hour (60 min from now)? Save your work before then. Use 'Cancel Restart' to call it off.","Restart in 1 hour","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "repairOut"
    $out = (shutdown /r /t 3600 /c "ITMT scheduled restart" 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -eq 0) { $o.AppendText("`r`nRestart scheduled for $((Get-Date).AddHours(1).ToString('HH:mm')). Cancel with 'Cancel Restart'.`r`n") }
    else { $o.AppendText("`r`nCould not schedule restart:`r`n$out`r`n") }
    $o.ScrollToEnd(); Set-Status "Restart scheduled (+1 h)"
})
(& $ctl "btnCancelRestart").Add_Click({
    $o = & $ctl "repairOut"
    $out = (shutdown /a 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -eq 0) { $o.AppendText("`r`nPending restart cancelled.`r`n") }
    else { $o.AppendText("`r`nNo restart was pending (nothing to cancel).`r`n") }
    $o.ScrollToEnd(); Set-Status "Restart cancelled"
})
(& $ctl "btnDirtyBit").Add_Click({
    # Instant reads (fsutil + one registry value) - no runspace needed.
    $o = & $ctl "repairOut"
    $o.AppendText("`r`n=== Dirty Bit Check ($env:SystemDrive) ===`r`n" + (Get-DirtyBitStatus) + "`r`n")
    $o.ScrollToEnd()
})

# ------ wire: cleanup ---------------------------------------------------------

(& $ctl "btnCalcSizes").Add_Click({
    $o = & $ctl "cleanOut"; $o.Text = "Calculating...`r`n"
    $o.AppendText(("  User Temp        : {0} MB`r`n" -f (Get-FolderSizeMB $env:TEMP)))
    $o.AppendText(("  Windows Temp     : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\Temp")))
    $o.AppendText(("  WU Cache         : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\SoftwareDistribution\Download")))
    $o.AppendText(("  Prefetch         : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\Prefetch")))
    $o.AppendText(("  Chrome Cache     : {0} MB`r`n" -f (Get-FolderSizeMB "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache")))
    $o.AppendText(("  Edge Cache       : {0} MB`r`n" -f (Get-FolderSizeMB "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache")))
    $o.AppendText(("  Downloads folder : {0} MB  (not auto-cleaned - review manually)`r`n" -f (Get-DownloadsSizeMB)))
})
(& $ctl "btnClean").Add_Click({
    if ([System.Windows.MessageBox]::Show("Delete the selected cache/temp files?","Confirm cleanup","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "cleanOut"; $o.AppendText("`r`n=== Cleanup ===`r`n")
    $results = @()
    if ((& $ctl "ckUserTemp").IsChecked) { $results += Remove-WithCount -Path $env:TEMP -Label "User Temp" }
    if ((& $ctl "ckWinTemp").IsChecked)  { $results += Remove-WithCount -Path "C:\Windows\Temp" -Label "Windows Temp" }
    if ((& $ctl "ckWuCache").IsChecked)  {
        Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
        $results += Remove-WithCount -Path "C:\Windows\SoftwareDistribution\Download" -Label "WU Cache"
        Start-Service wuauserv -ErrorAction SilentlyContinue
    }
    if ((& $ctl "ckThumbs").IsChecked)   { $results += Remove-ThumbnailCache }
    if ((& $ctl "ckPrefetch").IsChecked) { $results += Remove-WithCount -Path "C:\Windows\Prefetch" -Label "Prefetch" }
    if ((& $ctl "ckChrome").IsChecked)   { $results += Clear-BrowserCache 'Chrome' }
    if ((& $ctl "ckEdge").IsChecked)     { $results += Clear-BrowserCache 'Edge' }
    if ((& $ctl "ckFirefox").IsChecked)  { $results += Clear-BrowserCache 'Firefox' }
    if ((& $ctl "ckRecycle").IsChecked)  {
        Clear-RecycleBin -Force -ErrorAction SilentlyContinue
        $o.AppendText("  Recycle Bin emptied`r`n")
    }
    foreach ($r in $results) {
        $script:CLEANUP_STATS.Add($r)
        if ($r.Note) { $o.AppendText(("  {0,-20}: {1}`r`n" -f $r.Label, $r.Note)) }
        else { $o.AppendText(("  {0,-20}: {1} files deleted, {2} skipped, {3} MB freed`r`n" -f $r.Label, $r.Deleted, $r.Skipped, $r.FreedMB)) }
    }
    $totDel = ($results | Measure-Object Deleted -Sum).Sum
    $totMB  = [math]::Round(($results | Measure-Object FreedMB -Sum).Sum,1)
    $o.AppendText("  ----------------------------------------`r`n")
    $o.AppendText(("  TOTAL: {0} files deleted, {1} MB freed`r`n" -f $totDel, $totMB))
    $o.ScrollToEnd()
    Set-Status "Cleanup complete: $totMB MB freed"
})
(& $ctl "btnCleanmgr").Add_Click({ Start-Process cleanmgr })

# ------ wire: optimize --------------------------------------------------------

function Load-StartupItems {
    $script:startupItems = @(Get-StartupItems)
    Apply-StartupFilter
    $en = @($script:startupItems | Where-Object Status -eq 'Enabled').Count
    Set-Status "Startup items: $(@($script:startupItems).Count) ($en enabled)"
}
function Apply-StartupFilter {
    $grid = & $ctl "startupGrid"
    $f = (& $ctl "startupFilter").Text
    if ([string]::IsNullOrWhiteSpace($f)) {
        $grid.ItemsSource = @($script:startupItems)
    } else {
        $grid.ItemsSource = @($script:startupItems | Where-Object {
            $o = $_
            @($o.PSObject.Properties | Where-Object { $_.Name -notlike '_*' -and $_.Value -and $_.Value.ToString() -like "*$f*" }).Count -gt 0
        })
    }
}
(& $ctl "startupFilter").Add_TextChanged({ Apply-StartupFilter })

# winget is inbox on Win11 / Store-delivered on Win10 1809+ - detect and degrade
# gracefully instead of breaking the zero-dependency promise.
function Test-Winget {
    if (Get-Command winget -ErrorAction SilentlyContinue) { return $true }
    (& $ctl "optimizeOut").Text = "winget is not available in this session.`r`n`r`nOn Windows 11 it is inbox; on Windows 10 install 'App Installer' from the Microsoft Store. Elevated sessions on some machines cannot see the per-user winget alias."
    $false
}
(& $ctl "btnWingetList").Add_Click({
    if (-not (Test-Winget)) { return }
    Invoke-LongOp -Command 'winget upgrade --include-unknown' -OutBox (& $ctl "optimizeOut") -Label "winget upgrade (list only)"
})
(& $ctl "btnWingetAll").Add_Click({
    if (-not (Test-Winget)) { return }
    if ([System.Windows.MessageBox]::Show("Update ALL apps winget can update? Installers run one after another and may take a long time. Save your work in open apps first - some installers close the app they update.","Update all apps","YesNo","Warning") -ne "Yes") { return }
    Invoke-LongOp -Command 'winget upgrade --all --include-unknown --accept-source-agreements' -OutBox (& $ctl "optimizeOut") -Label "winget upgrade --all"
})
(& $ctl "btnWsreset").Add_Click({
    if ([System.Windows.MessageBox]::Show("Reset the Microsoft Store cache? Takes ~30 seconds; the Store opens when done.","Reset Store cache","YesNo","Question") -ne "Yes") { return }
    try { Start-Process wsreset.exe; Set-Status "wsreset running - the Store opens when the cache is cleared" }
    catch { Set-Status "Could not run wsreset: $($_.Exception.Message)" }
})
(& $ctl "btnTriage").Add_Click({
    Set-Status "Running slowness triage..."
    $o = & $ctl "optimizeOut"; $o.Text = "SLOWNESS TRIAGE  -  $env:COMPUTERNAME  -  $(Get-Date -Format 'yyyy-MM-dd HH:mm')`r`n`r`n"
    foreach ($c in (Get-SlownessTriage)) {
        $o.AppendText(("  [{0,-4}] {1,-24} {2}`r`n" -f $c.Result, $c.Check, $c.Detail))
    }
    $o.AppendText("`r`nTip: WARN/FAIL rows are your remediation list. Use Quick Optimize, Startup Manager, or a reboot.`r`n")
    Set-Status "Triage complete"
})
(& $ctl "btnQuickOpt").Add_Click({
    if ([System.Windows.MessageBox]::Show("Quick Optimize clears temp, Windows Update cache, thumbnails, prefetch, browser caches, empties the Recycle Bin and flushes DNS. Caches only - no documents. Continue?","Quick Optimize","YesNo","Warning") -ne "Yes") { return }
    Set-Status "Optimizing..."
    $o = & $ctl "optimizeOut"; $o.Text = "QUICK OPTIMIZE  -  $(Get-Date -Format 'HH:mm:ss')`r`n`r`n"
    $results = @()
    $results += Remove-WithCount -Path $env:TEMP -Label "User Temp"
    $results += Remove-WithCount -Path "C:\Windows\Temp" -Label "Windows Temp"
    $results += Remove-ThumbnailCache
    $results += Remove-WithCount -Path "C:\Windows\Prefetch" -Label "Prefetch"
    Stop-Service wuauserv -Force -ErrorAction SilentlyContinue
    $results += Remove-WithCount -Path "C:\Windows\SoftwareDistribution\Download" -Label "WU Cache"
    Start-Service wuauserv -ErrorAction SilentlyContinue
    $results += Clear-BrowserCache 'Chrome'
    $results += Clear-BrowserCache 'Edge'
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    ipconfig /flushdns | Out-Null
    foreach ($r in $results) {
        $script:CLEANUP_STATS.Add($r)
        if ($r.Note) { $o.AppendText(("  {0,-20}: {1}`r`n" -f $r.Label, $r.Note)) }
        else { $o.AppendText(("  {0,-20}: {1} files, {2} MB freed`r`n" -f $r.Label, $r.Deleted, $r.FreedMB)) }
    }
    $o.AppendText("  Recycle Bin         : emptied`r`n")
    $o.AppendText("  DNS cache           : flushed`r`n")
    $totMB = [math]::Round(($results | Measure-Object FreedMB -Sum).Sum,1)
    $o.AppendText("  ----------------------------------------`r`n")
    $o.AppendText(("  TOTAL FREED: {0} MB`r`n" -f $totMB))
    Set-Status "Quick Optimize complete: $totMB MB freed"
})
(& $ctl "btnRestartExplorer").Add_Click({
    if ([System.Windows.MessageBox]::Show("Restart Windows Explorer (taskbar + desktop)? Open Explorer windows will close.","Restart Explorer","YesNo","Warning") -ne "Yes") { return }
    Set-Status "Restarting Explorer..."
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Milliseconds 800
    if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    Set-Status "Explorer restarted"
})
(& $ctl "btnFlushDns2").Add_Click({
    $o = & $ctl "optimizeOut"; $o.AppendText("`r`n"); $o.AppendText((ipconfig /flushdns | Out-String)); $o.ScrollToEnd()
    Set-Status "DNS cache flushed"
})
# Scheduled-task autoruns (v1.14): enabled, NON-Microsoft tasks - the persistence
# spot the Startup Manager can't see. \Microsoft\* is Windows' own; hide it.
(& $ctl "btnSchTasks").Add_Click({
    Set-Status "Reading scheduled-task autoruns..."
    $o = & $ctl "optimizeOut"; $o.Text = "Enabled scheduled tasks outside \Microsoft\ (crapware persistence lives here):`r`n`r`n"
    try {
        $rows = @(Get-ScheduledTask -ErrorAction Stop |
            Where-Object { $_.State -ne 'Disabled' -and $_.TaskPath -notlike '\Microsoft\*' } |
            ForEach-Object {
                $inf = $_ | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
                [pscustomobject]@{ Task = ($_.TaskPath + $_.TaskName); State = $_.State
                    Next = if ($inf.NextRunTime) { $inf.NextRunTime.ToString('yyyy-MM-dd HH:mm') } else { '(on event/trigger)' } }
            } | Sort-Object Task)
        if ($rows.Count) { $o.AppendText(($rows | Format-Table -AutoSize | Out-String -Width 200)) }
        else { $o.AppendText("None found - only Windows' own tasks are enabled. (A clean result.)`r`n") }
        $o.AppendText("`r`nManage these in Task Scheduler (taskschd.msc). ITMT lists them read-only.`r`n")
    } catch { $o.AppendText("Could not enumerate scheduled tasks: $($_.Exception.Message)`r`n") }
    $o.ScrollToEnd(); Set-Status "Ready"
})
# ------ guarded trio (v1.15): each prompts for a target, validates it with a
# tested lib function, refuses unsafe input, confirms, then runs. All red. ------
(& $ctl "btnPermFix").Add_Click({
    $p = [Microsoft.VisualBasic.Interaction]::InputBox("Folder to take ownership of and reset permissions on.`r`n(A folder you own but can't open/delete - e.g. an external drive or post-reinstall leftovers. System folders are refused.)","Fix Permissions","")
    if (-not $p) { return }
    if (-not (Test-OwnershipTarget $p)) { [System.Windows.MessageBox]::Show("That path is empty, a drive root, a system folder, or contains unsafe characters. Pick a normal folder you own.","Refused","OK","Warning") | Out-Null; return }
    if (-not (Test-Path -LiteralPath $p -PathType Container)) { [System.Windows.MessageBox]::Show("Folder not found:`r`n$p","Not found","OK","Warning") | Out-Null; return }
    if ([System.Windows.MessageBox]::Show("Take ownership and RESET permissions on:`r`n$p`r`n`r`nThis changes NTFS ACLs on every file underneath. Continue?","Fix Permissions - confirm","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "optimizeOut"; $o.Text = "Fixing permissions on $p ...`r`n"
    # The path is embedded as a SINGLE-QUOTED literal: Test-OwnershipTarget refuses ' $ and
    # backtick, so nothing in it can expand or break out of the quotes. Trailing '\' is
    # trimmed - PS 5.1 would hand "C:\my dir\" to the exe with an escaped closing quote.
    $q = $p.Trim().TrimEnd('\')
    Invoke-LongOp -Command "takeown /f '$q' /r /d y; icacls '$q' /reset /t /c" -OutBox $o -Label "Fix permissions"
})
(& $ctl "btnProfileBackup").Add_Click({
    $src = $env:USERPROFILE
    $dest = [Microsoft.VisualBasic.Interaction]::InputBox("Destination folder to MIRROR your profile into.`r`n`r`nProfile: $src`r`n`r`nWARNING: /MIR makes the destination an EXACT copy - anything already in it that is not in your profile will be DELETED. Use an empty or new folder on another drive.","Backup Profile","")
    if (-not $dest) { return }
    if (-not (Test-BackupDestination $dest $src)) { [System.Windows.MessageBox]::Show("That destination is unsafe: empty, a drive root, a system folder, inside your profile, or contains your profile. Pick a separate empty folder (ideally on another drive).","Refused","OK","Warning") | Out-Null; return }
    $existing = if (Test-Path -LiteralPath $dest) { @(Get-ChildItem -LiteralPath $dest -Force -ErrorAction SilentlyContinue).Count } else { 0 }
    $warn = if ($existing) { "`r`n`r`nThe destination already has $existing item(s) - /MIR will DELETE any that aren't in your profile." } else { "" }
    if ([System.Windows.MessageBox]::Show("Mirror your profile:`r`n  from  $src`r`n  to    $dest$warn`r`n`r`nContinue?","Backup Profile - confirm","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "optimizeOut"; $o.Text = "Mirroring profile to $dest ...`r`n(this can take a while)`r`n"
    # /XJ skips junctions (avoids the AppData reparse-loop); /R:1 /W:1 keeps it from hanging on a locked file.
    # Paths as SINGLE-QUOTED literals (the validator refuses ' $ and backtick in $dest; the
    # profile path's quotes are doubled) and without a trailing '\' (PS 5.1 native quoting).
    $qs = $src.TrimEnd('\') -replace "'", "''"
    $qd = $dest.Trim().TrimEnd('\')
    Invoke-LongOp -Command "robocopy '$qs' '$qd' /MIR /XJ /R:1 /W:1 /NP" -OutBox $o -Label "Profile backup"
})
(& $ctl "btnFreeWipe").Add_Click({
    $d = [Microsoft.VisualBasic.Interaction]::InputBox("Drive letter to wipe FREE space on (already-deleted files become unrecoverable).`r`nExisting files are NOT touched. Example: C","Wipe Free Space","$($env:SystemDrive.TrimEnd(':'))")
    $drv = ConvertTo-WipeDrive $d
    if (-not $drv) { if ($d) { [System.Windows.MessageBox]::Show("Enter a single drive letter (e.g. C).","Refused","OK","Warning") | Out-Null }; return }
    if (-not (Test-Path -LiteralPath $drv)) { [System.Windows.MessageBox]::Show("Drive not found: $drv","Not found","OK","Warning") | Out-Null; return }
    if ([System.Windows.MessageBox]::Show("Overwrite all FREE space on $drv so deleted files can't be recovered?`r`n`r`nYour existing files are safe. This can take a long time on a big/slow drive.","Wipe Free Space - confirm","YesNo","Warning") -ne "Yes") { return }
    $o = & $ctl "optimizeOut"; $o.Text = "Wiping free space on $drv (cipher /w) - this can take a long time...`r`n"
    Invoke-LongOp -Command "cipher /w:$drv" -OutBox $o -Label "Wipe free space"
})
# Analyze disk (v1.14): fragmentation (HDD) + TRIM status (SSD). Read-only.
(& $ctl "btnDiskAnalyze").Add_Click({
    $drv = $env:SystemDrive
    $cmd = "Write-Output '=== Fragmentation ($drv, defrag /A - analyze only) ==='; defrag $drv /A; " +
           "Write-Output ''; Write-Output '=== SSD TRIM status (fsutil) ==='; " +
           "`$t = (fsutil behavior query DisableDeleteNotify) -join ' '; " +
           "if (`$t -match 'DisableDeleteNotify\s*=\s*0|NTFS DisableDeleteNotify = 0') { Write-Output 'TRIM is ENABLED (0 = on) - good for SSDs.' } " +
           "elseif (`$t -match '= 1') { Write-Output 'TRIM is DISABLED (1) - on an SSD this hurts; on an HDD it is irrelevant.' } else { Write-Output `$t }"
    Invoke-LongOp -Command $cmd -OutBox (& $ctl "optimizeOut") -Label "Analyze disk ($drv)"
})
(& $ctl "btnStartupLoad").Add_Click({ Load-StartupItems })
(& $ctl "btnStartupDisable").Add_Click({
    $sel = @((& $ctl "startupGrid").SelectedItems)
    if (-not $sel.Count) { Set-Status "Select startup item(s) first"; return }
    if ([System.Windows.MessageBox]::Show("Disable $($sel.Count) startup item(s)? They won't auto-launch at next logon (reversible).","Disable startup","YesNo","Warning") -ne "Yes") { return }
    foreach ($it in $sel) {
        try { Set-StartupItemState $it $false }
        catch { [System.Windows.MessageBox]::Show("Could not change '$($it.Name)' ($($it._Hive) needs admin):`r`n$($_.Exception.Message)","Startup","OK","Warning") | Out-Null }
    }
    Load-StartupItems
})
(& $ctl "btnStartupEnable").Add_Click({
    $sel = @((& $ctl "startupGrid").SelectedItems)
    if (-not $sel.Count) { Set-Status "Select startup item(s) first"; return }
    foreach ($it in $sel) {
        try { Set-StartupItemState $it $true }
        catch { [System.Windows.MessageBox]::Show("Could not change '$($it.Name)' ($($it._Hive) needs admin):`r`n$($_.Exception.Message)","Startup","OK","Warning") | Out-Null }
    }
    Load-StartupItems
})

# ------ wire: report ----------------------------------------------------------

(& $ctl "btnGenReport").Add_Click({
    $D = Build-ReportData (& $ctl "txtNotes").Text
    $html = New-ItmtHtmlReport $D
    $path = "$(Get-ItmtDesktop)\ITMT_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    $html | Set-Content -Path $path -Encoding UTF8
    $extra = if ($script:DIAG) { " (with full diagnostics)" } else { "" }
    (& $ctl "reportOut").Text = "Report saved$extra to:`r`n$path`r`n`r`nOpening in browser..."
    Start-Process $path
    Set-Status "Report generated"
})
(& $ctl "btnCollect").Add_Click({
    Set-Status "Collecting full diagnostics..."
    (& $ctl "reportOut").Text = "Collecting full diagnostics (system, disk health, updates, problem devices, crashes)...`r`n"
    Collect-PersonalDiagnostics
    $d = $script:DIAG
    $o = & $ctl "reportOut"
    $o.AppendText("Done at $($d.CollectedAt.ToString('HH:mm:ss')).`r`n`r`n")
    $o.AppendText("  Reboot pending  : $(if($d.PendingReboot.Pending){'YES'}else{'No'})`r`n")
    $o.AppendText("  Update failures : $($d.Updates.Failures.Count)`r`n")
    $o.AppendText("  Problem devices : $($d.ProblemDevices.Count)`r`n")
    $o.AppendText("  Crash records   : $($d.Crashes.Count)`r`n`r`n")
    $o.AppendText("Now click 'Generate HTML Report' for the full document, or 'Copy Summary' for a paste-ready summary.`r`n")
    Set-Status "Diagnostics collected"
})
(& $ctl "btnCopySummary").Add_Click({
    $D = Build-ReportData (& $ctl "txtNotes").Text
    $summary = New-ItmtTicketSummary $D
    try { [System.Windows.Clipboard]::SetText($summary) }
    catch { Set-Clipboard -Value $summary }
    (& $ctl "reportOut").Text = "Copied to clipboard:`r`n`r`n$summary"
    Set-Status "Summary copied to clipboard"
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
        param($label, $va, $vb, $unit)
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

# ------ wire: top bar ---------------------------------------------------------

(& $ctl "btnTopRefresh").Add_Click({
    switch ($script:currentPage) {
        'Dashboard' { Refresh-Dashboard }
        'Services'  { Load-Services }
        'Apps'      { Load-Apps }
        'Printers'  { (& $ctl "printerGrid").ItemsSource = @(Get-Printers); Update-SpoolerStatus; Set-Status "Printers refreshed" }
        'Optimize'  { Load-StartupItems }
        default     { Set-Status "Nothing to refresh on this page" }
    }
})
(& $ctl "btnTopExport").Add_Click({
    $D = Build-ReportData (& $ctl "txtNotes").Text
    $html = New-ItmtHtmlReport $D
    $path = "$(Get-ItmtDesktop)\ITMT_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    $html | Set-Content -Path $path -Encoding UTF8
    Start-Process $path
    Set-Status "Report exported to Desktop"
})

# ------ startup ---------------------------------------------------------------

(& $ctl "hdrInfo").Text  = "$env:COMPUTERNAME  /  $env:USERNAME   -   v$VERSION"
(& $ctl "sideHost").Text = $env:COMPUTERNAME
(& $ctl "statusRight").Text = if (Test-IsAdmin) { "Administrator" } else { "Standard user" }
if (-not (Test-IsAdmin)) {
    (& $ctl "btnElevate").Visibility = "Visible"
    (& $ctl "btnElevate").Add_Click({
        try {
            $scriptPath = $PSCommandPath
            Start-Process powershell.exe -Verb RunAs -ArgumentList @(
                "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$scriptPath`""
            )
            $win.Close()
        } catch {
            [System.Windows.MessageBox]::Show("Elevation cancelled or failed.","Run as Admin","OK","Information") | Out-Null
        }
    })
}

# Global safety net: surface unhandled handler errors instead of crashing the app.
$win.Dispatcher.add_UnhandledException({
    param($s, $e)
    [System.Windows.MessageBox]::Show("Unexpected error:`r`n`r`n$($e.Exception.Message)","ITMT Error","OK","Error") | Out-Null
    try { Set-Status "Error: $($e.Exception.Message)" } catch {}
    $e.Handled = $true
})

Show-Page "Dashboard"

# Theme: load saved preference (default Dark), apply, and wire the toggle.
$savedTheme = 'Dark'
if (Test-Path $script:ThemeFile) {
    $sv = (Get-Content $script:ThemeFile -Raw -ErrorAction SilentlyContinue)
    if ($sv) { $sv = $sv.Trim(); if ($script:THEMES.ContainsKey($sv)) { $savedTheme = $sv } }
}
Apply-Theme $savedTheme
(& $ctl "btnTheme").Add_Click({ Apply-Theme $(if ($script:ThemeName -eq 'Dark') { 'Light' } else { 'Dark' }) })

Refresh-Dashboard

# ------ dashboard auto-refresh (v1.13) ------------------------------------------
# Same start-or-harvest poll as Enterprise v5.11 (dedicated slot, skip-if-busy,
# paused off-page/off-toggle, silent) with one monolith twist: there is no
# separate data file a runspace could dot-source, so the runner is built HERE by
# serializing the live read functions into the runspace - same code as the
# nav-click path, zero duplication, nothing to drift.
$script:DashPollRunner = ((
    'Test-IsAdmin','Get-SystemSummary','Get-DiskInfo','Get-BatteryInfo','Get-PendingReboot','Get-DashboardSnapshot' |
        ForEach-Object { "function $_ {`n$((Get-Command $_).ScriptBlock)`n}" }
) -join "`n") + "`nGet-DashboardSnapshot"
$script:dashPollPs = $null; $script:dashPollRs = $null; $script:dashPollHandle = $null; $script:dashPollOut = $null
$script:dashTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:dashTimer.Interval = [TimeSpan]::FromMilliseconds(2500)
$script:dashTimer.Add_Tick({
    if ($script:currentPage -ne 'Dashboard' -or -not (& $ctl "chkDashAuto").IsChecked) { return }
    if ($script:dashPollPs) {
        if (-not $script:dashPollHandle.IsCompleted) { return }
        $snap = $null
        try { $script:dashPollPs.EndInvoke($script:dashPollHandle); $snap = @($script:dashPollOut)[0] } catch {}
        try { $script:dashPollPs.Dispose(); $script:dashPollRs.Close() } catch {}
        $script:dashPollPs = $null
        if ($snap) { Update-DashboardTiles $snap }
        return
    }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $ps.AddScript($script:DashPollRunner) | Out-Null
    $script:dashPollOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:dashPollPs = $ps; $script:dashPollRs = $rs
    $script:dashPollHandle = $ps.BeginInvoke($inp, $script:dashPollOut)
})
$script:dashTimer.Start()

$win.ShowDialog() | Out-Null

# Window closed: stop the poll so no runspace outlives the app.
$script:dashTimer.Stop()
if ($script:dashPollPs) { try { $script:dashPollPs.Stop() } catch {}; try { $script:dashPollPs.Dispose(); $script:dashPollRs.Close() } catch {} }
