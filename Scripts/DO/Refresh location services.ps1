<#
.SYNOPSIS
    Makes the client refresh its site system locations.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$client = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
"Client version $($client.ClientVersion)."
foreach ($item in @(
        @{ Id = '{00000000-0000-0000-0000-000000000024}'; Name = 'Location services refresh' }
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
