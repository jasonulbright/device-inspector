Set-StrictMode -Version Latest

# Workstation report: a one-page description of one device, with HTML and text
# output. Dot-source this file in the module after DeviceInspectorActions.ps1: it
# uses Invoke-ActionDeviceScript, New-DeviceInspectorActionRecord,
# Write-DeviceInspectionFile and the read blocks of DeviceInspector.P8.DeviceFacts.ps1
# and DeviceInspector.P28.Defender.ps1.
# The device script block only reads. The only writes are the report file and the
# clipboard of this computer, and both have a dry run.

# Section key and title, in report order.
$script:hashtableReportSection = [ordered]@{
    Identity          = 'Identity'
    OperatingSystem   = 'Operating System'
    Hardware          = 'Hardware'
    PrimaryNetwork    = 'Primary Network'
    Uptime            = 'Uptime'
    PendingRestart    = 'Pending Restart'
    BitLocker         = 'BitLocker on the System Drive'
    ClientCache       = 'Configuration Manager Client Cache'
    Defender          = 'Microsoft Defender'
    Tpm               = 'TPM'
    Firewall          = 'Windows Firewall Profiles'
    WindowsUpdate     = 'Windows Update'
    NetworkAdapters   = 'Network Adapters'
    BlueScreen        = 'Blue Screens'
    DiskHealth        = 'Disk Health'
    InstalledSoftware = 'Installed Software'
    EventErrors       = 'Recent Event Log Errors'
    VendorUpdates     = 'Vendor Updates'
}

#region Device script block

