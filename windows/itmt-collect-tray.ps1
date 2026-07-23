# ITMT Collect - notification-area (tray) companion for the one-click collector.
# Puts an icon in the tray; "Collect now" (also double-click) runs itmt-collect.ps1
# hidden as a child process and pops a balloon when the zip is ready - clicking
# the balloon opens Explorer with the zip selected.
#
# Zero external dependencies: WinForms NotifyIcon + inbox SystemIcons (both ship
# with .NET Framework on every Win10/11). Standard-user by design, like the
# collector itself. Single-instance via a named mutex.
#
# Launch (hidden):
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "...\itmt-collect-tray.ps1"
# Autostart at sign-in: tools\install-collect-button.ps1 -StartTray

$ErrorActionPreference = 'Stop'
$VERSION = 'tray-1.0'

Add-Type -AssemblyName System.Windows.Forms, System.Drawing | Out-Null

# One tray icon per session is plenty.
$created = $false
$mutex = New-Object System.Threading.Mutex($true, 'ITMT_Collect_Tray', [ref]$created)
if (-not $created) { exit 0 }

$collector = Join-Path $PSScriptRoot 'itmt-collect.ps1'
if (-not (Test-Path $collector)) {
    [System.Windows.Forms.MessageBox]::Show(
        "itmt-collect.ps1 not found next to this script:`r`n$collector",
        'ITMT Collect', 'OK', 'Error') | Out-Null
    exit 1
}

# Script-scope state the timer/menu handlers read fresh (scriptblocks here are
# not closures - same gotcha as the GUIs, v5.5.1).
$script:proc    = $null
$script:outFile = $null
$script:lastZip = $null

$icon = New-Object System.Windows.Forms.NotifyIcon
$icon.Icon = [System.Drawing.SystemIcons]::Information
$icon.Text = 'ITMT Collect - click to gather diagnostics'
$icon.Visible = $true

$menu        = New-Object System.Windows.Forms.ContextMenuStrip
$miCollect   = $menu.Items.Add('Collect now')
$miOpenOut   = $menu.Items.Add('Open Desktop folder')
$menu.Items.Add('-') | Out-Null
$miExit      = $menu.Items.Add('Exit')
$icon.ContextMenuStrip = $menu

# Poll the child collector; when it exits, balloon the result. (WinForms timer -
# ticks on this thread, no marshalling needed.)
$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 700

function Start-Collect {
    if ($script:proc -and -not $script:proc.HasExited) { return }
    $miCollect.Enabled = $false
    $icon.Text = 'ITMT Collect - collecting (15-30 s)...'
    $icon.ShowBalloonTip(3000, 'ITMT Collect', 'Gathering diagnostics - the zip lands on your Desktop in ~30 s.', 'Info')
    # Capture stdout so the balloon can name the finished zip ("done -> <path>").
    $script:outFile = Join-Path $env:TEMP ("itmt-tray-{0}.out" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
    $script:proc = Start-Process -FilePath "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
        -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$collector`"" `
        -WindowStyle Hidden -RedirectStandardOutput $script:outFile -PassThru
    $timer.Start()
}

$miCollect.Add_Click({ Start-Collect })
$icon.Add_DoubleClick({ Start-Collect })
$miOpenOut.Add_Click({ Start-Process explorer.exe ([Environment]::GetFolderPath('Desktop')) })

$timer.Add_Tick({
    if (-not $script:proc -or -not $script:proc.HasExited) { return }
    $timer.Stop()
    $ok = ($script:proc.ExitCode -eq 0)
    $script:lastZip = $null
    try {
        $done = (Get-Content $script:outFile -ErrorAction Stop | Select-String 'done -> (.+)$' | Select-Object -Last 1)
        if ($done) { $script:lastZip = $done.Matches[0].Groups[1].Value.Trim() }
        Remove-Item $script:outFile -Force -ErrorAction SilentlyContinue
    } catch {}
    $script:proc = $null
    $miCollect.Enabled = $true
    $icon.Text = 'ITMT Collect - click to gather diagnostics'
    if ($ok -and $script:lastZip) {
        $icon.ShowBalloonTip(8000, 'ITMT Collect - bundle ready',
            "Attach this file to your ticket:`r`n$script:lastZip`r`n(Click here to show it.)", 'Info')
    } elseif ($ok) {
        $icon.ShowBalloonTip(8000, 'ITMT Collect - bundle ready', 'The zip is on your Desktop - attach it to your ticket.', 'Info')
    } else {
        $icon.ShowBalloonTip(8000, 'ITMT Collect - failed', 'Collection failed - tell your IT contact.', 'Error')
    }
})

$icon.Add_BalloonTipClicked({
    if ($script:lastZip -and (Test-Path $script:lastZip)) {
        Start-Process explorer.exe "/select,`"$script:lastZip`""
    }
})

$miExit.Add_Click({
    $timer.Stop(); $icon.Visible = $false; $icon.Dispose()
    [System.Windows.Forms.Application]::Exit()
})

# Message loop; keeps the tray alive until Exit.
[System.Windows.Forms.Application]::Run()
$mutex.ReleaseMutex() | Out-Null
