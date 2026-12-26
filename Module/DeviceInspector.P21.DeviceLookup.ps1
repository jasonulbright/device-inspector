Set-StrictMode -Version Latest

# Device lookup by name, serial number or MAC address (O-312 to O-318), mark for reimage
# (O-319, O-321) and delete of the site record (O-320). Dot-sourced after
# DeviceInspectorActions.ps1 and DeviceInspector.P21.Collections.ps1.

function ConvertTo-DeviceInspectorSearchTerm {
    # .SYNOPSIS
    # Reads what kind of search text the user entered.
    #
    # .DESCRIPTION
    # Changes nothing. Kind is Mac, NameOrSerial, Invalid or Empty. A MAC address can use
    # colons, hyphens, dots or no separator, and comes back as AA:BB:CC:DD:EE:FF. A name
    # and a serial number look alike, so both are searched.
    #
    # .PARAMETER Text
    # The search text.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorSearchTerm -Text '00-15-5d-01-02-03'
    #
    # # Kind = Mac, Value = 00:15:5D:01:02:03
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Kind, Value.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    process {
        $strText = $Text.Trim()
        $strKind = 'NameOrSerial'
        $strValue = $strText
        if (-not $strText) {
            $strKind = 'Empty'
        } elseif ($strText -match '^(?:[0-9A-Fa-f]{2}([:-])(?:[0-9A-Fa-f]{2}\1){4}[0-9A-Fa-f]{2}|[0-9A-Fa-f]{4}\.[0-9A-Fa-f]{4}\.[0-9A-Fa-f]{4}|[0-9A-Fa-f]{12})\z') {
            $strKind = 'Mac'
            $strValue = (($strText -replace '[:.-]', '').ToUpperInvariant() -replace '(..)(?!$)', '$1:')
        } elseif ($strText.Length -gt 100 -or $strText -match '[''"\\%\x00-\x1F]') {
            $strKind = 'Invalid'
        }
        [pscustomobject]@{ Kind = $strKind; Value = $strValue }
    }
}

