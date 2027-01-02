# ITMT shared data module - live reads and the safe cleanup/service actions used by BOTH
# editions and by the headless collector. No WPF/UI. Zero external dependencies.
#
# One copy, on purpose: until Enterprise v5.13 / Personal v1.16 these functions lived
# twice (itmt-ent-data.ps1 and the Personal monolith) and drifted. Edition-specific
# reads live in itmt-ent-data.ps1 / itmt-per-data.ps1, which load after this file.
# tests/check-static.ps1 fails when a function is defined in two modules that load together.

# ------ who is at the screen + output location ---------------------------------
# A technician often elevates with a SEPARATE admin account. ITMT then runs with that
# account's profile, so "Desktop" would be a folder nobody at the screen can see. When
# elevated, compare the owner of this session's explorer.exe with the current account.
# IsOther is only true when they really differ; any failure means "same user".
# Session 0 (SYSTEM task, remoting) has no explorer, so those callers are unaffected.
function Get-SessionUser {
    if ($script:ItmtSessionUser) { return $script:ItmtSessionUser }
    $r = [PSCustomObject]@{ IsOther = $false; Name = "$env:USERDOMAIN\$env:USERNAME"; Desktop = '' }
    if (Test-IsAdmin) {
        try {
            $me    = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            $sn    = (Get-Process -Id $PID).SessionId
            $shell = Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$sn" -ErrorAction Stop |
                Sort-Object CreationDate | Select-Object -First 1
            $sid = if ($shell) { (Invoke-CimMethod -InputObject $shell -MethodName GetOwnerSid -ErrorAction Stop).Sid } else { $null }
            if ($sid -and $sid -ne $me) {
                $prof = "$((Get-ItemProperty "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList\$sid" -ErrorAction Stop).ProfileImagePath)"
                $raw = ''
                $key = [Microsoft.Win32.Registry]::Users.OpenSubKey("$sid\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders")
                if ($key) {
                    # Unexpanded on purpose: %USERPROFILE% would expand to the ADMIN's profile here.
                    $raw = "$($key.GetValue('Desktop', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames))"
                    $key.Close()
                }
                $name = try { (New-Object Security.Principal.SecurityIdentifier($sid)).Translate([Security.Principal.NTAccount]).Value }
                        catch { Split-Path $prof -Leaf }
                $r = [PSCustomObject]@{ IsOther = $true; Name = $name; Desktop = (Resolve-UserDesktopPath $raw $prof) }
            }
        } catch {}
    }
    $script:ItmtSessionUser = $r
    $r
}

# The ONE place generated files go. [Environment]::GetFolderPath follows OneDrive Known
# Folder Move and folder redirection, which a hard-coded "$env:USERPROFILE\Desktop" misses.
# Elevated as a different account: the signed-in user's Desktop, if this account can reach it.
# Falls back to the classic path when the shell has no Desktop (e.g. SYSTEM).
function Get-ItmtDesktop {
    $u = Get-SessionUser
    if ($u.IsOther -and $u.Desktop -and (Test-Path -LiteralPath $u.Desktop -ErrorAction SilentlyContinue)) { return $u.Desktop }
    $d = [Environment]::GetFolderPath('Desktop')
    if ([string]::IsNullOrWhiteSpace($d) -or -not (Test-Path -LiteralPath $d)) {
        $d = Join-Path $env:USERPROFILE 'Desktop'
    }
    $d
}

# ------ system reads -------------------------------------------------------------

