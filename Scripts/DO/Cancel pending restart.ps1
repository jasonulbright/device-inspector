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
$failure = ''
foreach ($key in @($RebootKey, $UpdateRebootKey)) {
    "Restart data $key present: $(Test-Path -LiteralPath $key)."
    if ((Test-Path -LiteralPath $key) -and $PSCmdlet.ShouldProcess($key, 'Delete restart data')) {
        Remove-Item -LiteralPath $key -Recurse -Force
        "Deleted $key."
    }
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Stop a counting shutdown')) {
    # shutdown.exe writes to stderr when no shutdown counts down (exit code 1116). That is no error.
    $ErrorActionPreference = 'Continue'
    $null = shutdown.exe /a 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($code -eq 0) { 'Stopped the counting shutdown.' }
    elseif ($code -eq 1116) { 'No shutdown counts down.' }
    else { $failure = "shutdown.exe /a failed with exit code $code." }
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    Restart-Service -Name 'CcmExec' -Force
    'Restarted the SMS Agent Host service.'
}
if ($failure) { throw $failure }