function Find-DeviceInspectorDevice {
    # .SYNOPSIS
    # Finds one device by name, serial number or MAC address and returns its card.
    #
    # .DESCRIPTION
    # Changes nothing. Status is Found, NotFound, Ambiguous, Invalid or Failed, with a
    # message. A name is searched first, then a serial number.
    #
    # .PARAMETER SearchText
    # The name, serial number or MAC address.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Find-DeviceInspectorDevice -SearchText 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ'
    #
    # # Status = Found, Device = the card of WS01.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Status, Message, MatchedBy, Candidate, Device. The dates of the card
    # that the site gives (scan, logon) are in UTC.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$SearchText,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $scriptBlockResult = {
            param([string]$strStatus, [string]$strMessage, [string]$strMatched, [object[]]$arrCandidate, [object]$objDevice)
            [pscustomobject]@{ Status = $strStatus; Message = $strMessage; MatchedBy = $strMatched; Candidate = @($arrCandidate); Device = $objDevice }
        }
        $objTerm = ConvertTo-DeviceInspectorSearchTerm -Text $SearchText
        if ($objTerm.Kind -eq 'Empty' -or $objTerm.Kind -eq 'Invalid') {
            return (& $scriptBlockResult 'Invalid' 'Enter a device name, a serial number or a MAC address.' '' @() $null)
        }
        $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableConnect['Credential'] = $Credential
        }
        $objConnection = $null
        try {
            $objConnection = Connect-InspectorSite @hashtableConnect
            $strColumn = 'SELECT ResourceID, Name, ResourceDomainORWorkgroup FROM SMS_R_System WHERE'
            $strMatched = 'MAC address'
            if ($objTerm.Kind -eq 'Mac') {
                $arrFound = @(Invoke-SiteQuery -Query ('{0} MACAddresses = ''{1}''' -f $strColumn, $objTerm.Value))
            } else {
                $strMatched = 'name'
                $arrFound = @(Invoke-SiteQuery -Query ('{0} Name = ''{1}''' -f $strColumn, $objTerm.Value.Split('.')[0]))
                if ($arrFound.Count -eq 0) {
                    $strMatched = 'serial number'
                    $arrId = @(Invoke-SiteQuery -Query ('SELECT ResourceID FROM SMS_G_System_PC_BIOS WHERE SerialNumber = ''{0}''' -f $objTerm.Value) | ForEach-Object { [int]$_.ResourceID } | Sort-Object -Unique)
                    $arrFound = @(foreach ($intId in $arrId) { Invoke-SiteQuery -Query ('{0} ResourceID = {1}' -f $strColumn, $intId) })
                }
            }
            $arrCandidate = @($arrFound | ForEach-Object { [pscustomobject]@{ Name = [string]$_.Name; ResourceId = [int]$_.ResourceID; Domain = [string]$_.ResourceDomainORWorkgroup } })
            if ($arrCandidate.Count -eq 0) {
                return (& $scriptBlockResult 'NotFound' ('No device matches "{0}".' -f $objTerm.Value) '' @() $null)
            }
            if ($arrCandidate.Count -gt 1) {
                return (& $scriptBlockResult 'Ambiguous' ('{0} devices match "{1}" by {2}. Search by the name or the serial number of one device.' -f $arrCandidate.Count, $objTerm.Value, $strMatched) $strMatched $arrCandidate $null)
            }
            $intResource = $arrCandidate[0].ResourceId
            $objSystem = @(Invoke-SiteQuery -Query ('SELECT ResourceID, Name, ResourceDomainORWorkgroup, OperatingSystemNameandVersion, MACAddresses, LastLogonUserName, LastLogonUserDomain, DistinguishedName, LastLogonTimestamp FROM SMS_R_System WHERE ResourceID = {0}' -f $intResource))[0]
            $arrBios = @(Invoke-SiteQuery -Query ('SELECT SerialNumber FROM SMS_G_System_PC_BIOS WHERE ResourceID = {0}' -f $intResource))
            $arrScan = @(Invoke-SiteQuery -Query ('SELECT LastHardwareScan FROM SMS_G_System_WORKSTATION_STATUS WHERE ResourceID = {0}' -f $intResource))
            $scriptBlockValue = {
                param($objSource, [string]$strName)
                if ($null -eq $objSource -or $null -eq $objSource.PSObject.Properties[$strName]) { return $null }
                return $objSource.$strName
            }
            $strUser = [string](& $scriptBlockValue $objSystem 'LastLogonUserName')
            $strUserDomain = [string](& $scriptBlockValue $objSystem 'LastLogonUserDomain')
            if ($strUser -and $strUserDomain) { $strUser = '{0}\{1}' -f $strUserDomain, $strUser }
            $strSerial = ''
            if ($arrBios.Count -gt 0) { $strSerial = [string]$arrBios[0].SerialNumber }
            $objScan = $null
            if ($arrScan.Count -gt 0) { $objScan = $arrScan[0].LastHardwareScan }
            $objDevice = [pscustomobject]@{
                Name              = [string]$objSystem.Name
                ResourceId        = $intResource
                SearchedAt        = [datetime]::Now
                Domain            = [string](& $scriptBlockValue $objSystem 'ResourceDomainORWorkgroup')
                OperatingSystem   = [string](& $scriptBlockValue $objSystem 'OperatingSystemNameandVersion')
                SerialNumber      = $strSerial
                MacAddress        = [string[]]@(& $scriptBlockValue $objSystem 'MACAddresses' | Where-Object { $_ })
                LastHardwareScan  = $objScan
                LastLogonUser     = $strUser
                DistinguishedName = [string](& $scriptBlockValue $objSystem 'DistinguishedName')
                AdLastLogon       = (& $scriptBlockValue $objSystem 'LastLogonTimestamp')
            }
            & $scriptBlockResult 'Found' ('Found by {0}.' -f $strMatched) $strMatched $arrCandidate $objDevice
        } catch {
            Write-Debug -Message $_.Exception.Message
            & $scriptBlockResult 'Failed' ('Site {0} cannot be searched. Check the SMS Provider computer name and the account rights.' -f $SiteCode) '' @() $null
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }
    }
}

function Set-DeviceInspectorReimageMark {
    # .SYNOPSIS
    # Adds a device to the reimage collection with a direct rule.
    #
    # .DESCRIPTION
    # The reimage collection is given by its ID or by a name suffix that exactly one
    # collection has. The add uses Invoke-DeviceInspectorCollectionBatch.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER ReimageCollectionId
    # The collection ID.
    #
    # .PARAMETER ReimageNameSuffix
    # The name suffix, when no ID is set.
    #
    # .PARAMETER ExpectedResourceId
    # Optional. The resource ID of the record that the user saw.
    #
    # .PARAMETER DryRun
    # Check only.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Set-DeviceInspectorReimageMark -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' -ReimageNameSuffix '- Reimage' -DryRun
    #
    # # Checks the add. Nothing changes.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See Invoke-DeviceInspectorCollectionBatch.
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

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^([A-Za-z0-9]{8})?\z')]
        [string]$ReimageCollectionId = '',

        [Parameter(Mandatory = $false)]
        [string]$ReimageNameSuffix = '',

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 2147483647)]
        [int]$ExpectedResourceId = 0,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableSite = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableSite['Credential'] = $Credential
        }
        $scriptBlockRefuse = {
            param([string]$strSummary)
            [pscustomobject]@{
                Record = (New-DeviceInspectorActionRecord -Action 'Mark for reimage' -ComputerName $ComputerName -DryRun $DryRun.IsPresent -Succeeded $false -Summary $strSummary -Steps @() -Account (Get-DeviceInspectorActionAccount -Function 'Set-DeviceInspectorReimageMark' -Parameter @{ SiteServer = $SiteServer } -Credential $Credential))
                Result = @()
            }
        }
        $strId = $ReimageCollectionId
        if (-not $strId) {
            if (-not $ReimageNameSuffix) {
                return (& $scriptBlockRefuse 'The reimage collection is not set. Enter its ID or name suffix in the settings.')
            }
            $objCatalog = Get-DeviceInspectorCollectionCatalog @hashtableSite -Suffix $ReimageNameSuffix
            if ($objCatalog.Warning) {
                return (& $scriptBlockRefuse $objCatalog.Warning)
            }
            if ($objCatalog.Count -ne 1) {
                return (& $scriptBlockRefuse ('{0} collections end with "{1}". The reimage setting needs exactly one.' -f $objCatalog.Count, $ReimageNameSuffix))
            }
            $strId = $objCatalog.Collection[0].CollectionID
        }
        $objResult = Invoke-DeviceInspectorCollectionBatch @hashtableSite -ComputerName $ComputerName -CollectionId $strId -Operation Add -ExpectedResourceId $ExpectedResourceId -DryRun:$DryRun
        $objResult.Record.Action = 'Mark for reimage'
        $objResult
    }
}

