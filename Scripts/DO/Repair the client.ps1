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
    Start-Process -FilePath $repair
    'Started ccmrepair.'
}
