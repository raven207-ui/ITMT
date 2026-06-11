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
