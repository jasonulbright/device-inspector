Set-StrictMode -Version Latest

# Status messages of one device, read from the site. The module dot-sources this file, so
# its functions belong to DeviceInspectorCommon and use its helpers. Read only.
#
# Get-CMSiteStatusMessage has no record limit and returns no insertion strings, so the
# reads are WQL queries through Invoke-SiteQuery.
#
# Every value that goes into a query is validated against a pattern without quote or
# backslash characters, or is a number or a date that the function formats itself.

# WQL compares the unsigned severity of the site as a signed 32-bit number.
$script:hashtableStatusSeverityFilter = @{
    Information = 1073741824
    Warning     = -2147483648
    Error       = -1073741824
}

# The message files of the three standard status message modules.
$script:hashtableStatusMessageFile = @{
    'SMS Client'   = 'climsgs.dll'
    'SMS Provider' = 'provmsgs.dll'
    'SMS Server'   = 'srvmsgs.dll'
}

$script:hashtableStatusAttributeName = @{
    400 = 'Package ID'
    401 = 'Deployment ID'
    402 = 'Collection ID'
    403 = 'User Name'
    404 = 'Distribution Point'
    405 = 'Policy ID'
    406 = 'Policy Assignment ID'
    407 = 'Software Metering Rule ID'
    408 = 'Client ID'
    409 = 'Site Code'
    410 = 'Package Version'
    411 = 'Time Key'
    412 = 'Unique Update ID'
    413 = 'Product ID'
    414 = 'CI Assignment ID'
    415 = 'Object ID'
    416 = 'Object Type'
    426 = 'MAC Address'
    427 = 'SMBIOS ID'
    428 = 'Application ID'
    429 = 'Application Version'
}

#region Private helpers

function Get-StatusMessageTemplate {
    # .SYNOPSIS
    # Reads the text of one status message from the message file of the console.
    #
    # .DESCRIPTION
    # Loads climsgs.dll, provmsgs.dll or srvmsgs.dll as a data file from the folder of
    # the Configuration Manager console and reads the message with FormatMessage. The
    # text keeps its insert marks (%1 and more). It returns an empty text when the
    # console, the file or the message is not there.
    #
    # .PARAMETER ModuleName
    # The module name of the status message.
    #
    # .PARAMETER MessageId
    # The message ID.
    #
    # .PARAMETER Severity
    # The severity of the status message, as the site returns it.
    #
    # .EXAMPLE
    # Get-StatusMessageTemplate -ModuleName 'SMS Client' -MessageId 10008 -Severity 1073741824
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The message text, or an empty text.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$ModuleName,

        [Parameter(Mandatory = $true)]
        [uint32]$MessageId,

        [Parameter(Mandatory = $true)]
        [uint32]$Severity
    )

    process {
        $strFileName = $script:hashtableStatusMessageFile[$ModuleName]
        $strConsole = [string]$env:SMS_ADMIN_UI_PATH
        if (-not $strFileName -or -not $strConsole) {
            return ''
        }
        $strPath = Join-Path -Path (Join-Path -Path $strConsole -ChildPath '00000409') -ChildPath $strFileName
        if (-not (Test-Path -LiteralPath $strPath -PathType Leaf)) {
            return ''
        }
        if (-not ('DeviceInspector.MessageFile' -as [type])) {
            Add-Type -Namespace 'DeviceInspector' -Name 'MessageFile' -MemberDefinition @'
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr LoadLibraryEx(string file, IntPtr reserved, uint flags);
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern uint FormatMessage(uint flags, IntPtr source, uint id, uint language, System.Text.StringBuilder buffer, uint size, IntPtr arguments);
[DllImport("kernel32.dll")] public static extern bool FreeLibrary(IntPtr module);
'@
        }
        # LOAD_LIBRARY_AS_DATAFILE: nothing in the file runs.
        $intptrModule = [DeviceInspector.MessageFile]::LoadLibraryEx($strPath, [IntPtr]::Zero, 2)
        if ($intptrModule -eq [IntPtr]::Zero) {
            return ''
        }
        try {
            # The message ID in the file carries the severity bits.
            $uintId = [uint32](([uint64]$Severity -band 3221225472) -bor [uint64]$MessageId)
            $objBuffer = New-Object -TypeName 'System.Text.StringBuilder' -ArgumentList 16384
            # FORMAT_MESSAGE_FROM_HMODULE and FORMAT_MESSAGE_IGNORE_INSERTS.
            $uintLength = [DeviceInspector.MessageFile]::FormatMessage(2560, $intptrModule, $uintId, 0, $objBuffer, 16384, [IntPtr]::Zero)
            if ($uintLength -eq 0) {
                return ''
            }
            return $objBuffer.ToString()
        } finally {
            $null = [DeviceInspector.MessageFile]::FreeLibrary($intptrModule)
        }
    }
}

