<#
.SYNOPSIS
    Shows the last start time of the device and how long it runs.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
$boot = (Get-CimInstance -ClassName 'Win32_OperatingSystem').LastBootUpTime
$up = (Get-Date) - $boot
'Last start: {0:yyyy-MM-dd HH:mm}. Running for {1} days {2} hours.' -f $boot, $up.Days, $up.Hours