function Test-IsAdmin {
    ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-SystemSummary {
    # Each CIM read is guarded so a broken WMI repository degrades to "unavailable"
    # per field instead of throwing and taking down the dashboard / report / collect.
    $cs   = try { Get-CimInstance Win32_ComputerSystem -ErrorAction Stop } catch { $null }
    $os   = try { Get-CimInstance Win32_OperatingSystem -ErrorAction Stop } catch { $null }
    $cpu  = @(try { Get-CimInstance Win32_Processor -ErrorAction Stop } catch { })   # one entry per socket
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
        CPU       = if ($cpu)  { "$($cpu[0].Name)".Trim() } else { 'unavailable' }
        Cores     = if ($cpu)  { "$(($cpu | Measure-Object NumberOfCores -Sum).Sum)C / $(($cpu | Measure-Object NumberOfLogicalProcessors -Sum).Sum)T" } else { 'n/a' }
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
    # No CD/DVD drives: a disc is always 100% full, which is not a problem.
    Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Used -ne $null -and
        ($_.Name.Length -ne 1 -or ([System.IO.DriveInfo]$_.Name).DriveType -ne 'CDRom') } | ForEach-Object {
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
    # Windows 10/11 no longer write these two dates to the registry (Auto Update\Results).
    # The update agent still knows them; it answers in UTC.
    $au = try { (New-Object -ComObject Microsoft.Update.AutoUpdate -ErrorAction Stop).Results } catch { $null }
    $when = { param($t) if ($t -is [datetime] -and $t.Year -gt 2000) { $t.ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { 'not available' } }
    $lastInstall = & $when $au.LastInstallationSuccessDate
    $lastSearch  = & $when $au.LastSearchSuccessDate
    $failures = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WindowsUpdateClient'; Id=20} -MaxEvents 10 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N='Detail';E={$_.Message -replace '\s+',' '}}
    [PSCustomObject]@{ Hotfixes=$hotfix; LastInstall=$lastInstall; LastSearch=$lastSearch; Failures=@($failures) }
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

# ------ hardware + health --------------------------------------------------------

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
    Get-CimInstance Win32_PnPEntity -ErrorAction Stop |
        Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0 } |
        Select-Object @{N='Name';E={ if ($_.Name) { $_.Name } elseif ($_.Description) { $_.Description } else { 'Unknown device' } }}, @{N='ErrorCode';E={$_.ConfigManagerErrorCode}}, @{N='DeviceID';E={$_.DeviceID}}
}

function Get-DriverInventory {
    # Driver inventory (driverquery /v) - the companion to Problem Devices. Async caller.
    @(driverquery /v /fo csv 2>$null | ConvertFrom-Csv |
        Select-Object 'Module Name','Display Name','Driver Type','State','Start Mode','Link Date','Path')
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

# ------ event logs ---------------------------------------------------------------

function Get-CrashHistory {
    $bug = Get-WinEvent -FilterHashtable @{LogName='System'; Id=1001; ProviderName='Microsoft-Windows-WER-SystemErrorReporting'} -MaxEvents 10 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N='Type';E={'BugCheck (BSOD)'}}, @{N='Detail';E={($_.Message -replace '\s+',' ').Substring(0,[Math]::Min(220,($_.Message -replace '\s+',' ').Length))}}
    $unexpected = Get-WinEvent -FilterHashtable @{LogName='System'; Id=41} -MaxEvents 10 -ErrorAction SilentlyContinue |
        Select-Object TimeCreated, @{N='Type';E={'Unexpected shutdown (Kernel-Power 41)'}}, @{N='Detail';E={'Power loss / hard reset'}}
    @($bug) + @($unexpected) | Sort-Object TimeCreated -Descending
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

# The Logs-tab presets, by name. "_Full" carries the untrimmed message for the row
# tooltip (Enable-GridDetail hides "_" columns). An empty log yields no rows.
function Get-LogPreset ([string]$Name) {
    $msg  = @{N='Message'; E={ ("$($_.Message)" -replace '\s+',' ').Trim() }}
    $info = @{N='Info';    E={ $m = ("$($_.Message)" -replace '\s+',' ').Trim(); $m.Substring(0, [Math]::Min(200, $m.Length)) }}
    $full = @{N='_Full';   E={ $_.Message }}
    $std  = @(@{N='TimeGenerated';E={$_.TimeCreated}}, @{N='Source';E={$_.ProviderName}}, @{N='EventID';E={$_.Id}}, $msg, $full)
    switch ($Name) {
        'SystemErrors'   { $max = 50;  $cols = $std; $f = @{LogName='System';      Level=1,2} }
        'AppErrors'      { $max = 50;  $cols = $std; $f = @{LogName='Application'; Level=1,2} }
        'SystemWarnings' { $max = 30;  $cols = $std; $f = @{LogName='System';      Level=3} }
        'FailedLogins'   { $max = 50;  $cols = @('TimeCreated', $info, $full); $f = @{LogName='Security'; Id=4625} }
        'LogonHistory'   { $max = 100; $f = @{LogName='Security'; Id=4624,4634}
                           $cols = @('TimeCreated', @{N='Type';E={ if ($_.Id -eq 4624) {'Logon'} else {'Logoff'} }}, $info, $full) }
        'Critical'       { $max = 20;  $cols = @('TimeCreated', 'Id', 'ProviderName', $msg, $full); $f = @{LogName='System'; Id=41,1001} }
        'AppCrashes'     { $max = 30;  $f = @{LogName='Application'; Id=1000}
                           $cols = @('TimeCreated', @{N='Application';E={$_.Properties[0].Value}}, @{N='Module';E={$_.Properties[3].Value}}, $full) }
        'Whea'           { $max = 30;  $cols = @('TimeCreated', 'Id', @{N='Level';E={$_.LevelDisplayName}}, $msg, $full)
                           $f = @{LogName='System'; ProviderName='Microsoft-Windows-WHEA-Logger'} }
        'DiskErrors'     { $max = 40;  $cols = @('TimeCreated', 'Id', 'ProviderName', $msg, $full); $f = @{LogName='System'; Id=7,11,51,52,98,140} }
        default          { throw "Unknown log preset: $Name" }
    }
    Get-WinEvent -FilterHashtable $f -MaxEvents $max -ErrorAction SilentlyContinue | Select-Object -Property $cols
}

# ------ network ------------------------------------------------------------------

function Get-AdapterText {
    $t  = Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object Status -eq Up |
        Format-Table Name, InterfaceDescription, LinkSpeed, MacAddress -AutoSize | Out-String
    $t += Get-NetIPAddress -ErrorAction SilentlyContinue | Where-Object AddressFamily -eq IPv4 |
        Format-Table InterfaceAlias, IPAddress, PrefixLength -AutoSize | Out-String
    $t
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

function Get-TimeSyncStatus {
    # Windows Time state (w32tm) - clock skew silently breaks Kerberos/SSO. The raw
    # output (source, stratum, last successful sync) is readable as-is.
    (w32tm /query /status 2>&1 | Out-String).Trim()
}

# ------ printers + services ------------------------------------------------------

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

# Clear every queue, then return what is left - one round trip for the Clear Jobs button.
function Reset-PrintQueue {
    $n = Clear-PrintQueue
    [PSCustomObject]@{ Removed = $n; Jobs = @(Get-PrintQueue) }
}

# The actions below throw on failure so Invoke-AsyncRead reports it; the caller confirms
# first. Off-thread: a stubborn service can take 30+ seconds to stop.
function Send-TestPage ([string]$PrinterName) {
    $p = Get-CimInstance Win32_Printer -ErrorAction Stop | Where-Object { $_.Name -eq $PrinterName } | Select-Object -First 1
    if (-not $p) { throw "Printer not found: $PrinterName" }
    $rc = (Invoke-CimMethod -InputObject $p -MethodName PrintTestPage -ErrorAction Stop).ReturnValue
    if ($rc) { throw "PrintTestPage returned code $rc" }
    $PrinterName
}

function Set-ServiceState ([string]$Name, [string]$Action) {
    switch ($Action) {
        'start'   { Start-Service   -Name $Name -ErrorAction Stop }
        'stop'    { Stop-Service    -Name $Name -Force -ErrorAction Stop }
        'restart' { Restart-Service -Name $Name -Force -ErrorAction Stop }
        default   { throw "Unknown service action: $Action" }
    }
    [PSCustomObject]@{ Name = $Name; Action = $Action; Status = "$((Get-Service -Name $Name).Status)" }
}

# ------ startup + slowness triage ------------------------------------------------

# Read StartupApproved flag: odd first byte = Disabled, else Enabled (Task Manager's scheme).
function Get-StartupApprovedState ($key, $name) {
    try {
        $b = (Get-ItemProperty -Path $key -Name $name -ErrorAction Stop).$name
        if ($b -is [byte[]] -and $b.Length -ge 1 -and (($b[0] -band 1) -eq 1)) { 'Disabled' } else { 'Enabled' }
    } catch { 'Enabled' }
}

function Get-StartupItems ([switch]$IncludePackaged) {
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
    if ($IncludePackaged) {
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
    }
    $items | Sort-Object Status, Name
}

# The slowness checks both editions share. Each edition's Get-SlownessTriage wraps this
# with its own startup count and its own extra rows (placed before "Top RAM app").
function Get-SlownessCore ([int]$StartupEnabled, $ExtraRows = @()) {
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
    if ($s.LastBoot) {
        $upDays = ((Get-Date) - $s.LastBoot).Days
        $r += [PSCustomObject]@{ Check='Uptime'; Result=$(if($upDays -gt 14){'WARN'}else{'OK'}); Detail="$upDays days since last boot" }
    }
    $pr = Get-PendingReboot
    $r += [PSCustomObject]@{ Check='Pending reboot'; Result=$(if($pr.Pending){'WARN'}else{'OK'}); Detail=$(if($pr.Pending){$pr.Reasons -join ', '}else{'none'}) }
    $r += [PSCustomObject]@{ Check='Startup apps (enabled)'; Result=$(if($StartupEnabled -gt 15){'WARN'}else{'OK'}); Detail="$StartupEnabled enabled" }
    $dh  = @(Get-DiskHealth)
    $bad = @($dh | Where-Object { (Get-DiskLevel $_.Health) -eq 'crit' })
    $unknown = @($dh | Where-Object { (Get-DiskLevel $_.Health) -eq 'mut' })
    $diskResult = if ($bad.Count) { 'FAIL' } elseif (-not $dh.Count -or $unknown.Count) { 'UNKNOWN' } else { 'OK' }
    $r += [PSCustomObject]@{ Check='Disk health'; Result=$diskResult; Detail=(($dh | ForEach-Object {"$($_.Disk)=$($_.Health)"}) -join '; ') }
    $tmp = (Get-FolderSizeMB $env:TEMP) + (Get-FolderSizeMB "$env:SystemRoot\Temp") + (Get-FolderSizeMB "$env:SystemRoot\SoftwareDistribution\Download")
    $r += [PSCustomObject]@{ Check='Reclaimable temp/cache'; Result=$(if($tmp -gt 1024){'WARN'}else{'OK'}); Detail="$([math]::Round($tmp)) MB" }
    $r += @($ExtraRows)
    $top = Get-Process | Group-Object ProcessName |
        Sort-Object { ($_.Group | Measure-Object WorkingSet -Sum).Sum } -Descending | Select-Object -First 1
    if ($top) {
        $mb = [math]::Round((($top.Group | Measure-Object WorkingSet -Sum).Sum)/1MB)
        $r += [PSCustomObject]@{ Check='Top RAM app'; Result='INFO'; Detail="$($top.Name) ~$mb MB ($($top.Count) procs)" }
    }
    $r
}

# ------ Home page checks -----------------------------------------------------------
# Gather only the facts the picked problem needs, then let Get-HealthFindings (itmt-lib)
# turn them into findings. Read-only. A read that throws lands in Failed.

# Events of one kind in the last N days. "None found" is a result; anything else throws.
function Get-EventsSince ([hashtable]$Filter, [int]$Days) {
    $Filter.StartTime = (Get-Date).AddDays(-$Days)
    try { Get-WinEvent -FilterHashtable $Filter -MaxEvents 200 -ErrorAction Stop }
    catch { if ("$($_.FullyQualifiedErrorId)" -notlike 'NoMatching*') { throw } }
}

function Get-NetFacts {
    $n = @{ Adapter = $false; Internet = $false; Gateway = ''; GatewayOk = $false; Dns = $false }
    $n.Adapter = @(Get-NetAdapter -ErrorAction Stop | Where-Object { "$($_.Status)" -eq 'Up' }).Count -gt 0
    if (-not $n.Adapter) { return $n }
    # Windows' own verdict first (no extra traffic). Some networks block the test it uses,
    # so when it says "no internet" get a second opinion before alarming anyone.
    $n.Internet = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue |
        Where-Object { "$($_.IPv4Connectivity)" -eq 'Internet' -or "$($_.IPv6Connectivity)" -eq 'Internet' }).Count -gt 0
    if (-not $n.Internet) {
        $tcp = New-Object System.Net.Sockets.TcpClient
        try { $n.Internet = $tcp.ConnectAsync('1.1.1.1', 443).Wait(3000) } catch {} finally { $tcp.Close() }
    }
    if ($n.Internet) {
        try { $n.Dns = @([System.Net.Dns]::GetHostAddresses('www.microsoft.com')).Count -gt 0 } catch {}
    } else {
        $n.Gateway = "$((Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop)"
        if ($n.Gateway) { $n.GatewayOk = [bool](Test-Connection -ComputerName $n.Gateway -Count 2 -Quiet -ErrorAction SilentlyContinue) }
    }
    $n
}

function Get-PrintFacts {
    $q = @{ Spooler = "$((Get-Service Spooler -ErrorAction Stop).Status)"; Printers = 0; Offline = @(); Jobs = 0; Stuck = 0 }
    if ($q.Spooler -ne 'Running') { return $q }
    $real = @(Get-Printers | Where-Object { $_ -and $_.Name -notmatch '^(Microsoft (Print to PDF|XPS)|Fax$|OneNote|Send To OneNote)' })
    $q.Printers = $real.Count
    $q.Offline  = @($real | Where-Object { "$($_.Status)" -match 'Offline|Error|PaperOut|PaperJam|DoorOpen|NoToner|NotAvailable' } | ForEach-Object { $_.Name })
    $jobs = @(Get-PrintQueue | Where-Object { $_ })
    $q.Jobs  = $jobs.Count
    $q.Stuck = @($jobs | Where-Object { "$($_.Status)" -match 'Error|Blocked|PaperOut|Offline|UserIntervention' }).Count
    $q
}

function Get-ProblemCheck ([string]$Topic) {
    $plan = @{
        Slow     = @('System','Cpu','Disk','Reboot','Startup','DiskHealth')
        Internet = @('Net')
        Crash    = @('Crashes','AppCrashes','Devices','DiskHealth','Reboot','Updates')
        Print    = @('Print')
        Disk     = @('Disk','Cleanable','DiskHealth')
        SignIn   = @('Net','SignIn','Reboot')
        All      = @('Disk','System','Cpu','Reboot','Startup','DiskHealth','Antivirus','Updates','Net','Crashes','AppCrashes','Devices','Print')
    }
    $checkNames = @{ System='memory'; Cpu='processor load'; Disk='disk space'; Reboot='waiting restart'; Startup='startup apps'
        DiskHealth='disk condition'; Antivirus='antivirus'; Updates='Windows updates'; Net='internet connection'; Crashes='Windows crashes'
        AppCrashes='app crashes'; Devices='devices and drivers'; Print='printing'; Cleanable='temporary files'; SignIn='work sign-in' }
    if (-not $plan.ContainsKey($Topic)) { throw "Unknown check: $Topic" }
    $f = @{ Topic = $Topic; Failed = @() }
    foreach ($step in $plan[$Topic]) {
        try {
            switch ($step) {
                'System' {
                    $s = Get-SystemSummary
                    if (-not $s.LastBoot) { throw 'Win32_OperatingSystem did not answer' }
                    $top = Get-Process | Group-Object ProcessName | ForEach-Object {
                        [PSCustomObject]@{ Name = $_.Name; MB = [math]::Round(($_.Group | Measure-Object WorkingSet64 -Sum).Sum / 1MB) } } |
                        Sort-Object MB -Descending | Select-Object -First 1
                    $f.Ram = @{ Pct = $s.RamPct; App = $top.Name; AppMB = $top.MB }
                    $f.UptimeDays = ((Get-Date) - $s.LastBoot).Days
                }
                'Cpu' {
                    # PID 0 is "Idle"; $PID is ITMT itself, busy with this very check.
                    $c = Get-TopProcessSample -Seconds 2 | Where-Object { $_.Id -ne 0 -and $_.Id -ne $PID } | Select-Object -First 1
                    if (-not $c) { throw 'no process sample' }
                    $f.Cpu = @{ App = $c.Name; Pct = [double]$c.'CPU %' }
                }
                'Disk' {
                    $d = Get-DiskInfo | Where-Object Drive -eq 'C' | Select-Object -First 1
                    if (-not $d) { throw 'drive C: not found' }
                    $f.DiskC = @{ FreeGB = $d.'Free(GB)' }
                }
                'Cleanable'  { $f.CleanableMB = [double](Get-CleanupSizes | Measure-Object MB -Sum).Sum }
                'Reboot'     { $f.Reboot = [bool](Get-PendingReboot).Pending }
                'Startup'    {
                    # Count what the Personal startup list shows (it also has packaged apps).
                    $list = if (Get-Command Get-AllStartupItems -ErrorAction SilentlyContinue) { Get-AllStartupItems } else { Get-StartupItems }
                    $f.Startup = @($list | Where-Object { $_.Status -eq 'Enabled' }).Count
                }
                'DiskHealth' {
                    $dh = @(Get-DiskHealth | Where-Object { $_ })
                    if (-not $dh.Count) { throw 'no disk reported' }
                    $f.DiskUnknown = @($dh | Where-Object { (Get-DiskLevel $_.Health) -eq 'mut' }).Count -gt 0
                    $f.DiskBad = @($dh | Where-Object { (Get-DiskLevel $_.Health) -eq 'crit' } |
                        ForEach-Object { "$(if ($_.Disk) { $_.Disk } else { $_.Model }) ($($_.Health))" })
                }
                'Antivirus' {
                    $a = Get-DefenderStatus
                    if (-not $a) { throw 'no antivirus status' }
                    $f.Antivirus = if ($a.Kind -eq 'ThirdParty') { @{ ThirdParty = ($a.Products -join ', ') } }
                                   else { @{ Enabled = $a.AntivirusEnabled; Realtime = $a.RealTimeProtection; SigAgeDays = $a.SigAgeDays } }
                }
                'Updates' {
                    $h = Get-HotFix -ErrorAction Stop | Where-Object { $_.InstalledOn } | Sort-Object InstalledOn -Descending | Select-Object -First 1
                    if (-not $h) { throw 'no dated update' }
                    $f.UpdateDays = ((Get-Date) - $h.InstalledOn).Days
                }
                'Net'     { $f.Net = Get-NetFacts }
                'Crashes' {
                    $bug = @(Get-EventsSince @{ LogName='System'; ProviderName='Microsoft-Windows-WER-SystemErrorReporting'; Id=1001 } 30).Count
                    $off = @(Get-EventsSince @{ LogName='System'; ProviderName='Microsoft-Windows-Kernel-Power'; Id=41 } 30).Count
                    $f.Bsod = $bug; $f.PowerLoss = $off
                }
                'AppCrashes' {
                    $g = Get-EventsSince @{ LogName='Application'; ProviderName='Application Error'; Id=1000 } 7 |
                        Group-Object { "$($_.Properties[0].Value)" } | Sort-Object Count -Descending | Select-Object -First 1
                    $f.AppCrash = @{ Name = "$($g.Name)"; Times = $(if ($g) { [int]$g.Count } else { 0 }) }
                }
                'Devices' {
                    # 22 = disabled on purpose, 45 = not plugged in right now: neither is a fault.
                    # Named devices first: the user can recognise those.
                    $names = @(Get-ProblemDevices | Where-Object { $_ -and $_.ErrorCode -notin 22, 45 } | ForEach-Object { $_.Name })
                    $f.BadDevices = @($names | Where-Object { $_ -ne 'Unknown device' }) + @($names | Where-Object { $_ -eq 'Unknown device' })
                }
                'Print'  { $f.Print = Get-PrintFacts }
                # Enterprise only: Get-SignInFacts lives in itmt-ent-data.ps1.
                'SignIn' { $f.SignIn = & (Get-Command Get-SignInFacts -ErrorAction Stop) }
            }
        } catch { $f.Failed += $checkNames[$step] }
    }
    Get-HealthFindings $f
}

# ------ cleanup -------------------------------------------------------------------
# Result shape (the HTML report depends on it): Label / Deleted / Skipped / FreedMB / Note.

function Get-FolderSizeMB ($path) {
    if (-not (Test-Path $path)) { return 0 }
    [math]::Round((Get-ChildItem $path -Recurse -Force -ErrorAction SilentlyContinue |
        Measure-Object Length -Sum).Sum / 1MB, 1)
}

function Remove-WithCount {
    param([string]$Path, [string]$Label)
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0; Note="path not found" }
    }
    $before = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
    if ($before.Count -eq 0) {
        return [PSCustomObject]@{ Label=$Label; Deleted=0; Skipped=0; FreedMB=0; Note="already clean" }
    }
    $bytes = ($before | Measure-Object Length -Sum).Sum
    @(Get-ChildItem -LiteralPath $Path -Force -ErrorAction SilentlyContinue) |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    # Count what is really gone: files in use stay behind, and their size was NOT freed.
    $after = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
    $left  = ($after | Measure-Object Length -Sum).Sum
    [PSCustomObject]@{
        Label   = $Label
        Deleted = [math]::Max(0, $before.Count - $after.Count)
        Skipped = $after.Count
        FreedMB = [math]::Max(0, [math]::Round(($bytes - $left) / 1MB, 1))
        Note    = ""
    }
}

