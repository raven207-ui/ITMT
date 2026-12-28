# ITMT Deployment Guide (Enterprise GUI)

How to sign, package, and push ITMT to a managed Windows fleet. Aimed at the
Enterprise GUI (`windows/itmt-enterprise-gui.ps1` + the modules it loads).

> **Verified 2026-07-23 (roadmap M7)** — the full chain below was exercised
> end-to-end with a self-signed cert: `sign.ps1 -CreateSelfSigned -Path <stage>`
> signed all 14 packaged scripts (timestamped), the public cert was imported to
> `LocalMachine\Root` + `LocalMachine\TrustedPublisher`, and under
> `-ExecutionPolicy AllSigned` the **signed collector ran end-to-end** (bundle
> produced), the **signed Personal GUI launched**, an **unsigned script was
> refused**, and a **tampered signed script was refused** (PowerShell reports a
> broken hash as "not digitally signed"). Cert removed afterwards; no machine
> state kept. Findings folded into `sign.ps1` (see step 2).

## Why sign

Running `.ps1` with `-ExecutionPolicy Bypass` is fine on your own box, but on a
managed fleet you want **execution policy `AllSigned` (or `RemoteSigned`)** and
**code-signed scripts** so only trusted code runs. Signing also lets the
`.bat` launcher work without a Bypass flag.

## 1. Get a code-signing certificate

- **Production:** issue a code-signing cert from your internal CA (ADCS), or buy
  one from a public CA. Note its thumbprint.
- **Testing only:** create a throwaway self-signed cert:
  ```powershell
  .\tools\sign.ps1 -CreateSelfSigned
  ```
  Self-signed certs are not trusted until you import the public key into
  `Trusted Root` and `Trusted Publishers`.

## 2. Sign the scripts

**Sign the packaged stage, not the dev tree** (M7 lesson - the old repo-wide
default appends a signature block to every tracked `.ps1` and permanently
dirties the working tree):

```powershell
.\build\package.ps1                                            # stage first
.\tools\sign.ps1 -Thumbprint <THUMBPRINT> -Path .\dist\ITMT-Enterprise-<ver>
.\tools\sign.ps1 -Thumbprint <THUMBPRINT> -Path .\dist\ITMT-Personal-<ver>
```

This applies an Authenticode signature (SHA256, timestamped) to every `.ps1`
in the stage. Notes from the verified run:
- **Self-signed certs show `UnknownError` until trusted** - that means "signed,
  chain not trusted here yet", not a failure. They flip to `Valid` after step 4.
- A dead timestamp server no longer aborts the run half-way: the file is
  re-signed without a countersignature and flagged. `-NoTimestamp` skips
  timestamping entirely for offline labs. (Production should always timestamp -
  signatures then outlive the cert's expiry.)
- Re-run after any code change - editing a signed script invalidates its
  signature (verified: a one-line edit gets the file refused under AllSigned).

## 3. Re-zip the signed stage

```powershell
Compress-Archive -Path .\dist\ITMT-Enterprise-<ver>\* -DestinationPath .\dist\ITMT-Enterprise-<ver>-signed.zip
```
(`package.ps1` builds the unsigned zip as part of staging; after signing,
re-zip so what ships carries the signatures.)

## 4. Trust the publisher on target machines

For `AllSigned` to accept the scripts, the signing cert's **public key** must be in:
- `Trusted Publishers` (so the signature is trusted), and
- `Trusted Root` as well **if** the cert chains to an internal/self-signed root.

Push these via an **Intune Trusted Certificate profile** (or GPO) to the device
or user scope.

## 5. Set execution policy

Via Intune (Settings Catalog / PowerShell) or GPO, set the machine policy to
`AllSigned` (strictest) or `RemoteSigned`. Signed ITMT scripts then run without
a per-launch Bypass.

Launcher nuance (verified reasoning, worth knowing): the `(Admin).bat` files
pass `-ExecutionPolicy Bypass`. On a **GPO-enforced** AllSigned estate that flag
is ignored (MachinePolicy always wins) and the *signed* scripts still run - so
the launchers need no change for a signed rollout. On unmanaged machines the
Bypass flag is what lets unsigned dev copies run. Same file works in both worlds.

## 6. Deploy the package

Pick the channel your org uses:
- **Intune Win32 app** - wrap `dist\ITMT-<version>.zip` (or a small installer
  script that copies the files to e.g. `C:\Program Files\ITMT\`) with
  `IntuneWinAppUtil.exe`, then assign it.
- **Intune platform script** - a small deploy script that drops the files into
  a known path and creates a Start-menu shortcut.
- **SCCM / network share** - copy to a standard location; techs launch from there.

A simple install layout:
```
C:\Program Files\ITMT\
  itmt-enterprise-gui.ps1
  itmt-lib.ps1  itmt-triage.ps1  itmt-data.ps1  itmt-ui.ps1
  itmt-ent-data.ps1  itmt-ent-xaml.ps1  itmt-ent-handlers.ps1
  ITMT-Enterprise-GUI (Admin).bat
```
The `.bat` launches the GUI elevated (UAC). The Enterprise GUI also **self-elevates at
launch** on its own (v5.2) - running the `.ps1` directly still triggers the UAC prompt
and it refuses to run unelevated. Scope the Intune app assignment to your IT/technician
Entra group, not All Users.

## 7. Verify before fleet-wide rollout

```powershell
.\tests\run-tests.ps1          # unit tests (exit 0 = all pass)
.\tests\check-static.ps1       # parse, ASCII-only, duplicate functions
```
Run on a pilot device, confirm the GUI opens and the admin-only paths work
(`tools\test-admin.ps1` elevated), then widen the assignment.

## Notes

- The GUI needs a **desktop session** (WPF). It is not for Server Core / SSH -
  ITMT is Windows-GUI-only (the Linux CLIs were retired in v5.0).
- No external dependencies: WPF ships with .NET on every Win10/11. Nothing else
  to deploy.
- Generated reports/logs are written to the signed-in user's **Desktop**.
