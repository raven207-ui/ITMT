# Screenshots

All shots come from the GUI test in a throwaway Windows VM, so there is no real device identity in
them. Sizes are cropped to the window (1024x661).

| File | Edition | Shot (test output it came from) |
|---|---|---|
| `home.png` | Personal | Home with sample problems (`personal-home-sample-problems.png`) |
| `report.png` | Enterprise | Top of the HTML report (`enterprise-report.html`, opened in Edge) |
| `deep-checks.png` | Enterprise | Deep checks (`enterprise-triage.png`) |
| `this-pc.png` | Personal | This PC, Hardware (`personal-health-hardware.png`) |
| `work-device.png` | Enterprise | Work device, Antivirus (`enterprise-device.png`) |
| `speed-up.png` | Personal | Speed up with the startup list (`personal-optimize.png`) |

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

- Hostname and username — the header, the sidebar footer, the hostname tile on Home, and the
  Hardware card all show them
- BIOS serial (This PC → Hardware, below the fold)
- Entra/AD tenant, device ID, join state, and BitLocker identifiers (Enterprise → Work device)
- IP addresses, MAC addresses, adapter names, Wi-Fi SSIDs (Internet and network)
- Process lists and installed software — these expose what the machine is actually used for

Motherboard model, CPU, and RAM totals are generic consumer hardware and are fine to leave; they
make the shot look like a real device rather than a mockup.

Cleanest alternative: capture on a throwaway VM, where there is nothing real to redact.