# Runs on the device and reads only. Each section fails alone.
$script:scriptBlockWorkstationReport = {
    param ([string[]]$Section, [int]$SampleSize, [int]$EventDays, [string]$HardwareText, [string]$DefenderText)

    $ErrorActionPreference = 'Stop'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture

    $scriptBlockRow = {
        param([string]$strName, $objValue)
        [pscustomobject]@{ Name = $strName; Value = [string]$objValue }
    }
    $scriptBlockUtc = {
        param($objDate)
        if ($null -eq $objDate) {
            return 'Not known'
        }
        ([datetime]$objDate).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
    }
    $scriptBlockGigabyte = {
        param($objByte)
        [string]::Format($objCulture, '{0:0.0} GB', ([double]$objByte / 1GB))
    }
    $scriptBlockYesNo = {
        param($objValue)
        if ($null -eq $objValue) { return 'Not known' }
        if ([bool]$objValue) { 'Yes' } else { 'No' }
    }
    # The computer, disk, BitLocker and network facts come from the block of
    # Get-DeviceInspectorHardwareFact. It runs once, for the areas of the shown sections.
    $hashtableArea = @{ Identity = 'Computer', 'Bios'; Hardware = 'Computer', 'Volumes'; PrimaryNetwork = 'Network'; BitLocker = 'BitLocker'; DiskHealth = 'PhysicalDisks' }
    $arrArea = @($Section | Where-Object { $hashtableArea.ContainsKey($_) } | ForEach-Object { $hashtableArea[$_] } | Sort-Object -Unique)
    $objFact = $null
    if ($arrArea.Count -gt 0) {
        $objFact = & ([scriptblock]::Create($HardwareText)) $arrArea
    }
    # A failed area fails the section that needs it, with the reason of the device.
    $scriptBlockNeed = {
        param([string[]]$arrLabel)
        foreach ($strLabel in $arrLabel) {
            $strPrefix = '{0}: ' -f $strLabel
            foreach ($strProblem in @($objFact.ProblemDetail)) {
                if ($strProblem.StartsWith($strPrefix)) { throw $strProblem.Substring($strPrefix.Length) }
            }
        }
    }

    $hashtableRead = @{
        Identity          = {
            & $scriptBlockNeed 'Computer', 'BIOS'
            & $scriptBlockRow 'Host Name' $objFact.Computer.HostName
            & $scriptBlockRow 'Domain' $objFact.Computer.Domain
            & $scriptBlockRow 'Manufacturer' $objFact.Computer.Manufacturer
            & $scriptBlockRow 'Model' $objFact.Computer.Model
            & $scriptBlockRow 'Serial Number' $objFact.Bios.SerialNumber
            $strUser = [string]$objFact.Computer.SignedInUser
            if (-not $strUser) { $strUser = 'No user is signed in at the console' }
            & $scriptBlockRow 'Signed-In User' $strUser
        }
        OperatingSystem   = {
            $objOs = Get-CimInstance -ClassName Win32_OperatingSystem
            $objVersion = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
            $strBuild = [string]$objOs.BuildNumber
            if ($null -ne $objVersion.PSObject.Properties['UBR']) {
                $strBuild = '{0}.{1}' -f $strBuild, $objVersion.UBR
            }
            & $scriptBlockRow 'Caption' $objOs.Caption
            & $scriptBlockRow 'Version' $objOs.Version
            & $scriptBlockRow 'Build' $strBuild
            & $scriptBlockRow 'Architecture' $objOs.OSArchitecture
        }
        Hardware          = {
            & $scriptBlockNeed 'Computer', 'Volumes'
            & $scriptBlockRow 'Processor' $objFact.Computer.Processor
            & $scriptBlockRow 'Logical Processors' $objFact.Computer.LogicalCoreCount
            & $scriptBlockRow 'Memory' (& $scriptBlockGigabyte $objFact.Computer.TotalMemoryBytes)
            foreach ($objDisk in @($objFact.Volumes)) {
                & $scriptBlockRow ('Drive {0}' -f $objDisk.Drive) ('{0} free of {1}' -f (& $scriptBlockGigabyte $objDisk.FreeBytes), (& $scriptBlockGigabyte $objDisk.SizeBytes))
            }
        }
        PrimaryNetwork    = {
            & $scriptBlockNeed 'Network'
            $objAdapter = @($objFact.NetworkAdapters) | Select-Object -First 1
            if ($null -eq $objAdapter) {
                & $scriptBlockRow 'Adapter' 'No adapter has an IP address'
                return
            }
            & $scriptBlockRow 'Adapter' $objAdapter.Name
            & $scriptBlockRow 'IP Address' $objAdapter.IPAddress
            & $scriptBlockRow 'MAC Address' $objAdapter.MacAddress
        }
        Uptime            = {
            $objOs = Get-CimInstance -ClassName Win32_OperatingSystem
            $objSpan = $objOs.LocalDateTime - $objOs.LastBootUpTime
            & $scriptBlockRow 'Last Start' (& $scriptBlockUtc $objOs.LastBootUpTime)
            & $scriptBlockRow 'Uptime' ('{0} days {1} hours {2} minutes' -f $objSpan.Days, $objSpan.Hours, $objSpan.Minutes)
        }
        PendingRestart    = {
            $boolServicing = Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
            $boolUpdate = Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
            $objManager = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager'
            $boolRename = ($null -ne $objManager.PSObject.Properties['PendingFileRenameOperations'])
            & $scriptBlockRow 'Component Based Servicing' (& $scriptBlockYesNo $boolServicing)
            & $scriptBlockRow 'Windows Update' (& $scriptBlockYesNo $boolUpdate)
            & $scriptBlockRow 'File Rename Operations' (& $scriptBlockYesNo $boolRename)
            $boolClient = $null
            try {
                $objReboot = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUtilities' -MethodName 'DetermineIfRebootPending'
                if ($objReboot.ReturnValue -eq 0) {
                    $boolClient = ([bool]$objReboot.RebootPending -or [bool]$objReboot.IsHardRebootPending)
                }
            } catch {
                $boolClient = $null
            }
            & $scriptBlockRow 'Configuration Manager Client' (& $scriptBlockYesNo $boolClient)
        }
        BitLocker         = {
            & $scriptBlockNeed 'BitLocker'
            $objVolume = @($objFact.BitLocker) | Where-Object { $_.Drive -eq $env:SystemDrive } | Select-Object -First 1
            if ($null -eq $objVolume) {
                & $scriptBlockRow 'Protection' 'The system drive cannot be encrypted or BitLocker is not available'
                return
            }
            & $scriptBlockRow 'Drive' $objVolume.Drive
            & $scriptBlockRow 'Protection' $objVolume.Protection
        }
        ClientCache       = {
            $objConfig = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheConfig') | Select-Object -First 1
            if ($null -eq $objConfig) {
                throw 'The client has no cache settings (CacheConfig).'
            }
            $longUsed = 0
            $arrItem = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheInfoEx')
            foreach ($objItem in $arrItem) {
                $longUsed += [long]$objItem.ContentSize
            }
            & $scriptBlockRow 'Location' $objConfig.Location
            & $scriptBlockRow 'Used' ([string]::Format($objCulture, '{0:0} MB in {1} items', ($longUsed / 1024), $arrItem.Count))
            & $scriptBlockRow 'Limit' ('{0} MB' -f $objConfig.Size)
        }
        Defender          = {
            # The block of Get-DeviceInspectorDefenderStatus.
            $objStatus = & ([scriptblock]::Create($DefenderText))
            & $scriptBlockRow 'Antivirus Enabled' (& $scriptBlockYesNo $objStatus.AntivirusEnabled)
            & $scriptBlockRow 'Real-Time Protection' (& $scriptBlockYesNo $objStatus.RealTimeProtectionEnabled)
            & $scriptBlockRow 'Signature Version' $objStatus.SignatureVersion
            & $scriptBlockRow 'Signature Date' (& $scriptBlockUtc $objStatus.SignatureLastUpdated)
        }
        Tpm               = {
            $objTpm = @(Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftTpm' -ClassName Win32_Tpm) | Select-Object -First 1
            if ($null -eq $objTpm) {
                & $scriptBlockRow 'Present' 'No'
                return
            }
            & $scriptBlockRow 'Present' 'Yes'
            & $scriptBlockRow 'Enabled' (& $scriptBlockYesNo $objTpm.IsEnabled_InitialValue)
            & $scriptBlockRow 'Activated' (& $scriptBlockYesNo $objTpm.IsActivated_InitialValue)
            & $scriptBlockRow 'Specification Version' $objTpm.SpecVersion
        }
        Firewall          = {
            foreach ($objProfile in @(Get-NetFirewallProfile -PolicyStore ActiveStore)) {
                $strState = 'Off'
                if ([string]$objProfile.Enabled -eq 'True') { $strState = 'On' }
                & $scriptBlockRow $objProfile.Name $strState
            }
        }
        WindowsUpdate     = {
            $objResult = (New-Object -ComObject 'Microsoft.Update.AutoUpdate').Results
            & $scriptBlockRow 'Last Successful Scan by Automatic Updates' (& $scriptBlockUtc $objResult.LastSearchSuccessDate)
            & $scriptBlockRow 'Last Successful Installation by Automatic Updates' (& $scriptBlockUtc $objResult.LastInstallationSuccessDate)
            $objHotFix = @(Get-CimInstance -ClassName Win32_QuickFixEngineering | Where-Object { $null -ne $_.InstalledOn } |
                    Sort-Object -Property InstalledOn -Descending) | Select-Object -First 1
            if ($null -ne $objHotFix) {
                & $scriptBlockRow 'Newest Installed Windows Package' ('{0} on {1}' -f $objHotFix.HotFixID, ([datetime]$objHotFix.InstalledOn).ToString('yyyy-MM-dd', $objCulture))
            }
        }
        NetworkAdapters   = {
            foreach ($objAdapter in @(Get-CimInstance -ClassName Win32_NetworkAdapter -Filter 'PhysicalAdapter = TRUE')) {
                $strState = 'Disabled'
                if ($objAdapter.NetEnabled) { $strState = 'Enabled' }
                $objConfiguration = @(Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration -Filter ('Index = {0}' -f $objAdapter.DeviceID)) | Select-Object -First 1
                $strAddress = ''
                if ($null -ne $objConfiguration) { $strAddress = @($objConfiguration.IPAddress) -join ', ' }
                & $scriptBlockRow $objAdapter.Name ('{0}; MAC {1}; IP {2}' -f $strState, $objAdapter.MACAddress, $strAddress)
            }
        }
        BlueScreen        = {
            $arrEvent = @()
            try {
                $arrEvent = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 })
            } catch {
                if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { throw }
            }
            & $scriptBlockRow 'Bug Check Events in the System Log' $arrEvent.Count
            if ($arrEvent.Count -gt 0) {
                & $scriptBlockRow 'Newest' (& $scriptBlockUtc $arrEvent[0].TimeCreated)
            }
        }
        DiskHealth        = {
            & $scriptBlockNeed 'Physical disks'
            foreach ($objDisk in @($objFact.PhysicalDisks)) {
                & $scriptBlockRow $objDisk.Name ('{0}; {1}' -f $objDisk.Health, (& $scriptBlockGigabyte $objDisk.SizeBytes))
            }
            # Most virtual disks and some controllers do not report a SMART prediction.
            try {
                $arrPredict = @(Get-CimInstance -Namespace 'root\wmi' -ClassName MSStorageDriver_FailurePredictStatus)
                & $scriptBlockRow 'SMART Failure Predicted' (& $scriptBlockYesNo (@($arrPredict | Where-Object { $_.PredictFailure }).Count -gt 0))
            } catch {
                & $scriptBlockRow 'SMART Failure Predicted' 'The disks do not report it'
            }
        }
        InstalledSoftware = {
            $arrKey = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall')
            $arrEntry = @(foreach ($strKey in $arrKey) {
                    if (-not (Test-Path -LiteralPath $strKey)) { continue }
                    foreach ($objKey in @(Get-ChildItem -LiteralPath $strKey)) {
                        $strName = [string]$objKey.GetValue('DisplayName')
                        if (-not $strName -or $objKey.GetValue('SystemComponent') -eq 1 -or $objKey.GetValue('ParentKeyName')) { continue }
                        [pscustomobject]@{ Name = $strName; Version = [string]$objKey.GetValue('DisplayVersion'); Installed = [string]$objKey.GetValue('InstallDate') }
                    }
                })
            & $scriptBlockRow 'Count' $arrEntry.Count
            # The sample holds the newest entries by install date.
            foreach ($objEntry in @($arrEntry | Sort-Object -Property @{ Expression = 'Installed'; Descending = $true }, Name | Select-Object -First $SampleSize)) {
                & $scriptBlockRow $objEntry.Name $objEntry.Version
            }
        }
        EventErrors       = {
            $datetimeStart = (Get-Date).AddDays(-$EventDays)
            foreach ($strLog in 'System', 'Application') {
                $intCount = 0
                try {
                    Get-WinEvent -FilterHashtable @{ LogName = $strLog; Level = 1, 2; StartTime = $datetimeStart } | ForEach-Object { $intCount++ }
                } catch {
                    if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { throw }
                }
                & $scriptBlockRow ('{0} log, critical and error events in {1} days' -f $strLog, $EventDays) $intCount
            }
        }
    }

    foreach ($strKey in $Section) {
        if (-not $hashtableRead.ContainsKey($strKey)) {
            continue
        }
        try {
            $arrRow = @(& $hashtableRead[$strKey])
            [pscustomobject]@{ Key = $strKey; Rows = $arrRow; Error = '' }
        } catch {
            [pscustomobject]@{ Key = $strKey; Rows = @(); Error = [string]$_.Exception.Message }
        }
    }
}

