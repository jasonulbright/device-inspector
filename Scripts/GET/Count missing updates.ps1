<#
.SYNOPSIS
    Counts the software updates that the client reports as missing.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$updates = @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdate' -Filter 'ComplianceState = 0')
"Missing updates: $($updates.Count)."
