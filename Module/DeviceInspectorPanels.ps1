# Read-only panels of Device Inspector. The module dot-sources this file, so its
# functions belong to DeviceInspectorCommon. Every function here only reads: the
# read-only guard test parses this file the same way as the module file.

Set-StrictMode -Version Latest

#region Client logs

function Test-DeviceInspectorLogName {
    # .SYNOPSIS
    # Tells whether a text is a plain file name of a client log.
    #
    # .DESCRIPTION
    # A log name is one file name in the log folder of the client, with the type
    # .log, or .lo_ (the older copy that the client keeps when a log rolls over).
    # The client puts a user name in some names, for example
    # SCNotify_DOMAIN@user_1.log, so any file name character is accepted. A name
    # with a folder, a drive, two dots in a row, a wildcard or a control
    # character is refused, so that a read never leaves the log folder.
    #
    # .PARAMETER Name
    # The file name to check.
    #
    # .EXAMPLE
    # Test-DeviceInspectorLogName -Name 'PolicyAgent.log'
    #
    # # True
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [bool] True when the name is a plain log file name.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Name
    )

    process {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            return $false
        }
        if ($Name.Contains('..')) {
            return $false
        }
        $Name -match '^[^\\/:*?"<>|\x00-\x1F]{1,200}\.(log|lo_)\z'
    }
}

function Get-DeviceInspectorLogFolderBlock {
    # .SYNOPSIS
    # Returns the text that finds the log folder of the client on the device.
    #
    # .DESCRIPTION
    # The client writes its logs to the folder in the LogDirectory value of
    # HKLM\SOFTWARE\Microsoft\CCM\Logging\@Global. When the value is missing or
    # empty, the folder is CCM\Logs under the Windows folder. The text sets
    # $strLogFolder and $strLogFolderSource ('Registry' or 'Default'). Both
    # remote blocks of this region start with it.
    #
    # .EXAMPLE
    # $strText = Get-DeviceInspectorLogFolderBlock
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] PowerShell text.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param ()

    process {
        @'
$strLogFolder = $null
$strLogFolderSource = 'Default'
try {
    $objLoggingKey = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\CCM\Logging\@Global' -Name 'LogDirectory' -ErrorAction Stop
    if (-not [string]::IsNullOrWhiteSpace([string]$objLoggingKey.LogDirectory)) {
        $strLogFolder = ([string]$objLoggingKey.LogDirectory).TrimEnd('\')
        $strLogFolderSource = 'Registry'
    }
} catch {
    $null = $_
}
if ([string]::IsNullOrWhiteSpace($strLogFolder)) {
    $strLogFolder = Join-Path -Path $env:windir -ChildPath 'CCM\Logs'
}
'@
    }
}

