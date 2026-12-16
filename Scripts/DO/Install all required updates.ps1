<#
.SYNOPSIS
    Installs all software updates that the client reports as required.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$updates = @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdate' -Filter 'ComplianceState = 0')
"Updates to install: $($updates.Count)."
foreach ($update in $updates) { "  $($update.ArticleID) $($update.Name)" }
if ($updates.Count -gt 0 -and $PSCmdlet.ShouldProcess("$($updates.Count) software updates", 'Install')) {
    $result = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdatesManager' -MethodName 'InstallUpdates' -Arguments @{ CCMUpdates = [ciminstance[]]$updates }
    "InstallUpdates returned $($result.ReturnValue)."
}