function Remove-DeviceInspectorSiteDevice {
    # .SYNOPSIS
    # Deletes the device record of one device from the site.
    #
    # .DESCRIPTION
    # Deletes only when the site has exactly one record with the name and its resource ID is
    # the expected one. The client on the device stays installed; if it still reports, the
    # site makes a new record without the old history. With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ExpectedResourceId
    # The resource ID of the record that the user saw.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER DryRun
    # Check only.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Remove-DeviceInspectorSiteDevice -ComputerName 'WS01' -ExpectedResourceId 16777300 -SiteServer 'sms01' -SiteCode 'XYZ' -DryRun
    #
    # # Checks the record. Nothing changes.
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
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [ValidateRange(1, 2147483647)]
        [int]$ExpectedResourceId,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $boolDryRun = $DryRun.IsPresent
        $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $scriptBlockEnd = {
            param([bool]$boolSucceeded, [string]$strSummary)
            New-DeviceInspectorActionRecord -Action 'Delete from the site' -ComputerName $ComputerName -DryRun $boolDryRun -Succeeded $boolSucceeded -Summary $strSummary -Steps ([string[]]$listStep.ToArray()) -Detail ([string[]]$listDetail.ToArray()) -Account (Get-DeviceInspectorActionAccount -Function 'Remove-DeviceInspectorSiteDevice' -Parameter @{ SiteServer = $SiteServer } -Credential $Credential)
        }
        $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableConnect['Credential'] = $Credential
        }
        $objConnection = $null
        try {
            $objConnection = Connect-InspectorSite @hashtableConnect
            $strShort = $ComputerName.Split('.')[0]
            # The record itself. Get-CMDevice does not return a record that All Systems does not have yet.
            $strQuery = 'SELECT ResourceID FROM SMS_R_System WHERE Name = ''{0}''' -f $strShort
            $arrDevice = @(Invoke-SiteQuery -Query $strQuery)
            if ($arrDevice.Count -ne 1) {
                return (& $scriptBlockEnd $false ('The site has {0} device records named {1}. The delete needs exactly one.' -f $arrDevice.Count, $strShort))
            }
            if ([int]$arrDevice[0].ResourceID -ne $ExpectedResourceId) {
                return (& $scriptBlockEnd $false ('The record of {0} has resource ID {1}, not {2}. Search again.' -f $strShort, $arrDevice[0].ResourceID, $ExpectedResourceId))
            }
            $listStep.Add(('Device {0}, resource ID {1}.' -f $strShort, $ExpectedResourceId))
            if ($boolDryRun) {
                $listStep.Add(('Dry run: would delete the device record {0}.' -f $ExpectedResourceId))
                return (& $scriptBlockEnd $true 'Dry run: the record is there. Nothing changed.')
            }
            Remove-CMResource -ResourceId $ExpectedResourceId -Force -ErrorAction Stop
            if (@(Invoke-SiteQuery -Query $strQuery | Where-Object { [int]$_.ResourceID -eq $ExpectedResourceId }).Count -gt 0) {
                return (& $scriptBlockEnd $false 'The site still shows the record. Search again later.')
            }
            & $scriptBlockEnd $true ('The site deleted the device record of {0}.' -f $strShort)
        } catch {
            Write-Debug -Message $_.Exception.Message
            $listDetail.Add(('Delete on site {0}: {1}' -f $SiteCode, $_.Exception.Message))
            & $scriptBlockEnd $false ('The site did not delete the record. The action log has the reason.')
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }
    }
}
