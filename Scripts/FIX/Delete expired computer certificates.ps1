<#
.SYNOPSIS
    Deletes the expired certificates of the computer store.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$StorePath = 'Cert:\LocalMachine\My'
)

$ErrorActionPreference = 'Stop'
$expired = @(Get-ChildItem -LiteralPath $StorePath | Where-Object { $_.NotAfter -lt (Get-Date) })
"Expired certificates: $($expired.Count)."
foreach ($certificate in $expired) {
    "  $($certificate.Subject), expired $($certificate.NotAfter.ToString('yyyy-MM-dd'))"
    if ($PSCmdlet.ShouldProcess($certificate.Subject, 'Delete expired certificate')) {
        Remove-Item -LiteralPath $certificate.PSPath -Force
        "  Deleted $($certificate.Thumbprint)."
    }
}
