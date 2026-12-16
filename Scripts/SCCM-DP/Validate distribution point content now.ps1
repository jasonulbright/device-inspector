<#
.SYNOPSIS
    Starts the content validation task of a distribution point.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$task = Get-ScheduledTask -TaskPath '\Microsoft\Configuration Manager\' -TaskName 'Content Validation' -ErrorAction SilentlyContinue
if ($null -eq $task) { throw 'The scheduled task "Content Validation" does not exist on this device.' }
"Task Content Validation: state $($task.State)."
if ($PSCmdlet.ShouldProcess('Content Validation', 'Start scheduled task')) {
    Start-ScheduledTask -InputObject $task
    'Started the task.'
}
