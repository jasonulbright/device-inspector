<#
.SYNOPSIS
    Writes the Windows Update log to a file.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$LogPath = (Join-Path -Path $env:windir -ChildPath 'Temp\WindowsUpdate.log')
)

$ErrorActionPreference = 'Stop'
"Log file: $LogPath."
if ($PSCmdlet.ShouldProcess($LogPath, 'Write the Windows Update log')) {
    $null = Get-WindowsUpdateLog -LogPath $LogPath *>&1
    "Written: $(Test-Path -LiteralPath $LogPath)."
}