function Remove-ThumbnailCache {
    $files = @(Get-ChildItem "$env:LOCALAPPDATA\Microsoft\Windows\Explorer" -Filter "thumbcache_*.db" -ErrorAction SilentlyContinue)
    $bytes = 0; $del = 0; $sk = 0
    foreach ($f in $files) {
        # Explorer keeps most of these open - only count the ones that really went.
        $len = $f.Length
        try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $del++; $bytes += $len } catch { $sk++ }
    }
    [PSCustomObject]@{ Label="Thumbnail Cache"; Deleted=$del; Skipped=$sk; FreedMB=[math]::Round($bytes / 1MB, 1); Note="" }
}

# Run the named cleanup steps in order; emits one result object per step. The caller
# owns the confirmation dialog. Off-thread: the WU cache alone can take a minute.
function Invoke-CleanupSet ([string[]]$Items) {
    foreach ($i in $Items) {
        switch ($i) {
            'UserTemp' { Remove-WithCount -Path $env:TEMP -Label 'User Temp' }
            'WinTemp'  { Remove-WithCount -Path "$env:SystemRoot\Temp" -Label 'Windows Temp' }
            'Prefetch' { Remove-WithCount -Path "$env:SystemRoot\Prefetch" -Label 'Prefetch' }
            'Thumbs'   { Remove-ThumbnailCache }
            'WuCache'  {
                $svc = Get-Service wuauserv -ErrorAction Stop
                $initial = "$($svc.Status)"
                if ($initial -notin 'Running','Stopped' -or $svc.StartType -eq 'Disabled') { throw 'Windows Update state unsafe for cleanup' }
                try {
                    if ($initial -eq 'Running') { Stop-Service wuauserv -ErrorAction Stop }
                    if ((Get-Service wuauserv -ErrorAction Stop).Status -ne 'Stopped') { throw 'Windows Update did not stop' }
                    Remove-WithCount -Path "$env:SystemRoot\SoftwareDistribution\Download" -Label 'WU Cache'
                } finally {
                    if ($initial -eq 'Running') {
                        try {
                            $current = Get-Service wuauserv -ErrorAction Stop
                            if ($current.Status -eq 'StopPending') { $current.WaitForStatus('Stopped',[timespan]::FromSeconds(30)) }
                            if ($current.Status -eq 'Stopped') { Start-Service wuauserv -ErrorAction Stop }
                            if ((Get-Service wuauserv -ErrorAction Stop).Status -ne 'Running') { throw 'service is not running' }
                        } catch { throw "Windows Update restoration failed: $_" }
                    }
                }
            }
            'Recycle'  {
                Clear-RecycleBin -Force -ErrorAction Stop
                [PSCustomObject]@{ Label='Recycle Bin'; Deleted=0; Skipped=0; FreedMB=0; Note='emptied (counts and space unmeasured)' }
            }
            'Dns'      {
                ipconfig /flushdns | Out-Null
                if ($LASTEXITCODE) { throw "DNS flush failed ($LASTEXITCODE)" }
                [PSCustomObject]@{ Label='DNS cache'; Deleted=0; Skipped=0; FreedMB=0; Note='flushed' }
            }
        }
    }
}

