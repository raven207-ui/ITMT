# ITMT — IT Maintenance & Troubleshooting Tool

**One Windows console for the work a service desk actually does: diagnose, fix, and document — then hand the evidence to the next person.**

A typical Windows support ticket means bouncing between fifteen native tools — Event Viewer, `dsregcmd`, Device Manager, `perfmon`, `manage-bde`, half a dozen `.exe`s — copying fragments into a ticket, and hoping the next tech can reconstruct what you saw. ITMT puts those reads behind consistent buttons, encodes the triage runbooks, and exports the whole picture as one HTML report or a handover ZIP.

Built for managed fleets: **zero external dependencies** (WPF ships with .NET on every Windows 10/11 — nothing to install, nothing to deploy via Intune), read-only by default, confirmation gates on everything destructive, and a per-device action log so every change is on the record.

| | |
|---|---|
| **Stack** | PowerShell 5.1 + WPF (XAML), no third-party packages |
| **Editions** | Enterprise (curated, Intune-safe) · Personal (full home-user set) |
| **Current** | Enterprise GUI v5.14 · Personal GUI v1.17 |
| **Tests** | 157 assertions + static checks + CI that starts both real GUIs and clicks through them, on Windows PowerShell 5.1 |
| **Scale** | ~8,300 lines across 24 scripts |

![ITMT Dashboard — tiles for hostname, OS, CPU, RAM, disk, uptime and admin state, auto-refreshing](docs/screenshots/dashboard.png)

*Dashboard — every tile is colour-classified by one shared, unit-tested threshold function, and the grid re-polls itself in the background while the page is visible.*

![Live Monitor — rolling 60-second sparklines for CPU, RAM, disk queue and network throughput](docs/screenshots/monitor.png)

*Live Monitor — a rolling 60-second window, one sample per second, drawn as plain WPF `Polyline`. One long-lived sampler runspace feeds it, and sampling stops the moment you leave the page.*

<details>
<summary><b>More screenshots</b> — Triage and System Health</summary>

![Triage — memory pressure output ending in a plain-language verdict](docs/screenshots/triage-mem.png)

*Triage — the runbook is encoded. Reads finish with a verdict in plain language, not a wall of counters for the tech to interpret.*

![System Health — hardware card listing model, OS, BIOS, CPU, cores and RAM](docs/screenshots/health-hardware.png)

*System Health — grouped reads behind consistent buttons; output renders into one filterable surface.*

</details>

<sub>Machine identity replaced with demo values. Live Monitor is Enterprise; the rest are Personal.</sub>

## Download

