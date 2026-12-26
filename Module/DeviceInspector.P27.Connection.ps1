# The connection to a device: port and SSL for WinRM, the probe, the dossier and the SMB
# session for share access. The probe and the dossier only read.

# Set by Set-DeviceInspectorConnectionOption, for connections that take no default values.
$script:intWinRmPort = 0
$script:boolWinRmUseSsl = $false

$script:scriptBlockConnectionProbe = {
    $ErrorActionPreference = 'Stop'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockPart = {
        param([string]$strArea, [scriptblock]$scriptBlockRead)
        try {
            & $scriptBlockRead
        } catch {
            $listDetail.Add(('{0}: {1}' -f $strArea, $_.Exception.Message))
            $listProblem.Add(('{0}: the read failed. The log file has the reason.' -f $strArea))
        }
    }
    $strFormat = 'yyyy-MM-ddTHH:mm:ssZ'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $hashtableValue = @{
        HostName = [string]$env:COMPUTERNAME; OperatingSystem = $null; Domain = ''; PartOfDomain = $null
        PowerShellEdition = [string]$PSVersionTable['PSEdition']; PowerShellVersion = [string]$PSVersionTable.PSVersion
        MaxEnvelopeSizeKb = $null; LastBootUp = $null; UptimeText = ''
        ClientInstalled = $null; ClientVersion = ''; ServiceState = ''; SiteCode = ''; ManagementPoint = ''
        PendingRestart = $null
    }
    & $scriptBlockPart 'Operating system' {
        $objOs = Get-CimInstance -ClassName Win32_OperatingSystem
        $hashtableValue['OperatingSystem'] = [pscustomobject]@{ Caption = [string]$objOs.Caption; Version = [string]$objOs.Version; BuildNumber = [string]$objOs.BuildNumber }
        $objSpan = $objOs.LocalDateTime - $objOs.LastBootUpTime
        $hashtableValue['LastBootUp'] = ([datetime]$objOs.LastBootUpTime).ToUniversalTime().ToString($strFormat, $objCulture)
        $hashtableValue['UptimeText'] = '{0} days {1} hours {2} minutes' -f $objSpan.Days, $objSpan.Hours, $objSpan.Minutes
    }
    & $scriptBlockPart 'Domain' {
        $objSystem = Get-CimInstance -ClassName Win32_ComputerSystem
        $hashtableValue['Domain'] = [string]$objSystem.Domain
        $hashtableValue['PartOfDomain'] = [bool]$objSystem.PartOfDomain
    }
    & $scriptBlockPart 'WSMan settings' {
        $hashtableValue['MaxEnvelopeSizeKb'] = [int](Get-Item -LiteralPath 'WSMan:\localhost\MaxEnvelopeSizekb').Value
    }
    & $scriptBlockPart 'Client service' {
        $objService = Get-CimInstance -ClassName Win32_Service -Filter "Name = 'CcmExec'"
        $hashtableValue['ClientInstalled'] = ($null -ne $objService)
        if ($null -ne $objService) { $hashtableValue['ServiceState'] = [string]$objService.State }
    }
    if ($hashtableValue['ClientInstalled']) {
        & $scriptBlockPart 'Client version' {
            $hashtableValue['ClientVersion'] = [string](Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Client).ClientVersion
        }
        & $scriptBlockPart 'Assigned site' {
            foreach ($objAuthority in @(Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Authority)) {
                if (([string]$objAuthority.Name) -like 'SMS:*') {
                    $hashtableValue['SiteCode'] = ([string]$objAuthority.Name).Substring(4)
                    $hashtableValue['ManagementPoint'] = [string]$objAuthority.CurrentManagementPoint
                }
            }
        }
    }
    # Each signal is $true, $false or $null (not known).
    $hashtableSignal = [ordered]@{ Client = $null; ComponentServicing = $null; WindowsUpdate = $null; FileRename = $null }
    & $scriptBlockPart 'Restart state of Windows' {
        $hashtableSignal['ComponentServicing'] = [bool](Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
        $hashtableSignal['WindowsUpdate'] = [bool](Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
        $objManager = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
        $hashtableSignal['FileRename'] = ($null -ne $objManager.PSObject.Properties['PendingFileRenameOperations'])
    }
    if ($hashtableValue['ClientInstalled']) {
        & $scriptBlockPart 'Restart state of the client' {
            # A read: the method returns the restart state and changes nothing.
            $objReboot = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUtilities' -MethodName 'DetermineIfRebootPending'
            if ([int]$objReboot.ReturnValue -ne 0) { throw 'DetermineIfRebootPending did not return 0.' }
            $hashtableSignal['Client'] = ([bool]$objReboot.RebootPending -or [bool]$objReboot.IsHardRebootPending)
        }
    }
    $hashtableValue['PendingRestart'] = [pscustomobject]$hashtableSignal
    $hashtableValue['Problems'] = @($listProblem)
    $hashtableValue['ProblemDetail'] = @($listDetail)
    $hashtableValue
}

function Set-DeviceInspectorConnectionOption {
    # .SYNOPSIS
    # Sets the WinRM port and SSL for every device connection of this module.
    #
    # .DESCRIPTION
    # Sets default parameter values in the scope of the module, so each Invoke-Command and
    # Test-WSMan call of the module uses them, and the CIM session of the event watch. A
    # call with no option resets to the WinRM defaults. A runspace that imports the module
    # again must call this function again. The checks of Test-DeviceInspectorWinRm keep the
    # default ports. CIM sessions over DCOM and the SMS Provider connection do not use it.
    # Every Invoke-Command of the module must name a computer: PowerShell fails a local
    # Invoke-Command that gets these defaults.
    #
    # .PARAMETER Port
    # The WinRM port. 0 is the default of WinRM.
    #
    # .PARAMETER UseSsl
    # Connect with HTTPS.
    #
    # .EXAMPLE
    # Set-DeviceInspectorConnectionOption -Port 5986 -UseSsl
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()][ValidateRange(0, 65535)][int]$Port = 0,
        [Parameter()][switch]$UseSsl
    )

    $hashtableDefault = @{}
    foreach ($strCommand in 'Invoke-Command', 'Test-WSMan') {
        if ($Port -gt 0) { $hashtableDefault["${strCommand}:Port"] = $Port }
        if ($UseSsl) { $hashtableDefault["${strCommand}:UseSSL"] = $true }
    }
    $script:PSDefaultParameterValues = $hashtableDefault
    $script:intWinRmPort = $Port
    $script:boolWinRmUseSsl = $UseSsl.IsPresent
    [pscustomobject]@{ Port = $Port; UseSsl = $UseSsl.IsPresent }
}