#endregion Device script block

#region Public functions

function Get-DeviceInspectorReportSection {
    # .SYNOPSIS
    # Lists the report sections and whether the report shows each one.
    #
    # .DESCRIPTION
    # A settings file hides sections:
    # {"workstationReport":{"hidden":["Tpm","EventErrors"]}}. It changes nothing.
    #
    # .PARAMETER SettingsPath
    # Optional. The settings file. A file that does not exist hides nothing.
    #
    # .PARAMETER HiddenSection
    # Optional. More sections to hide.
    #
    # .EXAMPLE
    # Get-DeviceInspectorReportSection
    #
    # # Key, Title and Shown for each section.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Key, Title, Shown.
    #
    # .NOTES
    # Throws when the settings file is not valid JSON.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]$SettingsPath,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$HiddenSection = @()
    )

    process {
        $arrHidden = @($HiddenSection)
        if ($SettingsPath -and (Test-Path -LiteralPath $SettingsPath -PathType Leaf)) {
            try {
                $objSettings = Get-Content -LiteralPath $SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
            } catch {
                throw 'The report settings file is not valid JSON.'
            }
            if ($null -ne $objSettings -and $null -ne $objSettings.PSObject.Properties['workstationReport'] -and
                $null -ne $objSettings.workstationReport.PSObject.Properties['hidden']) {
                $arrHidden += @($objSettings.workstationReport.hidden)
            }
        }
        foreach ($strKey in $script:hashtableReportSection.Keys) {
            [pscustomobject]@{ Key = $strKey; Title = $script:hashtableReportSection[$strKey]; Shown = ($arrHidden -notcontains $strKey) }
        }
    }
}

