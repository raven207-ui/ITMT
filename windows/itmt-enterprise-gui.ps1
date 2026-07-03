# ITMT Enterprise GUI - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell + WPF) | Mode: Enterprise
# Zero external dependencies - WPF ships with .NET Framework on every Win10/11.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml | Out-Null

# Shared renderers + pure helpers. Lives next to this script; fail clearly if absent.
$libPath = Join-Path $PSScriptRoot "itmt-lib.ps1"
if (-not (Test-Path $libPath)) {
    [System.Windows.MessageBox]::Show(
        "Required file not found:`r`n$libPath`r`n`r`nITMT needs itmt-lib.ps1 next to this script. Re-extract the full package and try again.",
        "ITMT - missing file", "OK", "Error") | Out-Null
    exit 1
}
. $libPath

$VERSION   = "4.6"
$MODE      = "Enterprise GUI"

# ------ design tokens (shared by GUI + report) --------------------------------
# Get-MetricLevel (threshold classifier) now lives in itmt-lib.ps1 so it can be
# unit-tested; it is available here because the lib is dot-sourced above.
$script:THEME = @{
    Accent   = '#4F8EF7'
    Ok       = '#2D9D78'; Warn = '#C08A1E'; Crit = '#D45B53'; Muted = '#6B7280'
    CardBg   = '#FFFFFF'; CardBorder = '#E6E8EC'; Divider = '#ECEEF1'
    TextPrim = '#1F2937'; TextMute = '#6B7280'; ContentBg = '#F4F5F7'
}
function Get-LevelColor ([string]$level) {
    switch ($level) { 'crit' {$script:THEME.Crit} 'warn' {$script:THEME.Warn} default {$script:THEME.Ok} }
}

# ------ light/dark themes (content zone; nav rail stays dark in both) ----------
$script:THEMES = @{
    Dark = @{
        ContentBg='#0E1016'; CardBg='#171A23'; CardBorder='#242938'; CardHeader='#1B1F2A'
        TextPrimary='#E6E9EF'; TextMuted='#9AA3B5'; Divider='#242938'
        StatusBg='#0B0D12'; GridBg='#171A23'; GridAltRow='#1B1F2A'; GridLine='#242938'; TrackBg='#0B0D13'
        PillOkBg='#15291F'; PillOkFg='#4FD08B'; PillWarnBg='#2E2616'; PillWarnFg='#E6B450'
        PillCritBg='#2E1A18'; PillCritFg='#E8746C'; PillMutBg='#20242E'; PillMutFg='#9AA3B5'
    }
    Light = @{
        ContentBg='#F4F5F7'; CardBg='#FFFFFF'; CardBorder='#E6E8EC'; CardHeader='#FFFFFF'
        TextPrimary='#1F2937'; TextMuted='#6B7280'; Divider='#ECEEF1'
        StatusBg='#ECEEF1'; GridBg='#FFFFFF'; GridAltRow='#FAFBFC'; GridLine='#ECEEF1'; TrackBg='#EEF0F3'
        PillOkBg='#E7F4EE'; PillOkFg='#2D9D78'; PillWarnBg='#FBF3E2'; PillWarnFg='#B7791F'
        PillCritBg='#FBE9E7'; PillCritFg='#C0392B'; PillMutBg='#EEF0F3'; PillMutFg='#6B7280'
    }
}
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
    # re-render code-built content so cards/pills pick up the new palette
    if ($script:currentPage -eq 'Dashboard') { Refresh-Dashboard }
}

function Get-PillColors ($level) {
    switch ("$level") {
        'ok'   { @($script:T.PillOkBg,   $script:T.PillOkFg) }
        'warn' { @($script:T.PillWarnBg, $script:T.PillWarnFg) }
        'crit' { @($script:T.PillCritBg, $script:T.PillCritFg) }
        default { @($script:T.PillMutBg, $script:T.PillMutFg) }
    }
}

# Cleanup results feed the HTML report; log grid cache backs the live filter.
$script:CLEANUP_STATS = [System.Collections.Generic.List[object]]::new()
$script:logData       = @()
$script:DIAG          = $null   # populated by Collect-FullDiagnostics; feeds report + clipboard
$script:SNAP_A        = $null   # before/after baseline snapshot
$script:startupItems  = @()     # Optimize tab: startup manager cache

# Async job state
$script:jobPs = $null; $script:jobRs = $null; $script:jobOut = $null
$script:jobIdx = 0; $script:jobTimer = $null; $script:jobLabel = ""; $script:jobBox = $null; $script:jobHandle = $null

