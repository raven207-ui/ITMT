# ITMT static checks - dependency-free, no GUI, no live reads. Companion to run-tests.ps1.
#   1. Every shipped .ps1 parses (PowerShell AST) - a syntax error fails here, not on a tech's machine.
#   2. Source is ASCII-only (PS 5.1 mangles non-ASCII in here-strings - see CLAUDE.md).
#   3. No function is defined in two modules that load together - the later file would
#      silently win. (That is how Personal kept an old Test-NetTarget over the hardened
#      one in itmt-lib.ps1, and why shared reads now live once, in itmt-data.ps1.)
#   4. Every function a button runs in the background (-FunctionName 'X') is defined in the
#      modules that runspace loads.
# Usage:  powershell -ExecutionPolicy Bypass -File .\tests\check-static.ps1
# Exit code = number of failed checks (0 = clean).

$root = Split-Path $PSScriptRoot -Parent
$script:fail = 0
function Fail ($msg) {
    $script:fail++; Write-Host "  [FAIL] $msg" -ForegroundColor Red
    if ($env:GITHUB_ACTIONS) { Write-Host "::error::static: $msg" }
}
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
# e.g. run-tests.ps1 asserts Get-ItmtDesktop's fallback to it. itmt-data.ps1 owns the fallback.
foreach ($f in ($scripts | Where-Object { $_.Extension -eq '.ps1' -and $_.FullName -match '\\(windows|tools|build)\\' -and $_.Name -ne 'itmt-data.ps1' })) {
    $hits = @(Select-String -Path $f.FullName -Pattern $pattern |
        Where-Object { $_.Line.Trim() -notmatch '^#' })
    if ($hits.Count) { foreach ($h in $hits) { Fail "$($f.Name):$($h.LineNumber) hard-coded Desktop - use Get-ItmtDesktop" } }
}
if ($script:fail -eq $before) { Ok "every output path resolves through Get-ItmtDesktop" }

# --- 2c. "$name?" ------------------------------------------------------------------
# '?' is a legal character in a variable name, so "$dest?" reads the variable 'dest?' and
# prints nothing. In a confirmation dialog that hides the target. Write "${dest}?".
Write-Host "`nNo variable name that swallows a question mark" -ForegroundColor Cyan
$before = $script:fail
foreach ($f in ($scripts | Where-Object { $_.Extension -eq '.ps1' })) {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tok, [ref]$err)
    foreach ($v in $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.VariableExpressionAst] }, $true)) {
        if ($v.VariablePath.UserPath -match '.\?$') { Fail "$($f.Name):$($v.Extent.StartLineNumber) $($v.Extent.Text) includes the '?' - use braces" }
    }
}
if ($script:fail -eq $before) { Ok "no variable name ends in '?'" }

# --- 3 + 4. modules that load together ---------------------------------------------
$sets = [ordered]@{
    'Personal'   = @{ Read = 'itmt-lib','itmt-triage','itmt-data','itmt-per-data'; Ui = 'itmt-ui','itmt-personal-gui' }
    'Enterprise' = @{ Read = 'itmt-lib','itmt-triage','itmt-data','itmt-ent-data'; Ui = 'itmt-ui','itmt-ent-xaml','itmt-ent-handlers','itmt-enterprise-gui' }
}
function Get-Ast ($name) {
    $tok = $null; $err = $null
    [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root "windows\$name.ps1"), [ref]$tok, [ref]$err)
}
foreach ($ed in $sets.Keys) {
    Write-Host "`n$ed modules" -ForegroundColor Cyan
    $before = $script:fail
    $owner = @{}; $inRunspace = @{}; $asts = @{}
    foreach ($name in ($sets[$ed].Read + $sets[$ed].Ui)) {
        $asts[$name] = Get-Ast $name
        foreach ($d in $asts[$name].FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)) {
            if ($owner.ContainsKey($d.Name)) { Fail "$($d.Name) is defined in $($owner[$d.Name]).ps1 and again in $name.ps1:$($d.Extent.StartLineNumber) - the later one silently wins" }
            $owner[$d.Name] = $name
            if ($sets[$ed].Read -contains $name) { $inRunspace[$d.Name] = $true }
        }
        # The GUI's own list of runspace modules must be the list checked here.
        if ($name -like '*-gui') {
            $m = [regex]::Match([IO.File]::ReadAllText((Join-Path $root "windows\$name.ps1")), '\$script:ReadModules = \[string\[\]\]\(([^)]*)\)')
            $listed = @([regex]::Matches($m.Groups[1].Value, "'([\w-]+)\.ps1'") | ForEach-Object { $_.Groups[1].Value })
            if (($listed -join ',') -ne ($sets[$ed].Read -join ',')) { Fail "$name.ps1 `$script:ReadModules ($($listed -join ', ')) differs from the set checked here" }
        }
    }
    $calls = 0
    foreach ($name in $sets[$ed].Ui) {
        foreach ($c in $asts[$name].FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true)) {
            $cmd = $c.GetCommandName(); $fn = $null
            if ($cmd -like 'Run-Triage*') { $fn = $c.CommandElements[1] }
            elseif ($cmd -eq 'Invoke-AsyncRead') {
                for ($i = 1; $i -lt $c.CommandElements.Count - 1; $i++) {
                    if ($c.CommandElements[$i] -is [System.Management.Automation.Language.CommandParameterAst] -and $c.CommandElements[$i].ParameterName -eq 'FunctionName') { $fn = $c.CommandElements[$i + 1] }
                }
            }
            if ($fn -isnot [System.Management.Automation.Language.StringConstantExpressionAst]) { continue }
            $calls++
            if (-not $inRunspace.ContainsKey($fn.Value)) { Fail "$name.ps1:$($c.Extent.StartLineNumber) runs $($fn.Value) in the background, but no runspace module defines it" }
        }
    }
    if ($calls -lt 20) { Fail "$ed`: only $calls background calls found - this check no longer sees the handlers" }
    if ($script:fail -eq $before) { Ok "$($owner.Count) functions, no duplicates; $calls background calls resolve" }
}

Write-Host ""
if ($script:fail -eq 0) { Write-Host "STATIC CHECKS CLEAN" -ForegroundColor Green }
else { Write-Host "$($script:fail) STATIC CHECK(S) FAILED" -ForegroundColor Red }
exit $script:fail
