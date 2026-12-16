<#
.SYNOPSIS
    Shows which parts of Windows and the client wait for a restart.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$manager = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
$active = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ActiveComputerName').ComputerName
$next = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName').ComputerName
"Component Based Servicing: $(Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')"
"Windows Update: $(Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')"
"File rename: $(@($manager.PendingFileRenameOperations | Where-Object { $_ }).Count -gt 0)"
"Computer rename: $($active -ne $next)"
try {
    $client = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUtilities' -MethodName 'DetermineIfRebootPending'
    "Configuration Manager client: $([bool]($client.RebootPending -or $client.IsHardRebootPending))"
} catch {
    'Configuration Manager client: not available'
}
