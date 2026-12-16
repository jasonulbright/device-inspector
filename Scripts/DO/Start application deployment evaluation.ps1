<#
.SYNOPSIS
    Starts the application deployment cycles of the client. The client can then install or remove applications.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$client = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
"Client version $($client.ClientVersion)."
# The user policy schedule (122) is not here. SMS_Client.TriggerSchedule starts machine
# schedules only. Use User Policy Evaluation on the Deployments page.
foreach ($item in @(
        @{ Id = '{00000000-0000-0000-0000-000000000121}'; Name = 'Application deployment policy' }
        @{ Id = '{00000000-0000-0000-0000-000000000123}'; Name = 'Application global evaluation' }
    )) {
    if ($PSCmdlet.ShouldProcess($item.Name, 'Trigger client schedule')) {
        try {
            $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = $item.Id }
            "Triggered $($item.Name)."
        } catch {
            if ($null -ne $_.Exception.PSObject.Properties['NativeErrorCode'] -and [string]$_.Exception.NativeErrorCode -eq 'NotFound') {
                "The client has no schedule for $($item.Name)."
                continue
            }
            Write-Error -Message "$($item.Name): $($_.Exception.Message)" -ErrorAction Continue
        }
    }
}
