<#
.SYNOPSIS
    Starts ccmrepair.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$repair = Join-Path -Path $env:windir -ChildPath 'CCM\ccmrepair.exe'
if (-not (Test-Path -LiteralPath $repair)) { throw "$repair does not exist." }
if ($PSCmdlet.ShouldProcess($repair, 'Repair the client')) {
    # Win32_Process.Create: a Start-Process child ends with the remote session.
    $started = Invoke-CimMethod -ClassName 'Win32_Process' -MethodName 'Create' -Arguments @{ CommandLine = ('"{0}"' -f $repair) }
    if ($started.ReturnValue -ne 0) { throw "ccmrepair did not start (return value $($started.ReturnValue))." }
    'Started ccmrepair.'
}
