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

# A delete goes through one open handle. The handle is opened without following a link, its final path
# is compared with the path that the scan listed, and only then the item is marked for deletion. A folder
# that was replaced by a link after the scan gives another final path, so the item stays.
$safeDelete = $false
try {
    if (-not ('DeviceInspectorNative.SafeDelete' -as [type])) {
        Add-Type -Namespace 'DeviceInspectorNative' -Name 'SafeDelete' -UsingNamespace 'System.Text' -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)]
private struct FILE_BASIC_INFO { public long CreationTime; public long LastAccessTime; public long LastWriteTime; public long ChangeTime; public uint FileAttributes; public uint Pad; }
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
private static extern IntPtr CreateFileW(string name, uint access, uint share, IntPtr security, uint disposition, uint flags, IntPtr template);
[DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
private static extern uint GetFinalPathNameByHandleW(IntPtr handle, StringBuilder path, uint length, uint flags);
[DllImport("kernel32.dll", SetLastError = true)]
private static extern bool SetFileInformationByHandle(IntPtr handle, int infoClass, ref uint info, uint size);
[DllImport("kernel32.dll", SetLastError = true)]
private static extern bool SetFileInformationByHandle(IntPtr handle, int infoClass, ref FILE_BASIC_INFO info, uint size);
[DllImport("kernel32.dll", SetLastError = true)]
private static extern bool GetFileInformationByHandleEx(IntPtr handle, int infoClass, out FILE_BASIC_INFO info, uint size);
[DllImport("kernel32.dll", SetLastError = true)]
private static extern bool CloseHandle(IntPtr handle);
// True forces the delete of Windows before the Ex class (tests only).
public static bool UseClassicOnly = false;
private static string Prefix(string path)
{
    if (path.StartsWith(@"\\?\", StringComparison.Ordinal)) { return path; }
    if (path.StartsWith(@"\\", StringComparison.Ordinal)) { return @"\\?\UNC\" + path.Substring(2); }
    return @"\\?\" + path;
}
private static string Normalize(string path)
{
    if (path.StartsWith(@"\\?\UNC\", StringComparison.OrdinalIgnoreCase)) { return @"\\" + path.Substring(8); }
    if (path.StartsWith(@"\\?\", StringComparison.Ordinal)) { return path.Substring(4); }
    return path;
}
private static string FinalPathOfHandle(IntPtr handle)
{
    StringBuilder text = new StringBuilder(1024);
    uint length = GetFinalPathNameByHandleW(handle, text, 1024, 0);
    if (length == 0 || length >= 1024) { return null; }
    return Normalize(text.ToString());
}
// The final path of a folder with its links followed. Used for the root of the scan.
public static string FinalPath(string path)
{
    IntPtr handle = CreateFileW(Prefix(path), 0x80, 7, IntPtr.Zero, 3, 0x02000000, IntPtr.Zero);
    if (handle == (IntPtr)(-1)) { return null; }
    try { return FinalPathOfHandle(handle); } finally { CloseHandle(handle); }
}
// 0: deleted. 1: the final path is not the expected one. 2: not opened or not deleted (in use, protected, folder not empty).
public static int DeleteIfPath(string path, string expected)
{
    IntPtr handle = CreateFileW(Prefix(path), 0x00010000 | 0x100 | 0x80, 7, IntPtr.Zero, 3, 0x02200000, IntPtr.Zero);
    if (handle == (IntPtr)(-1)) { return 2; }
    try
    {
        string actual = FinalPathOfHandle(handle);
        if (actual == null || !string.Equals(actual, Normalize(expected), StringComparison.OrdinalIgnoreCase)) { return 1; }
        if (!UseClassicOnly)
        {
            uint exFlags = 0x11;
            if (SetFileInformationByHandle(handle, 21, ref exFlags, 4)) { return 0; }
            int error = Marshal.GetLastWin32Error();
            // 1, 50 and 87: this Windows has no Ex class, or not the flag for a read-only file. Any other error is final.
            if (error != 1 && error != 50 && error != 87) { return 2; }
        }
        uint classic = 1;
        if (SetFileInformationByHandle(handle, 4, ref classic, 4)) { return 0; }
        if (Marshal.GetLastWin32Error() != 5) { return 2; }
        // Access denied: a read-only file. Clear only that attribute, then ask again.
        FILE_BASIC_INFO basic;
        if (!GetFileInformationByHandleEx(handle, 0, out basic, 40) || (basic.FileAttributes & 1) == 0) { return 2; }
        FILE_BASIC_INFO change = new FILE_BASIC_INFO();
        change.FileAttributes = basic.FileAttributes & ~1u;
        if (change.FileAttributes == 0) { change.FileAttributes = 0x80; }
        if (!SetFileInformationByHandle(handle, 0, ref change, 40)) { return 2; }
        if (SetFileInformationByHandle(handle, 4, ref classic, 4)) { return 0; }
        return 2;
    }
    finally { CloseHandle(handle); }
}
'@
    }
    $safeDelete = $true
} catch {
    Write-Warning -Message 'The protected delete is not available on this device. Nothing is deleted.'
}
$baseFinal = ''
if ($safeDelete) {
    $baseFinal = [DeviceInspectorNative.SafeDelete]::FinalPath($base + '\')
    if ($baseFinal) { $baseFinal = $baseFinal.TrimEnd('\') } else {
        $safeDelete = $false
        Write-Warning -Message 'The final path of the root is not known. Nothing is deleted.'
    }
}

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
            if (-not $safeDelete -or (Test-Link (Split-Path -Path $item.FullName -Parent))) { $kept++; continue }
            $expected = $baseFinal + $item.FullName.Substring($base.Length)
            if ([DeviceInspectorNative.SafeDelete]::DeleteIfPath($item.FullName, $expected) -ne 0) { $kept++ }
        } catch { $kept++ }
    }
    "Deleted $($items.Count - $kept) items. In use, protected or not empty: $kept."
}
