# ITMT - scheduled silent collect (roadmap M2). Registers an OPT-IN machine task
# that runs the headless collector on a weekly beat AND right after an unexpected
# shutdown (Kernel-Power event 41, 2-minute settle delay), so a machine that
# crashed yesterday already has the evidence zip when the ticket arrives.
#
# Pre-staged evidence, NOT telemetry: zips stay in a local folder
# (ProgramData\ITMT\Collect by default) until a human attaches one to a ticket.
# Nothing leaves the device. Keep-last-N retention prunes old zips.
#
# Deliberately a separate confirm-gated script - never a GUI default. Creating a
# machine task is a write on managed devices; registering needs an elevated
# console and a typed YES (or -Force for scripted deployment).
#
# SECURITY: the task runs as SYSTEM (needed for pre-logon crash collects and the
# fuller elevated reads). A SYSTEM task must never execute user-writable files -
# that is a privilege escalation. Registration therefore REFUSES paths that
# non-admin principals can write to (Program Files is fine, a user profile is
# not) unless -AllowUserWritablePath is passed (home-lab/testing only).
#
# Usage (elevated):
#   .\itmt-collect-schedule.ps1 -Register                 # weekly Mon 09:00 + crash trigger, keep 5
#   .\itmt-collect-schedule.ps1 -Register -DayOfWeek Friday -Time 17:30 -Keep 10
#   .\itmt-collect-schedule.ps1 -Register -NoCrashTrigger
#   .\itmt-collect-schedule.ps1 -Status                   # task + zip inventory (no admin needed)
#   .\itmt-collect-schedule.ps1 -Unregister               # removes the task, leaves the zips
# The task itself runs:  -RunScheduledCollect (collect -> prune -> log; internal).

param(
    [switch]$Register,
    [switch]$Unregister,
    [switch]$Status,
    [switch]$RunScheduledCollect,
    [string]$CollectorPath = '',
    [string]$OutDir = "$env:ProgramData\ITMT\Collect",
    [ValidateRange(1,50)][int]$Keep = 5,
    [ValidateSet('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday')]
    [string]$DayOfWeek = 'Monday',
    [ValidatePattern('^([01]\d|2[0-3]):[0-5]\d$')][string]$Time = '09:00',
    [switch]$NoCrashTrigger,
    [switch]$Force,
    [switch]$AllowUserWritablePath
)

$ErrorActionPreference = 'Stop'
$VERSION   = 'schedule-1.1'
$DEFAULT_OUT = "$env:ProgramData\ITMT\Collect"
$TASK_PATH = '\ITMT\'
$TASK_NAME = 'Scheduled Collect'
$SELF_PATH = $PSCommandPath   # captured here, where it is guaranteed non-empty

function Test-IsAdmin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Find the collector: packaged layout (flat, next to this script) first, then the
# repo layout (this script in tools\, collector in windows\).
function Resolve-Collector {
    if ($CollectorPath) { return (Resolve-Path $CollectorPath).Path }
    foreach ($cand in (Join-Path $PSScriptRoot 'itmt-collect.ps1'),
                      (Join-Path (Split-Path $PSScriptRoot -Parent) 'windows\itmt-collect.ps1')) {
        if (Test-Path $cand) { return (Resolve-Path $cand).Path }
    }
    throw "itmt-collect.ps1 not found (looked next to this script and in ..\windows). Pass -CollectorPath."
}

