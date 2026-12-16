<#
.SYNOPSIS
    Sends the update compliance state to the site, counts the required updates and installs the ones that have not started.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$updates = @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdate' -Filter 'ComplianceState = 0')
$restart = @($updates | Where-Object { $_.EvaluationState -in 8, 9, 10 })
$pending = @($updates | Where-Object { $_.EvaluationState -in 0, 1 })
"Required: $($updates.Count). Not started: $($pending.Count). Waiting for a restart: $($restart.Count)."
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Send the compliance state')) {
    (New-Object -ComObject 'Microsoft.CCM.UpdatesStore').RefreshServerComplianceState()
}
if ($pending.Count -gt 0 -and $PSCmdlet.ShouldProcess("$($pending.Count) software updates", 'Install')) {
    $result = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdatesManager' -MethodName 'InstallUpdates' -Arguments @{ CCMUpdates = [ciminstance[]]$pending }
    "InstallUpdates returned $($result.ReturnValue)."
}