function Get-DeviceInspectorClientLogList {
    # .SYNOPSIS
    # Lists the client logs of the device.
    #
    # .DESCRIPTION
    # Runs one fixed script block on the device with Invoke-Command. The block
    # finds the log folder of the Configuration Manager client and lists its
    # files of type .log and .lo_, newest first. It only reads.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objList = Get-DeviceInspectorClientLogList -ComputerName 'WS01'
    #
    # # $objList.Folder = 'C:\Windows\CCM\Logs'; $objList.Files[0].Name = 'PolicyAgent.log'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, Folder, FolderSource ('Registry' or
    # 'Default'), FolderExists and Files. Each file has Name, Length (bytes),
    # Size (text) and LastWritten (UTC, 'yyyy-MM-dd HH:mm:ss').
    #
    # .NOTES
    # Throws when the device does not answer. A missing folder is not an error:
    # FolderExists is false and Files is empty.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strBlock = (Get-DeviceInspectorLogFolderBlock) + @'

$ErrorActionPreference = 'Stop'
$boolExists = Test-Path -LiteralPath $strLogFolder -PathType Container
$arrFile = @()
if ($boolExists) {
    $arrFile = @(Get-ChildItem -LiteralPath $strLogFolder -File |
            Where-Object { $_.Extension -eq '.log' -or $_.Extension -eq '.lo_' } |
            Sort-Object -Property LastWriteTimeUtc -Descending |
            ForEach-Object {
                [pscustomobject]@{
                    Name        = [string]$_.Name
                    Length      = [long]$_.Length
                    LastWritten = $_.LastWriteTimeUtc.ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
                }
            })
}
[pscustomobject]@{
    Folder       = $strLogFolder
    FolderSource = $strLogFolderSource
    FolderExists = $boolExists
    Files        = $arrFile
}
'@
        $hashtableArgument = @{
            ComputerName = $ComputerName
            ScriptBlock  = [scriptblock]::Create($strBlock)
            ErrorAction  = 'Stop'
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        $objRaw = Invoke-Command @hashtableArgument

        $arrFile = @(@($objRaw.Files) | Where-Object { $null -ne $_ } | ForEach-Object {
                [pscustomobject]@{
                    Name        = [string]$_.Name
                    Length      = [long]$_.Length
                    Size        = ConvertTo-DeviceInspectorSizeText -Length ([long]$_.Length)
                    LastWritten = [string]$_.LastWritten
                }
            })
        [pscustomobject]@{
            ComputerName = $ComputerName
            Folder       = [string]$objRaw.Folder
            FolderSource = [string]$objRaw.FolderSource
            FolderExists = [bool]$objRaw.FolderExists
            Files        = $arrFile
        }
    }
}

function ConvertTo-DeviceInspectorSizeText {
    # .SYNOPSIS
    # Returns a file size as short text.
    #
    # .DESCRIPTION
    # Bytes below 1 KB, KB with one decimal below 1 MB, MB with one decimal
    # above. The decimal point is always a dot.
    #
    # .PARAMETER Length
    # The size in bytes.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorSizeText -Length 1536
    #
    # # '1.5 KB'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The size text.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [long]$Length
    )

    process {
        $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
        if ($Length -lt 1024) {
            return ('{0} B' -f $Length)
        }
        if ($Length -lt 1048576) {
            return ([string]::Format($objCulture, '{0:0.0} KB', ($Length / 1024.0)))
        }
        [string]::Format($objCulture, '{0:0.0} MB', ($Length / 1048576.0))
    }
}

function New-DeviceInspectorLogEntry {
    # .SYNOPSIS
    # Builds one log entry from the parts of a log line.
    #
    # .DESCRIPTION
    # Turns the date (MM-dd-yyyy) and the time (HH:mm:ss.fff, with or without
    # a zone offset) into 'yyyy-MM-dd HH:mm:ss.fff', the type code into a word,
    # and keeps the first error code (0x and eight hex digits) of the message.
    #
    # .PARAMETER Number
    # The number of the entry in the read, from 1.
    #
    # .PARAMETER Message
    # The message text. It can have more than one line.
    #
    # .PARAMETER Date
    # The date as the log holds it, or empty.
    #
    # .PARAMETER Time
    # The time as the log holds it, or empty.
    #
    # .PARAMETER TypeCode
    # 0, 1, 2, 3 or empty.
    #
    # .PARAMETER Component
    # The component, or empty.
    #
    # .PARAMETER Thread
    # The thread, or empty.
    #
    # .EXAMPLE
    # New-DeviceInspectorLogEntry -Number 1 -Message 'Done' -Date '12-13-2026' -Time '10:15:02.120+300' -TypeCode '1' -Component 'PolicyAgent' -Thread '4'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Number, Time, Type, Component, Thread, Message,
    # FullMessage and ErrorCode.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [int]$Number,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Message,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Date = '',

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Time = '',

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$TypeCode = '',

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Component = '',

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Thread = ''
    )

    process {
        $strTime = ''
        if ($Date -match '^(?<m>\d{1,2})-(?<d>\d{1,2})-(?<y>\d{4})$') {
            $strDate = '{0}-{1}-{2}' -f $Matches['y'], $Matches['m'].PadLeft(2, '0'), $Matches['d'].PadLeft(2, '0')
            $strTime = $strDate
            if ($Time -match '^(?<hms>\d{1,2}:\d{2}:\d{2})(\.(?<frac>\d+))?') {
                $strFraction = ([string]$Matches['frac'] + '000').Substring(0, 3)
                $strTime = '{0} {1}.{2}' -f $strDate, $Matches['hms'].PadLeft(8, '0'), $strFraction
            }
        }
        $strType = switch ($TypeCode) {
            '0' { 'Information' }
            '1' { 'Information' }
            '2' { 'Warning' }
            '3' { 'Error' }
            default { $TypeCode }
        }
        $strFull = $Message.TrimEnd()
        $strCode = ''
        if ($strFull -match '\b(?<code>0x[0-9A-Fa-f]{8})\b') {
            $strCode = $Matches['code']
        }
        [pscustomobject]@{
            Number      = $Number
            Time        = $strTime
            Type        = $strType
            Component   = $Component
            Thread      = $Thread
            Message     = (($strFull -replace '\r?\n', ' | ') -replace '\s+', ' ').Trim()
            FullMessage = $strFull
            ErrorCode   = $strCode
        }
    }
}

