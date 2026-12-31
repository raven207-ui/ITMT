# ITMT Personal - Personal-only data functions (browser caches, app debloat, WiFi
# passwords, public IP, power plans, startup management). Loaded after itmt-lib /
# itmt-triage / itmt-data by the GUI and its async runspaces. No WPF/UI.
# Reads shared with Enterprise live in itmt-data.ps1.

# ------ cleanup -----------------------------------------------------------------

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

# Shared cleanup steps first, then the browser caches (Personal only).
function Invoke-PersonalCleanup ([string[]]$Items, [string[]]$Browsers) {
    Invoke-CleanupSet $Items
    foreach ($b in $Browsers) { if ($b) { Clear-BrowserCache $b } }
}

function Get-DownloadsSizeMB { Get-FolderSizeMB "$env:USERPROFILE\Downloads" }

function Get-PersonalCleanupSizes {
    Get-CleanupSizes
    [PSCustomObject]@{ Label='Chrome Cache';     MB=(Get-FolderSizeMB "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\Cache");  Note='' }
    [PSCustomObject]@{ Label='Edge Cache';       MB=(Get-FolderSizeMB "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\Cache"); Note='' }
    [PSCustomObject]@{ Label='Downloads folder'; MB=(Get-DownloadsSizeMB); Note='(not auto-cleaned - review manually)' }
}

# ------ network + power ---------------------------------------------------------

function Get-FirewallState {
    @(Get-NetFirewallProfile -ErrorAction SilentlyContinue | ForEach-Object { [PSCustomObject]@{ Name = $_.Name; On = ("$($_.Enabled)" -eq 'True') } })
}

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

# ------ apps + software ---------------------------------------------------------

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

function Remove-AppxList ([string[]]$PackageFullNames) {
    $ok = 0; $failed = @()
    foreach ($n in $PackageFullNames) {
        try { Remove-AppxPackage -Package $n -ErrorAction Stop; $ok++ } catch { $failed += $n }
    }
    [PSCustomObject]@{ Removed = $ok; Failed = $failed }
}

# Machine-wide and per-user installs (Enterprise lists machine-wide only).
function Get-SoftwareList {
    @(
        Get-ItemProperty "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
        Get-ItemProperty "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*" -ErrorAction SilentlyContinue
    ) | Where-Object { $_.DisplayName } | Select-Object DisplayName, DisplayVersion, Publisher |
        Sort-Object DisplayName -Unique
}

function Get-HotfixList {
    @(Get-HotFix -ErrorAction SilentlyContinue | Sort-Object InstalledOn -Descending |
        Select-Object @{N='Installed';E={if ($_.InstalledOn) { $_.InstalledOn.ToString('yyyy-MM-dd') } else { '' }}},
                      HotFixID, Description, InstalledBy)
}

function Get-DiskWear {
    foreach ($pd in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)) {
        $c = $pd | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
        [PSCustomObject]@{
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
}

# ------ startup manager + triage --------------------------------------------------

# Startup Manager rows: Run keys, startup folders and packaged (UWP/MSIX) apps.
function Get-AllStartupItems { Get-StartupItems -IncludePackaged }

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

# Enabled, NON-Microsoft scheduled tasks - the persistence spot the Startup Manager
# can't see. \Microsoft\* is Windows' own; hide it.
function Get-TaskAutoruns {
    @(Get-ScheduledTask -ErrorAction Stop |
        Where-Object { $_.State -ne 'Disabled' -and $_.TaskPath -notlike '\Microsoft\*' } |
        ForEach-Object {
            $inf = $_ | Get-ScheduledTaskInfo -ErrorAction SilentlyContinue
            [PSCustomObject]@{ Task = ($_.TaskPath + $_.TaskName); State = "$($_.State)"
                Next = if ($inf.NextRunTime) { $inf.NextRunTime.ToString('yyyy-MM-dd HH:mm') } else { '(on event/trigger)' } }
        } | Sort-Object Task)
}

# Slowness triage: shared checks + the Downloads-folder size.
function Get-SlownessTriage {
    $dl = Get-DownloadsSizeMB
    $extra = @([PSCustomObject]@{ Check='Downloads folder'; Result=$(if($dl -gt 10240){'WARN'}else{'INFO'}); Detail="$([math]::Round($dl/1024,1)) GB (review manually)" })
    $en = @(Get-AllStartupItems | Where-Object Status -eq 'Enabled').Count
    Get-SlownessCore $en $extra
}

# ------ report ------------------------------------------------------------------

function Get-PersonalDiagnostics {
    [ordered]@{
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

# Same signature as Enterprise's (New-ReportFile calls it). Edition='Personal' hides the
# enrollment/BitLocker rows; $Ticket is accepted and ignored.
function Build-ReportData ($Ticket, $Notes, $Diag, $CleanupStats, [string]$Version) {
    @{
        System        = Get-SystemSummary
        Disk          = @(Get-DiskInfo)
        Battery       = Get-BatteryInfo
        Enrollment    = $null
        PendingReboot = Get-PendingReboot
        Diag          = $Diag
        Findings      = @(Get-ProblemCheck 'All')   # same check as Home, run now
        Cleanup       = @($CleanupStats | Where-Object { $_ })
        Ticket        = ''
        Notes         = $Notes
        Version       = $Version
        Edition       = 'Personal'
    }
}
