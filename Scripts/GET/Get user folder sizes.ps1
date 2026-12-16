<#
.SYNOPSIS
    Shows the size of each user profile folder.
#>
[CmdletBinding()]
param (
    [Parameter()]
    [string]$Root = ($env:SystemDrive + '\Users')
)

$ErrorActionPreference = 'Stop'
foreach ($folder in @(Get-ChildItem -LiteralPath $Root -Directory -Force)) {
    if ($folder.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { continue }
    $size = (Get-ChildItem -LiteralPath $folder.FullName -File -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
    '{0:N1} MB {1}' -f ($size / 1MB), $folder.FullName
}
