# ITMT test runner - dependency-free (no Pester required).
# Exercises the pure renderer/library functions in windows/itmt-lib.ps1.
# Usage:  powershell -ExecutionPolicy Bypass -File .\tests\run-tests.ps1
# Exit code = number of failed assertions (0 = all pass).

. (Join-Path $PSScriptRoot "..\windows\itmt-lib.ps1")
. (Join-Path $PSScriptRoot "..\windows\itmt-triage.ps1")
. (Join-Path $PSScriptRoot "..\windows\itmt-data.ps1")   # Get-ItmtDesktop, Remove-WithCount

$script:pass = 0; $script:fail = 0
function Assert ($cond, $msg) {
    if ($cond) { $script:pass++; Write-Host "  [PASS] $msg" -ForegroundColor Green }
    else       {
        $script:fail++; Write-Host "  [FAIL] $msg" -ForegroundColor Red
        if ($env:GITHUB_ACTIONS) { Write-Host "::error::tests: $msg" }
    }
}
function Has ($text, $needle, $msg) { Assert ($text -and $text.Contains($needle)) $msg }

# --- sample data --------------------------------------------------------------
$full = @{
    System = [PSCustomObject]@{ Hostname='WS-01'; Model='HP EliteBook'; OS='Windows 11'; BIOS='vP80';
        Domain='CONTOSO'; CPU='i7'; Cores='10C/12T'; RamTotal=16; RamUsed=12; RamPct=75;
        Uptime='2d 0h 0m'; LastBoot='2026-06-03'; User='tester'; IsAdmin=$true }
    Disk = @([PSCustomObject]@{ Drive='C'; 'Total(GB)'=476; 'Used(GB)'=421; 'Free(GB)'=55; 'Used%'=89 })
    Battery = [PSCustomObject]@{ Charge=62; Status='Discharging'; DesignMwh=56999; FullMwh=41230; Health=72.3; Wear=27.7; Cycle=412 }
    Enrollment = [PSCustomObject]@{ AzureAdJoined='YES'; DomainJoined='NO'; TenantName='Contoso'; MDM='Intune'; DeviceId='abc-123' }
    PendingReboot = [PSCustomObject]@{ Pending=$true; Reasons=@('Windows Update') }
    Diag = [ordered]@{
        BitLocker = @([PSCustomObject]@{ Drive='C:'; Protection='On'; Encryption='100%'; Status='FullyEncrypted'; RecoveryKeyId='K-1' })
        Updates = [PSCustomObject]@{ LastSearch='x'; LastInstall='y'; Failures=@(1,2,3) }
        DiskHealth = @([PSCustomObject]@{ Disk='Micron'; Media='SSD'; Health='Healthy'; 'Size(GB)'=477 })
        ProblemDevices = @([PSCustomObject]@{ Name='LTE Module'; ErrorCode=22 })
        Crashes = @([PSCustomObject]@{ TimeCreated='2026-05-30'; Type='BugCheck'; Detail='0x7E' })
    }
    Cleanup = @([PSCustomObject]@{ Label='User Temp'; Deleted=100; Skipped=2; FreedMB=50.5 })
    Findings = @(Get-HealthFindings @{ Topic='All'; Failed=@('antivirus'); DiskC=@{FreeGB=4}; Reboot=$true; BadDevices=@('Cam <1>'); Startup=3 })
    Ticket = 'INC001'; Notes = "line1`r`nline2"; Version = 'test'
}
$minimal = @{
    System = $full.System; Disk = @(); Battery = $null; Enrollment = $null; PendingReboot = $null
    Diag = $null; Cleanup = @(); Ticket = ''; Notes = ''; Version = 'test'
}

Write-Host "`n_enc / _bar helpers" -ForegroundColor Cyan
$enc = _enc "<a>&"
Has $enc '&lt;'  "_enc encodes <"
Has $enc '&gt;'  "_enc encodes >"
Has $enc '&amp;' "_enc encodes &"
Has (_bar 80 'warn') "width:80%"    "_bar emits width"
Has (_bar 80 'warn') "class='warn'" "_bar emits class"

Write-Host "`nNew-ItmtHtmlReport (full data)" -ForegroundColor Cyan
$h = New-ItmtHtmlReport $full
Has $h '<!DOCTYPE html'        "renders an HTML document"
Has $h 'WS-01'                 "includes hostname"
Has $h "class='kpis'"          "includes KPI tiles"
Has $h 'Battery'               "includes battery card"
Has $h 'Device and Management' "includes device/management card"
Has $h 'INC001'                "includes ticket number"
Has $h 'Disk Health'           "includes disk health (from Diag)"
Has $h 'BitLocker'             "includes BitLocker (from Diag)"
Has $h 'Cleanup Performed'     "includes cleanup summary"
Has $h 'line1<br>line2'        "notes newlines become <br>"

