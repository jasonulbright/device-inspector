<#
.SYNOPSIS
    Runs gpupdate for the computer.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
if ($PSCmdlet.ShouldProcess('Group Policy', 'Run gpupdate')) {
    gpupdate.exe /target:computer
}
