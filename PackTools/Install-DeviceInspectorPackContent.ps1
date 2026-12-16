# .SYNOPSIS
# Installs or replaces a pack that the machine policy trusts. Run with administrator rights.
#
# .EXAMPLE
# .\Install-DeviceInspectorPackContent.ps1 -Source \\server\share\Contoso
#
# # Copies the verified pack to ProgramData\DeviceInspector\Packs.
[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter()][string]$PackRoot
)

Set-StrictMode -Version Latest
$strModule = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module'
foreach ($strFile in 'DeviceInspector.P23.PackTrust.ps1', 'DeviceInspector.P23.Pack.ps1', 'DeviceInspector.P23.Parameters.ps1', 'DeviceInspector.P23.Catalog.ps1') {
    . (Join-Path -Path $strModule -ChildPath $strFile)
}
Install-DeviceInspectorPack -Source $Source -PackRoot $PackRoot
