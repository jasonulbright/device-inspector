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
"RebootBy now: $((Get-ItemProperty -LiteralPath $RebootKey).RebootBy)."
if ($PSCmdlet.ShouldProcess($RebootKey, 'Reset the countdown')) {
    Set-ItemProperty -LiteralPath $RebootKey -Name 'RebootBy' -Value ([int64]([datetime]::UtcNow.AddMinutes($Minutes) - [datetime]::new(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)).TotalSeconds)
    'Changed the restart data.'
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    Restart-Service -Name 'CcmExec' -Force
    'Restarted the SMS Agent Host service.'
}
