Set-StrictMode -Version Latest

# Device facts and client agent settings. The file is dot-sourced into the module
# scope of DeviceInspectorCommon, after DeviceInspectorActions.ps1: it uses
# Invoke-ActionDeviceScript, Invoke-ActionOnDevice, Connect-InspectorSite,
# Disconnect-InspectorSite and Invoke-SiteQuery.
#
# Get functions read only. Set-DeviceInspectorAgentSetting is the only function that
# changes a device. It has a dry run that uses the same code path and skips the writes.

#region Read script blocks

# Each read block gets no change command. The test file holds the guard.
$script:scriptBlockHardwareFact = {
    # The workstation report reads only the areas of its shown sections.
    param ([string[]]$Area = @('Computer', 'Bios', 'Volumes', 'PhysicalDisks', 'BitLocker', 'Network'))

    $ErrorActionPreference = 'Stop'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strFailedText = 'the read failed. The log file has the reason.'
    $scriptBlockFail = {
        param([string]$strArea, $objRecord)
        $listDetail.Add(('{0}: {1}' -f $strArea, $objRecord.Exception.Message))
        $listProblem.Add(('{0}: {1}' -f $strArea, $strFailedText))
    }

    $objComputer = $null
    if ($Area -contains 'Computer') {
        try {
            $objSystem = Get-CimInstance -ClassName Win32_ComputerSystem
            $arrProcessor = @(Get-CimInstance -ClassName Win32_Processor)
            $intCore = 0
            $intLogical = 0
            foreach ($objProcessor in $arrProcessor) {
                $intCore += [int]$objProcessor.NumberOfCores
                $intLogical += [int]$objProcessor.NumberOfLogicalProcessors
            }
            # Win32_ComputerSystem names the console user only. A user of a remote or
            # enhanced session is found through the owner of explorer.exe.
            $strSignedInUser = [string]$objSystem.UserName
            if (-not $strSignedInUser) {
                try {
                    $listUser = New-Object -TypeName 'System.Collections.Generic.List[string]'
                    $objOwnerError = $null
                    foreach ($objProcess in @(Get-CimInstance -ClassName Win32_Process -Filter "Name = 'explorer.exe'")) {
                        # A process can end between the list and this call. Keep the other users.
                        try {
                            $objOwner = Invoke-CimMethod -InputObject $objProcess -MethodName 'GetOwner'
                            if ($objOwner.ReturnValue -eq 0 -and $objOwner.User) { $listUser.Add(('{0}\{1}' -f $objOwner.Domain, $objOwner.User)) }
                        } catch {
                            $objOwnerError = $_
                        }
                    }
                    $strSignedInUser = @($listUser | Sort-Object -Unique) -join ', '
                    if ($objOwnerError) { & $scriptBlockFail 'Signed-in user' $objOwnerError }
                } catch {
                    & $scriptBlockFail 'Signed-in user' $_
                }
            }
            $objComputer = [pscustomobject]@{
                HostName          = [string]$objSystem.DNSHostName
                Domain            = [string]$objSystem.Domain
                PartOfDomain      = [bool]$objSystem.PartOfDomain
                Manufacturer      = [string]$objSystem.Manufacturer
                Model             = [string]$objSystem.Model
                TotalMemoryBytes  = [long]$objSystem.TotalPhysicalMemory
                Processor         = [string](($arrProcessor | ForEach-Object { ([string]$_.Name).Trim() } | Select-Object -Unique) -join ', ')
                ProcessorCount    = $arrProcessor.Count
                CoreCount         = $intCore
                LogicalCoreCount  = $intLogical
                SignedInUser      = $strSignedInUser
            }
        } catch {
            & $scriptBlockFail 'Computer' $_
        }
    }

    $objBios = $null
    if ($Area -contains 'Bios') {
        try {
            $objRawBios = Get-CimInstance -ClassName Win32_BIOS
            $strRelease = $null
            if ($null -ne $objRawBios.ReleaseDate) {
                $strRelease = ([datetime]$objRawBios.ReleaseDate).ToUniversalTime().ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
            }
            # $null: the firmware is not UEFI, or the state cannot be read.
            $boolSecureBoot = $null
            try {
                $boolSecureBoot = [bool](Confirm-SecureBootUEFI)
            } catch {
                $listDetail.Add(('Secure Boot: {0}' -f $_.Exception.Message))
            }
            $objBios = [pscustomobject]@{
                Manufacturer = [string]$objRawBios.Manufacturer
                Version      = [string]$objRawBios.SMBIOSBIOSVersion
                ReleaseDate  = $strRelease
                SerialNumber = [string]$objRawBios.SerialNumber
                SecureBoot   = $boolSecureBoot
            }
        } catch {
            & $scriptBlockFail 'BIOS' $_
        }
    }

    $listVolume = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    if ($Area -contains 'Volumes') {
        try {
            foreach ($objDisk in @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 3')) {
                $listVolume.Add([pscustomobject]@{
                        Drive      = [string]$objDisk.DeviceID
                        Label      = [string]$objDisk.VolumeName
                        FileSystem = [string]$objDisk.FileSystem
                        SizeBytes  = [long]$objDisk.Size
                        FreeBytes  = [long]$objDisk.FreeSpace
                    })
            }
        } catch {
            & $scriptBlockFail 'Volumes' $_
        }
    }

    $listPhysicalDisk = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    if ($Area -contains 'PhysicalDisks') {
        try {
            $hashtableMedia = @{ 0 = 'Unspecified'; 3 = 'HDD'; 4 = 'SSD'; 5 = 'SCM' }
            $hashtableHealth = @{ 0 = 'Healthy'; 1 = 'Warning'; 2 = 'Unhealthy'; 5 = 'Unknown' }
            foreach ($objDisk in @(Get-CimInstance -Namespace 'root\Microsoft\Windows\Storage' -ClassName MSFT_PhysicalDisk)) {
                $listPhysicalDisk.Add([pscustomobject]@{
                        Name      = [string]$objDisk.FriendlyName
                        MediaType = [string]$hashtableMedia[[int]$objDisk.MediaType]
                        Health    = [string]$hashtableHealth[[int]$objDisk.HealthStatus]
                        SizeBytes = [long]$objDisk.Size
                    })
            }
        } catch {
            & $scriptBlockFail 'Physical disks' $_
        }
    }

    # Protector types only. No method that returns a key or a recovery password is called.
    $listBitLocker = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $boolBitLockerRead = $false
    if ($Area -contains 'BitLocker') {
        try {
            $hashtableProtection = @{ 0 = 'Off'; 1 = 'On'; 2 = 'Unknown' }
            $arrConversion = @('Fully decrypted', 'Fully encrypted', 'Encryption in progress', 'Decryption in progress', 'Encryption paused', 'Decryption paused')
            $arrProtector = @('Unknown', 'TPM', 'External key', 'Numerical password', 'TPM and PIN', 'TPM and startup key', 'TPM, PIN and startup key', 'Public key', 'Passphrase', 'TPM certificate', 'SID')
            foreach ($objVolume in @(Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' -ClassName Win32_EncryptableVolume)) {
                $objStatus = Invoke-CimMethod -InputObject $objVolume -MethodName 'GetConversionStatus'
                $listType = New-Object -TypeName 'System.Collections.Generic.List[string]'
                $objProtectorList = Invoke-CimMethod -InputObject $objVolume -MethodName 'GetKeyProtectors'
                foreach ($strProtectorId in @($objProtectorList.VolumeKeyProtectorID)) {
                    if ([string]::IsNullOrEmpty($strProtectorId)) {
                        continue
                    }
                    $objType = Invoke-CimMethod -InputObject $objVolume -MethodName 'GetKeyProtectorType' -Arguments @{ VolumeKeyProtectorID = $strProtectorId }
                    $intType = [int]$objType.KeyProtectorType
                    if ($intType -ge 0 -and $intType -lt $arrProtector.Count) {
                        $listType.Add($arrProtector[$intType])
                    } else {
                        $listType.Add(('Type {0}' -f $intType))
                    }
                }
                $strConversion = 'Unknown'
                if ($objStatus.ReturnValue -eq 0 -and [int]$objStatus.ConversionStatus -lt $arrConversion.Count) {
                    $strConversion = $arrConversion[[int]$objStatus.ConversionStatus]
                }
                $listBitLocker.Add([pscustomobject]@{
                        Drive             = [string]$objVolume.DriveLetter
                        Protection        = [string]$hashtableProtection[[int]$objVolume.ProtectionStatus]
                        Conversion        = $strConversion
                        EncryptionPercent = [int]$objStatus.EncryptionPercentage
                        KeyProtectors     = [string](($listType | Sort-Object -Unique) -join ', ')
                    })
            }
            $boolBitLockerRead = $true
        } catch {
            & $scriptBlockFail 'BitLocker' $_
        }
    }

    $listAdapter = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    if ($Area -contains 'Network') {
        try {
            # The adapter with a gateway and the lowest metric comes first.
            foreach ($objAdapter in @(Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter 'IPEnabled = TRUE' |
                        Sort-Object -Property @{ Expression = { if ($_.DefaultIPGateway) { 0 } else { 1 } } }, IPConnectionMetric, Index)) {
                $listAdapter.Add([pscustomobject]@{
                        Name       = [string]$objAdapter.Description
                        MacAddress = [string]$objAdapter.MACAddress
                        IPAddress  = [string](@($objAdapter.IPAddress) -join ', ')
                        Gateway    = [string](@($objAdapter.DefaultIPGateway) -join ', ')
                        DnsServer  = [string](@($objAdapter.DNSServerSearchOrder) -join ', ')
                        DnsDomain  = [string]$objAdapter.DNSDomain
                        Dhcp       = [bool]$objAdapter.DHCPEnabled
                        DhcpServer = [string]$objAdapter.DHCPServer
                    })
            }
        } catch {
            & $scriptBlockFail 'Network' $_
        }
    }

    [pscustomobject]@{
        CollectedAt     = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        Computer        = $objComputer
        Bios            = $objBios
        Volumes         = @($listVolume)
        PhysicalDisks   = @($listPhysicalDisk)
        BitLockerRead   = $boolBitLockerRead
        BitLocker       = @($listBitLocker)
        NetworkAdapters = @($listAdapter)
        Problems        = @($listProblem)
        ProblemDetail   = @($listDetail)
    }
}

$script:scriptBlockClientEvent = {
    param ([int]$Days, [int]$Maximum)

    $ErrorActionPreference = 'Stop'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listEvent = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $arrProvider = @('Service Control Manager', 'Application Error', 'Application Hang', 'Windows Error Reporting', '.NET Runtime', 'MsiInstaller')
    $strPattern = 'CcmExec|ccmsetup|CcmEval|SMS Agent Host|Configuration Manager Client|\\Windows\\CCM\\'
    $datetimeStart = (Get-Date).AddDays(-$Days)
    foreach ($strLog in 'Application', 'System') {
        try {
            # The pipeline keeps the matches only, so a long log does not fill the memory.
            Get-WinEvent -FilterHashtable @{ LogName = $strLog; StartTime = $datetimeStart } | ForEach-Object {
                $boolClient = $_.ProviderName -eq 'Configuration Manager Agent'
                if (-not $boolClient -and $arrProvider -contains $_.ProviderName) {
                    $boolClient = [string]$_.Message -match $strPattern
                }
                if ($boolClient) {
                    $listEvent.Add($_)
                }
            }
        } catch {
            if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') {
                $listDetail.Add(('{0} log: {1}' -f $strLog, $_.Exception.Message))
                $listProblem.Add(('{0} log: the read failed. The log file has the reason.' -f $strLog))
            }
        }
    }
    $arrRow = @($listEvent | Sort-Object -Property TimeCreated -Descending | Select-Object -First $Maximum | ForEach-Object {
            $strMessage = ([regex]::Replace([string]$_.Message, '\s+', ' ')).Trim()
            if ($strMessage.Length -gt 1000) {
                $strMessage = $strMessage.Substring(0, 1000)
            }
            [pscustomobject]@{
                Time     = $_.TimeCreated.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
                Log      = [string]$_.LogName
                Provider = [string]$_.ProviderName
                EventId  = [int]$_.Id
                Level    = [string]$_.LevelDisplayName
                Message  = $strMessage
            }
        })
    [pscustomobject]@{
        Events        = $arrRow
        MatchCount    = $listEvent.Count
        Problems      = @($listProblem)
        ProblemDetail = @($listDetail)
    }
}

