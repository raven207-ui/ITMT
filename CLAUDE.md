# CLAUDE.md — ITMT

## What this is

Windows IT Maintenance & Troubleshooting Tool for daily IT support, maintenance, troubleshooting, and reporting into tickets. **Windows-only as of v5.0** (the Linux bash CLIs were retired).

Two editions: **Personal** (full feature set) and **Enterprise** (curated safe subset for Intune/Autopilot-managed devices).

## File structure

```
windows/
  itmt-personal-gui.ps1      Personal WPF GUI - entry: window definition + event wiring
  itmt-per-data.ps1          Personal-only reads and actions (no WPF)
  itmt-enterprise-gui.ps1    Enterprise WPF GUI - entry: bootstrap, window build, Live Monitor
  itmt-ent-xaml.ps1          Enterprise window definition (XAML only, no logic)
  itmt-ent-data.ps1          Enterprise-only reads + the handover bundle (no WPF)
  itmt-ent-handlers.ps1      Enterprise event wiring + tab-local helpers
  itmt-lib.ps1               SHARED pure renderers + validators + UI palette/level mappers
  itmt-triage.ps1            SHARED deep triage reads (boot perf, memory pressure, software timeline, error rollup, bugcheck, net config) - text-returning
  itmt-data.ps1              SHARED live reads, cleanup/service/printer actions, output location (no WPF)
  itmt-ui.ps1                SHARED WPF helpers + async engine + dashboard refresh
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
  package.ps1                Per-edition self-contained zip builder (bundles every module the edition loads)
tests/
  run-tests.ps1              Dependency-free unit tests (192 assertions)
  check-static.ps1           Parse + ASCII-only + no hard-coded Desktop + no function defined twice per edition + every -FunctionName exists in the runspace modules
  smoke-windows.ps1          Real-Windows smoke (CI): both XAMLs load + every $ctl name resolves, live reads, collector end-to-end, scheduled collect
  smoke-gui.ps1              Starts BOTH real GUIs from the built packages (CI); gui-driver.ps1 clicks through them and saves screenshots
.github/workflows/ci.yml     Windows PowerShell 5.1 CI: all of the above + package build + PSScriptAnalyzer errors (blocking); artifacts: zips, screenshots
```

`presentation/` (the offline reveal.js value deck) exists on disk but is **gitignored and
never published** — it is a local-only pitch artifact.

Windows-only (WPF GUIs); the console TUIs and the Linux bash CLIs were both retired. The **GUIs** require a desktop session — no headless mode. The collector (`itmt-collect.ps1`) and the remote/scheduled tools are headless by design and are the only path for SYSTEM, remoting and Server Core scenarios.

Generated reports (`ITMT_Report_*.html`) and audit logs are written to the **Desktop** — never to the repo.
Resolve it with `Get-ItmtDesktop` (itmt-data.ps1), **never** `"$env:USERPROFILE\Desktop"` — the shell
Desktop follows OneDrive Known Folder Move / folder redirection, the hard-coded path does not. When
elevated as a different account it returns the **signed-in** user's Desktop (`Get-SessionUser`).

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
- Use `Invoke-LongOp` (streaming text) or `Invoke-AsyncRead` (objects, actions) from itmt-ui.ps1 - see Coding patterns
- Source stays **ASCII-only** (PS 5.1 mangles non-ASCII in here-strings); MDL2 icons via XML numeric entities
- The Personal GUI shares the Enterprise chrome/themes/report; it drops Device & Compliance and adds
  home-user features (app debloat, browser-cache cleanup, WiFi passwords, public IP, speed test, power plans)

## Architecture

### Modules (v5.14 / v1.17)
Each edition loads `itmt-lib` -> `itmt-triage` -> `itmt-data` -> its own data file (`itmt-ent-data` /
`itmt-per-data`) -> `itmt-ui`. The first four are `$script:ReadModules` and are also loaded by every
async runspace. A function lives in exactly one place: both editions -> `itmt-data.ps1`, one edition ->
its data file. Editions vary by wrapping (`Get-SlownessTriage` around `Get-SlownessCore`) or by a
switch (`Get-StartupItems -IncludePackaged`), never by copying. A new module must be added to
`build/package.ps1`, the `$MODULES` list in `tools/itmt-remote-collect.ps1` (if the collector needs
it) and `$sets` in `tests/check-static.ps1`.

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
  Findings      — Get-ProblemCheck 'All' result (empty = nothing checked: no summary is shown)
  Edition       — string ('Enterprise' default; 'Personal' hides AAD/BitLocker rows)
```

The report opens with a summary built by `Get-ReportFindings` (pure): the Home findings plus battery and
BitLocker. Add wording and thresholds there or in `Get-HealthFindings`, never in the HTML.

`Build-ReportData` (edition-specific, same signature in both) assembles `$D`; `New-ReportFile` / `New-ReportSummary` (itmt-data.ps1) call it off-thread. All state travels as arguments.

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

### Background work (never block the UI thread)
```powershell
# Text that streams (native tools): one job slot, Stop button included
Invoke-LongOp -Command "ping -n 4 $t" -OutBox (& $ctl "netOut") -Label "Ping $t"

