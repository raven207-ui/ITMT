# CLAUDE.md — ITMT

## What this is

Cross-platform IT Maintenance & Troubleshooting Tool for daily IT support, maintenance, troubleshooting, and reporting into tickets.

Two editions: **Personal** (full feature set) and **Enterprise** (curated safe subset for Intune/Autopilot-managed devices).

## File structure

```
windows/
  itmt-personal-gui.ps1      Personal WPF GUI (v1.0)
  itmt-enterprise-gui.ps1    Enterprise WPF GUI (v4.2)
  itmt-lib.ps1               Shared pure-renderer library (dot-sourced by both GUIs)
  ITMT-Personal-GUI (Admin).bat     One-click elevated launcher (personal)
  ITMT-Enterprise-GUI (Admin).bat   One-click elevated launcher (enterprise)
linux/
  itmt-personal.sh           Linux personal CLI (v1.0)
  itmt-enterprise.sh         Linux enterprise CLI (v1.0)
tools/
  preview-report.ps1         Headless report preview with sample data
  test-admin.ps1             Read-only elevated self-test of admin-sensitive paths
tests/
  run-tests.ps1              Dependency-free renderer test runner (27 assertions)
```

On Windows both editions are WPF GUIs; the console TUIs were retired. For headless boxes use the Linux CLIs.

Generated reports (`ITMT_Report_*.html`) and audit logs are written to the **Desktop** — never to the repo.

## Critical constraints — read before changing anything

### Enterprise edition
- **Zero external dependencies** — WPF ships with .NET on every Win10/11; nothing to install via Intune
- No browser-cache cleanup (managed by policy)
- No startup-program management (managed by policy)
- No power-plan switching (managed by policy)
- Confirmation gates on ALL destructive operations
- No speed test (needs Node.js/fast-cli — not allowed)

### WPF GUI (both editions)
- Requires a desktop session — does not work over SSH or Server Core
- Long operations (SFC, DISM, ping, traceroute) **must** run in background runspaces — the UI must never freeze
- Use `$script:jobPs / $script:jobRs / $script:jobTimer` pattern (already established) for async ops
- Source stays **ASCII-only** (PS 5.1 mangles non-ASCII in here-strings); MDL2 icons via XML numeric entities
- The Personal GUI shares the Enterprise chrome/themes/report; it drops Device & Compliance and adds
  home-user features (app debloat, browser-cache cleanup, WiFi passwords, public IP, speed test, power plans)

## Architecture

### Renderer library (`itmt-lib.ps1`)
Pure renderer — **no GUI code, no live queries**. Takes a single `$D` hashtable and produces HTML/text.

```
$D schema:
  System        — Get-SystemSummary result
  Disk          — Get-DiskInfo array
  Battery       — Get-BatteryInfo (or $null)
  Enrollment    — Get-EnrollmentInfo (or $null)
  PendingReboot — Get-PendingReboot (or $null)
  Diag          — Collect-FullDiagnostics ordered hashtable (or $null)
  Cleanup       — array of cleanup-stat objects
  Ticket        — string
  Notes         — string
  Version       — string
  Edition       — string ('Enterprise' default; 'Personal' hides AAD/BitLocker rows)
```

The GUI dot-sources `itmt-lib.ps1` and assembles `$D` via `Build-ReportData` before calling `New-ItmtHtmlReport`.

**Keep the library pure.** Any new report section: add the data field to `$D`, collect it in `Build-ReportData`, render it in `New-ItmtHtmlReport`. Never query live data inside the library.

### Admin paths
The following require elevation — always check `Test-IsAdmin` and show a warning if unelevated rather than crashing:
- BitLocker status (`manage-bde`, `Get-BitLockerVolume`)
- Failed login events (Security event log)
- `dsregcmd /status` (works unelevated but some fields need admin)
- `powercfg /batteryreport` fallback (battery capacity)
- SFC / DISM / Winsock reset / TCP-IP reset
- Windows Update cache clear

## Coding patterns

### Background runspace (for long ops in WPF)
```powershell
$ps = [PowerShell]::Create()
$ps.AddScript({ # your long operation here })
$handle = $ps.BeginInvoke()
# Poll via DispatcherTimer; collect with $ps.EndInvoke($handle) when IsCompleted
```

### Cleanup result object
```powershell
[PSCustomObject]@{ Label=$Label; Deleted=$deleted; Skipped=$after.Count; FreedMB=$sizeMB; Note="" }
```
Always return this shape from cleanup functions so the HTML report renders consistently.

### HTML encoding
Use `_enc` from `itmt-lib.ps1` for any user-visible strings in the report — never interpolate raw strings into HTML.

## Versioning

Editions version independently. CHANGELOG entries are tagged: `[Personal GUI]` `[Enterprise GUI]` `[Linux]`

Current versions: Personal GUI v1.0 · Enterprise GUI v4.2 · Linux v1.0

## What NOT to do

- Don't add external dependencies to Enterprise (anything requiring `Install-Module`, `npm`, `pip`, etc.)
- Don't write output files to the repo — Desktop only
- Don't add policy-managed features to Enterprise (browser caches, startup programs, power plans)
- Don't run live queries inside `itmt-lib.ps1`
- Don't block the WPF UI thread — always use background runspaces for anything that takes >1 second
- Don't skip confirmation dialogs on destructive ops in Enterprise
- Don't use `Invoke-Expression` or string-interpolated commands with user input

## Linux backlog

Linux scripts are at v1.0 (basic feature parity). Target: bring to v2.x with battery capacity, disk SMART, and async output. They remain the headless option now that the Windows console TUIs are retired.
