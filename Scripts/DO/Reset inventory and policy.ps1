<#
.SYNOPSIS
    Deletes the inventory status of the client, purges policy and starts the inventory, policy and update cycles.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$status = @(Get-CimInstance -Namespace 'root\ccm\invagt' -ClassName 'InventoryActionStatus' | Where-Object { $_.InventoryActionID -match '^\{0{8}-0{4}-0{4}-0{4}-0{11}[123]\}$' })
"Inventory status records: $($status.Count)."
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Delete inventory status and purge policy')) {
    foreach ($record in $status) { Remove-CimInstance -InputObject $record }
    $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'ResetPolicy' -Arguments @{ uFlags = [uint32]1 }
    foreach ($id in '001', '002', '003', '021', '022', '040', '108', '113', '112', '111') {
        try {
            $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = ('{{00000000-0000-0000-0000-000000000{0}}}' -f $id) }
        } catch {
            Write-Error -Message "Schedule ${id}: $($_.Exception.Message)" -ErrorAction Continue
        }
    }
    (New-Object -ComObject 'Microsoft.CCM.UpdatesStore').RefreshServerComplianceState()
    Start-Process -FilePath (Join-Path -Path $env:windir -ChildPath 'CCM\ccmeval.exe')
    'Reset the inventory and policy state and started the cycles.'
}
