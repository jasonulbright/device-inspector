# Rows and texts for the window pages of services, health, processes, baselines, device facts and
# deployments. The module dot-sources this file. Every function here works on objects that are already
# read: it opens no connection and changes nothing.

Set-StrictMode -Version Latest

function ConvertTo-DeviceInspectorHardwareRow {
    # .SYNOPSIS
    # Turns the hardware facts of a device into Group, Name and Value rows.
    #
    # .DESCRIPTION
    # One row for each value of the computer, the BIOS, each volume, each physical
    # disk, each BitLocker volume and each network adapter.
    #
    # .PARAMETER Fact
    # The object of Get-DeviceInspectorHardwareFact.
    #
    # .EXAMPLE
    # $arrRow = @(ConvertTo-DeviceInspectorHardwareRow -Fact $objFact)
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Group, Name, Value.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Fact
    )

    process {
        $scriptBlockRow = {
            param([string]$strGroup, [string]$strName, $objValue)
            $strValue = ''
            if ($objValue -is [bool]) {
                $strValue = $(if ($objValue) { 'Yes' } else { 'No' })
            } elseif ($null -ne $objValue) {
                $strValue = [string]$objValue
            }
            [pscustomobject]@{ Group = $strGroup; Name = $strName; Value = $strValue }
        }
        $scriptBlockSize = {
            param($objBytes)
            if ($null -eq $objBytes) {
                return ''
            }
            return ([string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.0} GB', ([double]$objBytes / 1073741824.0)))
        }
        $objComputer = $Fact.Computer
        if ($null -ne $objComputer) {
            & $scriptBlockRow 'Computer' 'Host Name' $objComputer.HostName
            & $scriptBlockRow 'Computer' 'Domain' $objComputer.Domain
            & $scriptBlockRow 'Computer' 'Domain Joined' $objComputer.PartOfDomain
            & $scriptBlockRow 'Computer' 'Manufacturer' $objComputer.Manufacturer
            & $scriptBlockRow 'Computer' 'Model' $objComputer.Model
            & $scriptBlockRow 'Computer' 'Memory' (& $scriptBlockSize $objComputer.TotalMemoryBytes)
            & $scriptBlockRow 'Computer' 'Processor' $objComputer.Processor
            & $scriptBlockRow 'Computer' 'Processors' $objComputer.ProcessorCount
            & $scriptBlockRow 'Computer' 'Cores' $objComputer.CoreCount
            & $scriptBlockRow 'Computer' 'Logical Processors' $objComputer.LogicalCoreCount
            & $scriptBlockRow 'Computer' 'Signed-In User' $objComputer.SignedInUser
        }
        $objBios = $Fact.Bios
        if ($null -ne $objBios) {
            & $scriptBlockRow 'BIOS' 'Manufacturer' $objBios.Manufacturer
            & $scriptBlockRow 'BIOS' 'Version' $objBios.Version
            & $scriptBlockRow 'BIOS' 'Release Date' $objBios.ReleaseDate
            & $scriptBlockRow 'BIOS' 'Serial Number' $objBios.SerialNumber
            & $scriptBlockRow 'BIOS' 'Secure Boot' $objBios.SecureBoot
        }
        foreach ($objVolume in @($Fact.Volumes)) {
            if ($null -eq $objVolume) { continue }
            $strGroup = 'Volume {0}' -f $objVolume.Drive
            & $scriptBlockRow $strGroup 'Label' $objVolume.Label
            & $scriptBlockRow $strGroup 'File System' $objVolume.FileSystem
            & $scriptBlockRow $strGroup 'Size' (& $scriptBlockSize $objVolume.SizeBytes)
            & $scriptBlockRow $strGroup 'Free Space' (& $scriptBlockSize $objVolume.FreeBytes)
        }
        foreach ($objDisk in @($Fact.PhysicalDisks)) {
            if ($null -eq $objDisk) { continue }
            $strGroup = 'Disk {0}' -f $objDisk.Name
            & $scriptBlockRow $strGroup 'Media Type' $objDisk.MediaType
            & $scriptBlockRow $strGroup 'Health' $objDisk.Health
            & $scriptBlockRow $strGroup 'Size' (& $scriptBlockSize $objDisk.SizeBytes)
        }
        if (-not $Fact.BitLockerRead) {
            & $scriptBlockRow 'BitLocker' 'State' 'Not read'
        }
        foreach ($objVolume in @($Fact.BitLocker)) {
            if ($null -eq $objVolume) { continue }
            $strGroup = 'BitLocker {0}' -f $objVolume.Drive
            & $scriptBlockRow $strGroup 'Protection' $objVolume.Protection
            & $scriptBlockRow $strGroup 'Conversion' $objVolume.Conversion
            & $scriptBlockRow $strGroup 'Encrypted' ('{0} %' -f $objVolume.EncryptionPercent)
            & $scriptBlockRow $strGroup 'Key Protectors' $objVolume.KeyProtectors
        }
        foreach ($objAdapter in @($Fact.NetworkAdapters)) {
            if ($null -eq $objAdapter) { continue }
            $strGroup = [string]$objAdapter.Name
            & $scriptBlockRow $strGroup 'MAC Address' $objAdapter.MacAddress
            & $scriptBlockRow $strGroup 'IP Address' $objAdapter.IPAddress
            & $scriptBlockRow $strGroup 'Gateway' $objAdapter.Gateway
            & $scriptBlockRow $strGroup 'DNS Server' $objAdapter.DnsServer
            & $scriptBlockRow $strGroup 'DNS Domain' $objAdapter.DnsDomain
            & $scriptBlockRow $strGroup 'DHCP' $objAdapter.Dhcp
            & $scriptBlockRow $strGroup 'DHCP Server' $objAdapter.DhcpServer
        }
    }
}

