<#
.SYNOPSIS
    Shows the IP addresses of the enabled network adapters.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
foreach ($adapter in @(Get-CimInstance -ClassName 'Win32_NetworkAdapterConfiguration' -Filter 'IPEnabled = TRUE')) {
    '{0}: {1}' -f $adapter.Description, (@($adapter.IPAddress) -join ', ')
}
