<#
.SYNOPSIS
    Installs the software updates that are available to the client and have not started.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$updates = @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdate' | Where-Object { $_.EvaluationState -in 0, 1 })
"Updates to install: $($updates.Count)."
foreach ($update in $updates) { "  $($update.ArticleID) $($update.Name)" }
if ($updates.Count -gt 0 -and $PSCmdlet.ShouldProcess("$($updates.Count) software updates", 'Install')) {
    $result = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdatesManager' -MethodName 'InstallUpdates' -Arguments @{ CCMUpdates = [ciminstance[]]$updates }
    "InstallUpdates returned $($result.ReturnValue)."
}
