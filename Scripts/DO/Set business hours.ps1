<#
.SYNOPSIS
    Sets the business hours of the client.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [ValidateRange(0, 23)]
    [int]$StartHour = 8,

    [Parameter()]
    [ValidateRange(0, 23)]
    [int]$EndHour = 17,

    [Parameter()]
    [ValidateRange(1, 127)]
    [int]$WorkingDays = 62
)

$ErrorActionPreference = 'Stop'
$current = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUXSettings' -MethodName 'GetBusinessHours' -WhatIf:$false
"Business hours now: $($current.StartTime) to $($current.EndTime), working days mask $($current.WorkingDays)."
if ($PSCmdlet.ShouldProcess("$StartHour to $EndHour, days $WorkingDays", 'Set business hours')) {
    $result = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUXSettings' -MethodName 'SetBusinessHours' -Arguments @{ StartTime = [uint32]$StartHour; EndTime = [uint32]$EndHour; WorkingDays = [uint32]$WorkingDays }
    "SetBusinessHours returned $($result.ReturnValue)."
}