function Expand-StatusMessageTemplate {
    # .SYNOPSIS
    # Puts the insertion strings into a status message text.
    #
    # .DESCRIPTION
    # %1 to %10 take the insertion string of that position. A position with no string
    # becomes empty. %11 and %12 are marks of the message files and are removed. The
    # inserted strings are not read again, so a percent sign in them stays.
    #
    # .PARAMETER Template
    # The message text with insert marks.
    #
    # .PARAMETER InsertionString
    # The insertion strings, in order.
    #
    # .EXAMPLE
    # Expand-StatusMessageTemplate -Template 'Deployment "%1" started.' -InsertionString @('XYZ20001')
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The text.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Template,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$InsertionString = @()
    )

    process {
        $scriptBlockInsert = {
            param($objMatch)
            $intNumber = [int]$objMatch.Groups[1].Value
            if ($intNumber -ge 1 -and $intNumber -le 10 -and $intNumber -le $InsertionString.Count) {
                return [string]$InsertionString[$intNumber - 1]
            }
            return ''
        }
        return ([regex]::Replace($Template, '%(\d{1,2})', [System.Text.RegularExpressions.MatchEvaluator]$scriptBlockInsert)).Trim()
    }
}

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorStatusMessage {
    # .SYNOPSIS
    # Lists the status messages of one device from the site, newest first.
    #
    # .DESCRIPTION
    # Read only. Opens the site drive, queries SMS_StatusMessage and closes the drive.
    # A message of a client carries the short computer name, and a message of a
    # console or provider action carries the full name, so a short name matches both
    # unless ExactMachineName is set. A full name also matches its short name; an IP
    # address does not. At most Maximum messages are returned;
    # Truncated and Summary say when the site had more. A site failure becomes a
    # text in Problems, and the raw text goes to ProblemDetail.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Hours
    # The time window: 1, 4, 24, 72 or 168 hours. The default is 24.
    #
    # .PARAMETER Severity
    # All, Information, Warning or Error. The default is All.
    #
    # .PARAMETER Component
    # Optional. The exact component name.
    #
    # .PARAMETER ExactMachineName
    # Match the machine name exactly as ComputerName is written.
    #
    # .PARAMETER Maximum
    # The most messages to return. The default is 500.
    #
    # .PARAMETER CancellationToken
    # Optional. When it is cancelled, the read stops and Cancelled is true.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorStatusMessage -SiteServer 'sms01' -SiteCode 'XYZ' -ComputerName 'WS01').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Since, Items, Count, Truncated,
    # Cancelled, Summary, Problems, ProblemDetail. Each item: Time (UTC), Severity
    # (Information, Warning, Error), SeverityValue, MachineName, Component, MessageId,
    # RecordId, ModuleName, SiteCode.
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
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidateSet(1, 4, 24, 72, 168)]
        [int]$Hours = 24,

        [Parameter(Mandatory = $false)]
        [ValidateSet('All', 'Information', 'Warning', 'Error')]
        [string]$Severity = 'All',

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [ValidatePattern('^[A-Za-z0-9 _.()-]{0,128}\z')]
        [string]$Component = '',

        [Parameter(Mandatory = $false)]
        [switch]$ExactMachineName,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 10000)]
        [int]$Maximum = 500,

        [Parameter(Mandatory = $false)]
        [System.Threading.CancellationToken]$CancellationToken = [System.Threading.CancellationToken]::None,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
        $datetimeSince = [datetime]::UtcNow.AddHours(-$Hours)

        $strMachine = "MachineName = '{0}'" -f $ComputerName
        if (-not $ExactMachineName -and $ComputerName.IndexOf('.') -lt 0) {
            # The underscore is a wildcard of LIKE.
            $strMachine = "({0} OR MachineName LIKE '{1}.%')" -f $strMachine, $ComputerName.Replace('_', '[_]')
        } elseif (-not $ExactMachineName) {
            $objAddress = $null
            if (-not [System.Net.IPAddress]::TryParse($ComputerName, [ref]$objAddress)) {
                $strMachine = "({0} OR MachineName = '{1}')" -f $strMachine, $ComputerName.Split('.')[0]
            }
        }
        $listCondition = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listCondition.Add($strMachine)
        $listCondition.Add(("Time >= '{0}.000000+000'" -f $datetimeSince.ToString('yyyyMMddHHmmss', $objCulture)))
        if ($Severity -ne 'All') {
            $listCondition.Add(('Severity = {0}' -f $script:hashtableStatusSeverityFilter[$Severity]))
        }
        if ($Component) {
            $listCondition.Add(("Component = '{0}'" -f $Component))
        }
        $strQuery = 'SELECT * FROM SMS_StatusMessage WHERE {0} ORDER BY Time DESC' -f ($listCondition -join ' AND ')

        $listRow = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $arrProblem = @()
        $arrDetail = @()
        $boolCancelled = $false
        $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableConnect['Credential'] = $Credential
        }
        $objConnection = $null
        try {
            $CancellationToken.ThrowIfCancellationRequested()
            $objConnection = Connect-InspectorSite @hashtableConnect
            # One row more than the limit shows that the site has more.
            Invoke-SiteQuery -Query $strQuery | ForEach-Object {
                $CancellationToken.ThrowIfCancellationRequested()
                $_
            } | Select-Object -First ($Maximum + 1) | ForEach-Object { $listRow.Add($_) }
        } catch [System.OperationCanceledException] {
            $boolCancelled = $true
        } catch {
            $arrProblem = @('Cannot read the status messages of {0} from the site. The log file has the reason.' -f $ComputerName)
            $strRaw = $_.Exception.Message
            if ($_.Exception.Data.Contains('RawText')) {
                $strRaw = [string]$_.Exception.Data['RawText']
            }
            $arrDetail = @($strRaw)
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }

        $arrItem = @(foreach ($objRow in @($listRow | Select-Object -First $Maximum)) {
                $uintSeverity = [uint32]$objRow.Severity
                $strSeverity = switch ($uintSeverity) {
                    1073741824 { 'Information'; break }
                    2147483648 { 'Warning'; break }
                    3221225472 { 'Error'; break }
                    default { [string]$uintSeverity }
                }
                [pscustomobject]@{
                    Time          = ConvertTo-InspectionTimestamp -Value $objRow.Time
                    Severity      = $strSeverity
                    SeverityValue = $uintSeverity
                    MachineName   = [string]$objRow.MachineName
                    Component     = [string]$objRow.Component
                    MessageId     = [uint32]$objRow.MessageID
                    RecordId      = [long]$objRow.RecordID
                    ModuleName    = [string]$objRow.ModuleName
                    SiteCode      = [string]$objRow.SiteCode
                }
            })
        $boolTruncated = $listRow.Count -gt $Maximum
        $strSummary = '{0} status messages in the last {1} hours.' -f $arrItem.Count, $Hours
        if ($boolTruncated) {
            $strSummary = 'The newest {0} status messages of the last {1} hours. The site has more. Narrow the filter or raise the limit.' -f $arrItem.Count, $Hours
        }
        if ($boolCancelled) {
            $strSummary = 'The read was cancelled.'
            $arrItem = @()
            $boolTruncated = $false
        } elseif ($arrProblem.Count -gt 0) {
            $strSummary = $arrProblem[0]
        }
        [pscustomobject]@{
            ComputerName  = $ComputerName
            ReadAt        = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
            Since         = $datetimeSince.ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
            Items         = [object[]]$arrItem
            Count         = $arrItem.Count
            Truncated     = $boolTruncated
            Cancelled     = $boolCancelled
            Summary       = $strSummary
            Problems      = [string[]]$arrProblem
            ProblemDetail = [string[]]$arrDetail
        }
    }
}