Write-Host "`nReport summary (problems first)" -ForegroundColor Cyan
Assert ($h.IndexOf('<h2>Summary') -gt 0 -and $h.IndexOf('<h2>Summary') -lt $h.IndexOf("class='kpis'")) "the summary comes before everything else"
Has $h '4 things need attention' "headline counts the Home findings and the worn battery"
Assert ($h.IndexOf('almost full') -lt $h.IndexOf('A restart is waiting')) "worst problem first"
Has $h 'Cam &lt;1&gt;'           "findings are HTML-encoded"
Has $h 'Could not check:</b> antivirus' "what could not be read is said so"
Has $h 'holds 72.3%'             "battery wear is in the summary"
Has $h 'drive encryption (BitLocker)' "protected drives are listed as fine"
Has $h '>Disabled</span>'        "a device disabled on purpose is not shown as an error"
$t = New-ItmtTicketSummary $full
Assert ($t.Contains('- FIX FIRST: Drive C: is almost full') -and $t.IndexOf('almost full') -lt $t.IndexOf('Device:')) "the text summary starts with the problems too"
$none = $full.Clone(); $none.Findings = @()
Assert (-not (New-ItmtHtmlReport $none).Contains('<h2>Summary') -and -not (New-ItmtTicketSummary $none).Contains('No problems')) "nothing checked: no summary, never 'no problems'"
$fine = $minimal.Clone(); $fine.Findings = @(Get-HealthFindings @{ DiskC=@{FreeGB=120} })
Assert ((New-ItmtHtmlReport $fine).Contains('No problems found') -and (New-ItmtTicketSummary $fine).Contains('No problems found.')) "a healthy PC says so"
$bl = $fine.Clone(); $bl.Diag = @{ BitLocker = @([PSCustomObject]@{ Drive='C:'; Protection='Off' }) }
Assert (@(Get-ReportFindings $bl)[0].Title -eq 'BitLocker protection is off on C:') "an unprotected drive is a problem"

Write-Host "`nNew-ItmtHtmlReport (minimal data - no battery/diag/cleanup)" -ForegroundColor Cyan
$m = New-ItmtHtmlReport $minimal
Has $m '<!DOCTYPE html' "minimal still renders HTML"
Has $m 'WS-01'          "minimal includes hostname"
Has $m 'N/A'            "battery KPI shows N/A when no battery"
Assert (-not $m.Contains('Device and Management')) "no device card when no enrollment/reboot"
Assert (-not $m.Contains('Cleanup Performed'))      "no cleanup card when nothing cleaned"

Write-Host "`nGet-MetricLevel (thresholds)" -ForegroundColor Cyan
Assert ((Get-MetricLevel 95 'ram')      -eq 'crit') "ram >=90 is crit"
Assert ((Get-MetricLevel 75 'ram')      -eq 'warn') "ram 70-89 is warn"
Assert ((Get-MetricLevel 40 'ram')      -eq 'ok')   "ram <70 is ok"
Assert ((Get-MetricLevel 96 'diskUsed') -eq 'crit') "disk >=95 is crit"
Assert ((Get-MetricLevel 45 'batHealth')-eq 'crit') "battery health <50 is crit"
Assert ((Get-MetricLevel 90 'batHealth')-eq 'ok')   "battery health >80 is ok"

Write-Host "`nTest-NetTarget (network input validation)" -ForegroundColor Cyan
Assert (Test-NetTarget '8.8.8.8')                 "accepts an IPv4 literal"
Assert (Test-NetTarget 'server-01.contoso.com')   "accepts an FQDN"
Assert (Test-NetTarget 'fe80::1')                 "accepts an IPv6 literal"
Assert (-not (Test-NetTarget ''))                 "rejects empty"
Assert (-not (Test-NetTarget '   '))              "rejects whitespace"
Assert (-not (Test-NetTarget "a; rm -rf /"))      "rejects a shell metachar payload"
Assert (-not (Test-NetTarget '8.8.8.8 -t'))       "rejects a target with an embedded space/flag"
Assert (-not (Test-NetTarget "host`$(calc)"))     "rejects a subexpression payload"
Assert (-not (Test-NetTarget ('a'*254)))          "rejects over-long input (>253)"
Assert (-not (Test-NetTarget '-t'))               "rejects a leading dash (would be a ping option)"
Assert (Test-NetTarget '::1')                     "accepts IPv6 loopback (leading colon)"

Write-Host "`nConvertTo-PingCount (ping -n validation)" -ForegroundColor Cyan
Assert ((ConvertTo-PingCount '')     -eq 4)    "empty defaults to 4"
Assert ((ConvertTo-PingCount '  ')   -eq 4)    "whitespace defaults to 4"
Assert ((ConvertTo-PingCount '10')   -eq 10)   "parses a valid integer"
Assert ((ConvertTo-PingCount '1')    -eq 1)    "accepts the lower bound"
Assert ((ConvertTo-PingCount '10000')-eq 10000) "accepts the upper bound"
Assert ($null -eq (ConvertTo-PingCount '0'))     "rejects 0"
Assert ($null -eq (ConvertTo-PingCount '10001')) "rejects over 10000"
Assert ($null -eq (ConvertTo-PingCount 'abc'))   "rejects non-numeric"
Assert ($null -eq (ConvertTo-PingCount '4; ping evil')) "rejects an injection payload"

