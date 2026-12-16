<#
.SYNOPSIS
    Shows the PowerShell version of the device.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
'PowerShell {0} ({1})' -f $PSVersionTable.PSVersion, $PSVersionTable.PSEdition
