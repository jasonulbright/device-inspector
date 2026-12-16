<#
.SYNOPSIS
    Shows the operating system, version and update revision.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$system = Get-CimInstance -ClassName 'Win32_OperatingSystem'
$revision = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').UBR
"$($system.Caption) $($system.Version).$revision"
