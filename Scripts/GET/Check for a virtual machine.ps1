<#
.SYNOPSIS
    Shows the manufacturer and model, and whether the device is a virtual machine.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$system = Get-CimInstance -ClassName 'Win32_ComputerSystem'
$virtual = "$($system.Manufacturer) $($system.Model)" -match 'Virtual|VMware|KVM|QEMU|Xen|HVM'
"Manufacturer: $($system.Manufacturer). Model: $($system.Model). Virtual machine: $virtual."