function Get-DeviceInspectorWorkstationReport {
    # .SYNOPSIS
    # Reads the workstation report of one device.
    #
    # .DESCRIPTION
    # Reads every shown section over WinRM in one connection. A hidden section is
    # not read. A section that fails has Status Failed and the other sections stay.
    # It changes nothing. Call it again to refresh the report.
    #
    # The vendor update section shows the rows that the caller passes in
    # VendorUpdate, each with Name and Value. This function loads and runs no
    # extension code.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .PARAMETER SettingsPath
    # Optional. The settings file that hides sections.
    #
    # .PARAMETER HiddenSection
    # Optional. Sections to hide.
    #
    # .PARAMETER SoftwareSampleSize
    # The number of installed software entries in the sample.
    #
    # .PARAMETER EventDays
    # The number of days for the event log count.
    #
    # .PARAMETER VendorUpdate
    # Optional. Rows for the vendor update section.
    #
    # .EXAMPLE
    # $objReport = Get-DeviceInspectorWorkstationReport -ComputerName 'WS01'
    #
    # # One entry in Sections for each shown section.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, CollectedAt, Reached, Message,
    # Sections, Detail. Each section: Key, Title, Status (OK, Failed or Not read),
    # Rows (Name, Value).
    #
    # .NOTES
    # Non-throwing contract for a device that does not answer: Reached is $false.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]$SettingsPath,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$HiddenSection = @(),

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 100)]
        [int]$SoftwareSampleSize = 10,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 90)]
        [int]$EventDays = 7,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$VendorUpdate = @()
    )

    process {
        $hashtableSectionArgument = @{ HiddenSection = $HiddenSection }
        if ($SettingsPath) {
            $hashtableSectionArgument['SettingsPath'] = $SettingsPath
        }
        $arrShown = @(Get-DeviceInspectorReportSection @hashtableSectionArgument | Where-Object { $_.Shown })
        $arrRead = @($arrShown | Where-Object { $_.Key -ne 'VendorUpdates' } | ForEach-Object { $_.Key })

        $hashtableResult = @{}
        $boolReached = $true
        $strMessage = ''
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        if ($arrRead.Count -gt 0) {
            $hashtableArgument = @{
                ComputerName = $ComputerName
                ScriptBlock  = $script:scriptBlockWorkstationReport
                ArgumentList = @($arrRead, $SoftwareSampleSize, $EventDays, $script:scriptBlockHardwareFact.ToString(), $script:scriptBlockDefenderRead.ToString())
            }
            if ($PSBoundParameters.ContainsKey('Credential')) {
                $hashtableArgument['Credential'] = $Credential
            }
            try {
                foreach ($objRaw in @(Invoke-ActionDeviceScript @hashtableArgument)) {
                    $hashtableResult[[string]$objRaw.Key] = $objRaw
                }
            } catch {
                $boolReached = $false
                $strMessage = 'The device cannot be read over WinRM. The log file has the reason.'
                $listDetail.Add(('Device read: {0}' -f $_.Exception.Message))
            }
        }

        $listSection = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
        foreach ($objSection in $arrShown) {
            $strStatus = 'Not read'
            $arrRow = @()
            if ($objSection.Key -eq 'VendorUpdates') {
                if ($VendorUpdate.Count -gt 0) {
                    $strStatus = 'OK'
                    $arrRow = @($VendorUpdate | ForEach-Object { [pscustomobject]@{ Name = [string]$_.Name; Value = [string]$_.Value } })
                }
            } elseif ($hashtableResult.ContainsKey($objSection.Key)) {
                $objRaw = $hashtableResult[$objSection.Key]
                if ([string]::IsNullOrEmpty([string]$objRaw.Error)) {
                    $strStatus = 'OK'
                    $arrRow = @($objRaw.Rows | Where-Object { $null -ne $_ } | ForEach-Object { [pscustomobject]@{ Name = [string]$_.Name; Value = [string]$_.Value } })
                } else {
                    $strStatus = 'Failed'
                    $listDetail.Add(('{0}: {1}' -f $objSection.Title, $objRaw.Error))
                }
            }
            $listSection.Add([pscustomobject]@{ Key = $objSection.Key; Title = $objSection.Title; Status = $strStatus; Rows = $arrRow })
        }

        [pscustomobject]@{
            ComputerName = $ComputerName
            CollectedAt  = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            Reached      = $boolReached
            Message      = $strMessage
            Sections     = [object[]]$listSection.ToArray()
            Detail       = [string[]]$listDetail.ToArray()
        }
    }
}

