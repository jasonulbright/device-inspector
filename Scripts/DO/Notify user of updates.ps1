<#
.SYNOPSIS
    Shows a message to the users when software updates are waiting.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$updates = @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdate')
"Updates waiting: $($updates.Count)."
if ($updates.Count -eq 0) { return }
$deadline = @($updates | Where-Object { $_.Deadline } | Sort-Object -Property Deadline | Select-Object -First 1)
$message = 'Software updates are ready to install.'
if ($deadline.Count -gt 0) { $message = '{0} They install automatically on {1:yyyy-MM-dd HH:mm}.' -f $message, $deadline[0].Deadline }
"Message: $message"
if ($PSCmdlet.ShouldProcess('all sessions', 'Show message')) {
    msg.exe * /time:600 $message
    if ($LASTEXITCODE -ne 0) { throw "msg.exe did not show the message (exit code $LASTEXITCODE)." }
}
