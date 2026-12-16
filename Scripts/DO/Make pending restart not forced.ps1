<#
.SYNOPSIS
    Removes the restart deadline from the pending restart data and restarts the agent.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$RebootKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Reboot Management\RebootData',

    [Parameter()]
    [switch]$NoServiceRestart
)

$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $RebootKey)) { 'The client has no pending restart data.'; return }
# The key can exist with no restart. Without a deadline there is nothing to change, and a
# new deadline would force a restart that the client did not ask for.
$data = Get-ItemProperty -LiteralPath $RebootKey
$rebootBy = if ($data -and $data.PSObject.Properties['RebootBy']) { [int64]$data.RebootBy } else { 0 }
if ($rebootBy -le 0) {
    if ($data -and $data.PSObject.Properties['RebootBy']) {
        'The restart data has no deadline. Nothing changed by this run. If an earlier run removed the deadline and did not restart the service, restart the SMS Agent Host service.'
    } else {
        'The client has no pending restart with a deadline. Nothing changed.'
    }
    return
}
"RebootBy now: $rebootBy."
if ($PSCmdlet.ShouldProcess($RebootKey, 'Remove the restart deadline')) {
    Set-ItemProperty -LiteralPath $RebootKey -Name 'RebootBy' -Value ([int64]0)
    'Changed the restart data.'
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    try {
        Restart-Service -Name 'CcmExec' -Force
    } catch {
        'The service did not restart. Restart the SMS Agent Host service to finish the change.'
        throw
    }
    'Restarted the SMS Agent Host service.'
}
