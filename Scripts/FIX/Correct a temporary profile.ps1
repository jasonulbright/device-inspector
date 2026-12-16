<#
.SYNOPSIS
    Renames the profile list keys so that the profile key with the .bak suffix is used again.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$ProfileListPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList'
)

$ErrorActionPreference = 'Stop'
$keys = @(Get-ChildItem -LiteralPath $ProfileListPath | Where-Object { $_.PSChildName -like '*.bak' })
"Profile keys with .bak: $($keys.Count)."
foreach ($key in $keys) {
    $name = $key.PSChildName -replace '\.bak$', ''
    $original = Join-Path -Path $ProfileListPath -ChildPath $name
    if ($PSCmdlet.ShouldProcess($name, 'Restore the profile key')) {
        if (Test-Path -LiteralPath $original) {
            Rename-Item -LiteralPath $original -NewName ('{0}.temp-{1}' -f $name, (Get-Date).ToString('yyyyMMddHHmmss'))
        }
        Rename-Item -LiteralPath $key.PSPath -NewName $name
        $restored = Get-ItemProperty -LiteralPath $original
        foreach ($value in 'State', 'RefCount') {
            if ($null -ne $restored.PSObject.Properties[$value]) { Set-ItemProperty -LiteralPath $original -Name $value -Value 0 }
        }
        "Restored the key of $name. The user must sign in again."
    }
}