$script:scriptBlockAgentSetting = {
    $ErrorActionPreference = 'Stop'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $hashtableValue = @{}
    $scriptBlockPart = {
        param([string]$strArea, [scriptblock]$scriptBlockValue)
        try {
            & $scriptBlockValue
        } catch {
            $listDetail.Add(('{0}: {1}' -f $strArea, $_.Exception.Message))
            $listProblem.Add(('{0}: the read failed. The log file has the reason.' -f $strArea))
        }
    }
    $scriptBlockRegistry = {
        param([string]$strPath, [string]$strName)
        if (-not (Test-Path -LiteralPath $strPath)) {
            return $null
        }
        $objItem = Get-ItemProperty -LiteralPath $strPath
        if ($null -eq $objItem.PSObject.Properties[$strName]) {
            return $null
        }
        $objItem.$strName
    }
    $strCcmKey = 'HKLM:\SOFTWARE\Microsoft\CCM'

    & $scriptBlockPart 'Assigned site' {
        $objSite = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'GetAssignedSite'
        $hashtableValue['SiteCode'] = [string]$objSite.sSiteCode
    }
    & $scriptBlockPart 'Automatic site assignment' {
        $hashtableValue['AutoAssignment'] = [bool](Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Client).EnableAutoAssignment
    }
    & $scriptBlockPart 'Ports' {
        $hashtableValue['HttpPort'] = & $scriptBlockRegistry $strCcmKey 'HttpPort'
        $hashtableValue['HttpsPort'] = & $scriptBlockRegistry $strCcmKey 'HttpsPort'
    }
    & $scriptBlockPart 'Server locator point' {
        $hashtableValue['ServerLocatorPoint'] = [string](& $scriptBlockRegistry $strCcmKey 'SMSSLP')
    }
    & $scriptBlockPart 'DNS suffix and internet management point' {
        $objClient = New-Object -ComObject 'Microsoft.SMS.Client'
        $hashtableValue['DnsSuffix'] = [string]$objClient.GetDnsSuffix()
        $hashtableValue['InternetManagementPoint'] = [string]$objClient.GetInternetManagementPointFQDN()
    }
    & $scriptBlockPart 'Proxy management point' {
        $arrProxy = @(Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_MPProxyInformation | Where-Object { $_.State -eq 'Active' })
        $hashtableValue['ProxyManagementPoint'] = [string](@($arrProxy | ForEach-Object { [string]$_.Name }) -join ', ')
    }
    & $scriptBlockPart 'Client GUID' {
        $hashtableValue['ClientId'] = [string](Get-CimInstance -Namespace 'root\ccm' -ClassName CCM_Client).ClientId
    }
    & $scriptBlockPart 'Folders' {
        $strLogPath = [string](& $scriptBlockRegistry 'HKLM:\SOFTWARE\Microsoft\CCM\Logging\@Global' 'LogDirectory')
        if ([string]::IsNullOrEmpty($strLogPath)) {
            $strLogPath = Join-Path -Path $env:SystemRoot -ChildPath 'CCM\Logs'
        }
        $hashtableValue['LogPath'] = $strLogPath
        $hashtableValue['SetupPath'] = Join-Path -Path $env:SystemRoot -ChildPath 'ccmsetup'
    }
    & $scriptBlockPart 'Cache location' {
        $objCache = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName CacheConfig) | Select-Object -First 1
        $hashtableValue['CachePath'] = [string]$objCache.Location
    }
    $hashtableValue['Problems'] = @($listProblem)
    $hashtableValue['ProblemDetail'] = @($listDetail)
    $hashtableValue
}

