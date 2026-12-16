<#
.SYNOPSIS
    Resets BranchCache to distributed cache mode when its service does not run, and requests policy again.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$service = Get-Service -Name 'PeerDistSvc' -ErrorAction SilentlyContinue
if (-not $service) { 'BranchCache is not installed on this device.'; return }
"BranchCache service: $($service.Status)."
if ($service.Status -eq 'Running' -and -not $Force) { 'The service runs. Nothing to correct.'; return }
if ($PSCmdlet.ShouldProcess('BranchCache', 'Reset and enable distributed cache mode')) {
    Reset-BC -Force
    Enable-BCDistributed -Force
    foreach ($id in '024', '023', '021', '108') {
        try {
            $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = ('{{00000000-0000-0000-0000-000000000{0}}}' -f $id) }
        } catch {
            Write-Error -Message "Schedule ${id}: $($_.Exception.Message)" -ErrorAction Continue
        }
    }
    'Reset BranchCache.'
}