function ConvertFrom-DeviceInspectorLogText {
    # .SYNOPSIS
    # Turns the lines of a client log into log entries.
    #
    # .DESCRIPTION
    # Reads the two formats that Configuration Manager writes:
    #
    # - The CMTrace format: <![LOG[message]LOG]!><time="..." date="..."
    #   component="..." context="..." type="N" thread="N" file="...">. A message
    #   can run over more than one line; the lines are joined until the closing
    #   ]LOG]!> part.
    # - The older format: message $$<component><MM-dd-yyyy time><thread=N>.
    #
    # A tail can start in the middle of a long message. Its first lines, up to
    # the closing ]LOG]!> part, are one entry with the time and the type of that
    # message. A line in neither format (a plain text log) becomes an entry of
    # its own with no time and no type. NUL characters are removed. Type 0 and 1
    # are Information, 2 Warning, 3 Error. The time is the local time of the
    # device as the log holds it, without the zone offset.
    #
    # .PARAMETER Line
    # The log lines, oldest first.
    #
    # .EXAMPLE
    # $arrEntry = @(ConvertFrom-DeviceInspectorLogText -Line $arrLine)
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] One object per entry, as New-DeviceInspectorLogEntry
    # builds it, oldest first.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [AllowEmptyString()]
        [string[]]$Line
    )

    process {
        $strTracePattern = '^<!\[LOG\[(?<msg>.*?)\]LOG\]!><time="(?<time>[^"]*)"\s+date="(?<date>[^"]*)"\s+component="(?<comp>[^"]*)"\s+context="[^"]*"\s+type="(?<type>[^"]*)"\s+thread="(?<thread>[^"]*)"\s+file="[^"]*"\s*>\s*$'
        $strOlderPattern = '^(?<msg>.*?)\s*\$\$<(?<comp>[^>]*)><(?<date>\d{1,2}-\d{1,2}-\d{4}) (?<time>[^>]*)><thread=(?<thread>[^>]*)>\s*$'
        $objOption = [System.Text.RegularExpressions.RegexOptions]::Singleline
        $listEntry = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $listPending = New-Object -TypeName 'System.Collections.Generic.List[string]'

        # Each element of $listPart is one message: the joined text, and whether it is a CMTrace candidate.
        $listPart = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $arrText = @(foreach ($strRaw in @($Line)) {
                if ($null -ne $strRaw) {
                    $strRaw.Replace([string][char]0, '').TrimEnd("`r")
                }
            })

        # A read that starts in the middle of a message has its closing part but no
        # opening part. Give those first lines the opening part, so that they are one entry.
        for ($intIndex = 0; $intIndex -lt $arrText.Count; $intIndex++) {
            if ($arrText[$intIndex].StartsWith('<![LOG[', [System.StringComparison]::Ordinal)) {
                break
            }
            if ($arrText[$intIndex].Contains(']LOG]!><time=')) {
                $arrText[0] = '<![LOG[' + $arrText[0]
                break
            }
        }

        foreach ($strText in $arrText) {
            # A new record while a message is open: that message never closes. Keep its lines as they are.
            if ($listPending.Count -gt 0 -and $strText.StartsWith('<![LOG[', [System.StringComparison]::Ordinal)) {
                foreach ($strOpen in $listPending) {
                    $listPart.Add(@{ Text = $strOpen; Trace = $false })
                }
                $listPending.Clear()
            }
            if ($listPending.Count -gt 0) {
                $listPending.Add($strText)
                if ($strText.Contains(']LOG]!>')) {
                    $listPart.Add(@{ Text = ($listPending -join "`n"); Trace = $true })
                    $listPending.Clear()
                }
                continue
            }
            if ($strText.StartsWith('<![LOG[') -and -not $strText.Contains(']LOG]!>')) {
                # The message goes on in the next lines.
                $listPending.Add($strText)
                continue
            }
            $listPart.Add(@{ Text = $strText; Trace = $strText.StartsWith('<![LOG[') })
        }
        # A message that never closed: the read ended in the middle of it.
        foreach ($strText in $listPending) {
            $listPart.Add(@{ Text = $strText; Trace = $false })
        }

        foreach ($hashtablePart in $listPart) {
            $strText = [string]$hashtablePart.Text
            $intNumber = $listEntry.Count + 1
            if ($hashtablePart.Trace) {
                $objMatch = [System.Text.RegularExpressions.Regex]::Match($strText, $strTracePattern, $objOption)
                if ($objMatch.Success) {
                    $listEntry.Add((New-DeviceInspectorLogEntry -Number $intNumber -Message $objMatch.Groups['msg'].Value -Date $objMatch.Groups['date'].Value -Time $objMatch.Groups['time'].Value -TypeCode $objMatch.Groups['type'].Value -Component $objMatch.Groups['comp'].Value -Thread $objMatch.Groups['thread'].Value))
                    continue
                }
            } else {
                $objMatch = [System.Text.RegularExpressions.Regex]::Match($strText, $strOlderPattern, $objOption)
                if ($objMatch.Success) {
                    $listEntry.Add((New-DeviceInspectorLogEntry -Number $intNumber -Message $objMatch.Groups['msg'].Value -Date $objMatch.Groups['date'].Value -Time $objMatch.Groups['time'].Value -Component $objMatch.Groups['comp'].Value -Thread $objMatch.Groups['thread'].Value))
                    continue
                }
            }
            if (-not [string]::IsNullOrWhiteSpace($strText)) {
                $listEntry.Add((New-DeviceInspectorLogEntry -Number $intNumber -Message $strText))
            }
        }
        $listEntry.ToArray()
    }
}

