<#
.SYNOPSIS
    Restarts the device immediately. Unsaved work is lost.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Restart')) {
    shutdown.exe /r /f /t 5
    'The device restarts in 5 seconds.'
}
