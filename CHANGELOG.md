# Changelog

All notable changes to ITMT are recorded here.
Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

Because the editions version independently, entries are tagged with the affected build:
`[Personal]` `[Enterprise]` `[Enterprise GUI]` `[Personal GUI]` `[Linux]`.

## [Enterprise GUI v5.17 / Personal GUI v1.20] - 2026-12-31  (a report that starts with the problems)

Third step of making ITMT easier for beginners.

### Added
- `[Enterprise GUI]` `[Personal GUI]` **The report starts with a summary.** It lists what needs
  attention, worst first, in the same plain words as Home, then what could not be checked and
  what looks fine. Battery wear is included, and in Enterprise also BitLocker being off (after
  "Collect details"). The one-click collector (`collector-1.6`) gets the same report.
- `[Enterprise GUI]` `[Personal GUI]` "Copy summary" starts with the same list of problems.

### Changed
- Saving a report or copying a summary takes a little longer, because it checks the PC first.
  The Report page says so while it works.
- Devices that are disabled on purpose or not plugged in are no longer shown as errors.

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` "Last successful search" and "Last successful install"
  of Windows Update were always blank on current Windows versions.
- A PC without a battery had an empty gap in the report.
- A CD or DVD in the drive was listed as a full disk, in red.

## [Enterprise GUI v5.16 / Personal GUI v1.19] - 2026-12-31  (a simpler menu, plain names, fewer buttons)

Second step of making ITMT easier for beginners. No tool was removed.

### Added
- `[Enterprise GUI]` `[Personal GUI]` **"Show all tools" switch**, bottom left. When it is
  off, only the everyday tools are shown. It starts **off in Personal** and **on in
  Enterprise**, and each edition remembers your choice.

### Changed
- **Menu grouped by what you want to do:** Check, Fix, Manage, Share. New page names:
  Internet and network (was Network), This PC (System Health), Deep checks (Triage), Event
  logs (Logs and Events), Speed up (Optimize), Free up space (Disk Cleanup), Repair Windows
  (System Repair), Windows services (Services), Work device (Device and Compliance).
- **Buttons have plain names**, with the technical term in brackets where it helps, such as
  "Repair system files (SFC)".
- **Button colours mean one thing each.** Blue is the main button of a group, gray shows
  information or does a small safe job, red deletes, resets, stops or disconnects. "Repair
  Windows image (DISM)" and "Update all apps" are now blue. They still ask first.
- Scrollbars, text boxes and drop-downs follow the dark theme.
- The live tiles on Home are now under "At a glance". The step-by-step guides are part of
  "Show all tools".

### Fixed
- `[Personal GUI]` Home counted fewer startup apps than the startup list, because it left out
  packaged (Store) apps.

## [Enterprise GUI v5.15 / Personal GUI v1.18] - 2026-12-30  (a Home page that starts from the problem)

First step of making ITMT easier for beginners. No tool was moved or removed.

### Added
- `[Enterprise GUI]` `[Personal GUI]` **Home page: "What's the problem?"** Pick a tile
  (PC is slow, No internet, It crashes, Can't print, Disk is full, Not sure; Enterprise
  also has Can't sign in). ITMT runs the matching read-only checks in the background and
  lists what it found: worst first, in plain words, each with a button for the next step.
- Those buttons open the existing page and press the button that is already there, so the
  confirmation dialogs and the action log work exactly as before.
- A check that could not run is listed as "Could not check". It never counts as fine.
- When nothing is wrong, the page suggests what to try next.

### Changed
- The Dashboard page is now called **Home**. Its tiles, guides and colour legend are below
  the new section.
- "No internet" uses Windows' own connection status. Only if that says "offline" does it
  try `1.1.1.1:443`; when online it looks up `www.microsoft.com` to test DNS.
- The Operating System tile drops the word "Microsoft", so the Windows version is readable.

### Fixed
- CPU cores are added up over all processors. A PC with two showed only the first one's.
- Problem devices without a name are listed as "Unknown device" instead of a blank.

### Tests
- Findings are a pure function in `itmt-lib.ps1`, with unit tests. The GUI smoke test runs
  every tile in both editions and takes screenshots. It now also removes the bundle it creates.

## [Enterprise GUI v5.14 / Personal GUI v1.17] - 2026-12-28  (shared modules, nothing blocks the window, GUI-tested in CI)

### Security
- `[Personal GUI]` **The leading-dash fix in v1.16 never reached Personal.** The v1.16
  notes said `Test-NetTarget` refuses `-t` in both editions. It only did in Enterprise:
  Personal carried its own older copy, which silently replaced the shared one. The copy
  is gone, and `tests/check-static.ps1` now fails when a function is defined twice.
- `[Personal GUI]` **Typographic quotes could break out of a typed path.** PowerShell
  accepts U+2018-U+201F as string delimiters, so the single-quoted paths introduced in
  v1.16 for Fix Permissions / Backup Profile were not enough. The validators refuse those
  characters and every path goes through the new `ConvertTo-PsLiteral`.
- **Scheduled collect** (`schedule-1.1`): the evidence folder under ProgramData is now
  owned by Administrators and read-only for users (it inherited "users may create files",
  and SYSTEM writes there). Registration also checks file ACLs, owners and parent folders,
  not only the script folder's own ACL.

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` **Cleanup overstated the space it freed.** Files in
  use were skipped but their size was still counted, in the GUI, the action log and the
  report. `FreedMB` is now before minus after.
- `[Enterprise GUI]` `[Personal GUI]` **A failed background read looked like success.** The
  "Read failed" status was overwritten by "Ready" at once, and an errored read could show
  as "no problem devices". Failures now stay visible and are logged.
- `[Enterprise GUI]` `[Personal GUI]` Boot Performance names the culprit's type
  (app / driver / service); the column was always blank. Memory Pressure reports a broken
  WMI instead of failing.
- `[Personal GUI]` **Power Plan can switch plans.** The panel said "use the buttons below",
  but there were none.
- `[Personal GUI]` Reports, energy and sleep-study output work when the profile path has
  an apostrophe. Disk/Memory Benchmark show their output even if another view was open.
- `[Enterprise GUI]` `[Personal GUI]` Closing the window during a task asks first and ends
  the task; a continuous ping used to keep running, hidden.

### Changed
- `[Enterprise GUI]` `[Personal GUI]` **Slow reads and actions no longer freeze the window**:
  logs, cleanup, Quick Optimize, slowness triage, hardware, crash history, updates,
  printers, service start/stop/restart, apps, report and summary, and the first dashboard load.
- `[Enterprise GUI]` `[Personal GUI]` **Elevated with a separate admin account, files go to
  the signed-in user's Desktop**, not the admin profile's. The status bar shows both
  accounts, because per-user items (User Temp, credentials, Kerberos) are the admin's.
- `[Enterprise GUI]` The action log also records Quick Optimize, Flush DNS, spooler restart,
  test page, clear jobs, the start of a cleanup, and failures.
- `[Personal GUI]` Top-bar **Stop Task** for long jobs (backup, free-space wipe, winget).
  Hardware shows the serial number.
- **Internal:** shared code now lives once, in `itmt-data.ps1` (reads and actions) and
  `itmt-ui.ps1` (WPF helpers and async engine). Personal's own reads moved to
  `itmt-per-data.ps1`. Collector `1.5`, remote collect `1.2` (pushes the new module).

### Added
- `tests/smoke-gui.ps1` (CI): starts both real GUIs from the built packages, clicks through
  the read-only buttons, runs one harmless cleanup, builds a report and a bundle, and
  uploads screenshots.
- CI: failed checks appear as annotations on the run page; PSScriptAnalyzer errors now
  fail the build. Unit tests: 140 -> 157 assertions.

## [Enterprise GUI v5.13 / Personal GUI v1.16] - 2026-12-21  (drift fixes, path-guard hardening, real Desktop, CI)

### Security
- `[Personal GUI]` **The CAREFUL-row path guards could be walked around.**
  `Test-OwnershipTarget` / `Test-BackupDestination` only checked the first path
  segment of the raw text, but Windows normalizes the path before
  takeown/icacls/robocopy see it: `C:\Users\..\Windows` reset ACLs on
  `C:\Windows`, and `D:\Backup\..` made a drive root the `/MIR` destination
  (deleting everything else on it). Both now go through `_Test-SafePathShape`:
  no empty, `.` or `..` segments, no trailing dot/space, no 8.3 aliases, no `$`
  or backtick. Also refused: the bare `Users` root, `System Volume Information`,
  `Recovery`, `Boot`, `$Recycle.Bin`.
- `[Personal GUI]` **No PowerShell expansion of typed paths.** Fix Permissions and
  Backup Profile embedded the path in a double-quoted command string, so a typed
  `$(...)` ran in the job runspace. Paths now go in as single-quoted literals,
  with the trailing `\` trimmed (PS 5.1 would otherwise pass `"D:\my dir\"` with
  an escaped closing quote).
- `[Enterprise GUI]` `Test-NetTarget` refuses a leading `-`, so a "target" like `-t` can't
  become a ping/tracert option. (Corrected: this did not reach Personal until v1.17.)

### Fixed
- `[Personal GUI]` **Pending reboot missed a computer rename.** `Get-PendingReboot`
  now compares `ActiveComputerName` vs `ComputerName`, as Enterprise has done
  for a while - the copies had drifted.
- `[Personal GUI]` **Broken WMI no longer takes down the Dashboard/report.**
  `Get-SystemSummary` gets Enterprise's per-read guards (each CIM class degrades
  to "unavailable"; no divide-by-zero on RAM %).
- `[Enterprise GUI]` `[Personal GUI]` **Output lands on the Desktop the user
  actually sees.** Every report/bundle/triage/CAB/battery path used a hard-coded
  `"$env:USERPROFILE\Desktop"`, which misses OneDrive Known Folder Move and folder
  redirection (common on Intune devices). New `Get-ItmtDesktop` in `itmt-lib.ps1`
  resolves the shell Desktop with a profile-path fallback. The collector
  (`collector-1.4`), the bundle builder and the tools follow it, so the tray's
  "Open Desktop folder" and the collector now agree.

### Changed
- `[Enterprise GUI]` `[Personal GUI]` Logs presets 0-2 (System/Application errors,
  System warnings) read via `Get-WinEvent` instead of the deprecated
  `Get-EventLog`. Same grid columns; an empty log now shows "0 entries" instead
  of erroring.

### Added
- `tests/check-static.ps1` - parses every script, enforces ASCII-only source, and
  fails when a function shared by both editions drifts (comments ignored;
  intentional differences live in `$KnownDiffs` with a reason).
- `.github/workflows/ci.yml` - Windows PowerShell 5.1 CI: renderer tests, static
  checks, both packages (zip integrity gate), PSScriptAnalyzer (report-only).
- `tests/smoke-windows.ps1` (CI) - on a real Windows host: both editions' XAML
  loads through WPF and every `& $ctl "name"` lookup resolves, the live reads run,
  and the headless collector produces a complete bundle (report, summary,
  dsregcmd, ipconfig, triage).