function ConvertTo-DeviceInspectorAgentSettingRow {
    # .SYNOPSIS
    # Turns the client agent settings of a device into rows.
    #
    # .DESCRIPTION
    # One row for each setting. ChangeName is the name for
    # Set-DeviceInspectorAgentSetting, or empty when the setting cannot be changed.
    # Folder is the administrative share that File Explorer can open, or empty. A
    # value that was not read shows as 'Not read'.
    #
    # .PARAMETER Setting
    # The object of Get-DeviceInspectorAgentSetting.
    #
    # .EXAMPLE
    # $arrRow = @(ConvertTo-DeviceInspectorAgentSettingRow -Setting $objSetting)
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Name, Value, ChangeName, Folder.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Setting
    )

    process {
        $arrSpec = @(
            @('Assigned Site Code', 'SiteCode', 'SiteCode', ''),
            @('Automatic Site Assignment', 'AutoAssignment', 'AutoAssignment', ''),
            @('HTTP Port', 'HttpPort', 'HttpPort', ''),
            @('HTTPS Port', 'HttpsPort', 'HttpsPort', ''),
            @('DNS Suffix', 'DnsSuffix', 'DnsSuffix', ''),
            @('Internet Management Point', 'InternetManagementPoint', '', ''),
            @('Proxy Management Point', 'ProxyManagementPoint', '', ''),
            @('Server Locator Point', 'ServerLocatorPoint', 'ServerLocatorPoint', ''),
            @('Client ID', 'ClientId', '', ''),
            @('Client Log Folder', 'LogPath', '', 'LogShare'),
            @('ccmsetup Folder', 'SetupPath', '', 'SetupShare'),
            @('Client Cache Folder', 'CachePath', 'CachePath', 'CacheShare')
        )
        foreach ($arrEntry in $arrSpec) {
            $objValue = $Setting.($arrEntry[1])
            $strValue = 'Not read'
            if ($objValue -is [bool]) {
                $strValue = $(if ($objValue) { 'Yes' } else { 'No' })
            } elseif ($null -ne $objValue) {
                $strValue = [string]$objValue
            }
            $strFolder = ''
            if ($arrEntry[3]) {
                $strFolder = [string]$Setting.($arrEntry[3])
            }
            [pscustomobject]@{ Name = $arrEntry[0]; Value = $strValue; ChangeName = $arrEntry[2]; Folder = $strFolder }
        }
    }
}

