# ITMT GUI smoke test - starts the REAL GUIs from the built packages and clicks through
# them (CI; needs an elevated Windows session, because Enterprise refuses to run without).
#
# For each edition: copy the packaged folder to a temp stage, swap MessageBox for a
# recorder and ShowDialog for tests/gui-driver.ps1, run it with -STA in a child process.
# The product code itself has no test hooks. Actions taken on the machine: restarts the
# Print Spooler, deletes the thumbnail cache, writes and removes reports on the Desktop.
#
# Usage:  .\build\package.ps1 ; powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\smoke-gui.ps1 [-ShotDir dir]
# Exit code = number of failures.

param([string]$ShotDir = '', [int]$TimeoutSec = 900)

$root = Split-Path $PSScriptRoot -Parent
$fail = 0
if ($ShotDir) {
    New-Item -ItemType Directory -Path $ShotDir -Force | Out-Null
    $env:ITMT_SHOT_DIR = (Resolve-Path $ShotDir).Path
}

$prelude = @'
Add-Type -TypeDefinition @"
namespace ItmtTest {
    public static class Box {
        public static string Answer = "No";
        public static System.Collections.Generic.List<string> Log = new System.Collections.Generic.List<string>();
        public static string Show(params object[] a) {
            Log.Add(string.Join(" | ", a));
            System.Console.WriteLine("    [dialog] " + string.Join(" | ", a).Replace("\r\n", " "));
            return Answer;
        }
    }
}
"@
$script:launched = @()
function Start-Process { $script:launched += ($args -join ' ') }
'@

foreach ($ed in 'Personal','Enterprise') {
    $pkg = Get-ChildItem (Join-Path $root 'dist') -Directory -Filter "ITMT-$ed-*" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if (-not $pkg) { Write-Host "::error::no built package for $ed - run build\package.ps1 first"; $fail++; continue }
    $stage = Join-Path $env:TEMP "itmt-gui-$ed-$([guid]::NewGuid().ToString('N').Substring(0,8))"
    Copy-Item $pkg.FullName $stage -Recurse
    Copy-Item (Join-Path $PSScriptRoot 'gui-driver.ps1') $stage

    foreach ($f in Get-ChildItem $stage -Filter 'itmt-*.ps1') {
        $t = [IO.File]::ReadAllText($f.FullName)
        $n = $t.Replace('[System.Windows.MessageBox]::Show(', '[ItmtTest.Box]::Show(')
        if ($f.Name -eq "itmt-$($ed.ToLower())-gui.ps1") {
            $show = '$win.ShowDialog() | Out-Null'
            if (-not $n.Contains($show)) { Write-Host "::error::$($f.Name): ShowDialog line not found"; $fail++ }
            $n = $prelude + "`r`n" + $n.Replace($show, ". (Join-Path `$PSScriptRoot 'gui-driver.ps1')") + "`r`nexit `$script:drvFail`r`n"
        }
        if ($n -ne $t) { [IO.File]::WriteAllText($f.FullName, $n) }
    }

    $log = "$stage.log"; $err = "$stage.err"
    $ps  = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $p = Start-Process $ps -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError $err -ArgumentList @(
        '-STA','-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$(Join-Path $stage "itmt-$($ed.ToLower())-gui.ps1")`"")
    $null = $p.Handle   # keep the handle, or ExitCode is empty after exit (PS 5.1)
    $ended = $p.WaitForExit($TimeoutSec * 1000)
    if (-not $ended) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue }
    else { $p.WaitForExit() }
    Get-Content $log -ErrorAction SilentlyContinue | Write-Host
    $e = "$(Get-Content $err -Raw -ErrorAction SilentlyContinue)".Trim()
    if ($e) { Write-Host "--- stderr ---`r`n$e" }
    $passes = @(Select-String -Path $log -Pattern '\[PASS\]' -ErrorAction SilentlyContinue).Count
    if (-not $ended) { $fail++; Write-Host "::error::$ed GUI did not finish within $TimeoutSec s ($passes checks passed first)" }
    elseif ($p.ExitCode -ne 0) { $fail += [math]::Max(1, $p.ExitCode); Write-Host "$ed GUI: $($p.ExitCode) check(s) failed" }
    elseif ($passes -lt 50) { $fail++; $first = ($e -split "`r?`n")[0]; Write-Host "::error::$ed GUI exited early - only $passes checks ran. $first" }
    else { Write-Host "$ed GUI: all $passes checks passed" }
    Remove-Item $stage, $log, $err -Recurse -Force -ErrorAction SilentlyContinue
}
exit $fail
