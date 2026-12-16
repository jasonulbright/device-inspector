<#
.SYNOPSIS
    Enables wake on magic packet on the physical network adapters.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$adapters = @(Get-NetAdapter -Physical)
foreach ($adapter in $adapters) {
    $power = Get-NetAdapterPowerManagement -Name $adapter.Name -ErrorAction SilentlyContinue
    if (-not $power) { "$($adapter.Name): no power management settings."; continue }
    "$($adapter.Name): wake on magic packet is $($power.WakeOnMagicPacket)."
    if ("$($power.WakeOnMagicPacket)" -eq 'Disabled' -and $PSCmdlet.ShouldProcess($adapter.Name, 'Enable wake on magic packet')) {
        Set-NetAdapterPowerManagement -Name $adapter.Name -WakeOnMagicPacket Enabled -NoRestart
        "$($adapter.Name): enabled. It applies after the next restart of the adapter."
    }
}
"Physical adapters: $($adapters.Count)."