function Read-DeviceInspectorClientLog {
    # .SYNOPSIS
    # Reads the end of one client log of the device and returns its entries.
    #
    # .DESCRIPTION
    # Checks the name with Test-DeviceInspectorLogName, then runs one fixed
    # script block on the device with Invoke-Command. The name and the line
    # count go to the device as arguments, never as part of the script text.
    # The block finds the log folder, checks the name again and reads the last
    # lines of the file with Get-Content -Tail. It only reads. The lines are
    # parsed on this computer with ConvertFrom-DeviceInspectorLogText, and each
    # error code gets its text from Get-SuiteErrorText.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The file name of the log, for example PolicyAgent.log.
    #
    # .PARAMETER TailLines
    # How many lines to read from the end of the file. 1 to 50000; the default
    # is 2000.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objLog = Read-DeviceInspectorClientLog -ComputerName 'WS01' -Name 'AppEnforce.log'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, Name, Path, Found, LineCount and Entries.
    # Each entry has the properties of ConvertFrom-DeviceInspectorLogText plus
    # ErrorText.
    #
    # .NOTES
    # Throws for a name that is not a plain log file name, and when the device
    # does not answer. A file that does not exist is not an error: Found is
    # false.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [string]$Name,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 50000)]
        [int]$TailLines = 2000,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        if (-not (Test-DeviceInspectorLogName -Name $Name)) {
            throw ('"{0}" is not a log file name. Pick a log from the list.' -f $Name)
        }

        $strBlock = 'param ($LogName, $LogTailLines)' + "`n" + (Get-DeviceInspectorLogFolderBlock) + @'

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($LogName) -or $LogName.Contains('..') -or $LogName -notmatch '^[^\\/:*?"<>|\x00-\x1F]{1,200}\.(log|lo_)\z') {
    throw 'The log name is not a plain file name.'
}
$strPath = Join-Path -Path $strLogFolder -ChildPath $LogName
if (-not (Test-Path -LiteralPath $strPath -PathType Leaf)) {
    return [pscustomobject]@{ Path = $strPath; Found = $false; Lines = @() }
}
[pscustomobject]@{
    Path  = $strPath
    Found = $true
    # Get-Content puts PSPath, PSDrive and more on every line, and remoting sends them all. The cast keeps the text only.
    Lines = @(foreach ($strLine in @(Get-Content -LiteralPath $strPath -Tail ([int]$LogTailLines))) { [string]$strLine })
}
'@
        $hashtableArgument = @{
            ComputerName = $ComputerName
            ScriptBlock  = [scriptblock]::Create($strBlock)
            ArgumentList = @($Name, $TailLines)
            ErrorAction  = 'Stop'
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        $objRaw = Invoke-Command @hashtableArgument

        $arrLine = @(@($objRaw.Lines) | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
        $hashtableCodeText = @{}
        $boolHasErrorText = $null -ne (Get-Command -Name 'Get-SuiteErrorText' -ErrorAction SilentlyContinue)
        $arrEntry = @(ConvertFrom-DeviceInspectorLogText -Line $arrLine | ForEach-Object {
                $strCode = [string]$_.ErrorCode
                $strCodeText = ''
                if ($strCode -and $boolHasErrorText) {
                    if (-not $hashtableCodeText.ContainsKey($strCode)) {
                        # Resolved here, on the computer that runs the tool, not on the device.
                        $hashtableCodeText[$strCode] = ((([string](Get-SuiteErrorText -Code $strCode)) -replace '\s+', ' ').Trim())
                    }
                    $strCodeText = $hashtableCodeText[$strCode]
                }
                $_ | Add-Member -NotePropertyName 'ErrorText' -NotePropertyValue $strCodeText -PassThru
            })

        [pscustomobject]@{
            ComputerName = $ComputerName
            Name         = $Name
            Path         = [string]$objRaw.Path
            Found        = [bool]$objRaw.Found
            LineCount    = $arrLine.Count
            Entries      = $arrEntry
        }
    }
}

