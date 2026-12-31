# ITMT — IT Maintenance & Troubleshooting Tool

**One Windows console for the work a service desk actually does: diagnose, fix, and document — then hand the evidence to the next person.**

A typical Windows support ticket means bouncing between fifteen native tools — Event Viewer, `dsregcmd`, Device Manager, `perfmon`, `manage-bde`, half a dozen `.exe`s — copying fragments into a ticket, and hoping the next tech can reconstruct what you saw. ITMT puts those reads behind consistent buttons, encodes the triage runbooks, and exports the whole picture as one HTML report or a handover ZIP.

Built for managed fleets: **zero external dependencies** (WPF ships with .NET on every Windows 10/11 — nothing to install, nothing to deploy via Intune), read-only by default, confirmation gates on everything destructive, and (Enterprise) a per-device action log so every change is on the record.

| | |
|---|---|
| **Stack** | PowerShell 5.1 + WPF (XAML), no third-party packages |
| **Editions** | Enterprise (curated, Intune-safe) · Personal (full home-user set) |
| **Current** | Enterprise GUI v5.17 · Personal GUI v1.20 |
| **Tests** | 192 assertions + static checks + CI that starts both real GUIs and clicks through them, on Windows PowerShell 5.1 |
| **Scale** | ~8,900 lines across 24 scripts |

![ITMT Dashboard — tiles for hostname, OS, CPU, RAM, disk, uptime and admin state, auto-refreshing](docs/screenshots/dashboard.png)

*Dashboard — every tile is colour-classified by one shared, unit-tested threshold function, and the grid re-polls itself in the background while the page is visible.*

![Live Monitor — rolling 60-second sparklines for CPU, RAM, disk queue and network throughput](docs/screenshots/monitor.png)

*Live Monitor — a rolling 60-second window, one sample per second, drawn as plain WPF `Polyline`. One long-lived sampler runspace feeds it, and sampling stops the moment you leave the page.*

<details>
<summary><b>More screenshots</b> — Triage, System Health, Device and Compliance, Optimize</summary>

![Triage — memory pressure output ending in a plain-language verdict](docs/screenshots/triage-mem.png)

*Triage — the runbook is encoded. Reads finish with a verdict in plain language, not a wall of counters for the tech to interpret.*

![System Health — hardware card listing model, OS, BIOS, CPU, cores and RAM](docs/screenshots/health-hardware.png)

*System Health — grouped reads behind consistent buttons; output renders into one filterable surface.*

![Device and Compliance — enrolment, BitLocker, policy, identity and authentication checks with an antivirus card](docs/screenshots/device.png)

*Device and Compliance (Enterprise) — enrolment, encryption, policy, identity and authentication checks on one page.*

![Optimize — home-user maintenance tools above the startup manager](docs/screenshots/optimize.png)

*Optimize (Personal) — maintenance tools, with the risky ones marked "Careful", above the startup manager.*

</details>

<sub>Live Monitor and Device and Compliance are Enterprise; the rest are Personal. The last two were
captured by CI on a throwaway virtual machine; in the others, machine identity is replaced with demo values.</sub>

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
elevation-only actions (SFC, DISM, Winsock/TCP-IP reset, Windows Update cache clear, logon history,
the powercfg battery-report fallback).

**Not sure where to start?** On the Home page, pick the problem: *PC is slow*, *No internet*, *It crashes*,
*Can't print*, *Disk is full* or *Not sure* (Enterprise also has *Can't sign in*). ITMT runs the matching
read-only checks, says what it found in plain words, and gives each problem a button for the next step.

**Fewer buttons, or all of them:** "Show all tools" (bottom left) switches between the everyday tools and the
full set, including the expert pages. It starts off in Personal and on in Enterprise, and is remembered.

Run the test suite with `.\tests\run-tests.ps1` and the static checks (parse, ASCII-only, duplicate
functions) with `.\tests\check-static.ps1` — no framework required. CI runs both on every pull request, then
starts both GUIs from the built packages, clicks the read-only buttons and uploads screenshots.

## Two editions

- **Enterprise** — curated safe subset for Autopilot/Intune-managed devices. No policy-owned
  features (browser caches, startup programs, power plans are all managed centrally), confirmation
  gates on every destructive op, administrator-only.
- **Personal** — the full home-user set. Adds app removal and updates, startup programs, power plans,
  browser-cache cleanup, Wi-Fi passwords, benchmarks, and a guarded set of repair tools (permissions
  repair, profile backup, free-space wipe) behind validated safety checks. Runs with or without
  administrator rights. Fleet-only features (Work device, Live Monitor, handover bundle,
  action log) stay in Enterprise.

## Engineering notes

What the codebase is actually trying to prove:

- **Zero external dependencies.** No `Install-Module`, no PSGallery, no npm — only inbox Windows
  (PowerShell cmdlets, WMI/CIM, in-box .NET, native exes). Nothing to vet, nothing to deploy.
- **The UI never freezes.** Long operations (SFC, DISM, ping, traceroute) stream from background
  runspaces; object-returning reads route through a shared `Invoke-AsyncRead`. The Handover Bundle
  builds fully off-thread despite taking 15–25 seconds.
