# ITMT Enterprise — Audit (Phase 1)

> **Historical document — superseded.** This is the v4.5 audit that set the roadmap.
> Its headline gaps have since shipped: the **action log**, the **handover/diagnostic
> ZIP**, and **off-thread reads** all landed (see CHANGELOG). Kept as the record of
> where the project started and why the architecture looks the way it does — read the
> CHANGELOG for current state, not this file.

**Scope:** Enterprise Windows WPF edition only (`windows/itmt-enterprise-gui.ps1` +
`windows/itmt-lib.ps1`). Personal edition and all Linux/bash components are out of scope.
**Version audited:** Enterprise GUI **v4.5**.
**Date:** 2026-07-03.
**Method:** full source read + live run as standard user + dependency/CLM analysis.

---

## 1. Headline findings

1. **The GUI hard-requires Full Language Mode (FLM).** It is a PowerShell-hosted WPF app:
   it loads `PresentationFramework` via `Add-Type -AssemblyName`, builds the window with
   `[Windows.Markup.XamlReader]::Load()`, and constructs dozens of controls with `New-Object`.
   Under **Constrained Language Mode** (what WDAC/AppLocker in enforced mode imposes on
   PowerShell) `New-Object` on arbitrary .NET types and most reflection is blocked, so **the
   window will not even open**. This is inherent to *any* PowerShell WPF app and cannot be
   coded around. **Mitigation = Authenticode-sign the scripts and deploy the signing cert as a
   trusted publisher**; a trusted-signed script runs in FLM even on a WDAC device. This must be
   the #1 line in the deployment docs. (`tools/sign.ps1` + `DEPLOYMENT.md` already exist for this.)
   → Not a code fix; a **deployment requirement to document**.

2. **UI-thread blocking on several slow reads.** The async engine (`Invoke-LongOp`, runspace +
   `DispatcherTimer`) is used only for streaming native commands (ping/tracert/SFC/DISM). Every
   *object-returning* read runs synchronously on the UI thread and can freeze the window:
   - `Get-BatteryInfo` powercfg fallback (writes + parses an HTML report — **seconds**),
   - `Get-Printers` / `Get-PrintQueue` (**WMI/`Get-Printer` can hang for ~30s if a mapped network
     printer is offline** — worst offender for a service-desk laptop),
   - `Calculate Sizes` / cleanup (`Get-ChildItem -Recurse` over big temp trees),
   - `Get-EnrollmentInfo` (dsregcmd spawn), `Get-UpdateInfo` (Get-HotFix + Get-WinEvent),
   - `Collect-FullDiagnostics` (event-log heavy; only *deferred one frame* in v4.2, still UI-thread).
   → **Fragile. The proper fix (route reads through runspaces) is architectural** and is called
   out separately below.

3. **Zero-dependency rule: PASS.** No `Import-Module` of non-inbox modules, no PSGallery, no
   downloaded binaries, no runtime internet fetch. Details in §3.

