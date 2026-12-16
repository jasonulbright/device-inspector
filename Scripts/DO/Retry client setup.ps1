<#
.SYNOPSIS
    Starts the client setup retry task.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$task = Get-ScheduledTask -TaskPath '\Microsoft\Configuration Manager\' -TaskName 'Configuration Manager Client Retry Task' -ErrorAction SilentlyContinue
if ($null -eq $task) { throw 'The scheduled task "Configuration Manager Client Retry Task" does not exist on this device.' }
"Task Configuration Manager Client Retry Task: state $($task.State)."
if ($PSCmdlet.ShouldProcess('Configuration Manager Client Retry Task', 'Start scheduled task')) {
    Start-ScheduledTask -InputObject $task
    'Started the task.'
}
