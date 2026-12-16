<#
.SYNOPSIS
    Deletes SMSCFG.ini and the client certificates so that the client registers again as new.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$ConfigFile = (Join-Path -Path $env:windir -ChildPath 'SMSCFG.ini')
)

$ErrorActionPreference = 'Stop'
$certificates = @(Get-ChildItem -LiteralPath 'Cert:\LocalMachine\SMS' -ErrorAction SilentlyContinue)
"SMSCFG.ini present: $(Test-Path -LiteralPath $ConfigFile). Client certificates: $($certificates.Count)."
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Reset the client identity')) {
    try {
        Stop-Service -Name 'CcmExec' -Force
        if (Test-Path -LiteralPath $ConfigFile) { Remove-Item -LiteralPath $ConfigFile -Force }
        foreach ($certificate in $certificates) { Remove-Item -LiteralPath $certificate.PSPath -Force }
    } finally {
        Start-Service -Name 'CcmExec'
    }
    'Deleted the identity and started the SMS Agent Host service.'
}
