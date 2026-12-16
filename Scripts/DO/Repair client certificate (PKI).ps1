<#
.SYNOPSIS
    Shows the client authentication certificates. Deletes the client key file and restarts the agent when the log reports a missing certificate.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$LogDirectory = (Join-Path -Path $env:windir -ChildPath 'CCM\Logs')
)

$ErrorActionPreference = 'Stop'
$now = Get-Date
foreach ($certificate in @(Get-ChildItem -Path 'Cert:\LocalMachine\My')) {
    if (@($certificate.EnhancedKeyUsageList.ObjectId) -contains '1.3.6.1.5.5.7.3.2') {
        'Client authentication certificate: issuer {0}, expires {1:yyyy-MM-dd}, expired {2}.' -f $certificate.Issuer, $certificate.NotAfter, ($certificate.NotAfter -lt $now)
    }
}
$log = Join-Path -Path $LogDirectory -ChildPath 'ClientIDManagerStartup.log'
$missing = $false
$rejected = $false
if (Test-Path -LiteralPath $log) {
    $missing = Select-String -LiteralPath $log -Pattern 'Failed to find the certificate in the store' -SimpleMatch -Quiet
    $rejected = Select-String -LiteralPath $log -Pattern '[RegTask] - Server rejected registration 3' -SimpleMatch -Quiet
}
if ($rejected) { 'The site rejected the registration of this client. This script does not correct that.' }
if (-not $missing) { 'The log reports no missing client certificate.'; return }
'The log reports a missing client certificate.'
$machineGuid = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Cryptography').MachineGuid
$keyFile = Join-Path -Path $env:ProgramData -ChildPath ('Microsoft\Crypto\RSA\MachineKeys\19c5cf9c7b5dc9de3e548adb70398402_{0}' -f $machineGuid)
"Key file of the client: present = $(Test-Path -LiteralPath $keyFile)."
if ($PSCmdlet.ShouldProcess($keyFile, 'Delete the client key file and restart CcmExec')) {
    try {
        Stop-Service -Name 'CcmExec' -Force
        if (Test-Path -LiteralPath $keyFile) { Remove-Item -LiteralPath $keyFile -Force }
        # A log viewer can hold the file. The rename only keeps the old lines apart.
        try {
            Rename-Item -LiteralPath $log -NewName ('ClientIDManagerStartup-{0}.log' -f (Get-Date).ToString('yyyyMMddHHmmss'))
        } catch {
            "The log was not renamed: $($_.Exception.Message)"
        }
    } finally {
        Start-Service -Name 'CcmExec'
    }
    'Deleted the key file and started the SMS Agent Host service.'
}
