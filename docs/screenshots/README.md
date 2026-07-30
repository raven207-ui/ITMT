# Screenshots

Captured from the **Personal** edition (standard user, no elevation), with machine identity
replaced by demo values before committing.

| File | Shot |
|---|---|
| `dashboard.png` | Dashboard tile grid with auto-refresh and the "updated HH:mm:ss" heartbeat |
| `triage-mem.png` | Triage → Memory Pressure, ending in a plain-language verdict |
| `health-hardware.png` | System Health → Hardware card |

## Replacing or adding shots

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
