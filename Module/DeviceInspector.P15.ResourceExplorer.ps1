Set-StrictMode -Version Latest

# The resource data that the site holds for one device. The module dot-sources this file, so its functions belong
# to DeviceInspectorCommon and use its helpers. Read only: it uses Get-CMDevice on the site
# drive and never connects to the device.

#region Public functions

function Get-DeviceInspectorResourceRecord {
    # .SYNOPSIS
    # Reads the resource record that the ConfigMgr site holds for a device.
    #
    # .DESCRIPTION
    # Read only. Get-CMDevice gives the device record (SMS_CombinedDeviceResources).
    # Get-CMDevice with Resource gives the discovery record, which alone holds the
    # names of the discovery agents. The site can hold more than one record for one
    # name; the function returns every one. It never throws for a site failure.
    #
    # .PARAMETER ComputerName
    # The device name. A domain suffix is removed.
    #
    # .PARAMETER SiteServer
    # The computer that runs the SMS Provider.
    #
    # .PARAMETER SiteCode
    # The three-character site code.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorResourceRecord -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt (UTC), State (Found, NotFound,
    # SiteMissing, ConsoleMissing, Failed), Provider, Items, Problems, ProblemDetail.
    # Each item holds ResourceId, Name, SiteCode, Domain, ClientType, AgentName,
    # AgentVersion, Active, Approved, LastCheckIn, LastClientCheck and
    # LastPolicyRequest. The times are UTC text, or $null.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_-]{1,63}(\.[A-Za-z0-9_-]{1,63}){0,10}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [ValidatePattern('^[A-Za-z0-9_.-]{0,255}\z')]
        [string]$SiteServer = '',

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [ValidatePattern('^([A-Za-z0-9]{3})?\z')]
        [string]$SiteCode = '',

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strName = $ComputerName.Split('.')[0]
        $strState = 'Failed'
        $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
        $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $strServerText = $SiteServer
        if ($strServerText -eq '') {
            $strServerText = '(not set)'
        }
        $strCodeText = $SiteCode
        if ($strCodeText -eq '') {
            $strCodeText = '(not set)'
        }

        $objConsole = $null
        if ($SiteServer -ne '' -and $SiteCode -ne '') {
            $objConsole = Test-DeviceInspectorConsole
        }
        if ($null -eq $objConsole) {
            $strState = 'SiteMissing'
            $listProblem.Add('No site is set. Enter the SMS Provider and the site code.')
        } elseif (-not $objConsole.Available) {
            $strState = 'ConsoleMissing'
            $listProblem.Add($objConsole.Message)
        } else {
            $objConnection = $null
            try {
                $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
                if ($PSBoundParameters.ContainsKey('Credential')) {
                    $hashtableConnect['Credential'] = $Credential
                }
                $objConnection = Connect-InspectorSite @hashtableConnect
                # The cmdlet warns about a wildcard in Name even with DisableWildcardHandling.
                $arrDevice = @(Get-CMDevice -Name $strName -Fast -DisableWildcardHandling -ErrorAction Stop -WarningAction SilentlyContinue)
                foreach ($objDevice in $arrDevice) {
                    $intResourceId = [int]$objDevice.ResourceID
                    $strAgentName = ''
                    try {
                        $arrAgent = @(foreach ($objRecord in @(Get-CMDevice -ResourceId $intResourceId -Resource -Fast -ErrorAction Stop -WarningAction SilentlyContinue)) {
                                $objProperty = $objRecord.PSObject.Properties['AgentName']
                                if ($null -ne $objProperty) {
                                    @($objProperty.Value) | Where-Object { $_ }
                                }
                            })
                        $strAgentName = @($arrAgent | Select-Object -Unique) -join ', '
                    } catch {
                        $listProblem.Add('The agent names cannot be read. The log file has the reason.')
                        $listDetail.Add(('Resource record {0}: {1}' -f $intResourceId, $_.Exception.Message))
                    }
                    $strType = ''
                    if ($null -ne $objDevice.ClientType) {
                        $strType = switch ([int]$objDevice.ClientType) {
                            0 { 'Legacy' }
                            1 { 'Computer' }
                            3 { 'Device' }
                            default { [string]$_ }
                        }
                    }
                    $strApproved = ''
                    if ($null -ne $objDevice.IsApproved) {
                        $strApproved = switch ([int]$objDevice.IsApproved) {
                            0 { 'Not approved' }
                            1 { 'Approved' }
                            2 { 'Not applicable' }
                            default { [string]$_ }
                        }
                    }
                    $boolActive = $null
                    if ($null -ne $objDevice.IsActive) {
                        $boolActive = [bool]$objDevice.IsActive
                    }
                    $listItem.Add([pscustomobject]@{
                            ResourceId        = $intResourceId
                            Name              = [string]$objDevice.Name
                            SiteCode          = [string]$objDevice.SiteCode
                            Domain            = [string]$objDevice.Domain
                            ClientType        = $strType
                            AgentName         = $strAgentName
                            AgentVersion      = [string]$objDevice.ClientVersion
                            Active            = $boolActive
                            Approved          = $strApproved
                            LastCheckIn       = ConvertTo-InspectionTimestamp -Value $objDevice.LastActiveTime
                            LastClientCheck   = ConvertTo-InspectionTimestamp -Value $objDevice.LastClientCheckTime
                            LastPolicyRequest = ConvertTo-InspectionTimestamp -Value $objDevice.LastPolicyRequest
                        })
                }
                if ($listItem.Count -eq 0) {
                    $strState = 'NotFound'
                    $listProblem.Add(('No device named {0} exists in site {1}.' -f $strName, $SiteCode))
                } else {
                    $strState = 'Found'
                    if ($listItem.Count -gt 1) {
                        $listProblem.Add(('{0} resource records share the name {1}.' -f $listItem.Count, $strName))
                    }
                }
            } catch {
                # Connect-InspectorSite throws a fixed message and keeps the raw text in Data.
                if ($_.Exception.Data.Contains('RawText')) {
                    $listProblem.Add($_.Exception.Message)
                    $listDetail.Add([string]$_.Exception.Data['RawText'])
                } else {
                    $listProblem.Add('The device data of the site cannot be read. The log file has the reason.')
                    $listDetail.Add([string]$_.Exception.Message)
                }
            } finally {
                Disconnect-InspectorSite -Connection $objConnection
            }
        }
        [pscustomobject]@{
            ComputerName  = $strName
            ReadAt        = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            State         = $strState
            Provider      = 'SMS Provider: {0} / {1}' -f $strServerText, $strCodeText
            Items         = [object[]]@($listItem)
            Problems      = [string[]]@($listProblem)
            ProblemDetail = [string[]]@($listDetail)
        }
    }
}

#endregion Public functions