# Objects or actions: runs a data-module function BY NAME in its own runspace
Invoke-AsyncRead -FunctionName 'Get-DiskHealth' -Arguments @() -Label 'disk health' -Button (& $ctl "btnDiskHealth") `
    -OnResult { param($d); Show-HealthGrid $d } -OnFail { param($e); ... }
```
- Callbacks are **not closures** - use `$script:` state, not locals from the click handler.
- Pass an array argument as `@(,$arr)`. Add `-Changes` to state-changing actions (the close guard asks).
- Actions `throw` on failure; the status bar shows "Failed: ..." and `-OnResult` is not called.
- A handler that writes "Working..." into a box first must start with `if (Test-ReadBusy) { return }`.

### Live polling
Two separate mechanisms - don't merge them, and don't route either through `Invoke-AsyncRead`'s
one-at-a-time guard:
- **Dashboard** (itmt-ui.ps1) - every refresh is one background poll in its own slot: `Start-DashPoll`,
  harvested by a 300 ms timer (`Receive-DashPoll`), re-polled ~3 s after the last one finished. Paused
  when the page is hidden or the toggle is off. `Refresh-Dashboard` just asks for a poll now.
- **Live Monitor** (Enterprise) - ONE long-lived runspace streams a shaped sample per second
  (`Get-Counter`, inbox English counter paths; a missing counter degrades that
  metric to "n/a" instead of killing the loop) into a `PSDataCollection`; a 700 ms
  UI timer drains into 60-slot rolling buffers and redraws plain WPF `Polyline`
  (no charting library - zero-dep holds). Sampling runs **only while the page is
  visible**; entering starts it, leaving stops it, window close tears it down.

### Home page checks (v5.15 / v1.18)
Tile -> `Start-HomeCheck` -> `Get-ProblemCheck <topic>` (itmt-data, gathers facts off-thread) ->
`Get-HealthFindings` (itmt-lib, pure: all wording and thresholds) -> `Show-HomeResult` (itmt-ui).
- A fact that could not be read goes into `Failed` and shows as "could not check" - never as fine.
- A finding's `Action` is a key into the entry script's `$script:HOME_ACTIONS` (page + existing button).
  Home buttons only press buttons that already exist, so confirm gates and logging stay in one place.
- The page key is still `Dashboard` in code; only the visible name is Home.

### Simple view and names (v5.16 / v1.19)
- Expert-only elements carry `Uid="adv"` in the XAML and are hidden until "Show all tools" is ticked
  (default: off in Personal, on in Enterprise; saved in `%APPDATA%\ITMT\alltools-<edition>.txt`).
  A button used by `HOME_ACTIONS` must not be `adv` - a unit test checks it.
- Labels are plain words with the technical term in brackets where a technician looks for it, e.g.
  "Repair system files (SFC)". Page keys in code keep their old names (`Triage` = Deep checks,
  `Health` = This PC, `Optimize` = Speed up, `Device` = Work device, `Logs` = Event logs).
- Colours: blue = one or two main buttons per group, gray = look-ups and small safe jobs, red =
  deletes, resets, stops or disconnects, always behind a confirmation.
- Scrollbar, TextBox and ComboBox styles live once, in `$script:SHARED_STYLES` (itmt-ui.ps1).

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
Always return this shape from cleanup functions so the HTML report renders consistently. `FreedMB` is
what really went (before minus after), never the size of files that were skipped.

### HTML encoding
Use `_enc` from `itmt-lib.ps1` for any user-visible strings in the report — never interpolate raw strings into HTML.

## Versioning

Editions version independently. CHANGELOG entries are tagged: `[Personal GUI]` `[Enterprise GUI]`

Current versions: Enterprise GUI v5.17 · Personal GUI v1.20 (tests: 192 assertions + static checks + Windows and GUI smoke in CI)

## What NOT to do

- Don't add external dependencies to Enterprise (anything requiring `Install-Module`, `npm`, `pip`, etc.)
- Don't write output files to the repo — Desktop only (via `Get-ItmtDesktop`)
- Don't define a function in two modules of one edition - the later one silently wins; `tests/check-static.ps1` fails on it
- Don't add policy-managed features to Enterprise (browser caches, startup programs, power plans)
- Don't run live queries inside `itmt-lib.ps1`
- Don't block the WPF UI thread — always use background runspaces for anything that takes >1 second
- Don't skip confirmation dialogs on destructive ops in Enterprise
- Don't use `Invoke-Expression` or string-interpolated commands with user input. Where a validated path
  must go into an `Invoke-LongOp` command string, embed it with `ConvertTo-PsLiteral` (also escapes the
  typographic quotes PowerShell accepts as delimiters), trailing `\` trimmed (PS 5.1 native-arg quoting)
- Don't re-add the Linux CLIs or the console TUIs — ITMT is Windows-GUI-only as of v5.0
