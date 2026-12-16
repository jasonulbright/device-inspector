<#
.SYNOPSIS
    Starts the restart countdown of the client again and restarts the agent.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $true)]
    [ValidateRange(1, 10080)]
    [int]$Minutes,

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
if ($rebootBy -le 0) { 'The client has no pending restart with a deadline. Nothing changed.'; return }
"RebootBy now: $rebootBy."
if ($PSCmdlet.ShouldProcess($RebootKey, 'Reset the countdown')) {
    Set-ItemProperty -LiteralPath $RebootKey -Name 'RebootBy' -Value ([int64]([datetime]::UtcNow.AddMinutes($Minutes) - [datetime]::new(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)).TotalSeconds)
    'Changed the restart data.'
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    Restart-Service -Name 'CcmExec' -Force
    'Restarted the SMS Agent Host service.'
}
