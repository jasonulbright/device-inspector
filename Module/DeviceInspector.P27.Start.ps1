# Start of the application and the texts of a connection: command line, user name,
# warnings, window title and ping. Nothing here changes this computer or a device.

function ConvertTo-DeviceInspectorStartOption {
    # .SYNOPSIS
    # Reads the command line of the application.
    #
    # .DESCRIPTION
    # Takes a device name (first plain argument or -ComputerName), /Username:, /Password:,
    # /?, /RegisterConsole, /UnRegisterConsole, -debug (the device 127.0.0.1) and
    # --no-elevate (accepted, no effect). The password goes into a SecureString and is
    # never part of an error text. A command line is visible to other processes of this
    # computer, so the usage text says so.
    #
    # .PARAMETER Argument
    # The arguments as the script received them.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorStartOption -Argument 'WS01', '/Username:CONTOSO\admin'
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ([Parameter()][AllowNull()][AllowEmptyCollection()][AllowEmptyString()][string[]]$Argument = @())

    $strComputer = ''
    $strUser = ''
    $objPassword = $null
    $boolUsage = $false
    $boolRegister = $false
    $boolUnregister = $false
    $listError = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $arrArgument = @($Argument | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    for ($intIndex = 0; $intIndex -lt $arrArgument.Count; $intIndex++) {
        $strItem = $arrArgument[$intIndex]
        if (@('/?', '-?', '-h', '--help') -contains $strItem) {
            $boolUsage = $true
        } elseif ($strItem -match '^[/-]Username:(.*)\z') {
            $strUser = $Matches[1]
        } elseif ($strItem -match '^[/-]Password:(.*)\z') {
            if ($Matches[1].Length -gt 0) {
                $objPassword = New-Object -TypeName 'System.Security.SecureString'
                foreach ($charItem in $Matches[1].ToCharArray()) { $objPassword.AppendChar($charItem) }
                $objPassword.MakeReadOnly()
            }
        } elseif ($strItem -match '^[/-]RegisterConsole\z') {
            $boolRegister = $true
        } elseif ($strItem -match '^[/-]UnRegisterConsole\z') {
            $boolUnregister = $true
        } elseif ($strItem -eq '-debug') {
            $strComputer = '127.0.0.1'
        } elseif ($strItem -eq '--no-elevate') {
            continue
        } elseif ($strItem -eq '-ComputerName' -and $intIndex + 1 -lt $arrArgument.Count) {
            $intIndex++
            $strComputer = $arrArgument[$intIndex]
        } elseif ($strItem -notmatch '^[/-]' -and -not $strComputer) {
            $strComputer = $strItem
        } else {
            # The text of an argument is not repeated: it can be a mistyped password.
            $listError.Add(('Argument {0} is not known. Use /? for the list.' -f ($intIndex + 1)))
        }
    }
    if ($strComputer -and $strComputer -notmatch '^[A-Za-z0-9_][A-Za-z0-9_.-]{0,254}\z') {
        $listError.Add('The device name can hold letters, digits, dots, hyphens and underscores.')
        $strComputer = ''
    }
    if ($boolRegister -and $boolUnregister) {
        $listError.Add('Use /RegisterConsole or /UnRegisterConsole, not both.')
        $boolRegister = $false
        $boolUnregister = $false
    }
    [pscustomobject]@{
        ComputerName      = $strComputer
        UserName          = $strUser
        Password          = $objPassword
        ShowUsage         = $boolUsage
        RegisterConsole   = $boolRegister
        UnregisterConsole = $boolUnregister
        Problems          = $listError.ToArray()
    }
}

function Get-DeviceInspectorUsageText {
    # .SYNOPSIS
    # Returns the command line help text.
    #
    # .EXAMPLE
    # Get-DeviceInspectorUsageText
    [CmdletBinding()]
    [OutputType([string])]
    param ()

    @(
        'start-deviceinspector.ps1 [device] [/Username:domain\user] [/Password:text]'
        ''
        '  device               Connect to this device at start.'
        '  /Username:           User name for the connection.'
        '  /Password:           Password for the connection. Other processes of this computer can read a command line.'
        '  /RegisterConsole     Add Device Inspector to the device menus of the Configuration Manager console, then close.'
        '  /UnRegisterConsole   Remove that menu entry, then close.'
        '  -debug               Connect to 127.0.0.1.'
        '  /?                   Show this text.'
    ) -join [Environment]::NewLine
}

function Resolve-DeviceInspectorUserName {
    # .SYNOPSIS
    # Adds the domain of this user to a user name that has no domain.
    #
    # .PARAMETER UserName
    # The name as typed. A blank name stays blank and means integrated authentication.
    #
    # .PARAMETER Domain
    # The domain to add. The default is the domain of the signed-in user.
    #
    # .EXAMPLE
    # Resolve-DeviceInspectorUserName -UserName 'admin' -Domain 'CONTOSO'
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter()][AllowEmptyString()][string]$UserName = '',
        [Parameter()][AllowEmptyString()][string]$Domain = $env:USERDOMAIN
    )

    $strName = $UserName.Trim()
    if (-not $strName -or $strName -match '[\\@]' -or -not $Domain) { return $strName }
    '{0}\{1}' -f $Domain, $strName
}

