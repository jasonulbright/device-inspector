<#
.SYNOPSIS
    Restores the .bak profile key of a user whose profile key points to a temporary profile.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [string]$ProfileListPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\ProfileList',

    [Parameter()]
    [string]$UserHivePath = 'Registry::HKEY_USERS'
)

$ErrorActionPreference = 'Stop'
# A temporary profile has a TEMP folder, or the state flag 0x800.
function Test-Temporary($Values) {
    if (-not $Values) { return $false }
    $folder = if ($Values.PSObject.Properties['ProfileImagePath']) { Split-Path -Path ([string]$Values.ProfileImagePath) -Leaf } else { '' }
    $state = if ($Values.PSObject.Properties['State']) { [int]$Values.State } else { 0 }
    ($folder -match '^TEMP(\..+)?$') -or [bool]($state -band 0x800)
}

$keys = @(Get-ChildItem -LiteralPath $ProfileListPath | Where-Object { $_.PSChildName -like '*.bak' })
"Profile keys with .bak: $($keys.Count)."
foreach ($key in $keys) {
    $name = $key.PSChildName -replace '\.bak$', ''
    $original = Join-Path -Path $ProfileListPath -ChildPath $name
    if (-not (Test-Path -LiteralPath $original) -or -not (Test-Temporary (Get-ItemProperty -LiteralPath $original))) {
        "$($name): the current key is not a temporary profile. Nothing changed."
        continue
    }
    if (Test-Path -LiteralPath (Join-Path -Path $UserHivePath -ChildPath $name)) {
        "$($name): the user profile is loaded. Sign the user out first. Nothing changed."
        continue
    }
    if ($PSCmdlet.ShouldProcess($name, 'Restore the profile key')) {
        Rename-Item -LiteralPath $original -NewName ('{0}.temp-{1}' -f $name, (Get-Date).ToString('yyyyMMddHHmmss'))
        Rename-Item -LiteralPath $key.PSPath -NewName $name
        $restored = Get-ItemProperty -LiteralPath $original
        foreach ($value in 'State', 'RefCount') {
            if ($null -ne $restored.PSObject.Properties[$value]) { Set-ItemProperty -LiteralPath $original -Name $value -Value 0 }
        }
        "Restored the key of $name. The user must sign in again."
    }
}