$script:scriptBlockPowerSetting = {
    $ErrorActionPreference = 'Stop'
    $strNamespace = 'root\cimv2\power'
    $objPlan = @(Get-CimInstance -Namespace $strNamespace -ClassName Win32_PowerPlan | Where-Object { $_.IsActive }) | Select-Object -First 1
    if ($null -eq $objPlan) {
        throw 'No power plan is active.'
    }
    $strPlanId = [regex]::Match([string]$objPlan.InstanceID, '\{[0-9a-fA-F-]{36}\}').Value
    $hashtableName = @{}
    foreach ($objSetting in @(Get-CimInstance -Namespace $strNamespace -ClassName Win32_PowerSetting)) {
        $hashtableName[[regex]::Match([string]$objSetting.InstanceID, '\{[0-9a-fA-F-]{36}\}').Value] = [string]$objSetting.ElementName
    }
    # Only a setting with a list of choices has a name for its value.
    $hashtableChoice = @{}
    foreach ($objChoice in @(Get-CimInstance -Namespace $strNamespace -ClassName Win32_PowerSettingDefinitionPossibleValue)) {
        $objMatch = [regex]::Match([string]$objChoice.InstanceID, '(\{[0-9a-fA-F-]{36}\})\\(\d+)$')
        if ($objMatch.Success) {
            $hashtableChoice[('{0}|{1}' -f $objMatch.Groups[1].Value, $objMatch.Groups[2].Value)] = [string]$objChoice.ElementName
        }
    }
    $hashtableRow = @{}
    foreach ($objIndex in @(Get-CimInstance -Namespace $strNamespace -ClassName Win32_PowerSettingDataIndex)) {
        $objMatch = [regex]::Match([string]$objIndex.InstanceID, '(\{[0-9a-fA-F-]{36}\})\\(AC|DC)\\(\{[0-9a-fA-F-]{36}\})$')
        if (-not $objMatch.Success -or $objMatch.Groups[1].Value -ne $strPlanId) {
            continue
        }
        $strSettingId = $objMatch.Groups[3].Value
        if (-not $hashtableRow.ContainsKey($strSettingId)) {
            $hashtableRow[$strSettingId] = @{ AC = $null; ACText = ''; DC = $null; DCText = '' }
        }
        $strSource = $objMatch.Groups[2].Value
        $hashtableRow[$strSettingId][$strSource] = [long]$objIndex.SettingIndexValue
        $hashtableRow[$strSettingId]["${strSource}Text"] = [string]$hashtableChoice[('{0}|{1}' -f $strSettingId, $objIndex.SettingIndexValue)]
    }
    [pscustomobject]@{
        PlanName = [string]$objPlan.ElementName
        Settings = @($hashtableRow.Keys | ForEach-Object {
                [pscustomobject]@{
                    Name          = [string]$hashtableName[$_]
                    SettingId     = $_
                    OnPower       = $hashtableRow[$_].AC
                    OnPowerText   = $hashtableRow[$_].ACText
                    OnBattery     = $hashtableRow[$_].DC
                    OnBatteryText = $hashtableRow[$_].DCText
                }
            } | Sort-Object -Property Name, SettingId)
    }
}

