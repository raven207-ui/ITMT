# ITMT Enterprise GUI - IT Maintenance & Troubleshooting Tool
# Platform: Windows (PowerShell + WPF) | Mode: Enterprise
# Zero external dependencies - WPF ships with .NET Framework on every Win10/11.
#
# This is the ENTRY script. It bootstraps, then dot-sources sibling modules:
#   itmt-lib.ps1          - shared pure renderers + helpers (also used by tests)
#   itmt-ent-data.ps1     - data-gathering functions (WMI/CIM/registry/native)
#   itmt-ent-xaml.ps1     - the window definition ($xaml)
#   itmt-ent-handlers.ps1 - event wiring + tab-local helpers (loaded after the window)
# All must sit next to this script (the package/signing tooling ships them together).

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

$VERSION   = "5.12"
$MODE      = "Enterprise GUI"

# ------ theme state ------------------------------------------------------------
# The shared palette ($script:THEMES), the level->color mappers (Get-PillColors /
# Get-LevelColor) and the threshold classifier (Get-MetricLevel) all live in
# itmt-lib.ps1 - one unit-tested source for both editions (v5.3).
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

# Cleanup results feed the HTML report; log grid cache backs the live filter.
$script:CLEANUP_STATS = [System.Collections.Generic.List[object]]::new()
$script:logData       = @()
$script:DIAG          = $null   # set by the Collect handler (Get-FullDiagnostics, off-thread); feeds report + clipboard
$script:SNAP_A        = $null   # before/after baseline snapshot

# Async job state (streaming long ops)
$script:jobPs = $null; $script:jobRs = $null; $script:jobOut = $null
$script:jobIdx = 0; $script:jobTimer = $null; $script:jobLabel = ""; $script:jobBox = $null; $script:jobHandle = $null

# Async read state (object-returning reads marshalled back to the UI thread) +
# module dir captured here where $PSScriptRoot is valid (it is empty inside event handlers).
$script:ModuleDir  = $PSScriptRoot
$script:readPs = $null; $script:readRs = $null; $script:readOut = $null
$script:readTimer = $null; $script:readHandle = $null; $script:readCallback = $null; $script:readLabel = ""; $script:readButton = $null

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