function Get-DeviceInspectorStatusMessageDetail {
    # .SYNOPSIS
    # Reads the insertion strings, attributes and text of status messages.
    #
    # .DESCRIPTION
    # Read only. Queries SMS_StatMsgInsStrings and SMS_StatMsgAttributes for the record
    # IDs of the rows. MessageText is the text of the message files of the console with
    # the insertion strings in place; it is empty for a message of another module.
    # DetailText holds the message text, the insertion strings and the attributes.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER Message
    # Rows from Get-DeviceInspectorStatusMessage, 500 at most.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Get-DeviceInspectorStatusMessageDetail -SiteServer 'sms01' -SiteCode 'XYZ' -Message $objList.Items[0]
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Items (RecordId, InsertionStrings, Attributes,
    # MessageText, DetailText), Problems, ProblemDetail.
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
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $true)]
        [ValidateCount(1, 500)]
        [object[]]$Message,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        # The casts throw on a value that is not a number, before any connection.
        $arrId = [long[]]@($Message | ForEach-Object { [long]$_.RecordId } | Select-Object -Unique)
        $listString = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $listAttribute = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $arrProblem = @()
        $arrDetail = @()
        $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableConnect['Credential'] = $Credential
        }
        $objConnection = $null
        try {
            $objConnection = Connect-InspectorSite @hashtableConnect
            # WQL limits the length of a query, so the IDs go in groups.
            for ($intStart = 0; $intStart -lt $arrId.Count; $intStart += 50) {
                $intEnd = [Math]::Min($intStart + 49, $arrId.Count - 1)
                $strList = @($arrId[$intStart..$intEnd]) -join ','
                Invoke-SiteQuery -Query ('SELECT * FROM SMS_StatMsgInsStrings WHERE RecordID IN ({0})' -f $strList) | ForEach-Object { $listString.Add($_) }
                Invoke-SiteQuery -Query ('SELECT * FROM SMS_StatMsgAttributes WHERE RecordID IN ({0})' -f $strList) | ForEach-Object { $listAttribute.Add($_) }
            }
        } catch {
            $arrProblem = @('Cannot read the insertion strings from the site. The log file has the reason.')
            $strRaw = $_.Exception.Message
            if ($_.Exception.Data.Contains('RawText')) {
                $strRaw = [string]$_.Exception.Data['RawText']
            }
            $arrDetail = @($strRaw)
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }

        $arrItem = @()
        if ($arrProblem.Count -eq 0) {
            $arrItem = @(foreach ($objMessage in $Message) {
                    $longId = [long]$objMessage.RecordId
                    # The index of an insertion string can have gaps.
                    $arrOwn = @($listString | Where-Object { [long]$_.RecordID -eq $longId } | Sort-Object -Property { [int]$_.InsStrIndex })
                    $arrInsert = @()
                    if ($arrOwn.Count -gt 0) {
                        $arrInsert = New-Object -TypeName 'string[]' -ArgumentList ([int]$arrOwn[-1].InsStrIndex + 1)
                        for ($intIndex = 0; $intIndex -lt $arrInsert.Count; $intIndex++) { $arrInsert[$intIndex] = '' }
                        foreach ($objString in $arrOwn) {
                            $arrInsert[[int]$objString.InsStrIndex] = [string]$objString.InsStrValue
                        }
                    }
                    $arrAttribute = @($listAttribute | Where-Object { [long]$_.RecordID -eq $longId } | Sort-Object -Property { [int]$_.AttributeID } | ForEach-Object {
                            $strName = $script:hashtableStatusAttributeName[[int]$_.AttributeID]
                            if (-not $strName) { $strName = 'Attribute {0}' -f $_.AttributeID }
                            [pscustomobject]@{ AttributeId = [int]$_.AttributeID; Name = $strName; Value = [string]$_.AttributeValue }
                        })
                    $strTemplate = Get-StatusMessageTemplate -ModuleName ([string]$objMessage.ModuleName) -MessageId ([uint32]$objMessage.MessageId) -Severity ([uint32]$objMessage.SeverityValue)
                    $strText = ''
                    if ($strTemplate) {
                        $strText = Expand-StatusMessageTemplate -Template $strTemplate -InsertionString ([string[]]$arrInsert)
                    }
                    $listLine = New-Object -TypeName 'System.Collections.Generic.List[string]'
                    if ($strText) { $listLine.Add($strText) }
                    for ($intIndex = 0; $intIndex -lt $arrInsert.Count; $intIndex++) {
                        $listLine.Add(('Insertion string {0}: {1}' -f ($intIndex + 1), $arrInsert[$intIndex]))
                    }
                    foreach ($objAttribute in $arrAttribute) {
                        $listLine.Add(('{0}: {1}' -f $objAttribute.Name, $objAttribute.Value))
                    }
                    [pscustomobject]@{
                        RecordId         = $longId
                        InsertionStrings = [string[]]$arrInsert
                        Attributes       = [object[]]$arrAttribute
                        MessageText      = $strText
                        DetailText       = $listLine -join [Environment]::NewLine
                    }
                })
        }
        [pscustomobject]@{
            Items         = [object[]]$arrItem
            Problems      = [string[]]$arrProblem
            ProblemDetail = [string[]]$arrDetail
        }
    }
}

#endregion Public functions
