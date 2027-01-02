# ITMT shared library - pure renderers (no GUI / no live queries).
# Both the GUI and the headless preview/test scripts dot-source this.
# New-ItmtHtmlReport and New-ItmtTicketSummary take a single data hashtable ($D).
#
# $D schema:
#   System        : object from Get-SystemSummary
#   Disk          : array from Get-DiskInfo
#   Battery       : object from Get-BatteryInfo (or $null)
#   Enrollment    : object from Get-EnrollmentInfo (or $null)
#   PendingReboot : object from Get-PendingReboot (or $null)
#   Diag          : ordered hashtable from Get-FullDiagnostics (or $null)
#   Cleanup       : array of cleanup-stat objects
#   Ticket        : string
#   Notes         : string
#   Version       : string
#   Findings      : array from Get-ProblemCheck 'All' (absent = nothing was checked, so
#                   the report has no summary - it must never claim "no problems")

function _enc ($t) {
    if ($null -eq $t) { return "" }
    Add-Type -AssemblyName System.Web -ErrorAction SilentlyContinue | Out-Null
    [System.Web.HttpUtility]::HtmlEncode([string]$t)
}

function _bar ($pct, $cls) {
    if ($null -eq $pct) { $pct = 0 }
    "<div class='bar'><span class='$cls' style='width:$pct%'></span></div>"
}

# ---- pure helpers (shared by the GUIs; unit-tested in tests/run-tests.ps1) ----

# Turn any text into ONE single-quoted PowerShell literal for an Invoke-LongOp command
# string. Uses PowerShell's own escaper because the parser also accepts the typographic
# quotes U+2018-U+201B as string delimiters - doubling only the ASCII one is not enough.
function ConvertTo-PsLiteral ([string]$Text) {
    "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($Text) + "'"
}

