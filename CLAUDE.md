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
  itmt-collect.ps1           Headless one-click collector: full handover ZIP to Desktop, no GUI (end-user trigger via shortcut/tray/Rainmeter)
  itmt-collect-tray.ps1      Tray surface for the collector (WinForms NotifyIcon, single-instance mutex, standard-user)
  ITMT-Personal-GUI (Admin).bat     One-click elevated launcher (personal)
  ITMT-Enterprise-GUI (Admin).bat   One-click elevated launcher (enterprise)
tools/
  preview-report.ps1         Headless report preview with sample data
  test-admin.ps1             Read-only elevated self-test of admin-sensitive paths
  sign.ps1                   Authenticode-sign shipped .ps1 - point it at a packaged stage, not the dev tree
  install-collect-button.ps1 Per-user Desktop shortcut for the collector (-StartTray also adds sign-in autostart)
  itmt-collect-schedule.ps1  Opt-in SYSTEM scheduled collect (weekly + on-crash), local-only, ACL-gated
  itmt-remote-collect.ps1    Technician-side fan-out over PS Remoting (-TriageOnly for the 10-second look)
  rainmeter/ITMT Collect/    Optional Rainmeter card button - never a dependency
build/
  package.ps1                Per-edition self-contained zip builder (bundles the ent-* modules)
tests/
  run-tests.ps1              Dependency-free renderer test runner (140 assertions)
  check-static.ps1           Parse + ASCII-only + no hard-coded Desktop + edition-drift check (shared Personal/Enterprise functions must match)
  smoke-windows.ps1          Real-Windows smoke (CI): both XAMLs load + every $ctl name resolves, live reads, collector end-to-end
.github/workflows/ci.yml     Windows PowerShell 5.1 CI: tests, static checks, smoke test, package build, PSScriptAnalyzer (report-only)
```

`presentation/` (the offline reveal.js value deck) exists on disk but is **gitignored and
never published** — it is a local-only pitch artifact.

Windows-only (WPF GUIs); the console TUIs and the Linux bash CLIs were both retired. The **GUIs** require a desktop session — no headless mode. The collector (`itmt-collect.ps1`) and the remote/scheduled tools are headless by design and are the only path for SYSTEM, remoting and Server Core scenarios.

Generated reports (`ITMT_Report_*.html`) and audit logs are written to the **Desktop** — never to the repo.
Resolve it with `Get-ItmtDesktop` (itmt-lib.ps1), **never** `"$env:USERPROFILE\Desktop"` — the shell
Desktop follows OneDrive Known Folder Move / folder redirection, the hard-coded path does not.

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

### Live polling (Dashboard v5.11 / Personal v1.13, Live Monitor v5.12)
Two separate mechanisms — don't merge them, and don't route either through
`Invoke-AsyncRead`'s global one-read-at-a-time guard:
- **Dashboard auto-refresh** — a 2.5 s `DispatcherTimer` that either *starts* a poll
  or *harvests* the finished one (start-or-harvest, so a slow WMI day skips ticks
  instead of stacking runspaces). Own slot, silent (no status-bar churn), paused
  when the page is hidden or the toggle is off. `Refresh-Dashboard` and the poll
  share ONE renderer (`Update-DashboardTiles`) so they can't drift.
  Enterprise dot-sources `Get-DashboardSnapshot` from ent-data; the Personal
  monolith has no data file to dot-source, so it **serializes the live read
  functions into the runspace** at startup — same code as the nav-click path.
- **Live Monitor** — ONE long-lived runspace streams a shaped sample per second
  (`Get-Counter`, inbox English counter paths; a missing counter degrades that
  metric to "n/a" instead of killing the loop) into a `PSDataCollection`; a 700 ms
  UI timer drains into 60-slot rolling buffers and redraws plain WPF `Polyline`
  (no charting library — zero-dep holds). Sampling runs **only while the page is
  visible**; entering starts it, leaving stops it, window close tears it down.

### One bundle builder
`Export-HandoverBundle` lives in `itmt-ent-data.ps1` and runs in the background
runspace; `itmt-collect.ps1` calls the same builder. The runspace has no UI or
script state, so everything travels as arguments (ticket, notes, DIAG snapshot,
cleanup stats, action-log path, output dir, version). **Never fork a second
builder** — a near-copy is how `itmt-triage.ps1` went missing from the release zips.

### Cleanup result object
```powershell
[PSCustomObject]@{ Label=$Label; Deleted=$deleted; Skipped=$after.Count; FreedMB=$sizeMB; Note="" }
```
Always return this shape from cleanup functions so the HTML report renders consistently.

### HTML encoding
Use `_enc` from `itmt-lib.ps1` for any user-visible strings in the report — never interpolate raw strings into HTML.

## Versioning

Editions version independently. CHANGELOG entries are tagged: `[Personal GUI]` `[Enterprise GUI]`

Current versions: Enterprise GUI v5.13 · Personal GUI v1.16 (tests: 140 assertions + static checks + Windows smoke in CI)

## What NOT to do

- Don't add external dependencies to Enterprise (anything requiring `Install-Module`, `npm`, `pip`, etc.)
- Don't write output files to the repo — Desktop only (via `Get-ItmtDesktop`)
- Don't fix a function that exists in both `itmt-personal-gui.ps1` and `itmt-ent-data.ps1` in only one
  of them — `tests/check-static.ps1` fails on drift; intentional differences go in its `$KnownDiffs` with a reason
- Don't add policy-managed features to Enterprise (browser caches, startup programs, power plans)
- Don't run live queries inside `itmt-lib.ps1`
- Don't block the WPF UI thread — always use background runspaces for anything that takes >1 second
- Don't skip confirmation dialogs on destructive ops in Enterprise
- Don't use `Invoke-Expression` or string-interpolated commands with user input. Where a validated path
  must go into an `Invoke-LongOp` command string, embed it as a **single-quoted** literal (validators
  refuse `'`, `$` and backtick) with the trailing `\` trimmed (PS 5.1 native-arg quoting)
- Don't re-add the Linux CLIs or the console TUIs — ITMT is Windows-GUI-only as of v5.0
