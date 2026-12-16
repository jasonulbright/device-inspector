# .SYNOPSIS
# Writes the inventory of a pack folder and signs it with a code signing certificate.
#
# .EXAMPLE
# .\New-DeviceInspectorPackContent.ps1 -Path C:\Packs\Contoso -CertificateThumbprint 0123456789012345678901234567890123456789
#
# # Without a thumbprint the inventory is not signed. Its hash then goes into the machine policy.
[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter()][ValidatePattern('^[0-9A-Fa-f]{40}\z')][string]$CertificateThumbprint,
    [Parameter()][string]$TimestampServer
)

Set-StrictMode -Version Latest
$strModule = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module'
foreach ($strFile in 'DeviceInspector.P23.PackTrust.ps1', 'DeviceInspector.P23.Pack.ps1', 'DeviceInspector.P23.Parameters.ps1', 'DeviceInspector.P23.Catalog.ps1') {
    . (Join-Path -Path $strModule -ChildPath $strFile)
}
$hashtableNew = @{ Path = $Path }
if ($CertificateThumbprint) {
    $objCertificate = Get-ChildItem -Path 'Cert:\CurrentUser\My', 'Cert:\LocalMachine\My' -CodeSigningCert |
        Where-Object { $_.Thumbprint -eq $CertificateThumbprint } | Select-Object -First 1
    if ($null -eq $objCertificate) { throw 'No code signing certificate has this thumbprint.' }
    $hashtableNew['Certificate'] = $objCertificate
}
if ($TimestampServer) { $hashtableNew['TimestampServer'] = $TimestampServer }
New-DeviceInspectorPackInventory @hashtableNew
