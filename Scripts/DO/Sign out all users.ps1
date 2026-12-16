<#
.SYNOPSIS
    Signs out every user session of the device.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$sessions = @(foreach ($line in @(quser.exe 2>$null)) {
        if ($line -match '\s(\d+)\s+(Active|Disc)') { [int]$Matches[1] }
    })
"User sessions: $($sessions.Count)."
foreach ($id in $sessions) {
    if ($PSCmdlet.ShouldProcess("session $id", 'Sign out')) {
        logoff.exe $id
        "Signed out session $id."
    }
}