function ConvertTo-DeviceInspectorConfigItemRow {
    # .SYNOPSIS
    # Turns the configuration items of a compliance report into grid rows.
    #
    # .DESCRIPTION
    # A nested item is indented by two spaces for each level. Violations is one
    # text with each broken rule, its expected value and the value on the device.
    #
    # .PARAMETER Report
    # The object of ConvertFrom-DeviceInspectorComplianceReport.
    #
    # .EXAMPLE
    # $arrRow = @(ConvertTo-DeviceInspectorConfigItemRow -Report $objReport)
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Name, Type, Version, Compliance, Severity, Detected, Violations.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Report
    )

    process {
        foreach ($objItem in @($Report.Items)) {
            if ($null -eq $objItem) { continue }
            $arrText = @(foreach ($objViolation in @($objItem.Violations)) {
                    if ($null -eq $objViolation) { continue }
                    $strText = '{0}: expected {1}, found {2}' -f $objViolation.Rule, $objViolation.Expected, $objViolation.CurrentValue
                    if (-not [string]::IsNullOrEmpty([string]$objViolation.DiscoveryFailure)) {
                        $strText = '{0} ({1})' -f $strText, $objViolation.DiscoveryFailure
                    }
                    $strText
                })
            $strDetected = ''
            if ($null -ne $objItem.Detected) {
                $strDetected = $(if ($objItem.Detected) { 'Yes' } else { 'No' })
            }
            [pscustomobject]@{
                Name       = (' ' * (2 * [int]$objItem.Depth)) + [string]$objItem.Name
                Type       = [string]$objItem.Type
                Version    = [string]$objItem.Version
                Compliance = [string]$objItem.Compliance
                Severity   = [string]$objItem.Severity
                Detected   = $strDetected
                Violations = ($arrText -join '; ')
            }
        }
    }
}

function ConvertTo-DeviceInspectorServiceDetailText {
    # .SYNOPSIS
    # Returns the detail text of one service row.
    #
    # .DESCRIPTION
    # The binary path, the services that the service needs and the services that
    # need it, each with its state.
    #
    # .PARAMETER Service
    # A row of Get-DeviceInspectorService.
    #
    # .EXAMPLE
    # $strText = ConvertTo-DeviceInspectorServiceDetailText -Service $objRow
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
        [pscustomobject]$Service
    )

    process {
        $scriptBlockList = {
            param([object[]]$arrLink)
            $arrText = @(foreach ($objLink in $arrLink) {
                    if ($null -eq $objLink) { continue }
                    '{0} ({1})' -f $objLink.Name, $(if ($objLink.State) { $objLink.State } else { 'unknown' })
                })
            if ($arrText.Count -eq 0) { return 'none' }
            return ($arrText -join ', ')
        }
        @(
            ('{0} ({1})' -f $Service.DisplayName, $Service.Name),
            ('Account: {0}    Process ID: {1}' -f $Service.StartName, $Service.ProcessId),
            ('Path: {0}' -f $Service.PathName),
            ('Needs: {0}' -f (& $scriptBlockList @($Service.RequiredServices))),
            ('Needed By: {0}' -f (& $scriptBlockList @($Service.DependentServices)))
        ) -join [Environment]::NewLine
    }
}

