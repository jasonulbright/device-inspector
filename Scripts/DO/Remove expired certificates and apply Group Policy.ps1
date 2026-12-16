<#
.SYNOPSIS
    Deletes expired computer certificates when a valid certificate of the named issuer exists, then runs gpupdate.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $true)]
    [string]$IssuerLike,

    [Parameter()]
    [string]$StorePath = 'Cert:\LocalMachine\My',

    [Parameter()]
    [switch]$NoGroupPolicy
)

$ErrorActionPreference = 'Stop'
$now = Get-Date
$all = @(Get-ChildItem -LiteralPath $StorePath)
$valid = @($all | Where-Object { $_.Issuer -like $IssuerLike -and $_.NotAfter -ge $now })
$expired = @($all | Where-Object { $_.NotAfter -lt $now })
"Certificates: $($all.Count). Valid from the issuer: $($valid.Count). Expired: $($expired.Count)."
if ($valid.Count -eq 0) { 'No valid certificate of the issuer exists. No certificate is deleted.' }
else {
    foreach ($certificate in $expired) {
        if ($PSCmdlet.ShouldProcess($certificate.Subject, 'Delete expired certificate')) {
            Remove-Item -LiteralPath $certificate.PSPath -Force
            "Deleted $($certificate.Subject)."
        }
    }
}
if (-not $NoGroupPolicy -and $PSCmdlet.ShouldProcess('Group Policy', 'Run gpupdate')) {
    gpupdate.exe /target:computer
    if ($LASTEXITCODE -ne 0) { throw "gpupdate failed with exit code $LASTEXITCODE." }
}
