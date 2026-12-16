<#
.SYNOPSIS
    Shows the model of the device.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$system = Get-CimInstance -ClassName 'Win32_ComputerSystem'
if ($system.Manufacturer -eq 'LENOVO') { (Get-CimInstance -ClassName 'Win32_ComputerSystemProduct').Version } else { $system.Model }
