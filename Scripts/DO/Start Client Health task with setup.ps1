<#
.SYNOPSIS
    Starts the scheduled task ConfigMgr Client Health. Registers it from a task XML file when it does not exist.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$TaskName = 'ConfigMgr Client Health',

    [Parameter()]
    [string]$TaskXmlPath
)

$ErrorActionPreference = 'Stop'
$task = Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
if ($null -eq $task) {
    if (-not $TaskXmlPath) { throw "The task $TaskName does not exist. Give -TaskXmlPath with the task XML file." }
    "The task $TaskName does not exist. Source: $TaskXmlPath."
    if ($PSCmdlet.ShouldProcess($TaskName, 'Register scheduled task')) {
        $task = Register-ScheduledTask -TaskName $TaskName -Xml (Get-Content -LiteralPath $TaskXmlPath -Raw)
        "Registered the task $TaskName."
    }
}
if ($null -ne $task -and $PSCmdlet.ShouldProcess($TaskName, 'Start scheduled task')) {
    Start-ScheduledTask -InputObject $task
    'Started the task.'
}
