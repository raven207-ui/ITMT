# Headless preview of the ITMT HTML report using sample data.
# Renders every card so the layout/theme can be reviewed without the GUI.
# Usage:  powershell -ExecutionPolicy Bypass -File .\tools\preview-report.ps1

. (Join-Path $PSScriptRoot "..\windows\itmt-lib.ps1")

$sample = @{
    System = [PSCustomObject]@{
        Hostname='WS-LT-0427'; Model='HP EliteBook x360 1030 G2'
        OS='Microsoft Windows 11 Enterprise (10.0.22631)'; BIOS='HP vP80 Ver. 01.51'
        Domain='CONTOSO'; CPU='Intel(R) Core(TM) i7-1265U @ 2.70GHz'; Cores='10C / 12T'
        RamTotal=15.7; RamUsed=11.9; RamPct=76; Uptime='4d 2h 13m'
        LastBoot='2026-05-31 06:14:00'; User='a.tanaka'; IsAdmin=$true
    }
    Disk = @(
        [PSCustomObject]@{ Drive='C'; 'Total(GB)'=476.3; 'Used(GB)'=467.8; 'Free(GB)'=8.5; 'Used%'=98 }
        [PSCustomObject]@{ Drive='D'; 'Total(GB)'=931.5; 'Used(GB)'=402.1; 'Free(GB)'=529.4; 'Used%'=43 }
    )
    Battery = [PSCustomObject]@{ Charge=62; Status='Discharging'; DesignMwh=56999; FullMwh=41230; Health=72.3; Wear=27.7; Cycle=412; Manufacturer='HP' }
    Enrollment = [PSCustomObject]@{ AzureAdJoined='YES'; DomainJoined='NO'; EnterpriseJoined='NO'; TenantName='Contoso Ltd'; TenantId='a1b2c3d4-...'; MDM='Microsoft Intune'; DeviceId='9f3c1e22-7b44-4a0e-9c1d-21aa55bb77cc' }
    PendingReboot = [PSCustomObject]@{ Pending=$true; Reasons=@('Windows Update','Component-Based Servicing') }
    Diag = [ordered]@{
        BitLocker = @([PSCustomObject]@{ Drive='C:'; Protection='On'; Encryption='100%'; Status='FullyEncrypted'; RecoveryKeyId='4F2A1C9E-...' })
        Updates = [PSCustomObject]@{ LastSearch='2026-06-03 21:10'; LastInstall='2026-05-28 03:02'; Failures=@(1,2,3) }
        DiskHealth = @([PSCustomObject]@{ Disk='Micron MTFDHBA512TCK'; Media='SSD'; Health='Healthy'; 'Size(GB)'=477 })
        ProblemDevices = @(
            [PSCustomObject]@{ Name='HP lt4132 LTE/HSPA+ 4G Module'; ErrorCode=22 }
            [PSCustomObject]@{ Name='Intel(R) Wireless Bluetooth(R)'; ErrorCode=10 }
        )
        Crashes = @(
            [PSCustomObject]@{ TimeCreated='2026-05-30 19:45'; Type='BugCheck (BSOD)'; Detail='0x0000007E - SYSTEM_THREAD_EXCEPTION_NOT_HANDLED' }
            [PSCustomObject]@{ TimeCreated='2026-05-22 14:09'; Type='Unexpected shutdown (Kernel-Power 41)'; Detail='Power loss / hard reset' }
        )
    }
    Cleanup = @(
        [PSCustomObject]@{ Label='User Temp';    Deleted=3024; Skipped=12; FreedMB=487.3 }
        [PSCustomObject]@{ Label='Windows Temp'; Deleted=88;   Skipped=0;  FreedMB=64.1 }
        [PSCustomObject]@{ Label='WU Cache';     Deleted=311;  Skipped=0;  FreedMB=1871.6 }
    )
    Findings = @(Get-HealthFindings @{ Topic='All'; Failed=@('printing'); DiskC=@{FreeGB=8.5}; Ram=@{Pct=76;App='chrome';AppMB=3277}
        Reboot=$true; Startup=6; DiskBad=@(); UpdateDays=6; Bsod=1; PowerLoss=2; BadDevices=@('Intel(R) Wireless Bluetooth(R)') })
    Ticket = 'INC0049281'
    Notes  = "User reported slow boot and 'low disk space' warnings.`r`nCleared temp + WU cache, confirmed pending reboot. Advised reboot."
    Version = '3.3'
}

$html = New-ItmtHtmlReport $sample
$path = "$([Environment]::GetFolderPath('Desktop'))\ITMT_Report_PREVIEW.html"
$html | Set-Content -Path $path -Encoding UTF8
Write-Host "Preview written: $path"
Start-Process $path