- **One source of truth per concern.** Both editions load the same reads (`itmt-data.ps1`) and the
  same UI/async engine (`itmt-ui.ps1`); CI fails if an edition ever defines a function twice. Status
  colours come from a single unit-tested palette; the Dashboard's manual refresh and its background
  poll share one renderer so they cannot drift; the collector and the GUI call the *same* bundle
  builder rather than two near-copies.
- **Tested without a Windows machine.** Every pull request starts both packaged GUIs on Windows PowerShell 5.1
  in CI, clicks through the read-only buttons, and uploads page screenshots and a sample report.
- **A pure renderer.** `itmt-lib.ps1` takes one hashtable and produces HTML — no live queries, no
  GUI code — which is what makes the 180-assertion test suite possible without a framework or a
  desktop session.
- **Live Monitor.** Rolling 60-second sparklines for CPU, RAM, disk queue and network, drawn as
  plain WPF `Polyline` — no charting library. One long-lived sampler runspace, active only while
  the page is visible.

## Features by page

### Both editions

- **Home** — problem tiles with plain-language results. Below them: host, model, OS, CPU, RAM, disk C:, uptime, admin state, and battery when there is
  one; auto-refreshes in the background. Step-by-step guides for common complaints.
- **Internet and network** — connection test (ping), traceroute, pathping, DNS lookup, port test, shared folder
  test, adapters, ARP, routes, network drives, Wi-Fi report, clear DNS cache.
- **This PC** — battery and capacity, hardware, GPU, disk health (SMART), problem devices,
  drivers, performance scores, crash history, top processes, installed software; live row filter.
- **Deep checks** — memory pressure, boot performance, crash/bugcheck detail, recurring errors, software
  timeline, network configuration; or all six in one run, saved to the Desktop.
- **Windows services** — filterable list; start / stop / restart.
- **Printers** — list, print queue, test page, restart spooler, clear stuck jobs.
- **Event logs** — System/Application errors, warnings, BSOD/critical, app crashes, and every
  event around a given time.
- **Repair Windows** — SFC, DISM (Check/Scan/Restore), chkdsk scan, dirty-bit check, reset TCP/IP,
  reset Winsock, license status.
- **Free up space** — size preview, then clean: temp, Windows Update cache, thumbnails, prefetch,
  Recycle Bin. Reports the space really freed; files in use are listed as skipped.
- **Speed up** — a checklist of what slows the PC, quick clean-up.
- **Report** — an HTML report that starts with what needs attention, worst first; a summary to copy;
  and a before/after comparison to show what a fix changed.

### Enterprise only

- **Live Monitor** — 60-second CPU / RAM / disk-queue / network sparklines, one sample per second.
- **Work device** — Entra/AD join and enrolment, BitLocker, Windows Update, Defender, pending
  reboot, MDM diagnostics, Group Policy, certificates, domain trust, Kerberos tickets, stored
  credentials, time sync.
- **Internet and network** — connectivity ladder (gateway, DNS, internal host, internet, proxy), active
  connections, Wi-Fi and VPN status, release/renew IP, continuous ping.
- **This PC** — reliability records, VSS writers and shadow copies, displays, audio, camera, USB
  and docks.
- **Event logs** — failed logins, hardware (WHEA) and disk errors.
- **Report** — ticket number, **Save everything (ZIP)**, open action log.

### Personal only

- **Apps** — list Store apps and remove the ones you don't want.
- **Internet and network** — saved Wi-Fi passwords, public IP, time sync, speed test (needs the optional `fast-cli`;
  otherwise it points to fast.com).
- **This PC** — disk wear, antivirus and firewall status, recent updates, power-plan switching,
  environment variables, disk and memory benchmarks, battery / energy / sleep reports.
- **Event logs** — logon and logoff history.
- **Repair Windows** — component-store analysis and cleanup, memory diagnostic, timed restart.
- **Free up space** — Chrome, Edge and Firefox caches.
- **Speed up** — app updates (winget), startup manager, scheduled-task autoruns, defrag/TRIM analysis,
  Store cache reset, restart Explorer, fix permissions, back up profile, wipe free space.

### The handover bundle

The feature the rest exists to serve: one ZIP containing the HTML report, native captures
(`dsregcmd`, `gpresult`), the six triage reads, and the action log — everything the next tech needs
to understand the device before connecting to it. A headless collector (`windows/itmt-collect.ps1`)
produces the same bundle with no GUI, so a non-technical user can generate it from a desktop
shortcut, a tray icon, or a scheduled task that fires weekly and after every crash.

### Action log (Enterprise)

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
script. ITMT sends no telemetry and downloads nothing itself. Network traffic happens only when a
technician runs a network check (the connectivity ladder and the Home page's internet check look up
`microsoft.com` names and may connect to `1.1.1.1:443`) or a repair that needs it (`DISM /RestoreHealth` may pull its payload from Windows Update).

## Repo layout

```
windows/     both GUIs, the shared renderer + triage libs, the headless collector and tray
tools/       signing, packaging preview, remote collect, scheduled collect, desktop button
build/       per-edition self-contained zip builder
tests/       dependency-free unit tests (192 assertions), static checks, Windows + GUI smoke tests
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
- CI runs on a Windows Server virtual machine, so battery, Wi-Fi, docks, printers, Intune/Entra state
  and the repair actions are not covered by the automated tests.
- The release zips are unsigned; sign them before deploying to managed devices.
- Generated reports are written to the **Desktop**, never the repo.

## License

MIT — see [LICENSE](LICENSE).