# The query names the Name property only, so the value of a variable never leaves WMI.
$script:scriptBlockVariableName = {
    $ErrorActionPreference = 'Stop'
    @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -Query 'SELECT Name FROM CCM_CollectionVariable' |
            ForEach-Object { [string]$_.Name } | Sort-Object -Unique)
}

#endregion Read script blocks

#region Change script block

# Runs on the device. The dry run takes the same path and skips every write.
$script:scriptBlockAgentSettingChange = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$BusyText = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strCcmKey = 'HKLM:\SOFTWARE\Microsoft\CCM'
    $scriptBlockRead = {
        switch ($Name) {
            'SiteCode' { [string](Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'GetAssignedSite').sSiteCode }
            'AutoAssignment' { [string][bool](Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Client).EnableAutoAssignment }
            'DnsSuffix' { [string](New-Object -ComObject 'Microsoft.SMS.Client').GetDnsSuffix() }
            'CachePath' { [string](@(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName CacheConfig) | Select-Object -First 1).Location }
            default {
                $strValueName = @{ HttpPort = 'HttpPort'; HttpsPort = 'HttpsPort'; ServerLocatorPoint = 'SMSSLP' }[$Name]
                $objItem = Get-ItemProperty -LiteralPath $strCcmKey
                if ($null -eq $objItem.PSObject.Properties[$strValueName]) { '' } else { [string]$objItem.$strValueName }
            }
        }
    }
    # The client adds the folder ccmcache to every cache path that it gets, also to a
    # path that ends in ccmcache. So it gets the parent of such a path.
    $strCacheWanted = $Value.TrimEnd('\')
    $strCacheGiven = $strCacheWanted -replace '\\ccmcache\z', ''
    if ($strCacheGiven -match '^[A-Za-z]:\z') {
        $strCacheGiven = '{0}\' -f $strCacheGiven
    }
    $scriptBlockSame = {
        param([string]$strRead)
        if ($Name -eq 'CachePath') {
            $strFound = $strRead.TrimEnd('\')
            if ($strFound -eq $strCacheWanted) {
                return $true
            }
            return ($strCacheWanted -notmatch '\\ccmcache\z' -and $strFound -eq ('{0}\ccmcache' -f $strCacheWanted))
        }
        $strRead -eq $Value
    }
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }

    # A busy text comes only with a restart of the agent, so nothing is written then.
    # The restart adds the warning lines to its own steps, so they are dropped here.
    if ($BusyText) {
        try {
            $strBusy = [string](& ([scriptblock]::Create($BusyText)) (New-Object -TypeName 'System.Collections.Generic.List[string]'))
        } catch {
            $strBusy = 'it is not known whether an installation runs'
        }
        if ($strBusy) {
            return & $scriptBlockResult $false ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy)
        }
    }

    try {
        $strBefore = [string](& $scriptBlockRead)
    } catch {
        $listDetail.Add(('Read: {0}' -f $_.Exception.Message))
        return & $scriptBlockResult $false ('Cannot read {0}. Nothing changed. The action log has the reason.' -f $Name)
    }
    $listStep.Add(('{0} is "{1}".' -f $Name, $strBefore))
    $boolChange = -not (& $scriptBlockSame $strBefore)
    if (-not $boolChange) {
        $listStep.Add(('{0} already has the value. No write is necessary.' -f $Name))
    }

    if ($DryRun) {
        if ($boolChange) {
            $listStep.Add(('Dry run: would set {0} from "{1}" to "{2}".' -f $Name, $strBefore, $Value))
        }
        return & $scriptBlockResult $true ('Dry run: {0} is "{1}". Nothing changed.' -f $Name, $strBefore)
    }

    $strAfter = $strBefore
    if ($boolChange) {
        try {
            switch ($Name) {
                'SiteCode' {
                    $objResult = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'SetAssignedSite' -Arguments @{ sSiteCode = $Value }
                    # The method returns no value on success in some client versions. The read below decides.
                    if ($null -ne $objResult -and $null -ne $objResult.ReturnValue -and $objResult.ReturnValue -ne 0) {
                        throw ('SetAssignedSite returned {0}.' -f $objResult.ReturnValue)
                    }
                }
                'AutoAssignment' {
                    Get-CimInstance -Namespace 'root\ccm' -ClassName SMS_Client | Set-CimInstance -Property @{ EnableAutoAssignment = [System.Convert]::ToBoolean($Value) }
                }
                'DnsSuffix' { (New-Object -ComObject 'Microsoft.SMS.Client').SetDnsSuffix($Value) }
                'CachePath' { (New-Object -ComObject 'UIResource.UIResourceMgr').GetCacheInfo().Location = $strCacheGiven }
                'HttpPort' { Set-ItemProperty -LiteralPath $strCcmKey -Name 'HttpPort' -Value ([int]$Value) -Type DWord }
                'HttpsPort' { Set-ItemProperty -LiteralPath $strCcmKey -Name 'HttpsPort' -Value ([int]$Value) -Type DWord }
                'ServerLocatorPoint' { Set-ItemProperty -LiteralPath $strCcmKey -Name 'SMSSLP' -Value $Value -Type String }
            }
            $strAfter = [string](& $scriptBlockRead)
        } catch {
            $listDetail.Add(('Write: {0}' -f $_.Exception.Message))
            return & $scriptBlockResult $false ('Cannot set {0}. List the agent settings to see its value. The action log has the reason.' -f $Name)
        }
        $listStep.Add(('{0} now reads "{1}".' -f $Name, $strAfter))
        if (-not (& $scriptBlockSame $strAfter)) {
            return & $scriptBlockResult $false ('The client did not keep the new value of {0}.' -f $Name)
        }
    }
    & $scriptBlockResult $true ('{0} is "{1}".' -f $Name, $strAfter)
}

