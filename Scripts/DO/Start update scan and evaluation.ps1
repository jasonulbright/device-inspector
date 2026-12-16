<#
.SYNOPSIS
    Starts a software update scan and the deployment evaluation. The client can then install updates.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$client = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
"Client version $($client.ClientVersion)."
foreach ($item in @(
        @{ Id = '{00000000-0000-0000-0000-000000000113}'; Name = 'Scan by update source' }
        @{ Id = '{00000000-0000-0000-0000-000000000108}'; Name = 'Software updates deployment evaluation' }
    )) {
    if ($PSCmdlet.ShouldProcess($item.Name, 'Trigger client schedule')) {
        try {
            $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = $item.Id }
            "Triggered $($item.Name)."
        } catch {
            Write-Error -Message "$($item.Name): $($_.Exception.Message)" -ErrorAction Continue
        }
    }
}
