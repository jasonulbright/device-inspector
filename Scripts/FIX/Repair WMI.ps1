<#
.SYNOPSIS
    Verifies the WMI repository and salvages it when it is not consistent.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$verify = (winmgmt.exe /verifyrepository) -join ' '
$consistent = $LASTEXITCODE -eq 0 -and $verify -notmatch 'inconsistent'
"Repository check: $verify"
if ($consistent -and -not $Force) { 'The repository is consistent. Nothing to repair.'; return }
if ($PSCmdlet.ShouldProcess('WMI repository', 'Salvage')) {
    try {
        Stop-Service -Name 'CcmExec' -Force -ErrorAction SilentlyContinue
        winmgmt.exe /salvagerepository
        $code = $LASTEXITCODE
        Start-Service -Name 'Winmgmt'
    } finally {
        Start-Service -Name 'CcmExec' -ErrorAction SilentlyContinue
    }
    if ($code -ne 0) { throw "winmgmt /salvagerepository failed with exit code $code." }
    'Salvaged the repository and started the services.'
}
