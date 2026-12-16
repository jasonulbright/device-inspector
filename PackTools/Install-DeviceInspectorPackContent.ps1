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
Import-Module -Name (Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
Install-DeviceInspectorPack -Source $Source -PackRoot $PackRoot
