<#
.SYNOPSIS
    When updates wait for their turn, sets the local machine policy file aside, restarts the services, clears the server group lock and starts the update cycles.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$LogPath = (Join-Path -Path $env:windir -ChildPath 'CCM\Logs\UpdatesDeployment.log'),

    [Parameter()]
    [string]$PolicyFile = (Join-Path -Path $env:windir -ChildPath 'System32\GroupPolicy\Machine\Registry.pol'),

    [Parameter()]
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$found = (Test-Path -LiteralPath $LogPath) -and (Select-String -LiteralPath $LogPath -Pattern 'Waiting for turn to start updates' -SimpleMatch -Quiet)
"UpdatesDeployment.log reports waiting updates: $found."
if (-not $found -and -not $Force) { return }
if ((Test-Path -LiteralPath $PolicyFile) -and $PSCmdlet.ShouldProcess($PolicyFile, 'Rename the local policy file')) {
    Rename-Item -LiteralPath $PolicyFile -NewName ('Registry-{0}.old' -f (Get-Date).ToString('yyyyMMddHHmmss'))
}
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Restart services and start the update cycles')) {
    foreach ($namespace in 'root\ccm\Policy\Machine\RequestedConfig', 'root\ccm\Policy\Machine\ActualConfig') {
        Get-CimInstance -Namespace $namespace -ClassName 'CCM_PrePostActions' -ErrorAction SilentlyContinue | ForEach-Object { Remove-CimInstance -InputObject $_ }
    }
    Restart-Service -Name 'CcmExec' -Force
    Restart-Service -Name 'wuauserv' -Force
    foreach ($id in '012', '024', '023', '021', '022', '042', '113', '108') {
        try {
            $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = ('{{00000000-0000-0000-0000-000000000{0}}}' -f $id) }
        } catch {
            Write-Error -Message "Schedule ${id}: $($_.Exception.Message)" -ErrorAction Continue
        }
    }
    'Restarted the services and started the cycles.'
}