- `tests/check-static.ps1` also fails on a hard-coded profile Desktop path. Scoped to shipped code
  (`windows\`, `tools\`, `build\`) after the first CI run failed on the test that
  deliberately asserts `Get-ItmtDesktop`'s fallback path. CI uses `actions/checkout@v5`
  (v4 runs on the deprecated Node 20).
- `tests/run-tests.ps1`: 123 -> 140 assertions (`Get-ItmtDesktop`, the traversal /
  8.3 / trailing-dot / `$(` path cases, leading-dash net target).

### Verified
- CI on `windows-latest` (Windows PowerShell 5.1): unit tests, static checks, smoke test and
  both packages pass (run for `cc5164c`).

## [Personal GUI v1.15] - 2026-07-23  (Personal pack part 2: the guarded trio)

### Added
- `[Personal GUI]` **Three "handle with care" tools** on Optimize, under a
  dedicated red **CAREFUL** row - each prompts for its target, validates it with
  a **unit-tested lib function**, refuses unsafe input, then confirms:
  - **Fix Permissions** - `takeown /f` + `icacls /reset` on a folder you own but
    can't open (post-reinstall, external drives). `Test-OwnershipTarget` refuses
    drive roots, `C:\Windows`, Program Files, ProgramData and anything with shell
    metacharacters.
  - **Backup Profile** - `robocopy /MIR /XJ` of the user profile to a chosen
    folder. `Test-BackupDestination` refuses drive roots (where `/MIR` would be
    catastrophic), system trees, and any destination that is the profile, inside
    it, or contains it; the confirm dialog also warns when the destination isn't
    empty (existing item count).
  - **Wipe Free Space** - `cipher /w` to make already-deleted files
    unrecoverable before selling/gifting (existing files untouched).
    `ConvertTo-WipeDrive` normalizes a single drive letter or refuses.
- `[Personal GUI]` Target prompts use the inbox `Microsoft.VisualBasic.InputBox`
  (in the .NET Framework GAC on every Windows - zero-dep rule holds).

### Verified
- **123/123 tests** (95 -> 123: +28 for the three guards, incl. drive-root,
  system-tree, dest-inside-source and injection-payload cases); parse clean;
  headless XAML loads with the renumbered Optimize grid, all 3 controls resolve
  and wire; the real Personal GUI launches and stays up; the safety gate
  re-confirmed on real paths (`C:\Windows` refused, `D:\Photos` accepted, drive
  root refused, dest-inside-profile refused).

## [Personal GUI v1.14] - 2026-07-23  (Personal pack part 1: quick wins + reports)

### Added
- `[Personal GUI]` **Six inbox tools** across Health, Optimize and Repair:
  - **Benchmark Disk / Benchmark Memory** (Health) - `winsat disk` / `winsat mem`,
    the live RUN behind Performance Scores' cached read: "is my disk/RAM actually
    slow?" evidence before/after a cleanup or SSD swap.
  - **Energy Report / Sleep Study** (Health) - `powercfg /energy` (60-s trace of
    what blocks sleep / drains battery) and `powercfg /sleepstudy` (modern-standby
    drain - the "died in my bag overnight" ticket), HTML to Desktop and opened.
  - **Scheduled-Task Autoruns** (Optimize) - enabled non-Microsoft scheduled
    tasks, the persistence spot the Startup Manager can't see; read-only.
  - **Analyze Disk** (Optimize) - `defrag /A` fragmentation + SSD TRIM status
    (`fsutil`), read-only.
  - **Restart in 1 hour / Cancel Restart** (Repair) - `shutdown /r /t 3600` +
    `shutdown /a`, confirm-gated.

### Verified
- Parse clean; headless XAML (8 controls resolve + wire); live smoke of the
  read-only commands (6 non-MS autoruns enumerated, TRIM parsed "ENABLED",
  defrag/winsat/powercfg resolve); 95/95 tests unaffected.

## [Deploy: signing verified] - 2026-07-23  (M7: sign -> AllSigned -> launch, for real)

### Changed
- `[Deploy]` **`tools/sign.ps1` learned to sign what ships**: new `-Path` targets
  a packaged stage instead of the legacy repo-wide in-place default (which
  appends a signature block to every tracked `.ps1` and permanently dirties the
  dev tree - found the moment M7 tried to run it). Also new `-NoTimestamp` for
  offline labs, a dead-timestamp-server fallback (re-sign without the
  countersignature instead of aborting half-way), honest per-file status
  (`UnknownError` = "signed, not yet trusted here" shown yellow, not red), and
  a real exit code.

### Verified
- `[Deploy]` **The whole DEPLOYMENT.md chain, exercised end-to-end** with a
  self-signed cert on the laptop: 14/14 staged scripts signed + timestamped;
  public cert imported to `LocalMachine\Root` + `TrustedPublisher` -> all
  signatures flip `Valid`; under `-ExecutionPolicy AllSigned` the **signed
  collector ran end-to-end** (real bundle) and the **signed Personal GUI
  launched** (alive after 9 s); an **unsigned script was refused** and a
  **tampered signed script was refused** (nuance worth recording: PowerShell
  reports a broken hash as "not digitally signed" - the first test pass
  misread that message as a failure until the refusal was re-verified
  directly). Cert removed from all three stores afterwards - no machine state
  kept. DEPLOYMENT.md now says *verified*, with the sign-the-stage flow,
  re-zip step and the launcher/GPO Bypass nuance written down.

## [Tools: remote-collect v1.1] - 2026-07-23  (M4: remote triage)

### Added
- `[Tools]` **`-TriageOnly` on `itmt-remote-collect.ps1`** - the 10-second
  remote look (roadmap M4): same transport and posture as remote collect, but
  only the deep-triage reads. Pushes ONE file (`itmt-triage.ps1` - verified
  standalone: no lib dependency), runs `Get-FullTriageText` **in-session** and
  returns the text over the wire - no zip, no child process, and NOTHING
  written on the target (the pushed module is removed as usual). Lands as
  `ITMT_Triage_<HOST>_<stamp>.txt`; a **single target also prints the whole
  report to the console** - that is the quick-look feature. Multi-host
  fan-out, `-ThrottleLimit`, per-host containment, `-RemoteItmtPath` and the
  audit log (now recording `mode=triage`) all carry over unchanged.
- Kept as one tool on purpose: a second script would duplicate the transport,
  the target-list parsing and the security posture - the drift risk this
  session keeps paying down. The posture is untouched: Kerberos default, no
  `-Credential` anywhere in code, collect/read-only.

### Verified
- Parse clean; 10/10 checks: the exact remote-side triage branch simulated
  locally on the pushed layout (bare runspace, only itmt-triage.ps1 -> 5,956
  chars with sections), dead-host triage run contained end-to-end (banner,
  0/1, exit 2, `mode=triage` in the audit), conditional one-file module list,
  posture asserts still green, collect mode regression-checked. Live remoting
  E2E shares M3's deferral (estate answer first).

## [Enterprise GUI v5.12] + [Personal GUI v1.13] - 2026-07-23  (M6: Live Monitor + Personal auto-refresh)

### Added
- `[Enterprise GUI]` **New "Live Monitor" nav tab** (roadmap M6) - rolling
  60-second sparklines for **CPU %, RAM %, disk queue length and network
  throughput**, one sample per second, drawn as plain WPF `Polyline` (no
  charting library - zero-dep holds). Each card shows the current value, its
  recent peak and the scale (CPU/RAM fixed 0-100; disk/network auto-scale to
  the recent peak). Done-means met: a tech watches a stutter happen instead of
  reading about it afterwards.
- `[Enterprise GUI]` **Sampler architecture**: ONE long-lived background
  runspace streams a shaped sample object per second (`Get-Counter` on inbox
  English counter paths; a missing counter degrades that metric to "n/a"
  instead of killing the loop) into a `PSDataCollection`; a 700 ms UI timer
  drains new samples into 60-slot rolling buffers and redraws. **Sampling runs
  ONLY while the page is visible** - entering starts it, leaving stops it, the
  on-by-default toggle pauses it, and window close tears it down. Costs nothing
  from the other eleven tabs.
- `[Personal GUI]` **Dashboard auto-refresh parity** (the debt M5 left) - same
  ~5 s start-or-harvest poll, toggle and "updated HH:mm:ss" stamp as Enterprise
  v5.11, with one monolith twist: there is no separate data file a runspace
  could dot-source, so the poll runner is built at startup by **serializing the
  live read functions** (`Test-IsAdmin` + the four reads + the snapshot) into
  the runspace - same code as the nav-click path, nothing to drift.

### Verified
- Parse clean (4 files); 95/95 tests; 10/10 M6 checks: the EXACT sampler
  runner streamed 3 live samples in a runspace (cpu/ram/diskQ/net all sane) and
  stopped cleanly, all 14 Monitor controls + both Personal auto-refresh
  controls resolve headlessly with toggles defaulting ON, and the Personal
  injected runner returned a live snapshot in a bare runspace. Offscreen render
  of the Monitor page with synthetic data: four cards lay out, the disk-queue
  spike scenario reads clearly, nav glyph renders (not a missing-glyph box).

## [Enterprise GUI v5.11] - 2026-07-23  (M5: dashboard auto-refresh)

### Added
- `[Enterprise GUI]` **The Dashboard tiles now refresh themselves** (roadmap M5):
  a background poll re-reads RAM / disk / battery / uptime / pending-reboot
  every ~5 s while the Dashboard page is visible, with an on-by-default
  **Auto-refresh toggle** and an **"updated HH:mm:ss"** stamp as the heartbeat.
  New `Get-DashboardSnapshot` in ent-data gathers one dashboard's worth of data
  in a single call (runspace-safe).
- `[Enterprise GUI]` **Poll architecture**: a dedicated slot, deliberately
  SEPARATE from `Invoke-AsyncRead`'s global one-read-at-a-time guard - the
  background poll never blocks (or is blocked by) a user-triggered read. One
  2.5 s `DispatcherTimer` tick either starts a poll or harvests the finished
  one (start-or-harvest), so a slow WMI day skips ticks instead of stacking
  runspaces. Paused when the page is hidden or the toggle is off; silent (no
  status-bar churn). `Refresh-Dashboard` and the poll share ONE renderer
  (`Update-DashboardTiles`), so the two paths cannot drift; `Update-SideDot`
  takes the poll's snapshot instead of double-reading pending-reboot.
- *(Personal deferred on purpose: the monolith has no separate data file a
  poll runspace can dot-source - its parity rides the M6 monitor work.)*

### Verified
- Parse clean (3 files); 95/95 tests; 13/13 M5 checks (snapshot standalone with
  sane values, headless XAML - toggle resolves + defaults ON + stamp present,
  wiring asserts - gate condition, own slot, shared renderer, silent tick);
  the poll's exact BeginInvoke contract exercised end-to-end (runspace runner
  -> harvest -> snapshot fields); offscreen render of the new toggle row
  (toggle left, stamp right, guides intact).

## [Tools: remote-collect v1.0] - 2026-07-23  (M3: fan-out collect over PS Remoting)

### Added
- `[Tools]` **`tools/itmt-remote-collect.ps1`** (`remote-collect-1.0`) - the
  technician-side fan-out: run from your own machine against one or more
  hostnames (`-ComputerName a,b` and/or `-ComputerList file` with `#`-comments,
  case-insensitive dedupe). Five phases with per-host error containment (one
  dead host never sinks the fleet): **connect** (`New-PSSession`), **push** (the
  four collector files into the target's TEMP via `Copy-Item -ToSession`;
  `-RemoteItmtPath` uses a pre-deployed install instead), **collect** (ONE
  `Invoke-Command` across all healthy sessions with `-ThrottleLimit` - real
  concurrency for the slow ~60 s part; each host derives its paths from the
  shared stamp so no per-host arguments), **fetch** (`Copy-Item -FromSession` ->
  Desktop as `ITMT_Bundle_<HOST>_<remote-stamp>.zip`), **cleanup** (remote temp
  removed - no trace left on targets). Per-host summary; exit 0/1/2 =
  all/partial/none.
- `[Tools]` **Security posture enforced by construction**: current-context
  **Kerberos only** by default; there is NO `-Credential` parameter and no
  credential storage of any kind (asserted by tests against the code);
  **collect-only** - no repair surface exists in the script; every run
  audit-logged to `%LOCALAPPDATA%\ITMT\itmt-remote-collect.log` (who, when,
  targets, per-host result, tally). `-LabAuthNegotiate` (loud warning) exists
  solely for workgroup home labs (TrustedHosts/NTLM) - never the estate default.

### Known gap (deliberate)
- Live remoting round-trip not yet exercised: WinRM is disabled on both lab
  Windows machines, and enabling it is a system-config decision, not a build
  step. The M3 estate question stands: hybrid/domain-joined fleets work with
  Kerberos out of the box; pure Entra-joined estates may need SSH remoting or
  platform-team config - ask before assuming.

### Verified
- Parse clean; 18/18 checks: target-list merge/dedupe/comments, zip-rename
  stamp+host mapping (incl. fallback), no-targets usage exit 2, dead-host run
  end-to-end (module resolution -> connect FAILED contained -> 0/1 summary ->
  exit 2), Kerberos default + lab-switch warning, audit START/RESULT/END lines,
  and the posture asserts (no `-Credential`, no CredSSP, no repair cmdlets in
  code). Enterprise zip rebuilds at 15 entries, integrity gate green; 95/95 lib
  tests unaffected.

## [Tools: collector v1.3] - 2026-07-23  (M2: scheduled silent collect)

### Added
- `[Tools]` **`tools/itmt-collect-schedule.ps1`** (`schedule-1.0`) - opt-in machine
  task so a machine that crashed yesterday already has the evidence zip when the
  ticket arrives. Registers `\ITMT\Scheduled Collect` (SYSTEM) from generated
  task XML: **weekly** CalendarTrigger (default Monday 09:00, `-DayOfWeek`/`-Time`)
  plus an **on-crash EventTrigger** (Kernel-Power event 41 with a 2-minute settle
  delay; `-NoCrashTrigger` to skip). The task runs the script's own
  `-RunScheduledCollect` mode: child-process collector into
  `%ProgramData%\ITMT\Collect` (`-OutDir`), then **keep-last-N pruning**
  (`-Keep`, default 5) and a one-line run log (capped). **Local-only by design**:
  pre-staged evidence, not telemetry - nothing uploads, zips sit until a human
  attaches one. `-Status` (no admin) shows task state, next run, zip inventory,
  recent runs; `-Unregister` removes the task and leaves the zips.
- `[Tools]` **SYSTEM-vs-user-writable-path gate**: registration REFUSES when the
  schedule script's or collector's directory is writable by any principal
  outside SYSTEM / Administrators / CREATOR OWNER / service SIDs
  (allowlist, SID-compared, primitive-write-bits mask) - a SYSTEM task pointing
  at a user-writable script is a privilege escalation, not a scheduling detail.
  `-AllowUserWritablePath` overrides for home-lab testing, with a warning.
  Registering is confirm-gated (typed YES; `-Force` for scripted deploys) and
  never a GUI default.

### Verified
- 23/23 unelevated checks (task-XML schema fields incl. Kernel-Power 41
  subscription + PT2M delay + SYSTEM principal + future-Monday StartBoundary;
  ACL-gate units: user TEMP false / Program Files true / repo-in-profile false;
  admin+usage gates; live `-RunScheduledCollect` with real collect, keep-2 prune
  and log line) and **16/16 elevated end-to-end**: gate refuses the
  profile-path register, override registers with warning, both triggers +
  SYSTEM principal confirmed, **task fired once and SYSTEM produced a real
  bundle in ProgramData** (result 0x0, log written), `-Status` correct,
  unregister clean, test artifacts removed. Two bugs found and fixed by that
  loop: the settings element is `MultipleInstancesPolicy` (not the CIM property
  name `MultipleInstances`), and the ACL mask must use primitive write bits
  (composite `FullControl` overlaps READ bits and flagged read-only ACEs).

## [Tools: collector v1.2] - 2026-07-23  (M1: one-button surfaces)

### Added
- `[Tools]` **The collector is now clickable by a non-technical user** - roadmap
  M1, the missing half of the one-button vision ("user clicks once, one file
  into the ticket, SD understands the device before connecting"). Three
  surfaces, all zero-dependency, pick per device:
  - **Desktop button** - `tools/install-collect-button.ps1` writes a
    `Collect PC Diagnostics.lnk` (WScript.Shell COM, per-user, no HKLM/policy
    surface; help-book icon; hidden window) pointing at the collector with
    `-Open`. Verifies its own work by reading the .lnk back before exit 0.
  - **Tray icon** - `windows/itmt-collect-tray.ps1` (tray-1.0): WinForms
    `NotifyIcon` + inbox `SystemIcons`; Collect now (menu + double-click),
    balloon on completion that names the zip and opens Explorer on click,
    Open-Desktop and Exit items; single-instance via named mutex;
    standard-user like the collector. Autostart at sign-in via the installer's
    `-StartTray` (Startup-folder .lnk, per-user).
  - **Rainmeter skin** - `tools/rainmeter/ITMT Collect/` - an ITMT-dark card
    button (whole card clickable, tooltip, `CollectorPath` variable). Optional
    sugar for estates that already run Rainmeter, not for every device;
    **never a dependency** - the shortcut/tray baseline covers every device.
- `[Build]` Enterprise zip now ships all three surfaces (installer, tray,
  `rainmeter/` folder) next to the collector.

### Verified
- Parse clean (installer, tray, collector, package.ps1); packages rebuild with
  the integrity gate green (Enterprise 13 entries incl. the skin); installer
  smoke against a scratch Desktop -> exit 0, .lnk readback shows correct
  target/args/icon/minimized; tray smoke -> alive after 4 s (message loop up),
  second instance exits 0 immediately (mutex), clean stop.

## [Enterprise GUI v5.10] + [Tools: collector v1.1] - 2026-07-23  (one bundle builder, off-thread)

### Changed
- `[Enterprise GUI]` **Handover Bundle now builds fully off-thread** - the last
  `Dispatcher.BeginInvoke` stopgap is gone. `Export-HandoverBundle` (and
  `Save-Native`) moved from the handlers file into `itmt-ent-data.ps1` and run in
  the `Invoke-AsyncRead` background runspace, so the window stays responsive
  through the whole 15-25 s build (gpresult/dsregcmd + the six triage reads).
  The runspace has no UI or script state, so everything travels as arguments:
  ticket, notes, the DIAG snapshot, cleanup stats, the action-log path, output
  dir and version (`Build-ReportData` resolves `$VERSION` dynamically, which
  finds the builder's parameter). Closes the roadmap's Phase 0 debt item, open
  since v5.5.1.
- `[Tools]` **The collector reuses the shared builder** - `itmt-collect.ps1` no
  longer carries its own near-copy of the bundle logic (report + captures +
  triage + zip). Two independent builders drifting apart is exactly how
  `itmt-triage.ps1` went missing from the release zips; now there is one
  artifact list, used by the GUI and the collector alike.

### Verified
- Parse clean (4 files); 95/95 tests; runner-contract smoke (dot-source
  lib+triage+ent-data, call by name with the positional splat exactly as
  `Invoke-AsyncRead` does) -> 10-artifact zip, ticket in summary.txt, version
  in report.html; refactored collector live end-to-end -> exit 0, 11-artifact
  zip with populated triage.txt (same artifact set as collector v1.0).

## [Build: packaging] - 2026-07-20  (shared triage module ships in every zip)

### Fixed
- `[Build]` **`itmt-triage.ps1` was missing from both release zips.** It was added
  in v5.8 as a *shared* module dot-sourced by both GUIs (Personal at load,
  Enterprise inside the `Invoke-AsyncRead` runspace), but `build/package.ps1`
  only ever copied `itmt-lib.ps1` and the `itmt-ent-*.ps1` set - so a technician
  running from the zip got a Personal GUI that errored on startup and a Triage
  tab that failed on every read. Source checkouts were unaffected, which is why
  it went unnoticed. Both editions now bundle it.

### Added
- `[Build]` **Integrity gate in `package.ps1`** - after staging, every `.ps1` the
  staged scripts load by path is checked for presence in the package; a missing
  one throws instead of producing a broken zip. Verified against a
  reconstructed pre-fix package: it flags `itmt-triage.ps1`.
- `[Build]` **`itmt-collect.ps1` now ships in the Enterprise zip** - the headless
  collector (v5.8.1) is Enterprise-only because it dot-sources
  `itmt-ent-data.ps1`, and previously had to be copied out of the repo by hand.

### Verified
- Both zips rebuilt (Enterprise 10 files, Personal 6); all packaged scripts parse
  clean; 95/95 tests; packaged `itmt-lib.ps1` + `itmt-triage.ps1` dot-source
  standalone from each stage and return live `Get-MemoryPressureText` output.

## [Enterprise GUI v5.9.1] + [Personal GUI v1.12.1] - 2026-07-15  (Services Stop/Restart go red)

### Changed
- `[Enterprise GUI]` `[Personal GUI]` **Services Stop and Restart are now red (Danger).** Stopping
  or restarting a service is disruptive - it belongs in the red tier the v5.9 legend defines, not
  blue. Both were already confirm-gated, so the "every red action confirms first" invariant holds
  (Stop/Restart now bring the confirmed-red count to twelve). **Start stays blue** - bringing a
  service up is low-risk. The Dashboard legend text was updated to match: blue no longer lists
  service Stop/Restart, and red now names "stop or restart a service". Resolves the inconsistency
  noted in the v5.9 UI docs.

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` **Services Start tooltip no longer claims "(asks for
  confirmation)"** - the Start handler starts the service immediately with no prompt (unlike
  Stop/Restart), so the tooltip was misleading. Reworded to just "Start the selected service."

### Verified
- Parse clean; **95/95 tests**; the legend harness gained reference-equality checks that
  `btnSvcStop`/`btnSvcRestart` resolve to the `Danger` style and `btnSvcStart` to `Action`, that
  the legend text tracks the recolour, and that no false Start-confirm tooltip remains -
  **17/17 per edition, 34/34 total**. Services toolbar rendered offscreen (`RenderTargetBitmap`):
  Load gray, Start blue, Stop/Restart red, both editions.

## [Enterprise GUI v5.9] + [Personal GUI v1.12] - 2026-07-15  (Dashboard: button colour legend)

### Added
- `[Enterprise GUI]` `[Personal GUI]` **"Button colours" legend on the Dashboard**, under the
  quick diagnostic guides. The three button fills have always been a safety code; nothing said
  so out loud. Now each is documented with a swatch and what clicking it does:
  - **Gray - supporting.** Read-only look-ups and low-impact helpers (Adapters, Top Processes,
    Certificates/Firewall, Flush DNS, Clear, theme). Nothing the signed-in user notices.
  - **Blue - primary action.** The main step of each group - what you came to run (Ping,
    Battery, Disk Health, SFC, Collect Full Diagnostics). Mostly reads; the few that act
    (service Start / Stop / Restart) confirm first.
  - **Red - disruptive / changes your PC.** Resets, cleanup, restart, credential and ticket
    deletion, app removal. **All ten red actions are confirm-gated** (verified in the handlers).
    Enterprise's Stop / Stop Task are red but cancel immediately - stated explicitly.
  Each edition's legend names its own buttons: Personal cites Remove Selected / Component
  Cleanup / Update All Apps and omits Stop (Personal has no `Stop-LongOp`).

### Changed
- `[Enterprise GUI]` `[Personal GUI]` **New `BtnGhost` design token** (`#5B6472`) next to
  `BtnPrimary` / `BtnDanger`. The `Ghost` style hardcoded that hex; the legend swatches now bind
  the same `StaticResource` brushes the buttons do, so the legend cannot drift from reality.
  Continues the v5.3 "one source for the palette" pass.

### Verified
- Parse clean (7 modules); **95/95 tests**; new headless harness loads each edition's XAML through
  `XamlReader` and asserts the swatch brushes are reference-equal to the button brushes, the
  legend text is present on `pgDashboard`, the guides survive, and the ghost hex appears exactly
  once per file - **22/22 checks, both editions**.
- Layout confirmed by rendering `pgDashboard` offscreen (`RenderTargetBitmap`) at 700px - the
  window's MinWidth minus the nav rail, i.e. the tightest real case: swatches correct, no clipping,
  text wraps cleanly. (The workstation was locked, so a live screenshot wasn't possible.)

## [Personal GUI v1.11] - 2026-07-14  (Wi-Fi Report)

### Added
- `[Personal GUI]` **Wi-Fi Report** (Network / TOOLS) - the deep Windows WLAN
  report (`netsh wlan show wlanreport`: 3-day roam / disconnect / signal /
  session history with a timeline), copied to the Desktop and opened. Mirrors
  Enterprise's v5.5 button. Needs admin (Personal is dual-mode - unelevated
  shows the netsh error). Runs via `Invoke-LongOp`.

### Verified
- Parse clean; headless XAML (35 controls); 95/95 tests.

## [Enterprise GUI v5.8.1] - 2026-07-14  (triage in the bundle)

### Added
- `[Enterprise GUI]` `[Tools]` **Handover Bundle and the collector now include
  `triage.txt`** - the full deep-triage report (`Get-FullTriageText`: memory
  pressure, boot performance, software timeline, recurring errors, bugcheck
  detail, network config) drops into every ZIP, so L3 gets the deep reads
  without the tech running them by hand. `itmt-collect.ps1` dot-sources
  `itmt-triage.ps1` for the same. Verified live: collector emits an 11-artifact
  zip with a populated triage.txt.

## [Personal GUI v1.10] - 2026-07-14  (Triage tab + dashboard guides)

### Added
- `[Personal GUI]` **Triage tab + Dashboard quick guides** - the Enterprise
  v5.8 feature mirrored to the home edition via the shared `itmt-triage.ps1`
  (dot-sourced; the async runspace dot-sources it by absolute path so the reads
  are available off-thread through `Invoke-AsyncGrid`). Same six reads
  (Memory Pressure, Boot Performance, Crash Detail, Recurring Errors, Software
  Timeline, Network Config), **Run Full Triage** and **Save to Desktop**.
  Dashboard guides adapted for home: Slow PC, "Can't reach a website / network
  drive" (Ping/DNS/Network Config/Share Test instead of the managed SSO flow),
  and App crashing - each step naming the exact tab + button.

### Verified
- Parse clean; headless XAML (34 controls incl. the triage tab + 3 guides);
  95/95 tests; live smoke of the read + the async-runspace dot-source path.

## [Enterprise GUI v5.8] - 2026-07-14  (Triage tab + dashboard guides)

### Added
- `[Enterprise GUI]` **New `windows/itmt-triage.ps1`** - shared, pure,
  text-returning deep-diagnostic reads (dot-sourced by both editions and the
  async runspace): **Memory Pressure** (physical + commit + pagefile + hard
  faults, with a paging verdict - proof for a RAM-upgrade case), **Boot
  Performance** (Diagnostics-Performance log: boot times + the exact
  app/driver/service that slowed startup), **Software Timeline** (installs /
  removals / updates, 30 days), **Recurring Errors** (top 10 error/critical
  event IDs by count, 7 days), **Crash / Bugcheck Detail** (WER 1001 bugcheck
  codes + Kernel-Power 41 + minidump count), **Network Config** (hosts / proxy
  / DNS). `Get-FullTriageText` runs them all.
- `[Enterprise GUI]` **New Triage tab** - one self-explanatory place: grouped
  COLLECT / PERFORMANCE / STABILITY / NETWORK buttons, a **Run Full Triage**
  that prints one readable report, and **Save to Desktop** (timestamped .txt
  for the ticket). All reads run off-thread via `Invoke-AsyncRead`.
- `[Enterprise GUI]` **Dashboard quick guides** - three collapsible
  step-by-step checklists (Slow PC / Can't sign in-SSO / App crashing), each
  step naming the exact tab + button, so a tech knows where to look and what to
  collect before touching the device.

### Verified
- Parse clean (5 files); headless XAML load (15 triage + guide controls
  resolve); 95/95 tests; live smoke of all six reads on real data (memory,
  errors, software, network solid; boot-log-disabled + no-crash paths degrade
  gracefully).

## [Enterprise GUI v5.7.1] + [Personal GUI v1.9.1] - 2026-07-14  (Top Processes sort fix)

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` **Top Processes showed tiny idle svchosts
  instead of the real hogs.** Sort was CPU % only, so on an idle machine every
  row ties at 0 % and the top 30 became arbitrary small processes. Added RAM as
  the tiebreaker (CPU % desc, then RAM desc): CPU-active processes still float
  to the top, and an idle machine now lists the actual memory consumers
  (browsers, apps) instead of 10-20 MB svchosts.

## [Tools: collector v1.0] - 2026-07-14  (headless one-click evidence gatherer)

### Added
- `[Tools]` **`windows/itmt-collect.ps1`** - headless collector for end users:
  dot-sources lib + ent-data (both WPF-free), runs `Get-FullDiagnostics`,
  renders report.html + summary.txt, captures dsregcmd / gpresult / ipconfig /
  netstat / route / recent System+Application errors, rides the GUI action log
  along when present, and drops one `ITMT_Bundle_*.zip` on the Desktop
  (`-OutDir` to override; `-Open` selects it in Explorer; `-Ticket`/`-Notes`
  flow into the report). Runs as standard user on purpose - no self-elevation,
  no UAC surprise; elevated runs simply yield fuller data. Header documents the
  desktop-shortcut and Rainmeter `LeftMouseUpAction` one-click triggers.

### Verified
- Live end-to-end run: exit 0, 10-artifact zip (14 KB), ticket number and
  notes present in summary.txt, report renders.

## [Enterprise GUI v5.7] + [Personal GUI v1.9] - 2026-07-13  (Top Processes: real CPU %)

### Changed
- `[Enterprise GUI]` `[Personal GUI]` **Top Processes now takes a 3-second CPU
  sample** instead of showing `Get-Process` instants. The old CPU column was
  cumulative processor seconds since process start - meaningless for "what is
  eating the CPU right now". New read measures two points of
  `TotalProcessorTime`, divides by elapsed x cores (Task Manager math), and
  returns the top 30 by CPU % with RAM alongside. Runs off-thread (the sample
  sleeps by design): Enterprise via `Invoke-AsyncRead`
  (`Get-TopProcessSample` in ent-data), Personal via the new
  `Invoke-AsyncGrid` runner (self-contained script in a background runspace,
  object results to the grid - the monolith's counterpart to the Enterprise
  async-read engine).

### Verified
- Parse clean (4 files); headless XAML both editions; 95/95 tests; live smoke
  of the sampler (2 s window - svchost noise at 0-1%, sane values).

## [Personal GUI v1.8] - 2026-07-13  (Startup Manager: packaged apps)

### Added
- `[Personal GUI]` **Startup Manager now lists packaged-app (UWP/MSIX) startup
  tasks** - the rows Task Manager shows that Run keys never see (EarTrumpet,
  1Password, TranslucentTB, Store-installed apps...). Read from
  `HKCU\...\AppModel\SystemAppData\<package>\<task>\State`; shown as Location
  "Packaged app". Enable/Disable writes the same State values Task Manager
  writes (2 = enabled, 1 = disabled by user). Slowness Triage's enabled-startup
  count now matches Task Manager too.

### Verified
- Parse clean; headless XAML; 95/95 tests; live enumeration on RavenPC (8
  packaged tasks incl. the 4 visible in Task Manager's list, states matching).

## [Enterprise GUI v5.6.1] + [Personal GUI v1.7.1] - 2026-07-13  (GPU VRAM fix)

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` **GPU VRAM over 4 GB reported wrong** -
  `Win32_VideoController.AdapterRAM` is a uint32, so it caps at 4095 MB (an
  RTX 3090 showed "4095"). New shared read `Get-GpuInfo` takes the true size
  from the display driver's registry QWORD
  (`HardwareInformation.qwMemorySize`), matched to the controller by
  `MatchingDeviceId` prefix, with AdapterRAM as the fallback for drivers that
  don't publish it. Verified live: RTX 3090 now reports 24576 MB.

## [Personal GUI v1.7] - 2026-07-13  (maintenance actions pack)

### Added
- `[Personal GUI]` **Check App Updates / Update All Apps** (Optimize) - `winget
  upgrade` list (read-only) + confirm-gated `winget upgrade --all
  --include-unknown --accept-source-agreements`, both streamed via
  `Invoke-LongOp`. Outdated apps are the #1 home security gap. winget detected
  at click time and degraded gracefully (inbox Win11 / Store-delivered Win10;
  elevated sessions sometimes lack the per-user alias) - the zero-dependency
  promise holds.
- `[Personal GUI]` **Reset Store Cache** (Optimize) - confirm-gated
  `wsreset.exe` for a broken Microsoft Store / stuck app installs.
- `[Personal GUI]` **DISM AnalyzeStore** (Repair / CHECK) - component-store
  size + "cleanup recommended" verdict, read-only.
- `[Personal GUI]` **Component Cleanup** (Repair / REPAIR) - confirm-gated
  `DISM /StartComponentCleanup`; the only Microsoft-sanctioned WinSxS diet,
  often gigabytes on older installs. Deliberately no `/ResetBase` (it makes
  installed updates permanent).
- `[Personal GUI]` **Memory Diagnostic** (Repair / CHECK) - opens `mdsched`
  (its own dialog schedules the RAM test at next restart); pairs with Crash
  History for random freezes / BSODs.

### Verified
- Parse clean; headless XAML (20 v1.5-v1.7 controls resolve); 95/95 tests;
  winget presence detection smoke-run.

## [Personal GUI v1.6] - 2026-07-13  (home health-check pack)

### Added
Four read-only diagnostics from the 2026-07-13 backlog refresh (mined from
learn.microsoft.com beyond the commands A-Z page):

- `[Personal GUI]` **Disk Wear** (Health / DIAGNOSE) - reliability counters per
  physical disk (`Get-PhysicalDisk | Get-StorageReliabilityCounter`): SSD wear %,
  temperature, power-on hours, read/write error totals. Needs admin; disks that
  report blanks render 'n/a'.
- `[Personal GUI]` **Firewall** (Health / DIAGNOSE) - per-profile pill card
  (`Get-NetFirewallProfile`): Domain / Private / Public On (ok) / OFF (crit) -
  catches the "optimizer turned my firewall off" special.
- `[Personal GUI]` **Battery Report** (Health / DIAGNOSE) - one-click
  `powercfg /batteryreport` HTML to the Desktop, opened in the browser; skips
  cleanly on desktops/VMs.
- `[Personal GUI]` **Recent Updates** (Health / SYSTEM) - installed Windows
  updates (`Get-HotFix`) newest-first in the grid - "it broke after an update"
  correlation; pairs with Logs > Events Around.

### Verified
- Parse clean; headless XAML (14 new v1.5+v1.6 controls resolve); 95/95 tests;
  live smoke: hotfix count, firewall profiles, disk enumeration (blank counters
  unelevated render as designed).

## [Personal GUI v1.5] - 2026-07-13  (Enterprise parity pass)

### Added
The seven Enterprise v5.4-v5.6 diagnostics that make sense at home, ported from
`itmt-ent-data.ps1` (copies in the monolith, marked for sync):

- `[Personal GUI]` **Antivirus Status** (Health / DIAGNOSE) - Defender posture pill
  card: real-time + tamper protection, signature age (`sigAge` thresholds), last
  quick scan, engine; third-party AV listed via SecurityCenter2 fallback.
- `[Personal GUI]` **Performance Scores** (Health / DIAGNOSE) - cached WinSAT
  scores card with `winsat` thresholds; "is it slow, or just old?" in one click.
- `[Personal GUI]` **Drivers** (Health / SYSTEM) - driver inventory
  (`driverquery /v`, CSV-parsed to an aligned table) streamed off-thread into the
  console pane via `Invoke-LongOp`.
- `[Personal GUI]` **Mapped Drives** (Network / INSPECT) - `Get-SmbMapping` with
  live status.
- `[Personal GUI]` **Share Test** (Network / TEST + UNC box) - the 3-step UNC
  reachability ladder (DNS, SMB 445, share access) as a background op - a dead
  NAS never freezes the window. UNC validated by the lib's `Test-UncPath`.
- `[Personal GUI]` **Time Sync** (Network / TOOLS) - `w32tm /query /status`.
- `[Personal GUI]` **Events Around** (Logs + Around box) - System + Application
  events +/- 5 min around a typed time (`ConvertTo-AroundTime` from the lib),
  loaded into the same grid so the live filter and row tooltips just work.
- `[Personal GUI]` **Dirty Bit Check** (Repair / CHECK) - `fsutil dirty query` +
  BootExecute verdict (same chkntfs-free approach as Enterprise v5.5).

Kept Enterprise-only on purpose: Domain Trust, MDM Diag CAB, Kerberos/credential
purge - managed-estate features.

### Verified
- Parse clean; XAML loads headless with all 10 new controls resolving; 95/95 tests.

## [Enterprise GUI v5.6] - 2026-07-12  (hardware-class scores)

### Added
- `[Enterprise GUI]` **Performance Scores** (System Health / HARDWARE) - the cached
  WinSAT assessment (`Win32_WinSAT` via CIM, 1.0-9.9) as a pill card: base + CPU /
  memory / graphics / disk, assessment validity, and the stored-assessment date from
  the DataStore XML. **Reads the stored scores - benchmarks nothing.** New `winsat`
  thresholds in `Get-MetricLevel` (<4 crit "ancient", <6 warn "aging/HDD-class",
  else ok) answer the unspoken slow-ticket question: is this machine just old?
  A disk score in the 5s outs a mechanical drive at a glance.
- `[Enterprise GUI]` **Slowness Triage: "Hardware class (WinSAT)" INFO row** - base +
  component scores inline in the triage output, with a "mechanical/slow disk - set
  expectations" note when the disk score is under 6. Context, not remediation, so it
  reads as INFO. Skipped cleanly when no valid assessment is stored.

### Verified
- Parse clean; **95/95 tests** (3 new winsat threshold assertions); XAML loads with the
  new control resolving; `Get-PerfScores` + the triage row smoke-run live on real data.

## [Enterprise GUI v5.5.1] - 2026-07-11  (Handover Bundle scope fix)

### Fixed
- `[Enterprise GUI]` **Handover Bundle: deferred-scriptblock scope hole.** The bundle's
  `Dispatcher.BeginInvoke([action]{...})` body referenced the click handler's locals,
  but PS scriptblocks are not lexical closures - by the time the dispatcher ran the
  action, the handler's scope was gone. Consequences: the button was never re-enabled
  (`$btn` resolved to null -> "property 'IsEnabled' cannot be found", seen live), and
  worse, a typed **Ticket # and Notes were silently dropped** from the bundle
  (`$ticket`/`$notes` resolved to null). The deferred block now reads the button and
  both text boxes fresh via the script-scope `$ctl` - no captured locals at all.
  (An off-thread rewrite of the bundle stays on the roadmap.)

## [Enterprise GUI v5.5] - 2026-07-11  (Tier 2 backlog: backup health, Wi-Fi report, restart)

The last three Windows-commands backlog items - the Enterprise candidates list is now
fully shipped (Tier 1 was emptied in v5.4).

### Added
- `[Enterprise GUI]` **VSS Writers** (System Health / STABILITY) - writer health grid
  (name, state, last error) parsed from `vssadmin list writers` by the new pure,
  unit-tested `ConvertFrom-VssWriters` in the lib (VSS writers have no WMI equivalent).
  Falls back to the raw text when parsing yields nothing (localized Windows). Async -
  the standard first check when backup agents fail.
- `[Enterprise GUI]` **Shadow Copies** (STABILITY) - existing shadow copies via
  `Win32_ShadowCopy` (localization-proof), newest first. Async.
- `[Enterprise GUI]` **Wi-Fi Report** (Network / INSPECT) - `netsh wlan show wlanreport`
  deep WLAN report (roams, disconnects, signal history), copied to the Desktop and
  opened in the browser. Background op.
- `[Enterprise GUI]` **Restart Device** (Device & Compliance / COMPLIANCE, next to
  Pending Reboot Check) - confirm-gated `shutdown /r /t 60` with the Windows countdown
  warning, Danger-styled; **Cancel Restart** (`shutdown /a`) as the escape hatch.
  Closes the loop when the fix is a reboot. Both action-logged.

### Fixed
- `[Enterprise GUI]` **Dirty Bit Check no longer shells `chkntfs.exe`** (shipped in
  v5.4, failed live): on the dev machine Windows refuses to even *launch* chkntfs from
  PowerShell or cmd - `CreateProcess` returns "Access is denied" elevated or not,
  despite stock ACLs, an `asInvoker` manifest and no IFEO/mitigation entry (Smart App
  Control in evaluation mode is the remaining suspect). The button now reads the same
  facts from primary sources: `fsutil dirty query` (launches fine) plus the Session
  Manager `BootExecute` value for a scheduled boot-time check, with a clear verdict line.

### Verified
- Parse clean; XAML loads headlessly (all 5 new controls resolve); **92/92 tests** (6
  new parser assertions against sample vssadmin output incl. a Failed writer);
  VSS/shadow reads smoke-run headless (an unelevated run exercises the raw-text
  fallback gracefully); Get-DirtyBitStatus smoke-run (fsutil launches, BootExecute
  read + verdict correct). Restart/abort reviewed, deliberately not fired.

## [Enterprise GUI v5.4] - 2026-07-11  (SD ticket killers)

Ten additions, one theme: close the loop on the checks that already exist. Six new
first-line diagnostics plus the four Tier-1 items from the Windows-commands backlog.
Enterprise only; Personal parity candidates go back on the backlog.

### Added
- `[Enterprise GUI]` **Domain Trust** (Device & Compliance / IDENTITY) - machine-account
  secure channel via `Test-ComputerSecureChannel` (read-only): the "trust relationship
  failed" check. Not-joined (workgroup / AAD-only) devices report n/a instead of erroring.
- `[Enterprise GUI]` **Time Sync** (AUTH) - `w32tm /query /status`; clock skew silently
  breaks Kerberos/SSO. Sits next to the klist view.
- `[Enterprise GUI]` **Defender Status** (COMPLIANCE) - AV / real-time / tamper
  protection, signature age (new `sigAge` thresholds in `Get-MetricLevel`: warn >3d,
  crit >7d) and last quick scan as a pill card; third-party AV is detected via
  SecurityCenter2 instead of erroring.
- `[Enterprise GUI]` **MDM Diag (CAB)** (COMPLIANCE) - `mdmdiagnosticstool` CAB to the
  Desktop (background op) - the artifact the Intune team asks for on escalations.
- `[Enterprise GUI]` **Events Around Time** (Logs) - System + Application events within
  +/- 5 minutes of a typed time (`HH:mm` = today, or a full date-time; parsed by the new
  `ConvertTo-AroundTime` in the lib) - the "it broke at 14:02" correlation. Feeds the
  same grid, live filter and row tooltips as the presets.
- `[Enterprise GUI]` **Mapped Drives + Share Test** (Network) - `Get-SmbMapping` status
  view, plus a UNC reachability ladder (DNS -> SMB TCP 445 -> access as this user;
  async - dead servers hang). New validated UNC box (`Test-UncPath` in the lib).
- `[Enterprise GUI]` **Drivers** (System Health / HARDWARE) - `driverquery /v` inventory
  grid (type, state, link date); companion to Problem Devices. Async.
- `[Enterprise GUI]` **Dirty Bit Check** (Repair / CHECK) - `chkntfs`: is the volume
  flagged dirty / is a chkdsk already scheduled at boot? Pairs with chkdsk (scan).
- `[Enterprise GUI]` **Purge Tickets** (AUTH, confirm-gated, Danger) - `klist purge`:
  the fix for the stale tickets the v4.14 view surfaces.
- `[Enterprise GUI]` **Delete Credential** (AUTH, confirm-gated, Danger) - `cmdkey
  /delete` of a typed target (validated by the new `Test-CredTarget`; passed as a single
  argv element, no shell) - removes the stale saved credential that breaks mapped
  drives / SSO, then re-lists the store.
- Device & Compliance toolbar grew a fourth category row: COMPLIANCE / POLICY /
  IDENTITY / **AUTH** (Kerberos + credentials + time).

### Verified
- All `.ps1` parse; XAML loads headlessly with every new control resolving; **86/86
  tests** (18 new: UNC / cred-target / around-time validators + sigAge thresholds);
  read-only data functions smoke-run headless on this machine (not-joined trust path,
  Defender, time sync, mapped drives, events window, driver inventory, share-test
  ladder). State-changing buttons (purge / delete / CAB) are confirm-gated and
  action-logged.

## [Enterprise GUI v5.3] / [Personal GUI v1.4] - 2026-07-11  (UI & color-consistency pass)

Full appearance/color audit of both WPF GUIs - color semantics traced from code, checked
against WinUI severity conventions (Success/Caution/Critical/Neutral) and WCAG contrast -
then applied as one pass across both editions.

### Changed
- **Toolbars categorized into labeled rows** on the button-heavy tabs (both editions):
  a muted caption column groups each tab's buttons by function instead of one mixed
  wrap of 8-16 buttons. Network: TARGET / TEST / INSPECT / FIX (Personal: TOOLS);
  System Health: HARDWARE / STABILITY / SOFTWARE / PERIPHERALS / FILTER (Personal:
  DIAGNOSE / SYSTEM / FILTER); Device & Compliance: COMPLIANCE / POLICY / IDENTITY;
  System Repair: CHECK / REPAIR / RESET (rows align with the safety model - CHECK is
  read-only, RESET needs a reboot); Report: TICKET / VERIFY. Small single-purpose
  toolbars (Services, Printers, Logs, Cleanup, Optimize) stay one row. No handler or
  x:Name changes - pure layout.
- **One palette, one home.** `$script:THEMES` (dark + light), `Get-PillColors` and
  `Get-LevelColor` moved from each GUI into `itmt-lib.ps1` - one unit-tested source for
  both editions. Deleted the per-edition duplicates (incl. Personal's duplicate
  `Get-MetricLevel`), the dead `$script:THEME` hash and `CardHeader` keys, the never-
  referenced XAML `Accent2`/`Crit` brushes and the unused `H1` style.
- **Light-theme status colors darkened for WCAG.** Pill foregrounds ok/warn/muted
  `#2D9D78/#B7791F/#6B7280` -> `#1B7A56/#8F5E13/#5F6774` (all >=4.5:1 on their pill
  tints); progress bars are now theme-aware via `BarOk/BarWarn/BarCrit` tokens (light
  bars `#1B7A56/#A66E0A/#C0392B`, >=3:1 on the light track). Dark theme unchanged.
- **Button fills darkened so 13px white text passes 4.5:1**: Action `#4F8EF7` ->
  `BtnPrimary #3565D6` (5.3:1); Danger `#D45B53` -> `BtnDanger #C0392B` (5.4:1). Chrome
  accents (logo, active-nav highlight) stay `#4F8EF7`, and "danger action" is now a
  separate token from "critical status". Sidebar section labels `#5A6172` -> `#7A8296`.
- **Consoles tokenized** (`ConsoleBg #0B0F19` / `ConsoleFg #E0E7FF`): every output box
  shares one deliberate terminal-dark look in both themes. Previously three arbitrary
  per-tab tints (mint/periwinkle/cream) - Cleanup's cream text read like a warning.
- `[Enterprise GUI]` **BitLocker renders as KV cards with status pills** (Protection
  Off/Suspended = crit, encrypting <100% = warn) instead of an uncolored grid - an
  unprotected volume is now as loud as Secure Boot Off.
- **Sidebar dot is a real health beacon**: green = all clear, amber = reboot pending,
  refreshed with the dashboard (tooltip says why). It was unconditionally green.
- `[Enterprise GUI]` **Repair banner demoted to muted informational text** - it is
  constant ("always admin" since v5.2), so it no longer wears the ok-green status
  color. Personal keeps its conditional green/red line, now via theme tokens.
- Spooler status line (both) and Personal's repair banner use theme pill tokens instead
  of hardcoded hexes (the old `#C0392B` was the light-theme red - 3.5:1 in dark mode).

### Fixed
- **Triage and Dashboard RAM thresholds unified**: Slowness Triage said FAIL >85% while
  the Dashboard bar said crit >=90%; triage now maps `Get-MetricLevel 'ram'` (70/90).
  The triage disk check's free-GB axis is kept deliberately and documented in-code.
- **Report tab stretches with the window** (both editions): the output box was a fixed
  280px inside a StackPanel; the page is now a Grid with a `*` row like every other tab.

### Removed
- Dead Row-0 definitions in every page grid (leftover title rows). Services/Logs (and
  Personal Apps) toolbars are WrapPanels like the other tabs; network input margins
  normalized to the 8px gutter; type ramp documented in the token block (10 -> 10.5,
  11.5 -> 12); stale "startup list" mention dropped from the Enterprise Refresh tooltip.

### Verified
- All 6 `.ps1` parse clean; **68/68 tests** (8 new palette assertions); both editions'
  XAML loads headlessly (11/11 pages each; new tokens resolve; dead tokens gone); live
  UIA smoke of the Personal GUI - nav, Repair banner, Report layout, spooler line, and
  a dark -> light -> dark theme toggle (exercises the lib palette + dot refresh at
  runtime) with no error dialog. Enterprise's UAC launch still needs one interactive run.
- Contrast measured (WCAG 1.4.3): every status text/pill pair >=4.5:1 in both themes,
  bars >=3:1. One deliberate divergence, documented in the palette legend: pending
  reboot stays crit-red (Windows Update shows amber) because it is the #1 SD remediation.

## [Enterprise GUI v5.0] - 2026-07-10  (Windows-only; managed-device scope tightening)

Pre-v5 end-to-end review gate. Target environment locked to **Windows Enterprise on
Intune/Autopilot-managed devices**.

### Removed
- `[Enterprise GUI]` **Startup Manager removed.** The Optimize tab's enable/disable startup
  manager wrote `StartupApproved` registry flags - the app's only registry write - and
  contradicted the standing "no startup-program management on managed devices" constraint and
  the feature matrix. Removed the UI, the three handlers, and the `Set-StartupItemState` write.
  Slowness Triage keeps its **read-only** enabled-startup count. (Startup management stays in
  the Personal edition.)
- `[Linux]` **Linux bash CLIs retired.** `linux/itmt-personal.sh` and `linux/itmt-enterprise.sh`
  deleted. They were non-functional on `main` (a menu-dispatch bug captured the rendered menu
  instead of the selection, so nothing dispatched) and out of scope for a Windows-Enterprise
  product. ITMT is now Windows-GUI-only.

### Fixed
- `[Enterprise GUI]` **Long-op errors no longer silently swallowed.** `Invoke-LongOp` caught the
  background command's terminating error with an empty `catch {}` and never surfaced the
  runspace error stream, so a failed netsh/gpupdate/pathping showed a bare "complete". It now
  drains `$ps.Streams.Error` and the `EndInvoke` exception into the output box.
- `[Enterprise GUI]` **Cleanup paths use `$env:SystemRoot`** instead of a hardcoded `C:\Windows`
  (8 sites in Disk Cleanup + Quick Optimize), matching the `slmgr` call's existing convention.

### Verified
- All `.ps1` parse clean; 60/60 tests; XAML loads via XamlReader; preview-report renders; live
  UIA click-through of every read-only control across all tabs (action log confirms handlers
  ran). Signing (`sign.ps1`) covers the dot-sourced `itmt-ent-*` modules so AllSigned holds;
  `package.ps1` bundles them. No inline `Add-Type -TypeDefinition` (CLM claim holds). No Defender
  config writes; BitLocker read-only; every destructive op confirm-gated.

## [Enterprise GUI v5.2] - 2026-07-10  (administrator-only)

### Changed
- `[Enterprise GUI]` **Enterprise now runs administrator-only.** It self-elevates at launch (UAC)
  and refuses to run in a standard-user session - if the user cancels UAC or policy blocks
  elevation, it shows an "administrator required" message and exits. There is no read-only mode.
  The gate sits before the window is built, so a non-admin session never flashes a window.
  Rationale: Enterprise is an IT/technician tool; this enforces that operating policy. (It does
  not grant OS privilege - Windows already blocks unelevated privileged actions - and standard-user
  mode never allowed privilege escalation. The real access control is scoping the Intune app
  assignment to your IT/technician group.) **Personal stays dual-mode** with its Run-as-Admin button.
- `[Enterprise GUI]` Removed the now-dead standard-user UI: the header **Run as Admin** button, the
  "Standard user" status label, and the Repair-tab "NOT running as Administrator" red banner (the
  app is always elevated). The graceful `Test-IsAdmin` fallbacks inside individual reads (BitLocker,
  battery powercfg) are kept as harmless defensive code.

### Verified
- All Enterprise `.ps1` parse clean; 60/60 tests; XamlReader load (btnElevate removal is clean);
  no dangling `btnElevate` references in the Enterprise files. The elevated happy-path is unchanged
  from prior elevated launches. (Full UAC-elevation flow is confirmed by launching once
  interactively - the automation harness can't accept a UAC prompt.)

## [Enterprise GUI v5.1] - 2026-07-10  (Collect Full Diagnostics off-thread)

### Changed
- `[Enterprise GUI]` **Collect Full Diagnostics now runs off the UI thread.** The event-log-heavy
  collection previously ran via `Dispatcher.BeginInvoke(Background)` - a stopgap that still
  executed on the UI thread, freezing the window ~6s. It now runs in a background runspace via
  the v4.11 `Invoke-AsyncRead` pattern (dot-sources lib+data, calls the read by name - CLM-safe),
  and the result is marshalled back to a UI-thread callback that stores it in `$script:DIAG`.
  The window stays fully responsive during collection.
- `[Enterprise GUI]` **`Collect-FullDiagnostics` -> `Get-FullDiagnostics`**: the collector is now
  a pure function that *returns* the ordered diagnostics dict instead of side-effecting
  `$script:DIAG` (required so a background runspace's result can cross back to the caller;
  also fits the "data.ps1 is pure reads" rule). Only the Collect handler assigns `$script:DIAG`,
  on the UI thread.

### Verified
- Parse clean; 60/60 tests; XamlReader load; live: clicked Collect and confirmed completion with
  the full summary marshalled back (Azure AD / reboot / BitLocker / update failures / problem
  devices / crashes), with the process **responding throughout the ~11s collection** (previously
  the window froze). No stale `Collect-FullDiagnostics` references remain.
- Note: the Report-tab **Handover Bundle** still uses the Dispatcher-deferral stopgap (it produces
  a file via handler-scope helpers rather than returning an object) - a separate follow-up.

## [Personal GUI v1.3] - 2026-07-10  (port of the v4.13/v4.14 Enterprise polish)

Brings the Personal GUI up to the Enterprise polish level. Personal-inapplicable items
(Reliability Monitor move, Quick Assist/msra removal, klist/cmdkey/quser) were skipped -
Personal never had them and targets unmanaged home devices.

### Added
- `[Personal GUI]` **Hover tooltips on every control** (72 buttons + the target/port inputs)
  and the **themed ToolTip style** (dark/light card via DynamicResource, rounded, wraps at
  340px; 400ms delay / 20s duration). Ported from Enterprise v4.13.
- `[Personal GUI]` **Network depth**: **Pathping** (per-hop latency + loss), **Port Test**
  (`Test-NetConnection` on a validated target + new **Port** box, uses the lib's
  `ConvertTo-PortNumber`), **ARP** (`arp -a`) and **Routes** (`route print`). Ported from v4.14.
- `[Personal GUI]` **chkdsk (read-only scan)** added to System Repair via the repair map.

### Changed
- `[Personal GUI]` **Reset TCP/IP + Reset Winsock restyled Ghost -> Danger** (destructive-look
  consistency with the DISM/cleanup buttons).

### Fixed
- `[Personal GUI]` **`Invoke-LongOp` no longer swallows background-command errors** (same fix as
  Enterprise v5.0): drains `$ps.Streams.Error` + the `EndInvoke` exception into the output box.

### Verified
- Parse clean; XamlReader load; 72/72 buttons carry a ToolTip; ASCII-only source; live UIA
  click-through of the new ARP / Routes / Port Test controls (netOut confirms output);
  `ConvertTo-PortNumber` resolves via the shared lib. (Personal has no headless renderer tests
  of its own; the 60-assertion suite covers the shared `itmt-lib.ps1` both editions use.)

## [Enterprise GUI v4.14] - 2026-07-09  (network + identity depth)

### Added
- `[Enterprise GUI]` **Network: Pathping, Port Test, ARP, Routes.** Pathping gives per-hop
  latency *and packet loss* (the missing tool for intermittent-drop tickets; async,
  cancellable). Port Test checks single-port TCP reachability via `Test-NetConnection`
  with a new **Port** input box; ARP (`arp -a`) and Routes (`route print`) are instant
  info reads. Closes the feature-matrix rows that claimed arp/route/port scan.
- `[Enterprise GUI]` **Device & Compliance: Kerberos Tickets, Stored Credentials,
  Logged-on Users.** `klist` (first check for GPO/auth/trust tickets), `cmdkey /list`
  (target names only - stale entries break mapped drives and SSO), and `quser`
  (console + RDP sessions). All read-only, standard-user, action-logged.
- `[Enterprise GUI]` `ConvertTo-PortNumber` validated helper in `itmt-lib.ps1`
  (1-65535, empty defaults to 443, `$null` on bad input - same contract as
  `ConvertTo-PingCount`). Tests 51 -> 60 assertions.

### Security
- Port Test command is built only from a `Test-NetTarget`-validated target and a
  validated integer port - no free text reaches the command string.

## [Enterprise GUI v4.13] - 2026-07-09  (hover tooltips everywhere; tab tidy-up)

### Changed
- `[Enterprise GUI]` **Reliability Monitor moved to System Health.** The perfmon /rel launcher
  lived on the Network tab (v4.4) but is a system-stability tool; it now sits next to the
  in-app Reliability records button where it belongs. Handler unchanged (wired by name).
- `[Enterprise GUI]` **Reset TCP/IP and Reset Winsock now use the Danger style.** Both are
  destructive, reboot-requiring ops but wore the neutral Ghost grey; red now signals risk
  consistently with DISM RestoreHealth / Clear Stuck Jobs / Clean Selected.
- `[Enterprise GUI]` **Top-bar Refresh tooltip corrected** - the handler is context-aware
  (dashboard cards, services, printers, startup list), not dashboard-only as the tooltip said.

### Fixed
- `[Enterprise GUI]` **chkdsk added to System Repair** (read-only scan of the system drive,
  async via the repair map, cancellable). The feature matrix always listed chkdsk under Repair,
  but no edition actually had it - Enterprise now does.

### Removed
- `[Enterprise GUI]` **Quick Assist and Remote Assistance launchers dropped** from the Report
  tab. Both are one-keystroke OS tools (quickassist.exe / msra.exe) and added little over
  launching them directly; removed to keep the Report tab focused on evidence workflow.
  Documented in the vault should they return.

### Added
- `[Enterprise GUI]` **Every button now has a hover tooltip** describing what the action does,
  whether it needs admin, how long it takes, and whether a confirmation is asked (84/84 buttons;
  previously 13). Sidebar nav buttons describe their tab's contents.
- `[Enterprise GUI]` **Themed tooltip style**: tooltips render as the app's dark/light card
  (CardBg/CardBorder tokens via DynamicResource, rounded corners, text wrapped at 340px)
  instead of the default Windows look. The style is implicit, so the v4.3 grid full-text
  tooltips pick it up too. Hover delay 400ms, show duration 20s (set on the Nav/Action
  button styles).

### Verified
- XAML loads via XamlReader (real WPF parse); 84/84 buttons carry a ToolTip; source stays
  ASCII-only; 51/51 tests pass; GUI launches and closes clean.

## [Enterprise GUI v4.12] / [Personal GUI v1.2] - 2026-07-08  (readable SFC/DISM output)

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` **SFC output no longer garbled.** `sfc.exe` emits UTF-16;
  decoding it with the console's OEM encoding rendered every character spaced out
  (`V e r i f i c a t i o n ...`) with runs of blank lines. The SFC repair command now switches
  `[Console]::OutputEncoding` to Unicode for the duration of the run (restored in `finally`,
  including on Stop).
- `[Enterprise GUI]` `[Personal GUI]` **Progress lines update in place.** New `Add-JobLine`
  renderer in `Invoke-LongOp`/`Stop-LongOp`: consecutive output lines that differ only in
  numbers/bar-fill and contain a percentage (sfc `Verification 12% complete.`, DISM
  `[=== 10.0% ===]`) overwrite the previous line instead of stacking hundreds of copies;
  runs of blank lines collapse to one. Non-progress output is untouched (verified: ping's
  `(0% loss)` stats line survives).

### Verified
- Headless harness (function extracted via AST from the shipping script, real WPF TextBox):
  simulated sfc + DISM stream collapses to single updating lines, results preserved - 6/6 checks.
- Encoding wrapper exercised through a background runspace exactly like the GUI runs it
  (unelevated `sfc` message renders clean; console encoding restored after). 3/3 parse-clean,
  51/51 tests.

## [Enterprise GUI v4.11] - 2026-07-03  (off-thread reads - Iter 5, architectural)

### Changed
- `[Enterprise GUI]` **`Invoke-AsyncRead`** - a new helper runs an object-returning data read in a
  background runspace (self-contained: dot-sources lib + data module, calls the read by name -
  CLM-safe, no closures crossing runspaces) and marshals the result back to a UI-thread callback
  that builds the grid/cards. The triggering button is disabled while it runs; one read at a time.
- `[Enterprise GUI]` The genuinely-blocking reads now run off-thread, so the window never freezes:
  **Printers / Print Queue** (were the worst - a mapped offline network printer could hang ~30s),
  **Battery** (powercfg /batteryreport fallback), **Disk Health (SMART)**, **Reliability records**,
  **Installed Software** (extracted to `Get-InstalledSoftware`). Fast reads (GPU, processes, problem
  devices, camera/audio/displays, enrollment) stay synchronous - they don't freeze meaningfully.

### Verified
- Live: Disk Health (async grid - Micron SSD Healthy), Battery (async KV cards built in callback -
  91% charge, 69.7% health). Button disable/"Loading"/re-enable/"Ready" cycle works; PSCustomObjects
  survive the runspace round-trip and bind in the DataGrid. 4/4 parse-clean, 51/51 tests.
- **Loop exit criteria met:** no unhandled exceptions as standard user (global net + per-module
  guards), no UI freezes (streaming long-ops + async reads), handover bundle works (v4.6), zero-
  dependency audit passes, README documents features + permissions + CLM limits.

## [Enterprise GUI v4.10] - 2026-07-03  (peripherals - Iter 4)

### Added (System Health; all inbox-only, standard-user)
- `[Enterprise GUI]` **Displays** - connected monitors via `WmiMonitorID` (make/model/serial/year),
  asset-friendly. Virtual/remote displays that don't report EDID are noted.
- `[Enterprise GUI]` **Audio** - `Win32_SoundDevice` list. (Which is the *default* in/out device
  needs the MMDevice COM API - not an inbox cmdlet - so this lists devices only.)
- `[Enterprise GUI]` **Camera** - PnP Camera + Image class devices.
- `[Enterprise GUI]` **USB & Dock** - present USB devices (name/class/status) plus a best-effort
  **dock heuristic** (dock-named devices + a USB/DisplayLink NIC that's up). Tightened so internal
  "GPIO Dock Mode Indicator" style drivers don't false-positive.

### Verified
- Data functions direct (1 display AUO, 2 audio, 2 cameras HP IR/HD, 10 USB); dock heuristic fixed
  after a false positive on the HP GPIO indicator. Live: USB & Dock (dock "none detected" + full
  device list). 4/4 parse-clean, 51/51 tests.

## [Enterprise GUI v4.9] - 2026-07-03  (system & identity depth - Iter 3)

### Added (all inbox-only, standard-user with graceful degrade)
- `[Enterprise GUI]` **System Health -> Hardware** now includes **Serial** (Win32_BIOS) and a
  **Security & Firmware** card: **TPM** present/ready/version (Get-Tpm), **Secure Boot**
  (Confirm-SecureBootUEFI), **active power plan** (powercfg; greedy paren match so "HP Optimized
  (recommended)" comes through whole). TPM/Secure Boot are labelled "unknown (run elevated)" when
  read as a standard user rather than shown blank.
- `[Enterprise GUI]` **System Health -> Reliability** - Reliability Monitor records
  (Win32_ReliabilityRecords) in a grid.
- `[Enterprise GUI]` **Device & Compliance**: **Group Policy** (gpresult /r, async),
  **GP Update** (gpupdate /force, confirm-gated, async), **Certificates** (expiring within 60 days
  across machine + user personal stores), **User & Groups** (identity, group memberships, local
  profiles). Enrollment card now shows **MDM last sync** (EnterpriseMgmt scheduled-task last run).
- `[Enterprise GUI]` **Logs & Events**: new **Hardware errors (WHEA)** and **Disk errors** presets.
- All new actions write to the action log.

### Verified
- Data functions tested directly (serial, power plan, TPM/Secure Boot labels, certs, reliability=60,
  user context, MDM=n/a). Live: Serial + Security/Firmware card, Reliability grid, gpresult (async
  stream). 4/4 parse-clean, 51/51 tests.

## [Enterprise GUI v4.8] - 2026-07-03  (network depth - Iter 2)

### Added (all inbox-only, standard-user)
- `[Enterprise GUI]` **Connectivity ladder** - one click walks gateway -> DNS -> internal target
  (optional, from the Target box) -> internet (TCP 443) -> WinHTTP proxy, each rung PASS/FAIL. Runs in
  a background runspace (streams, no UI freeze); TCP-443 internet check is corp-firewall friendly
  where ICMP is blocked.
- `[Enterprise GUI]` **Active connections** - established TCP connections joined to the owning
  process (`Get-NetTCPConnection` + `Get-Process`): local, remote, state, PID, process name.
- `[Enterprise GUI]` **Wi-Fi** detail (`netsh wlan show interfaces`) - SSID/BSSID/band/radio/channel/
  auth/rates/signal (native text, locale-safe).
- `[Enterprise GUI]` **VPN** - configured user VPNs (`Get-VpnConnection`) + tunnel/VPN network
  adapters (AnyConnect/GlobalProtect/WireGuard/Tailscale/etc. heuristic).
- `[Enterprise GUI]` **Release/Renew IP** (`ipconfig /release; /renew`) - confirm-gated (brief
  disconnect), runs async. No admin needed.
- All five actions write to the action log.

### Notes
- New data functions live in `itmt-ent-data.ps1`, buttons in `itmt-ent-xaml.ps1`, wiring in
  `itmt-ent-handlers.ps1` - the v4.7 module split made this a clean drop-in.
- Verified live: ladder (async, all rungs PASS), connections, Wi-Fi (TP-Link 802.11n), VPN
  (Tailscale tunnel detected). Release/Renew not exercised live (disruptive); uses the proven
  Invoke-LongOp + confirm pattern.

## [Enterprise GUI v4.7] - 2026-07-03  (modularized into dot-sourced files)

### Changed
- `[Enterprise GUI]` **Split the ~1990-line monolith into focused, dot-sourced modules** (no
  behaviour change) for readability and to make adding tools easy:
  - `itmt-enterprise-gui.ps1` â€” thin **entry**: bootstrap, theme/UI/async core, window build, startup.
  - `itmt-ent-data.ps1` â€” **data gathering** (WMI/CIM/registry/native reads; no UI).
  - `itmt-ent-xaml.ps1` â€” the **window definition** (`$xaml`).
  - `itmt-ent-handlers.ps1` â€” **event wiring** + tab-local helpers (loaded after the window/`$ctl`).
  - Entry dot-sources the modules in order with a friendly guard if any is missing.
- `build/package.ps1` now bundles all `itmt-ent-*.ps1` modules into the Enterprise zip (flat layout,
  as the launcher expects). `tools/sign.ps1` already signs every `.ps1`, so the signed/AllSigned
  deployment story is unchanged â€” just more files, all shipped and signed together.

### Verified
- Parse-clean (all 4 files) Â· 51/51 tests Â· GUI loads and cross-module paths work (Dashboard,
  System Health grid) Â· **packaged flat-layout copy launches** (deployment integrity).

## [Enterprise GUI v4.6] - 2026-07-03  (ticket documentation: action log + handover bundle)

### Added
- `[Enterprise GUI]` **Handover Bundle (ZIP)** on the Report tab - one click writes a timestamped
  `ITMT_Bundle_*.zip` to the Desktop for ticket attachment, containing: the HTML report, ticket
  summary, `dsregcmd /status`, `gpresult /r`, `ipconfig /all`, `route print`, `netstat -ano`
  (TCP connections), recent System + Application errors, and a copy of the action log. Inbox only
  (`System.IO.Compression` + native commands); runs as a standard user - anything needing admin is
  captured as-is rather than failing. Built off the click (deferred) so the window stays responsive.
- `[Enterprise GUI]` **Action log** - every state-changing action (long ops, service control,
  cleanup, report/bundle export, Quick Assist / msra) is appended to
  `%LOCALAPPDATA%\ITMT\itmt-actions.log` with timestamp, user and elevation. Path is shown in the
  app (status-bar tooltip) and openable via the Report tab's **Open Action Log** button.
- `[Enterprise GUI]` **Quick Assist** and **Remote Assistance (msra)** launcher buttons on the Report tab.
- `AUDIT.md` - full Phase-1 audit (module map, dependency audit = PASS, CLM/FLM finding, WPF
  UI-thread findings, feature-checklist gap analysis, ranked improvement plan).

### Notes
- The GUI hard-requires **Full Language Mode**; under WDAC/AppLocker-enforced Constrained Language
  Mode the window will not open. Mitigation: Authenticode-sign + deploy as a trusted publisher.
  Documented in README (permissions / policy section).

## [Enterprise GUI v4.5] - 2026-07-03  (robustness + review cleanups)

### Fixed
- `[Enterprise GUI]` **Global Stop** - the cancel button used to live only on the Network tab, so a
  long `DISM`/`SFC` started from System Repair couldn't be stopped without leaving the tab. Added a
  **Stop Task** button to the top bar (shown from any tab while a task runs); both stop affordances
  are driven by one `Set-JobRunning` helper.
- `[Enterprise GUI]` **Resilient system reads** - `Get-SystemSummary` now guards each CIM call, so a
  broken WMI repository degrades to "unavailable" per field instead of throwing and breaking the
  dashboard / report / Collect.
- `[Enterprise GUI]` **Friendly failure if `itmt-lib.ps1` is missing** - a clear message box + clean
  exit instead of a raw PowerShell error (common with a half-extracted package).

### Changed
- `[Enterprise GUI]` `[lib]` Refactor (no behaviour change): pure helpers `Get-MetricLevel`,
  `Test-NetTarget` and new `ConvertTo-PingCount` moved into `itmt-lib.ps1` so they are unit-tested;
  the ping handler now uses `ConvertTo-PingCount`. Health/Device pane-swappers collapsed onto a
  single `Show-InfoPane` core (removes ~20 lines of duplicated visibility toggling).

### Tests
- `tests/run-tests.ps1` grew from 27 to **51 assertions** - added coverage for `Get-MetricLevel`
  thresholds, `Test-NetTarget` (accepts IPv4/FQDN/IPv6; rejects metachars, spaces, sub-expressions,
  over-long input), and `ConvertTo-PingCount` (bounds + injection payloads).

## [Enterprise GUI v4.4] - 2026-07-02  (network tab power-ups + long-op cancel)

### Added
- `[Enterprise GUI]` **Network tab controls**: a **Count** box (`ping -n`, 1-10000, default 4),
  a **Continuous (-t)** checkbox for a non-stop ping, a **Stop** button to cancel the running task,
  a **Reliability Monitor** button (`perfmon /rel`), and a **Clear** button for the output pane.
  The toolbar now wraps instead of overflowing on narrow windows.
- `[Enterprise GUI]` **Cancellable long ops** - `Stop-LongOp` tears down the background runspace,
  flushes buffered output and frees the single-job slot, so a continuous ping (or any hung task) can
  be stopped. Stop is enabled only while a task runs.

### Security
- `[Enterprise GUI]` Ping arguments are built from a **validated integer** count and a fixed `-t`
  flag (never free text); the target still passes `Test-NetTarget`. No new injection surface.

### Changed
- `[Enterprise GUI]` Refactor (no behaviour change): network target validation factored into
  `Resolve-NetTarget`; report build/save/open factored into `Export-Report`, shared by the Report
  tab's Generate button and the top-bar Export button (removes duplicated report code).

## [Enterprise GUI v4.3 / Personal GUI v1.1] - 2026-06-30  (log readability + grid tooltips + filters)

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` **Logs & Events** multi-line event messages rendered garbled in
  the single-line grid rows. Messages are now collapsed to a clean single line for the column
  (`-replace '\s+',' '`, consistent with the Updates/Crashes paths), and the read is null-safe -
  the old `$_.Message.Substring()` threw on events with no message.

### Added
- `[Enterprise GUI]` `[Personal GUI]` **Full-text hover tooltips on every grid.** Each row shows a
  wrapped tooltip listing all its fields; log rows additionally carry the **original multi-line event
  message** (hidden `_Full` field) so the complete text is readable on hover while the column stays
  single-line. New reusable `Enable-GridDetail` helper also keeps `_`-prefixed helper columns out of
  the auto-generated grids.
- `[Enterprise GUI]` `[Personal GUI]` **Live filter on the System Health list views** (Installed
  Software, Top Processes, GPU, Disk Health, Problem Devices, Crashes; plus Env Vars on Personal) and
  on the **Startup Manager** grid. Services, Apps and Logs already had filters.

## [2026-06-29]  (security fixes)

### Fixed
- `[Enterprise GUI]` `[Personal GUI]` **Command injection** in Network ping / traceroute / DNS:
  `netTarget` text was interpolated directly into the `Invoke-LongOp` command string and executed
  via `AddScript`. PoC confirmed arbitrary PowerShell ran; elevated = RCE as admin.
  Added `Test-NetTarget` validator (allows only `[A-Za-z0-9._:\-]`, â‰¤253 chars); ping/tracert
  now receive the target as a bare validated token; `Resolve-DnsName -Name $t` (positional arg
  with a leading `-` would have been parsed as a flag).
- `[Enterprise GUI]` `[Personal GUI]` **HTML injection** in the shared report: `itmt-lib.ps1`
  now wraps all WMI-sourced identity fields (hostname, user, model, OS, BIOS, CPU, domain, disk
  names) in `_enc()` before interpolating into the HTML template.
- `[Enterprise GUI]` `Get-BitLockerInfo` returned `,$out` (unary-comma wrap), causing the Collect
  summary to print "BitLocker vols : 1" on machines with no readable volumes. Returns bare `$out`;
  callers use `@(...)` where array semantics are needed.
- `[Enterprise GUI]` **Collect Full Diagnostics** froze the UI (~6 s reading event logs): deferred
  via `Dispatcher.BeginInvoke(Background)` with a button disabled/re-enabled guard against
  re-entrant clicks.

## [2026-06-11]  (repo cleanup + downloadable packages)

### Added
- `build/package.ps1` now packages **both editions** as self-contained, ready-to-run zips
  (`ITMT-<Edition>-<ver>.zip`: GUI script + itmt-lib.ps1 + elevated launcher + docs, flat layout).
  Zips are published as GitHub Release assets; README gained a Download section.

### Removed
- `commit-push.bat` - personal one-click stage/commit/push helper; superseded by the normal git
  workflow. No scripts or docs referenced it.

## [2026-06-08]  (Windows is now GUI-only)

### Removed
- `[Personal]` `[Enterprise]` Retired the Windows **console TUIs** (`itmt-personal.ps1` v2.1 and
  `itmt-enterprise.ps1` v2.0). Both editions now ship solely as WPF GUIs. The Linux bash CLIs remain
  the headless option (SSH / Server Core). README, CLAUDE.md and DEPLOYMENT.md updated to match.

## [Personal GUI v1.0] - 2026-06-08  (new WPF front-end for the Personal edition)

### Added
- `[Personal GUI]` New **WPF front-end** (`itmt-personal-gui.ps1`) built on the Enterprise GUI
  foundation: same dark/light themes (default dark, remembered), icon nav rail, stat-card
  dashboard, KV cards + pills, background-runspace long ops, "Run as Admin", live log filter,
  global error handler, and the shared HTML report (now rendered as the **Personal** edition).
  - `ITMT-Personal-GUI (Admin).bat` - one-click elevated launcher.
- `[Personal GUI]` Home-user features the managed Enterprise build deliberately omits:
  - **Browser-cache cleanup** - Chrome / Edge / Firefox (all profiles) added to Disk Cleanup
    and Quick Optimize; Calculate Sizes now also reports browser caches + Downloads folder size.
  - **Apps (debloat) page** - lists installed Microsoft Store / UWP apps (user-scope, frameworks
    and non-removable system apps hidden) with a live filter and multi-select **Remove Selected**.
  - **Network extras** - saved **WiFi passwords** (`netsh ... key=clear`), **public IP** lookup,
    and a **speed test** (fast-cli with a graceful fallback message).
  - **System Health extras** - **Power Plans** card (active + available) and **Env Vars** grid.
  - **Quick fixes** on Optimize - **Restart Explorer** and **Flush DNS**.
  - **Logs** - swapped the enterprise "failed logins" preset for **Logon / logoff history**.
- The **Device & Compliance** page (dsregcmd / BitLocker / enrollment) is dropped - not relevant
  to a personal machine.

### Changed
- `itmt-lib.ps1` - the shared report/summary now honour an optional `Edition` field (defaults to
  `Enterprise`, so existing behaviour is unchanged). The Personal report titles/footer read
  "Personal", and Azure-AD / domain rows are shown only when enrollment data exists; the
  pending-reboot row renders under a neutral "Maintenance Status" heading for personal reports.
  27/27 lib tests still pass.

### Fixed
- `[Personal GUI]` Power Plans card showed "unknown" on OEM images where `Win32_PowerPlan`
  (`root\cimv2\power`) returns nothing (e.g. HP). Now parses `powercfg /list` with a greedy
  paren match, so plan names containing parentheses ("HP Optimized (recommended)") and the
  active `*` marker are detected correctly. Verified live in the running GUI.

## [v4.2] - 2026-06-07  (dark/light themes)

### Added
- `[Enterprise GUI]` **Dark and light themes**, default dark, with a header toggle and a remembered
  preference (`%APPDATA%\ITMT\theme.txt`).
  - Content-zone tokens (ContentBg, CardBg, CardBorder, TextPrimary, TextMuted, Divider, StatusBg,
    Grid*) are DynamicResource brushes swapped at runtime by `Apply-Theme`.
  - `$THEMES` Dark/Light palettes; code-built cards/KV/pills read the active palette and re-render
    on switch; DataGrids get a themed column-header style; checkboxes/labels tokenised.
  - The nav rail + header stay dark in both themes (deliberate, common pattern).

### Fixed
- `Apply-Theme` stored a `Color` (not a `Brush`) in the resource dictionary, breaking every themed
  `Background`/`Foreground`. Now uses `BrushConverter`.

## [v4.1] - 2026-06-05  (UI redesign, Phase 2)

### Changed
- `[Enterprise GUI]` Phase 2: info-style outputs converted to key-value cards with pill badges.
  - New helpers: `New-KvCard`, `Add-KvRow`, `New-Pill`, `Show-KvCards` (white cards, 0.5px row
    dividers, muted keys left / values right, threshold-coloured pills).
  - **System Health**: Battery and Capacity, Hardware now render as KV cards (charge/health pills).
  - **Device & Compliance**: Enrollment & Identity (Azure AD / Domain / Enterprise joined pills),
    Windows Update (failures pill + failure/hotfix rows), Pending Reboot (status pill + triggers).
  - Tabular data (services, logs, print queue, software, GPU, processes, disk health, problem
    devices, crashes, BitLocker, startup) kept in restyled DataGrids per the agreed scope.
  - Command/stream output (network, repair, cleanup, triage, report) left as terminal panes.

## [v4.0] - 2026-06-05  (UI redesign, Phase 1)

### Changed
- `[Enterprise GUI]` Modern UI redesign - Phase 1 (chrome). No backend/data/feature changes.
  - **Centralized design tokens**: named brush resources (sidebar, accent, card, text, status) +
    a `$THEME` hashtable and `Get-MetricLevel`/`Get-LevelColor` helpers for spec thresholds
    (RAM <70/70-89/>=90, disk <80/80-94/>=95, battery health >80/50-80/<50, charge >50/20-50/<20).
  - **Dark sidebar** (#0F1117) with Segoe MDL2 icon + label nav items (icons via XML entities to
    keep the source ASCII), uppercase section labels (DIAGNOSTICS/MANAGE/MAINTAIN/REPORT),
    active item highlighted with a blue (#4F8EF7) left accent + tinted background, and a footer
    showing hostname + green online dot.
  - **Per-page top bar**: page title left, Refresh (context-aware) + Export Report on the right.
  - **Stat cards** rebuilt: muted uppercase label, large value, subtitle, thin threshold-coloured
    progress bar; flat, 12px radius.
  - **Report** flattened (no gradient), accent + thresholds + font weights aligned to the tokens.
  - Typography normalised toward 400/500 weights; flat surfaces (no shadows/glow).
- Preserved: all navigation/routing, every x:Name + handler, data collection, and features.
  Detail-page bodies (text panes / grids) unchanged - slated for Phase 2 (KV rows + pills).

## [v3.5] - 2026-06-05

### Added
- `[Enterprise GUI]` New **Printers** tab: list printers + default, live spooler status,
  view print queue, print test page, restart spooler, clear stuck jobs.
- `[Enterprise GUI]` Global error handler (Dispatcher.UnhandledException) - unhandled errors in
  any handler now show a message and update the status bar instead of crashing the app.
- `tests/run-tests.ps1` - dependency-free test runner for the lib's pure functions
  (report + ticket-summary rendering, encoders, full + minimal data paths). 27 assertions, all pass.
- `tools/sign.ps1` - Authenticode-sign all scripts (existing cert or `-CreateSelfSigned` for testing).
- `build/package.ps1` - produce a versioned `dist/ITMT-<ver>.zip` of the deployable files.
- `DEPLOYMENT.md` - sign -> package -> push-via-Intune guide (trusted publisher, execution policy).

## [v3.4.1] - 2026-06-05

### Changed
- `[Enterprise GUI]` Internal refactor / compression (no behaviour change):
  - Removed the `Add-Log` no-op (session tracking was dropped in v3.1) and all 33 call sites.
  - Data-drove the 7 System Repair handlers into a table + loop (`GetNewClosure`).
  - Factored the duplicated thumbnail-cache cleanup into `Remove-ThumbnailCache`, shared by the
    Cleanup tab and Quick Optimize.
  - Net 1323 -> 1290 lines; parse-clean; verified in the running GUI.

## [v3.4] - 2026-06-05

### Added
- `[Enterprise GUI]` New **Optimize** tab for slow-laptop tickets:
  - **Slowness Triage** - read-only one-click checklist (RAM pressure, free disk, uptime,
    pending reboot, enabled startup-app count, disk health, reclaimable temp/cache, top RAM app)
    with OK / WARN / FAIL tags. Ticket-friendly.
  - **Startup Manager** - lists all auto-start entries (Run keys + Startup folders) with their
    enabled/disabled state; Disable/Enable selected via the reversible StartupApproved flag
    (same mechanism Task Manager uses). HKLM entries need admin.
  - **Quick Optimize** - one-click safe cleanup (user/Windows temp, thumbnails, prefetch,
    WU cache, recycle bin) + flush DNS; reports MB freed and feeds the report's cleanup summary.

## [v3.3] - 2026-06-04

### Changed
- `[Enterprise GUI]` **Redesigned HTML report** - dark theme (less bright), KPI tiles with
  progress bars (RAM/disk/battery/uptime), per-drive disk usage bars, status pills (enrollment,
  reboot, BitLocker, disk health, error codes), two-column card layout, gradient header.

### Added
- `windows/itmt-lib.ps1` - shared pure-renderer library (`New-ItmtHtmlReport`,
  `New-ItmtTicketSummary`) taking a single data object, so the report can be generated/tested
  headlessly. The GUI dot-sources it and assembles the data via `Build-ReportData`.
- `tools/preview-report.ps1` - renders the report with sample data for design review (no GUI).
- `tools/test-admin.ps1` - read-only elevated self-test of the admin-sensitive data paths
  (BitLocker, failed logins, dsregcmd, disk health, problem devices, WU cache writeability).

## [v3.2] - 2026-06-04

### Added
- `[Enterprise GUI]` New **Device and Compliance** tab:
  - Enrollment & identity via `dsregcmd /status` (Azure AD / Domain / Enterprise joined, tenant, device ID, MDM).
  - BitLocker status (protection, encryption %, volume status, recovery key ID; needs admin).
  - Windows Update status (last search/install, recent failures with error codes, hotfix history).
  - Pending-reboot check (CBS, Windows Update, file-rename, computer-rename).
- `[Enterprise GUI]` **Hardware health** buttons on System Health: disk SMART (Get-PhysicalDisk +
  reliability counters), problem devices (ConfigManagerErrorCode), crash history (bugchecks + Kernel-Power 41).
- `[Enterprise GUI]` **Report & Ticket** tab rework:
  - Ticket # field + notes box.
  - **Collect Full Diagnostics** â€” one button gathers system/enrollment/BitLocker/updates/disk-health/problem-devices/crashes.
  - **Copy Summary to Clipboard** â€” ticket-ready plain-text summary for ServiceNow/Jira/Freshservice.
  - **Capture Baseline / Compare Now** â€” before/after snapshot (disk, RAM, processes, services, temp, reboot).
  - HTML report extended with all diagnostic sections + ticket/notes header.

### Fixed
- `[Enterprise GUI]` `Get-BitLockerInfo` now returns an empty array (not `$null`) when unelevated,
  so the diagnostics count is accurate and no empty BitLocker card renders.

## [v3.1] - 2026-06-04

### Added
- `[Enterprise GUI]` Live filter box on the Logs & Events grid â€” filters loaded entries
  instantly with an "n / total shown" counter.

### Changed
- `[Enterprise GUI]` Dropped session tracking â€” no audit `.txt` written on exit, no
  session-actions report. Replaced by the on-demand HTML system snapshot.

## [v3.0] - 2026-06-04

### Added
- `[Enterprise GUI]` New WPF front-end (`itmt-enterprise-gui.ps1`) â€” zero-install, ships
  with .NET on every Win10/11.
  - Dark sidebar nav + light content, flat modern styling.
  - Dashboard with colour-coded stat cards (host, OS, CPU, RAM, disk, battery health, uptime, admin).
  - Network, System Health, Services, Logs, Repair, Cleanup, Report tabs.
  - Long ops (SFC/DISM/ping) run in background runspaces â€” UI never freezes, output streams live.
  - HTML system-snapshot report (summary, disk, battery health, cleanup results) saved to Desktop.
  - "Run as Admin" header button â€” relaunches elevated via UAC when not already elevated.
- `[Enterprise GUI]` `ITMT-Enterprise-GUI (Admin).bat` â€” one-click elevated launcher.

## [v2.1] - 2026-06-04

### Added
- `[Personal]` `[Enterprise]` Arrow-key TUI navigation (Up/Down, Enter, Esc) replacing numbered menus.
- `[Personal]` `[Enterprise]` `Out-GridView` for list-heavy screens with multi-select; falls back
  to paged table when unavailable.
- `[Personal]` `[Enterprise]` Battery capacity readout â€” design/full charge capacity, health %,
  wear %, cycle count (WMI with `powercfg /batteryreport` fallback).
- `[Personal]` Many new actions: route table, flush DNS, WiFi profiles/signal, GPU info,
  installed software, startup programs, power plan switch, env vars, set service startup type,
  process CSV export, logon/logoff history, BSOD/app-crash events, clear event log, chkdsk,
  reset TCP-IP/Winsock, license & Windows Update status, more cleanup targets.
- `[Personal]` Exit report (actions + cleanup summary) with optional save to Desktop.
- `[Personal]` `[Enterprise]` Deletion feedback â€” files deleted / skipped / MB freed.

### Changed
- `[Enterprise]` Battery status added (laptop fleet); disk cleanup section added (no browser caches).

## [v1.0] - initial

### Added
- `[Personal]` `[Enterprise]` Windows PowerShell consoles â€” numbered menu, colour-coded output.
- `[Enterprise]` Session audit log written to Desktop on exit; confirmation gates on destructive ops.
- `[Linux]` Personal + Enterprise Bash CLI equivalents.

[v3.1]: https://github.com/raven207-ui/ITMT/releases/tag/v3.1
[v3.0]: https://github.com/raven207-ui/ITMT/releases/tag/v3.0
[v2.1]: https://github.com/raven207-ui/ITMT/releases/tag/v2.1