# True when only admin-tier principals can change $path. ALLOWLIST logic: every
# Allow ACE carrying write/modify rights must belong to SYSTEM, Administrators,
# CREATOR OWNER (only reachable by principals that can already create there) or
# a service SID like TrustedInstaller (S-1-5-80-*). Anything else - including a
# NAMED standard user, the classic script-in-your-own-profile case - fails. So does
# a non-admin OWNER (an owner can always rewrite the ACL). SID-compared, so
# localized Windows doesn't fool it; an unresolvable writer counts as unsafe.
function Test-AdminSid ($id) {
    try { $sid = $id.Translate([System.Security.Principal.SecurityIdentifier]).Value } catch { return $false }
    ('S-1-5-18','S-1-5-32-544','S-1-3-0' -contains $sid) -or $sid -like 'S-1-5-80-*'
}
function Test-AdminOnlyAcl ($path, $writeMask) {
    $acl = Get-Acl -LiteralPath $path
    if (-not (Test-AdminSid $acl.GetOwner([System.Security.Principal.SecurityIdentifier]))) { return $false }
    foreach ($ace in $acl.Access) {
        if ($ace.AccessControlType -ne 'Allow') { continue }
        if (-not ($ace.FileSystemRights -band $writeMask)) { continue }
        if (-not (Test-AdminSid $ace.IdentityReference)) { return $false }
    }
    $true
}
function Test-AdminOnlyPath ($dir) {
    # Primitive write bits ONLY - composites like Modify/FullControl still intersect
    # these, but a composite in the mask itself (FullControl overlaps the READ bits)
    # would make read-only ACEs match and flag everything.
    $write = [System.Security.AccessControl.FileSystemRights]'CreateFiles, CreateDirectories, WriteExtendedAttributes, WriteAttributes, Delete, DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership'
    if (-not (Test-AdminOnlyAcl $dir $write)) { return $false }
    # A script file can carry its own, looser ACL than its folder.
    foreach ($f in (Get-ChildItem -LiteralPath $dir -Filter *.ps1 -File)) {
        if (-not (Test-AdminOnlyAcl $f.FullName $write)) { return $false }
    }
    # Whoever can delete or re-ACL a parent can swap the whole folder. Creating new items
    # next to it is harmless (standard users may do that in C:\), so only these bits count.
    $swap = [System.Security.AccessControl.FileSystemRights]'DeleteSubdirectoriesAndFiles, ChangePermissions, TakeOwnership'
    $up = Split-Path $dir -Parent
    while ($up) {
        if (-not (Test-AdminOnlyAcl $up $swap)) { return $false }
        $up = Split-Path $up -Parent
    }
    $true
}

# ProgramData lets every user create files, so a standard user could plant links or
# files in the folder SYSTEM writes to. Own it as Administrators; users may only read.
function Protect-EvidenceFolder ($dir) {
    if (Test-Path -LiteralPath $dir) {
        if ((Get-Item -LiteralPath $dir -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "$dir is a link, not a folder - refusing to use it." }
    } else { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    $sid = { param($s) New-Object System.Security.Principal.SecurityIdentifier($s) }
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner((& $sid 'S-1-5-32-544'))
    foreach ($g in @('S-1-5-18','FullControl'), @('S-1-5-32-544','FullControl'), @('S-1-5-32-545','ReadAndExecute')) {
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule((& $sid $g[0]), $g[1], 'ContainerInherit, ObjectInherit', 'None', 'Allow')))
    }
    [System.IO.Directory]::SetAccessControl($dir, $acl)
}

function Confirm-OrExit ($what) {
    if ($Force) { return }
    Write-Host $what
    try { $answer = Read-Host "Type YES to continue" } catch { $answer = '' }
    if ($answer -cne 'YES') { Write-Host "Not confirmed - nothing changed. (Scripted use: -Force.)"; exit 1 }
}

function Get-XmlEscaped ($s) { [System.Security.SecurityElement]::Escape($s) }

function New-CollectTaskXml ($collector, $outDir, $keep) {
    # Next occurrence of -DayOfWeek at -Time = the weekly trigger's start boundary.
    $now  = Get-Date
    $days = (([int][DayOfWeek]$DayOfWeek - [int]$now.DayOfWeek) + 7) % 7
    $sb   = $now.Date.AddDays($days) + [TimeSpan]::Parse($Time)
    if ($sb -le $now) { $sb = $sb.AddDays(7) }
    $startBoundary = $sb.ToString("yyyy-MM-dd'T'HH:mm:ss")

    # After a dirty shutdown, wait 2 min so boot settles and the logs are flushed
    # before the collector reads them.
    $eventTrigger = if ($NoCrashTrigger) { '' } else { @"
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='Microsoft-Windows-Kernel-Power'] and EventID=41]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
      <Delay>PT2M</Delay>
    </EventTrigger>