# Resolve another user's "User Shell Folders\Desktop" value, read UNEXPANDED, against that
# user's own profile path. Falls back to <profile>\Desktop when the value is missing or
# uses a variable we cannot resolve for someone else. Pure string work.
function Resolve-UserDesktopPath ([string]$RawValue, [string]$ProfilePath) {
    $p = $ProfilePath.TrimEnd('\')
    $d = [regex]::Replace("$RawValue".Trim(), '(?i)%USERPROFILE%', $p.Replace('$', '$$'))
    if (-not $d -or $d.Contains('%')) { return "$p\Desktop" }
    $d
}

# Threshold classifier: returns 'ok' | 'warn' | 'crit' for a metric value.
function Get-MetricLevel ([double]$value, [string]$kind) {
    switch ($kind) {
        'ram'        { if ($value -ge 90) {'crit'} elseif ($value -ge 70) {'warn'} else {'ok'} }
        'diskUsed'   { if ($value -ge 95) {'crit'} elseif ($value -ge 80) {'warn'} else {'ok'} }
        'batHealth'  { if ($value -lt 50) {'crit'} elseif ($value -le 80) {'warn'} else {'ok'} }
        'batCharge'  { if ($value -lt 20) {'crit'} elseif ($value -le 50) {'warn'} else {'ok'} }
        'sigAge'     { if ($value -gt 7) {'crit'} elseif ($value -gt 3) {'warn'} else {'ok'} }
        'winsat'     { if ($value -lt 4) {'crit'} elseif ($value -lt 6) {'warn'} else {'ok'} }
        default      { 'ok' }
    }
}

# ------ shared UI palette (design tokens - single source for both GUIs) --------
# Semantic status levels: ok / warn / crit / mut (muted = informational, N/A).
# Legend (roles aligned to WinUI severity semantics Success/Caution/Critical/Neutral):
#   ok   - healthy / pass / compliant
#   warn - degraded, needs attention, not yet failing
#   crit - failing or blocking, requires action. Includes "reboot pending": a
#          deliberate divergence from Windows Update's amber - in SD triage a
#          pending reboot is the #1 remediation, so it gets the strongest color.
#   mut  - informational / not applicable (e.g. "not domain joined")
# Light-theme foregrounds/bars are darker than their dark-theme counterparts on
# purpose: WCAG 4.5:1 (text) / 3:1 (bars) on the tinted light backgrounds - the
# same reason WinUI's light severity tokens are dark.
$script:THEMES = @{
    Dark = @{
        ContentBg='#0E1016'; CardBg='#171A23'; CardBorder='#242938'
        TextPrimary='#E6E9EF'; TextMuted='#9AA3B5'; Divider='#242938'
        StatusBg='#0B0D12'; GridBg='#171A23'; GridAltRow='#1B1F2A'; GridLine='#242938'; TrackBg='#0B0D13'
        PillOkBg='#15291F'; PillOkFg='#4FD08B'; PillWarnBg='#2E2616'; PillWarnFg='#E6B450'
        PillCritBg='#2E1A18'; PillCritFg='#E8746C'; PillMutBg='#20242E'; PillMutFg='#9AA3B5'
        BarOk='#2D9D78'; BarWarn='#C08A1E'; BarCrit='#D45B53'
    }
    Light = @{
        ContentBg='#F4F5F7'; CardBg='#FFFFFF'; CardBorder='#E6E8EC'
        TextPrimary='#1F2937'; TextMuted='#6B7280'; Divider='#ECEEF1'
        StatusBg='#ECEEF1'; GridBg='#FFFFFF'; GridAltRow='#FAFBFC'; GridLine='#ECEEF1'; TrackBg='#EEF0F3'
        PillOkBg='#E7F4EE'; PillOkFg='#1B7A56'; PillWarnBg='#FBF3E2'; PillWarnFg='#8F5E13'
        PillCritBg='#FBE9E7'; PillCritFg='#C0392B'; PillMutBg='#EEF0F3'; PillMutFg='#5F6774'
        BarOk='#1B7A56'; BarWarn='#A66E0A'; BarCrit='#C0392B'
    }
}

# Map a status level to the active theme's pill (bg, fg) pair. Pure lookup;
# $script:T is set by the GUI's Apply-Theme (defaults to Dark before that).
function Get-PillColors ($level) {
    switch ("$level") {
        'ok'   { @($script:T.PillOkBg,   $script:T.PillOkFg) }
        'warn' { @($script:T.PillWarnBg, $script:T.PillWarnFg) }
        'crit' { @($script:T.PillCritBg, $script:T.PillCritFg) }
        default { @($script:T.PillMutBg, $script:T.PillMutFg) }
    }
}

# Map a status level to the active theme's progress-bar fill.
function Get-LevelColor ([string]$level) {
    switch ($level) { 'crit' {$script:T.BarCrit} 'warn' {$script:T.BarWarn} default {$script:T.BarOk} }
}

# ------ Home page checks: facts in, plain-language findings out (pure) ------------
# Get-ProblemCheck (itmt-data.ps1) gathers the facts; everything the user reads on the
# Home page is decided here, so it is unit-tested without a real machine's state.
# A fact that was not gathered is simply absent. One that could not be read is listed in
# $F.Failed and shown as "could not check" - never as "fine".
# Action is a key into the GUI's $script:HOME_ACTIONS (page + existing button).

function New-Finding ([string]$Level, [string]$Title, [string]$Meaning = '', [string]$Action = '', [string]$ActionText = '') {
    [PSCustomObject]@{ Level = $Level; Title = $Title; Meaning = $Meaning; Action = $Action; ActionText = $ActionText }
}

# '1 device' / '3 devices' - never 'device(s)'.
function Format-Count ([int]$n, [string]$One, [string]$Many) { if ($n -eq 1) { "1 $One" } else { "$n $Many" } }

function Get-CleanupPrompt ($Steps, $Browsers, $Account) {
    $msg = "Perform the selected cleanup actions? $((@($Steps) + @($Browsers)) -join ', ')"
    if ($Steps -contains 'Recycle') { $msg += "`r`nPermanently delete all Recycle Bin files for $Account on all drives. This cannot be undone." }
    if ($Steps -contains 'WuCache') { $msg += "`r`nClear downloaded Windows updates. This may temporarily stop Windows Update." }
    $msg
}

function Get-LongJobOutcome ($ErrorMessage, $ErrorCount, $ExitCode, $Robocopy) {
    if ($ErrorMessage -or $ErrorCount) { return 'failed' }
    if ($null -ne $ExitCode -and $ExitCode -ne 0) {
        if ($Robocopy -and $ExitCode -ge 1 -and $ExitCode -le 7) { return "complete (Robocopy code $ExitCode)" }
        return "failed (exit code $ExitCode)"
    }
    'complete'
}

function Get-DiskLevel ($Health) {
    if ("$Health" -in 'Healthy','OK') { return 'ok' }
    if ("$Health" -in 'Warning','Unhealthy','Failed','Error','Degraded','Pred Fail','NonRecover','Stressed','Critical') { return 'crit' }
    'mut'
}

function Get-ProtectionLevel ($Protection) {
    if ("$Protection" -in 'On','1') { return 'ok' }
    if ("$Protection" -in 'Off','0') { return 'warn' }
    'mut'
}

function Get-HealthFindings ([hashtable]$F) {
    $r = @()
    if ($F.ContainsKey('DiskC')) {
        # Free GB, not used-%: "is there room to work" (same thresholds as Get-SlownessCore).
        $g = $F.DiskC.FreeGB
        if     ($g -lt 10) { $r += New-Finding 'crit' "Drive C: is almost full - $g GB left" 'Windows needs free space to run and update. A full drive makes everything slow.' 'CleanDisk' 'See what can be cleaned' }
        elseif ($g -lt 25) { $r += New-Finding 'warn' "Drive C: is getting full - $g GB left" 'Clean up soon, before Windows runs short of space.' 'CleanDisk' 'See what can be cleaned' }
        else               { $r += New-Finding 'ok' "disk space ($g GB free)" }
    }
    if ($F.ContainsKey('CleanableMB')) {
        if ($F.CleanableMB -gt 1024) { $r += New-Finding 'warn' "About $([math]::Round($F.CleanableMB / 1024, 1)) GB of temporary files can be removed" 'These are leftovers from Windows and apps. You choose what to clean.' 'CleanDisk' 'See what can be cleaned' }
        else { $r += New-Finding 'ok' 'temporary files' }
    }
    if ($F.ContainsKey('Ram')) {
        $lvl = Get-MetricLevel $F.Ram.Pct 'ram'
        $mem = if ($F.Ram.AppMB -ge 1024) { "$([math]::Round($F.Ram.AppMB / 1024, 1)) GB" } else { "$($F.Ram.AppMB) MB" }
        $top = if ($F.Ram.App) { " $($F.Ram.App) uses the most ($mem)." } else { '' }
        if     ($lvl -eq 'crit') { $r += New-Finding 'crit' "Memory is full - $($F.Ram.Pct)% in use" "Close apps and browser tabs you do not need.$top" 'Processes' 'See what is using it' }
        elseif ($lvl -eq 'warn') { $r += New-Finding 'warn' "Memory is fairly full - $($F.Ram.Pct)% in use" "Fine for now, but opening more apps may slow the PC down.$top" 'Processes' 'See what is using it' }
        else                     { $r += New-Finding 'ok' "memory ($($F.Ram.Pct)% in use)" }
    }
    if ($F.ContainsKey('Cpu')) {
        if ($F.Cpu.Pct -ge 40) { $r += New-Finding 'warn' "$($F.Cpu.App) is keeping the processor busy - $($F.Cpu.Pct)%" 'If you are not using it right now, close it and see if the PC gets faster.' 'Processes' 'See running apps' }
        else { $r += New-Finding 'ok' 'processor load' }
    }
    if ($F.ContainsKey('Reboot') -and $F.Reboot) {
        $r += New-Finding 'warn' 'A restart is waiting' 'Windows or an app needs a restart to finish a change. This alone fixes many problems.' 'Restart' 'Restart'
    } elseif ($F.ContainsKey('UptimeDays') -and $F.UptimeDays -gt 14) {
        $r += New-Finding 'warn' "This PC has not been restarted for $($F.UptimeDays) days" 'Choose Restart, not Shut down: with Fast Startup, shutting down does not fully restart Windows.' 'Restart' 'Restart'
    } elseif ($F.ContainsKey('Reboot') -or $F.ContainsKey('UptimeDays')) { $r += New-Finding 'ok' 'no restart needed' }
    if ($F.ContainsKey('Startup')) {
        if ($F.Startup -gt 15) { $r += New-Finding 'warn' "$($F.Startup) apps start together with Windows" 'Many startup apps make the PC slow after you turn it on.' 'Startup' 'Choose startup apps' }
        else { $r += New-Finding 'ok' "startup apps ($($F.Startup))" }
    }
    if ($F.ContainsKey('DiskBad')) {
        if (@($F.DiskBad).Count) { $r += New-Finding 'crit' "A disk reports a problem: $(@($F.DiskBad) -join ', ')" 'Back up your important files now, before doing anything else. The disk may be failing.' 'DiskHealth' 'See disk details' }
        elseif (-not $F.DiskUnknown) { $r += New-Finding 'ok' 'disk condition' }
        if ($F.DiskUnknown) { $r += New-Finding 'mut' 'disk condition' }
    }
    if ($F.ContainsKey('Antivirus')) {
        $a = $F.Antivirus
        if     ($a.ThirdParty)                        { $r += New-Finding 'ok' "antivirus ($($a.ThirdParty) is installed)" }
        elseif (-not $a.Enabled -or -not $a.Realtime) { $r += New-Finding 'crit' 'Antivirus protection is off' 'This PC is not being protected right now. Turn it on in Windows Security.' 'Antivirus' 'See antivirus status' }
        elseif ((Get-MetricLevel $a.SigAgeDays 'sigAge') -ne 'ok') { $r += New-Finding 'warn' "Antivirus definitions are $($a.SigAgeDays) days old" 'New threats may be missed. Connect to the internet and run Windows Update.' 'Antivirus' 'See antivirus status' }
        else { $r += New-Finding 'ok' 'antivirus' }
    }
    if ($F.ContainsKey('UpdateDays')) {
        if ($F.UpdateDays -gt 60) { $r += New-Finding 'warn' "No Windows update installed for $($F.UpdateDays) days" 'Updates fix security problems. Open Windows Update in Settings and check for new ones.' 'Updates' 'See installed updates' }
        else { $r += New-Finding 'ok' 'Windows updates' }
    }
    if ($F.ContainsKey('Net')) {
        $n = $F.Net
        if (-not $n.Adapter) { $r += New-Finding 'crit' 'Not connected to any network' 'Check that the cable is plugged in, or that Wi-Fi is on and airplane mode is off.' 'NetAdapters' 'See network adapters' }
        elseif (-not $n.Internet) {
            if     (-not $n.Gateway)   { $r += New-Finding 'crit' 'Connected, but the network gives no way out' 'Turn Wi-Fi off and on, or unplug the cable and plug it back in. If that does not help, restart the router.' 'NetConfig' 'See network settings' }
            elseif (-not $n.GatewayOk) { $r += New-Finding 'crit' 'The router does not answer' 'Restart the router, wait two minutes and check again. If other devices work, the problem is on this PC.' 'NetConfig' 'See network settings' }
            else                       { $r += New-Finding 'crit' 'The router works, but there is no internet' 'The problem is probably with the internet provider. Check if other devices are offline too.' 'NetConfig' 'See network settings' }
        }
        elseif (-not $n.Dns) { $r += New-Finding 'crit' 'Website names cannot be found (DNS)' 'The internet works, but names like microsoft.com are not turned into addresses. Clearing the saved list often helps.' 'FlushDns' 'Clear saved addresses' }
        else { $r += New-Finding 'ok' 'internet connection' }
    }
    if ($F.ContainsKey('Bsod')) {
        if ($F.Bsod -gt 0) { $r += New-Finding $(if ($F.Bsod -ge 3) { 'crit' } else { 'warn' }) "Windows crashed $(Format-Count $F.Bsod 'time' 'times') in the last 30 days (blue screen)" 'Often a driver or faulty hardware. The details name the error code to search for.' 'CrashDetail' 'See crash details' }
        # Every blue screen also logs an unexpected shutdown - only the surplus is news.
        $off = $F.PowerLoss - $F.Bsod
        if ($off -gt 0) { $r += New-Finding 'warn' "The PC turned off unexpectedly $(Format-Count $off 'time' 'times') in the last 30 days" 'Power loss, overheating, or someone holding the power button.' 'CrashDetail' 'See crash details' }
        if ($F.Bsod -le 0 -and $off -le 0) { $r += New-Finding 'ok' 'no Windows crashes' }
    }
    if ($F.ContainsKey('AppCrash')) {
        if ($F.AppCrash.Times -ge 3) { $r += New-Finding 'warn' "$($F.AppCrash.Name) crashed $($F.AppCrash.Times) times in the last 7 days" 'Update or reinstall this app first.' 'RecurringErrors' 'See repeated errors' }
        else { $r += New-Finding 'ok' 'no repeated app crashes' }
    }
    if ($F.ContainsKey('BadDevices')) {
        $d = @($F.BadDevices)
        if ($d.Count) { $r += New-Finding 'warn' "$(Format-Count $d.Count 'device is' 'devices are') not working properly" "$((@($d | Select-Object -First 3) -join ', '))$(if ($d.Count -gt 3) { ' and more' }). Usually a missing driver: run Windows Update, or get the driver from the PC maker's website." 'Devices' 'See devices' }
        else { $r += New-Finding 'ok' 'devices and drivers' }
    }
    if ($F.ContainsKey('Print')) {
        $q = $F.Print; $bad = $false
        if ($q.Spooler -ne 'Running') {
            $bad = $true
            $r += New-Finding $(if ($F.Topic -eq 'Print') { 'crit' } else { 'warn' }) 'The Windows printing service is not running' 'Nothing can print until it runs again.' 'Spooler' 'Restart printing service'
        } else {
            if (@($q.Offline).Count) { $bad = $true; $r += New-Finding 'warn' "Printer not ready: $(@($q.Offline) -join ', ')" 'Check that it is on, has paper, shows no error and is on the same network.' 'Printers' 'See printers' }
            if ($q.Stuck -gt 0)      { $bad = $true; $r += New-Finding 'warn' "$(Format-Count $q.Stuck 'print job is' 'print jobs are') stuck" 'One stuck document blocks everything behind it. Clear the queue and print again.' 'ClearJobs' 'Clear stuck jobs' }
            elseif ($q.Jobs -gt 0 -and $F.Topic -eq 'Print') { $bad = $true; $r += New-Finding 'warn' "$(Format-Count $q.Jobs 'document is' 'documents are') waiting to print" 'If nothing comes out of the printer, clear the queue and print again.' 'Queue' 'See the queue' }
            if ($q.Printers -eq 0 -and $F.Topic -eq 'Print') { $bad = $true; $r += New-Finding 'warn' 'No printer is installed' 'Add it in Windows Settings, under Printers and scanners.' 'Printers' 'See printers' }
        }
        if (-not $bad) { $r += New-Finding 'ok' $(if ($q.Printers -eq 0) { 'printing service (no printer installed)' } else { 'printing' }) }
    }
    if ($F.ContainsKey('SignIn')) {
        $s = $F.SignIn
        if (-not $s.DomainJoined -and -not $s.CloudJoined) { $r += New-Finding 'warn' 'This device is not joined to the organisation' 'Work sign-in and company resources usually need a joined device.' 'Enroll' 'See enrollment' }
        if ($s.DomainJoined) {
            if     ($s.Trust -eq 'broken')  { $r += New-Finding 'crit' 'The device lost its trust with the company domain' 'Sign-in with a work account can fail. An administrator must repair the trust or rejoin the device.' 'Trust' 'See domain trust' }
            elseif ($s.Trust -eq 'unknown') { $r += New-Finding 'warn' 'The company network cannot be reached' 'Connect to the office network or VPN, then check again.' 'Trust' 'See domain trust' }
            else                            { $r += New-Finding 'ok' 'domain trust' }
            if (-not $s.TimeService) { $r += New-Finding 'warn' 'Clock synchronisation is not running' 'A wrong clock breaks sign-in. Check the time, then the Windows Time service.' 'TimeSync' 'See time status' }
        }
        if ($s.CloudJoined) {
            if ($s.DeviceAuthFailed) { $r += New-Finding 'crit' 'The organisation no longer accepts this device' 'It may be disabled or deleted in Entra ID. An administrator must re-enable or re-enroll it.' 'Enroll' 'See enrollment' }
            else { $r += New-Finding 'ok' 'cloud join (Entra ID)' }
        }
    }
    foreach ($x in @($F.Failed)) { if ($x) { $r += New-Finding 'mut' "$x" } }
    # Worst first; Sort-Object is not stable in 5.1, so filter per level to keep the order above.
    foreach ($lv in 'crit','warn','mut','ok') { $r | Where-Object { $_.Level -eq $lv } }
}

function Get-HealthHeadline ($Findings) {
    $n = @($Findings | Where-Object { $_.Level -eq 'crit' -or $_.Level -eq 'warn' }).Count
    if ($n -eq 1) { '1 thing needs attention' } elseif ($n) { "$n things need attention" }
    elseif (-not @($Findings | Where-Object { $_.Level -eq 'ok' }).Count -or @($Findings | Where-Object { $_.Level -eq 'mut' }).Count) { 'Checks incomplete - not everything could be checked' }
    else { 'No problems found' }
}

# What the report's summary lists: the Home findings plus what only the report data knows
# (battery wear, BitLocker). Empty when nothing was checked. Worst first.
function Test-DiagnosticField ($Diag, $Name) {
    if ($Diag -is [System.Collections.IDictionary]) { return $Diag.Contains($Name) }
    $null -ne $Diag -and $null -ne $Diag.PSObject.Properties[$Name]
}

function Get-ReportFindings ($D) {
    $r = @($D.Findings | Where-Object { $_ })
    if (-not $r.Count) { return }
    if (Test-DiagnosticField $D.Diag 'DiskHealth') {
        $disks = @($D.Diag.DiskHealth | Where-Object { $_ })
        $faults = @($disks | Where-Object { (Get-DiskLevel $_.Health) -eq 'crit' })
        if ($faults.Count -and -not @($r | Where-Object Action -eq 'DiskHealth').Count) {
            $r = @($r | Where-Object { $_.Title -ne 'disk condition' -or $_.Level -ne 'ok' })
            $r += New-Finding 'crit' 'A disk reported a problem during collection' 'Back up important files and check disk details.'
        }
        if (-not $disks.Count -or @($disks | Where-Object { (Get-DiskLevel $_.Health) -eq 'mut' }).Count) {
            $r = @($r | Where-Object { $_.Title -ne 'disk condition' })
            $r += New-Finding 'mut' 'disk condition'
        }
    }
    if ($D.Battery -and $D.Battery.Health) {
        $h = $D.Battery.Health
        switch (Get-MetricLevel $h 'batHealth') {
            'crit'  { $r += New-Finding 'crit' "The battery is worn out - it holds $h% of its original charge" 'It will run empty quickly and may switch off without warning. Plan a replacement.' }
            'warn'  { $r += New-Finding 'warn' "The battery is worn - it holds $h% of its original charge" 'It runs out sooner than when it was new. No action needed unless that is a problem.' }
            default { $r += New-Finding 'ok' "battery health ($h%)" }
        }
    }
    if (Test-DiagnosticField $D.Diag 'BitLocker') {
        $unknown = @($D.Diag.BitLocker | Where-Object { (Get-ProtectionLevel $_.Protection) -eq 'mut' })
        if ($unknown.Count -or -not @($D.Diag.BitLocker).Count) { $r += New-Finding 'mut' 'BitLocker protection' }
        $off = @($D.Diag.BitLocker | Where-Object { $_ -and "$($_.Protection)" -match '^(Off|0)$' } | ForEach-Object { $_.Drive })
        if ($off.Count) { $r += New-Finding 'warn' "BitLocker protection is off on $($off -join ', ')" 'If the device is lost or stolen, its files may be readable. Turn BitLocker on, or resume it if it was paused.' }
        elseif (-not $unknown.Count -and @($D.Diag.BitLocker).Count) { $r += New-Finding 'ok' 'drive encryption (BitLocker)' }
    }
    foreach ($lv in 'crit','warn','mut','ok') { $r | Where-Object { $_.Level -eq $lv } }
}

# Shown when a check finds nothing: the user still has a problem, so say what to try next.
function Get-HealthNextStep ([string]$Topic) {
    switch ($Topic) {
        'Slow'     { New-Finding 'mut' 'Still slow?'             'Look at the running apps while it is slow. The busiest one is at the top.' 'Processes' 'See running apps' }
        'Internet' { New-Finding 'mut' 'One website or app still fails?' 'Try it on your phone. If it fails there too, the website is down. If not, check for a proxy.' 'NetConfig' 'See network settings' }
        'Crash'    { New-Finding 'mut' 'Still crashing?'         'Look for an error that repeats around the time of the crash.' 'RecurringErrors' 'See repeated errors' }
        'Print'    { New-Finding 'mut' 'Still not printing?'     'Check that the right printer is set as default, then print a test page.' 'Printers' 'See printers' }
        'Disk'     { New-Finding 'mut' 'Need more space anyway?' 'Temporary files are the safest thing to remove.' 'CleanDisk' 'See what can be cleaned' }
        'SignIn'   { New-Finding 'mut' 'Still cannot sign in?'   'Check the password and Caps Lock, and whether the account is locked.' 'Enroll' 'See enrollment' }
        default    { New-Finding 'mut' 'Something still wrong?'  'Pick the closest problem above, or run the detailed checks for a technician.' 'FullTriage' 'Run detailed checks' }
    }
}

# Validate a user-supplied network target (ping/traceroute/DNS). Allows only the
# characters a hostname, FQDN or IPv4/IPv6 literal can contain - no quotes, spaces
# or shell metacharacters - so the value can never break out of the command string.
function Test-NetTarget ($t) {
    if ([string]::IsNullOrWhiteSpace($t)) { return $false }
    $t = $t.Trim()
    # First char may not be '-': a target like "-t" or "-n" would be parsed as a
    # ping/tracert OPTION, not a host (no real host name or IP starts with a dash).
    ($t.Length -le 253) -and ($t -match '^[A-Za-z0-9._:][A-Za-z0-9._:\-]*$')
}

# v5.4: UNC path for the Share Test button - \\server\share[\folder...]. Conservative
# charset (letters, digits, . _ $ & ( ) - and spaces); no quotes or metacharacters.
function Test-UncPath ($p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return $false }
    $p = "$p".Trim()
    ($p.Length -le 260) -and ($p -match '^\\\\[A-Za-z0-9._-]+(\\[A-Za-z0-9._$&() -]+)+\\?$')
}