#endregion Change script block

#region Private helpers

function Invoke-DeviceFactRead {
    # .SYNOPSIS
    # Runs one read script block on the device.
    #
    # .DESCRIPTION
    # Uses Invoke-ActionDeviceScript, the connection point of the module.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ScriptBlock
    # The read script block.
    #
    # .PARAMETER ArgumentList
    # The arguments of the block.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceFactRead -ComputerName 'WS01' -ScriptBlock $script:scriptBlockVariableName
    #
    # # Returns the variable names.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [object] The output of the block.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock,

        [Parameter(Mandatory = $false)]
        [object[]]$ArgumentList = @(),

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableArgument = @{ ComputerName = $ComputerName; ScriptBlock = $ScriptBlock; ArgumentList = $ArgumentList }
        if ($null -ne $Credential) {
            $hashtableArgument['Credential'] = $Credential
        }
        Invoke-ActionDeviceScript @hashtableArgument
    }
}

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorHardwareFact {
    # .SYNOPSIS
    # Reads the computer, BIOS, disk, BitLocker and network facts of a device.
    #
    # .DESCRIPTION
    # Read only, over WinRM. BitLocker gives the protection state, the conversion
    # state and the types of the key protectors. It never reads a key or a recovery
    # password. The operating system and the client facts are in the inspection
    # object of Get-DeviceInspection and are not repeated here.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objFact = Get-DeviceInspectorHardwareFact -ComputerName 'WS01'
    #
    # # $objFact.Bios.Version holds the BIOS version.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: CollectedAt, Computer, Bios, Volumes, PhysicalDisks,
    # BitLockerRead, BitLocker, NetworkAdapters, Problems, ProblemDetail.
    #
    # .NOTES
    # A connection failure throws. A part that fails on the device goes to Problems.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        Invoke-DeviceFactRead -ComputerName $ComputerName -ScriptBlock $script:scriptBlockHardwareFact -Credential $Credential
    }
}

