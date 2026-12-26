Set-StrictMode -Version Latest

# Collection membership for many devices (O-297 to O-311): the collection list with its
# status, the host list from text, the members of one collection, and add or remove of
# direct rules for a list of devices. Dot-sourced after DeviceInspectorActions.ps1.
# Site facts come from WQL reads; changes go through the ConfigurationManager cmdlets.

function ConvertTo-DeviceInspectorHostList {
    # .SYNOPSIS
    # Splits pasted text into device names.
    #
    # .DESCRIPTION
    # Accepts new lines, spaces, tabs, commas and semicolons. Removes duplicates without
    # regard to case. A name with other characters goes to Invalid.
    #
    # .PARAMETER Text
    # The text.
    #
    # .PARAMETER Limit
    # The most devices of one batch.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorHostList -Text 'WS01, ws01; WS02'
    #
    # # Name = WS01, WS02; Duplicate = 1.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Name, Invalid, Duplicate, Limit, OverLimit, Warning.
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
        [string]$Text,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 10000)]
        [int]$Limit = 200
    )

    process {
        $listName = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listInvalid = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $setSeen = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
        $intDuplicate = 0
        $arrItem = @($Text -split '[\s,;]+' | Where-Object { $_ })
        # Two names with different domains are two devices. A short name is the same device
        # as a full name that starts with it.
        $setFullShort = New-Object -TypeName 'System.Collections.Generic.HashSet[string]' -ArgumentList ([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($strItem in $arrItem) {
            if ($strItem -match '^[A-Za-z0-9_-]+\.[A-Za-z0-9_.-]+\z') { [void]$setFullShort.Add($strItem.Split('.')[0]) }
        }
        foreach ($strItem in $arrItem) {
            if ($strItem -notmatch '^[A-Za-z0-9_.-]{1,255}\z') {
                $listInvalid.Add($strItem)
            } elseif (($strItem.Contains('.') -or -not $setFullShort.Contains($strItem)) -and $setSeen.Add($strItem.TrimEnd('.'))) {
                $listName.Add($strItem)
            } else {
                $intDuplicate++
            }
        }
        $strWarning = ''
        if ($listName.Count -gt $Limit) {
            $strWarning = 'The list has {0} devices. The limit is {1}. Shorten the list.' -f $listName.Count, $Limit
        }
        [pscustomobject]@{
            Name      = [string[]]$listName.ToArray()
            Invalid   = [string[]]$listInvalid.ToArray()
            Duplicate = $intDuplicate
            Limit     = $Limit
            OverLimit = ($listName.Count -gt $Limit)
            Warning   = $strWarning
        }
    }
}

function Select-DeviceInspectorCollectionBySuffix {
    # .SYNOPSIS
    # Keeps the collections whose name ends with one of the suffixes.
    #
    # .DESCRIPTION
    # Without suffixes, every collection stays. Changes nothing.
    #
    # .PARAMETER Collections
    # Collection objects with a Name property.
    #
    # .PARAMETER Suffix
    # Name suffixes.
    #
    # .EXAMPLE
    # Select-DeviceInspectorCollectionBySuffix -Collections $arrCollection -Suffix '- Install'
    #
    # # The collections that end with "- Install".
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject]
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Collections,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$Suffix = @()
    )

    process {
        $arrSuffix = @($Suffix | Where-Object { -not [string]::IsNullOrEmpty($_) })
        foreach ($objCollection in $Collections) {
            if ($null -eq $objCollection) { continue }
            $strName = [string]$objCollection.Name
            if ($arrSuffix.Count -eq 0 -or @($arrSuffix | Where-Object { $strName.EndsWith($_, [System.StringComparison]::OrdinalIgnoreCase) }).Count -gt 0) {
                $objCollection
            }
        }
    }
}