# v5.4: Credential Manager target name for cmdkey /delete. The handler passes it as a
# single argv element (no shell), so this is belt-and-braces: printable, no quotes.
function Test-CredTarget ($t) {
    if ([string]::IsNullOrWhiteSpace($t)) { return $false }
    $t = "$t".Trim()
    ($t.Length -le 256) -and ($t -notmatch '["\r\n]')
}

# v5.4: parse the Logs "around" box - 'HH:mm' (assumes today) or a full date-time.
# Returns a [datetime], or $null when unparseable (caller shows a hint).
function ConvertTo-AroundTime ($text) {
    $raw = "$text".Trim()
    if (-not $raw) { return $null }
    $dt = [datetime]::MinValue
    if ([datetime]::TryParse($raw, [ref]$dt)) { return $dt }
    $null
}

# v5.5: parse 'vssadmin list writers' text into objects - VSS writers have no WMI
# equivalent, so text is all there is. Tolerant of extra fields; returns @() when
# nothing matches (e.g. localized output - the caller falls back to the raw text).
function ConvertFrom-VssWriters ($text) {
    $out = @()
    foreach ($block in (("$text" -split 'Writer name:') | Select-Object -Skip 1)) {
        $name  = if ($block -match "^\s*'([^']+)'") { $Matches[1] } else { '(unknown)' }
        $state = if ($block -match 'State:\s*\[\d+\]\s*([^\r\n]+)') { $Matches[1].Trim() } else { '' }
        $err   = if ($block -match 'Last error:\s*([^\r\n]+)') { $Matches[1].Trim() } else { '' }
        $out += [PSCustomObject]@{ Writer = $name; State = $state; 'Last error' = $err }
    }
    $out
}

