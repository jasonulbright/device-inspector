<#
.SYNOPSIS
    Shows the Active Directory site of the device.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$site = nltest.exe /dsgetsite
"Active Directory site: $(@($site)[0])"
