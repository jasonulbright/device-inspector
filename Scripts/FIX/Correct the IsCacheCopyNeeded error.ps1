<#
.SYNOPSIS
    Deletes the stored cache callback value when CAS.log reports the error, restarts the agent and installs required updates.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$LogPath = (Join-Path -Path $env:windir -ChildPath 'CCM\Logs\CAS.log'),

    [Parameter()]
    [string]$KeyPath = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Software Distribution',

    [Parameter()]
    [switch]$NoServiceRestart,

    [Parameter()]
    [switch]$NoUpdateInstall
)

$ErrorActionPreference = 'Stop'
$found = (Test-Path -LiteralPath $LogPath) -and (Select-String -LiteralPath $LogPath -Pattern 'IsCacheCopyNeeded' -SimpleMatch -Quiet)
"CAS.log reports the error: $found."
if ($found) {
    $value = Get-ItemProperty -LiteralPath $KeyPath -Name 'IsCacheCopyNeededCallBack' -ErrorAction SilentlyContinue
    if ($value -and $PSCmdlet.ShouldProcess($KeyPath, 'Delete IsCacheCopyNeededCallBack')) {
        Remove-ItemProperty -LiteralPath $KeyPath -Name 'IsCacheCopyNeededCallBack'
        'Deleted the value.'
    }
    if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
        Restart-Service -Name 'CcmExec' -Force
        'Restarted the SMS Agent Host service.'
    }
}
if ($NoUpdateInstall) { return }
$updates = @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdate' -Filter 'ComplianceState = 0')
"Updates to install: $($updates.Count)."
foreach ($update in $updates) { "  $($update.ArticleID) $($update.Name)" }
if ($updates.Count -gt 0 -and $PSCmdlet.ShouldProcess("$($updates.Count) software updates", 'Install')) {
    $result = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdatesManager' -MethodName 'InstallUpdates' -Arguments @{ CCMUpdates = [ciminstance[]]$updates }
    "InstallUpdates returned $($result.ReturnValue)."
}
