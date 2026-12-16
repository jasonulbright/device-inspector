<#
.SYNOPSIS
    Runs ccmrepair when the client has fewer database files than expected.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [int]$MinimumFiles = 7
)

$ErrorActionPreference = 'Stop'
$path = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\SMS\Client\Configuration\Client Properties').'Local SMS Path'
$files = @(Get-ChildItem -LiteralPath $path -Filter '*.sdf')
"Client database files: $($files.Count). Expected: $MinimumFiles or more."
if ($files.Count -ge $MinimumFiles) { 'The database files are present.'; return }
$repair = Join-Path -Path $path -ChildPath 'ccmrepair.exe'
if ($PSCmdlet.ShouldProcess($repair, 'Repair the client')) {
    Start-Process -FilePath $repair
    'Started ccmrepair.'
}