Write-Host "`nTest-OwnershipTarget (v1.15 - permission-fixer path guard)" -ForegroundColor Cyan
Assert (Test-OwnershipTarget 'D:\Photos')                     "accepts a normal data folder"
Assert (Test-OwnershipTarget 'C:\Users\me\Documents\Old')     "accepts a deep user path"
Assert (Test-OwnershipTarget 'E:\Backups\2026\')              "accepts trailing backslash"
Assert (-not (Test-OwnershipTarget ''))                       "rejects empty"
Assert (-not (Test-OwnershipTarget 'C:\'))                    "rejects a drive root"
Assert (-not (Test-OwnershipTarget 'C:'))                     "rejects a bare drive"
Assert (-not (Test-OwnershipTarget 'C:\Windows'))             "rejects C:\Windows"
Assert (-not (Test-OwnershipTarget 'C:\Windows\System32'))    "rejects under C:\Windows"
Assert (-not (Test-OwnershipTarget 'C:\Program Files\App'))   "rejects under Program Files"
Assert (-not (Test-OwnershipTarget 'C:\ProgramData\x'))       "rejects under ProgramData"
Assert (-not (Test-OwnershipTarget '\\srv\share'))            "rejects a UNC path"
Assert (-not (Test-OwnershipTarget 'D:\a"; del x'))           "rejects a quote/injection payload"
Assert (-not (Test-OwnershipTarget 'C:\Users\..\Windows'))    "rejects .. traversal back to C:\Windows"
Assert (-not (Test-OwnershipTarget 'C:\\Windows'))           "rejects an empty segment (C:\\Windows)"
Assert (-not (Test-OwnershipTarget 'C:\Windows.'))           "rejects a trailing dot (Windows strips it)"
Assert (-not (Test-OwnershipTarget 'C:\Windows \System32'))  "rejects a trailing space in a segment"
Assert (-not (Test-OwnershipTarget 'C:\PROGRA~1\App'))       "rejects an 8.3 short name"
Assert (-not (Test-OwnershipTarget 'C:\Users'))              "rejects the bare Users root"
Assert (-not (Test-OwnershipTarget 'C:\System Volume Information')) "rejects System Volume Information"
Assert (-not (Test-OwnershipTarget 'C:\x\$(calc)'))          "rejects a `$( subexpression payload"
Assert (Test-OwnershipTarget 'D:\My Files\Old Stuff')       "accepts spaces inside segments"

Write-Host "`nTest-BackupDestination (v1.15 - robocopy /MIR destination guard)" -ForegroundColor Cyan
Assert (Test-BackupDestination 'E:\ProfileBackup' 'C:\Users\me') "accepts a separate drive folder"
Assert (Test-BackupDestination 'D:\bk\me' 'C:\Users\me')         "accepts an unrelated path"
Assert (-not (Test-BackupDestination '' 'C:\Users\me'))          "rejects empty dest"
Assert (-not (Test-BackupDestination 'E:\' 'C:\Users\me'))       "rejects a drive root (MIR deletes!)"
Assert (-not (Test-BackupDestination 'C:\Windows\bk' 'C:\Users\me')) "rejects a system tree"
Assert (-not (Test-BackupDestination 'C:\Users\me' 'C:\Users\me'))   "rejects dest == source"
Assert (-not (Test-BackupDestination 'C:\Users\me\bk' 'C:\Users\me')) "rejects dest inside source"
Assert (-not (Test-BackupDestination 'C:\Users' 'C:\Users\me'))       "rejects source inside dest"
Assert (-not (Test-BackupDestination 'E:\a`| evil' 'C:\Users\me'))    "rejects an injection payload"
Assert (-not (Test-BackupDestination 'D:\Backup\..' 'C:\Users\me'))   "rejects .. resolving to a drive root (MIR deletes!)"
Assert (-not (Test-BackupDestination 'C:\Users\me\..\me\bk' 'C:\Users\me')) "rejects .. hiding a dest inside the source"
Assert (-not (Test-BackupDestination 'D:\bk\$(calc)' 'C:\Users\me'))  "rejects a `$( subexpression payload"
Assert (-not (Test-BackupDestination 'C:\Users\other' 'C:\Users\me'))       "rejects a sibling profile folder"

Write-Host "`nConvertTo-WipeDrive (v1.15 - cipher /w drive)" -ForegroundColor Cyan
Assert ((ConvertTo-WipeDrive 'C')     -eq 'C:\')  "bare letter normalizes"
Assert ((ConvertTo-WipeDrive 'd:')    -eq 'D:\')  "letter+colon normalizes + uppercases"
Assert ((ConvertTo-WipeDrive 'E:\')   -eq 'E:\')  "full form normalizes"
Assert ($null -eq (ConvertTo-WipeDrive ''))       "rejects empty"
Assert ($null -eq (ConvertTo-WipeDrive 'CC'))     "rejects two letters"
Assert ($null -eq (ConvertTo-WipeDrive '1'))      "rejects a digit"
Assert ($null -eq (ConvertTo-WipeDrive 'C; evil')) "rejects an injection payload"

Write-Host "`nConvertTo-PortNumber (port test validation)" -ForegroundColor Cyan
Assert ((ConvertTo-PortNumber '')      -eq 443)   "empty defaults to 443"
Assert ((ConvertTo-PortNumber '  ')    -eq 443)   "whitespace defaults to 443"
Assert ((ConvertTo-PortNumber '3389')  -eq 3389)  "parses a valid port"
Assert ((ConvertTo-PortNumber '1')     -eq 1)     "accepts the lower bound"
Assert ((ConvertTo-PortNumber '65535') -eq 65535) "accepts the upper bound"
Assert ($null -eq (ConvertTo-PortNumber '0'))     "rejects 0"
Assert ($null -eq (ConvertTo-PortNumber '65536')) "rejects over 65535"
Assert ($null -eq (ConvertTo-PortNumber 'rdp'))   "rejects non-numeric"
Assert ($null -eq (ConvertTo-PortNumber '443; evil')) "rejects an injection payload"

Write-Host "`nTest-UncPath / Test-CredTarget / ConvertTo-AroundTime (v5.4)" -ForegroundColor Cyan
Assert (Test-UncPath '\\srv01\share')                    "accepts \\server\share"
Assert (Test-UncPath '\\srv01.contoso.com\it$\tools')    "accepts FQDN + hidden share + subfolder"
Assert (Test-UncPath '\\srv01\my share\sub folder')      "accepts spaces in share/folder names"
Assert (-not (Test-UncPath ''))                          "rejects empty UNC"
Assert (-not (Test-UncPath '\\srv01'))                   "rejects server without share"
Assert (-not (Test-UncPath 'C:\temp'))                   "rejects a local path"
Assert (-not (Test-UncPath '\\srv01\share"; calc'))      "rejects quote/injection payload"
Assert (Test-CredTarget 'TERMSRV/host01')                "accepts a TERMSRV target"
Assert (Test-CredTarget 'Domain:target=fileserver')      "accepts a Domain:target name"
Assert (-not (Test-CredTarget ''))                       "rejects empty cred target"
Assert (-not (Test-CredTarget 'bad"quote'))              "rejects embedded quote"
$at = ConvertTo-AroundTime '14:02'
Assert ($at -and $at.Hour -eq 14 -and $at.Date -eq (Get-Date).Date) "HH:mm parses as today"
Assert ((ConvertTo-AroundTime '2026-07-01 09:30').Day -eq 1) "full date-time parses"
Assert ($null -eq (ConvertTo-AroundTime 'not-a-time'))   "rejects garbage time"
Assert ($null -eq (ConvertTo-AroundTime ''))             "empty time is null"

Write-Host "`nConvertFrom-VssWriters (v5.5 - vssadmin text parser)" -ForegroundColor Cyan
$vssSample = @'
vssadmin 1.1 - Volume Shadow Copy Service administrative command-line tool
(C) Copyright 2001-2013 Microsoft Corp.

Writer name: 'Task Scheduler Writer'
   Writer Id: {d61d61c8-d73a-4eee-8cdd-f6f9786b7124}
   Writer Instance Id: {1bddd48e-5052-49db-9b07-b96f96727e6b}
   State: [1] Stable
   Last error: No error

Writer name: 'SqlServerWriter'
   Writer Id: {a65faa63-5ea8-4ebc-9dbd-a0c4db26912a}
   Writer Instance Id: {2bddd48e-5052-49db-9b07-b96f96727e6c}
   State: [8] Failed
   Last error: Non-retryable error
'@
$vw = @(ConvertFrom-VssWriters $vssSample)
Assert ($vw.Count -eq 2)                              "parses two writers"
Assert ($vw[0].Writer -eq 'Task Scheduler Writer')    "first writer name"
Assert ($vw[0].State -eq 'Stable')                    "healthy state parsed"
Assert ($vw[1].State -eq 'Failed')                    "failed state parsed"
Assert ($vw[1].'Last error' -eq 'Non-retryable error') "last error parsed"
Assert (@(ConvertFrom-VssWriters 'no writers here').Count -eq 0) "garbage input yields empty"

Write-Host "`nGet-MetricLevel (sigAge - Defender signature age)" -ForegroundColor Cyan
Assert ((Get-MetricLevel 2 'sigAge') -eq 'ok')   "sig age <=3 days is ok"
Assert ((Get-MetricLevel 5 'sigAge') -eq 'warn') "sig age 4-7 days is warn"
Assert ((Get-MetricLevel 9 'sigAge') -eq 'crit') "sig age >7 days is crit"

Write-Host "`nGet-MetricLevel (winsat - hardware-class scores)" -ForegroundColor Cyan
Assert ((Get-MetricLevel 8.9 'winsat') -eq 'ok')   "winsat >=6 is ok (modern hardware)"
Assert ((Get-MetricLevel 5.4 'winsat') -eq 'warn') "winsat 4-5.9 is warn (aging/HDD-class)"
Assert ((Get-MetricLevel 3.2 'winsat') -eq 'crit') "winsat <4 is crit (ancient)"

Write-Host "`nNew-ItmtTicketSummary" -ForegroundColor Cyan
$t = New-ItmtTicketSummary $full
Has $t '## IT Support Summary' "summary has heading"
Has $t 'INC001'                "summary has ticket"
Has $t 'WS-01'                 "summary has host"
Has $t 'Reboot pending: YES'   "summary shows reboot pending"
Has $t 'cleanup freed'         "summary notes cleanup"
$t2 = New-ItmtTicketSummary $minimal
Has $t2 '## IT Support Summary' "minimal summary still renders"
Assert (-not $t2.Contains('Battery:')) "no battery line when no battery"

Write-Host "`nGet-PillColors / Get-LevelColor (shared theme palette)" -ForegroundColor Cyan
$script:T = $script:THEMES.Dark
Assert ((Get-PillColors 'ok')[1]   -eq '#4FD08B') "dark ok pill fg"
Assert ((Get-PillColors 'nope')[0] -eq '#20242E') "unknown level falls back to muted"
Assert ((Get-LevelColor 'crit')    -eq '#D45B53') "dark crit bar fill"
$script:T = $script:THEMES.Light
Assert ((Get-PillColors 'ok')[1]   -eq '#1B7A56') "light ok pill fg (darkened for WCAG 4.5:1)"
Assert ((Get-PillColors 'warn')[1] -eq '#8F5E13') "light warn pill fg (darkened for WCAG 4.5:1)"
Assert ((Get-PillColors 'mut')[1]  -eq '#5F6774') "light muted pill fg (darkened for WCAG 4.5:1)"
Assert ((Get-LevelColor 'warn')    -eq '#A66E0A') "light warn bar fill (3:1 on light track)"
Assert ((Get-LevelColor 'ok')      -eq '#1B7A56') "light ok bar fill (3:1 on light track)"

Write-Host "`nGet-ItmtDesktop / Resolve-UserDesktopPath (output location)" -ForegroundColor Cyan
$dt = Get-ItmtDesktop
Assert (-not [string]::IsNullOrWhiteSpace($dt)) "resolves a non-empty Desktop path"
$shell = [Environment]::GetFolderPath('Desktop')
if (-not (Get-SessionUser).IsOther) {
    Assert ($(if ($shell -and (Test-Path -LiteralPath $shell)) { $dt -eq $shell } else { $dt -eq (Join-Path $env:USERPROFILE 'Desktop') })) "follows the shell Desktop (OneDrive KFM), else falls back to the profile path"
}
Assert ((Resolve-UserDesktopPath '%USERPROFILE%\OneDrive - Contoso\Desktop' 'C:\Users\jdoe') -eq 'C:\Users\jdoe\OneDrive - Contoso\Desktop') "other user: expands USERPROFILE to THEIR profile"
Assert ((Resolve-UserDesktopPath '%userprofile%\Desktop' 'C:\Users\j$1doe\') -eq 'C:\Users\j$1doe\Desktop') "other user: '$' in a profile path is literal"
Assert ((Resolve-UserDesktopPath '\\srv\home\jdoe\Desktop' 'C:\Users\jdoe') -eq '\\srv\home\jdoe\Desktop') "other user: keeps a redirected UNC path"
Assert ((Resolve-UserDesktopPath '' 'C:\Users\jdoe') -eq 'C:\Users\jdoe\Desktop')            "other user: missing value falls back"
Assert ((Resolve-UserDesktopPath '%OneDrive%\Desktop' 'C:\Users\jdoe') -eq 'C:\Users\jdoe\Desktop') "other user: unknown variable falls back"

Write-Host "`nConvertTo-PsLiteral (quoting for command strings)" -ForegroundColor Cyan
$curly = [string][char]0x2019
foreach ($s in 'C:\Users\O''Brien\Desktop', "C:\a$curly; throw 'x'; ${curly}b", 'C:\$(throw 1)\`x', 'plain') {
    $back = try { & ([scriptblock]::Create((ConvertTo-PsLiteral $s))) } catch { 'THREW' }
    Assert ($back -ceq $s) "round-trips as one literal: $($s -replace '[^\x20-\x7E]','?')"
}
Assert (-not (Test-OwnershipTarget "D:\x$curly; calc; ${curly}y"))                 "rejects a typographic quote (PowerShell parses it as a string delimiter)"
Assert (-not (Test-BackupDestination "D:\x$curly; calc; ${curly}y" 'C:\Users\me')) "backup: rejects a typographic quote"
Assert (Test-OwnershipTarget ("D:\Atsargin" + [char]0x0117 + "s kopijos"))         "still accepts non-English folder names"

Write-Host "`nRemove-WithCount (honest cleanup numbers)" -ForegroundColor Cyan
$td = Join-Path $env:TEMP "itmt-test-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path (Join-Path $td 'sub') -Force | Out-Null
[IO.File]::WriteAllBytes((Join-Path $td 'free.bin'), (New-Object byte[] 2MB))
[IO.File]::WriteAllBytes((Join-Path $td 'sub\held.bin'), (New-Object byte[] 3MB))
$hold = [IO.File]::Open((Join-Path $td 'sub\held.bin'), 'Open', 'Read', 'None')
try { $r = Remove-WithCount -Path $td -Label 'T' } finally { $hold.Close() }
Assert ($r.Deleted -eq 1 -and $r.Skipped -eq 1) "a file in use is skipped, not counted as deleted"
Assert ($r.FreedMB -eq 2)                       "a skipped file's size is not reported as freed"
$r = Remove-WithCount -Path $td -Label 'T'
Assert ($r.Deleted -eq 1 -and $r.FreedMB -eq 3) "cleans the rest once it is released"
Assert ((Remove-WithCount -Path $td -Label 'T').Note -eq 'already clean') "an empty folder is 'already clean'"
Assert ((Remove-WithCount -Path '' -Label 'T').Note -eq 'path not found') "an empty path never becomes '\*'"
Remove-Item $td -Recurse -Force -ErrorAction SilentlyContinue

Write-Host "`nHome page findings (facts -> plain language)" -ForegroundColor Cyan
$good = @{ Topic='All'; Failed=@(); DiskC=@{FreeGB=120}; CleanableMB=10; Ram=@{Pct=40;App='x';AppMB=1}; Cpu=@{App='x';Pct=3}; UptimeDays=2; Reboot=$false
    Startup=4; DiskBad=@(); Antivirus=@{Enabled=$true;Realtime=$true;SigAgeDays=0}; UpdateDays=5; Net=@{Adapter=$true;Internet=$true;Dns=$true}
    Bsod=0; PowerLoss=0; AppCrash=@{Name='';Times=0}; BadDevices=@(); Print=@{Spooler='Running';Printers=1;Offline=@();Jobs=0;Stuck=0} }
$g = @(Get-HealthFindings $good)
Assert ($g.Count -eq 14 -and -not @($g | Where-Object { $_.Level -ne 'ok' }).Count) "a healthy PC gives only 'ok' findings"
Assert ((Get-HealthHeadline $g) -eq 'No problems found') "healthy headline"
$bad = @{ Topic='Print'; Failed=@('antivirus'); DiskC=@{FreeGB=4}; CleanableMB=5000; Ram=@{Pct=95;App='chrome';AppMB=4000}; Cpu=@{App='game';Pct=80}; UptimeDays=40; Reboot=$true
    Startup=30; DiskBad=@('Disk1 (Warning)'); Antivirus=@{Enabled=$true;Realtime=$false;SigAgeDays=0}; UpdateDays=90; Net=@{Adapter=$true;Internet=$true;Dns=$false}
    Bsod=1; PowerLoss=3; AppCrash=@{Name='app.exe';Times=5}; BadDevices=@('Camera'); Print=@{Spooler='Running';Printers=0;Offline=@('HP');Jobs=2;Stuck=2}
    SignIn=@{DomainJoined=$true;CloudJoined=$true;Trust='broken';DeviceAuthFailed=$true;TimeService=$false} }
$b = @(Get-HealthFindings $bad)
Assert (-not @($b | Where-Object { $_.Level -eq 'ok' }).Count) "a broken PC gives no 'ok' finding"
Assert (($b[0].Level -eq 'crit') -and ($b[-1].Level -eq 'mut') -and ($b[-1].Title -eq 'antivirus')) "worst first; what could not be read is listed, not called fine"
Assert (-not @($b | Where-Object { $_.Level -ne 'mut' -and (-not $_.Meaning -or -not $_.Action -or -not $_.ActionText) }).Count) "every problem explains itself and offers a next step"
Assert (@($b | Where-Object { $_.Title -like '*unexpectedly 2 time*' }).Count -eq 1) "blue screens are not counted twice as sudden shutdowns"
Assert (@($b | Where-Object { $_.Title -eq 'A restart is waiting' }).Count -eq 1 -and -not @($b | Where-Object { $_.Title -like '*not been restarted*' }).Count) "one restart message, not two"
Assert ((Get-HealthHeadline @($b[0])) -eq '1 thing needs attention') "singular headline"
Assert ((Get-HealthHeadline @(Get-HealthFindings @{ Failed=@('disk space') })) -like '*not everything could be checked') "a failed read is never reported as all clear"
$net = { param($h) @(Get-HealthFindings @{ Net=$h })[0].Title }
Assert ((& $net @{Adapter=$false}) -eq 'Not connected to any network') "internet: no adapter"
Assert ((& $net @{Adapter=$true;Internet=$false;Gateway='1.1.1.1';GatewayOk=$false}) -eq 'The router does not answer') "internet: router silent"
Assert ((& $net @{Adapter=$true;Internet=$false;Gateway='1.1.1.1';GatewayOk=$true}) -like 'The router works*') "internet: provider down"
Assert (@(Get-HealthFindings @{ SignIn=@{DomainJoined=$true;Trust='unknown';TimeService=$true} })[0].Title -like '*cannot be reached') "an unreachable domain is not called a broken trust"
Assert (@(Get-HealthFindings @{ Antivirus=@{ThirdParty='Acme'} })[0].Level -eq 'ok') "third-party antivirus is fine"
$one = @(Get-HealthFindings @{ Topic='Print'; Bsod=1; PowerLoss=2; BadDevices=@('Camera'); Print=@{Spooler='Running';Printers=1;Stuck=1} } | ForEach-Object { $_.Title })
Assert (($one -contains '1 device is not working properly') -and ($one -contains '1 print job is stuck') -and ($one -contains 'The PC turned off unexpectedly 1 time in the last 30 days')) "singular wording"
Assert (-not @(@($one) + @($b | ForEach-Object { $_.Title }) | Where-Object { $_ -like '*(s)*' }).Count) "no '(s)' in any title"
Assert (@(Get-HealthFindings @{ Ram=@{Pct=95;App='chrome';AppMB=5120} })[0].Meaning -like '*(5 GB)*') "large app memory is shown in GB"
Assert (@(Get-HealthFindings @{ Topic='All'; Print=@{Spooler='Running';Printers=0;Offline=@()} })[0].Title -like '*no printer installed*') "a PC without a printer is not told that printing is fine"
# Every button a finding can offer must exist in the GUI (Enterprise has no startup apps, Personal no work sign-in).
$keys = @(@($b) + @(Get-HealthFindings @{ Topic='Print'; Print=@{Spooler='Stopped'}; Net=@{Adapter=$false} }) + @(Get-HealthFindings @{ Topic='Print'; Print=@{Spooler='Running';Printers=1;Jobs=1} }) +
    @(Get-HealthFindings @{ Net=@{Adapter=$true} }) + @('Slow','Internet','Crash','Print','Disk','SignIn','All' | ForEach-Object { Get-HealthNextStep $_ }) | ForEach-Object { $_.Action } | Where-Object { $_ } | Sort-Object -Unique)
foreach ($e in @{ File='itmt-personal-gui.ps1'; Skip='Enroll','Trust','TimeSync' }, @{ File='itmt-enterprise-gui.ps1'; Skip=@('Startup') }) {
    $src = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "..\windows\$($e.File)"))
    $miss = @($keys | Where-Object { $e.Skip -notcontains $_ -and $src -notmatch "(?m)^    $_ += @\{ Page=" })
    # The simple view hides Uid="adv" elements, so a finding must never lead to one of those.
    $xsrc = if ($e.File -like '*enterprise*') { [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\windows\itmt-ent-xaml.ps1')) } else { $src }
    $used = @([regex]::Matches($src, "@\{ Page='\w+'; +Button='(\w+)'") | ForEach-Object { $_.Groups[1].Value })
    $hid  = @($used | Where-Object { $xsrc -match "x:Name=`"$_`" Uid=`"adv`"" })
    Assert ($used.Count -ge 18 -and -not $hid.Count) "$($e.File): no finding leads to a hidden button$(if ($hid.Count) { ' - hidden: ' + ($hid -join ', ') })"
    Assert ($keys.Count -ge 18 -and -not $miss.Count) "$($e.File): every finding's button exists$(if ($miss.Count) { ' - missing: ' + ($miss -join ', ') })"
}
Assert (@(try { Get-ProblemCheck 'Nope' } catch { 'threw' })[0] -eq 'threw') "an unknown check fails instead of saying 'no problems'"

# Safety regressions. Provider doubles stay local and never touch Windows services or files.
& {
    $prompt = Get-CleanupPrompt @('Recycle') @() 'LAB\tester'
    Assert ($prompt -match 'Permanently' -and $prompt.Contains('LAB\tester') -and $prompt -match 'cannot be undone') 'bin warning names account and irreversible deletion'
    foreach ($file in 'ent-handlers','personal-gui') {
        $code = Get-Content (Join-Path $PSScriptRoot "../windows/itmt-$file.ps1") -Raw
        $quick = ($code -split 'btnQuickOpt"\)\.Add_Click')[1] -split '\r?\n\}\)' | Select-Object -First 1
        Assert ($quick -match 'UserTemp' -and $quick -notmatch 'Recycle|WuCache' -and $code.Contains('Get-CleanupPrompt $steps')) "$file quick plan excludes bin and updates, manual prompt uses selection"
    }
    $state = @{ Status='Running'; Stops=0; Starts=0; Deletes=0; Mode='deny' }
    function Get-Service { [pscustomobject]@{Status=$state.Status; StartType='Manual'} }
    function Stop-Service {
        $state.Stops++
        if ($state.Mode -eq 'deny') { throw 'denied' }
        if ($state.Mode -ne 'ignore') { $state.Status='Stopped' }
    }
    function Start-Service {
        $state.Starts++
        if ($state.Mode -eq 'restart') { throw 'denied' }
        $state.Status='Running'
    }
    function Remove-WithCount { $state.Deletes++; if ($state.Mode -eq 'delete') { throw 'locked' } }
    function Clear-RecycleBin { throw 'bin denied' }
    $failure = try { Invoke-CleanupSet @('Recycle') } catch { "$_" }
    Assert ($failure -match 'bin denied') 'bin error cannot return emptied'
    foreach ($mode in 'deny','ignore') {
        $state.Mode=$mode
        $failure = try { Invoke-CleanupSet @('WuCache') } catch { "$_" }
        Assert ($failure -and !$state.Deletes -and !$state.Starts) "no deletion or restart after $mode stop"
    }
    $state.Mode='delete'
    $failure = try { Invoke-CleanupSet @('WuCache') } catch { "$_" }
    Assert ($failure -match 'locked' -and $state.Status -eq 'Running' -and $state.Starts -eq 1) 'restore running service on deletion failure'
    $state.Status='Stopped'; $state.Mode='ok'
    Invoke-CleanupSet @('WuCache')
    Assert ($state.Status -eq 'Stopped' -and $state.Starts -eq 1 -and $state.Stops -eq 3 -and $state.Deletes -eq 2) 'initially stopped service left alone'
    $state.Status='Running'; $state.Mode='restart'
    $failure = try { Invoke-CleanupSet @('WuCache') } catch { "$_" }
    Assert ($failure -match 'restoration failed') 'restart failure visible'
}
Assert ((Get-LongJobOutcome 'exception' 0 0 $false) -eq 'failed') 'terminating job error'
Assert ((Get-LongJobOutcome '' 1 0 $false) -eq 'failed') 'stream error overrides partial success'
Assert ((Get-LongJobOutcome '' 0 1 $false) -like 'failed*') 'native failure'
Assert ((Get-LongJobOutcome '' 0 7 $true) -like 'complete*' -and (Get-LongJobOutcome '' 0 8 $true) -like 'failed*') 'Robocopy exit boundary'
foreach ($path in 'D:\Users\other\sub','D:\bk:stream','D:\bk/../Users','D:\NUL','D:\staff\other\sub','D:\staff') {
    Assert (-not (Test-BackupDestination $path 'C:\Users\me' @('D:\staff\other'))) "unsafe backup path $path"
}
& {
    function Get-DiskInfo { [pscustomobject]@{Drive='C';'Free(GB)'=100} }
    function Get-CleanupSizes { [pscustomobject]@{MB=0} }
    function Get-DiskHealth { foreach ($value in $values) { [pscustomobject]@{Disk='fixture';Health=$value} } }
    $values = @('Healthy','Unknown','')
    $rows = @(Get-ProblemCheck Disk)
    Assert (($rows | Where-Object Title -eq 'disk condition').Level -eq 'mut' -and (Get-HealthHeadline $rows) -notmatch 'No problems') 'mixed disk readings remain incomplete'
    $values += 'Warning'
    $rows = @(Get-ProblemCheck Disk)
    Assert ($rows.Level -contains 'crit' -and $rows.Level -contains 'mut') 'disk fault and unavailable reading coexist'
    function Get-SystemSummary { throw 'missing' }
    function Get-TopProcessSample { throw 'missing' }
    function Get-PendingReboot { throw 'missing' }
    function Get-AllStartupItems { throw 'missing' }
    function Get-DefenderStatus { throw 'missing' }
    function Get-HotFix { throw 'missing' }
    function Get-NetFacts { throw 'missing' }
    function Get-EventsSince { throw 'missing' }
    function Get-ProblemDevices {}
    function Get-PrintFacts { throw 'denied' }
    $rows = @(Get-ProblemCheck All)
    Assert (@($rows | Where-Object { $_.Title -eq 'printing' -and $_.Level -eq 'mut' }).Count -eq 1) 'printing failure retains label after devices'
}
$partial = $fine.Clone()
$partial.Diag = [ordered]@{BitLocker=@(@{Protection='On'},@{Protection='Unknown'}); DiskHealth=@(@{Health=''})}
foreach ($rendered in (New-ItmtHtmlReport $partial),(New-ItmtTicketSummary $partial)) {
    Assert ($rendered -match 'Checks incomplete' -and $rendered -match 'BitLocker protection' -and $rendered -match 'disk condition' -and $rendered -notmatch 'No problems found|drive encryption \(BitLocker\)') 'incomplete summaries never claim success'
}
$partial.Diag.BitLocker += @{Protection='Off';Drive='D:'}
Assert ((New-ItmtTicketSummary $partial) -match 'off on D:') 'unknown does not mask unprotected volume'
$partial.Diag.BitLocker = @()
Assert ((New-ItmtTicketSummary $partial) -match 'BitLocker protection') 'empty BitLocker provider stays unavailable'
Assert ((Get-HealthHeadline @()) -notmatch 'No problems') 'empty check cannot claim success'

# Independent validation cases. Same rule: provider doubles only, no live service or file.
& {
    $wu = @{ Status='Running'; StartType='Manual'; Starts=0; Deletes=0 }
    function Get-Service {
        $o = [pscustomobject]@{ Status=$wu.Status; StartType=$wu.StartType }
        $o | Add-Member ScriptMethod WaitForStatus { $wu.Status = 'Stopped'; $this.Status = 'Stopped' } -PassThru
    }
    function Stop-Service { $wu.Status = 'StopPending'; throw 'stop timed out' }
    function Start-Service { $wu.Starts++; $wu.Status = 'Running' }
    function Remove-WithCount { $wu.Deletes++ }
    $failure = try { Invoke-CleanupSet @('WuCache') } catch { "$_" }
    Assert ($failure -match 'stop timed out' -and -not $wu.Deletes -and $wu.Starts -eq 1 -and $wu.Status -eq 'Running') 'a stop that times out deletes nothing and the service runs again'
    $wu.Status = 'Stopped'; $wu.StartType = 'Disabled'; $wu.Starts = 0
    $failure = try { Invoke-CleanupSet @('WuCache') } catch { "$_" }
    Assert ($failure -match 'unsafe' -and -not $wu.Deletes -and -not $wu.Starts) 'a disabled update service is refused and left alone'
}
# One unreadable provider must not discard everything else that was collected (the headless
# collector would exit 1 without a bundle).
foreach ($ed in @{ File='itmt-ent-data.ps1'; Fn='Get-FullDiagnostics' }, @{ File='itmt-per-data.ps1'; Fn='Get-PersonalDiagnostics' }) {
    & {
        . (Join-Path $PSScriptRoot "..\windows\$($ed.File)")
        function Get-SystemSummary { [pscustomobject]@{ Hostname='WS-01' } }
        function Get-DiskHealth { [pscustomobject]@{ Disk='fixture'; Health='Healthy' } }
        function Get-ProblemDevices { throw 'PnP query denied' }
        function Get-DiskInfo {}
        function Get-BatteryInfo {}
        function Get-EnrollmentInfo {}
        function Get-BitLockerInfo {}
        function Get-PendingReboot {}
        function Get-UpdateInfo {}
        function Get-CrashHistory {}
        $d = try { & $ed.Fn } catch { $null }
        Assert ($d -and $d.System.Hostname -eq 'WS-01' -and @($d.DiskHealth).Count -eq 1) "$($ed.Fn) keeps its other results when the device query fails"
    }
}
# The action log is the device record: a failed command must not be logged as done.
$entCode = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\windows\itmt-ent-handlers.ps1'))
foreach ($b in 'btnFlush','btnRestart','btnRestartAbort') {
    $body = ($entCode -split [regex]::Escape("`"$b`").Add_Click"))[1] -split '\r?\n\}\)' | Select-Object -First 1
    Assert ($body -match 'Write-ActionLog' -and $body -match 'LASTEXITCODE') "Enterprise $b checks the exit code before logging success"
}

# --- result -------------------------------------------------------------------
Write-Host ""
$total = $script:pass + $script:fail
if ($script:fail -eq 0) { Write-Host "ALL $total TESTS PASSED" -ForegroundColor Green }
else { Write-Host "$($script:fail) of $total FAILED" -ForegroundColor Red }
exit $script:fail
