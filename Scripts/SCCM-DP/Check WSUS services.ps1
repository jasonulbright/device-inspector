<#
.SYNOPSIS
    Starts the stopped services of a software update point and requests a start of the WSUS Control Manager.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$ThreadKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Components\SMS_EXECUTIVE\Threads\SMS_WSUS_CONTROL_MANAGER'
)

$ErrorActionPreference = 'Stop'
foreach ($name in 'WsusService', 'CcmExec', 'MSSQL$MICROSOFT##WID', 'W3SVC') {
    $service = Get-Service -Name $name -ErrorAction SilentlyContinue
    if (-not $service) { "$name : not installed."; continue }
    "$name : $($service.Status)."
    if ($service.Status -ne 'Running' -and $PSCmdlet.ShouldProcess($name, 'Start service')) {
        Start-Service -Name $name
        "$name : started."
    }
}
if ((Test-Path -LiteralPath $ThreadKey) -and $PSCmdlet.ShouldProcess('SMS_WSUS_CONTROL_MANAGER', 'Request a start')) {
    Set-ItemProperty -LiteralPath $ThreadKey -Name 'Requested Operation' -Value 'Start'
    'Requested a start of the WSUS Control Manager.'
}
