<#
.SYNOPSIS
    Shows a restart message to the users. Restarts the device after a countdown when a number of minutes is given.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$Message = 'Your computer must restart. Save your work and restart as soon as you can.',

    [Parameter()]
    [ValidateRange(0, 1440)]
    [int]$RestartAfterMinutes = 0
)

$ErrorActionPreference = 'Stop'
"Message: $Message"
$messageCode = 0
if ($PSCmdlet.ShouldProcess('all sessions', 'Show message')) {
    # msg.exe writes to stderr when no user is signed in. The restart must still be planned.
    $ErrorActionPreference = 'Continue'
    $null = msg.exe * /time:600 $Message 2>&1
    $messageCode = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
}
if ($RestartAfterMinutes -gt 0 -and $PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Restart in $RestartAfterMinutes minutes")) {
    shutdown.exe /r /t ($RestartAfterMinutes * 60) /c $Message
    if ($LASTEXITCODE -ne 0) { throw "shutdown.exe failed with exit code $LASTEXITCODE." }
    "The device restarts in $RestartAfterMinutes minutes."
}
if ($messageCode) { throw "msg.exe did not show the message (exit code $messageCode)." }
