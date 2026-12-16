<#
.SYNOPSIS
    Deletes temporary files, dumps, old logs, error reports and recycle bin content.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$Root = ($env:SystemDrive + '\'),

    [Parameter()]
    [ValidateRange(0, 3650)]
    [int]$OlderThanDays = 15
)

$ErrorActionPreference = 'Stop'
$folders = 'Users\*\AppData\Local\Temp', 'Users\*\AppData\Local\CrashDumps', 'Users\*\AppData\Local\Microsoft\Windows\WER', 'Windows\Temp', 'Windows\CCM\Temp', 'ProgramData\Microsoft\Windows\WER\ReportQueue', 'ProgramData\Microsoft\Windows\WER\Temp', '$Recycle.Bin'
$old = 'Windows\SoftwareDistribution\Download', 'inetpub\logs\LogFiles'
$logs = 'Windows\Debug\*.log', 'Windows\security\logs\*.log', 'Windows\Logs\CBS\*.log', 'Windows\Logs\DISM\*.log', 'Windows\Logs\DPX\*.log', 'Windows\*.dmp'
$items = @(
    foreach ($relative in $folders) {
        foreach ($folder in @(Get-Item -Path (Join-Path -Path $Root -ChildPath $relative) -Force -ErrorAction SilentlyContinue)) {
            Get-ChildItem -LiteralPath $folder.FullName -Force -ErrorAction SilentlyContinue
        }
    }
    foreach ($relative in $logs) { Get-Item -Path (Join-Path -Path $Root -ChildPath $relative) -Force -ErrorAction SilentlyContinue }
    foreach ($relative in $old) {
        $folder = Join-Path -Path $Root -ChildPath $relative
        if (Test-Path -LiteralPath $folder) {
            Get-ChildItem -LiteralPath $folder -File -Recurse -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$OlderThanDays) }
        }
    }
)
$bytes = ($items | Where-Object { -not $_.PSIsContainer } | Measure-Object -Property Length -Sum).Sum
"Items to delete: $($items.Count). Size of the files: $([math]::Round($bytes / 1MB, 1)) MB."
if ($items.Count -gt 0 -and $PSCmdlet.ShouldProcess("$($items.Count) items under $Root", 'Delete')) {
    $kept = 0
    foreach ($item in $items) {
        # A link is removed as a link. Its target stays.
        try {
            if ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint) { $item.Delete() }
            else { Remove-Item -LiteralPath $item.FullName -Recurse -Force }
        } catch { $kept++ }
    }
    "Deleted $($items.Count - $kept) items. In use or protected: $kept."
}
