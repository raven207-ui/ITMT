# Screenshots

Machine identity replaced by demo values before committing.

| File | Edition | Shot |
|---|---|---|
| `dashboard.png` | Personal | Dashboard tile grid with auto-refresh and the "updated HH:mm:ss" heartbeat |
| `monitor.png` | Enterprise | Live Monitor at a full 60/60 sample buffer |
| `triage-mem.png` | Personal | Triage → Memory Pressure, ending in a plain-language verdict |
| `health-hardware.png` | Personal | System Health → Hardware card |
| `device.png` | Enterprise | Device and Compliance, antivirus card (CI capture) |
| `optimize.png` | Personal | Optimize with the startup manager loaded (CI capture) |

The Personal shots run as a standard user. Enterprise self-elevates, so its capture has to run from
an already-elevated session — otherwise UIPI blocks both the UI Automation calls and `PrintWindow`
against the higher-integrity window.

`monitor.png` was taken at 1543x989 (the layout needs that width to keep the cards in 2x2) and
cropped to 580px tall to drop the empty area below the fold.

## Replacing or adding shots

Easiest: download `itmt-screenshots` from a CI run. Those come from a throwaway VM, so there is
nothing personal to scrub; crop the empty margin to 1024x661. To capture by hand instead:

Capture the window itself rather than the screen — `PrintWindow` with `PW_RENDERFULLCONTENT`
(flag `2`) reads the window's own render buffer, so nothing else on the desktop can end up in the
image and the window does not need to be in the foreground. A plain `CopyFromScreen` grabs whatever
is on top at those coordinates, which is rarely what you want.

Invoke only **read-only** diagnostics for a screenshot run. Anything that writes (Save to Desktop,
Export Report, Export Bundle) drops files on the Desktop.

## Scrub before committing

The GUI displays real device identity. Replace or redact:

- Hostname and username — the header, the sidebar footer, the Dashboard hostname tile, and the
  Hardware card all show them
- BIOS serial (System Health → Hardware, below the fold)
- Entra/AD tenant, device ID, join state, and BitLocker identifiers (Enterprise → Device & Compliance)
- IP addresses, MAC addresses, adapter names, Wi-Fi SSIDs (Network)
- Process lists and installed software — these expose what the machine is actually used for

Motherboard model, CPU, and RAM totals are generic consumer hardware and are fine to leave; they
make the shot look like a real device rather than a mockup.

Cleanest alternative: capture on a throwaway VM, where there is nothing real to redact.
