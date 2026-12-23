# ITMT static checks - dependency-free, no GUI, no live reads. Companion to run-tests.ps1.
#   1. Every shipped .ps1 parses (PowerShell AST) - a syntax error fails here, not on a tech's machine.
#   2. Source is ASCII-only (PS 5.1 mangles non-ASCII in here-strings - see CLAUDE.md).
#   3. Edition drift: functions defined in BOTH the Personal monolith and itmt-ent-data.ps1
#      must be token-identical (comments/whitespace ignored), unless listed in $KnownDiffs
#      with a reason. This is the check that would have caught Personal missing the
#      pending-computer-rename reboot reason and the guarded Get-SystemSummary.
# Usage:  powershell -ExecutionPolicy Bypass -File .\tests\check-static.ps1
# Exit code = number of failed checks (0 = clean).

$root = Split-Path $PSScriptRoot -Parent
$script:fail = 0
function Fail ($msg) { $script:fail++; Write-Host "  [FAIL] $msg" -ForegroundColor Red }
function Ok   ($msg) { Write-Host "  [PASS] $msg" -ForegroundColor Green }

$scripts = @(Get-ChildItem $root -Recurse -Include *.ps1, *.bat -File |
    Where-Object { $_.FullName -notmatch '\\(dist|presentation|\.git)\\' })

# --- 1. parse ---------------------------------------------------------------------
Write-Host "`nParse" -ForegroundColor Cyan
foreach ($f in ($scripts | Where-Object { $_.Extension -eq '.ps1' })) {
    $tok = $null; $err = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
    if ($err -and $err.Count) {
        foreach ($e in $err) { Fail "$($f.Name):$($e.Extent.StartLineNumber) $($e.Message)" }
    } else { Ok "$($f.Name) parses" }
}

# --- 2. ASCII-only ----------------------------------------------------------------
Write-Host "`nASCII-only source" -ForegroundColor Cyan
foreach ($f in $scripts) {
    $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
    $bad = $null
    for ($i = 0; $i -lt $bytes.Length; $i++) { if ($bytes[$i] -gt 0x7F) { $bad = $i; break } }
    if ($null -ne $bad) {
        $line = ([System.Text.Encoding]::ASCII.GetString($bytes, 0, $bad) -split "`n").Count
        Fail "$($f.Name): non-ASCII byte at line $line"
    } else { Ok "$($f.Name) is ASCII" }
}

# --- 2b. output location ---------------------------------------------------------
# Generated files go through Get-ItmtDesktop (OneDrive KFM / redirection-aware). A
# hard-coded profile Desktop silently writes to a folder the user may never see.
Write-Host "`nNo hard-coded Desktop path" -ForegroundColor Cyan
$before = $script:fail
$pattern = 'USERPROFILE[\\/]Desktop|USERPROFILE\s+[''"]Desktop'
# Shipped code only (windows\, tools\, build\): tests may name the classic path on purpose,
# e.g. run-tests.ps1 asserts Get-ItmtDesktop's fallback to it. itmt-lib.ps1 owns the fallback.
foreach ($f in ($scripts | Where-Object { $_.Extension -eq '.ps1' -and $_.FullName -match '\\(windows|tools|build)\\' -and $_.Name -ne 'itmt-lib.ps1' })) {
    $hits = @(Select-String -Path $f.FullName -Pattern $pattern |
        Where-Object { $_.Line.Trim() -notmatch '^#' })
    if ($hits.Count) { foreach ($h in $hits) { Fail "$($f.Name):$($h.LineNumber) hard-coded Desktop - use Get-ItmtDesktop" } }
}
if ($script:fail -eq $before) { Ok "every output path resolves through Get-ItmtDesktop" }

# --- 3. edition drift -------------------------------------------------------------
# Intentional differences between the editions. Each entry needs a reason; remove the
# entry once the two copies converge (or the function moves to a shared module).
$KnownDiffs = @{
    'Build-ReportData'  = 'Enterprise takes a ticket # and reads enrollment from DIAG; Personal has no ticket/enrollment and tags Edition=Personal'
    'Get-SlownessTriage'= 'Enterprise adds the WinSAT hardware-class row; Personal adds the Downloads-folder size row'
    'Get-StartupItems'  = 'Personal also lists packaged-app (UWP/MSIX) startup tasks - Enterprise leaves startup to policy'
    'Get-SystemSummary' = 'Enterprise adds the BIOS Serial field (asset tag for tickets); otherwise identical'
}

function Get-FunctionTokens ($path) {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tok, [ref]$err)
    $skip = @('Comment', 'NewLine', 'LineContinuation', 'EndOfInput')
    # Significant tokens once, in source order (the monolith has ~30k tokens - filtering
    # them per function with Where-Object is minutes on PS 5.1).
    $starts = New-Object System.Collections.Generic.List[int]
    $ends   = New-Object System.Collections.Generic.List[int]
    $texts  = New-Object System.Collections.Generic.List[string]
    foreach ($t in $tok) {
        if ($skip -contains [string]$t.Kind) { continue }
        $starts.Add($t.Extent.StartOffset); $ends.Add($t.Extent.EndOffset); $texts.Add($t.Text)
    }
    $map = @{}
    $defs = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)
    foreach ($d in $defs) {
        if ($map.ContainsKey($d.Name)) { continue }   # first definition wins
        $s = $d.Extent.StartOffset; $e = $d.Extent.EndOffset
        $i = $starts.BinarySearch($s); if ($i -lt 0) { $i = -bnot $i }
        $sb = New-Object System.Text.StringBuilder
        for (; $i -lt $starts.Count -and $ends[$i] -le $e; $i++) { [void]$sb.Append($texts[$i]).Append(' ') }
        $map[$d.Name] = $sb.ToString()
    }
    $map
}

Write-Host "`nEdition drift (Personal GUI vs itmt-ent-data.ps1)" -ForegroundColor Cyan
$pers = Get-FunctionTokens (Join-Path $root 'windows\itmt-personal-gui.ps1')
$ent  = Get-FunctionTokens (Join-Path $root 'windows\itmt-ent-data.ps1')
$shared = @($pers.Keys | Where-Object { $ent.ContainsKey($_) } | Sort-Object)
foreach ($name in $shared) {
    $same = $pers[$name] -ceq $ent[$name]
    if ($KnownDiffs.ContainsKey($name)) {
        if ($same) { Fail "$name is now identical - drop it from `$KnownDiffs" }
        else       { Ok "$name differs (known: $($KnownDiffs[$name]))" }
    } elseif ($same) { Ok "$name in sync" }
    else { Fail "$name has drifted between editions - port the fix, or add it to `$KnownDiffs with a reason" }
}
foreach ($name in $KnownDiffs.Keys) {
    if ($shared -notcontains $name) { Fail "`$KnownDiffs lists $name but it is no longer shared - drop the entry" }
}

Write-Host ""
if ($script:fail -eq 0) { Write-Host "STATIC CHECKS CLEAN ($($shared.Count) shared functions compared)" -ForegroundColor Green }
else { Write-Host "$($script:fail) STATIC CHECK(S) FAILED" -ForegroundColor Red }
exit $script:fail