# ------ action log (ticket documentation) -------------------------------------
# Every state-changing action is appended to a local per-user file. The path is
# surfaced in the app (status-bar tooltip + Report tab "Open Action Log"). No
# admin needed; %LOCALAPPDATA% is always writable by the running user.
$script:LogFile = Join-Path $env:LOCALAPPDATA 'ITMT\itmt-actions.log'
function Write-ActionLog ($message) {
    try {
        $dir = Split-Path $script:LogFile
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $elev = if (Test-IsAdmin) { 'admin' } else { 'user' }
        Add-Content -Path $script:LogFile -Encoding UTF8 -ErrorAction SilentlyContinue -Value (
            "{0}  [{1}/{2}]  {3}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $env:USERNAME, $elev, $message)
    } catch {}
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

# ---- Optimize: startup items, triage, quick optimize -------------------------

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

function Set-StartupItemState ($item, [bool]$enable) {
    if (-not (Test-Path $item._Approved)) { New-Item -Path $item._Approved -Force | Out-Null }
    $bytes = if ($enable) { [byte[]](2,0,0,0,0,0,0,0,0,0,0,0) } else { [byte[]](3,0,0,0,0,0,0,0,0,0,0,0) }
    New-ItemProperty -Path $item._Approved -Name $item._ValueName -Value $bytes -PropertyType Binary -Force | Out-Null
}

function Get-SlownessTriage {
    $r = @()
    $s    = Get-SystemSummary
    $disk = Get-DiskInfo | Where-Object Drive -eq C | Select-Object -First 1
    $ramR = if ($s.RamPct -gt 85) {'FAIL'} elseif ($s.RamPct -gt 70) {'WARN'} else {'OK'}
    $r += [PSCustomObject]@{ Check='RAM pressure'; Result=$ramR; Detail="$($s.RamUsed)/$($s.RamTotal) GB ($($s.RamPct)%)" }
    if ($disk) {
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

function Collect-FullDiagnostics {
    $script:DIAG = [ordered]@{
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

# ------ XAML ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="ITMT Enterprise" Height="700" Width="1040" MinHeight="560" MinWidth="900"
        WindowStartupLocation="CenterScreen" Background="{DynamicResource ContentBg}">
  <Window.Resources>
    <!-- design tokens -->
    <SolidColorBrush x:Key="SideBg"        Color="#0F1117"/>
    <SolidColorBrush x:Key="SideText"      Color="#8B93A7"/>
    <SolidColorBrush x:Key="SideTextOn"    Color="#E6ECF7"/>
    <SolidColorBrush x:Key="SideHover"     Color="#161A22"/>
    <SolidColorBrush x:Key="Accent"        Color="#4F8EF7"/>
    <SolidColorBrush x:Key="AccentTint"    Color="#172238"/>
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
    <SolidColorBrush x:Key="Accent2"       Color="#4F8EF7"/>
    <SolidColorBrush x:Key="Ok"            Color="#2D9D78"/>
    <SolidColorBrush x:Key="Warn"          Color="#C08A1E"/>
    <SolidColorBrush x:Key="Crit"          Color="#D45B53"/>
    <FontFamily x:Key="UiFont">Segoe UI</FontFamily>

    <!-- sidebar nav: icon (Tag glyph) + label, inactive -->
    <Style x:Key="Nav" TargetType="Button">
      <Setter Property="Height" Value="42"/>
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
      <Setter Property="Foreground" Value="#5A6172"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Margin" Value="20,16,0,6"/>
    </Style>

    <!-- action buttons -->
    <Style x:Key="Action" TargetType="Button">
      <Setter Property="Background" Value="{StaticResource Accent}"/>
      <Setter Property="Foreground" Value="White"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Padding" Value="14,8,14,8"/>
      <Setter Property="Margin" Value="0,0,8,8"/>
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
      <Setter Property="Background" Value="{StaticResource Crit}"/>
    </Style>
    <Style x:Key="Ghost" TargetType="Button" BasedOn="{StaticResource Action}">
      <Setter Property="Background" Value="#5B6472"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="FontSize" Value="18"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="FontFamily" Value="{StaticResource UiFont}"/>
      <Setter Property="Foreground" Value="{DynamicResource TextPrimary}"/>
      <Setter Property="Margin" Value="0,0,0,12"/>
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
          <TextBlock Text="Enterprise" FontSize="18" FontWeight="Normal" Foreground="White" Margin="6,0,0,0"/>
        </StackPanel>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" VerticalAlignment="Center">
          <TextBlock x:Name="hdrInfo" VerticalAlignment="Center" Foreground="#8B93A7" FontSize="12"/>
          <Button x:Name="btnTheme" Content="Light" Style="{StaticResource Ghost}" Margin="14,0,0,0"/>
          <Button x:Name="btnElevate" Content="Run as Admin" Style="{StaticResource Action}"
                  Margin="8,0,0,0" Visibility="Collapsed"/>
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
              <Button x:Name="navDashboard" Style="{StaticResource Nav}" Content="Dashboard" Tag="&#xE80F;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="DIAGNOSTICS"/>
              <Button x:Name="navNetwork"   Style="{StaticResource Nav}" Content="Network" Tag="&#xE701;"/>
              <Button x:Name="navHealth"    Style="{StaticResource Nav}" Content="System Health" Tag="&#xE95E;"/>
              <Button x:Name="navDevice"    Style="{StaticResource Nav}" Content="Device and Compliance" Tag="&#xE977;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="MANAGE"/>
              <Button x:Name="navServices"  Style="{StaticResource Nav}" Content="Services" Tag="&#xE713;"/>
              <Button x:Name="navPrinters"  Style="{StaticResource Nav}" Content="Printers" Tag="&#xE749;"/>
              <Button x:Name="navLogs"      Style="{StaticResource Nav}" Content="Logs and Events" Tag="&#xE7C3;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="MAINTAIN"/>
              <Button x:Name="navRepair"    Style="{StaticResource Nav}" Content="System Repair" Tag="&#xE90F;"/>
              <Button x:Name="navCleanup"   Style="{StaticResource Nav}" Content="Disk Cleanup" Tag="&#xE74D;"/>
              <Button x:Name="navOptimize"  Style="{StaticResource Nav}" Content="Optimize" Tag="&#xE945;"/>
              <TextBlock Style="{StaticResource NavSection}" Text="REPORT"/>
              <Button x:Name="navReport"    Style="{StaticResource Nav}" Content="Report" Tag="&#xE9F9;"/>
            </StackPanel>
          </ScrollViewer>
          <Border Grid.Row="1" BorderBrush="#1B1F2A" BorderThickness="0,1,0,0" Padding="20,12">
            <StackPanel Orientation="Horizontal">
              <Ellipse Width="8" Height="8" Fill="{StaticResource Ok}" VerticalAlignment="Center"/>
              <TextBlock x:Name="sideHost" Margin="9,0,0,0" Foreground="#8B93A7" FontSize="12" VerticalAlignment="Center"/>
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
              <Button x:Name="btnTopStop"    Style="{StaticResource Danger}" Content="Stop Task" Margin="0,0,8,0" Visibility="Collapsed"
                      ToolTip="Cancel the running background task (SFC/DISM/ping, etc.)."/>
              <Button x:Name="btnTopRefresh" Style="{StaticResource Ghost}"  Content="Refresh" Margin="0,0,8,0"/>
              <Button x:Name="btnTopExport"  Style="{StaticResource Action}" Content="Export Report" Margin="0"/>
            </StackPanel>
          </DockPanel>
        </Border>

        <Grid Grid.Row="1" Margin="24,4,24,16">

        <!-- Dashboard -->
        <Grid x:Name="pgDashboard">
          <WrapPanel x:Name="dashCards"/>
        </Grid>

        <!-- Network -->
        <Grid x:Name="pgNetwork" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <TextBlock Text="Target:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="netTarget" Width="200" Height="30" VerticalContentAlignment="Center" Text="8.8.8.8" Margin="0,0,10,8"/>
            <TextBlock Text="Count:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="netCount" Width="52" Height="30" VerticalContentAlignment="Center" Text="4" Margin="0,0,10,8"
                     ToolTip="Number of echo requests (ping -n), 1-10000. Ignored when Continuous is on."/>
            <CheckBox x:Name="netCont" Content="Continuous (-t)" VerticalAlignment="Center" Margin="0,0,14,8"
                      ToolTip="Ping until you press Stop (ping -t)."/>
            <Button x:Name="btnPing"  Style="{StaticResource Action}" Content="Ping"/>
            <Button x:Name="btnTrace" Style="{StaticResource Action}" Content="Traceroute"/>
            <Button x:Name="btnDns"   Style="{StaticResource Action}" Content="DNS Lookup"/>
            <Button x:Name="btnStop"  Style="{StaticResource Danger}" Content="Stop" IsEnabled="False"
                    ToolTip="Stop the running network task (e.g. a continuous ping)."/>
            <Button x:Name="btnAdapters" Style="{StaticResource Ghost}" Content="Adapters"/>
            <Button x:Name="btnFlush" Style="{StaticResource Ghost}" Content="Flush DNS"/>
            <Button x:Name="btnReliability" Style="{StaticResource Ghost}" Content="Reliability Monitor"
                    ToolTip="Open Windows Reliability Monitor (perfmon /rel)."/>
            <Button x:Name="btnNetClear" Style="{StaticResource Ghost}" Content="Clear"/>
          </WrapPanel>
          <TextBox Grid.Row="2" x:Name="netOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#D1FAE5" Padding="10"/>
        </Grid>

        <!-- Health -->
        <Grid x:Name="pgHealth" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnBattery"   Style="{StaticResource Action}" Content="Battery and Capacity"/>
            <Button x:Name="btnHardware"  Style="{StaticResource Action}" Content="Hardware"/>
            <Button x:Name="btnGpu"       Style="{StaticResource Action}" Content="GPU"/>
            <Button x:Name="btnDiskHealth" Style="{StaticResource Action}" Content="Disk Health (SMART)"/>
            <Button x:Name="btnProblemDev" Style="{StaticResource Action}" Content="Problem Devices"/>
            <Button x:Name="btnCrashHist"  Style="{StaticResource Action}" Content="Crash History"/>
            <Button x:Name="btnTopProc"   Style="{StaticResource Ghost}"  Content="Top Processes"/>
            <Button x:Name="btnSoftware"  Style="{StaticResource Ghost}"  Content="Installed Software"/>
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="14,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="healthFilter" Width="200" Height="30" VerticalContentAlignment="Center"
                     ToolTip="Filters the rows of the list views (software, processes, GPU, disk, devices, crashes)."/>
          </WrapPanel>
          <Grid Grid.Row="2">
            <TextBox x:Name="healthOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
            <DataGrid x:Name="healthGrid" Visibility="Collapsed"/>
            <ScrollViewer x:Name="healthKvScroll" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="healthKv"/>
            </ScrollViewer>
          </Grid>
        </Grid>

        <!-- Device and Compliance -->
        <Grid x:Name="pgDevice" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnEnroll"     Style="{StaticResource Action}" Content="Enrollment and Identity"/>
            <Button x:Name="btnBitlocker"  Style="{StaticResource Action}" Content="BitLocker"/>
            <Button x:Name="btnWinUpdate"  Style="{StaticResource Action}" Content="Windows Update"/>
            <Button x:Name="btnPendReboot" Style="{StaticResource Ghost}"  Content="Pending Reboot Check"/>
          </WrapPanel>
          <Grid Grid.Row="2">
            <TextBox x:Name="deviceOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
            <DataGrid x:Name="deviceGrid" Visibility="Collapsed"/>
            <ScrollViewer x:Name="deviceKvScroll" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="deviceKv"/>
            </ScrollViewer>
          </Grid>
        </Grid>

        <!-- Services -->
        <Grid x:Name="pgServices" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="svcFilter" Width="200" Height="30" VerticalContentAlignment="Center"/>
            <Button x:Name="btnSvcRefresh" Style="{StaticResource Ghost}"  Content="Load" Margin="10,0,8,0"/>
            <Button x:Name="btnSvcStart"   Style="{StaticResource Action}" Content="Start"/>
            <Button x:Name="btnSvcStop"    Style="{StaticResource Action}" Content="Stop"/>
            <Button x:Name="btnSvcRestart" Style="{StaticResource Action}" Content="Restart"/>
          </StackPanel>
          <DataGrid Grid.Row="2" x:Name="svcGrid"/>
        </Grid>

        <!-- Printers -->
        <Grid x:Name="pgPrinters" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="1" x:Name="printerSpool" Margin="0,0,0,10" FontSize="13" Foreground="{DynamicResource TextPrimary}"/>
          <WrapPanel Grid.Row="2" Margin="0,0,0,10">
            <Button x:Name="btnPrintersLoad" Style="{StaticResource Action}" Content="Load Printers"/>
            <Button x:Name="btnPrintQueue"   Style="{StaticResource Action}" Content="Print Queue"/>
            <Button x:Name="btnTestPage"     Style="{StaticResource Ghost}"  Content="Print Test Page"/>
            <Button x:Name="btnRestartSpool" Style="{StaticResource Action}" Content="Restart Spooler"/>
            <Button x:Name="btnClearJobs"    Style="{StaticResource Danger}" Content="Clear Stuck Jobs"/>
          </WrapPanel>
          <DataGrid Grid.Row="3" x:Name="printerGrid"/>
        </Grid>

        <!-- Logs -->
        <Grid x:Name="pgLogs" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,10">
            <ComboBox x:Name="logType" Width="220" Height="30" SelectedIndex="0" VerticalContentAlignment="Center">
              <ComboBoxItem Content="System errors (last 50)"/>
              <ComboBoxItem Content="Application errors (last 50)"/>
              <ComboBoxItem Content="System warnings (last 30)"/>
              <ComboBoxItem Content="Failed logins (4625)"/>
              <ComboBoxItem Content="BSOD / critical (41,1001)"/>
              <ComboBoxItem Content="Application crashes (1000)"/>
            </ComboBox>
            <Button x:Name="btnLogLoad" Style="{StaticResource Action}" Content="Load" Margin="10,0,16,0"/>
            <TextBlock Text="Filter:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
            <TextBox x:Name="logFilter" Width="240" Height="30" VerticalContentAlignment="Center"/>
            <TextBlock x:Name="logCount" VerticalAlignment="Center" Margin="12,0,0,0" Foreground="{DynamicResource TextMuted}" FontSize="12"/>
          </StackPanel>
          <DataGrid Grid.Row="2" x:Name="logGrid"/>
        </Grid>

        <!-- Repair -->
        <Grid x:Name="pgRepair" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <TextBlock Grid.Row="1" x:Name="repairAdminWarn" Margin="0,0,0,10" FontSize="12"/>
          <WrapPanel Grid.Row="2" Margin="0,0,0,10">
            <Button x:Name="btnSfc"        Style="{StaticResource Action}" Content="SFC /scannow"/>
            <Button x:Name="btnDismCheck"  Style="{StaticResource Action}" Content="DISM CheckHealth"/>
            <Button x:Name="btnDismScan"   Style="{StaticResource Action}" Content="DISM ScanHealth"/>
            <Button x:Name="btnDismRestore" Style="{StaticResource Danger}" Content="DISM RestoreHealth"/>
            <Button x:Name="btnTcpReset"   Style="{StaticResource Ghost}"  Content="Reset TCP/IP"/>
            <Button x:Name="btnWinsock"    Style="{StaticResource Ghost}"  Content="Reset Winsock"/>
            <Button x:Name="btnLicense"    Style="{StaticResource Ghost}"  Content="License Status"/>
          </WrapPanel>
          <TextBox Grid.Row="3" x:Name="repairOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#D1FAE5" Padding="10"/>
        </Grid>

        <!-- Cleanup -->
        <Grid x:Name="pgCleanup" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
          <StackPanel Grid.Row="1" Margin="0,0,0,10">
            <CheckBox x:Name="ckUserTemp" Content="User temp (%TEMP%)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWinTemp"  Content="Windows temp (C:\Windows\Temp)" Margin="0,3" IsChecked="True"/>
            <CheckBox x:Name="ckWuCache"  Content="Windows Update cache" Margin="0,3"/>
            <CheckBox x:Name="ckThumbs"   Content="Thumbnail cache" Margin="0,3"/>
            <CheckBox x:Name="ckPrefetch" Content="Prefetch files" Margin="0,3"/>
            <CheckBox x:Name="ckRecycle"  Content="Empty Recycle Bin" Margin="0,3"/>
          </StackPanel>
          <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,0,0,10">
            <Button x:Name="btnCalcSizes" Style="{StaticResource Ghost}"  Content="Calculate Sizes"/>
            <Button x:Name="btnClean"     Style="{StaticResource Danger}" Content="Clean Selected"/>
            <Button x:Name="btnCleanmgr"  Style="{StaticResource Ghost}"  Content="Windows Disk Cleanup"/>
          </StackPanel>
          <TextBox Grid.Row="3" x:Name="cleanOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#FEF3C7" Padding="10"/>
        </Grid>

        <!-- Optimize -->
        <Grid x:Name="pgOptimize" Visibility="Collapsed">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="160"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
          </Grid.RowDefinitions>
          <WrapPanel Grid.Row="1" Margin="0,0,0,10">
            <Button x:Name="btnTriage"   Style="{StaticResource Action}" Content="Run Slowness Triage"/>
            <Button x:Name="btnQuickOpt" Style="{StaticResource Danger}" Content="Quick Optimize (clean caches)"/>
          </WrapPanel>
          <TextBox Grid.Row="2" x:Name="optimizeOut" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                   VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#D1FAE5" Padding="10" Margin="0,0,0,14"/>
          <DockPanel Grid.Row="3" Margin="0,0,0,8" LastChildFill="False">
            <TextBlock Text="Startup Manager" DockPanel.Dock="Left" VerticalAlignment="Center"
                       Foreground="{DynamicResource TextPrimary}" FontWeight="SemiBold" FontSize="15"/>
            <TextBox x:Name="startupFilter" DockPanel.Dock="Left" Width="180" Height="28" Margin="14,0,0,0"
                     VerticalContentAlignment="Center" ToolTip="Filter startup entries by name, location or command."/>
            <Button x:Name="btnStartupEnable"  Style="{StaticResource Ghost}"  Content="Enable Selected"  DockPanel.Dock="Right"/>
            <Button x:Name="btnStartupDisable" Style="{StaticResource Action}" Content="Disable Selected" DockPanel.Dock="Right"/>
            <Button x:Name="btnStartupLoad"    Style="{StaticResource Ghost}"  Content="Load"             DockPanel.Dock="Right"/>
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

        <!-- Report -->
        <Grid x:Name="pgReport" Visibility="Collapsed">
          <StackPanel>
            <StackPanel Orientation="Horizontal" Margin="0,0,0,8">
              <TextBlock Text="Ticket #:" VerticalAlignment="Center" Margin="0,0,8,0" Foreground="{DynamicResource TextPrimary}"/>
              <TextBox x:Name="txtTicket" Width="180" Height="30" VerticalContentAlignment="Center"/>
            </StackPanel>
            <TextBlock Text="Notes (included in report and clipboard summary):" Foreground="{DynamicResource TextPrimary}" Margin="0,0,0,4"/>
            <TextBox x:Name="txtNotes" Height="64" TextWrapping="Wrap" AcceptsReturn="True"
                     VerticalScrollBarVisibility="Auto" Margin="0,0,0,10"/>
            <WrapPanel Margin="0,0,0,10">
              <Button x:Name="btnCollect"     Style="{StaticResource Action}" Content="Collect Full Diagnostics"/>
              <Button x:Name="btnGenReport"   Style="{StaticResource Action}" Content="Generate HTML Report"/>
              <Button x:Name="btnBundle"      Style="{StaticResource Action}" Content="Export Handover Bundle (ZIP)"
                      ToolTip="One ZIP on the Desktop: report + dsregcmd + gpresult + ipconfig + connections + recent errors + action log, for the ticket."/>
              <Button x:Name="btnCopySummary" Style="{StaticResource Action}" Content="Copy Summary to Clipboard"/>
              <Button x:Name="btnBaseline"    Style="{StaticResource Ghost}"  Content="Capture Baseline"/>
              <Button x:Name="btnCompare"     Style="{StaticResource Ghost}"  Content="Compare Now"/>
              <Button x:Name="btnOpenLog"     Style="{StaticResource Ghost}"  Content="Open Action Log"/>
              <Button x:Name="btnQuickAssist" Style="{StaticResource Ghost}"  Content="Quick Assist"/>
              <Button x:Name="btnMsra"        Style="{StaticResource Ghost}"  Content="Remote Assistance"/>
            </WrapPanel>
            <TextBox x:Name="reportOut" Height="280" FontFamily="Consolas" FontSize="12" IsReadOnly="True"
                     VerticalScrollBarVisibility="Auto" Background="#0B0F19" Foreground="#E0E7FF" Padding="10"/>
          </StackPanel>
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
    Device    = & $ctl "pgDevice";    Services = & $ctl "pgServices"; Logs  = & $ctl "pgLogs"
    Repair    = & $ctl "pgRepair";    Cleanup = & $ctl "pgCleanup";  Report = & $ctl "pgReport"
    Optimize  = & $ctl "pgOptimize";  Printers = & $ctl "pgPrinters"
}

# ------ grid detail: full-text hover tooltips + hidden helper columns ----------------------------------------------------------------------------------------------------------------------------------------------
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
foreach ($gn in 'healthGrid','deviceGrid','svcGrid','printerGrid','logGrid','startupGrid') {
    $g = & $ctl $gn; if ($g) { Enable-GridDetail $g }
}

# ------ UI helpers ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Set-Status ($text) { (& $ctl "statusText").Text = $text }

$script:navMap = @{
    Dashboard=(& $ctl "navDashboard"); Network=(& $ctl "navNetwork"); Health=(& $ctl "navHealth")
    Device=(& $ctl "navDevice"); Services=(& $ctl "navServices"); Printers=(& $ctl "navPrinters")
    Logs=(& $ctl "navLogs"); Repair=(& $ctl "navRepair"); Cleanup=(& $ctl "navCleanup")
    Optimize=(& $ctl "navOptimize"); Report=(& $ctl "navReport")
}
$script:titleMap = @{
    Dashboard='Dashboard'; Network='Network'; Health='System Health'; Device='Device and Compliance'
    Services='Services'; Printers='Printers'; Logs='Logs and Events'; Repair='System Repair'
    Cleanup='Disk Cleanup'; Optimize='Optimize'; Report='Report'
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

# Stat card: muted uppercase label, large value, subtitle, threshold-coloured progress bar.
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
        $t3.Text = [string]$subtitle; $t3.FontSize = 11.5; $t3.Foreground = $script:T.TextMuted; $t3.Margin = "0,2,0,0"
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

function Refresh-Dashboard {
    Set-Status "Loading dashboard..."
    (& $ctl "dashCards").Children.Clear()
    $s = Get-SystemSummary
    $disk = Get-DiskInfo | Where-Object Drive -eq "C" | Select-Object -First 1
    $bat  = Get-BatteryInfo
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
    Set-Status "Ready"
}

# ------ key-value cards + pills (info panels) ----------------------------------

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

# Add a key/value row; if $level given the value renders as a coloured pill.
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

# Show exactly one of a page's three info panes (text / grid / kv), collapsing
# the others. Relies on the naming convention <prefix>Out / <prefix>Grid /
# <prefix>KvScroll / <prefix>Kv shared by the Health and Device pages.
function Show-InfoPane ($prefix, $mode) {
    (& $ctl "${prefix}Out").Visibility      = if ($mode -eq 'Text') { 'Visible' } else { 'Collapsed' }
    (& $ctl "${prefix}Grid").Visibility     = if ($mode -eq 'Grid') { 'Visible' } else { 'Collapsed' }
    (& $ctl "${prefix}KvScroll").Visibility = if ($mode -eq 'Kv')   { 'Visible' } else { 'Collapsed' }
}
# Render a set of KV cards into a page's KV host (hides that page's text/grid).
function Show-KvCards ($prefix, $cards) {
    Show-InfoPane $prefix 'Kv'
    $h = & $ctl "${prefix}Kv"; $h.Children.Clear()
    foreach ($c in $cards) { $h.Children.Add($c) | Out-Null }
}

# Toggle every Stop affordance at once: the Network tab's Stop button and the
# top-bar Stop (visible from any tab, so a Repair SFC/DISM can also be cancelled).
function Set-JobRunning ([bool]$running) {
    $sb = & $ctl "btnStop";    if ($sb) { $sb.IsEnabled = $running }
    $tb = & $ctl "btnTopStop"; if ($tb) { $tb.Visibility = if ($running) { 'Visible' } else { 'Collapsed' } }
}

# Async runner for long ops (keeps UI responsive)
function Invoke-LongOp {
    param([string]$Command, $OutBox, [string]$Label)
    if ($script:jobPs) { Set-Status "A task is already running - press Stop first"; return }
    $OutBox.AppendText("`r`n=== $Label ===`r`n")
    Set-Status "Running: $Label ..."
    Write-ActionLog "Started: $Label"
    Set-JobRunning $true
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $ps.AddScript($Command) | Out-Null
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:jobOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $script:jobIdx = 0; $script:jobBox = $OutBox; $script:jobLabel = $Label
    $script:jobPs = $ps; $script:jobRs = $rs
    $script:jobHandle = $ps.BeginInvoke($inp, $script:jobOut)
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(350)
    $t.Add_Tick({
        while ($script:jobIdx -lt $script:jobOut.Count) {
            $line = $script:jobOut[$script:jobIdx]
            if ($null -ne $line) { $script:jobBox.AppendText($line.ToString() + "`r`n") }
            $script:jobIdx++
        }
        $script:jobBox.ScrollToEnd()
        if ($script:jobHandle.IsCompleted) {
            $script:jobTimer.Stop()
            try { $script:jobPs.EndInvoke($script:jobHandle) } catch {}
            $script:jobPs.Dispose(); $script:jobRs.Close()
            $script:jobPs = $null
            $script:jobBox.AppendText("=== $($script:jobLabel) complete ===`r`n`r`n")
            Set-JobRunning $false
            Set-Status "Ready"
        }
    })
    $script:jobTimer = $t; $t.Start()
}

# Cancel the running long op (used by the Network Stop button; also lets a
# continuous ping -t be ended). Flushes any buffered output, then tears down the
# runspace and clears the single-job slot so the next task can start.
function Stop-LongOp {
    if (-not $script:jobPs) { Set-Status "Nothing to stop"; return }
    try { if ($script:jobTimer) { $script:jobTimer.Stop() } } catch {}
    try { $script:jobPs.Stop() } catch {}
    try {
        while ($script:jobIdx -lt $script:jobOut.Count) {
            $line = $script:jobOut[$script:jobIdx]
            if ($null -ne $line) { $script:jobBox.AppendText($line.ToString() + "`r`n") }
            $script:jobIdx++
        }
    } catch {}
    try { $script:jobPs.Dispose() } catch {}
    try { $script:jobRs.Close() } catch {}
    if ($script:jobBox) {
        $script:jobBox.AppendText("=== $($script:jobLabel) stopped ===`r`n`r`n")
        $script:jobBox.ScrollToEnd()
    }
    $script:jobPs = $null
    Set-JobRunning $false
    Write-ActionLog "Stopped: $($script:jobLabel)"
    Set-Status "Stopped"
}

# ------ wire: navigation ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "navDashboard").Add_Click({ Show-Page "Dashboard"; Refresh-Dashboard })
(& $ctl "navNetwork").Add_Click({ Show-Page "Network" })
(& $ctl "navHealth").Add_Click({ Show-Page "Health" })
(& $ctl "navDevice").Add_Click({ Show-Page "Device" })
(& $ctl "navServices").Add_Click({ Show-Page "Services" })
(& $ctl "navPrinters").Add_Click({ Show-Page "Printers"; Update-SpoolerStatus })
(& $ctl "navLogs").Add_Click({ Show-Page "Logs" })
(& $ctl "navRepair").Add_Click({
    Show-Page "Repair"
    $w = & $ctl "repairAdminWarn"
    if (Test-IsAdmin) { $w.Text = "Running as Administrator - repair operations available."; $w.Foreground = "#2D9D78" }
    else { $w.Text = "NOT running as Administrator - SFC/DISM and resets will fail. Relaunch elevated."; $w.Foreground = "#C0392B" }
})
(& $ctl "navCleanup").Add_Click({ Show-Page "Cleanup" })
(& $ctl "navOptimize").Add_Click({ Show-Page "Optimize" })
(& $ctl "navReport").Add_Click({ Show-Page "Report" })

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
    $g = Get-CimInstance Win32_VideoController | Select-Object Name,
        @{N="VRAM(MB)";E={[math]::Round($_.AdapterRAM/1MB,0)}}, DriverVersion,
        @{N="Resolution";E={"$($_.CurrentHorizontalResolution)x$($_.CurrentVerticalResolution)"}}
    Show-HealthGrid $g
})
(& $ctl "btnTopProc").Add_Click({
    $p = Get-Process | Sort-Object WorkingSet -Descending | Select-Object -First 25 |
        Select-Object Id, ProcessName, @{N="RAM(MB)";E={[math]::Round($_.WorkingSet/1MB,1)}}, CPU
    Show-HealthGrid $p
})
(& $ctl "btnSoftware").Add_Click({
    $sw = @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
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
(& $ctl "healthFilter").Add_TextChanged({ Apply-HealthFilter })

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
    Show-DeviceKv @($c.Card)
    Set-Status "Ready"
})
(& $ctl "btnBitlocker").Add_Click({
    $b = Get-BitLockerInfo
    if (-not $b) { Show-DeviceText "BitLocker data unavailable - run as Administrator (Get-BitLockerVolume needs elevation)."; return }
    Show-DeviceGrid $b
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
    Add-KvRow $c.Stack "Reboot pending" $(if($p.Pending){"YES"}else{"No"}) $(if($p.Pending){'crit'}else{'ok'})
    if ($p.Pending) { foreach ($r in $p.Reasons) { Add-KvRow $c.Stack "Trigger" $r 'warn' } }
    else { Add-KvRow $c.Stack "Flags" "no CBS / WU / file-rename / rename flags set" $null }
    Show-DeviceKv @($c.Card)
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
    if ($svc -and $svc.Status -eq 'Running') { $lbl.Text = "Print Spooler: Running"; $lbl.Foreground = "#2D9D78" }
    elseif ($svc) { $lbl.Text = "Print Spooler: $($svc.Status)"; $lbl.Foreground = "#C0392B" }
    else { $lbl.Text = "Print Spooler: not found"; $lbl.Foreground = "#C0392B" }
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
    }
    $script:logData = @($data)
    Apply-LogFilter
    Set-Status "Loaded $(@($script:logData).Count) entries"
})

(& $ctl "logFilter").Add_TextChanged({ Apply-LogFilter })

# ------ wire: repair ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

# Data-driven: each repair op is a button + command + label + optional confirm prompt.
$repairOps = @(
    @{ Btn='btnSfc';        Cmd='sfc /scannow';                              Label='SFC /scannow';      Confirm=$null }
    @{ Btn='btnDismCheck';  Cmd='DISM /Online /Cleanup-Image /CheckHealth';  Label='DISM CheckHealth';  Confirm=$null }
    @{ Btn='btnDismScan';   Cmd='DISM /Online /Cleanup-Image /ScanHealth';   Label='DISM ScanHealth';   Confirm=$null }
    @{ Btn='btnDismRestore';Cmd='DISM /Online /Cleanup-Image /RestoreHealth';Label='DISM RestoreHealth';Confirm='Run DISM /RestoreHealth? Takes 10-30 min and needs internet.' }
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

# ------ wire: cleanup ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "btnCalcSizes").Add_Click({
    $o = & $ctl "cleanOut"; $o.Text = "Calculating...`r`n"
    $o.AppendText(("  User Temp        : {0} MB`r`n" -f (Get-FolderSizeMB $env:TEMP)))
    $o.AppendText(("  Windows Temp     : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\Temp")))
    $o.AppendText(("  WU Cache         : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\SoftwareDistribution\Download")))
    $o.AppendText(("  Prefetch         : {0} MB`r`n" -f (Get-FolderSizeMB "C:\Windows\Prefetch")))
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
    if ([System.Windows.MessageBox]::Show("Quick Optimize clears temp, Windows Update cache, thumbnails, prefetch, empties the Recycle Bin and flushes DNS. Caches only - no user files. Continue?","Quick Optimize","YesNo","Warning") -ne "Yes") { return }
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
    $btn = & $ctl "btnCollect"
    $btn.IsEnabled = $false   # guard against re-entrant clicks while collecting
    Set-Status "Collecting full diagnostics..."
    (& $ctl "reportOut").Text = "Collecting full diagnostics (system, enrollment, BitLocker, updates, disk health, problem devices, crashes)...`r`nThe window may pause for a few seconds while the event logs are read.`r`n"
    # Defer the (synchronous, event-log-heavy) collection so the status text and
    # disabled button paint first instead of the window appearing frozen.
    $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{
        try {
            Collect-FullDiagnostics
            $d = $script:DIAG
            $o = & $ctl "reportOut"
            $o.AppendText("Done at $($d.CollectedAt.ToString('HH:mm:ss')).`r`n`r`n")
            $o.AppendText("  Azure AD joined : $($d.Enrollment.AzureAdJoined)`r`n")
            $o.AppendText("  Reboot pending  : $(if($d.PendingReboot.Pending){'YES'}else{'No'})`r`n")
            $o.AppendText("  BitLocker vols  : $($d.BitLocker.Count)`r`n")
            $o.AppendText("  Update failures : $($d.Updates.Failures.Count)`r`n")
            $o.AppendText("  Problem devices : $($d.ProblemDevices.Count)`r`n")
            $o.AppendText("  Crash records   : $($d.Crashes.Count)`r`n`r`n")
            $o.AppendText("Now click 'Generate HTML Report' for the full document, or 'Copy Summary' for a ticket paste.`r`n")
            Set-Status "Diagnostics collected"
        } catch {
            Set-Status "Collect failed: $($_.Exception.Message)"
        } finally {
            $btn.IsEnabled = $true
        }
    }) | Out-Null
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
    $btn = & $ctl "btnBundle"; $btn.IsEnabled = $false
    $ticket = (& $ctl "txtTicket").Text; $notes = (& $ctl "txtNotes").Text
    Set-Status "Building handover bundle..."
    (& $ctl "reportOut").Text = "Building handover bundle (report, dsregcmd, gpresult, ipconfig, connections, recent errors, action log)...`r`nThis can take ~10-20s while gpresult / dsregcmd run.`r`n"
    # Deferred off the click (like Collect) so the status paints and the window
    # stays responsive while the native captures run. True off-thread is Iter 5.
    $win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [action]{
        try {
            $zip = Export-HandoverBundle $ticket $notes
            (& $ctl "reportOut").AppendText("`r`nBundle saved to:`r`n$zip`r`n")
            Write-ActionLog "Exported handover bundle: $zip"
            Start-Process explorer.exe "/select,`"$zip`""
            Set-Status "Handover bundle ready"
        } catch {
            Set-Status "Bundle failed: $($_.Exception.Message)"
            (& $ctl "reportOut").AppendText("`r`nFailed: $($_.Exception.Message)`r`n")
        } finally { $btn.IsEnabled = $true }
    }) | Out-Null
})

(& $ctl "btnOpenLog").Add_Click({
    if (Test-Path $script:LogFile) { Start-Process notepad.exe $script:LogFile }
    else { Set-Status "No action log yet - created on first action ($script:LogFile)" }
})
(& $ctl "btnQuickAssist").Add_Click({
    try { Start-Process quickassist.exe; Write-ActionLog "Launched Quick Assist"; Set-Status "Launched Quick Assist" }
    catch { Set-Status "Quick Assist not available (add via Optional Features): $($_.Exception.Message)" }
})
(& $ctl "btnMsra").Add_Click({
    try { Start-Process msra.exe; Write-ActionLog "Launched Remote Assistance (msra)"; Set-Status "Launched Remote Assistance" }
    catch { Set-Status "msra not available: $($_.Exception.Message)" }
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
        'Optimize'  { Load-StartupItems }
        default     { Set-Status "Nothing to refresh on this page" }
    }
})

(& $ctl "btnTopExport").Add_Click({
    Export-Report | Out-Null
    Set-Status "Report exported to Desktop"
})

# ------ startup ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "hdrInfo").Text  = "$env:COMPUTERNAME  /  $env:USERNAME   -   v$VERSION"
(& $ctl "sideHost").Text = $env:COMPUTERNAME
(& $ctl "statusRight").Text = if (Test-IsAdmin) { "Administrator" } else { "Standard user" }
# Surface the action-log path in the app (hover the status text) and record start.
(& $ctl "statusText").ToolTip = "Action log: $script:LogFile"
Write-ActionLog "ITMT Enterprise v$VERSION started (elevated=$(Test-IsAdmin))"
# Show the elevate button only when not running as admin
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

$win.ShowDialog() | Out-Null