4. **No action log.** The engineering standard ("every action logged to a local file, path
   visible in the app") is unmet — session logging was dropped in v3.1 and never replaced.
   Needed for ticket documentation and as a foundation for everything else.

5. **No handover/diagnostic ZIP.** The flagship ticket feature (one-click export of a full
   diagnostic bundle for attachment) does not exist; only a single HTML report is written to Desktop.

---

## 2. Module map (what exists today)

| Tab | Features | UI-thread? | Admin? | Notes |
|---|---|---|---|---|
| Dashboard | stat cards (host/OS/CPU/RAM/disk/battery/uptime/admin) | sync | no | `Get-SystemSummary` (guarded v4.5) |
| Network | ping (count/-t/stop), traceroute, DNS lookup, adapters, flush DNS, reliability monitor, clear | ping/trace async; adapters/flush sync | flush=no | v4.4/4.5 |
| System Health | battery, hardware, GPU, disk health (SMART), problem devices, crash history, top processes, installed software; live filter | **sync (blocks)** | battery-fallback needs admin | grid/KV/text panes via `Show-InfoPane` |
| Device & Compliance | dsregcmd identity, BitLocker, Windows Update, pending reboot | sync | BitLocker needs admin | KV cards |
| Services | list/filter, start/stop/restart (confirm) | sync (fast) | stop/start protected svc needs admin | fails raw if unelevated |
| Printers | list, default, spooler status, print queue, test page, restart spooler, clear jobs | **sync (can hang)** | restart spooler needs admin | offline-printer hang risk |
| Logs & Events | System/App errors, warnings, failed logins, BSOD/critical, app crashes; filter; full-text tooltip | sync | Security log needs admin | presets 0-2 use legacy `Get-EventLog` |
| System Repair | SFC, DISM (3 modes), reset TCP/IP, reset Winsock, license | async (streamed) | **all need admin** | admin banner; fails raw if unelevated |
| Disk Cleanup | size preview, clean (temp/WU/thumbs/prefetch/recycle), cleanmgr | **sync (slow)** | WinTemp/WU need admin | access-denied swallowed |
| Optimize | slowness triage, startup manager (enable/disable), quick optimize | sync | HKLM startup + some cleanup need admin | |
| Report | ticket #, notes, Collect Full Diagnostics, Generate HTML, Copy Summary, Baseline/Compare | Collect deferred 1 frame | no | HTML → Desktop only |
| Shared | theme toggle (persisted), Run-as-Admin relaunch, global Stop (v4.5), `Dispatcher.UnhandledException` net | — | — | good safety net |

**Shared helpers present:** `Test-IsAdmin`, `Invoke-LongOp`/`Stop-LongOp` (async native runner),
`Show-InfoPane`/`Show-KvCards` (pane swap), KV/pill/stat-card builders, `Enable-GridDetail`
(tooltips), lib pure helpers (`Get-MetricLevel`, `Test-NetTarget`, `ConvertTo-PingCount`).
**Shared helpers missing (per engineering rules):** action logger, native-command wrapper
(exists-check + stderr capture + timeout), a per-action elevation gate.

---

## 3. Dependency audit — PASS

- **Inbox modules only:** BitLocker, Storage (`Get-PhysicalDisk`/`Get-StorageReliabilityCounter`),
  NetTCPIP/NetAdapter, DnsClient (`Resolve-DnsName`), PrintManagement. All ship in Win10/11.
- **Native exes only:** `ping tracert ipconfig dsregcmd sfc DISM netsh cscript slmgr.vbs cleanmgr
  perfmon powercfg`. All inbox.
- **.NET assemblies:** `PresentationFramework/PresentationCore/WindowsBase/System.Xaml`
  (WPF, inbox), `System.Web` (HtmlEncode, inbox). Loaded via `Add-Type -AssemblyName` (assembly
  load, **not** inline C# compilation) — acceptable, but see CLM note below.
- **No** PSGallery installs, **no** downloaded binaries, **no** runtime downloads. (`DISM
  /RestoreHealth` may pull from WU/side-by-side store — that is the tool's function, not a
  dependency we ship.)
- **CLM note:** no `Add-Type -TypeDefinition` inline C# anywhere (good — that would be a hard CLM
  block). The remaining CLM blocker is the WPF construction itself (§1.1), which is unavoidable.

**Legacy-but-inbox (maintainability, not a violation):** `Get-WmiObject` (battery),
`Get-EventLog` (log presets 0-2) — deprecated, absent in PowerShell 7; fine on Windows PowerShell 5.1.

---

## 4. Reliability / error-handling / elevation

- **Global net:** `Dispatcher.UnhandledException` → message box + status. Good backstop, but it
  turns per-module failures into a generic dialog rather than graceful in-place degradation.
- **Per-module:** mostly guarded (`-ErrorAction SilentlyContinue`, try/catch fallbacks). Weak spots:
  access-denied on Windows-Temp/WU cleanup is *silently swallowed* (looks like success);
  print enumeration has no timeout; `Get-HotFix`/dsregcmd parse unguarded (rarely fails).
- **Elevation:** detected globally (Repair banner, Run-as-Admin button, BitLocker hint), but most
  admin actions (SFC/DISM/resets, protected-service control, spooler restart, WU-cache clean)
  simply **attempt and fail raw** when unelevated instead of being pre-labeled and offering
  consented elevation. Partial vs. the checklist's "detect, label, prompt-or-instruct".

---

## 5. Feature checklist status

### System & Device
- System summary — **EXISTS-NEEDS-FIX**: add **serial** (Win32_BIOS), **TPM** state, **Secure Boot** state.
- Battery report + **active power plan** — **EXISTS-NEEDS-FIX**: battery ok; add `powercfg /getactivescheme`.
- Problem devices + **driver inventory export** — **EXISTS-NEEDS-FIX**: devices ok; add driver export.
- Disk health — **EXISTS-OK** (add `Get-Volume` health as minor).
- Windows Update: HotFix + pending reboot ok; **update history via COM** — **EXISTS-NEEDS-FIX** (Microsoft.Update.Session COM is inbox).
- SFC/DISM launcher — **EXISTS-OK** (improve per-action elevation).
- Event quick-pull: System/App + Kernel-Power 41 + BugCheck ok; **WHEA + disk-error presets** — **EXISTS-NEEDS-FIX**.
- Reliability history (Win32_ReliabilityRecords) — **MISSING-ADD**.

### Identity & Management
- dsregcmd parsed — **EXISTS-OK**.
- MDM/Intune **last sync** — **EXISTS-NEEDS-FIX** (enrollment ok; add last-sync from EnterpriseMgmt task/registry).
- **gpresult /r parsed + gpupdate trigger** — **MISSING-ADD**.
- Current user: admin ok; **groups + profile list w/ sizes** — **MISSING-ADD** (`whoami /groups`, profile enum).
- **Cert stores expiring-soon** — **MISSING-ADD** (`Cert:\`).

### Network  — ✅ Iter 2 done (v4.8)
- Adapter snapshot: adapters/IPv4 ok; **WiFi SSID/signal/band** — **MISSING-ADDED** (`netsh wlan show interfaces`).
- **Connectivity ladder** (gateway→DNS→internal→internet→proxy) — **MISSING-ADDED** (async runspace).
- DNS flush ok; winsock/IP reset ok; **release/renew** — **MISSING-ADDED** (confirm-gated).
- **Active connections w/ owning process** (Get-NetTCPConnection) — **MISSING-ADDED**.
- **VPN adapter detection** — **MISSING-ADDED** (Get-VpnConnection + tunnel-adapter heuristic).

### Peripherals / Meeting Room
- **Audio devices** — **MISSING-ADD** (Win32_SoundDevice list; default-device selection is limited without external API — flag).
- **Displays (WmiMonitorID)** — **MISSING-ADD** (root\wmi WmiMonitorID: model/serial/size).
- **Camera presence** — **MISSING-ADD** (PnP class Camera/Image).
- **USB tree / dock detection** — **MISSING-ADD** (heuristic; full topology is deep — partial).
- Printers — **EXISTS-OK** (needs the offline-hang timeout fix, §1.2).

### Support Actions
- Cache/temp cleanup w/ preview + confirm — **EXISTS-OK** (could add Teams cache path).
- Service restart panel — **EXISTS-OK** (add quick presets: Spooler/WSearch/WU).
- **Handover bundle ZIP** (System.IO.Compression) — **MISSING-ADDED (v4.6)** — report + summary +
  dsregcmd + gpresult + ipconfig + route + netstat + System/App errors + action log → Desktop ZIP.
- **Quick Assist / msra launchers** — **MISSING-ADDED (v4.6)**.
- Speed test — **MISSING-SKIPPED** (external dependency; correctly excluded).

### Cross-cutting (engineering rules)
- **Action log to file, path shown in app** — **MISSING-ADDED (v4.6)** — `%LOCALAPPDATA%\ITMT\itmt-actions.log`.
- **Native-command wrapper** (exists-check / stderr / timeout) — **MISSING-ADD** (foundational).
- **Per-action elevation gate** — **MISSING-ADD**.

---

## 6. Ranked improvement plan

### (a) Broken / fragile fixes
1. **Off-thread reads** — ✅ **DONE v4.11**. `Invoke-AsyncRead` routes the genuinely-blocking
   object-returning reads (printers/queue, battery fallback, disk health, reliability, software)
   through background runspaces; the UI never freezes and the printer offline-hang is mitigated.
2. **Printer offline-hang timeout** — bound `Get-Printer`/WMI printer calls (subset of #1; can ship first).
3. **Stop swallowing access-denied** in cleanup — report "skipped (needs admin)" instead of silent success.
4. **Per-action elevation gate** — detect + label + offer consented elevation for admin actions.

### (b) High-value missing features
1. **Handover bundle ZIP** (flagship): system + network + dsregcmd + gpresult + recent errors →
   timestamped ZIP via `System.IO.Compression.ZipFile`.
2. **Connectivity ladder** (gateway→DNS→internal→internet→proxy, each pass/fail).
3. **Action log** (foundational) + visible path in the app.
4. **gpresult /r + gpupdate**; **dsregcmd last-sync**; **TPM/Secure Boot/serial**; **active power plan**.
5. **WHEA / disk-error event presets**; **reliability records**.
6. **Active TCP connections w/ process**; **ipconfig release/renew**; **VPN detection**; **WiFi detail**.
7. **Peripherals**: displays (WmiMonitorID), audio, camera, USB/dock.
8. **Quick Assist / msra** launchers; **service quick-presets**.
9. **Cert expiry**; **user groups/profiles**.

### (c) UX / GUI
- Native-command wrapper (exists-check + stderr + timeout) as the base for all native calls.
- Disable controls during sync ops (or make them async via #a1).
- "Copy" buttons on output panes; consistent copy-paste-friendly formatting.
- Show the action-log path in the status bar / About.

### (d) Nice-to-haves
- Driver inventory export; volume health; profile sizes; USB topology depth; Teams cache cleanup.

---

## 7. Recommended iteration sequence

- **Iter 1 (foundation + flagship, no core risk): ✅ SHIPPED v4.6** — action log (`Write-ActionLog`,
  path surfaced in-app), native-capture helper (`Save-Native`), **Handover Bundle ZIP**, Quick
  Assist / msra. Verified live end-to-end as standard user; ZIP + log confirmed. (Native-command
  *timeout* wrapper deferred to Iter 5 with the async refactor.)
- **Iter 2:** Network depth — connectivity ladder, active connections, release/renew, WiFi, VPN. ✅ **DONE v4.8**
- **Iter 3:** System/Identity depth — TPM/Secure Boot/serial, power plan, gpresult+gpupdate,
  dsregcmd last-sync, WHEA/disk presets, reliability records, cert expiry, user groups/profiles. ✅ **DONE v4.9**
- **Iter 4:** Peripherals — displays/audio/camera/USB. ✅ **DONE v4.10** (audio default-device SKIPPED — needs MMDevice COM, not inbox)
- **Iter 5 (architectural, gated on approval):** the off-thread reads refactor (§a1) + per-action
  elevation gate + printer timeout folded in.

**Maintainability foundation — ✅ SHIPPED v4.7:** the ~1990-line monolith was split into
dot-sourced modules (`itmt-ent-data.ps1` / `itmt-ent-xaml.ps1` / `itmt-ent-handlers.ps1` + thin
entry). Behaviour-preserving; verified live + packaged-copy launch. This makes Iters 2–4 clean to add
(read → data module, control → xaml module, wiring → handlers module).

**Iter 5 (async refactor of the core read layer)** — ✅ **DONE v4.11** via `Invoke-AsyncRead`.
All five planned iterations (network, system/identity, peripherals, off-thread reads) plus the
foundation (log + handover bundle) and the module split are shipped. The program's loop exit
criteria are met.
