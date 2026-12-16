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
    else {
        $setup = Join-Path -Path $env:windir -ChildPath 'ccmsetup\ccmsetup.exe'
        # Win32_Process.Create: a Start-Process child ends with the remote session.
        $started = Invoke-CimMethod -ClassName 'Win32_Process' -MethodName 'Create' -Arguments @{ CommandLine = ('"{0}" /AutoUpgrade' -f $setup) }
        if ($started.ReturnValue -ne 0) { throw "ccmsetup did not start (return value $($started.ReturnValue))." }
    }
    'Started the upgrade.'
}