function Get-DeviceInspectorConnectionProbe {
    # .SYNOPSIS
    # Tests the WinRM connection and reads the basic facts of a device and its client.
    #
    # .DESCRIPTION
    # Read only. A connection failure does not throw: Connected is $false and Message
    # says what to check; Detail holds the error text for the log.
    #
    # .PARAMETER ComputerName
    # The device.
    #
    # .PARAMETER Credential
    # An optional credential.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorConnectionProbe -ComputerName 'WS01').ClientVersion
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter()][System.Management.Automation.PSCredential]$Credential
    )

    # Test-WSMan sends no identity without Authentication, and then gets no version.
    $hashtableIdentify = @{ ComputerName = $ComputerName; Authentication = 'Default'; ErrorAction = 'Stop' }
    $hashtableRead = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockConnectionProbe }
    $strMode = if ($null -ne $Credential -or $null -ne (Get-InspectorCredentialState)['Credential']) { 'Given user' } else { 'Signed-in user' }
    try {
        # The credential of the session is the default. A target that refused the account throws before any attempt.
        $objCredentialUse = Resolve-InspectorCredential -ComputerName $ComputerName -Credential $Credential
        if ($null -ne $objCredentialUse) {
            $hashtableIdentify['Credential'] = $objCredentialUse
            $hashtableRead['Credential'] = $objCredentialUse
        }
        try {
            $objIdentity = Test-WSMan @hashtableIdentify
        } catch {
            $exceptionRefused = Register-InspectorCredentialFailure -ComputerName $ComputerName -Credential $objCredentialUse -ErrorRecord $_
            if ($null -ne $exceptionRefused) {
                throw $exceptionRefused
            }
            throw
        }
        $hashtableFact = Invoke-ActionDeviceScript @hashtableRead
    } catch {
        $strMessage = 'No WinRM connection to {0}. Check the name, the network, WinRM on the device and the rights of the account in use.' -f $ComputerName
        if ($_.Exception.Data.Contains('CredentialRefused')) {
            $strMessage = [string]$_.Exception.Message
        }
        return [pscustomobject]@{
            Connected = $false; ComputerName = $ComputerName; AuthenticationMode = $strMode
            Message = $strMessage
            Detail = [string]$_.Exception.Message
        }
    }
    $hashtableResult = [ordered]@{
        Connected = $true; ComputerName = $ComputerName; AuthenticationMode = $strMode
        Message = ('Connected to {0}.' -f $ComputerName); Detail = ''
        CollectedAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        WsManProtocolVersion = [string]$objIdentity.ProtocolVersion
        WsManProductVendor = [string]$objIdentity.ProductVendor
        WsManProductVersion = [string]$objIdentity.ProductVersion
    }
    foreach ($strKey in 'HostName', 'OperatingSystem', 'Domain', 'PartOfDomain', 'PowerShellEdition', 'PowerShellVersion', 'MaxEnvelopeSizeKb', 'LastBootUp', 'UptimeText', 'ClientInstalled', 'ClientVersion', 'ServiceState', 'SiteCode', 'ManagementPoint', 'PendingRestart', 'Problems', 'ProblemDetail') {
        $hashtableResult[$strKey] = $hashtableFact[$strKey]
    }
    [pscustomobject]$hashtableResult
}

