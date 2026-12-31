# ITMT Enterprise GUI - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell + WPF) | Mode: Enterprise
# Zero external dependencies - WPF ships with .NET Framework on every Win10/11.
#
# This is the ENTRY script. It bootstraps, then dot-sources sibling modules:
#   itmt-lib.ps1          - pure renderers + validators    (shared, unit-tested)
#   itmt-triage.ps1       - deep triage reads              (shared)
#   itmt-data.ps1         - live reads + cleanup actions   (shared)
#   itmt-ent-data.ps1     - Enterprise-only reads + the handover bundle
#   itmt-ui.ps1           - WPF helpers + async engine     (shared)
#   itmt-ent-xaml.ps1     - the window definition ($xaml)
#   itmt-ent-handlers.ps1 - event wiring + tab-local helpers (loaded after the window)
# All must sit next to this script (the package/signing tooling ships them together).

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml | Out-Null

# Modules. Fail clearly when the package was only partly extracted.
$script:ModuleDir   = $PSScriptRoot
$script:ReadModules = [string[]]('itmt-lib.ps1','itmt-triage.ps1','itmt-data.ps1','itmt-ent-data.ps1')   # loaded by every async runspace too
foreach ($m in ($script:ReadModules + 'itmt-ui.ps1' + 'itmt-ent-xaml.ps1')) {
    $mp = Join-Path $PSScriptRoot $m
    if (-not (Test-Path -LiteralPath $mp)) {
        [System.Windows.MessageBox]::Show("Required file not found:`r`n$mp`r`n`r`nRe-extract the full ITMT package.","ITMT - missing file","OK","Error") | Out-Null
        exit 1
    }
    . $mp
}

$VERSION   = "5.17"
$MODE      = "Enterprise GUI"

# ------ theme state -----------------------------------------------------------
# The shared palette ($script:THEMES), the level->color mappers (Get-PillColors /
# Get-LevelColor) and the threshold classifier (Get-MetricLevel) all live in
# itmt-lib.ps1 - one unit-tested source for both editions (v5.3).
$script:T         = $script:THEMES.Dark
$script:ThemeName = 'Dark'
$script:ThemeFile = Join-Path $env:APPDATA 'ITMT\theme.txt'
$script:ToolViewFile = Join-Path $env:APPDATA 'ITMT\alltools-enterprise.txt'   # 'Show all tools' switch
$script:AllTools = $true                          # default until the user changes it

# Brushes that the XAML references via DynamicResource and we swap at runtime.
$script:ThemeBrushKeys = 'ContentBg','CardBg','CardBorder','TextPrimary','TextMuted','Divider','StatusBg','GridBg','GridAltRow','GridLine'

$script:BrushConv = New-Object System.Windows.Media.BrushConverter

# Cleanup results feed the HTML report; log grid cache backs the live filter.
$script:CLEANUP_STATS = [System.Collections.Generic.List[object]]::new()
$script:logData       = @()
$script:DIAG          = $null   # set by the Collect handler (Get-FullDiagnostics, off-thread); feeds report + clipboard
$script:SNAP_A        = $null   # before/after baseline snapshot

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

# ------ hard admin-only gate (v5.2) -------------------------------------------
# Enterprise is an IT/technician tool: it requires elevation and will not run in a
# standard-user session. If not already elevated, relaunch via UAC and exit this
# instance; if the user cancels or policy blocks elevation, refuse to run (no
# read-only mode). Placed before the window is built, so a non-admin session never
# flashes a window. This does not grant OS privilege - Windows already blocks
# unelevated privileged actions - it enforces the "admin tool" operating policy.
if (-not (Test-IsAdmin)) {
    try {
        Start-Process powershell.exe -Verb RunAs -ArgumentList @(
            '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`""
        ) -ErrorAction Stop
    } catch {
        [System.Windows.MessageBox]::Show(
            "ITMT Enterprise requires administrator rights and could not elevate.`r`n`r`nRelaunch it with 'Run as administrator', or use the (Admin) launcher.",
            "ITMT Enterprise - administrator required", "OK", "Warning") | Out-Null
    }
    exit
}

$reader = New-Object System.Xml.XmlNodeReader $xaml
$win    = [Windows.Markup.XamlReader]::Load($reader)

# Resolve controls
$ctl = {param($n) $win.FindName($n)}
$pages = @{
    Dashboard = & $ctl "pgDashboard"; Network = & $ctl "pgNetwork"; Health = & $ctl "pgHealth"
    Device    = & $ctl "pgDevice";    Services = & $ctl "pgServices"; Logs  = & $ctl "pgLogs"
    Repair    = & $ctl "pgRepair";    Cleanup = & $ctl "pgCleanup";  Report = & $ctl "pgReport"
    Optimize  = & $ctl "pgOptimize";  Printers = & $ctl "pgPrinters"; Triage = & $ctl "pgTriage"
    Monitor   = & $ctl "pgMonitor"
}