# ------ modules: data + XAML (dot-sourced; must sit next to this script) -------
foreach ($m in 'itmt-triage.ps1','itmt-ent-data.ps1','itmt-ent-xaml.ps1') {
    $mp = Join-Path $PSScriptRoot $m
    if (-not (Test-Path $mp)) {
        [System.Windows.MessageBox]::Show("Required file not found:`r`n$mp`r`n`r`nRe-extract the full ITMT package.","ITMT - missing file","OK","Error") | Out-Null
        exit 1
    }
    . $mp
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
foreach ($gn in 'healthGrid','deviceGrid','svcGrid','printerGrid','logGrid') {
    $g = & $ctl $gn; if ($g) { Enable-GridDetail $g }
}

# ------ UI helpers ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

function Set-Status ($text) { (& $ctl "statusText").Text = $text }

$script:navMap = @{
    Dashboard=(& $ctl "navDashboard"); Network=(& $ctl "navNetwork"); Health=(& $ctl "navHealth")
    Device=(& $ctl "navDevice"); Services=(& $ctl "navServices"); Printers=(& $ctl "navPrinters")
    Logs=(& $ctl "navLogs"); Repair=(& $ctl "navRepair"); Cleanup=(& $ctl "navCleanup")
    Optimize=(& $ctl "navOptimize"); Report=(& $ctl "navReport"); Triage=(& $ctl "navTriage")
    Monitor=(& $ctl "navMonitor")
}
$script:titleMap = @{
    Dashboard='Dashboard'; Network='Network'; Health='System Health'; Device='Device and Compliance'
    Services='Services'; Printers='Printers'; Logs='Logs and Events'; Repair='System Repair'
    Cleanup='Disk Cleanup'; Optimize='Optimize'; Report='Report'; Triage='Triage'
    Monitor='Live Monitor'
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
    # Live Monitor samples only while its page is visible (v5.12) - entering
    # starts the sampler (unless paused), leaving stops it. Functions are
    # defined later in this file; by first call the window is fully built.
    if ($name -eq 'Monitor') { if ((& $ctl "chkMonRun").IsChecked) { Start-Monitor } }
    else { Stop-Monitor }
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

# One renderer for both data paths (v5.11): the synchronous nav-click refresh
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
            # stderr / cmdlet terminating errors) so a failed op never shows a bare
            # "complete" with no explanation.
            if ($script:jobPs.Streams.Error.Count) {
                foreach ($e in $script:jobPs.Streams.Error) { Add-JobLine "ERROR: $($e.ToString())" }
            }
            if ($jobErr) { Add-JobLine "ERROR: $jobErr" }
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
            if ($null -ne $line) { Add-JobLine $line.ToString() }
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

# Run an object-returning data read OFF the UI thread, then hand the result to a
# UI-thread callback. Keeps the window responsive on slow reads (offline printers,
# powercfg battery report, big event-log/SMART queries). The runspace is self-
# contained: it dot-sources the lib + data module and calls the read by NAME
# (no closures crossing runspaces - CLM-safe). $OnResult builds cards/grids on the
# UI thread. One read at a time; the triggering button is disabled while it runs.
function Invoke-AsyncRead {
    param([string]$FunctionName, [object[]]$Arguments = @(), [scriptblock]$OnResult, [string]$Label, $Button)
    if ($script:readPs) { Set-Status "A read is already running - please wait..."; return }
    Set-Status "Loading: $Label ..."
    $script:readButton = $Button
    if ($Button) { $Button.IsEnabled = $false }
    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    $runner = @'
param($moduleDir, $fn, $fnArgs)
. (Join-Path $moduleDir 'itmt-lib.ps1')
. (Join-Path $moduleDir 'itmt-triage.ps1')
. (Join-Path $moduleDir 'itmt-ent-data.ps1')
& $fn @fnArgs
'@
    $ps.AddScript($runner).AddArgument($script:ModuleDir).AddArgument($FunctionName).AddArgument($Arguments) | Out-Null
    $script:readOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $script:readPs = $ps; $script:readRs = $rs; $script:readCallback = $OnResult; $script:readLabel = $Label
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:readHandle = $ps.BeginInvoke($inp, $script:readOut)
    $t = New-Object System.Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(150)
    $t.Add_Tick({
        if (-not $script:readHandle.IsCompleted) { return }
        $script:readTimer.Stop()
        $data = @()
        try { $script:readPs.EndInvoke($script:readHandle); $data = @($script:readOut) } catch { Set-Status "Read failed: $($_.Exception.Message)" }
        try { $script:readPs.Dispose(); $script:readRs.Close() } catch {}
        $script:readPs = $null
        if ($script:readButton) { $script:readButton.IsEnabled = $true }
        try { if ($script:readCallback) { & $script:readCallback $data } } catch { Set-Status "Render failed: $($_.Exception.Message)" }
        Set-Status "Ready"
    })
    $script:readTimer = $t; $t.Start()
}


# ------ event handlers (dot-sourced now that the window + $ctl exist) ----------
$hp = Join-Path $PSScriptRoot 'itmt-ent-handlers.ps1'
if (-not (Test-Path $hp)) {
    [System.Windows.MessageBox]::Show("Required file not found:`r`n$hp","ITMT - missing file","OK","Error") | Out-Null
    exit 1
}
. $hp
# ------ startup ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------

(& $ctl "hdrInfo").Text  = "$env:COMPUTERNAME  /  $env:USERNAME   -   v$VERSION"
(& $ctl "sideHost").Text = $env:COMPUTERNAME
# The app is always elevated by this point (the hard admin-only gate above exits any
# non-admin session before the window is built).
(& $ctl "statusRight").Text = "Administrator"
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

# ------ dashboard auto-refresh (v5.11) ------------------------------------------
# A dedicated poll slot, deliberately SEPARATE from Invoke-AsyncRead's global
# one-read-at-a-time guard: the background poll must never block - or be blocked
# by - a user-triggered read. One DispatcherTimer tick either starts a poll or
# harvests the finished one (start-or-harvest), so a slow WMI day skips ticks
# instead of stacking runspaces. Effective cadence ~5 s at a 2.5 s tick; paused
# whenever the Dashboard page is hidden or the toggle is off. Silent by design:
# no Set-Status churn, the "updated HH:mm:ss" stamp is the heartbeat.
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
    $runner = @'
param($moduleDir)
. (Join-Path $moduleDir 'itmt-lib.ps1')
. (Join-Path $moduleDir 'itmt-ent-data.ps1')
Get-DashboardSnapshot
'@
    $ps.AddScript($runner).AddArgument($script:ModuleDir) | Out-Null
    $script:dashPollOut = New-Object System.Management.Automation.PSDataCollection[psobject]
    $inp = New-Object System.Management.Automation.PSDataCollection[psobject]; $inp.Complete()
    $script:dashPollPs = $ps; $script:dashPollRs = $rs
    $script:dashPollHandle = $ps.BeginInvoke($inp, $script:dashPollOut)
})
$script:dashTimer.Start()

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

# Window closed: stop the background samplers so no runspace outlives the app.
Stop-Monitor
$script:dashTimer.Stop()
if ($script:dashPollPs) { try { $script:dashPollPs.Stop() } catch {}; try { $script:dashPollPs.Dispose(); $script:dashPollRs.Close() } catch {} }