function Get-DeviceInspectorClientEvent {
    # .SYNOPSIS
    # Reads the recent Windows events about the Configuration Manager client of a device.
    #
    # .DESCRIPTION
    # Read only, over WinRM. It reads the Application and System logs: all events of
    # the provider Configuration Manager Agent, and events of the service, error and
    # installer providers that name the client. The client log files are not events.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Days
    # How many days back.
    #
    # .PARAMETER Maximum
    # The most events to return, newest first.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objEvent = Get-DeviceInspectorClientEvent -ComputerName 'WS01' -Days 7
    #
    # # $objEvent.Events holds the rows.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Events, MatchCount, Problems, ProblemDetail.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 90)]
        [int]$Days = 7,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 1000)]
        [int]$Maximum = 100,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        Invoke-DeviceFactRead -ComputerName $ComputerName -ScriptBlock $script:scriptBlockClientEvent -ArgumentList @($Days, $Maximum) -Credential $Credential
    }
}

function Get-DeviceInspectorAgentSetting {
    # .SYNOPSIS
    # Reads the settings of the Configuration Manager client of a device.
    #
    # .DESCRIPTION
    # Read only, over WinRM. The client version and the current management point are
    # in the inspection object and are not repeated here. The folder properties ending
    # in Share are administrative share paths that File Explorer can open.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objSetting = Get-DeviceInspectorAgentSetting -ComputerName 'WS01'
    #
    # # $objSetting.HttpPort holds the HTTP port of the client.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: SiteCode, AutoAssignment, HttpPort, HttpsPort,
    # DnsSuffix, InternetManagementPoint, ProxyManagementPoint, ServerLocatorPoint,
    # ClientId, LogPath, LogShare, SetupPath, SetupShare, CachePath, CacheShare,
    # Problems, ProblemDetail. A value that could not be read is $null.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRaw = Invoke-DeviceFactRead -ComputerName $ComputerName -ScriptBlock $script:scriptBlockAgentSetting -Credential $Credential
        $scriptBlockShare = {
            param([string]$strPath)
            if ($strPath -match '^([A-Za-z]):\\(.*)$') {
                return '\\{0}\{1}$\{2}' -f $ComputerName, $Matches[1].ToUpperInvariant(), $Matches[2]
            }
            $null
        }
        [pscustomobject]@{
            SiteCode                = $hashtableRaw['SiteCode']
            AutoAssignment          = $hashtableRaw['AutoAssignment']
            HttpPort                = $hashtableRaw['HttpPort']
            HttpsPort               = $hashtableRaw['HttpsPort']
            DnsSuffix               = $hashtableRaw['DnsSuffix']
            InternetManagementPoint = $hashtableRaw['InternetManagementPoint']
            ProxyManagementPoint    = $hashtableRaw['ProxyManagementPoint']
            ServerLocatorPoint      = $hashtableRaw['ServerLocatorPoint']
            ClientId                = $hashtableRaw['ClientId']
            LogPath                 = $hashtableRaw['LogPath']
            LogShare                = & $scriptBlockShare $hashtableRaw['LogPath']
            SetupPath               = $hashtableRaw['SetupPath']
            SetupShare              = & $scriptBlockShare $hashtableRaw['SetupPath']
            CachePath               = $hashtableRaw['CachePath']
            CacheShare              = & $scriptBlockShare $hashtableRaw['CachePath']
            Problems                = @($hashtableRaw['Problems'])
            ProblemDetail           = @($hashtableRaw['ProblemDetail'])
        }
    }
}

