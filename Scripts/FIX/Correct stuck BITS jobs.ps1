<#
.SYNOPSIS
    Runs a temporary SYSTEM task that removes BITS jobs in transient error and resumes suspended jobs.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$TaskName = 'Device Inspector BITS repair'
)

$ErrorActionPreference = 'Stop'
"Firewall service: $((Get-Service -Name 'MpsSvc').Status)."
$command = "Get-BitsTransfer -AllUsers | Where-Object { `$_.JobState -eq 'TransientError' } | Remove-BitsTransfer; Get-BitsTransfer -AllUsers | Where-Object { `$_.JobState -eq 'Suspended' } | Resume-BitsTransfer -Asynchronous"
if ($PSCmdlet.ShouldProcess('BITS jobs of all users', 'Remove failed jobs and resume suspended jobs')) {
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -Command "{0}"' -f $command)
    $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $null = Register-ScheduledTask -TaskName $TaskName -Action $action -Principal $principal -Force
    try {
        Start-ScheduledTask -TaskName $TaskName
        $end = (Get-Date).AddSeconds(120)
        do { Start-Sleep -Seconds 2 } while ((Get-ScheduledTask -TaskName $TaskName).State -eq 'Running' -and (Get-Date) -lt $end)
        "Task result: $((Get-ScheduledTaskInfo -TaskName $TaskName).LastTaskResult)."
    } finally {
        Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false
    }
}
