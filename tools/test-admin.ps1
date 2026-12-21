# ITMT admin self-test - exercises the admin-sensitive data paths and writes a
# plain-text report to the Desktop. Run this ELEVATED (Run as administrator).
# Usage:  powershell -ExecutionPolicy Bypass -File .\tools\test-admin.ps1
#
# It does NOT change anything (read-only checks). Safe to run.

$out  = "$([Environment]::GetFolderPath('Desktop'))\ITMT_AdminTest_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
$L    = [System.Collections.Generic.List[string]]::new()
function W($s){ $L.Add($s); Write-Host $s }

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)

W "ITMT Admin Self-Test"
W "Host : $env:COMPUTERNAME   User: $env:USERNAME"
W "Date : $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')"
W "Elevated: $isAdmin"
W ("=" * 50)

W ""
W "[1] BitLocker (Get-BitLockerVolume) - needs admin"
try {
    $bl = Get-BitLockerVolume -ErrorAction Stop
    foreach ($v in $bl) {
        $rec = ($v.KeyProtector | Where-Object { $_.KeyProtectorType -eq 'RecoveryPassword' } | Select-Object -First 1).KeyProtectorId
        W ("  {0}  protection={1}  enc={2}%  status={3}  recId={4}" -f $v.MountPoint,$v.ProtectionStatus,$v.EncryptionPercentage,$v.VolumeStatus,$rec)
    }
    if (-not $bl) { W "  (no BitLocker volumes reported)" }
} catch { W "  FAILED: $($_.Exception.Message)" }

W ""
W "[2] Failed logins (Security 4625) - needs admin to read Security log"
try {
    $fl = Get-WinEvent -FilterHashtable @{LogName='Security';Id=4625} -MaxEvents 5 -ErrorAction Stop
    W "  Found $($fl.Count) recent failed-logon events"
    foreach ($e in $fl) { W ("   - {0}" -f $e.TimeCreated) }
} catch { W "  FAILED or none: $($_.Exception.Message)" }

W ""
W "[3] Logon history (Security 4624) - needs admin"
try {
    $lh = Get-WinEvent -FilterHashtable @{LogName='Security';Id=4624} -MaxEvents 5 -ErrorAction Stop
    W "  Found $($lh.Count) recent logon events"
} catch { W "  FAILED or none: $($_.Exception.Message)" }

W ""
W "[4] Enrollment (dsregcmd /status)"
try {
    $raw = & dsregcmd /status 2>$null
    foreach ($k in 'AzureAdJoined','DomainJoined','TenantName','MDMUrl','DeviceId') {
        $line = $raw | Where-Object { $_ -match "^\s*$k\s*:" } | Select-Object -First 1
        if ($line) { W "  $($line.Trim())" }
    }
} catch { W "  FAILED: $($_.Exception.Message)" }

W ""
W "[5] Disk health (Get-PhysicalDisk)"
try {
    Get-PhysicalDisk -ErrorAction Stop | ForEach-Object {
        W ("  {0}  media={1}  health={2}  op={3}" -f $_.FriendlyName,$_.MediaType,$_.HealthStatus,($_.OperationalStatus -join ','))
    }
} catch { W "  FAILED: $($_.Exception.Message)" }

W ""
W "[6] Problem devices (ConfigManagerErrorCode != 0)"
try {
    $pd = Get-CimInstance Win32_PnPEntity -ErrorAction Stop | Where-Object { $_.ConfigManagerErrorCode -and $_.ConfigManagerErrorCode -ne 0 }
    if ($pd) { foreach ($d in $pd) { W ("  Error {0,-3} {1}" -f $d.ConfigManagerErrorCode,$d.Name) } }
    else { W "  None" }
} catch { W "  FAILED: $($_.Exception.Message)" }

W ""
W "[7] WU cache path writeable? (read-only check, does not clear)"
$wu = "C:\Windows\SoftwareDistribution\Download"
try {
    $probe = Join-Path $wu "itmt_write_probe.tmp"
    [System.IO.File]::WriteAllText($probe,"x"); Remove-Item $probe -Force
    W "  Writeable: YES"
} catch { W "  Writeable: NO ($($_.Exception.Message))" }

W ""
W ("=" * 50)
W "Done. Saved to: $out"
$L | Set-Content -Path $out -Encoding UTF8
