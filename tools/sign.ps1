# Code-sign ITMT PowerShell scripts.
# Usage:
#   Sign a PACKAGED stage (the deployment flow - sign what ships, not the dev tree):
#       .\tools\sign.ps1 -Thumbprint <THUMBPRINT> -Path .\dist\ITMT-Enterprise-<ver>
#   Sign the whole repo in place (legacy default; appends a signature block to
#   every .ps1, so expect a dirty working tree):
#       .\tools\sign.ps1 -Thumbprint <THUMBPRINT>
#   Create a TEST self-signed cert first:  add -CreateSelfSigned
#   Offline/lab signing (skip the timestamp countersignature): -NoTimestamp
#
# For production, use a cert from your internal CA or a public code-signing CA.
# Self-signed certs are for local testing only (not trusted until the public cert
# is imported into Trusted Root + Trusted Publishers). See DEPLOYMENT.md.

param(
    [string]$Thumbprint,
    [switch]$CreateSelfSigned,
    [string]$Path = '',                    # folder to sign; default = whole repo (legacy)
    [switch]$NoTimestamp,                  # lab/offline: sign without a timestamp server
    [string]$TimestampUrl = 'http://timestamp.digicert.com'
)

$ErrorActionPreference = 'Stop'
$root  = if ($Path) { (Resolve-Path $Path).Path } else { Split-Path $PSScriptRoot -Parent }
$files = Get-ChildItem -Path $root -Recurse -Filter *.ps1 |
    Where-Object { $_.FullName -notmatch '\\\.git\\' }
if (-not $files) { throw "no .ps1 files under $root" }

if ($CreateSelfSigned) {
    $cert = New-SelfSignedCertificate -Type CodeSigningCert `
        -Subject 'CN=ITMT Code Signing (TEST)' -CertStoreLocation Cert:\CurrentUser\My
    $Thumbprint = $cert.Thumbprint
    Write-Host "Created TEST self-signed cert: $Thumbprint" -ForegroundColor Yellow
    Write-Host "This is NOT trusted by default. To test locally, export the public cert and import" -ForegroundColor Yellow
    Write-Host "it into Cert:\CurrentUser\Root and Cert:\CurrentUser\TrustedPublisher." -ForegroundColor Yellow
}

if (-not $Thumbprint) { throw "Provide -Thumbprint <id> or use -CreateSelfSigned." }

$cert = Get-Item "Cert:\CurrentUser\My\$Thumbprint" -ErrorAction SilentlyContinue
if (-not $cert) { $cert = Get-Item "Cert:\LocalMachine\My\$Thumbprint" -ErrorAction SilentlyContinue }
if (-not $cert) { throw "Certificate $Thumbprint not found in CurrentUser\My or LocalMachine\My." }

Write-Host "Signing $($files.Count) script(s) under $root with $($cert.Subject)`n"
$bad = 0
foreach ($f in $files) {
    if ($NoTimestamp) {
        $r = Set-AuthenticodeSignature -FilePath $f.FullName -Certificate $cert -HashAlgorithm SHA256
    } else {
        # A dead timestamp server must not abort the whole signing run half-way -
        # retry the file without the countersignature and say so.
        try {
            $r = Set-AuthenticodeSignature -FilePath $f.FullName -Certificate $cert `
                -TimestampServer $TimestampUrl -HashAlgorithm SHA256
        } catch {
            Write-Host "  timestamp failed for $($f.Name) - re-signing without one" -ForegroundColor Yellow
            $r = Set-AuthenticodeSignature -FilePath $f.FullName -Certificate $cert -HashAlgorithm SHA256
        }
    }
    # Self-signed shows HashMismatch/UnknownError until the chain is trusted -
    # "signed" here means a signature was applied, not that this machine trusts it.
    if ($r.Status -notin 'Valid','UnknownError') { $bad++ }
    $col = if ($r.Status -eq 'Valid') { 'Green' } elseif ($r.Status -eq 'UnknownError') { 'Yellow' } else { 'Red' }
    Write-Host ("  {0,-14} {1}" -f $r.Status, $f.FullName.Substring($root.Length+1)) -ForegroundColor $col
}
if ($bad) { Write-Host "`n$bad file(s) failed to sign."; exit 1 }
exit 0