function Get-CleanupSizes {
    [PSCustomObject]@{ Label='User Temp';    MB=(Get-FolderSizeMB $env:TEMP); Note='' }
    [PSCustomObject]@{ Label='Windows Temp'; MB=(Get-FolderSizeMB "$env:SystemRoot\Temp"); Note='' }
    [PSCustomObject]@{ Label='WU Cache';     MB=(Get-FolderSizeMB "$env:SystemRoot\SoftwareDistribution\Download"); Note='' }
    [PSCustomObject]@{ Label='Prefetch';     MB=(Get-FolderSizeMB "$env:SystemRoot\Prefetch"); Note='' }
}

# ------ report output ------------------------------------------------------------
# Off-thread entry points for the Report tab. Build-ReportData is edition-specific
# (itmt-ent-data.ps1 / itmt-per-data.ps1) but has one signature, so these are shared.
# All state travels as arguments - the async runspace cannot see the GUI's variables.
function New-ReportFile ($Ticket, $Notes, $Diag, $CleanupStats, [string]$OutDir, [string]$Version) {
    $html = New-ItmtHtmlReport (Build-ReportData $Ticket $Notes $Diag $CleanupStats $Version)
    $path = Join-Path $OutDir "ITMT_Report_$(Get-Date -Format 'yyyyMMdd_HHmmss').html"
    $html | Set-Content -LiteralPath $path -Encoding UTF8 -ErrorAction Stop
    $path
}
function New-ReportSummary ($Ticket, $Notes, $Diag, $CleanupStats, [string]$Version) {
    New-ItmtTicketSummary (Build-ReportData $Ticket $Notes $Diag $CleanupStats $Version)
}
