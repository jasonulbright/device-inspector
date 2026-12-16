<#
.SYNOPSIS
    Shows the free space of each fixed disk.
#>
[CmdletBinding()]
param ()

$ErrorActionPreference = 'Stop'
foreach ($disk in @(Get-CimInstance -ClassName 'Win32_LogicalDisk' -Filter 'DriveType = 3')) {
    '{0} {1:N1} GB free of {2:N1} GB' -f $disk.DeviceID, ($disk.FreeSpace / 1GB), ($disk.Size / 1GB)
}
