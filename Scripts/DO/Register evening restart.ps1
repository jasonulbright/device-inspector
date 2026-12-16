<#
.SYNOPSIS
    Creates a scheduled task that restarts the device once at the given time.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [ValidatePattern('^([01]\d|2[0-3]):[0-5]\d$')]
    [string]$Time = '20:00',

    [Parameter()]
    [string]$TaskName = 'Device Inspector restart'
)

$ErrorActionPreference = 'Stop'
$at = [datetime]::ParseExact($Time, 'HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
if ($at -le (Get-Date)) { $at = $at.AddDays(1) }
"The restart time is $($at.ToString('yyyy-MM-dd HH:mm'))."
if ($PSCmdlet.ShouldProcess($TaskName, 'Register a scheduled restart')) {
    $action = New-ScheduledTaskAction -Execute 'shutdown.exe' -Argument '/r /f /t 0'
    $trigger = New-ScheduledTaskTrigger -Once -At $at
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $null = Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Force
    "Registered the task $TaskName."
}
