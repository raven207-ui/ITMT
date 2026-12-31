# ITMT Windows smoke test - needs a real Windows host (CI runs it on windows-latest).
# Exercises what the pure test runner cannot, WITHOUT showing a window or changing
# anything on the machine:
#   1. Both editions' XAML loads through WPF's XamlReader (a typo in an attribute or
#      resource key fails here, not on a technician's machine), and every control the
#      handlers look up with  & $ctl "name"  resolves via FindName.
#   2. The live read functions run without throwing (Enterprise data module).
#   3. The headless collector end-to-end: exit 0, one bundle zip, expected entries.
# Usage (STA required for WPF):
#   powershell -STA -NoProfile -ExecutionPolicy Bypass -File .\tests\smoke-windows.ps1
# The GUIs themselves are driven by tests/smoke-gui.ps1.
# Exit code = number of failures.

$root = Split-Path $PSScriptRoot -Parent
$win  = Join-Path $root 'windows'
$script:fail = 0
function Assert ($cond, $msg) {
    if ($cond) { Write-Host "  [PASS] $msg" -ForegroundColor Green }
    else       {
        $script:fail++; Write-Host "  [FAIL] $msg" -ForegroundColor Red
        if ($env:GITHUB_ACTIONS) { Write-Host "::error::smoke: $msg" }
    }
}

# --- 1. XAML loads + every referenced control exists -------------------------------
Write-Host "`nXAML load + control names" -ForegroundColor Cyan
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') {
    Assert $false "WPF needs an STA thread - run with powershell -STA"
} else {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml

    # The window markup is the first  [xml]$xaml = @' ... '@  block in each source file
    # (a literal here-string, so extracting it textually is exact).
    function Get-XamlText ($path) {
        $src = [System.IO.File]::ReadAllText($path)
        $m = [regex]::Match($src, "(?ms)^\[xml\]\`$xaml = @'\r?\n(.*?)\r?\n'@")
        if ($m.Success) { $m.Groups[1].Value } else { $null }
    }
    function Get-ControlRefs ($text) {
        [regex]::Matches($text, '&\s*\$ctl\s+["'']([A-Za-z0-9_]+)["'']') |
            ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
    }

    $editions = @(
        @{ Name = 'Enterprise'; Xaml = (Join-Path $win 'itmt-ent-xaml.ps1')
           Code = @((Join-Path $win 'itmt-ent-handlers.ps1'), (Join-Path $win 'itmt-enterprise-gui.ps1'), (Join-Path $win 'itmt-ui.ps1')) }
        @{ Name = 'Personal';   Xaml = (Join-Path $win 'itmt-personal-gui.ps1')
           Code = @((Join-Path $win 'itmt-personal-gui.ps1'), (Join-Path $win 'itmt-ui.ps1')) }
    )
    foreach ($ed in $editions) {
        $text = Get-XamlText $ed.Xaml
        Assert ($null -ne $text) "$($ed.Name): found the [xml]`$xaml block"
        if ($null -eq $text) { continue }
        $window = $null
        try {
            $window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$text)))
            Assert ($null -ne $window) "$($ed.Name): XAML loads into a WPF window"
        } catch {
            Assert $false "$($ed.Name): XAML loads - $($_.Exception.InnerException.Message) $($_.Exception.Message)"
        }
        if ($null -eq $window) { continue }
        $code = ($ed.Code | ForEach-Object { [System.IO.File]::ReadAllText($_) }) -join "`n"
        $refs = @(Get-ControlRefs $code)
        # btnStop is Enterprise's extra Network-tab Stop button; Set-JobRunning null-checks it.
        $missing = @($refs | Where-Object { $null -eq $window.FindName($_) -and -not ($ed.Name -eq 'Personal' -and $_ -eq 'btnStop') })
        Assert ($missing.Count -eq 0) "$($ed.Name): all $($refs.Count) referenced controls resolve$(if ($missing.Count) { ' - missing: ' + ($missing -join ', ') })"
        $window.Close()
    }
}

# --- 2. live reads don't throw ------------------------------------------------------
Write-Host "`nLive reads (itmt-ent-data.ps1)" -ForegroundColor Cyan
try {
    . (Join-Path $win 'itmt-lib.ps1')
    . (Join-Path $win 'itmt-triage.ps1')
    . (Join-Path $win 'itmt-data.ps1')
    . (Join-Path $win 'itmt-ent-data.ps1')
    Assert $true "modules dot-source"
} catch { Assert $false "modules dot-source - $($_.Exception.Message)" }

