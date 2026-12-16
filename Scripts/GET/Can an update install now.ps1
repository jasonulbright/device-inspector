<#
.SYNOPSIS
    Shows whether a maintenance window lets a software update install now.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidateRange(1, 9999)]
    [int]$Minutes = 30
)

$ErrorActionPreference = 'Stop'
$result = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ServiceWindowManager' -MethodName 'IsWindowAvailableNow' -Arguments @{ ServiceWindowType = [uint32]4; FallbackToAllProgramsWindow = $true; MaxRuntime = [uint32]$Minutes }
"A software update can run now for $Minutes minutes: $($result.CanProgramRunNow) (return value $($result.ReturnValue))."