function Set-DeviceInspectorAgentSetting {
    # .SYNOPSIS
    # Changes one setting of the Configuration Manager client of a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM. It reads the value, writes the new value only
    # when it differs, then reads it again. With DryRun it reads and lists the steps.
    #
    # The site can write its own port settings back to a client that reads them from
    # Active Directory or a management point.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # SiteCode, HttpPort, HttpsPort, DnsSuffix, ServerLocatorPoint, CachePath or
    # AutoAssignment.
    #
    # .PARAMETER Value
    # The new value. A site code has three letters or digits. A port is 1 to 65535.
    # AutoAssignment is True or False. CachePath is a folder on a local drive; the
    # client keeps its cache in a folder ccmcache, so a path that does not end in
    # ccmcache gets that folder added. An empty value clears DnsSuffix and
    # ServerLocatorPoint.
    #
    # .PARAMETER RestartAgent
    # Restart the SMS Agent Host service (CcmExec) after the change.
    #
    # .PARAMETER DryRun
    # Read the state and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Set-DeviceInspectorAgentSetting -ComputerName 'WS01' -Name HttpsPort -Value '8443' -DryRun
    #
    # # Lists the change. Nothing changes.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] The action result, see New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Non-throwing contract: a failure on the device gives Succeeded $false. A value
    # that is not valid throws before any connection.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [ValidateSet('SiteCode', 'HttpPort', 'HttpsPort', 'DnsSuffix', 'ServerLocatorPoint', 'CachePath', 'AutoAssignment')]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory = $false)]
        [switch]$RestartAgent,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strHostPattern = '^([A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+)*)?\z'
        $intPort = 0
        $boolValid = switch ($Name) {
            'SiteCode' { $Value -match '^[A-Za-z0-9]{3}\z' }
            'HttpPort' { [int]::TryParse($Value, [ref]$intPort) -and $intPort -ge 1 -and $intPort -le 65535 }
            'HttpsPort' { [int]::TryParse($Value, [ref]$intPort) -and $intPort -ge 1 -and $intPort -le 65535 }
            'DnsSuffix' { $Value -match $strHostPattern }
            'ServerLocatorPoint' { $Value -match $strHostPattern }
            'CachePath' { $Value -match '^[A-Za-z]:\\[^<>:"/|?*]+\z' }
            'AutoAssignment' { $Value -eq 'True' -or $Value -eq 'False' }
        }
        if (-not $boolValid) {
            throw ('The value "{0}" is not valid for {1}.' -f $Value, $Name)
        }
        $hashtableAction = @{
            Action       = 'Agent setting {0}' -f $Name
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockAgentSettingChange
            ArgumentList = @($Name, $Value)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        if ($RestartAgent) {
            $hashtableAction['ArgumentList'] = @($Name, $Value, $script:scriptBlockP20Busy.ToString())
        }
        $objRecord = Invoke-ActionOnDevice @hashtableAction
        if ($RestartAgent -and $objRecord.Succeeded) {
            # The restart of the services file, so each way to restart CcmExec does the same.
            $hashtableAction['ScriptBlock'] = $script:scriptBlockServiceAction
            $hashtableAction['ArgumentList'] = @('Restart', [string[]]@('CcmExec'), $true, 60, $script:scriptBlockP20Busy.ToString())
            $objRestart = Invoke-ActionOnDevice @hashtableAction
            $objRecord.Steps = [string[]](@($objRecord.Steps) + @($objRestart.Steps))
            $objRecord.Detail = [string[]](@($objRecord.Detail) + @($objRestart.Detail))
            if (-not $objRestart.Succeeded) {
                $objRecord.Succeeded = $false
                $objRecord.Summary = '{0} The SMS Agent Host service did not restart. Check the service.' -f $objRecord.Summary
            }
        }
        $objRecord
    }
}

function Get-DeviceInspectorPowerSetting {
    # .SYNOPSIS
    # Reads the settings of the active power plan of a device, on power and on battery.
    #
    # .DESCRIPTION
    # Read only, over WinRM, from root\cimv2\power. A setting with a list of choices
    # also gets the name of the choice.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objPower = Get-DeviceInspectorPowerSetting -ComputerName 'WS01'
    #
    # # $objPower.PlanName = 'Balanced'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: PlanName, Settings.
    #
    # .NOTES
    # A read failure throws.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        Invoke-DeviceFactRead -ComputerName $ComputerName -ScriptBlock $script:scriptBlockPowerSetting -Credential $Credential
    }
}