"@ }

    $self = Get-XmlEscaped $script:SELF_PATH
    $col  = Get-XmlEscaped $collector
    $out  = Get-XmlEscaped $outDir
    $wd   = Get-XmlEscaped (Split-Path $collector -Parent)
    $arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File &quot;$self&quot; -RunScheduledCollect -CollectorPath &quot;$col&quot; -OutDir &quot;$out&quot; -Keep $keep"

@"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>ITMT</Author>
    <Description>ITMT scheduled silent collect (M2): pre-staged LOCAL evidence zips - weekly and after an unexpected shutdown (Kernel-Power 41). Nothing leaves the device; keep-last-$keep retention in $out. Remove with itmt-collect-schedule.ps1 -Unregister.</Description>
  </RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>$startBoundary</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByWeek>
        <DaysOfWeek><$DayOfWeek /></DaysOfWeek>
        <WeeksInterval>1</WeeksInterval>
      </ScheduleByWeek>
    </CalendarTrigger>
$eventTrigger
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe</Command>
      <Arguments>$arguments</Arguments>
      <WorkingDirectory>$wd</WorkingDirectory>
    </Exec>
  </Actions>
</Task>
"@
}

# ------ internal: what the scheduled task executes ------------------------------
if ($RunScheduledCollect) {
    $collector = Resolve-Collector
    if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }
    $p = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$collector`"",
                      '-OutDir',"`"$OutDir`"",'-Notes','"Scheduled silent collect (ITMT M2 task)"' `
        -WindowStyle Hidden -Wait -PassThru
    $pruned = 0
    if ($p.ExitCode -eq 0) {
        $old = @(Get-ChildItem (Join-Path $OutDir 'ITMT_Bundle_*.zip') -ErrorAction SilentlyContinue |
                 Sort-Object CreationTime -Descending | Select-Object -Skip $Keep)
        $pruned = $old.Count
        $old | Remove-Item -Force -ErrorAction SilentlyContinue
    }
    $left = @(Get-ChildItem (Join-Path $OutDir 'ITMT_Bundle_*.zip') -ErrorAction SilentlyContinue).Count
    $log  = Join-Path $OutDir 'collect-schedule.log'
    "{0:yyyy-MM-dd HH:mm:ss}  exit={1}  zips={2}  pruned={3}" -f (Get-Date), $p.ExitCode, $left, $pruned |
        Add-Content -Path $log -Encoding UTF8
    # Cap the log so a decade of weekly runs stays trivial.
    if ((Get-Item $log).Length -gt 100KB) {
        Get-Content $log -Tail 200 | Set-Content $log -Encoding UTF8
    }
    exit $p.ExitCode
}

# ------ status (no admin needed) ------------------------------------------------
if ($Status) {
    $task = Get-ScheduledTask -TaskPath $TASK_PATH -TaskName $TASK_NAME -ErrorAction SilentlyContinue
    if (-not $task) {
        Write-Host "Task            : not registered ($TASK_PATH$TASK_NAME)"
    } else {
        $info = $task | Get-ScheduledTaskInfo
        Write-Host "Task            : $TASK_PATH$TASK_NAME  [$($task.State)]"
        Write-Host "Triggers        : $(@($task.Triggers).Count) (weekly$(if (@($task.Triggers).Count -gt 1) {' + crash event'}))"
        Write-Host "Last run        : $($info.LastRunTime)  (result $('0x{0:X}' -f $info.LastTaskResult))"
        Write-Host "Next run        : $($info.NextRunTime)"
    }
    $zips = @(Get-ChildItem (Join-Path $OutDir 'ITMT_Bundle_*.zip') -ErrorAction SilentlyContinue | Sort-Object CreationTime -Descending)
    $mb = [math]::Round(($zips | Measure-Object Length -Sum).Sum / 1MB, 2)
    Write-Host "Evidence folder : $OutDir  ($($zips.Count) zips, $mb MB)"
    $zips | Select-Object -First 5 | ForEach-Object { Write-Host ("  {0:yyyy-MM-dd HH:mm}  {1}" -f $_.CreationTime, $_.Name) }
    $log = Join-Path $OutDir 'collect-schedule.log'
    if (Test-Path $log) { Write-Host "Recent runs:"; Get-Content $log -Tail 3 | ForEach-Object { Write-Host "  $_" } }
    exit 0
}

