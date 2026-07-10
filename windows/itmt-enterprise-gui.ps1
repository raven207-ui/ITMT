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

$VERSION   = "5.2"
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
foreach ($m in 'itmt-ent-data.ps1','itmt-ent-xaml.ps1') {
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
foreach ($gn in 'healthGrid','deviceGrid','svcGrid','printerGrid','logGrid') {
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

$win.ShowDialog() | Out-Null