function Get-DeviceInspectorConnectionWarning {
    # .SYNOPSIS
    # Returns the warnings to show before a connection.
    #
    # .PARAMETER ComputerName
    # The device as typed.
    #
    # .PARAMETER HasCredential
    # A user name and a password are given.
    #
    # .PARAMETER IsElevated
    # This process has administrator rights. The default reads the current process.
    #
    # .EXAMPLE
    # Get-DeviceInspectorConnectionWarning -ComputerName '192.0.2.10'
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ComputerName,
        [Parameter()][switch]$HasCredential,
        [Parameter()][bool]$IsElevated = (Test-DeviceInspectorElevated)
    )

    $strName = $ComputerName.Trim()
    $objAddress = $null
    # TryParse also reads '10' as an address, so the form is checked first.
    $boolAddress = ($strName -match '^[0-9]{1,3}(\.[0-9]{1,3}){3}\z' -or $strName.Contains(':')) -and [System.Net.IPAddress]::TryParse($strName, [ref]$objAddress)
    if ($boolAddress -and -not $HasCredential -and -not [System.Net.IPAddress]::IsLoopback($objAddress)) {
        'WinRM to an IP address needs a user name and a password, and the address in the TrustedHosts list of this computer. Use the device name instead.'
    }
    if ((Test-InspectorLocalComputer -ComputerName $strName) -and -not $IsElevated) {
        'This computer is the target and the application does not have administrator rights. A part of the reads and all actions can fail.'
    }
}

function Get-DeviceInspectorWindowTitle {
    # .SYNOPSIS
    # Returns the window title for a connected device.
    #
    # .PARAMETER ComputerName
    # The connected device. Blank means no connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorWindowTitle -ComputerName 'WS01'
    [CmdletBinding()]
    [OutputType([string])]
    param ([Parameter()][AllowEmptyString()][string]$ComputerName = '')

    if ([string]::IsNullOrWhiteSpace($ComputerName)) { return 'Device Inspector' }
    'Device Inspector - {0}' -f $ComputerName.Trim().ToUpperInvariant()
}

function Test-DeviceInspectorPing {
    # .SYNOPSIS
    # Sends one echo request and returns the reply, the address and the round-trip time.
    #
    # .PARAMETER ComputerName
    # The device.
    #
    # .PARAMETER TimeoutMilliseconds
    # The longest wait for the reply.
    #
    # .EXAMPLE
    # (Test-DeviceInspectorPing -ComputerName 'WS01').Text
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.:-]{1,255}\z')][string]$ComputerName,
        [Parameter()][ValidateRange(100, 60000)][int]$TimeoutMilliseconds = 4000
    )

    $objPing = New-Object -TypeName 'System.Net.NetworkInformation.Ping'
    try {
        $objReply = $objPing.Send($ComputerName, $TimeoutMilliseconds)
        $boolReply = $objReply.Status -eq [System.Net.NetworkInformation.IPStatus]::Success
        $strAddress = if ($boolReply) { [string]$objReply.Address } else { '' }
        $strText = if ($boolReply) {
            'Reply from {0} ({1}) in {2} ms.' -f $ComputerName, $strAddress, $objReply.RoundtripTime
        } else {
            'No reply from {0}: {1}.' -f $ComputerName, $objReply.Status
        }
        [pscustomobject]@{ Replied = $boolReply; Address = $strAddress; RoundtripMilliseconds = $(if ($boolReply) { [long]$objReply.RoundtripTime } else { $null }); Text = $strText }
    } catch {
        Write-Debug -Message $_.Exception.Message
        [pscustomobject]@{ Replied = $false; Address = ''; RoundtripMilliseconds = $null; Text = ('No reply from {0}: the name or the address cannot be reached.' -f $ComputerName) }
    } finally {
        $objPing.Dispose()
    }
}
