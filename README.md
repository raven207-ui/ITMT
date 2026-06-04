# ITMT — IT Maintenance & Troubleshooting Tool

Cross-platform CLI/GUI tool for daily IT support, maintenance, troubleshooting, and reporting.
Two editions: **Personal** (full feature set) and **Enterprise** (curated, safe subset for managed devices).

## Front-ends

| File | Edition | Interface |
|---|---|---|
| `windows/itmt-personal.ps1` | Personal | PowerShell console (arrow-key TUI) |
| `windows/itmt-enterprise.ps1` | Enterprise | PowerShell console (arrow-key TUI) |
| `windows/itmt-enterprise-gui.ps1` | Enterprise | WPF GUI |
| `linux/itmt-personal.sh` | Personal | Bash CLI |
| `linux/itmt-enterprise.sh` | Enterprise | Bash CLI |

`windows/ITMT-Enterprise-GUI (Admin).bat` launches the GUI elevated (UAC prompt).

## Quick start (Windows)

```powershell
# Personal console
powershell -ExecutionPolicy Bypass -File .\windows\itmt-personal.ps1

# Enterprise console
powershell -ExecutionPolicy Bypass -File .\windows\itmt-enterprise.ps1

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
- The console TUI is the headless fallback (works over SSH / Server Core); the GUI and `Out-GridView` need a
  desktop session.
- Generated reports and audit logs are written to the **Desktop**, never the repo.

## Editions at a glance

- **Personal** — everything: full network diagnostics, system health (battery capacity, startup programs, power
  plans, env vars), process management (kill by PID, CSV export), log export/clear, disk cleanup incl. browser
  caches, speed test.
- **Enterprise** — safe curated subset with confirmation gates on destructive ops; console build writes a session
  audit log; GUI build produces an HTML system-snapshot report instead.

See the full three-way feature comparison in the project note (`Obsidian Vault/Projects/ITMT.md`).
