<#
.SYNOPSIS
    Starts the scheduled task ConfigMgr Client Health.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$task = Get-ScheduledTask -TaskPath '\' -TaskName 'ConfigMgr Client Health' -ErrorAction SilentlyContinue
if ($null -eq $task) { throw 'The scheduled task "ConfigMgr Client Health" does not exist on this device.' }
"Task ConfigMgr Client Health: state $($task.State)."
if ($PSCmdlet.ShouldProcess('ConfigMgr Client Health', 'Start scheduled task')) {
    Start-ScheduledTask -InputObject $task
    'Started the task.'
}
