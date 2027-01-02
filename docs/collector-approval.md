# Workplace review of a minimal ITMT collection mode

Proposal only. Wider rollout remains on hold.

The current tray starts `itmt-collect.ps1`, which calls Enterprise
`Get-FullDiagnostics` and the GUI's `Export-HandoverBundle`. That ZIP
includes HTML and ticket text, identity and policy captures, network details,
event messages, deep triage and potentially the executing account's entire
action log. The Desktop may sync. Timestamped temporary directories may
collide and optional capture errors can disappear. The full bundle exceeds
the scope proposed here.

## Proposed boundary

- One interactive, standard-user run for one support case. Show purpose,
  exact fields and destination before consent. No installation, persistence,
  elevation, remote probes, uploads, changes to services or repair commands.
- Reuse local read functions only after review. Project directly to an
  allowlist of schema version, UTC time, OS build, free-space band, disk
  health, pending restart and aggregate encryption status. Include per-check
  status (verified, problem, unknown, unavailable or inapplicable). Bound
  execution time and label denied or timed-out checks incomplete.
- Exclude names, device and recovery identifiers, addresses, file paths,
  event text, logs, command output, ticket notes and exception strings.
  Avoid invoking the full collector, bundle builder or broad report renderer.
- Preview a single small JSON document in memory. Cancel discards it.
  Save only on request to a new, access-restricted file in an approved
  local folder outside sync. No staging ZIP. Report write failures and
  remove partial output. Authorized staff attach it manually to the case.

## Approval gate

Support, security and privacy owners must agree on purpose, field list,
notice, permitted recipients, storage, retention period and deletion owner
before a pilot. Verify with synthetic cases under Windows PowerShell 5.1
that denied access remains visible, cancellation leaves no files, concurrent
exports cannot overwrite each other, and no extra data, traffic or system
changes occur. Require documented pilot results and explicit rollout approval.
