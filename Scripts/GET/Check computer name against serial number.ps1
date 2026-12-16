<#
.SYNOPSIS
    Compares the computer name with the BIOS serial number.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$serial = (Get-CimInstance -ClassName 'Win32_BIOS').SerialNumber
"Computer name: $env:COMPUTERNAME. Serial number: $serial. Equal: $($serial -eq $env:COMPUTERNAME)."
