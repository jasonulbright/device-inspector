<#
.SYNOPSIS
    Reinstalls a client that does not answer, for the given site, with ccmsetup.exe /forceinstall.
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param (
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9]{3}$')]
    [string]$SiteCode,

    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Za-z0-9_.-]+$')]
    [string]$ManagementPoint,

    [Parameter()]
    [string]$Source,

    [Parameter()]
    [switch]$Force,

    [Parameter()]
    [ValidateRange(1, 180)]
    [int]$TimeoutMinutes = 45,

    [Parameter()]
    [string]$SetupPath = (Join-Path -Path $env:windir -ChildPath 'ccmsetup\ccmsetup.exe'),

    [Parameter()]
    [string]$LogPath = (Join-Path -Path $env:windir -ChildPath 'ccmsetup\Logs\ccmsetup.log'),

    [Parameter()]
    [string]$SetupKey = 'HKLM:\SOFTWARE\Microsoft\CCMSetup',

    [Parameter()]
    [ValidateRange(0, 60)]
    [int]$PollSeconds = 10
)

# The script starts ccmsetup once. ccmsetup removes and installs the client itself, so a
# run that stops or times out here cannot leave the device between the two steps.
$ErrorActionPreference = 'Stop'
"Site code: $SiteCode. Management point: $ManagementPoint. Source: $(if ($Source) { $Source } else { 'management point' })."
if (-not (Test-Path -LiteralPath $SetupPath)) { throw "$SetupPath does not exist. Nothing changed." }
if (@(Get-Process -Name 'ccmsetup', 'ccmrepair', 'TSManager', 'TsmBootstrapper' -ErrorAction SilentlyContinue).Count -gt 0) {
    throw 'Client setup, client repair or a task sequence runs. Nothing changed.'
}
$answers = $false
try {
    $service = Get-Service -Name 'CcmExec' -ErrorAction SilentlyContinue
    $answers = $service -and "$($service.Status)" -eq 'Running' -and [bool](Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client').ClientVersion
} catch {
    $answers = $false
}
"The client answers: $([bool]$answers)."
if ($answers -and -not $Force) {
    'The client is not broken. Nothing changed. Use -Force to reinstall a client that answers.'
    return
}
$pattern = 'CcmSetup is exiting with return code (\d+)|CcmSetup failed with error code (0x[0-9A-Fa-f]+)'
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Reinstall the client')) {
    # ccmsetup parameters (/) come before client.msi properties.
    $arguments = @("/mp:$ManagementPoint", '/forceinstall')
    # Without these switches a client that uses a certificate cannot communicate after the reinstall.
    $recorded = Get-ItemProperty -LiteralPath $SetupKey -ErrorAction SilentlyContinue
    foreach ($switchName in '/UsePKICert', '/NoCRLCheck') {
        foreach ($valueName in 'InitialCommandLine', 'LastSuccessfulInstallParams') {
            if ($null -ne $recorded -and $null -ne $recorded.PSObject.Properties[$valueName] -and
                [string]$recorded.$valueName -match ('(?i)(?:^|[\s"]){0}(?:[\s"]|$)' -f $switchName)) {
                $arguments += $switchName
                break
            }
        }
    }
    $arguments += "SMSSITECODE=$SiteCode", 'RESETKEYINFORMATION=TRUE'
    if ($Source) { $arguments = @("/source:`"$Source`"") + $arguments }
    $before = ''
    if (Test-Path -LiteralPath $LogPath) { $before = [string](@(Select-String -LiteralPath $LogPath -Pattern $pattern) | Select-Object -Last 1).Line }
    $start = Get-Date
    "Command: ccmsetup.exe $($arguments -join ' ')"
    # Win32_Process.Create: a Start-Process child ends with the remote session.
    $started = Invoke-CimMethod -ClassName 'Win32_Process' -MethodName 'Create' -Arguments @{ CommandLine = ('"{0}" {1}' -f $SetupPath, ($arguments -join ' ')) }
    if ($started.ReturnValue -ne 0) { throw "ccmsetup did not start (return value $($started.ReturnValue))." }
    'Started client setup.'
    # ccmsetup starts its own service and ends. Wait until no ccmsetup process runs in three checks.
    $quiet = 0
    while ($quiet -lt 3 -and ((Get-Date) - $start).TotalMinutes -lt $TimeoutMinutes) {
        Start-Sleep -Seconds $PollSeconds
        if (@(Get-Process -Name 'ccmsetup' -ErrorAction SilentlyContinue).Count -gt 0) { $quiet = 0 } else { $quiet++ }
    }
    if ($quiet -lt 3) { throw "Client setup did not end in $TimeoutMinutes minutes. It continues on the device. Read ccmsetup.log." }
    $code = 'unknown'
    if (Test-Path -LiteralPath $LogPath) {
        $last = @(Select-String -LiteralPath $LogPath -Pattern $pattern) | Select-Object -Last 1
        if ($last -and $last.Line -cne $before) { $code = $last.Matches[0].Groups[1].Value + $last.Matches[0].Groups[2].Value }
    }
    if (@('0', '7') -notcontains $code) { throw "Client setup ended with return code $code. Read ccmsetup.log." }
    "Client setup ended with return code $code."
    if ($code -eq '7') { 'Restart the device to finish the installation.' }
}