function ConvertTo-DeviceInspectorWorkstationReportText {
    # .SYNOPSIS
    # Returns the workstation report as plain text.
    #
    # .DESCRIPTION
    # The raw reasons in Detail are not part of the text.
    #
    # .PARAMETER Report
    # The object that Get-DeviceInspectorWorkstationReport returns.
    #
    # .EXAMPLE
    # $strText = ConvertTo-DeviceInspectorWorkstationReportText -Report $objReport
    #
    # # Lines with a heading for each section.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The text.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Report
    )

    process {
        $listLine = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listLine.Add(('Workstation report: {0}' -f $Report.ComputerName))
        $listLine.Add(('Collected at (UTC): {0}' -f $Report.CollectedAt))
        if (-not $Report.Reached) {
            $listLine.Add($Report.Message)
        }
        foreach ($objSection in @($Report.Sections)) {
            $listLine.Add('')
            $listLine.Add($objSection.Title)
            if ($objSection.Status -eq 'Failed') {
                $listLine.Add('  This section could not be read.')
            } elseif (@($objSection.Rows).Count -eq 0) {
                $listLine.Add('  No data.')
            } else {
                foreach ($objRow in @($objSection.Rows)) {
                    $listLine.Add(('  {0}: {1}' -f ($objRow.Name -replace '\s+', ' '), ($objRow.Value -replace '\s+', ' ')))
                }
            }
        }
        ($listLine -join "`r`n") + "`r`n"
    }
}