function Get-DeviceInspectorCollectionCatalog {
    # .SYNOPSIS
    # Reads the device collections of the site with the status of the read.
    #
    # .DESCRIPTION
    # Changes nothing. A missing console or a site that does not answer gives a Warning and
    # an empty list, not an exception.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER Suffix
    # Optional name suffixes to keep.
    #
    # .PARAMETER BatchLimit
    # The device limit of one membership change.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Get-DeviceInspectorCollectionCatalog -SiteServer 'sms01' -SiteCode 'XYZ'
    #
    # # Collections, Count, RefreshedAt and Warning.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] SiteServer, SiteCode, RefreshedAt, Count, BatchLimit, Warning, Collection.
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
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$SiteCode,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$Suffix = @(),

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 10000)]
        [int]$BatchLimit = 200,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $scriptBlockResult = {
            param([string]$strWarning, [object[]]$arrCollection)
            [pscustomobject]@{
                SiteServer  = $SiteServer
                SiteCode    = $SiteCode
                RefreshedAt = [datetime]::Now
                Count       = @($arrCollection).Count
                BatchLimit  = $BatchLimit
                Warning     = $strWarning
                Collection  = @($arrCollection)
            }
        }
        if (-not $SiteServer -or $SiteCode -notmatch '^[A-Za-z0-9]{3}\z') {
            return (& $scriptBlockResult 'The site server and the site code are not set.' @())
        }
        $objConsole = Test-DeviceInspectorConsole
        if (-not $objConsole.Available) {
            return (& $scriptBlockResult $objConsole.Message @())
        }
        $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableConnect['Credential'] = $Credential
        }
        $objConnection = $null
        try {
            $objConnection = Connect-InspectorSite @hashtableConnect
            $arrCollection = @(foreach ($objItem in @(Invoke-SiteQuery -Query 'SELECT CollectionID, Name, MemberCount, LastMemberChangeTime, Comment, LimitToCollectionID FROM SMS_Collection WHERE CollectionType = 2')) {
                    $strId = [string]$objItem.CollectionID
                    [pscustomobject]@{
                        CollectionID        = $strId
                        Name                = [string]$objItem.Name
                        MemberCount         = [int]$objItem.MemberCount
                        LastChange          = $objItem.LastMemberChangeTime
                        Comment             = [string]$objItem.Comment
                        LimitToCollectionID = [string]$objItem.LimitToCollectionID
                        IsBuiltIn           = $strId.StartsWith('SMS', [System.StringComparison]::OrdinalIgnoreCase)
                    }
                })
            $arrCollection = @(Select-DeviceInspectorCollectionBySuffix -Collections $arrCollection -Suffix $Suffix | Sort-Object -Property Name)
            & $scriptBlockResult '' $arrCollection
        } catch {
            Write-Debug -Message $_.Exception.Message
            & $scriptBlockResult ('The collections of site {0} cannot be read. Check the SMS Provider computer name and the account rights.' -f $SiteCode) @()
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }
    }
}

function Get-DeviceInspectorCollectionMemberList {
    # .SYNOPSIS
    # Reads the device members of one collection.
    #
    # .DESCRIPTION
    # Changes nothing. RuleSource is Direct for a member with a direct rule, else Other
    # (query, include or another rule).
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER CollectionId
    # The collection ID.
    #
    # .PARAMETER Maximum
    # The most rows.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Get-DeviceInspectorCollectionMemberList -SiteServer 'sms01' -SiteCode 'XYZ' -CollectionId 'XYZ0001F'
    #
    # # One row for each member.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Name, ResourceId, Domain, RuleSource, LastSeen.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{8}\z')]
        [string]$CollectionId,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 100000)]
        [int]$Maximum = 5000,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableConnect['Credential'] = $Credential
        }
        $objConnection = $null
        try {
            $objConnection = Connect-InspectorSite @hashtableConnect
            $strQuery = 'SELECT ResourceID, Name, Domain, IsDirect, LastActiveTime FROM SMS_CM_RES_COLL_{0} ORDER BY Name' -f $CollectionId.ToUpperInvariant()
            foreach ($objMember in @(Invoke-SiteQuery -Query $strQuery | Select-Object -First $Maximum)) {
                $strSource = 'Other'
                if ($true -eq $objMember.IsDirect) { $strSource = 'Direct' }
                [pscustomobject]@{
                    Name       = [string]$objMember.Name
                    ResourceId = [int]$objMember.ResourceID
                    Domain     = [string]$objMember.Domain
                    RuleSource = $strSource
                    LastSeen   = $objMember.LastActiveTime
                }
            }
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }
    }
}

