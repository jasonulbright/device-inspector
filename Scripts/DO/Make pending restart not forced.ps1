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
"RebootBy now: $((Get-ItemProperty -LiteralPath $RebootKey).RebootBy)."
if ($PSCmdlet.ShouldProcess($RebootKey, 'Remove the restart deadline')) {
    Set-ItemProperty -LiteralPath $RebootKey -Name 'RebootBy' -Value ([int64]0)
    'Changed the restart data.'
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    Restart-Service -Name 'CcmExec' -Force
    'Restarted the SMS Agent Host service.'
}