# Grid tooltips + hidden "_" helper columns (Enable-GridDetail, itmt-ui.ps1)
foreach ($gn in 'healthGrid','deviceGrid','svcGrid','printerGrid','logGrid') {
    $g = & $ctl $gn; if ($g) { Enable-GridDetail $g }
}

# ------ UI helpers ------------------------------------------------------------

$script:navMap = @{
    Dashboard=(& $ctl "navDashboard"); Network=(& $ctl "navNetwork"); Health=(& $ctl "navHealth")
    Device=(& $ctl "navDevice"); Services=(& $ctl "navServices"); Printers=(& $ctl "navPrinters")
    Logs=(& $ctl "navLogs"); Repair=(& $ctl "navRepair"); Cleanup=(& $ctl "navCleanup")
    Optimize=(& $ctl "navOptimize"); Report=(& $ctl "navReport"); Triage=(& $ctl "navTriage")
    Monitor=(& $ctl "navMonitor")
}
$script:titleMap = @{
    Dashboard='Home'; Network='Internet and network'; Health='This PC'; Device='Work device'
    Services='Windows services'; Printers='Printers'; Logs='Event logs'; Repair='Repair Windows'
    Cleanup='Free up space'; Optimize='Speed up'; Report='Report'; Triage='Deep checks'
    Monitor='Live monitor'
}
$script:currentPage = 'Dashboard'

# ------ home page --------------------------------------------------------------
# Tiles (Key = a Get-ProblemCheck topic), and what a finding's button does: open a page
# and press a button that is already there. Used by Initialize-Home (itmt-ui.ps1).
$script:HOME_TOPICS = @(
    @{ Key='Slow'; Title='PC is slow'; Sub='Apps, memory, disk'; Glyph=0xEC4A; Tip='Checks memory, processor, disk space, startup apps and waiting restarts.' }
    @{ Key='Internet'; Title='No internet'; Sub='Wi-Fi, router, websites'; Glyph=0xE774; Tip='Checks the network adapter, router, internet and website names.' }
    @{ Key='Crash'; Title='It crashes'; Sub='Freezes, blue screens'; Glyph=0xE7BA; Tip='Looks for blue screens, sudden shutdowns, crashing apps and faulty devices.' }
    @{ Key='Print'; Title='Can''t print'; Sub='Printer, stuck jobs'; Glyph=0xE749; Tip='Checks the printing service, printers and stuck documents.' }
    @{ Key='Disk'; Title='Disk is full'; Sub='Free up space'; Glyph=0xEDA2; Tip='Checks free space, temporary files and the condition of the disk.' }
    @{ Key='SignIn'; Title='Can''t sign in'; Sub='Account, network'; Glyph=0xE72E; Tip='Checks the domain trust, Entra ID join, clock service and connection.' }
    @{ Key='All'; Title='Not sure'; Sub='Check everything'; Glyph=0xE9D9; Tip='Runs all the general checks. Takes up to a minute.' }
)
$script:HOME_ACTIONS = @{
    CleanDisk       = @{ Page='Cleanup';  Button='btnCalcSizes' }
    Processes       = @{ Page='Health';   Button='btnTopProc' }
    DiskHealth      = @{ Page='Health';   Button='btnDiskHealth' }
    Devices         = @{ Page='Health';   Button='btnProblemDev' }
    NetAdapters     = @{ Page='Network';  Button='btnAdapters' }
    FlushDns        = @{ Page='Network';  Button='btnFlush' }
    NetConfig       = @{ Page='Triage';   Button='btnNetConfig' }
    CrashDetail     = @{ Page='Triage';   Button='btnCrashDetail' }
    RecurringErrors = @{ Page='Triage';   Button='btnErrorRollup' }
    FullTriage      = @{ Page='Triage';   Button='btnFullTriage' }
    Spooler         = @{ Page='Printers'; Button='btnRestartSpool' }
    ClearJobs       = @{ Page='Printers'; Button='btnClearJobs' }
    Queue           = @{ Page='Printers'; Button='btnPrintQueue' }
    Printers        = @{ Page='Printers'; Button='btnPrintersLoad' }
    Restart         = @{ Page='Device';   Button='btnRestart' }
    Antivirus       = @{ Page='Device';   Button='btnDefender' }
    Updates         = @{ Page='Device';   Button='btnWinUpdate' }
    Enroll          = @{ Page='Device';   Button='btnEnroll' }
    Trust           = @{ Page='Device';   Button='btnTrust' }
    TimeSync        = @{ Page='Device';   Button='btnTimeSync' }
}

