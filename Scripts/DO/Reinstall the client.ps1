<#
.SYNOPSIS
    Reinstalls a client that does not answer, for the given site, with ccmsetup.exe /forceinstall.

.DESCRIPTION
    The command line keeps /UsePKICert and /NoCRLCheck of the last installation. -UsePkiCert, -NoCrlCheck,
    -Source and -SetupArgument add to it. -SetupArgument holds further ccmsetup switches (they start with /)
    and client.msi properties (NAME=value) on one line. All switches come before the properties. Do not give
    a token, a password or another secret.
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
    [ValidatePattern('^[^"\x00-\x1F]{0,260}$')]
    [string]$Source,

    [Parameter()]
    [switch]$UsePkiCert,

    [Parameter()]
    [switch]$NoCrlCheck,

    [Parameter()]
    [ValidatePattern('^[^\x00-\x1F]{0,2000}$')]
    [string]$SetupArgument,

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
# The same rules as Test-DeviceInspectorClientSetupText of the module: this script runs on the device alone.
if ($SetupArgument -match '(?i)regtoken|password|passwd|pwd=|secret|apikey') { throw 'SetupArgument holds a token, a password or another secret. Nothing changed.' }
if (([regex]::Matches([string]$SetupArgument, '"').Count % 2) -ne 0) { throw 'SetupArgument has a quotation mark with no partner. Nothing changed.' }
$furtherSwitch = @()
$furtherProperty = @()
foreach ($match in [regex]::Matches([string]$SetupArgument, '(?:[^\s"]|"[^"]*")+')) {
    $part = $match.Value
    if ($part -notmatch '^(?i)/uninstall\b' -and $part -match '^/[A-Za-z]+(:.*)?$') { $furtherSwitch += $part }
    elseif ($part -match '^[A-Za-z_][A-Za-z0-9_]*=.+$') { $furtherProperty += $part }
    else { throw "SetupArgument part '$part' is not a switch or a property NAME=value, or is not allowed. Nothing changed." }
}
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
    $switches = @("/mp:$ManagementPoint", '/forceinstall')
    # Without these switches a client that uses a certificate cannot communicate after the reinstall.
    $recorded = Get-ItemProperty -LiteralPath $SetupKey -ErrorAction SilentlyContinue
    foreach ($switchName in '/UsePKICert', '/NoCRLCheck') {
        $wanted = ($switchName -eq '/UsePKICert' -and $UsePkiCert) -or ($switchName -eq '/NoCRLCheck' -and $NoCrlCheck)
        foreach ($valueName in 'InitialCommandLine', 'LastSuccessfulInstallParams') {
            if ($null -ne $recorded -and $null -ne $recorded.PSObject.Properties[$valueName] -and
                [string]$recorded.$valueName -match ('(?i)(?:^|[\s"]){0}(?:[\s"]|$)' -f $switchName)) {
                $wanted = $true
            }
        }
        if ($wanted) { $switches += $switchName }
    }
    if ($Source) { $switches = @("/source:`"$Source`"") + $switches }
    $properties = @("SMSSITECODE=$SiteCode", 'RESETKEYINFORMATION=TRUE')
    # A further switch or property replaces the value of the same name.
    $switchNames = @($furtherSwitch | ForEach-Object { ($_ -split ':', 2)[0] })
    $propertyNames = @($furtherProperty | ForEach-Object { ($_ -split '=', 2)[0] })
    $arguments = @($switches | Where-Object { $switchNames -notcontains ($_ -split ':', 2)[0] }) + $furtherSwitch +
        @($properties | Where-Object { $propertyNames -notcontains ($_ -split '=', 2)[0] }) + $furtherProperty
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
