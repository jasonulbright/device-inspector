<#
.SYNOPSIS
    Starts the application deployment cycles of the client. The client can then install or remove applications.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$client = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
"Client version $($client.ClientVersion)."
foreach ($item in @(
        @{ Id = '{00000000-0000-0000-0000-000000000121}'; Name = 'Application deployment policy' }
        @{ Id = '{00000000-0000-0000-0000-000000000122}'; Name = 'Application user policy' }
        @{ Id = '{00000000-0000-0000-0000-000000000123}'; Name = 'Application global evaluation' }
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
