# CLAUDE.md — ITMT

## What this is

Windows IT Maintenance & Troubleshooting Tool for daily IT support, maintenance, troubleshooting, and reporting into tickets. **Windows-only as of v5.0** (the Linux bash CLIs were retired).

Two editions: **Personal** (full feature set) and **Enterprise** (curated safe subset for Intune/Autopilot-managed devices).

## File structure

```
windows/
  itmt-personal-gui.ps1      Personal WPF GUI (monolith)
  itmt-enterprise-gui.ps1    Enterprise WPF GUI - thin entry (v5.0); dot-sources the itmt-ent-* modules
  itmt-ent-xaml.ps1          Enterprise window definition (XAML only, no logic)
  itmt-ent-data.ps1          Enterprise data-gathering functions (pure reads; no WPF)
  itmt-ent-handlers.ps1      Enterprise event wiring + tab-local helpers
  itmt-lib.ps1               Shared pure-renderer library + UI palette/level mappers (dot-sourced by both GUIs)
  itmt-triage.ps1            Shared deep triage reads (boot perf, memory pressure, software timeline, error rollup, bugcheck, net config) - text-returning, dot-sourced by both GUIs
  itmt-collect.ps1           Headless one-click collector: full handover ZIP to Desktop, no GUI (end-user trigger via shortcut/Rainmeter)
  ITMT-Personal-GUI (Admin).bat     One-click elevated launcher (personal)
  ITMT-Enterprise-GUI (Admin).bat   One-click elevated launcher (enterprise)
tools/
  preview-report.ps1         Headless report preview with sample data
  test-admin.ps1             Read-only elevated self-test of admin-sensitive paths
  sign.ps1                   Authenticode-sign all shipped .ps1 (incl. the dot-sourced modules)
build/
  package.ps1                Per-edition self-contained zip builder (bundles the ent-* modules)
tests/
  run-tests.ps1              Dependency-free renderer test runner (95 assertions)
presentation/
  index.html, slides/, vendor/     Offline reveal.js value deck (self-contained; see presentation/README.md)
```

Windows-only (WPF GUIs); the console TUIs and the Linux bash CLIs were both retired. No headless option — the GUIs require a desktop session.

Generated reports (`ITMT_Report_*.html`) and audit logs are written to the **Desktop** — never to the repo.

## Critical constraints — read before changing anything

### Enterprise edition
- **Zero external dependencies** — WPF ships with .NET on every Win10/11; nothing to install via Intune
- **Administrator-only (v5.2)** — self-elevates at launch and refuses to run unelevated. Don't re-add a standard-user / read-only mode or a "Run as Admin" button (the graceful `Test-IsAdmin` fallbacks left in the reads are harmless defensive code). Personal stays dual-mode.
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
  Diag          — Get-FullDiagnostics ordered hashtable (or $null)
  Cleanup       — array of cleanup-stat objects
  Ticket        — string
  Notes         — string
  Version       — string
  Edition       — string ('Enterprise' default; 'Personal' hides AAD/BitLocker rows)
```

The GUI dot-sources `itmt-lib.ps1` and assembles `$D` via `Build-ReportData` before calling `New-ItmtHtmlReport`.

**Keep the library pure.** Any new report section: add the data field to `$D`, collect it in `Build-ReportData`, render it in `New-ItmtHtmlReport`. Never query live data inside the library.

### UI palette (v5.3 - also in `itmt-lib.ps1`)
`$script:THEMES` (Dark/Light) plus the mappers `Get-PillColors` / `Get-LevelColor` /
`Get-MetricLevel` are the **single source of status colors for both editions** — don't
re-add per-edition palettes. Levels: `ok` / `warn` / `crit` / `mut` (informational).
Rules that look odd but are deliberate:
- Light-theme foregrounds/bars are darker than the dark-theme ones (WCAG 4.5:1 text,
  3:1 bars on the light tints) — don't "unify" them with the dark hexes.
- Pending reboot is `crit` (red), diverging from Windows Update's amber — it's the #1
  SD remediation (legend comment in the lib).
- Consoles are terminal-dark in both themes by design (`ConsoleBg`/`ConsoleFg` XAML
  tokens); `BtnPrimary`/`BtnDanger` button fills are darker than `Accent` for contrast.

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

Editions version independently. CHANGELOG entries are tagged: `[Personal GUI]` `[Enterprise GUI]`

Current versions: Enterprise GUI v5.8.1 · Personal GUI v1.11

## What NOT to do

- Don't add external dependencies to Enterprise (anything requiring `Install-Module`, `npm`, `pip`, etc.)
- Don't write output files to the repo — Desktop only
- Don't add policy-managed features to Enterprise (browser caches, startup programs, power plans)
- Don't run live queries inside `itmt-lib.ps1`
- Don't block the WPF UI thread — always use background runspaces for anything that takes >1 second
- Don't skip confirmation dialogs on destructive ops in Enterprise
- Don't use `Invoke-Expression` or string-interpolated commands with user input
- Don't re-add the Linux CLIs or the console TUIs — ITMT is Windows-GUI-only as of v5.0