function ConvertTo-DeviceInspectorWorkstationReportHtml {
    # .SYNOPSIS
    # Returns the workstation report as a self-contained HTML document.
    #
    # .DESCRIPTION
    # The page has no script and no external resource. Every value is HTML encoded.
    # The raw reasons in Detail are not part of the page.
    #
    # .PARAMETER Report
    # The object that Get-DeviceInspectorWorkstationReport returns.
    #
    # .EXAMPLE
    # $strHtml = ConvertTo-DeviceInspectorWorkstationReportHtml -Report $objReport
    #
    # # A complete HTML document.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The HTML text.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Report
    )

    process {
        $scriptBlockEncode = { param($objValue) [System.Net.WebUtility]::HtmlEncode([string]$objValue) }
        $listLine = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listLine.Add('<!DOCTYPE html>')
        $listLine.Add('<html lang="en"><head><meta charset="utf-8">')
        $listLine.Add(('<title>Workstation report: {0}</title>' -f (& $scriptBlockEncode $Report.ComputerName)))
        $listLine.Add('<style>body{font-family:Segoe UI,Arial,sans-serif;margin:24px;color:#1b1b1b}h1{font-size:22px}h2{font-size:17px;margin-top:28px;border-bottom:1px solid #ccc;padding-bottom:4px}table{border-collapse:collapse;font-size:13px}th,td{border:1px solid #c8c8c8;padding:4px 10px;text-align:left;vertical-align:top}th{background:#f3f3f3;font-weight:normal}.meta{color:#555;font-size:13px}.problem{color:#a4262c}</style>')
        $listLine.Add('</head><body>')
        $listLine.Add(('<h1>Workstation report: {0}</h1>' -f (& $scriptBlockEncode $Report.ComputerName)))
        $listLine.Add(('<p class="meta">Collected at (UTC) {0}.</p>' -f (& $scriptBlockEncode $Report.CollectedAt)))
        if (-not $Report.Reached) {
            $listLine.Add(('<p class="problem">{0}</p>' -f (& $scriptBlockEncode $Report.Message)))
        }
        foreach ($objSection in @($Report.Sections)) {
            $listLine.Add(('<h2>{0}</h2>' -f (& $scriptBlockEncode $objSection.Title)))
            if ($objSection.Status -eq 'Failed') {
                $listLine.Add('<p class="problem">This section could not be read.</p>')
            } elseif (@($objSection.Rows).Count -eq 0) {
                $listLine.Add('<p>No data.</p>')
            } else {
                $listLine.Add('<table>')
                foreach ($objRow in @($objSection.Rows)) {
                    $listLine.Add(('<tr><th scope="row">{0}</th><td>{1}</td></tr>' -f (& $scriptBlockEncode $objRow.Name), (& $scriptBlockEncode $objRow.Value)))
                }
                $listLine.Add('</table>')
            }
        }
        $listLine.Add('</body></html>')
        $listLine -join "`r`n"
    }
}