function Select-DeviceInspectorLogEntry {
    # .SYNOPSIS
    # Filters log entries by type and by text.
    #
    # .DESCRIPTION
    # Type 'All' keeps every entry; 'Error' keeps errors; 'Warning' keeps
    # warnings and errors. The text, when given, must appear in the message,
    # the component or the error text (case does not matter).
    #
    # .PARAMETER Entry
    # The entries from Read-DeviceInspectorClientLog.
    #
    # .PARAMETER Type
    # All, Warning or Error.
    #
    # .PARAMETER Text
    # The text to look for. Empty keeps every entry.
    #
    # .EXAMPLE
    # $arrShown = @(Select-DeviceInspectorLogEntry -Entry $objLog.Entries -Type 'Error' -Text '0x87D')
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] The entries that match, in their order.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261214.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$Entry,

        [Parameter(Mandatory = $false)]
        [ValidateSet('All', 'Warning', 'Error')]
        [string]$Type = 'All',

        [Parameter(Mandatory = $false)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Text
    )

    process {
        $strNeedle = ([string]$Text).Trim()
        foreach ($objEntry in @($Entry)) {
            if ($null -eq $objEntry) {
                continue
            }
            if ($Type -eq 'Error' -and $objEntry.Type -ne 'Error') {
                continue
            }
            if ($Type -eq 'Warning' -and $objEntry.Type -ne 'Error' -and $objEntry.Type -ne 'Warning') {
                continue
            }
            if ($strNeedle) {
                $strErrorText = ''
                if ($null -ne $objEntry.PSObject.Properties['ErrorText']) {
                    $strErrorText = [string]$objEntry.ErrorText
                }
                $strHay = '{0} {1} {2}' -f [string]$objEntry.FullMessage, [string]$objEntry.Component, $strErrorText
                if ($strHay.IndexOf($strNeedle, [System.StringComparison]::OrdinalIgnoreCase) -lt 0) {
                    continue
                }
            }
            $objEntry
        }
    }
}

