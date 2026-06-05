# ITMT test runner - dependency-free (no Pester required).
# Exercises the pure renderer/library functions in windows/itmt-lib.ps1.
# Usage:  powershell -ExecutionPolicy Bypass -File .\tests\run-tests.ps1
# Exit code = number of failed assertions (0 = all pass).

. (Join-Path $PSScriptRoot "..\windows\itmt-lib.ps1")

$script:pass = 0; $script:fail = 0
function Assert ($cond, $msg) {
    if ($cond) { $script:pass++; Write-Host "  [PASS] $msg" -ForegroundColor Green }
    else       { $script:fail++; Write-Host "  [FAIL] $msg" -ForegroundColor Red }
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

Write-Host "`nNew-ItmtHtmlReport (minimal data - no battery/diag/cleanup)" -ForegroundColor Cyan
$m = New-ItmtHtmlReport $minimal
Has $m '<!DOCTYPE html' "minimal still renders HTML"
Has $m 'WS-01'          "minimal includes hostname"
Has $m 'N/A'            "battery KPI shows N/A when no battery"
Assert (-not $m.Contains('Device and Management')) "no device card when no enrollment/reboot"
Assert (-not $m.Contains('Cleanup Performed'))      "no cleanup card when nothing cleaned"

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

# --- result -------------------------------------------------------------------
Write-Host ""
$total = $script:pass + $script:fail
if ($script:fail -eq 0) { Write-Host "ALL $total TESTS PASSED" -ForegroundColor Green }
else { Write-Host "$($script:fail) of $total FAILED" -ForegroundColor Red }
exit $script:fail
