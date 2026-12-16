<#
.SYNOPSIS
    Starts the client upgrade task. Runs ccmsetup with AutoUpgrade when the task does not exist.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$task = Get-ScheduledTask -TaskPath '\Microsoft\Configuration Manager\' -TaskName 'Configuration Manager Client Upgrade Task' -ErrorAction SilentlyContinue
"Upgrade task present: $($null -ne $task)."
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Upgrade the client')) {
    if ($task) { Start-ScheduledTask -InputObject $task }
    else { Start-Process -FilePath (Join-Path -Path $env:windir -ChildPath 'ccmsetup\ccmsetup.exe') -ArgumentList '/AutoUpgrade' }
    'Started the upgrade.'
}
