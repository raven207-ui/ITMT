# Screenshots

Drop PNGs here and uncomment the image block near the top of the root `README.md`.

## Worth capturing

| File | Shot |
|---|---|
| `dashboard.png` | Enterprise Dashboard — the tile grid with the colour legend |
| `monitor.png` | Live Monitor — sparklines mid-load, ideally with a disk-queue spike |
| `report.png` | A generated HTML report, or the Report tab before Export Bundle |

## Scrub before committing

The GUI displays real device identity. **Redact or fake these before the file goes in:**

- BIOS serial and machine model (System Health → Hardware)
- Hostname and username (Dashboard header, action-log lines, status bar)
- Entra/AD tenant, device ID, and join state (Device & Compliance)
- BitLocker recovery-key identifiers
- IP addresses, MAC addresses, adapter names, Wi-Fi SSIDs (Network)
- Installed-software lists, if any entry is identifying

Capture with Snipping Tool — WPF's own capture path is unreliable here.

A safe alternative: run against a throwaway VM so there is nothing real to redact.
