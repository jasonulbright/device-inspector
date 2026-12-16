<#
.SYNOPSIS
    Shows the charge and capacity of each battery.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$batteries = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryStatus' -ErrorAction SilentlyContinue)
if ($batteries.Count -eq 0) { 'The device reports no battery.'; return }
$full = @(Get-CimInstance -Namespace 'root\wmi' -ClassName 'BatteryFullChargedCapacity' -ErrorAction SilentlyContinue)
$design = @(Get-CimInstance -ClassName 'Win32_PortableBattery' -ErrorAction SilentlyContinue)
for ($i = 0; $i -lt $batteries.Count; $i++) {
    'Battery {0}: charging {1}, on AC power {2}, remaining {3} mWh, full charge {4} mWh, design {5} mWh.' -f ($i + 1), $batteries[$i].Charging, $batteries[$i].PowerOnline, $batteries[$i].RemainingCapacity, $(if ($i -lt $full.Count) { $full[$i].FullChargedCapacity }), $(if ($i -lt $design.Count) { $design[$i].DesignCapacity })
}