$reads = [ordered]@{
    'Get-SystemSummary' = { $r = Get-SystemSummary; $r.Hostname -and $r.OS }
    'Get-PendingReboot' = { $r = Get-PendingReboot; $null -ne $r.Pending }
    'Get-DiskInfo'      = { $cd = @([System.IO.DriveInfo]::GetDrives() | Where-Object { "$($_.DriveType)" -eq 'CDRom' } | ForEach-Object { $_.Name[0] }); $r = @(Get-DiskInfo); $r.Count -ge 1 -and -not @($r | Where-Object { $cd -contains $_.Drive }).Count }
    'Get-ItmtDesktop'   = { [bool](Get-ItmtDesktop) }
}
foreach ($k in $reads.Keys) {
    try { Assert (& $reads[$k]) "$k returns a usable result" }
    catch { Assert $false "$k threw - $($_.Exception.Message)" }
}

# --- 3. collector end-to-end --------------------------------------------------------
Write-Host "`nCollector end-to-end (itmt-collect.ps1)" -ForegroundColor Cyan
$out = Join-Path $env:TEMP "itmt-smoke-$([guid]::NewGuid().ToString('N').Substring(0,8))"
New-Item -ItemType Directory -Path $out -Force | Out-Null
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
& $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $win 'itmt-collect.ps1') -OutDir $out -Ticket 'CI-SMOKE' | ForEach-Object { Write-Host "    $_" }
Assert ($LASTEXITCODE -eq 0) "collector exits 0"
$zips = @(Get-ChildItem $out -Filter 'ITMT_Bundle_*.zip' -ErrorAction SilentlyContinue)
Assert ($zips.Count -eq 1) "collector writes exactly one bundle zip to -OutDir"
if ($zips.Count -eq 1) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $z = [System.IO.Compression.ZipFile]::OpenRead($zips[0].FullName)
    try {
        $entries = @($z.Entries | ForEach-Object { $_.FullName })
        foreach ($e in 'report.html','summary.txt','dsregcmd.txt','ipconfig-all.txt','triage.txt') {
            Assert ($entries -contains $e) "bundle contains $e"
        }
        $rep = $z.Entries | Where-Object { $_.FullName -eq 'report.html' } | Select-Object -First 1
        if ($rep) {
            $sr = New-Object System.IO.StreamReader($rep.Open())
            $html = $sr.ReadToEnd(); $sr.Close()
            Assert ($html.Contains('<!DOCTYPE html') -and $html.Contains('CI-SMOKE')) "report.html renders with the ticket number"
            Assert ($html.Contains('<h2>Summary')) "report.html has the summary"
        }
    } finally { $z.Dispose() }
}
Remove-Item $out -Recurse -Force -ErrorAction SilentlyContinue

# --- 4. scheduled collect: register, check the folder lock-down, unregister (CI only) -
if ($env:GITHUB_ACTIONS) {
    Write-Host "`nScheduled collect (itmt-collect-schedule.ps1)" -ForegroundColor Cyan
    $sched = Join-Path $root 'tools\itmt-collect-schedule.ps1'
    $txt = & $ps -NoProfile -ExecutionPolicy Bypass -File $sched -Register -Force | Out-String
    Assert ($LASTEXITCODE -eq 1 -and $txt -match 'REFUSED') "refuses to run as SYSTEM from a folder users can write to"
    & $ps -NoProfile -ExecutionPolicy Bypass -File $sched -Register -Force -AllowUserWritablePath | ForEach-Object { Write-Host "    $_" }
    Assert ($LASTEXITCODE -eq 0) "registers the task"
    $acl = Get-Acl "$env:ProgramData\ITMT\Collect"
    $who = @($acl.Access | Where-Object { "$($_.FileSystemRights)" -match 'FullControl|Write|Modify' } | ForEach-Object { $_.IdentityReference.Translate([Security.Principal.SecurityIdentifier]).Value } | Sort-Object -Unique)
    Assert ($acl.AreAccessRulesProtected -and ($who -join ',') -eq 'S-1-5-18,S-1-5-32-544') "only SYSTEM and Administrators can write to the evidence folder (writers: $($who -join ','))"
    $txt = & $ps -NoProfile -ExecutionPolicy Bypass -File $sched -Status | Out-String
    Assert ($txt -match 'Scheduled Collect') "-Status shows the task"
    & $ps -NoProfile -ExecutionPolicy Bypass -File $sched -Unregister -Force | Out-Null
    Assert ($LASTEXITCODE -eq 0) "unregisters the task"
}

Write-Host ""
if ($script:fail -eq 0) { Write-Host "SMOKE TEST PASSED" -ForegroundColor Green }
else { Write-Host "$($script:fail) SMOKE CHECK(S) FAILED" -ForegroundColor Red }
exit $script:fail