# v1.15 - guarded validators for the Personal "handle with care" trio. Pure and
# unit-tested; the GUI refuses to build the command unless these pass.

# v1.16 - shared shape check for the two path guards below. The first-segment
# blocklist alone was bypassable because Windows NORMALIZES the path before
# takeown/icacls/robocopy see it:
#   C:\Users\..\Windows   -> C:\Windows      ('..' walks out of a harmless segment)
#   D:\Backup\..           -> D:\             (drive root - /MIR there wipes the drive)
#   C:\\Windows            -> C:\Windows      (empty segment)
#   C:\Windows.  /  C:\Windows \x  -> C:\Windows (trailing dots/spaces are stripped)
#   C:\PROGRA~1             -> C:\Program Files (8.3 short name)
# So: every segment must be non-empty, not '.'/'..', must not end in '.' or ' ',
# and must not look like an 8.3 alias. Also refuses '$' and backtick so a path can
# never carry PowerShell expansion into the command string, and the typographic quotes
# U+2018-U+201F, which PowerShell parses as string delimiters. Pure; no filesystem.
function _Test-SafePathShape ($s) {
    if ($s -notmatch '^[A-Za-z]:\\[^"''|&;<>%$`\u2018-\u201F\x00-\x1F]*$') { return $false }
    foreach ($seg in (($s -replace '^[A-Za-z]:\\', '') -split '\\')) {
        if ($seg -eq '' -or $seg -eq '.' -or $seg -eq '..') { return $false }
        if ($seg -match '[. ]$') { return $false }
        if ($seg -match '~\d') { return $false }
    }
    $true
}

