<#
.SYNOPSIS
    Deletes old temporary files, dumps, old logs, error reports and the old recycle bin content of all users.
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
$folders = 'Users\*\AppData\Local\Temp', 'Users\*\AppData\Local\CrashDumps', 'Users\*\AppData\Local\Microsoft\Windows\WER', 'Windows\Temp', 'Windows\CCM\Temp', 'ProgramData\Microsoft\Windows\WER\ReportQueue', 'ProgramData\Microsoft\Windows\WER\Temp', 'Windows\SoftwareDistribution\Download', 'inetpub\logs\LogFiles'
$logs = 'Windows\Debug\*.log', 'Windows\security\logs\*.log', 'Windows\Logs\CBS\*.log', 'Windows\Logs\DISM\*.log', 'Windows\Logs\DPX\*.log', 'Windows\*.dmp'
$base = (Get-Item -LiteralPath $Root -Force).FullName.TrimEnd('\')
$cutoff = (Get-Date).AddDays(-$OlderThanDays)

# True when the item or a folder above it, up to the root, is a junction or a symbolic link.
function Test-Link([string]$Path) {
    $current = $Path
    while ($current -and $current.Length -gt $base.Length) {
        $item = Get-Item -LiteralPath $current -Force -ErrorAction SilentlyContinue
        if ($item -and ($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) { return $true }
        $current = Split-Path -Path $current -Parent
    }
    $false
}

# The items below a folder that are older than a time, children first. It never enters a
# link. The repair backups of this tool stay.
function Find-OldItem([string]$Folder, [datetime]$Before) {
    foreach ($item in @(Get-ChildItem -LiteralPath $Folder -Force -ErrorAction SilentlyContinue)) {
        if ($item.Name -like 'DeviceInspector-*') { continue }
        $link = [bool]($item.Attributes -band [System.IO.FileAttributes]::ReparsePoint)
        if ($item.PSIsContainer -and -not $link) { Find-OldItem $item.FullName $Before }
        if ($item.LastWriteTime -lt $Before) { $item }
    }
}

$items = @(
    foreach ($relative in $folders) {
        foreach ($folder in @(Get-Item -Path (Join-Path -Path $base -ChildPath $relative) -Force -ErrorAction SilentlyContinue)) {
            if (Test-Link $folder.FullName) { continue }
            Find-OldItem $folder.FullName $cutoff
        }
    }
    foreach ($relative in $logs) {
        Get-Item -Path (Join-Path -Path $base -ChildPath $relative) -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cutoff -and -not (Test-Link $_.FullName) }
    }
    # A recycle bin entry is a $I file, written at the time of the deletion, and its $R file or
    # folder. The content of $R keeps its old times, so the age of $I decides.
    $bin = Join-Path -Path $base -ChildPath '$Recycle.Bin'
    if (-not (Test-Link $bin)) {
        foreach ($user in @(Get-ChildItem -LiteralPath $bin -Directory -Force -ErrorAction SilentlyContinue)) {
            if (Test-Link $user.FullName) { continue }
            foreach ($info in @(Get-ChildItem -LiteralPath $user.FullName -Filter '$I*' -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -lt $cutoff })) {
                $data = Get-Item -LiteralPath (Join-Path -Path $user.FullName -ChildPath ('$R' + $info.Name.Substring(2))) -Force -ErrorAction SilentlyContinue
                if ($data) {
                    if ($data.PSIsContainer -and -not ($data.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                        Find-OldItem $data.FullName ([datetime]::MaxValue)
                    }
                    $data
                }
                $info
            }
        }
    }
)
$bytes = [int64]0
foreach ($item in $items) { if (-not $item.PSIsContainer) { $bytes += $item.Length } }
"Items older than $OlderThanDays days: $($items.Count). Size of the files: $([math]::Round($bytes / 1MB, 1)) MB."
if ($items.Count -gt 0 -and $PSCmdlet.ShouldProcess("$($items.Count) items under $Root", 'Delete')) {
    $kept = 0
    # No delete is recursive, so a folder with newer content stays.
    foreach ($item in $items) {
        try {
            if (Test-Link (Split-Path -Path $item.FullName -Parent)) { $kept++; continue }
            $now = Get-Item -LiteralPath $item.FullName -Force
            if ($now.Attributes -band [System.IO.FileAttributes]::ReadOnly) { $now.Attributes = $now.Attributes -band (-bnot [System.IO.FileAttributes]::ReadOnly) }
            $now.Delete()
        } catch { $kept++ }
    }
    "Deleted $($items.Count - $kept) items. In use, protected or not empty: $kept."
}
