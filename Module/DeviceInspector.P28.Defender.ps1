Set-StrictMode -Version Latest

# Microsoft Defender Antivirus actions on one device. Dot-source this file in the
# module after DeviceInspectorActions.ps1: it uses New-DeviceInspectorActionRecord,
# Invoke-ActionOnDevice and Invoke-ActionDeviceScript. Every change has a dry run.

#region Remote script blocks

# Runs on the device. Reads the protection state.
$script:scriptBlockDefenderRead = {
    $ErrorActionPreference = 'Stop'
    $objStatus = Get-MpComputerStatus
    [pscustomobject]@{
        AMRunningMode             = [string]$objStatus.AMRunningMode
        AntivirusEnabled          = [bool]$objStatus.AntivirusEnabled
        RealTimeProtectionEnabled = [bool]$objStatus.RealTimeProtectionEnabled
        IsTamperProtected         = [bool]$objStatus.IsTamperProtected
        SignatureVersion          = [string]$objStatus.AntivirusSignatureVersion
        SignatureLastUpdated      = $objStatus.AntivirusSignatureLastUpdated
        QuickScanStartTime        = $objStatus.QuickScanStartTime
        QuickScanEndTime          = $objStatus.QuickScanEndTime
        FullScanStartTime         = $objStatus.FullScanStartTime
        FullScanEndTime           = $objStatus.FullScanEndTime
    }
}

# Runs on the device. Starts MpCmdRun.exe through Win32_Process.Create, so the scan
# continues after the remote session closes, then waits for the new scan start time.
$script:scriptBlockDefenderScan = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('Quick', 'Full')][string]$ScanType,
        [Parameter(Mandatory = $false)][int]$WaitSecond = 60
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strProperty = '{0}ScanStartTime' -f $ScanType
    try {
        $objBefore = Get-MpComputerStatus
        $strPath = Join-Path -Path $env:ProgramFiles -ChildPath 'Windows Defender\MpCmdRun.exe'
        if (-not $objBefore.AntivirusEnabled) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'Microsoft Defender Antivirus is not active on the device. Nothing ran.'; Steps = @($listStep) }
        }
        if (-not (Test-Path -LiteralPath $strPath -PathType Leaf)) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('{0} is not on the device. Nothing ran.' -f $strPath); Steps = @($listStep) }
        }
        $intType = 1
        if ($ScanType -eq 'Full') { $intType = 2 }
        $strCommand = '"{0}" -Scan -ScanType {1}' -f $strPath, $intType
        if ($DryRun) {
            $listStep.Add(('Dry run: would start {0}.' -f $strCommand))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the device can scan. Nothing changed.'; Steps = @($listStep) }
        }
        $objReturn = Invoke-CimMethod -ClassName 'Win32_Process' -MethodName 'Create' -Arguments @{ CommandLine = $strCommand }
        if ([int64]$objReturn.ReturnValue -ne 0) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('The scan did not start (return value {0}).' -f $objReturn.ReturnValue); Steps = @($listStep) }
        }
        $listStep.Add(('Started {0}, process {1}.' -f $strCommand, $objReturn.ProcessId))
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        do {
            $objNow = Get-MpComputerStatus
            if ($objNow.$strProperty -ne $objBefore.$strProperty) {
                $listStep.Add(('Defender recorded the scan start: {0:u}.' -f $objNow.$strProperty))
                return [pscustomobject]@{ Succeeded = $true; Summary = ('The {0} scan started. It runs after this action ends.' -f $ScanType.ToLowerInvariant()); Steps = @($listStep) }
            }
            Start-Sleep -Seconds 2
        } while ($objWatch.Elapsed.TotalSeconds -lt $WaitSecond)
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The scan request failed. The action log has the reason.'; Steps = @($listStep); Detail = @('Defender scan: {0}' -f $_.Exception.Message) }
    }
    [pscustomobject]@{ Succeeded = $false; Summary = 'The scan program started, but Defender recorded no new scan in the wait time. Review the status again.'; Steps = @($listStep) }
}