#endregion Client logs

#region Client cache

function Get-DeviceInspectorClientCache {
    # .SYNOPSIS
    # Lists the content in the client cache of the device.
    #
    # .DESCRIPTION
    # Runs one fixed script block on the device with Invoke-Command. The block
    # reads the cache location and size (CacheConfig) and the cache items
    # (CacheInfoEx) of root\ccm\SoftMgmtAgent. It only reads.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objCache = Get-DeviceInspectorClientCache -ComputerName 'WS01'
    #
    # # $objCache.Location = 'C:\Windows\ccmcache'; $objCache.Items[0].ContentId = 'MCM00012'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, Location, SizeMB (the configured cache
    # size), UsedKB (the sum of the content sizes) and Items. Each item has
    # CacheId, ContentId, ContentVersion, SizeKB, Size (text), ReferenceCount,
    # Persist ([bool]), PersistText, LastReferenced (UTC,
    # 'yyyy-MM-dd HH:mm:ss') and Location. Newest reference first.
    #
    # .NOTES
    # Throws when the device does not answer or has no client cache settings.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strBlock = @'
$ErrorActionPreference = 'Stop'
$objConfig = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheConfig') | Select-Object -First 1
if ($null -eq $objConfig) {
    throw 'The client has no cache settings (CacheConfig).'
}
$arrItem = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheInfoEx' | ForEach-Object {
        $strReferenced = ''
        if ($null -ne $_.LastReferenced) {
            $strReferenced = ([datetime]$_.LastReferenced).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
        }
        [pscustomobject]@{
            CacheId        = [string]$_.CacheId
            ContentId      = [string]$_.ContentId
            ContentVersion = [string]$_.ContentVer
            SizeKB         = [long]$_.ContentSize
            ReferenceCount = [long]$_.ReferenceCount
            Persist        = [bool]([long]$_.PersistInCache -ne 0)
            LastReferenced = $strReferenced
            Location       = [string]$_.Location
        }
    })
[pscustomobject]@{
    Location = [string]$objConfig.Location
    SizeMB   = [long]$objConfig.Size
    Items    = $arrItem
}
'@
        $hashtableArgument = @{
            ComputerName = $ComputerName
            ScriptBlock  = [scriptblock]::Create($strBlock)
            ErrorAction  = 'Stop'
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        $objRaw = Invoke-Command @hashtableArgument

        $arrItem = @(@($objRaw.Items) | Where-Object { $null -ne $_ } | ForEach-Object {
                [pscustomobject]@{
                    CacheId        = [string]$_.CacheId
                    ContentId      = [string]$_.ContentId
                    ContentVersion = [string]$_.ContentVersion
                    SizeKB         = [long]$_.SizeKB
                    Size           = ConvertTo-DeviceInspectorSizeText -Length ([long]$_.SizeKB * 1024)
                    ReferenceCount = [long]$_.ReferenceCount
                    Persist        = [bool]$_.Persist
                    PersistText    = $(if ([bool]$_.Persist) { 'Yes' } else { 'No' })
                    LastReferenced = [string]$_.LastReferenced
                    Location       = [string]$_.Location
                }
            } | Sort-Object -Property LastReferenced -Descending)
        $longUsed = [long]0
        foreach ($objItem in $arrItem) {
            $longUsed += $objItem.SizeKB
        }
        [pscustomobject]@{
            ComputerName = $ComputerName
            Location     = [string]$objRaw.Location
            SizeMB       = [long]$objRaw.SizeMB
            UsedKB       = $longUsed
            Items        = $arrItem
        }
    }
}