function Show-Page ($name) {
    $script:currentPage = $name
    foreach ($k in $pages.Keys) {
        $pages[$k].Visibility = if ($k -eq $name) { "Visible" } else { "Collapsed" }
    }
    foreach ($k in $script:navMap.Keys) {
        $script:navMap[$k].Style = if ($k -eq $name) { $win.Resources["NavActive"] } else { $win.Resources["Nav"] }
    }
    (& $ctl "pageTitle").Text = $script:titleMap[$name]
    Update-ToolNav
    # Live Monitor samples only while its page is visible (v5.12) - entering
    # starts the sampler (unless paused), leaving stops it. Functions are
    # defined later in this file; by first call the window is fully built.
    if ($name -eq 'Monitor') { if ((& $ctl "chkMonRun").IsChecked) { Start-Monitor } }
    else { Stop-Monitor }
}

# ------ live monitor engine (v5.12, M6) ----------------------------------------
# ONE long-lived background runspace streams a sample object per second into a
# PSDataCollection (the Invoke-LongOp streaming idea, but object-shaped); a UI
# timer drains new samples into rolling 60-slot buffers and redraws the four
# Polyline sparklines. Costs nothing while the page is hidden: leaving the page
# stops the runspace. English counter names (inbox Windows is EN on this estate);
# a missing counter degrades that metric to "n/a" instead of killing the loop.
$script:monPs = $null; $script:monRs = $null; $script:monHandle = $null; $script:monOut = $null
$script:monTimer = $null
$MON_SAMPLES = 60
$script:monBuf = @{}
foreach ($m in 'Cpu','Ram','Disk','Net') { $script:monBuf[$m] = New-Object 'System.Collections.Generic.List[double]' }

$script:MonRunner = @'
$totalMB = 0
try { $totalMB = [math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1MB) } catch {}
$paths = '\Processor(_Total)\% Processor Time', '\Memory\Available MBytes',
         '\PhysicalDisk(_Total)\Current Disk Queue Length', '\Network Interface(*)\Bytes Total/sec'
while ($true) {
    $o = [pscustomobject]@{ Cpu = -1.0; Ram = -1.0; Disk = -1.0; Net = -1.0 }
    try {
        $set = Get-Counter -Counter $paths -SampleInterval 1 -MaxSamples 1 -ErrorAction Stop
        foreach ($cs in $set.CounterSamples) {
            if     ($cs.Path -like '*% processor time*') { $o.Cpu = [math]::Round($cs.CookedValue, 1) }
            elseif ($cs.Path -like '*available mbytes*') { if ($totalMB) { $o.Ram = [math]::Round((($totalMB - $cs.CookedValue) / $totalMB) * 100, 1) } }
            elseif ($cs.Path -like '*disk queue*')       { $o.Disk = [math]::Round($cs.CookedValue, 2) }
            elseif ($cs.Path -like '*bytes total/sec*')  { if ($o.Net -lt 0) { $o.Net = 0 }; $o.Net = [math]::Round($o.Net + ($cs.CookedValue / 1KB), 1) }
        }
    } catch { Start-Sleep -Seconds 1 }   # counters briefly unavailable - keep the beat
    $o
}
'@

function Start-Monitor {
    if ($script:monPs) { return }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $ps.AddScript($script:MonRunner) | Out-Null
    $script:monOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:monPs = $ps; $script:monRs = $rs
    $script:monHandle = $ps.BeginInvoke($inp, $script:monOut)
    if ($script:monTimer) { $script:monTimer.Start() }
    (& $ctl "monStatus").Text = "sampling..."
}

function Stop-Monitor {
    if ($script:monTimer) { $script:monTimer.Stop() }
    if (-not $script:monPs) { return }
    try { $script:monPs.Stop() } catch {}
    try { $script:monPs.Dispose(); $script:monRs.Close() } catch {}
    $script:monPs = $null
    (& $ctl "monStatus").Text = "paused"
}