# ------ unregister ---------------------------------------------------------------
if ($Unregister) {
    if (-not (Test-IsAdmin)) { Write-Host "Unregistering the machine task needs an elevated console."; exit 1 }
    $task = Get-ScheduledTask -TaskPath $TASK_PATH -TaskName $TASK_NAME -ErrorAction SilentlyContinue
    if (-not $task) { Write-Host "Task not registered - nothing to do."; exit 0 }
    Confirm-OrExit "This removes the scheduled task $TASK_PATH$TASK_NAME. Collected zips in $OutDir are left in place."
    Unregister-ScheduledTask -TaskPath $TASK_PATH -TaskName $TASK_NAME -Confirm:$false
    Write-Host "Removed $TASK_PATH$TASK_NAME. Evidence zips remain in $OutDir."
    exit 0
}

# ------ register -----------------------------------------------------------------
if ($Register) {
    if (-not (Test-IsAdmin)) { Write-Host "Registering the machine task needs an elevated console."; exit 1 }
    $collector = Resolve-Collector

    # SYSTEM must never execute what a standard user can rewrite.
    foreach ($dir in (Split-Path $PSCommandPath -Parent), (Split-Path $collector -Parent) | Sort-Object -Unique) {
        if (-not (Test-AdminOnlyPath $dir)) {
            if ($AllowUserWritablePath) {
                Write-Host "WARNING: $dir is writable by non-admin users and the task runs as SYSTEM. Proceeding because -AllowUserWritablePath (testing only - deploy under Program Files)."
            } else {
                Write-Host "REFUSED: $dir is writable by non-admin users, and this task runs as SYSTEM - that is a privilege-escalation hole, not a scheduling detail. Deploy ITMT under a protected path (e.g. C:\Program Files\ITMT) and re-run. (-AllowUserWritablePath overrides for home-lab testing.)"
                exit 1
            }
        }
    }

    $crash = if ($NoCrashTrigger) { 'no' } else { 'yes (Kernel-Power 41, 2-min delay)' }
    Confirm-OrExit @"
This registers machine task $TASK_PATH$TASK_NAME (runs as SYSTEM):
  Weekly        : $DayOfWeek $Time
  Crash trigger : $crash
  Collector     : $collector
  Evidence to   : $OutDir  (keep last $Keep zips, local-only - nothing uploads)
"@
    # Default location: lock it down (parent first, or the parent's owner could swap it).
    # A custom -OutDir is the admin's own choice of permissions; just say so.
    if ($OutDir -eq $DEFAULT_OUT) {
        Protect-EvidenceFolder (Split-Path $OutDir -Parent)
        Protect-EvidenceFolder $OutDir
    } elseif ((Test-Path -LiteralPath $OutDir) -and -not (Test-AdminOnlyPath $OutDir)) {
        Write-Host "WARNING: $OutDir is writable by non-admin users and SYSTEM will write there. Prefer the default ($DEFAULT_OUT)."
    }
    $xml = New-CollectTaskXml $collector $OutDir $Keep
    Register-ScheduledTask -TaskName $TASK_NAME -TaskPath $TASK_PATH -Xml $xml -Force | Out-Null
    Write-Host "Registered $TASK_PATH$TASK_NAME (weekly $DayOfWeek $Time$(if (-not $NoCrashTrigger) {' + crash trigger'}), SYSTEM, keep $Keep)."
    Write-Host "Verify with: .\itmt-collect-schedule.ps1 -Status"
    exit 0
}

Write-Host "itmt-collect-schedule.ps1 ($VERSION) - pick one: -Register | -Unregister | -Status"
exit 1
