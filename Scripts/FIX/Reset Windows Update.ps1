<#
.SYNOPSIS
    Stops the update services, renames the download and catalog folders, removes the WSUS client ID and starts the services again.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$services = 'BITS', 'wuauserv', 'appidsvc', 'cryptsvc'
foreach ($name in $services) { "$name : $((Get-Service -Name $name -ErrorAction SilentlyContinue).Status)." }
$stamp = (Get-Date).ToString('yyyyMMddHHmmss')
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Reset Windows Update')) {
    foreach ($name in $services) { Stop-Service -Name $name -Force -ErrorAction SilentlyContinue }
    try {
        foreach ($folder in (Join-Path -Path $env:windir -ChildPath 'SoftwareDistribution'), (Join-Path -Path $env:windir -ChildPath 'System32\catroot2')) {
            if (Test-Path -LiteralPath $folder) { Rename-Item -LiteralPath $folder -NewName ('{0}.{1}' -f (Split-Path -Path $folder -Leaf), $stamp) }
        }
        $key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate'
        foreach ($value in 'SusClientId', 'SusClientIdValidation') {
            Remove-ItemProperty -LiteralPath $key -Name $value -ErrorAction SilentlyContinue
        }
    } finally {
        foreach ($name in 'cryptsvc', 'appidsvc', 'BITS', 'wuauserv') { Start-Service -Name $name -ErrorAction SilentlyContinue }
    }
    'Reset Windows Update.'
}