function Test-DeviceInspectorRecordDomain {
    # .SYNOPSIS
    # Returns $true when the site record is in the domain of a full device name.
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)][int]$ResourceId,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName
    )

    $strName = $ComputerName.TrimEnd('.')
    $strDomain = $strName.Substring($strName.IndexOf('.') + 1)
    $objRecord = @(Invoke-SiteQuery -Query ('SELECT ResourceID, FullDomainName, ResourceDomainORWorkgroup, ResourceNames FROM SMS_R_System WHERE ResourceID = {0}' -f $ResourceId)) | Select-Object -First 1
    if ($null -eq $objRecord) { return $false }
    $hashtableValue = @{}
    foreach ($strProperty in 'FullDomainName', 'ResourceDomainORWorkgroup', 'ResourceNames') {
        if ($null -ne $objRecord.PSObject.Properties[$strProperty]) { $hashtableValue[$strProperty] = $objRecord.$strProperty }
    }
    ([string]$hashtableValue['FullDomainName'] -eq $strDomain) -or ([string]$hashtableValue['ResourceDomainORWorkgroup'] -eq $strDomain) -or
    (@($hashtableValue['ResourceNames']) -contains $strName)
}

function Invoke-DeviceInspectorCollectionBatch {
    # .SYNOPSIS
    # Adds or removes the direct rules of a list of devices in one collection.
    #
    # .DESCRIPTION
    # Checks each device first: exactly one site record, no rule already (add) or a direct
    # rule (remove), member of the limiting collection (add). After the changes it starts one
    # membership update, waits up to 60 seconds, and asks each changed client for machine
    # policy. Built-in collections and lists over the limit are refused. With DryRun it
    # changes nothing. The result has one row for each device and one record for the log.
    #
    # .PARAMETER ComputerName
    # The device names.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER CollectionId
    # The collection ID.
    #
    # .PARAMETER Operation
    # Add or Remove.
    #
    # .PARAMETER ExpectedResourceId
    # Optional, for one device: the resource ID of the record that the user saw.
    #
    # .PARAMETER Limit
    # The most devices of one batch.
    #
    # .PARAMETER DryRun
    # Check only.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorCollectionBatch -ComputerName 'WS01','WS02' -SiteServer 'sms01' -SiteCode 'XYZ' -CollectionId 'XYZ0001F' -Operation Add -DryRun
    #
    # # One result row for WS01 and one for WS02.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Record (see New-DeviceInspectorActionRecord) and Result (rows with
    # Hostname, Status, ResourceId, Detail).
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
        [string[]]$ComputerName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{8}\z')]
        [string]$CollectionId,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Add', 'Remove')]
        [string]$Operation,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 10000)]
        [int]$Limit = 200,

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 2147483647)]
        [int]$ExpectedResourceId = 0,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $boolDryRun = $DryRun.IsPresent
        $strAction = 'Remove devices from collection'
        if ($Operation -eq 'Add') { $strAction = 'Add devices to collection' }
        $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listRow = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $scriptBlockRow = {
            param([string]$strHost, [string]$strStatus, [int]$intResource, [string]$strText)
            $listRow.Add([pscustomobject]@{ Hostname = $strHost; Status = $strStatus; ResourceId = $intResource; Detail = $strText })
        }
        $strTarget = $ComputerName[0]
        if ($ComputerName.Count -gt 1) { $strTarget = '{0} devices' -f $ComputerName.Count }
        $scriptBlockEnd = {
            param([bool]$boolSucceeded, [string]$strSummary)
            foreach ($objRow in $listRow) { $listStep.Add(('{0}: {1}. {2}' -f $objRow.Hostname, $objRow.Status, $objRow.Detail)) }
            [pscustomobject]@{
                Record = (New-DeviceInspectorActionRecord -Action $strAction -ComputerName $strTarget -DryRun $boolDryRun -Succeeded $boolSucceeded -Summary $strSummary -Steps ([string[]]$listStep.ToArray()) -Detail ([string[]]$listDetail.ToArray()) -Account (Get-DeviceInspectorActionAccount -Function 'Invoke-DeviceInspectorCollectionBatch' -Parameter @{ SiteServer = $SiteServer } -Credential $Credential))
                Result = @($listRow.ToArray())
            }
        }
        if ($CollectionId.StartsWith('SMS', [System.StringComparison]::OrdinalIgnoreCase)) {
            return (& $scriptBlockEnd $false ('{0} is a built-in collection. Built-in collections have no direct membership rules.' -f $CollectionId))
        }
        if ($ExpectedResourceId -gt 0 -and $ComputerName.Count -ne 1) {
            return (& $scriptBlockEnd $false 'A resource ID applies to one device only. Nothing changed.')
        }
        if ($ComputerName.Count -gt $Limit) {
            return (& $scriptBlockEnd $false ('The list has {0} devices. The limit is {1}. Nothing changed.' -f $ComputerName.Count, $Limit))
        }
        $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableConnect['Credential'] = $Credential
        }
        $objConnection = $null
        try {
            $objConnection = Connect-InspectorSite @hashtableConnect
            $objCollection = Get-CMDeviceCollection -Id $CollectionId -ErrorAction Stop
            if ($null -eq $objCollection) {
                return (& $scriptBlockEnd $false ('The site has no device collection {0}.' -f $CollectionId))
            }
            $listStep.Add(('Collection {0} {1}.' -f $CollectionId, [string]$objCollection.Name))
            $strLimitId = ''
            if ($Operation -eq 'Add') {
                if ($null -eq $objCollection.PSObject.Properties['LimitToCollectionID']) {
                    return (& $scriptBlockEnd $false ('The limiting collection of {0} cannot be read.' -f $CollectionId))
                }
                $strLimitId = [string]$objCollection.LimitToCollectionID
            }
            $listChanged = New-Object -TypeName 'System.Collections.Generic.List[object]'
            foreach ($strHost in $ComputerName) {
                $intResource = 0
                try {
                    $strShort = $strHost.Split('.')[0]
                    $arrDevice = @(Get-CMDevice -Name $strShort -Fast -DisableWildcardHandling -ErrorAction Stop -WarningAction SilentlyContinue)
                    if ($arrDevice.Count -eq 0) { & $scriptBlockRow $strHost 'Not found' 0 'The site has no device record with this name.'; continue }
                    if ($strHost.TrimEnd('.').Contains('.')) {
                        $arrDevice = @($arrDevice | Where-Object { Test-DeviceInspectorRecordDomain -ResourceId ([int]$_.ResourceID) -ComputerName $strHost })
                        if ($arrDevice.Count -eq 0) { & $scriptBlockRow $strHost 'Other domain' 0 'No record with this name is in the domain of the name.'; continue }
                    }
                    if ($arrDevice.Count -gt 1) { & $scriptBlockRow $strHost 'Ambiguous' 0 ('The site has {0} records with this name.' -f $arrDevice.Count); continue }
                    $intResource = [int]$arrDevice[0].ResourceID
                    if ($ExpectedResourceId -gt 0 -and $intResource -ne $ExpectedResourceId) {
                        & $scriptBlockRow $strHost 'Failed' $intResource ('The record has resource ID {0}, not {1}. Search again.' -f $intResource, $ExpectedResourceId); continue
                    }
                    $arrRule = @(Get-CMDeviceCollectionDirectMembershipRule -CollectionId $CollectionId -ResourceId $intResource -ErrorAction Stop)
                    if ($Operation -eq 'Remove' -and $arrRule.Count -eq 0) { & $scriptBlockRow $strHost 'Skipped' $intResource 'No direct rule. A query or include rule is not changed.'; continue }
                    if ($Operation -eq 'Add' -and $arrRule.Count -gt 0) { & $scriptBlockRow $strHost 'Skipped' $intResource 'A direct rule is there.'; continue }
                    if ($strLimitId -and @(Get-CMCollectionMember -CollectionId $strLimitId -ResourceId $intResource -ErrorAction Stop).Count -eq 0) {
                        & $scriptBlockRow $strHost 'Skipped' $intResource ('Not a member of the limiting collection {0}.' -f $strLimitId); continue
                    }
                    if ($boolDryRun) {
                        & $scriptBlockRow $strHost 'Would change' $intResource ('Dry run: would {0} the direct rule.' -f $Operation.ToLowerInvariant())
                        continue
                    }
                    if ($Operation -eq 'Remove') {
                        Remove-CMDeviceCollectionDirectMembershipRule -CollectionId $CollectionId -ResourceId $intResource -Force -ErrorAction Stop
                    } else {
                        Add-CMDeviceCollectionDirectMembershipRule -CollectionId $CollectionId -ResourceId $intResource -ErrorAction Stop
                    }
                    $listChanged.Add([pscustomobject]@{ Host = $strHost; Short = $strShort; Id = $intResource })
                } catch {
                    $listDetail.Add(('{0}: {1}' -f $strHost, $_.Exception.Message))
                    & $scriptBlockRow $strHost 'Failed' $intResource 'The site did not answer or refused. The action log has the reason.'
                }
            }
            if ($boolDryRun) {
                return (& $scriptBlockEnd $true 'Dry run: the site answers. Nothing changed.')
            }
            if ($listChanged.Count -gt 0) {
                $setPending = New-Object -TypeName 'System.Collections.Generic.List[object]'
                foreach ($objItem in $listChanged) { $setPending.Add($objItem) }
                $boolUpdated = $false
                try {
                    Invoke-CMCollectionUpdate -CollectionId $CollectionId -ErrorAction Stop
                    $boolUpdated = $true
                    $listStep.Add(('Started a membership update of {0}.' -f $CollectionId))
                } catch {
                    $listStep.Add('The membership update did not start. The site updates the collection on its schedule.')
                    $listDetail.Add(('Membership update: {0}' -f $_.Exception.Message))
                }
                for ($intTry = 0; $boolUpdated -and $intTry -lt 12 -and $setPending.Count -gt 0; $intTry++) {
                    Start-Sleep -Seconds 5
                    foreach ($objItem in $setPending.ToArray()) {
                        try {
                            $boolDirect = @(Get-CMCollectionMember -CollectionId $CollectionId -ResourceId $objItem.Id -ErrorAction Stop | Where-Object { $true -eq $_.IsDirect }).Count -gt 0
                            if ($boolDirect -eq ($Operation -eq 'Add')) { [void]$setPending.Remove($objItem) }
                        } catch {
                            Write-Debug -Message $_.Exception.Message
                        }
                    }
                }
                foreach ($objItem in $listChanged) {
                    $strText = 'The rule is changed and the site shows the new membership.'
                    if (-not $boolUpdated -or $setPending.Contains($objItem)) { $strText = 'The rule is changed. The site does not show the new membership yet.' }
                    try {
                        Invoke-CMClientAction -DeviceName $objItem.Short -ActionType 'ClientNotificationRequestMachinePolicyNow' -ErrorAction Stop
                        $strText = '{0} Sent the machine policy notification.' -f $strText
                    } catch {
                        $strText = '{0} The notification failed; the client gets the change at its next policy cycle.' -f $strText
                        $listDetail.Add(('{0}: notification: {1}' -f $objItem.Host, $_.Exception.Message))
                    }
                    & $scriptBlockRow $objItem.Host 'Changed' $objItem.Id $strText
                }
            }
            $intFailed = @($listRow | Where-Object { $_.Status -in 'Failed', 'Not found', 'Ambiguous', 'Other domain' }).Count
            & $scriptBlockEnd ($intFailed -eq 0) ('{0} of {1} devices changed, {2} failed or not found.' -f $listChanged.Count, $ComputerName.Count, $intFailed)
        } catch {
            Write-Debug -Message $_.Exception.Message
            $listDetail.Add(('Site {0}: {1}' -f $SiteCode, $_.Exception.Message))
            & $scriptBlockEnd $false ('Cannot run the action on site {0}. The action log has the reason.' -f $SiteCode)
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }
    }
}
