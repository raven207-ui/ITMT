# ITMT GUI driver - runs INSIDE a staged copy of a GUI script, in place of ShowDialog.
# tests/smoke-gui.ps1 stages the copy and starts it; do not run this file directly.
# Shows the real window off-screen, clicks read-only buttons, pumps the dispatcher until
# each background read finishes, and checks what landed on screen. MessageBox and
# Start-Process are replaced by the stage, so nothing blocks and nothing opens.

$script:drvFail = 0
$script:shotDir = $env:ITMT_SHOT_DIR
$isEnt = $MODE -like 'Enterprise*'
function Check ($cond, $msg) {
    if ($cond) { Write-Host "  [PASS] $msg" }
    else {
        $script:drvFail++; Write-Host "  [FAIL] $msg"
        if ($env:GITHUB_ACTIONS) { Write-Host "::error::GUI smoke ($MODE): $($msg -replace '[\r\n]+',' ')" }
    }
}
function Pump ([int]$ms) {
    $script:drvFrame = New-Object System.Windows.Threading.DispatcherFrame
    $script:drvTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:drvTimer.Interval = [TimeSpan]::FromMilliseconds($ms)
    $script:drvTimer.Add_Tick({ $script:drvTimer.Stop(); $script:drvFrame.Continue = $false })
    $script:drvTimer.Start()
    [System.Windows.Threading.Dispatcher]::PushFrame($script:drvFrame)
}
function Wait-Until ([scriptblock]$cond, [int]$sec) {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (-not (& $cond)) { if ($sw.Elapsed.TotalSeconds -gt $sec) { return $false }; Pump 100 }
    $true
}
function Text ($n) { "$((& $ctl $n).Text)" }
function Press ($n) {
    (& $ctl $n).RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
}
# Mistakes in the wiring (misspelled command, null control...) that WPF would swallow.
function Get-WiringError {
    ($Error | Where-Object { "$($_.FullyQualifiedErrorId)" -match '^(CommandNotFoundException|MethodNotFound|InvokeMethodOnNull|PropertyAssignment|PropertyNotFound|NamedParameterNotFound|ParameterArgument|AmbiguousParameterSet|IndexOfNull|CannotIndex|BadExpression|op_)' })
}
# Click, wait for the background work, then require: no failure status, no wiring error.
# $extra is an optional extra condition on the result.
function Test-Button ($n, [scriptblock]$extra = $null, [int]$sec = 90) {
    $Error.Clear(); Set-Status ''   # a stale failure text must not leak into this check
    $thrown = ''
    try { Press $n } catch { $thrown = $_.Exception.Message }
    $done = Wait-Until { -not $script:readPs -and -not $script:jobPs } $sec
    Pump 60
    $st  = Text 'statusText'
    $bug = @(Get-WiringError)
    $why = if ($thrown) { "threw: $thrown" } elseif (-not $done) { "timed out after ${sec}s" }
           elseif ($st -match '^(Failed|Render failed|Error|Still working)') { $st }
           elseif ($bug.Count) { "$($bug[0]) @ $($bug[0].InvocationInfo.ScriptName):$($bug[0].InvocationInfo.ScriptLineNumber)" }
           elseif ($extra -and -not (& $extra)) { "unexpected result (status: $st)" } else { '' }
    Check (-not $why) "$n$(if ($why) { " - $why" })"
}
function Save-Shot ($name) {
    if (-not $script:shotDir) { return }
    try {
        Pump 250
        $w = [int]$win.ActualWidth; $h = [int]$win.ActualHeight
        if ($w -lt 10) { return }
        $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($w, $h, 96, 96, [System.Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($win)
        $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
        $fs = [IO.File]::Create((Join-Path $script:shotDir "$(if ($isEnt) {'enterprise'} else {'personal'})-$name.png"))
        $enc.Save($fs); $fs.Close()
    } catch { Write-Host "  (no screenshot '$name': $($_.Exception.Message))" }
}

Write-Host "`n$MODE v$VERSION - driving the real window"
$win.WindowStartupLocation = 'Manual'; $win.Left = -5000; $win.Top = 0; $win.ShowInTaskbar = $false; $win.ShowActivated = $false
$win.Show()

# --- dashboard: the first background poll fills the tiles ---
Check (Wait-Until { (& $ctl 'dashCards').Children.Count -ge 6 } 60) "dashboard tiles render from the background poll"
Check ((Text 'dashUpdated') -like 'updated*') "dashboard shows its update time"
Save-Shot 'home'
$stamp = $script:dashNext
Check (Wait-Until { $script:dashNext -gt $stamp } 30) "auto-refresh polls again"

# --- home: every problem tile runs its check and ends in a readable result ---
Check ($script:homeTiles.Count -eq $script:HOME_TOPICS.Count -and (& $ctl 'homeTiles').Children.Count -ge 6) "home shows its problem tiles"
$lost = @($script:HOME_ACTIONS.Keys | Where-Object { $a = $script:HOME_ACTIONS[$_]; -not $pages[$a.Page] -or -not (& $ctl "nav$($a.Page)") -or -not (& $ctl $a.Button) })
Check (-not $lost.Count) "every finding button leads to a real page and button$(if ($lost.Count) { ': ' + ($lost -join ', ') })"
foreach ($k in @($script:HOME_TOPICS | ForEach-Object { $_.Key })) {
    $Error.Clear(); Set-Status ''
    $script:homeTiles[$k].RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    $done = Wait-Until { -not $script:readPs } 150
    Pump 60
    $bug  = @(Get-WiringError)
    $skip = @($script:homeFindings | Where-Object { $_.Level -eq 'mut' } | ForEach-Object { $_.Title })
    $seen = @($script:homeFindings | Where-Object { $_.Level -ne 'mut' } | ForEach-Object { "[$($_.Level)] $($_.Title)" }) -join '; '
    Check ($done -and -not $bug.Count -and @($script:homeFindings).Count -and (Text 'homeHeadline') -eq (Get-HealthHeadline $script:homeFindings) -and -not ($skip.Count -and (Text 'homeHeadline') -match 'No problems') -and (& $ctl 'homeResults').Children.Count) `
        "home check $k - $(Text 'homeHeadline')$(if ($bug.Count) { " - $($bug[0])" })"
    if ($env:GITHUB_ACTIONS) { Write-Host "::notice::$MODE home check ${k}: $seen$(if ($skip.Count) { " | could not check: $($skip -join ', ')" })" }
    else { Write-Host "    $seen$(if ($skip.Count) { " | could not check: $($skip -join ', ')" })" }
}
Save-Shot 'home-checked'
Invoke-HomeAction 'Processes'
[void](Wait-Until { -not $script:readPs } 60); Pump 60
Check ($script:currentPage -eq 'Health' -and @($script:healthData).Count -gt 5) "a finding's button opens the page and runs its check"
$before = [ItmtTest.Box]::Log.Count
Invoke-HomeAction 'Restart'; Pump 60
Check ([ItmtTest.Box]::Log.Count -eq $before + 1) "the Restart button asks first"
Press 'navDashboard'; Pump 60
Check (@($script:homeFindings).Count -and (& $ctl 'homeResults').Children.Count) "the last result is still there after coming back"
# Sample problems, for the screenshot only.
$real = $script:homeFindings
$script:homeFindings = @(Get-HealthFindings @{ Topic='Slow'; Failed=@(); DiskC=@{FreeGB=6.2}; Ram=@{Pct=78;App='chrome';AppMB=5120}; Reboot=$true; Startup=6; DiskBad=@(); Cpu=@{App='chrome';Pct=12} })
Show-HomeResult; Save-Shot 'home-sample-problems'
$script:homeFindings = $real; Show-HomeResult

# --- every page opens ---
foreach ($k in @($script:navMap.Keys)) {
    $Error.Clear(); Press "nav$k"; Pump 40
    Check ($pages[$k].Visibility -eq 'Visible' -and (Text 'pageTitle') -eq $script:titleMap[$k]) "page $k opens"
}
if ($isEnt) {
    Press 'navMonitor'
    Check (Wait-Until { $script:monBuf['Cpu'].Count -ge 3 } 40) "live monitor streams samples"
    Save-Shot 'monitor'
    Press 'navDashboard'; Pump 50
    Check (-not $script:monPs) "live monitor stops off-page"
}

# --- simple view / all tools: only marked elements are hidden, everything comes back ---
function Switch-Tools ([bool]$on) { (& $ctl 'chkAllTools').IsChecked = $on; Press 'chkAllTools'; Pump 40 }
$allBefore = $script:AllTools
$advNav = @($script:navMap.Values | Where-Object { $_.Uid -eq 'adv' })
Press 'navDashboard'
Switch-Tools $false
Check ($script:advItems.Count -ge 15 -and $advNav.Count -ge 3 -and -not @(@($script:advItems) + $advNav | Where-Object { $_.Visibility -ne 'Collapsed' }).Count) "simple view hides the $($script:advItems.Count) expert items and $($advNav.Count) pages"
Check ((Get-Content $script:ToolViewFile) -eq 'off') "the choice is saved"
foreach ($k in 'Network','Health','Repair','Optimize','Report') { Press "nav$k"; Save-Shot "simple-$($k.ToLower())" }
Invoke-HomeAction 'NetConfig'; [void](Wait-Until { -not $script:readPs } 60); Pump 60
Check ($script:currentPage -eq 'Triage' -and (& $ctl 'navTriage').Visibility -eq 'Visible') "a finding can open an expert page, and the menu shows it"
Press 'navDashboard'
Check ((& $ctl 'navTriage').Visibility -eq 'Collapsed') "it leaves the menu again afterwards"
Switch-Tools $true
Check (-not @(@($script:advItems) + $advNav | Where-Object { $_.Visibility -ne 'Visible' }).Count) "all tools shows everything"
foreach ($k in 'Network','Health','Repair','Optimize') { Press "nav$k"; Save-Shot "all-$($k.ToLower())" }
Switch-Tools $allBefore

# --- network ---
Press 'navNetwork'
(& $ctl 'netTarget').Text = 'localhost'
if ($isEnt) { (& $ctl 'netCount').Text = '1' }
Test-Button 'btnPing'      { (Text 'netOut') -match 'complete ===' }
Test-Button 'btnDns'       { (Text 'netOut') -match 'DNS lookup localhost' }
Test-Button 'btnAdapters'  { (Text 'netOut') -match 'Network Adapters' }
foreach ($n in 'btnFlush','btnArp','btnRoute') { Test-Button $n }
if ($isEnt) {
    foreach ($n in 'btnConnections','btnWifi','btnVpn','btnMappedDrives') { Test-Button $n }
    (& $ctl 'netUnc').Text = '\\localhost\c$'
} else {
    foreach ($n in 'btnMapped','btnTimeSync','btnWifiPw') { Test-Button $n }
    (& $ctl 'shareUnc').Text = '\\localhost\c$'
}
Test-Button 'btnShareTest' { (Text 'netOut') -match '\[3\] Share access' }
(& $ctl 'netTarget').Text = '-t'
Press 'btnPing'
Check (-not $script:jobPs -and (Text 'statusText') -like 'Invalid target*') "a target starting with '-' is refused"
# Stop: a running native command is really ended.
(& $ctl 'netTarget').Text = 'localhost'
Invoke-LongOp -Command 'ping -n 60 localhost' -OutBox (& $ctl 'netOut') -Label 'stop test'
Pump 1500
Check ((& $ctl 'btnTopStop').Visibility -eq 'Visible') "Stop Task appears while a task runs"
Press 'btnTopStop'
Check (-not $script:jobPs -and (& $ctl 'btnTopStop').Visibility -eq 'Collapsed') "Stop Task ends the task"

# --- health ---
Press 'navHealth'
Test-Button 'btnHardware' { (& $ctl 'healthKv').Children.Count -ge 1 }
Save-Shot 'health-hardware'
Test-Button 'btnTopProc'  { @($script:healthData).Count -gt 5 }
Test-Button 'btnSoftware' { @($script:healthData).Count -gt 5 }
Save-Shot 'health-grid'
Test-Button 'btnDrivers'  { @($script:healthData).Count -gt 20 }
foreach ($n in 'btnBattery','btnGpu','btnDiskHealth','btnProblemDev','btnCrashHist','btnWinsat') { Test-Button $n }
if ($isEnt) { foreach ($n in 'btnRelRecords','btnDisplays','btnAudio','btnCamera','btnUsb','btnVssWriters','btnShadows') { Test-Button $n } }
else {
    foreach ($n in 'btnDefender','btnDiskWear','btnFirewall','btnHotfix','btnEnvVars') { Test-Button $n }
    Test-Button 'btnPowerPlan' { (& $ctl 'healthKv').Children.Count -eq 1 }
    Save-Shot 'health-powerplan'
}

# --- device (Enterprise) ---
if ($isEnt) {
    Press 'navDevice'
    foreach ($n in 'btnEnroll','btnBitlocker','btnWinUpdate','btnPendReboot','btnCerts','btnUserCtx','btnKlist','btnCmdkey','btnQuser','btnTrust','btnTimeSync','btnDefender') { Test-Button $n }
    Save-Shot 'device'
}

# --- services: the failure path must say so, not show an empty success ---
Press 'navServices'
Test-Button 'btnSvcRefresh' { @((& $ctl 'svcGrid').ItemsSource).Count -gt 20 }
Invoke-ServiceAction 'itmt-no-such-service' 'start' $null
[void](Wait-Until { -not $script:readPs } 30); Pump 50
Check ((Text 'statusText') -like 'Failed: start service itmt-no-such-service*') "a failed service action is reported in the status bar"
Invoke-ServiceAction 'Spooler' 'restart' $null { Update-SpoolerStatus }
[void](Wait-Until { -not $script:readPs } 90); Pump 50
Check ((Text 'statusText') -like 'Service Spooler:*' -or (Text 'statusText') -like 'Failed: restart service Spooler*') "a service action reports its outcome"

# --- printers, logs ---
Press 'navPrinters'
foreach ($n in 'btnPrintersLoad','btnPrintQueue') { Test-Button $n }
Press 'navLogs'
for ($i = 0; $i -lt (& $ctl 'logType').Items.Count; $i++) {
    (& $ctl 'logType').SelectedIndex = $i
    Test-Button 'btnLogLoad' { (Text 'statusText') -like 'Loaded*' }
}
(& $ctl 'logType').SelectedIndex = 0
Test-Button 'btnLogLoad'
if (@($script:logData).Count) {
    $r = @($script:logData)[0]
    Check ($r.TimeGenerated -and $r.Source -and $null -ne $r.PSObject.Properties['_Full']) "log rows carry time, source and the full text"
}
Save-Shot 'logs'
if ($isEnt) { (& $ctl 'logAround').Text = (Get-Date).ToString('HH:mm'); Test-Button 'btnLogAround' }
else        { (& $ctl 'logAroundTime').Text = (Get-Date).ToString('HH:mm'); Test-Button 'btnEventsAround' }

# --- cleanup: measure, then really clean one harmless cache ---
Press 'navCleanup'
Test-Button 'btnCalcSizes' { (Text 'cleanOut') -match 'User Temp\s*:\s*[\d.,]+ MB' }
foreach ($c in 'ckUserTemp','ckWinTemp','ckWuCache','ckPrefetch','ckRecycle','ckChrome','ckEdge','ckFirefox') { $x = & $ctl $c; if ($x) { $x.IsChecked = $false } }
(& $ctl 'ckThumbs').IsChecked = $true
$before = [ItmtTest.Box]::Log.Count
Press 'btnClean'; Pump 100
Check ([ItmtTest.Box]::Log.Count -eq $before + 1 -and -not $script:readPs) "Clean asks first, and 'No' does nothing"
[ItmtTest.Box]::Answer = 'Yes'
Test-Button 'btnClean' { (Text 'cleanOut') -match 'TOTAL: \d+ files deleted' -and $script:CLEANUP_STATS.Count -eq 1 }
[ItmtTest.Box]::Answer = 'No'
Save-Shot 'cleanup'

# --- optimize, triage ---
Press 'navOptimize'
Test-Button 'btnTriage' { (Text 'optimizeOut') -match '\[(OK|WARN|FAIL)\s*\] Uptime' }
if (-not $isEnt) {
    Test-Button 'btnSchTasks'
    Test-Button 'btnStartupLoad' { (Text 'statusText') -like 'Startup items:*' }
    Save-Shot 'optimize'
    Press 'navApps'
    Test-Button 'btnAppsLoad' { (Text 'statusText') -like 'Installed apps:*' }
}
Press 'navTriage'
Test-Button 'btnFullTriage' { (Text 'triageOut') -match 'MEMORY PRESSURE' -and (Text 'triageOut') -match 'NETWORK CONFIG' } 180
Save-Shot 'triage'
Press 'navRepair'
Test-Button $(if ($isEnt) { 'btnChkntfs' } else { 'btnDirtyBit' })

# --- report ---
Press 'navReport'
Test-Button 'btnBaseline' { (Text 'reportOut') -match 'Baseline captured' }
Test-Button 'btnCompare'  { (Text 'reportOut') -match 'BEFORE / AFTER' }
Test-Button 'btnCollect'  { (Text 'reportOut') -match 'Done at' -and $script:DIAG } 180
(& $ctl 'txtNotes').Text = 'smoke <b>note</b>'
if ($isEnt) { (& $ctl 'txtTicket').Text = 'CI-GUI' }
Test-Button 'btnGenReport' { (Text 'reportOut') -match 'Report saved \(with full diagnostics\)' }
$m = [regex]::Match((Text 'reportOut'), '(?m)^(.+ITMT_Report_\d+_\d+\.html)\s*$')
$file = $m.Groups[1].Value
Check ($file -and (Test-Path -LiteralPath $file)) "the report file exists"
if ($file -and (Test-Path -LiteralPath $file)) {
    $html = Get-Content -LiteralPath $file -Raw
    Check ($html.Contains('smoke &lt;b&gt;note&lt;/b&gt;') -and $html.Contains('Thumbnail Cache')) "the report encodes notes and lists the cleanup"
    Check ($html.Contains('<h2>Summary') -and $html -match "class='headline[^>]*>[^<]+<") "the report starts with a summary"
    Check ($html -notmatch 'Last successful (search|install)</span><span></span>') "the Windows Update dates are not blank"
    if ($script:shotDir) { Copy-Item -LiteralPath $file (Join-Path $script:shotDir "$(if ($isEnt) {'enterprise'} else {'personal'})-report.html") }
    Remove-Item -LiteralPath $file -Force
}
Check (@($script:launched | Where-Object { $_ -like '*ITMT_Report_*' }).Count -ge 1) "the report is opened after saving"
Test-Button 'btnCopySummary' { (Text 'reportOut') -match 'IT Support Summary' }
Save-Shot 'report'
if ($isEnt) {
    Test-Button 'btnBundle' { (Text 'reportOut') -match 'Bundle saved to' } 240
    $zip = [regex]::Match((Text 'reportOut'), '(?m)^(.+ITMT_Bundle_\d+_\d+\.zip)\s*$').Groups[1].Value
    Check ($zip -and (Test-Path -LiteralPath $zip)) "the bundle file exists"
    if ($zip) { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
    Check ([bool](Select-String -Path $script:LogFile -Pattern 'Disk cleanup: ' -Quiet)) "the action log records the cleanup"
}

# --- theme, close guard ---
Press 'navDashboard'; Press 'btnTheme'; Pump 400
Save-Shot 'home-other-theme'
Press 'btnTheme'; Pump 50
Invoke-LongOp -Command 'ping -n 60 localhost' -OutBox (& $ctl 'netOut') -Label 'close test'
Pump 300
$win.Close(); Pump 50
Check ($win.IsVisible) "closing mid-task asks, and 'No' keeps the window open"
[ItmtTest.Box]::Answer = 'Yes'
$win.Close(); Pump 50
Check (-not $win.IsVisible) "'Yes' closes it"
$bad = @([ItmtTest.Box]::Log | Where-Object { $_ -match 'Unexpected error|missing file' })
Check (-not $bad.Count) "no unexpected-error dialogs$(if ($bad.Count) { ': ' + ($bad[0] -replace '[\r\n]+',' ') })"
