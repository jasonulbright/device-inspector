# .SYNOPSIS
# Checks a pack folder without running it and writes a JSON report. The exit code is the result.
#
# .EXAMPLE
# .\Test-DeviceInspectorPackContent.ps1 -Path C:\Packs\Contoso -ReportPath C:\Packs\report.json
#
# # Exit code 0: passed. 1: problems. 2: the check did not run.
[CmdletBinding()]
param (
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter()][string]$ReportPath,
    [Parameter()][switch]$PolicyAbsent
)

Set-StrictMode -Version Latest
$strModule = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module'
foreach ($strFile in 'DeviceInspector.P23.PackTrust.ps1', 'DeviceInspector.P23.Pack.ps1', 'DeviceInspector.P23.Parameters.ps1', 'DeviceInspector.P23.Catalog.ps1') {
    . (Join-Path -Path $strModule -ChildPath $strFile)
}
try {
    $objReport = Test-DeviceInspectorPack -Path $Path -ReportPath $ReportPath -PolicyAbsent:$PolicyAbsent
} catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 2
}
$objReport
exit $objReport.ExitCode