function ConvertTo-DeviceInspectorProgramDetailText {
    # .SYNOPSIS
    # Returns the detail text of one program deployment row.
    #
    # .DESCRIPTION
    # The command line, then each policy property of the deployment as name and
    # value, sorted by name.
    #
    # .PARAMETER Program
    # A row of Get-DeviceInspectorDeployedProgram.
    #
    # .EXAMPLE
    # $strText = ConvertTo-DeviceInspectorProgramDetailText -Program $objRow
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
        [pscustomobject]$Program
    )

    process {
        $listLine = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listLine.Add(('Command Line: {0}' -f $Program.CommandLine))
        $listLine.Add(('Type: {0}    Source: {1}    Version: {2}' -f $Program.Type, $Program.Source, $Program.Version))
        $listLine.Add(('Repeat: {0}    Restart: {1}    Expires (UTC): {2}' -f $Program.RepeatRunBehavior, $(if ($Program.RestartRequired) { 'Yes' } else { 'No' }), $Program.Expires))
        $objPolicy = $Program.Policy
        if ($null -ne $objPolicy) {
            $arrPair = @()
            if ($objPolicy -is [System.Collections.IDictionary]) {
                $arrPair = @(foreach ($strKey in @($objPolicy.Keys)) { [pscustomobject]@{ Name = [string]$strKey; Value = $objPolicy[$strKey] } })
            } else {
                $arrPair = @($objPolicy.PSObject.Properties | Where-Object { $_.Name -match '^(ADV|PKG|PRG|TS)_' })
            }
            foreach ($objPair in @($arrPair | Sort-Object -Property Name)) {
                $listLine.Add(('{0}: {1}' -f $objPair.Name, (@($objPair.Value) -join ', ')))
            }
        }
        $listLine -join [Environment]::NewLine
    }
}

function ConvertTo-DeviceInspectorProcessDetailText {
    # .SYNOPSIS
    # Returns the detail text of one process row.
    #
    # .DESCRIPTION
    # The path, the command line, the parent process ID and the thread count.
    #
    # .PARAMETER Process
    # A row of Get-DeviceInspectorProcessList.
    #
    # .EXAMPLE
    # $strText = ConvertTo-DeviceInspectorProcessDetailText -Process $objRow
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
    # Version: 1.0.20261216.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Process
    )

    process {
        @(
            ('{0}    Parent ID: {1}    Threads: {2}' -f $Process.Name, $Process.ParentProcessId, $Process.ThreadCount),
            ('Path: {0}' -f $Process.ExecutablePath),
            ('Command Line: {0}' -f $Process.CommandLine)
        ) -join [Environment]::NewLine
    }
}

function ConvertTo-DeviceInspectorApplicationDetailText {
    # .SYNOPSIS
    # Returns the detail text of one deployed application row.
    #
    # .DESCRIPTION
    # The publisher, the states that the grid does not show, the description and the error.
    #
    # .PARAMETER Application
    # A row of Get-DeviceInspectorDeployedApplication.
    #
    # .EXAMPLE
    # $strText = ConvertTo-DeviceInspectorApplicationDetailText -Application $objRow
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
    # Version: 1.0.20261216.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Application
    )

    process {
        $arrLine = @(
            [string]$Application.Name,
            ('Publisher: {0}    Revision: {1}    Applicability: {2}' -f $Application.Publisher, $Application.Revision, $Application.ApplicabilityState),
            ('Evaluation State: {0}    Last Evaluation (UTC): {1}' -f $Application.EvaluationState, $Application.LastEvaluation),
            [string]$Application.Description,
            [string]$Application.ErrorText
        )
        @($arrLine -ne '') -join [Environment]::NewLine
    }
}

function ConvertTo-DeviceInspectorProductDetailText {
    # .SYNOPSIS
    # Returns the detail text of one installed product row.
    #
    # .DESCRIPTION
    # The name, the registry view and key, the install location and the install source.
    #
    # .PARAMETER Product
    # A row of Get-DeviceInspectorInstalledProductDetail.
    #
    # .EXAMPLE
    # $strText = ConvertTo-DeviceInspectorProductDetailText -Product $objRow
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
    # Version: 1.0.20261216.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Product
    )

    process {
        @(
            [string]$Product.Name,
            ('View: {0}    Registry Key: {1}' -f $Product.View, $Product.KeyName),
            ('Install Location: {0}' -f $Product.InstallLocation),
            ('Install Source: {0}' -f $Product.InstallSource)
        ) -join [Environment]::NewLine
    }
}