function Get-DeviceInspectorCollectionVariable {
    # .SYNOPSIS
    # Lists the collection variables of a device. It never returns a secret value.
    #
    # .DESCRIPTION
    # Read only. The names on the device come from the client policy. The function
    # never reads a value from the device. With SiteServer and SiteCode it also reads
    # the variables of the collections of the device with
    # Get-CMDeviceCollectionVariable. A value is returned only when the site says
    # that the variable is not hidden and the name does not look like a secret.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER SiteServer
    # Optional. The computer that runs the SMS Provider.
    #
    # .PARAMETER SiteCode
    # Optional. The site code.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection and the site drive.
    #
    # .EXAMPLE
    # Get-DeviceInspectorCollectionVariable -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
    #
    # # One row for each variable and collection.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Variables, Problems, ProblemDetail. Each variable
    # has Name, CollectionId, OnDevice, Value and ValueState (Shown, Hidden on the
    # site, Name looks secret, or Not read).
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_-]{1,63}(\.[A-Za-z0-9_-]{1,63})*\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [string]$SiteServer,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $listRow = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
        $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $arrDeviceName = @()
        $boolDeviceRead = $false
        try {
            $arrDeviceName = @(Invoke-DeviceFactRead -ComputerName $ComputerName -ScriptBlock $script:scriptBlockVariableName -Credential $Credential | ForEach-Object { [string]$_ })
            $boolDeviceRead = $true
        } catch {
            $listDetail.Add(('Device policy: {0}' -f $_.Exception.Message))
            $listProblem.Add('Device policy: the read failed. The log file has the reason.')
        }

        if (-not [string]::IsNullOrEmpty($SiteServer) -and -not [string]::IsNullOrEmpty($SiteCode)) {
            $objConnection = $null
            try {
                $hashtableSite = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
                if ($PSBoundParameters.ContainsKey('Credential')) {
                    $hashtableSite['Credential'] = $Credential
                }
                $objConnection = Connect-InspectorSite @hashtableSite
                # The site knows the short name. An obsolete record is not the device, and
                # an active record wins over the others.
                $arrResource = @(Get-CMDevice -Name $ComputerName.Split('.')[0] -Fast -DisableWildcardHandling -ErrorAction Stop -WarningAction SilentlyContinue |
                        Where-Object { $null -eq $_.PSObject.Properties['IsObsolete'] -or $_.IsObsolete -ne $true })
                $arrActive = @($arrResource | Where-Object { $null -ne $_.PSObject.Properties['IsActive'] -and $_.IsActive -eq $true })
                if ($arrActive.Count -gt 0) {
                    $arrResource = $arrActive
                }
                if ($arrResource.Count -eq 0) {
                    $listProblem.Add('Site: the site does not know the device.')
                } elseif ($arrResource.Count -gt 1) {
                    $listProblem.Add(('Site: {0} device records have this name. The collections are not read.' -f $arrResource.Count))
                } else {
                    $strQuery = 'SELECT CollectionID FROM SMS_FullCollectionMembership WHERE ResourceID = {0}' -f [int]$arrResource[0].ResourceID
                    foreach ($objMember in @(Invoke-SiteQuery -Query $strQuery)) {
                        $strCollectionId = [string]$objMember.CollectionID
                        # A built-in collection cannot have variables.
                        if ($strCollectionId -like 'SMS*') {
                            continue
                        }
                        $arrVariable = @()
                        try {
                            $arrVariable = @(Get-CMDeviceCollectionVariable -CollectionId $strCollectionId -ErrorAction Stop)
                        } catch {
                            $listDetail.Add(('Variables of {0}: {1}' -f $strCollectionId, $_.Exception.Message))
                            $listProblem.Add(('Site: the variables of collection {0} cannot be read. The log file has the reason.' -f $strCollectionId))
                        }
                        foreach ($objVariable in $arrVariable) {
                            if ($null -eq $objVariable) {
                                continue
                            }
                            $strName = [string]$objVariable.Name
                            $strValue = $null
                            $objMasked = $objVariable.PSObject.Properties['IsMasked']
                            if ($null -eq $objMasked -or $objMasked.Value -ne $false) {
                                $strState = 'Hidden on the site'
                            } elseif ($strName -match 'pass|pwd|pw|secret|token|key|cred') {
                                $strState = 'Name looks secret'
                            } else {
                                $strState = 'Shown'
                                $strValue = [string]$objVariable.Value
                            }
                            $listRow.Add([pscustomobject]@{
                                    Name         = $strName
                                    CollectionId = $strCollectionId
                                    OnDevice     = $(if ($boolDeviceRead) { $arrDeviceName -contains $strName })
                                    Value        = $strValue
                                    ValueState   = $strState
                                })
                        }
                    }
                }
            } catch {
                $strRawText = $_.Exception.Message
                if ($_.Exception.Data.Contains('RawText')) {
                    $strRawText = [string]$_.Exception.Data['RawText']
                }
                $listDetail.Add(('Site: {0}' -f $strRawText))
                $listProblem.Add('Site: the read failed. The log file has the reason.')
            } finally {
                Disconnect-InspectorSite -Connection $objConnection
            }
        }

        foreach ($strName in $arrDeviceName) {
            if (@($listRow | Where-Object { $_.Name -eq $strName }).Count -eq 0) {
                $listRow.Add([pscustomobject]@{ Name = $strName; CollectionId = ''; OnDevice = $true; Value = $null; ValueState = 'Not read' })
            }
        }
        [pscustomobject]@{
            Variables     = @($listRow | Sort-Object -Property Name, CollectionId)
            Problems      = @($listProblem)
            ProblemDetail = @($listDetail)
        }
    }
}

#endregion Public functions