# True when a path (already through _Test-SafePathShape) sits in a tree that is never a
# valid target for an ACL reset or a /MIR destination - a protected first segment
# (case-insensitive via -contains) or the bare Users root. A function, not a
# $script: variable, so it resolves the same in every runspace that dot-sources this.
function _Test-BlockedRoot ($s) {
    $segs = @(($s -replace '^[A-Za-z]:\\', '') -split '\\')
    $blocked = @('Windows','Program Files','Program Files (x86)','ProgramData',
        'System Volume Information','Recovery','Boot','$Recycle.Bin')
    ($blocked -contains $segs[0]) -or ($segs.Count -eq 1 -and $segs[0] -eq 'Users')
}

# Permission fixer target (takeown /f + icacls /reset). Must be a non-empty local
# path that is NOT a protected system location - resetting ACLs on C:\Windows, a
# Program Files tree or a drive root can brick the OS. Charset excludes quotes and
# shell metacharacters so the validated path can't smuggle extra arguments.
# Existence is checked by the CALLER (pure function, no filesystem here).
function Test-OwnershipTarget ($p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return $false }
    $s = "$p".Trim().TrimEnd('\')
    if ($s -match '^[A-Za-z]:$' -or $s -match '^[A-Za-z]:\\?$') { return $false }  # bare drive root
    if (-not (_Test-SafePathShape $s)) { return $false }    # local, safe charset, no ..\8.3\trailing-dot tricks
    # Reject the protected system trees and the Users root.
    if (_Test-BlockedRoot $s) { return $false }
    # Must be deeper than a first-level system-ish folder but at least name something.
    ($s -match '^[A-Za-z]:\\.+')
}