#endregion Client cache

#region Client cache

function Get-DeviceInspectorClientCache {
    # .SYNOPSIS
    # Lists the content in the client cache of the device.
    #
    # .DESCRIPTION
    # Runs one fixed script block on the device with Invoke-Command. The block
    # reads the cache location and size (CacheConfig) and the cache items
    # (CacheInfoEx) of root\ccm\SoftMgmtAgent. It only reads.
    #
    # An item persists in the cache when PersistInCache is not 0, or when the
    # persist duration in bits 23 to 38 of DeploymentFlags is not 0. A client of
    # version 5.00.9146 leaves PersistInCache empty.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objCache = Get-DeviceInspectorClientCache -ComputerName 'WS01'
    #
    # # $objCache.Location = 'C:\Windows\ccmcache'; $objCache.Items[0].ContentId = 'MCM00012'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, Location, SizeMB (the configured cache
    # size), UsedKB (the sum of the content sizes) and Items. Each item has
    # CacheId, ContentId, ContentVersion, SizeKB, Size (text), ReferenceCount,
    # Persist ([bool]), PersistText, LastReferenced (UTC,
    # 'yyyy-MM-dd HH:mm:ss') and Location. Newest reference first.
    #
    # .NOTES
    # Throws when the device does not answer or has no client cache settings.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strBlock = @'
$ErrorActionPreference = 'Stop'
$objConfig = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheConfig') | Select-Object -First 1
if ($null -eq $objConfig) {
    throw 'The client has no cache settings (CacheConfig).'
}
$arrItem = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CacheInfoEx' | ForEach-Object {
        $strReferenced = ''
        if ($null -ne $_.LastReferenced) {
            $strReferenced = ([datetime]$_.LastReferenced).ToUniversalTime().ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
        }
        [pscustomobject]@{
            CacheId        = [string]$_.CacheId
            ContentId      = [string]$_.ContentId
            ContentVersion = [string]$_.ContentVer
            SizeKB         = [long]$_.ContentSize
            ReferenceCount = [long]$_.ReferenceCount
            Persist        = [bool]([long]$_.PersistInCache -ne 0 -or (([uint64]$_.DeploymentFlags -shr 23) -band 0xFFFF) -ne 0)
            LastReferenced = $strReferenced
            Location       = [string]$_.Location
        }
    })
[pscustomobject]@{
    Location = [string]$objConfig.Location
    SizeMB   = [long]$objConfig.Size
    Items    = $arrItem
}
'@
        $hashtableArgument = @{
            ComputerName = $ComputerName
            ScriptBlock  = [scriptblock]::Create($strBlock)
            ErrorAction  = 'Stop'
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        $objRaw = Invoke-Command @hashtableArgument

        $arrItem = @(@($objRaw.Items) | Where-Object { $null -ne $_ } | ForEach-Object {
                [pscustomobject]@{
                    CacheId        = [string]$_.CacheId
                    ContentId      = [string]$_.ContentId
                    ContentVersion = [string]$_.ContentVersion
                    SizeKB         = [long]$_.SizeKB
                    Size           = ConvertTo-DeviceInspectorSizeText -Length ([long]$_.SizeKB * 1024)
                    ReferenceCount = [long]$_.ReferenceCount
                    Persist        = [bool]$_.Persist
                    PersistText    = $(if ([bool]$_.Persist) { 'Yes' } else { 'No' })
                    LastReferenced = [string]$_.LastReferenced
                    Location       = [string]$_.Location
                }
            } | Sort-Object -Property LastReferenced -Descending)
        $longUsed = [long]0
        foreach ($objItem in $arrItem) {
            $longUsed += $objItem.SizeKB
        }
        [pscustomobject]@{
            ComputerName = $ComputerName
            Location     = [string]$objRaw.Location
            SizeMB       = [long]$objRaw.SizeMB
            UsedKB       = $longUsed
            Items        = $arrItem
        }
    }
}

#endregion Client cache
