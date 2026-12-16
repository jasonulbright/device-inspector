<#
.SYNOPSIS
    Deletes the pre and post action policy of a server group from the client policy.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string[]]$PolicyNamespace = @('root\ccm\Policy\Machine\RequestedConfig', 'root\ccm\Policy\Machine\ActualConfig'),

    [Parameter()]
    [string]$ClassName = 'CCM_PrePostActions'
)

$ErrorActionPreference = 'Stop'
foreach ($namespace in $PolicyNamespace) {
    $items = @(Get-CimInstance -Namespace $namespace -ClassName $ClassName -ErrorAction SilentlyContinue)
    "$namespace : $($items.Count) instances of $ClassName."
    foreach ($item in $items) {
        if ($PSCmdlet.ShouldProcess("$namespace $ClassName", 'Delete policy instance')) { Remove-CimInstance -InputObject $item; 'Deleted one instance.' }
    }
}