# Profile-backup destination for robocopy /MIR. MIR MIRRORS - it DELETES anything
# in the destination that isn't in the source - so the destination must be a real
# path that is NOT a drive root, NOT the source or inside it, and NOT a protected
# system tree. Emptiness/existence is the caller's check; this is the shape+safety
# gate. Returns $false on any doubt.
function Test-BackupDestination ($dest, $source, $Profiles = @()) {
    if ([string]::IsNullOrWhiteSpace($dest)) { return $false }
    $d = "$dest".Trim().TrimEnd('\')
    if ($d -match '^[A-Za-z]:\\?$') { return $false }               # drive root - MIR there is catastrophic
    if (-not (_Test-SafePathShape $d)) { return $false }    # no ..\8.3\trailing-dot route back to a root
    if (_Test-BlockedRoot $d) { return $false }
    if ($dest -ne $dest.Trim() -or $d.Substring(2) -match '[:/*?\[\]]' -or
        $d -match '^[A-Z]:\\(Users|Documents and Settings)(\\|$)' -or
        $d -match '\\(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|\\|$)') { return $false }
    if (-not $source) { return $false }
    foreach ($profilePath in (@($source) + @($Profiles))) {
        if ([string]::IsNullOrWhiteSpace($profilePath)) { return $false }
        $s = "$profilePath".Trim().TrimEnd('\')
        # dest == source, or dest inside source, or source inside dest -> all unsafe for /MIR.
        if ($d -ieq $s) { return $false }
        if ($d.StartsWith($s + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
        if ($s.StartsWith($d + '\', [StringComparison]::OrdinalIgnoreCase)) { return $false }
    }
    $true
}

# Free-space wipe drive (cipher /w:X:\). A single existing-looking drive letter.
# Returns the normalized 'X:\' form, or $null if the input isn't one letter.
function ConvertTo-WipeDrive ($text) {
    $raw = "$text".Trim().TrimEnd('\',':')
    if ($raw -match '^[A-Za-z]$') { return "$($raw.ToUpper()):\" }
    $null
}

# Parse a ping-count text box into a 1-10000 integer. Empty -> default 4.
# Returns $null for non-numeric / out-of-range input (caller shows an error) so
# the ping command can only ever contain a validated integer, never free text.
function ConvertTo-PingCount ($text) {
    $raw = "$text".Trim()
    if (-not $raw) { return 4 }
    $n = 0
    if ([int]::TryParse($raw, [ref]$n) -and $n -ge 1 -and $n -le 10000) { return $n }
    $null
}

# Parse the port-test text box into a 1-65535 integer. Empty -> default 443 (HTTPS).
# Same contract as ConvertTo-PingCount: $null for bad input, so the command string
# can only ever contain a validated integer.
function ConvertTo-PortNumber ($text) {
    $raw = "$text".Trim()
    if (-not $raw) { return 443 }
    $n = 0
    if ([int]::TryParse($raw, [ref]$n) -and $n -ge 1 -and $n -le 65535) { return $n }
    $null
}

function New-ItmtHtmlReport ($D) {
    $s    = $D.System
    $disk = @($D.Disk)
    $bat  = $D.Battery
    $enr  = $D.Enrollment
    $pr   = $D.PendingReboot
    $diag = $D.Diag
    $now  = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $ver  = $D.Version
    $ed   = if ($D.Edition) { $D.Edition } else { 'Enterprise' }

    # KPI classes (thresholds per spec)
    $ramCls = if ($s.RamPct -ge 90) {'crit'} elseif ($s.RamPct -ge 70) {'warn'} else {'ok'}
    $dC     = $disk | Where-Object Drive -eq 'C' | Select-Object -First 1
    $dCUsed = if ($dC) { $dC.'Used%' } else { 0 }
    $dCls   = if ($dCUsed -ge 95) {'crit'} elseif ($dCUsed -ge 80) {'warn'} else {'ok'}
    $bH     = if ($bat -and $bat.Health) { $bat.Health } else { $null }
    $bCls   = if ($null -eq $bH) {'mut'} elseif ($bH -lt 50) {'crit'} elseif ($bH -le 80) {'warn'} else {'ok'}
    $bVal   = if ($bH) { "$bH%" } else { "N/A" }
    $bBar   = if ($bH) { $bH } else { 0 }

    # Summary: problems first, in the words of the Home page
    $found = @(Get-ReportFindings $D)
    $sumBlock = ""
    if ($found.Count) {
        $probs = @($found | Where-Object { $_.Level -eq 'crit' -or $_.Level -eq 'warn' })
        $list  = ($probs | ForEach-Object {
            "<div class='find $($_.Level)-l'><div class='ft'><span>$(_enc $_.Title)</span><span class='pill $($_.Level)'>$(if ($_.Level -eq 'crit') {'Fix first'} else {'Attention'})</span></div><div class='fm'>$(_enc $_.Meaning)</div></div>" }) -join "`n"
        $mut   = @($found | Where-Object { $_.Level -eq 'mut' } | ForEach-Object { $_.Title })
        $fine  = @($found | Where-Object { $_.Level -eq 'ok' }  | ForEach-Object { $_.Title })
        $hCls  = if ($probs.Count) { $probs[0].Level } elseif ($mut.Count) { 'mut' } else { 'ok' }
        $sumBlock = "<div class='card'><h2>Summary</h2><div class='headline txt-$hCls'>$(_enc (Get-HealthHeadline $found))</div>$list" +
            $(if ($mut.Count)  { "<div class='fine'><b>Could not check:</b> $(_enc ($mut -join ', '))</div>" }) +
            $(if ($fine.Count) { "<div class='fine'><b>Looks fine:</b> $(_enc ($fine -join ', '))</div>" }) + "</div>"
    }

    # KPI tiles
    $kpis = @"
<div class='kpis'>
  <div class='kpi'><div class='lbl'>RAM Used</div><div class='val'>$($s.RamPct)%</div>$(_bar $s.RamPct $ramCls)<div class='sub'>$($s.RamUsed) / $($s.RamTotal) GB</div></div>
  <div class='kpi'><div class='lbl'>Disk C:</div><div class='val'>$dCUsed%</div>$(_bar $dCUsed $dCls)<div class='sub'>$(if($dC){"$($dC.'Free(GB)') GB free"}else{'n/a'})</div></div>
  <div class='kpi'><div class='lbl'>Battery Health</div><div class='val'>$bVal</div>$(_bar $bBar $bCls)<div class='sub'>$(if($bat){"$($bat.Charge)% charge"}else{'no battery'})</div></div>
  <div class='kpi'><div class='lbl'>Uptime</div><div class='val' style='font-size:20px'>$($s.Uptime)</div><div class='sub' style='margin-top:14px'>since $($s.LastBoot)</div></div>
</div>
"@

    # Ticket header
    $ticketBlock = if ($D.Ticket -or $D.Notes) {
        $tRow = if ($D.Ticket) { "<div class='kv'><span class='k'>Ticket #</span><span>$(_enc $D.Ticket)</span></div>" } else { "" }
        $nRow = if ($D.Notes)  { "<div class='kv'><span class='k'>Notes</span><span style='text-align:right;max-width:70%'>$((_enc $D.Notes) -replace "`r`n","<br>")</span></div>" } else { "" }
        "<div class='card'><h2>$(if ($D.Ticket) { 'Ticket' } else { 'Notes' })</h2>$tRow$nRow</div>"
    } else { "" }

    # Disk bars (per drive)
    $diskBars = ($disk | ForEach-Object {
        $cls = if ($_.'Used%' -ge 95) {'crit'} elseif ($_.'Used%' -ge 80) {'warn'} else {'ok'}
        "<div class='drow'><div class='dtop'><span><b>$($_.Drive):</b></span><span class='txt-$cls'>$($_.'Used%')% &middot; $($_.'Free(GB)') GB free of $($_.'Total(GB)') GB</span></div>$(_bar $_.'Used%' $cls)</div>"
    }) -join "`n"

    # Battery card
    $batBlock = if ($bat) {
        $cap = if ($bat.DesignMwh) {
            "<div class='kv'><span class='k'>Design capacity</span><span>$($bat.DesignMwh) mWh</span></div>
             <div class='kv'><span class='k'>Full charge capacity</span><span>$($bat.FullMwh) mWh</span></div>
             <div class='kv'><span class='k'>Health</span><span class='txt-$bCls'>$($bat.Health)% (wear $($bat.Wear)%)</span></div>" +
            $(if ($bat.Cycle) { "<div class='kv'><span class='k'>Cycle count</span><span>$($bat.Cycle)</span></div>" } else { "" })
        } else { "<div class='kv'><span class='k'>Capacity</span><span class='txt-mut'>unavailable (needs admin)</span></div>" }
        "<div class='card'><h2>Battery</h2>
         <div class='kv'><span class='k'>Charge</span><span>$($bat.Charge)% ($($bat.Status))</span></div>$cap
         $(_bar $bBar $bCls)</div>"
    } else { "" }

    # Device and management pills (enrollment rows shown only when enrollment data exists)
    $mgmtBlock = if ($enr -or $pr) {
        $rows = ""
        if ($enr) {
            $aadCls = if ("$($enr.AzureAdJoined)" -eq "YES") {'ok'} else {'mut'}
            $domCls = if ("$($enr.DomainJoined)" -eq "YES") {'ok'} else {'mut'}
            $rows += "<div class='kv'><span class='k'>Azure AD joined</span><span class='pill $aadCls'>$($enr.AzureAdJoined)</span></div>
                      <div class='kv'><span class='k'>Domain joined</span><span class='pill $domCls'>$($enr.DomainJoined)</span></div>"
            if ($enr.TenantName) { $rows += "<div class='kv'><span class='k'>Tenant</span><span>$(_enc $enr.TenantName)</span></div>" }
            if ($enr.MDM)        { $rows += "<div class='kv'><span class='k'>MDM</span><span>$(_enc $enr.MDM)</span></div>" }
            if ($enr.DeviceId)   { $rows += "<div class='kv'><span class='k'>Device ID</span><span class='mono'>$(_enc $enr.DeviceId)</span></div>" }
        }
        if ($pr) {
            $rebootPill = if ($pr.Pending) { "<span class='pill crit'>YES - $($pr.Reasons -join ', ')</span>" } else { "<span class='pill ok'>No</span>" }
            $rows += "<div class='kv'><span class='k'>Reboot pending</span><span>$rebootPill</span></div>"
        }
        $mgmtHead = if ($ed -eq 'Personal') { 'Maintenance Status' } else { 'Device and Management' }
        "<div class='card'><h2>$mgmtHead</h2>$rows</div>"
    } else { "" }

    # Full-diagnostics cards
    $diagBlock = ""
    if ($diag) {
        if ($diag.BitLocker -and @($diag.BitLocker).Count) {
            $blr = (@($diag.BitLocker) | ForEach-Object {
                $pc = Get-ProtectionLevel $_.Protection
                "<tr><td>$($_.Drive)</td><td><span class='pill $pc'>$(_enc $(if ("$($_.Protection)".Trim()) { $_.Protection } else { 'Unknown' }))</span></td><td>$($_.Encryption)</td><td>$($_.Status)</td><td class='mono'>$($_.RecoveryKeyId)</td></tr>" }) -join "`n"
            $diagBlock += "<div class='card'><h2>BitLocker</h2><table><tr><th>Drive</th><th>Protection</th><th>Encryption</th><th>Status</th><th>Recovery Key ID</th></tr>$blr</table></div>"
        }
        if ($diag.Updates) {
            $u = $diag.Updates
            $failPill = if ($u.Failures.Count) { "<span class='pill warn'>$($u.Failures.Count)</span>" } else { "<span class='pill ok'>0</span>" }
            $diagBlock += "<div class='card'><h2>Windows Update</h2>
             <div class='kv'><span class='k'>Last successful search</span><span>$($u.LastSearch)</span></div>
             <div class='kv'><span class='k'>Last successful install</span><span>$($u.LastInstall)</span></div>
             <div class='kv'><span class='k'>Recent failures (event 20)</span><span>$failPill</span></div></div>"
        }
        if ($diag.DiskHealth -and @($diag.DiskHealth).Count) {
            $dh = (@($diag.DiskHealth) | ForEach-Object {
                $hc = Get-DiskLevel $_.Health
                "<tr><td>$(_enc $_.Disk)</td><td>$(_enc $_.Media)</td><td><span class='pill $hc'>$(_enc $(if ("$($_.Health)".Trim()) { $_.Health } else { 'Unknown' }))</span></td><td>$($_.'Size(GB)') GB</td></tr>" }) -join "`n"
            $diagBlock += "<div class='card'><h2>Disk Health (SMART)</h2><table><tr><th>Disk</th><th>Media</th><th>Health</th><th>Size</th></tr>$dh</table></div>"
        }
        if ($diag.ProblemDevices -and @($diag.ProblemDevices).Count) {
            $pd = (@($diag.ProblemDevices) | ForEach-Object {
                # 22 and 45 are not faults (see Get-ProblemCheck) - say so instead of "Error".
                $st = switch ([int]$_.ErrorCode) { 22 { "<span class='pill mut'>Disabled</span>" } 45 { "<span class='pill mut'>Not plugged in</span>" } default { "<span class='pill warn'>Error $_</span>" } }
                "<tr><td>$(_enc $_.Name)</td><td>$st</td></tr>" }) -join "`n"
            $diagBlock += "<div class='card'><h2>Problem Devices</h2><table><tr><th>Device</th><th>Status</th></tr>$pd</table></div>"
        }
        if ($diag.Crashes -and @($diag.Crashes).Count) {
            $cr = (@($diag.Crashes) | Select-Object -First 10 | ForEach-Object { "<tr><td class='nowrap'>$($_.TimeCreated)</td><td>$($_.Type)</td><td>$(_enc $_.Detail)</td></tr>" }) -join "`n"
            $diagBlock += "<div class='card'><h2>Crash History</h2><table><tr><th>Time</th><th>Type</th><th>Detail</th></tr>$cr</table></div>"
        }
    }

    # Cleanup
    $cleanBlock = if (@($D.Cleanup).Count) {
        $rows = (@($D.Cleanup) | ForEach-Object { "<tr><td>$(_enc $_.Label) $(_enc $_.Note)</td><td>$($_.Deleted)</td><td>$($_.Skipped)</td><td>$($_.FreedMB)</td></tr>" }) -join "`n"
        $td = (@($D.Cleanup) | Measure-Object Deleted -Sum).Sum
        $tm = [math]::Round((@($D.Cleanup) | Measure-Object FreedMB -Sum).Sum,1)
        "<div class='card'><h2>Cleanup Performed</h2><table><tr><th>Location</th><th>Deleted</th><th>Skipped</th><th>MB Freed</th></tr>
         $rows<tr class='total'><td>TOTAL</td><td>$td</td><td></td><td>$tm</td></tr></table></div>"
    } else { "" }

    # Side by side when both exist; one alone takes the full width (no empty half).
    $pair = if ($batBlock -and $mgmtBlock) { "<div class='grid2'>$batBlock$mgmtBlock</div>" } else { "$batBlock$mgmtBlock" }

    @"
<!DOCTYPE html><html lang='en'><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>
<title>ITMT Report - $(_enc $s.Hostname)</title>
<style>
:root{--bg:#0e1016;--panel:#171a23;--line:#262b3a;--txt:#e6e9ef;--muted:#9aa3b5;--accent:#4f8ef7;
--ok:#3fb978;--warn:#e0a83a;--crit:#e0564f;--barbg:#0b0d13}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--txt);font-family:'Segoe UI',Arial,sans-serif;font-size:14px;line-height:1.45}
.wrap{max-width:1000px;margin:0 auto;padding:30px}
.hdr{background:#11131b;border:1px solid var(--line);border-radius:12px;padding:24px 28px;margin-bottom:22px}
.hdr h1{margin:0;font-size:22px;font-weight:500;letter-spacing:.2px}
.hdr h1 b{color:var(--accent)}
.hdr .meta{color:var(--muted);font-size:13px;margin-top:10px;display:flex;gap:20px;flex-wrap:wrap}
.hdr .meta b{color:#c4ccda;font-weight:500}
.kpis{display:grid;grid-template-columns:repeat(4,1fr);gap:14px;margin-bottom:22px}
.kpi{background:var(--panel);border:1px solid var(--line);border-radius:14px;padding:16px 18px}
.kpi .lbl{color:var(--muted);font-size:11px;text-transform:uppercase;letter-spacing:.06em}
.kpi .val{font-size:26px;font-weight:500;margin:4px 0 10px}
.kpi .sub{color:var(--muted);font-size:12px;margin-top:8px}
.bar{height:8px;background:var(--barbg);border-radius:6px;overflow:hidden}
.bar>span{display:block;height:100%;border-radius:6px}
.ok{background:var(--ok)}.warn{background:var(--warn)}.crit{background:var(--crit)}.mut{background:#39414f}
.txt-ok{color:var(--ok)}.txt-warn{color:var(--warn)}.txt-crit{color:var(--crit)}.txt-mut{color:var(--muted)}
.card{background:var(--panel);border:1px solid var(--line);border-radius:14px;padding:18px 22px;margin-bottom:18px}
.card h2{margin:0 0 14px;font-size:14px;font-weight:500;display:flex;align-items:center;gap:9px;text-transform:uppercase;letter-spacing:.04em;color:#cfd6e4}
.card h2:before{content:'';width:4px;height:15px;background:var(--accent);border-radius:3px}
.grid2{display:grid;grid-template-columns:1fr 1fr;gap:18px}
table{width:100%;border-collapse:collapse;font-size:13px}
th,td{text-align:left;padding:9px 10px;border-bottom:1px solid var(--line);vertical-align:top}
th{color:var(--muted);font-weight:500;font-size:11px;text-transform:uppercase;letter-spacing:.04em}
tr:last-child td{border-bottom:none}
.total td{font-weight:500;border-top:2px solid #313748;color:#fff}
.kv{display:flex;justify-content:space-between;gap:14px;padding:7px 0;border-bottom:1px solid var(--line)}
.kv:last-child{border-bottom:none}.kv .k{color:var(--muted)}
.pill{display:inline-block;padding:2px 11px;border-radius:999px;font-size:12px;font-weight:500;line-height:1.6}
.pill.ok{background:rgba(63,185,120,.16);color:var(--ok)}
.pill.warn{background:rgba(224,168,58,.16);color:var(--warn)}
.pill.crit{background:rgba(224,86,79,.16);color:var(--crit)}
.pill.mut{background:#222634;color:var(--muted)}
.drow{margin-bottom:14px}.drow:last-child{margin-bottom:0}
.dtop{display:flex;justify-content:space-between;margin-bottom:6px;font-size:13px}
.mono{font-family:Consolas,monospace;font-size:12px;color:#c4ccda}
.nowrap{white-space:nowrap}
.headline{font-size:20px;font-weight:500;margin-bottom:14px}
.find{border-left:4px solid var(--line);background:#11131b;border-radius:8px;padding:12px 16px;margin-bottom:10px}
.find.crit-l{border-left-color:var(--crit)}.find.warn-l{border-left-color:var(--warn)}
.ft{display:flex;justify-content:space-between;align-items:flex-start;gap:14px;font-weight:500}.ft .pill{white-space:nowrap}
.fm{color:var(--muted);margin-top:4px}
.fine{color:var(--muted);font-size:13px;margin-top:12px}.fine b{color:#c4ccda;font-weight:500}
.foot{text-align:center;color:var(--muted);font-size:12px;margin-top:6px}
</style></head><body><div class='wrap'>

<div class='hdr'>
  <h1>ITMT <b>$ed</b> &middot; System Report</h1>
  <div class='meta'><span>Host <b>$(_enc $s.Hostname)</b></span><span>User <b>$(_enc $s.User)</b></span><span>Model <b>$(_enc $s.Model)</b></span><span>Generated <b>$now</b></span></div>
</div>

$sumBlock

$ticketBlock

$kpis

<div class='grid2'>
  <div class='card'><h2>System</h2>
    <div class='kv'><span class='k'>Operating system</span><span>$(_enc $s.OS)</span></div>
    <div class='kv'><span class='k'>BIOS</span><span>$(_enc $s.BIOS)</span></div>
    <div class='kv'><span class='k'>CPU</span><span>$(_enc $s.CPU)</span></div>
    <div class='kv'><span class='k'>Cores</span><span>$(_enc $s.Cores)</span></div>
    <div class='kv'><span class='k'>Domain</span><span>$(_enc $s.Domain)</span></div>
    <div class='kv'><span class='k'>Admin rights</span><span>$(if($s.IsAdmin){"<span class='pill ok'>Yes</span>"}else{"<span class='pill mut'>No</span>"})</span></div>
  </div>
  <div class='card'><h2>Disk Space</h2>$diskBars</div>
</div>

$pair

$diagBlock

$cleanBlock

<div class='foot'>Generated by ITMT $ed v$ver</div>
</div></body></html>
"@
}

function New-ItmtTicketSummary ($D) {
    $s = $D.System; $disk = @($D.Disk); $bat = $D.Battery; $enr = $D.Enrollment; $pr = $D.PendingReboot
    $dC = $disk | Where-Object Drive -eq 'C' | Select-Object -First 1
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("## IT Support Summary")
    if ($D.Ticket) { [void]$sb.AppendLine("Ticket: $($D.Ticket)") }
    [void]$sb.AppendLine("Date: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    [void]$sb.AppendLine("")
    $found = @(Get-ReportFindings $D)
    if ($found.Count) {
        $probs = @($found | Where-Object { $_.Level -eq 'crit' -or $_.Level -eq 'warn' })
        [void]$sb.AppendLine("$(Get-HealthHeadline $found)$(if ($probs.Count) { ':' } else { '.' })")
        foreach ($p in $probs) { [void]$sb.AppendLine("- $(if ($p.Level -eq 'crit') { 'FIX FIRST: ' })$($p.Title)") }
        $mut = @($found | Where-Object { $_.Level -eq 'mut' } | ForEach-Object { $_.Title })
        if ($mut.Count) { [void]$sb.AppendLine("Could not check: $($mut -join ', ')") }
        [void]$sb.AppendLine("")
    }
    [void]$sb.AppendLine("Device:")
    [void]$sb.AppendLine("- Host: $($s.Hostname)  |  Model: $($s.Model)")
    [void]$sb.AppendLine("- OS: $($s.OS)")
    [void]$sb.AppendLine("- CPU: $($s.CPU) ($($s.Cores))  |  RAM: $($s.RamUsed)/$($s.RamTotal) GB ($($s.RamPct)%)")
    if ($dC)  { [void]$sb.AppendLine("- Disk C: $($dC.'Free(GB)') GB free ($($dC.'Used%')% used)") }
    if ($bat -and $bat.Health) { [void]$sb.AppendLine("- Battery: $($bat.Charge)% charge, $($bat.Health)% health (wear $($bat.Wear)%)") }
    [void]$sb.AppendLine("- Uptime: $($s.Uptime)")
    if ($enr -or $pr) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine($(if ($enr) { "Management:" } else { "Status:" }))
        if ($enr) {
            [void]$sb.AppendLine("- Azure AD joined: $($enr.AzureAdJoined)  |  Domain joined: $($enr.DomainJoined)")
            if ($enr.TenantName) { [void]$sb.AppendLine("- Tenant: $($enr.TenantName)") }
            if ($enr.MDM)        { [void]$sb.AppendLine("- MDM: $($enr.MDM)") }
            if ($enr.DeviceId)   { [void]$sb.AppendLine("- Device ID: $($enr.DeviceId)") }
        }
        if ($pr) { [void]$sb.AppendLine("- Reboot pending: $(if($pr.Pending){'YES - '+($pr.Reasons -join ', ')}else{'No'})") }
    }
    if (@($D.Cleanup).Count) {
        $td = (@($D.Cleanup) | Measure-Object Deleted -Sum).Sum
        $tm = [math]::Round((@($D.Cleanup) | Measure-Object FreedMB -Sum).Sum,1)
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("Actions: cleanup freed $tm MB ($td files).")
        foreach ($row in $D.Cleanup) { if ($row.Note) { [void]$sb.AppendLine("$($row.Label): $($row.Note)") } }
    }
    if ($D.Notes) {
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("Notes:")
        [void]$sb.AppendLine($D.Notes)
    }
    $sb.ToString()
}
