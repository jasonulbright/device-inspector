<#
.SYNOPSIS
    Signs out every user session of the device.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
# The sessions that run a Windows shell. This does not depend on the language of Windows.
$sessions = @(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue | ForEach-Object { [int]$_.SessionId } | Sort-Object -Unique)
"User sessions: $($sessions.Count)."
foreach ($id in $sessions) {
    if ($PSCmdlet.ShouldProcess("session $id", 'Sign out')) {
        logoff.exe $id
        if ($LASTEXITCODE -ne 0) { throw "logoff.exe failed for session $id with exit code $LASTEXITCODE." }
        "Signed out session $id."
    }
}
