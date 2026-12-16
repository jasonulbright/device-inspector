<#
.SYNOPSIS
    Restarts the SMS Agent Host service.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
"CcmExec: $((Get-Service -Name 'CcmExec').Status)."
if ($PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    Restart-Service -Name 'CcmExec' -Force
    'Restarted the SMS Agent Host service.'
}