# Redraw one card: current value, peak/scale caption, and the sparkline points
# scaled to the canvas (fixed 0-100 for percentages, recent-peak for the rest).
function Update-MonitorCard ($metric, $valCtl, $peakCtl, $lineCtl, $canvasCtl, $fixedMax, $format) {
    $buf = $script:monBuf[$metric]
    if (-not $buf.Count) { return }
    $cur  = $buf[$buf.Count - 1]
    $peak = ($buf | Measure-Object -Maximum).Maximum
    $max  = if ($fixedMax) { $fixedMax } else { [math]::Max([math]::Ceiling($peak * 1.15), 1) }
    (& $ctl $valCtl).Text  = if ($cur -lt 0) { 'n/a' } else { $format -f $cur }
    (& $ctl $peakCtl).Text = if ($cur -lt 0) { 'counter unavailable' } else { "peak $($format -f $peak)  |  scale 0-$max" }
    $canvas = & $ctl $canvasCtl
    $w = if ($canvas.ActualWidth -gt 10) { $canvas.ActualWidth } else { 406 }
    $h = if ($canvas.ActualHeight -gt 10) { $canvas.ActualHeight } else { 66 }
    $pts = New-Object System.Windows.Media.PointCollection
    for ($i = 0; $i -lt $buf.Count; $i++) {
        $v = [math]::Max($buf[$i], 0)
        $x = $i * ($w / [math]::Max($MON_SAMPLES - 1, 1))
        $y = $h - [math]::Min(($v / $max), 1) * $h
        $pts.Add((New-Object System.Windows.Point($x, $y)))
    }
    (& $ctl $lineCtl).Points = $pts
}

function Update-MonitorCards {
    Update-MonitorCard 'Cpu'  'monCpuVal'  'monCpuPeak'  'plCpu'  'monCpuCanvas'  100   '{0:N1} %'
    Update-MonitorCard 'Ram'  'monRamVal'  'monRamPeak'  'plRam'  'monRamCanvas'  100   '{0:N1} %'
    Update-MonitorCard 'Disk' 'monDiskVal' 'monDiskPeak' 'plDisk' 'monDiskCanvas' $null '{0:N2}'
    Update-MonitorCard 'Net'  'monNetVal'  'monNetPeak'  'plNet'  'monNetCanvas'  $null '{0:N0} KB/s'
    (& $ctl "monStatus").Text = "sampling - $($script:monBuf['Cpu'].Count)/$MON_SAMPLES samples"
}

# ------ key-value cards + pills (info panels) ----------------------------------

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

# ------ event handlers (dot-sourced now that the window + $ctl exist) ----------
$hp = Join-Path $PSScriptRoot 'itmt-ent-handlers.ps1'
if (-not (Test-Path $hp)) {
    [System.Windows.MessageBox]::Show("Required file not found:`r`n$hp","ITMT - missing file","OK","Error") | Out-Null
    exit 1
}
. $hp

# ------ startup ---------------------------------------------------------------

(& $ctl "hdrInfo").Text  = "$env:COMPUTERNAME  /  $env:USERNAME   -   v$VERSION"
(& $ctl "sideHost").Text = $env:COMPUTERNAME
Show-RunningAs
Register-CloseGuard
# Surface the action-log path in the app (hover the status text) and record start.
(& $ctl "statusText").ToolTip = "Action log: $script:LogFile"
Write-ActionLog "ITMT Enterprise v$VERSION started (elevated=True)"

# Global safety net: surface unhandled handler errors instead of crashing the app.
$win.Dispatcher.add_UnhandledException({
    param($s, $e)
    [System.Windows.MessageBox]::Show("Unexpected error:`r`n`r`n$($e.Exception.Message)","ITMT Error","OK","Error") | Out-Null
    try { Set-Status "Error: $($e.Exception.Message)" } catch {}
    $e.Handled = $true
})

Initialize-Home
Initialize-ToolView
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

# Dashboard auto-refresh: one background poll slot, silent, paused off-page (itmt-ui.ps1).
Start-DashAutoRefresh

# ------ live monitor: drain timer + pause toggle (v5.12) -------------------------
# The sampler streams into $script:monOut; this timer moves new samples into the
# rolling buffers and redraws. 700 ms keeps the line moving without wasting ticks.
$script:monTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:monTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$script:monTimer.Add_Tick({
    if (-not $script:monPs -or -not $script:monOut) { return }
    $got = $false
    while ($script:monOut.Count -gt 0) {
        $s = $script:monOut[0]; $script:monOut.RemoveAt(0); $got = $true
        foreach ($m in 'Cpu','Ram','Disk','Net') {
            $script:monBuf[$m].Add([double]$s.$m)
            if ($script:monBuf[$m].Count -gt $MON_SAMPLES) { $script:monBuf[$m].RemoveAt(0) }
        }
    }
    if ($got) { Update-MonitorCards }
})
(& $ctl "chkMonRun").Add_Click({
    if ((& $ctl "chkMonRun").IsChecked -and $script:currentPage -eq 'Monitor') { Start-Monitor } else { Stop-Monitor }
})

$win.ShowDialog() | Out-Null

# Window closed: end every runspace (and native process inside it) so nothing outlives the app.
Stop-Monitor
Stop-Background