function Get-DeviceInspectorApplicationActionBlock {
    # .SYNOPSIS
    # Tells why an action of one deployed application cannot start, or returns an empty string.
    #
    # .DESCRIPTION
    # Only device-targeted applications take an action. Install, Uninstall and
    # Repair need the action in AllowedActions. Cancel needs a pending job. The
    # device checks again before it acts.
    #
    # .PARAMETER Application
    # A row of Get-DeviceInspectorDeployedApplication.
    #
    # .PARAMETER Operation
    # Install, Uninstall, Repair or Cancel.
    #
    # .EXAMPLE
    # $strWhy = Get-DeviceInspectorApplicationActionBlock -Application $objRow -Operation 'Install'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The reason, or an empty string.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Application,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Install', 'Uninstall', 'Repair', 'Cancel')]
        [string]$Operation
    )

    process {
        if (-not [bool]$Application.IsMachineTarget) {
            return ('{0} is targeted at a user. The tool acts on device-targeted applications only.' -f $Application.Name)
        }
        if ($Operation -eq 'Cancel') {
            $boolPending = @($Application.InProgressActions | Where-Object { $_ }).Count -gt 0 -or (@(5, 6, 7, 8, 9, 10, 17, 18, 19, 20, 21, 28) -contains [int]$Application.EvaluationState)
            if (-not $boolPending) {
                return ('{0} has no pending job.' -f $Application.Name)
            }
            return ''
        }
        if (@($Application.AllowedActions) -notcontains $Operation) {
            return ('The client does not allow {0} for {1} now.' -f $Operation, $Application.Name)
        }
        ''
    }
}

function ConvertTo-DeviceInspectorRemoteRow {
    # .SYNOPSIS
    # Turns the WinRM state and the Remote Control state into Area, Name and Value rows.
    #
    # .PARAMETER WinRm
    # The object of Get-DeviceInspectorWinRmState, or $null.
    #
    # .PARAMETER Control
    # The object of Get-DeviceInspectorRemoteControlStatus, or $null.
    #
    # .PARAMETER LastLaunch
    # The object of Get-DeviceInspectorRemoteControlLastLaunch, or $null.
    #
    # .EXAMPLE
    # $arrRow = @(ConvertTo-DeviceInspectorRemoteRow -WinRm $objState -Control $objStatus)
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Area, Name, Value.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261216.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $false)][AllowNull()][object]$WinRm,
        [Parameter(Mandatory = $false)][AllowNull()][object]$Control,
        [Parameter(Mandatory = $false)][AllowNull()][object]$LastLaunch
    )

    process {
        $scriptBlockRow = {
            param([string]$strArea, [string]$strName, $objValue)
            $strValue = 'Not known'
            if ($objValue -is [bool]) {
                $strValue = $(if ($objValue) { 'Yes' } else { 'No' })
            } elseif ($null -ne $objValue -and [string]$objValue -ne '') {
                $strValue = @($objValue) -join ', '
            }
            [pscustomobject]@{ Area = $strArea; Name = $strName; Value = $strValue }
        }
        if ($null -ne $WinRm) {
            & $scriptBlockRow 'WinRM' 'Answers This Computer' $WinRm.Answers
            if ($WinRm.Succeeded) {
                & $scriptBlockRow 'WinRM' 'Service State' $WinRm.ServiceState
                & $scriptBlockRow 'WinRM' 'Start Type' $WinRm.ServiceStartMode
                & $scriptBlockRow 'WinRM' 'Listeners' $(if (@($WinRm.Listeners).Count) { @($WinRm.Listeners) -join ', ' } else { 'None' })
                & $scriptBlockRow 'WinRM' 'Firewall Rules' $(if (@($WinRm.FirewallRules).Count) { @($WinRm.FirewallRules) -join ', ' } else { 'None' })
                & $scriptBlockRow 'WinRM' 'Group Policy Refuses WinRM' $WinRm.PolicyRefuses
                & $scriptBlockRow 'WinRM' 'Record of an Earlier State' $WinRm.HasRecord
            } else {
                & $scriptBlockRow 'WinRM' 'Read over DCOM' 'Failed. The log file has the reason.'
            }
        }
        if ($null -ne $Control) {
            & $scriptBlockRow 'Remote Control' 'Can Start' $Control.CanLaunch
            if ($Control.BlockReason) { & $scriptBlockRow 'Remote Control' 'Reason' $Control.BlockReason }
            & $scriptBlockRow 'Remote Control' 'Turned On in Client Settings' $Control.Enabled
            & $scriptBlockRow 'Remote Control' 'Access Level' $(switch ([string]$Control.AccessLevel) { '0' { 'No Access' } '1' { 'View Only' } '2' { 'Full Control' } default { $Control.AccessLevel } })
            & $scriptBlockRow 'Remote Control' 'Service State' $Control.ServiceState
            & $scriptBlockRow 'Remote Control' 'User Signed In' $Control.UserSignedIn
            & $scriptBlockRow 'Remote Control' 'Consent' $Control.Consent
            foreach ($strNote in @($Control.Notes)) { & $scriptBlockRow 'Remote Control' 'Note' $strNote }
        }
        if ($null -ne $LastLaunch) {
            & $scriptBlockRow 'Remote Control' 'Last Start (UTC)' ('{0} by {1}: {2}' -f $LastLaunch.StartedAt, $LastLaunch.Account, $LastLaunch.Summary)
        }
    }
}