Ready-to-run zips are on the [Releases page](https://github.com/raven207-ui/ITMT/releases):
`ITMT-Personal-<ver>.zip` and `ITMT-Enterprise-<ver>.zip`. Each is self-contained (GUI script +
shared modules + elevated launcher) — unzip anywhere and double-click the `(Admin).bat`, or run the
`.ps1` directly. Rebuild the zips locally with `.\build\package.ps1`.

## Quick start

```powershell
# Personal GUI
powershell -ExecutionPolicy Bypass -File .\windows\itmt-personal-gui.ps1

# Enterprise GUI
powershell -ExecutionPolicy Bypass -File .\windows\itmt-enterprise-gui.ps1
```

The **Enterprise** GUI **self-elevates at launch** (UAC) and only runs as administrator (v5.2).
The **Personal** GUI runs as a standard user and has a **Run as Admin** button in its header for the
elevation-only actions (SFC, DISM, Winsock/TCP-IP reset, Windows Update cache clear, failed-login
events, the powercfg battery-report fallback).

Run the test suite with `.\tests\run-tests.ps1` and the static checks (parse, ASCII-only, duplicate
functions) with `.\tests\check-static.ps1` — no framework required. CI runs both on every push, then
starts both GUIs from the built packages, clicks the read-only buttons and uploads screenshots.

## Two editions

- **Enterprise** — curated safe subset for Autopilot/Intune-managed devices. No policy-owned
  features (browser caches, startup programs, power plans are all managed centrally), confirmation
  gates on every destructive op, administrator-only.
- **Personal** — everything: full network diagnostics, battery capacity, startup programs, power
  plans, app removal, disk cleanup including browser caches, Wi-Fi passwords,
  speed test, plus a guarded set of home-user repair tools (permissions repair, profile backup,
  free-space wipe) behind validated safety checks.

## Engineering notes

What the codebase is actually trying to prove:

- **Zero external dependencies.** No `Install-Module`, no PSGallery, no npm — only inbox Windows
  (PowerShell cmdlets, WMI/CIM, in-box .NET, native exes). Nothing to vet, nothing to deploy.
- **The UI never freezes.** Long operations (SFC, DISM, ping, traceroute) stream from background
  runspaces; object-returning reads route through a shared `Invoke-AsyncRead`. The Handover Bundle
  builds fully off-thread despite taking 15–25 seconds.
- **One source of truth per concern.** Both editions load the same reads (`itmt-data.ps1`) and the
  same UI/async engine (`itmt-ui.ps1`); CI fails if an edition ever defines a function twice. Status colours come from a
  single unit-tested palette shared by both editions; the Dashboard's manual refresh and its background poll share one renderer so
  they cannot drift; the collector and the GUI call the *same* bundle builder rather than two
  near-copies.
- **A pure renderer.** `itmt-lib.ps1` takes one hashtable and produces HTML — no live queries, no
  GUI code — which is what makes the 157-assertion test suite possible without a framework or a
  desktop session.
- **Live Monitor.** Rolling 60-second sparklines for CPU, RAM, disk queue and network, drawn as
  plain WPF `Polyline` — no charting library. One long-lived sampler runspace, active only while
  the page is visible.

## Features by tab (Enterprise)

- **Dashboard** — host, model, OS, CPU, RAM, disk C:, battery health, uptime, admin state; tiles
  auto-refresh in the background with a visible heartbeat.
- **Live Monitor** — 60-second CPU / RAM / disk-queue / network sparklines, one sample per second.
- **Network** — ping (count / continuous / stop), traceroute, DNS lookup, adapters, flush DNS,
  Reliability Monitor.
- **System Health** — battery + capacity, hardware, GPU, disk health (SMART), problem devices,
  crash history, top processes, installed software; live row filter.
- **Triage** — boot performance, memory pressure, software timeline, error rollup, bugcheck
  analysis, network configuration.
- **Device & Compliance** — Entra/AD join (`dsregcmd`), BitLocker, Windows Update status, pending reboot.
- **Services** — filterable list; start / stop / restart (confirmation).
- **Printers** — list + default, spooler status, print queue, test page, restart spooler, clear jobs.
- **Logs & Events** — System/App errors, warnings, failed logins, BSOD/critical, app crashes.
- **System Repair** — SFC, DISM (Check/Scan/Restore), reset TCP/IP, reset Winsock, license status.
- **Disk Cleanup** — size preview + clean (temp / WU cache / thumbnails / prefetch / recycle).
- **Optimize** — slowness triage, quick optimize.
- **Report** — ticket # + notes, Collect Full Diagnostics, Generate HTML Report, **Export Handover
  Bundle (ZIP)**, Copy Summary, Baseline/Compare, Open Action Log.

### The handover bundle

The feature the rest exists to serve: one ZIP containing the HTML report, native captures
(`dsregcmd`, `gpresult`), the six triage reads, and the action log — everything the next tech needs
to understand the device before connecting to it. A headless collector (`windows/itmt-collect.ps1`)
produces the same bundle with no GUI, so a non-technical user can generate it from a desktop
shortcut, a tray icon, or a scheduled task that fires weekly and after every crash.

### Action log

Every state-changing action is appended to `%LOCALAPPDATA%\ITMT\itmt-actions.log`
(timestamp · user · elevation · action) and included in the handover bundle.

## Deployment (Enterprise)

### Constrained Language Mode — read this first

The GUI is a PowerShell-hosted **WPF** app, so it **requires Full Language Mode**. On a device where
**WDAC/AppLocker** forces PowerShell into **Constrained Language Mode**, the window will not open —
CLM blocks the `New-Object`/`XamlReader` construction any WPF app needs. This is not fixable in code.

To deploy so it runs in FLM:

1. **Authenticode-sign** all scripts (`tools/sign.ps1`) and push that cert as a **Trusted
   Publisher** — a trusted-signed script runs in Full Language Mode even under WDAC.
2. Set execution policy to `AllSigned` (or `RemoteSigned`) via Intune.
3. There is **no inline C#** (`Add-Type -TypeDefinition`) anywhere, so nothing else trips CLM.

The full signing chain is documented and verified end-to-end in [DEPLOYMENT.md](DEPLOYMENT.md).

### Intune

Package with `build/package.ps1 -Edition Enterprise`, sign, and deliver as a Win32 app or platform
script. No network egress at runtime, except `DISM /RestoreHealth` pulling repair payload from
Windows Update — expected, not a bundled dependency.

## Repo layout

```
windows/     both GUIs, the shared renderer + triage libs, the headless collector and tray
tools/       signing, packaging preview, remote collect, scheduled collect, desktop button
build/       per-edition self-contained zip builder
tests/       dependency-free unit tests (157 assertions), static checks, Windows + GUI smoke tests
```

Both GUIs are split into dot-sourced modules that must ship together (the packaging and signing
tooling handles this):

| File | Edition | Role |
|---|---|---|
| `itmt-lib.ps1` | both | pure renderers, validators, palette (drives the unit tests) |
| `itmt-triage.ps1` | both | deep triage reads |
| `itmt-data.ps1` | both | live reads, cleanup and service actions |
| `itmt-ui.ps1` | both | WPF helpers, async engine, dashboard refresh |
| `itmt-enterprise-gui.ps1` | Enterprise | entry: bootstrap, window build, Live Monitor |
| `itmt-ent-data.ps1` | Enterprise | managed-device reads + the handover bundle |
| `itmt-ent-xaml.ps1` | Enterprise | the WPF window definition |
| `itmt-ent-handlers.ps1` | Enterprise | event wiring |
| `itmt-personal-gui.ps1` | Personal | entry: window definition + event wiring |
| `itmt-per-data.ps1` | Personal | home-user reads and actions |

To add a tool: put the read in `itmt-data.ps1` (both editions) or the edition's data file, add the
control to the XAML, and wire it with `Invoke-AsyncRead` in the handlers.

## Known limitations

- The GUIs need a desktop session — they do not run over SSH or on Server Core. The collector and
  the remote/scheduled tools are the headless path.
- Legacy `Get-WmiObject` (battery capacity) is used — inbox and fine on Windows PowerShell 5.1, but
  absent in PowerShell 7.
- Elevated with a separate admin account, per-user items (User Temp, thumbnails, mapped drives,
  stored credentials, Kerberos tickets) are those of the admin account. The status bar says so, and
  files are saved to the signed-in user's Desktop.
- No speed test in Enterprise (would require an external dependency — intentionally excluded).
- Generated reports and audit logs are written to the **Desktop**, never the repo.

## License

MIT — see [LICENSE](LICENSE).
