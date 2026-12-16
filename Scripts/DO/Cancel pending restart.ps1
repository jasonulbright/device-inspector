<#
.SYNOPSIS
    Deletes the pending restart data of the client, stops a counting Windows shutdown and restarts the agent.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$RebootKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Reboot Management\RebootData',

    [Parameter()]
    [string]$UpdateRebootKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Updates Management\Handler\UpdatesRebootStatus',

    [Parameter()]
    [switch]$NoServiceRestart
)

$ErrorActionPreference = 'Stop'
foreach ($key in @($RebootKey, $UpdateRebootKey)) {
    "Restart data $key present: $(Test-Path -LiteralPath $key)."
    if ((Test-Path -LiteralPath $key) -and $PSCmdlet.ShouldProcess($key, 'Delete restart data')) {
        Remove-Item -LiteralPath $key -Recurse -Force
        "Deleted $key."
    }
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Stop a counting shutdown')) {
    shutdown.exe /a 2>$null
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    Restart-Service -Name 'CcmExec' -Force
    'Restarted the SMS Agent Host service.'
}