function ConvertTo-DeviceInspectorResourceRow {
    # .SYNOPSIS
    # Turns the resource records of the site into Resource ID, Name and Value rows.
    #
    # .PARAMETER Record
    # The object of Get-DeviceInspectorResourceRecord.
    #
    # .EXAMPLE
    # $arrRow = @(ConvertTo-DeviceInspectorResourceRow -Record $objRecord)
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ResourceId, Name, Value.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261216.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][object]$Record)

    process {
        $orderedLabel = [ordered]@{
            Name = 'Name'; SiteCode = 'Site Code'; Domain = 'Domain'; ClientType = 'Client Type'; AgentName = 'Agent Name'; AgentVersion = 'Agent Version'
            Active = 'Active'; Approved = 'Approved'; LastCheckIn = 'Last Check-In'; LastClientCheck = 'Last Client Check'; LastPolicyRequest = 'Last Policy Request'
        }
        foreach ($objItem in @($Record.Items | Where-Object { $null -ne $_ })) {
            foreach ($strName in $orderedLabel.Keys) {
                $objProperty = $objItem.PSObject.Properties[$strName]
                if ($null -eq $objProperty) { continue }
                $objValue = $objProperty.Value
                $strValue = $(if ($objValue -is [bool]) { if ($objValue) { 'Yes' } else { 'No' } } else { @($objValue) -join ', ' })
                [pscustomobject]@{ ResourceId = $objItem.ResourceId; Name = $orderedLabel[$strName]; Value = $strValue }
            }
        }
    }
}

function ConvertTo-DeviceInspectorFieldText {
    # .SYNOPSIS
    # Writes the named values of one row as lines of the form Label: value.
    #
    # .DESCRIPTION
    # A value that is empty, or a property that the row does not have, gives no line.
    #
    # .PARAMETER Row
    # The row.
    #
    # .PARAMETER Field
    # An ordered table of label to property name.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorFieldText -Row $objRow -Field ([ordered]@{ 'Package ID' = 'PackageId' })
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string]
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261216.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][object]$Row,
        [Parameter(Mandatory = $true)][System.Collections.IDictionary]$Field
    )

    process {
        $arrLine = @(foreach ($strLabel in $Field.Keys) {
                $objProperty = $Row.PSObject.Properties[[string]$Field[$strLabel]]
                if ($null -eq $objProperty) { continue }
                $objValue = $objProperty.Value
                $strValue = $(if ($objValue -is [bool]) { if ($objValue) { 'Yes' } else { 'No' } } else { @($objValue | Where-Object { $null -ne $_ }) -join ', ' })
                if ($strValue) { '{0}: {1}' -f $strLabel, $strValue }
            })
        $arrLine -join [Environment]::NewLine
    }
}
