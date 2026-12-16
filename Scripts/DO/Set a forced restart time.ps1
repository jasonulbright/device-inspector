<#
.SYNOPSIS
    Writes a forced restart time into the restart data of the client and restarts the agent. The device restarts at that time.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter()]
    [ValidateRange(0, 10080)]
    [int]$Minutes = 60,

    [Parameter()]
    [string]$RebootKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Reboot Management\RebootData',

    [Parameter()]
    [switch]$NoServiceRestart
)

$ErrorActionPreference = 'Stop'
"Forced restart in $Minutes minutes."
if ($PSCmdlet.ShouldProcess($RebootKey, 'Set a forced restart time')) {
    $values = @{ RebootBy = [int64]([datetime]::UtcNow.AddMinutes($Minutes) - [datetime]::new(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc)).TotalSeconds; RebootValueInUTC = 1; NotifyUI = 1; HardReboot = 0; OverrideRebootWindow = 0; OverrideRebootWindowTime = 0; GraceSeconds = 0 }
    if (-not (Test-Path -LiteralPath $RebootKey)) { $null = New-Item -Path $RebootKey -Force }
    foreach ($name in $values.Keys) {
        $type = 'DWord'
        if ($name -eq 'RebootBy' -or $name -eq 'OverrideRebootWindowTime') { $type = 'QWord' }
        $null = New-ItemProperty -LiteralPath $RebootKey -Name $name -Value $values[$name] -PropertyType $type -Force
    }
    'Wrote the restart time.'
}
if (-not $NoServiceRestart -and $PSCmdlet.ShouldProcess('CcmExec', 'Restart service')) {
    Restart-Service -Name 'CcmExec' -Force
    'Restarted the SMS Agent Host service.'
}
