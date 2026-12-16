<#
.SYNOPSIS
    Ends a running ccmsetup process and restarts the ccmsetup service.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param ()

$ErrorActionPreference = 'Stop'
$running = @(Get-Process -Name 'ccmsetup' -ErrorAction SilentlyContinue)
$service = Get-Service -Name 'ccmsetup' -ErrorAction SilentlyContinue
"ccmsetup processes: $($running.Count). ccmsetup service: $(if ($service) { $service.Status } else { 'not installed' })."
foreach ($process in $running) {
    if ($PSCmdlet.ShouldProcess("ccmsetup process $($process.Id)", 'Stop')) { Stop-Process -Id $process.Id -Force }
}
if ($service -and $PSCmdlet.ShouldProcess('ccmsetup', 'Restart service')) {
    Restart-Service -Name 'ccmsetup' -Force
    'Restarted the ccmsetup service.'
}
