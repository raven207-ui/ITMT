# ITMT Enterprise - data-gathering functions. Dot-sourced by itmt-enterprise-gui.ps1.
# Pure reads only (WMI/CIM/registry/native exes); no WPF/UI. Zero external dependencies.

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

