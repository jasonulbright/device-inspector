<#
.SYNOPSIS
    Writes policy registry values for Windows Update and Delivery Optimization.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [ValidateSet(0, 1, 2, 3, 99, 100)]
    [int]$DownloadMode = 2,

    [Parameter()]
    [string]$PolicyRoot = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows'
)

$ErrorActionPreference = 'Stop'
$settings = @(
    @{ Key = 'DeliveryOptimization'; Name = 'DODownloadMode'; Value = $DownloadMode }
    @{ Key = 'WindowsUpdate'; Name = 'AcceptTrustedPublisherCerts'; Value = 1 }
    @{ Key = 'WindowsUpdate'; Name = 'SetAutoRestartNotificationConfig'; Value = 1 }
    @{ Key = 'WindowsUpdate'; Name = 'AutoRestartNotificationSchedule'; Value = 15 }
    @{ Key = 'WindowsUpdate'; Name = 'SetRestartWarningSchd'; Value = 1 }
    @{ Key = 'WindowsUpdate'; Name = 'ScheduleRestartWarning'; Value = 4 }
    @{ Key = 'WindowsUpdate'; Name = 'ScheduleImminentRestartWarning'; Value = 15 }
    @{ Key = 'WindowsUpdate\AU'; Name = 'NoAutoUpdate'; Value = 0 }
    @{ Key = 'WindowsUpdate\AU'; Name = 'AUOptions'; Value = 3 }
)
foreach ($setting in $settings) {
    $key = Join-Path -Path $PolicyRoot -ChildPath $setting.Key
    $item = Get-ItemProperty -LiteralPath $key -Name $setting.Name -ErrorAction SilentlyContinue
    $current = if ($item) { $item.($setting.Name) }
    "$($setting.Key)\$($setting.Name): now '$current', wanted $($setting.Value)."
    if ("$current" -ne "$($setting.Value)" -and $PSCmdlet.ShouldProcess("$key\$($setting.Name)", 'Write policy value')) {
        if (-not (Test-Path -LiteralPath $key)) { $null = New-Item -Path $key -Force }
        $null = New-ItemProperty -LiteralPath $key -Name $setting.Name -Value $setting.Value -PropertyType DWord -Force
    }
}
