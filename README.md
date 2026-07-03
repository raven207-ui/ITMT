# ITMT — IT Maintenance & Troubleshooting Tool

Cross-platform CLI/GUI tool for daily IT support, maintenance, troubleshooting, and reporting.
Two editions: **Personal** (full feature set) and **Enterprise** (curated, safe subset for managed devices).

## Front-ends

| File | Edition | Interface |
|---|---|---|
| `windows/itmt-personal-gui.ps1` | Personal | WPF GUI |
| `windows/itmt-enterprise-gui.ps1` | Enterprise | WPF GUI |
| `linux/itmt-personal.sh` | Personal | Bash CLI |
| `linux/itmt-enterprise.sh` | Enterprise | Bash CLI |

On Windows both editions are WPF GUIs (the console TUIs were retired in favour of the GUIs).
`windows/ITMT-Personal-GUI (Admin).bat` and `windows/ITMT-Enterprise-GUI (Admin).bat` launch them
elevated (UAC prompt).

## Download

Ready-to-run zips are on the [Releases page](https://github.com/raven207-ui/ITMT/releases):
`ITMT-Personal-<ver>.zip` and `ITMT-Enterprise-<ver>.zip`. Each is self-contained (GUI script +
shared lib + elevated launcher) — unzip anywhere and double-click the `(Admin).bat`, or run the
`.ps1` directly. Rebuild the zips locally with `.\build\package.ps1`.

## Quick start (Windows)

```powershell
# Personal GUI
powershell -ExecutionPolicy Bypass -File .\windows\itmt-personal-gui.ps1

# Enterprise GUI
powershell -ExecutionPolicy Bypass -File .\windows\itmt-enterprise-gui.ps1
```

Run elevated (admin) for SFC, DISM, Winsock/TCP-IP reset, Windows Update cache clear, failed-login events,
and the powercfg battery-report fallback. The GUI has a **Run as Admin** button in its header.

## Quick start (Linux)

```bash
chmod +x linux/itmt-personal.sh linux/itmt-enterprise.sh
./linux/itmt-personal.sh
./linux/itmt-enterprise.sh
```

## Design notes

- **Zero external dependencies on Enterprise** — the GUI uses WPF (`PresentationFramework`), which ships with
  .NET on every Windows 10/11 machine. Nothing to deploy via Intune. (Personal's speed test needs Node.js/fast-cli.)
- **Enterprise targets Autopilot/Intune-managed laptops** — no policy changes, no browser-cache cleanup, no
  startup/power-plan management (all managed centrally).
- The Windows GUIs need a desktop session (WPF). For headless boxes (SSH / Server Core) use the Linux bash CLIs.
- Generated reports are written to the **Desktop**, never the repo.

## Editions at a glance

- **Personal** — everything: full network diagnostics, system health (battery capacity, startup programs, power
  plans, env vars), process management (kill by PID, CSV export), log export/clear, disk cleanup incl. browser
  caches, speed test.
- **Enterprise** — safe curated subset with confirmation gates on destructive ops; produces an HTML
  system-snapshot report and ticket-ready summary.

See the full three-way feature comparison in the project note (`Obsidian Vault/Projects/ITMT.md`).

---

## Enterprise edition (v4.6) — analyst reference

`windows/itmt-enterprise-gui.ps1` — a WPF diagnostics console for service desk / onsite techs on
Intune-managed devices. **Zero external dependencies**: only inbox Windows (PowerShell cmdlets,
WMI/CIM, in-box .NET, native exes). Nothing to install; deploy the two scripts + launcher via Intune.

### Features by tab
- **Dashboard** — host, model, OS, CPU, RAM, disk C:, battery health, uptime, admin state.
- **Network** — ping (count / continuous `-t` / Stop), traceroute, DNS lookup, adapters, flush DNS,
  Reliability Monitor (`perfmon /rel`), clear output.
- **System Health** — battery + capacity, hardware, GPU, disk health (SMART), problem devices,
  crash history, top processes, installed software; live row filter; full-text hover tooltips.
- **Device & Compliance** — Entra/AD join (`dsregcmd`), BitLocker, Windows Update status, pending reboot.
- **Services** — filterable list; start / stop / restart (confirmation).
- **Printers** — list + default, spooler status, print queue, test page, restart spooler, clear jobs.
- **Logs & Events** — System/App errors, warnings, failed logins, BSOD/critical, app crashes; filter.
- **System Repair** — SFC, DISM (Check/Scan/Restore), reset TCP/IP, reset Winsock, license status.
- **Disk Cleanup** — size preview + clean (temp / WU cache / thumbnails / prefetch / recycle) + cleanmgr.
- **Optimize** — slowness triage, startup manager (enable/disable), quick optimize.
- **Report** — ticket # + notes, Collect Full Diagnostics, **Generate HTML Report**, **Export
  Handover Bundle (ZIP)**, Copy Summary, Baseline/Compare, **Open Action Log**, Quick Assist, Remote Assistance.

### Action log
Every state-changing action is appended to **`%LOCALAPPDATA%\ITMT\itmt-actions.log`**
(timestamp · user · elevation · action). Hover the status bar to see the path, or use **Report →
Open Action Log**. The log is included in the Handover Bundle for ticket documentation.

### Permissions matrix
| Action | Standard user | Needs admin |
|---|---|---|
| Dashboard, System Health, Device & Compliance reads | ✅ | — |
| Network diagnostics, flush DNS, Reliability Monitor | ✅ | — |
| Logs (System/App/crashes) | ✅ | Failed-logins (Security log) needs admin |
| Services: view | ✅ | Start/stop/restart protected services |
| Printers: list/queue/test page | ✅ | Restart spooler |
| Disk Cleanup: user temp / recycle | ✅ | Windows Temp, WU cache, prefetch |
| System Repair (SFC/DISM/TCP-IP/Winsock) | — | ✅ (banner warns when not elevated) |
| Battery capacity | ✅ (WMI) | powercfg fallback needs admin |
| BitLocker | — | ✅ |
| **Handover Bundle / HTML report / action log** | ✅ | — (admin-only captures noted in-file) |

Elevate on demand with the header **Run as Admin** button (UAC), or launch `ITMT-Enterprise-GUI (Admin).bat`.

### Policy & Constrained Language Mode (important)
The GUI is a PowerShell-hosted **WPF** app, so it **requires Full Language Mode**. On a device where
**WDAC/AppLocker** forces PowerShell into **Constrained Language Mode**, the window will not open
(CLM blocks the `New-Object`/`XamlReader` construction any WPF app needs — this is not fixable in code).
Also assume a **restricted execution policy**.

**Deploy so it runs in FLM:**
1. **Authenticode-sign** all scripts with your code-signing cert (`tools/sign.ps1`) and push that cert
   as a **Trusted Publisher** — a trusted-signed script runs in Full Language Mode even under WDAC.
2. Set execution policy to `AllSigned` (or `RemoteSigned`) via Intune, matching your signing posture.
3. There is **no inline C# (`Add-Type -TypeDefinition`)** anywhere, so nothing else trips CLM.

### Intune deployment
- Package the Enterprise zip (`build/package.ps1 -Edition Enterprise`) — GUI script + `itmt-lib.ps1`
  + launcher; nothing to install.
- Sign first (above). Deliver as a **Win32 app** or platform script; run in the user context (the tool
  is standard-user by design and self-elevates on demand).
- No network egress required at runtime (except `DISM /RestoreHealth`, which pulls repair payload from
  Windows Update / the side-by-side store — expected, not a bundled dependency).

### Source layout (v4.7 — modular)
The Enterprise GUI is split into dot-sourced modules (all must ship together — the
package/signing tooling handles this):

| File | Role |
|---|---|
| `itmt-enterprise-gui.ps1` | entry: bootstrap, theme/UI/async core, window build, startup |
| `itmt-ent-data.ps1` | data gathering (WMI/CIM/registry/native reads; no UI) |
| `itmt-ent-xaml.ps1` | the WPF window definition (`$xaml`) |
| `itmt-ent-handlers.ps1` | event wiring + tab-local helpers (loaded after the window) |
| `itmt-lib.ps1` | shared pure renderers + helpers (also used by `tests/run-tests.ps1`) |

To add a tool: put the read in `itmt-ent-data.ps1`, add the control to `itmt-ent-xaml.ps1`,
wire it in `itmt-ent-handlers.ps1`.

### Known limitations
- Several object-returning reads still run on the UI thread (battery fallback, printers, Collect,
  calc-sizes) and can briefly pause the window; async streaming is used for ping/SFC/DISM. A full
  off-thread refactor is planned (see `AUDIT.md`, Iter 5).
- Legacy `Get-WmiObject` (battery) and `Get-EventLog` (some log presets) are used — inbox and fine on
  Windows PowerShell 5.1, but absent in PowerShell 7.
- No speed test (would require an external dependency — intentionally excluded).
