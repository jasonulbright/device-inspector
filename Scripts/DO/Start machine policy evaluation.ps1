<#
.SYNOPSIS
    Requests, evaluates and cleans up machine policy.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$client = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
"Client version $($client.ClientVersion)."
foreach ($item in @(
        @{ Id = '{00000000-0000-0000-0000-000000000021}'; Name = 'Machine policy request' }
        @{ Id = '{00000000-0000-0000-0000-000000000022}'; Name = 'Machine policy evaluation' }
        @{ Id = '{00000000-0000-0000-0000-000000000040}'; Name = 'Machine policy cleanup' }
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
