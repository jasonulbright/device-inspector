<#
.SYNOPSIS
    Shows whether a maintenance window lets a program run now.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [ValidateRange(1, 9999)]
    [int]$Minutes = 5
)

$ErrorActionPreference = 'Stop'
$result = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ServiceWindowManager' -MethodName 'IsWindowAvailableNow' -Arguments @{ ServiceWindowType = [uint32]2; FallbackToAllProgramsWindow = $true; MaxRuntime = [uint32]$Minutes }
"A program can run now for $Minutes minutes: $($result.CanProgramRunNow) (return value $($result.ReturnValue))."
