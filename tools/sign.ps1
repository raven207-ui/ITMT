# Code-sign all ITMT PowerShell scripts.
# Usage:
#   Sign with an existing cert:   .\tools\sign.ps1 -Thumbprint <THUMBPRINT>
#   Create a TEST self-signed:    .\tools\sign.ps1 -CreateSelfSigned
#
# For production, use a cert from your internal CA or a public code-signing CA.
# Self-signed certs are for local testing only (not trusted until you import them
# into Trusted Root + Trusted Publishers). See DEPLOYMENT.md.

param(
    [string]$Thumbprint,
    [switch]$CreateSelfSigned,
    [string]$TimestampUrl = 'http://timestamp.digicert.com'
)

$ErrorActionPreference = 'Stop'
$root  = Split-Path $PSScriptRoot -Parent
$files = Get-ChildItem -Path $root -Recurse -Filter *.ps1 |
    Where-Object { $_.FullName -notmatch '\\\.git\\' }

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

Write-Host "Signing $($files.Count) script(s) with $($cert.Subject)`n"
foreach ($f in $files) {
    $r = Set-AuthenticodeSignature -FilePath $f.FullName -Certificate $cert `
        -TimestampServer $TimestampUrl -HashAlgorithm SHA256
    $col = if ($r.Status -eq 'Valid') { 'Green' } else { 'Red' }
    Write-Host ("  {0,-10} {1}" -f $r.Status, $f.FullName.Substring($root.Length+1)) -ForegroundColor $col
}