function Get-DeviceInspectorDossier {
    # .SYNOPSIS
    # Returns the probe of a device together with its hardware facts.
    #
    # .PARAMETER ComputerName
    # The device.
    #
    # .PARAMETER Credential
    # An optional credential.
    #
    # .EXAMPLE
    # $objDossier = Get-DeviceInspectorDossier -ComputerName 'WS01'
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter()][System.Management.Automation.PSCredential]$Credential
    )

    $hashtableArgument = @{ ComputerName = $ComputerName }
    if ($null -ne $Credential) { $hashtableArgument['Credential'] = $Credential }
    $objProbe = Get-DeviceInspectorConnectionProbe @hashtableArgument
    $objHardware = $null
    $strHardwareProblem = ''
    if ($objProbe.Connected) {
        try {
            $objHardware = Get-DeviceInspectorHardwareFact @hashtableArgument
        } catch {
            $strHardwareProblem = [string]$_.Exception.Message
        }
    }
    [pscustomobject]@{ Probe = $objProbe; Hardware = $objHardware; HardwareError = $strHardwareProblem }
}

function Connect-DeviceInspectorShare {
    # .SYNOPSIS
    # Opens an SMB session to IPC$ of a device with a given credential, for share access.
    #
    # .PARAMETER ComputerName
    # The device.
    #
    # .PARAMETER Credential
    # The credential of the session.
    #
    # .EXAMPLE
    # Connect-DeviceInspectorShare -ComputerName 'WS01' -Credential $objCredential
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][System.Management.Automation.PSCredential]$Credential
    )

    $strPath = '\\{0}\IPC$' -f $ComputerName
    try {
        $null = New-SmbMapping -RemotePath $strPath -UserName $Credential.UserName -Password $Credential.GetNetworkCredential().Password -Persistent $false -ErrorAction Stop
        # The session is closed when the credential of the session is cleared.
        Register-InspectorSessionShare -RemotePath $strPath
        [pscustomobject]@{ Succeeded = $true; RemotePath = $strPath; Message = ('The share session to {0} is open.' -f $ComputerName); Detail = '' }
    } catch {
        [pscustomobject]@{ Succeeded = $false; RemotePath = $strPath; Message = ('The share session to {0} did not open. The log file has the reason.' -f $ComputerName); Detail = [string]$_.Exception.Message }
    }
}

function Disconnect-DeviceInspectorShare {
    # .SYNOPSIS
    # Closes the share session that Connect-DeviceInspectorShare opened.
    #
    # .PARAMETER RemotePath
    # The RemotePath of the connect result.
    #
    # .EXAMPLE
    # Disconnect-DeviceInspectorShare -RemotePath '\\WS01\IPC$'
    [CmdletBinding()]
    [OutputType([bool])]
    param ([Parameter(Mandatory = $true)][ValidatePattern('^\\\\[A-Za-z0-9_.-]{1,255}\\IPC\$\z')][string]$RemotePath)

    try {
        Remove-SmbMapping -RemotePath $RemotePath -Force -ErrorAction Stop
        $true
    } catch {
        Write-Debug -Message $_.Exception.Message
        $false
    }
}