function Export-DeviceInspectorWorkstationReport {
    # .SYNOPSIS
    # Writes the workstation report to an HTML file or a text file.
    #
    # .DESCRIPTION
    # The file name ends in .html or .htm for HTML and in .txt for text. An existing
    # file is replaced. With DryRun nothing is written.
    #
    # .PARAMETER Report
    # The object that Get-DeviceInspectorWorkstationReport returns.
    #
    # .PARAMETER Path
    # The file path.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .EXAMPLE
    # Export-DeviceInspectorWorkstationReport -Report $objReport -Path 'C:\reports\ws01.html'
    #
    # # Writes the HTML file.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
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
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Report,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('\.(html?|txt)\z')]
        [string]$Path,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun
    )

    process {
        $strFullPath = $PSCmdlet.GetUnresolvedProviderPathFromPSPath($Path)
        $hashtableRecord = @{ Action = 'Export workstation report'; ComputerName = $Report.ComputerName; DryRun = $DryRun.IsPresent }
        $hashtableRecord['Account'] = Get-DeviceInspectorActionAccount -Function 'Export-DeviceInspectorWorkstationReport'
        if ($DryRun.IsPresent) {
            return New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $true -Summary 'Dry run: no file was written.' -Steps @('Dry run: would write: {0}' -f $strFullPath)
        }
        if ($strFullPath -match '\.txt\z') {
            $strText = ConvertTo-DeviceInspectorWorkstationReportText -Report $Report
        } else {
            $strText = ConvertTo-DeviceInspectorWorkstationReportHtml -Report $Report
        }
        try {
            $null = Write-DeviceInspectionFile -Path $strFullPath -Text $strText
        } catch {
            return New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $false -Summary 'The report file was not written. The action log has the reason.' -Steps @() -Detail @('Write: {0}' -f $_.Exception.Message)
        }
        New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $true -Summary ('The report was written to {0}.' -f $strFullPath) -Steps @('Wrote: {0}' -f $strFullPath)
    }
}

function Copy-DeviceInspectorWorkstationReport {
    # .SYNOPSIS
    # Puts the workstation report as text on the clipboard.
    #
    # .PARAMETER Report
    # The object that Get-DeviceInspectorWorkstationReport returns.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .EXAMPLE
    # Copy-DeviceInspectorWorkstationReport -Report $objReport
    #
    # # The report text is on the clipboard.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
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
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Report,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun
    )

    process {
        $hashtableRecord = @{ Action = 'Copy workstation report'; ComputerName = $Report.ComputerName; DryRun = $DryRun.IsPresent }
        $hashtableRecord['Account'] = Get-DeviceInspectorActionAccount -Function 'Copy-DeviceInspectorWorkstationReport'
        $strText = ConvertTo-DeviceInspectorWorkstationReportText -Report $Report
        if ($DryRun.IsPresent) {
            return New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $true -Summary 'Dry run: the clipboard was not changed.' -Steps @('Dry run: would copy {0} characters.' -f $strText.Length)
        }
        try {
            Set-Clipboard -Value $strText -ErrorAction Stop
        } catch {
            return New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $false -Summary 'The clipboard was not changed. The action log has the reason.' -Steps @() -Detail @('Clipboard: {0}' -f $_.Exception.Message)
        }
        New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $true -Summary 'The report is on the clipboard.' -Steps @('Copied {0} characters.' -f $strText.Length)
    }
}

#endregion Public functions
