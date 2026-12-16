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
if ($PSCmdlet.ShouldProcess('all sessions', 'Show message')) {
    msg.exe * /time:600 $Message
}
if ($RestartAfterMinutes -gt 0 -and $PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Restart in $RestartAfterMinutes minutes")) {
    shutdown.exe /r /t ($RestartAfterMinutes * 60) /c $Message
    "The device restarts in $RestartAfterMinutes minutes."
}
