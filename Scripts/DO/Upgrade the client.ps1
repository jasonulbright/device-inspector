<#
.SYNOPSIS
    Starts the client upgrade task of Configuration Manager.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$task = Get-ScheduledTask -TaskPath '\Microsoft\Configuration Manager\' -TaskName 'Configuration Manager Client Upgrade Task' -ErrorAction SilentlyContinue
if ($null -eq $task) { throw 'The scheduled task "Configuration Manager Client Upgrade Task" does not exist on this device.' }
"Task Configuration Manager Client Upgrade Task: state $($task.State)."
if ($PSCmdlet.ShouldProcess('Configuration Manager Client Upgrade Task', 'Start scheduled task')) {
    Start-ScheduledTask -InputObject $task
    'Started the task.'
}