# Runs on the device. Sets the real-time protection preference and reads the state
# back: tamper protection and policy can keep the old state without an error.
$script:scriptBlockDefenderRealTime = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][bool]$Enable,
        [Parameter(Mandatory = $false)][int]$WaitSecond = 20
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strWanted = 'off'
    if ($Enable) { $strWanted = 'on' }
    try {
        $objBefore = Get-MpComputerStatus
        $listStep.Add(('Real-time protection is {0}. Tamper protection is {1}.' -f $(if ($objBefore.RealTimeProtectionEnabled) { 'on' } else { 'off' }), $(if ($objBefore.IsTamperProtected) { 'on' } else { 'off' })))
        if (-not $objBefore.AntivirusEnabled) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'Microsoft Defender Antivirus is not active on the device. Nothing changed.'; Steps = @($listStep) }
        }
        if ([bool]$objBefore.RealTimeProtectionEnabled -eq $Enable) {
            return [pscustomobject]@{ Succeeded = $true; Summary = ('Real-time protection is already {0}. Nothing changed.' -f $strWanted); Steps = @($listStep) }
        }
        if (-not $Enable -and $objBefore.IsTamperProtected) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'Tamper protection keeps real-time protection on. Nothing changed.'; Steps = @($listStep) }
        }
        if ($DryRun) {
            $listStep.Add(('Dry run: would run Set-MpPreference -DisableRealtimeMonitoring {0}.' -f (-not $Enable)))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the device answers. Nothing changed.'; Steps = @($listStep) }
        }
        Set-MpPreference -DisableRealtimeMonitoring (-not $Enable)
        $listStep.Add(('Ran Set-MpPreference -DisableRealtimeMonitoring {0}.' -f (-not $Enable)))
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        do {
            $boolNow = [bool](Get-MpComputerStatus).RealTimeProtectionEnabled
            if ($boolNow -eq $Enable) {
                return [pscustomobject]@{ Succeeded = $true; Summary = ('Real-time protection is {0}.' -f $strWanted); Steps = @($listStep) }
            }
            Start-Sleep -Seconds 2
        } while ($objWatch.Elapsed.TotalSeconds -lt $WaitSecond)
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The change of real-time protection failed. The action log has the reason.'; Steps = @($listStep); Detail = @('Real-time protection: {0}' -f $_.Exception.Message) }
    }
    $strKept = 'on'
    if ($Enable) { $strKept = 'off' }
    [pscustomobject]@{ Succeeded = $false; Summary = ('The device kept real-time protection {0}. A policy or tamper protection decides this setting.' -f $strKept); Steps = @($listStep) }
}

#endregion Remote script blocks

#region Public functions

function Get-DeviceInspectorDefenderStatus {
    # .SYNOPSIS
    # Reads the Microsoft Defender Antivirus state of a device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorDefenderStatus -ComputerName 'WS01'
    #
    # .OUTPUTS
    # [pscustomobject] AMRunningMode, AntivirusEnabled, RealTimeProtectionEnabled,
    # IsTamperProtected, SignatureVersion and the last quick and full scan times.
    #
    # .NOTES
    # Throws when the device does not answer. Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockDefenderRead }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        Invoke-ActionDeviceScript @hashtableInvoke
    }
}

function Start-DeviceInspectorDefenderScan {
    # .SYNOPSIS
    # Starts a quick or full Defender scan on a device.
    #
    # .DESCRIPTION
    # The device starts MpCmdRun.exe and the function waits until Defender records
    # the new scan start. It does not wait for the end of the scan.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ScanType
    # Quick or Full.
    #
    # .PARAMETER DryRun
    # Check the device and list the command only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Start-DeviceInspectorDefenderScan -ComputerName 'WS01' -ScanType Quick -DryRun
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidateSet('Quick', 'Full')][string]$ScanType,
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = ('Defender {0} scan' -f $ScanType.ToLowerInvariant())
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockDefenderScan
            ArgumentList = @($ScanType)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Set-DeviceInspectorDefenderRealTimeProtection {
    # .SYNOPSIS
    # Turns Defender real-time protection on or off on a device.
    #
    # .DESCRIPTION
    # Off leaves the device without real-time protection until it is turned on again
    # or a policy restores it, so Off needs AcknowledgeProtectionOff. The window asks
    # for a confirmation that names the device before it passes that switch. Tamper
    # protection refuses Off. The run succeeds only when the device reports the new state.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER State
    # On or Off.
    #
    # .PARAMETER AcknowledgeProtectionOff
    # Required for Off, also in a dry run.
    #
    # .PARAMETER DryRun
    # Read the state and list the call only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Set-DeviceInspectorDefenderRealTimeProtection -ComputerName 'WS01' -State On
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidateSet('On', 'Off')][string]$State,
        [Parameter(Mandatory = $false)][switch]$AcknowledgeProtectionOff,
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strAction = 'Turn {0} real-time protection' -f $State.ToLowerInvariant()
        if ($State -eq 'Off' -and -not $AcknowledgeProtectionOff) {
            return New-DeviceInspectorActionRecord -Action $strAction -ComputerName $ComputerName -DryRun $DryRun.IsPresent -Succeeded $false -Summary 'Turning protection off needs a confirmation. Nothing changed.' -Steps @() -Account (Get-DeviceInspectorActionAccount -Credential $Credential)
        }
        $hashtableAction = @{
            Action       = $strAction
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockDefenderRealTime
            ArgumentList = @($State -eq 'On')
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
