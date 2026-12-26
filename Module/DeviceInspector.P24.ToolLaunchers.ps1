Set-StrictMode -Version Latest

# Remote and admin tool launchers and device folders. Dot-source this file in the
# module after DeviceInspectorActions.ps1: it uses New-DeviceInspectorActionRecord
# and Test-InspectorLocalComputer, and Resolve-ConfigurationManagerModulePath.
# Every tool runs on this computer, as the current user. A launcher starts a fixed
# program and builds each argument from a validated name or number. No function
# takes a program path, an argument or a command line from the caller, and no
# function passes a credential to a program.
# ConfigMgr Remote Control has its own functions and is not repeated here.

# Title, program relative to the system folder, the Windows folder or the console
# bin folder, and the console file of an MMC tool.
$script:hashtableToolDefinition = [ordered]@{
    RemoteDesktop       = @{ Title = 'Remote Desktop Connection'; Root = 'System'; Program = 'mstsc.exe'; Snapin = '' }
    ComputerManagement  = @{ Title = 'Computer Management'; Root = 'System'; Program = 'mmc.exe'; Snapin = 'compmgmt.msc' }
    SystemInformation   = @{ Title = 'System Information'; Root = 'System'; Program = 'msinfo32.exe'; Snapin = '' }
    RemoteAssistance    = @{ Title = 'Remote Assistance Offer'; Root = 'System'; Program = 'msra.exe'; Snapin = '' }
    RemoteRegistry      = @{ Title = 'Registry Editor'; Root = 'Windows'; Program = 'regedit.exe'; Snapin = '' }
    EventViewer         = @{ Title = 'Event Viewer'; Root = 'System'; Program = 'mmc.exe'; Snapin = 'eventvwr.msc' }
    Services            = @{ Title = 'Services'; Root = 'System'; Program = 'mmc.exe'; Snapin = 'services.msc' }
    ResourceExplorer    = @{ Title = 'Resource Explorer'; Root = 'Console'; Program = 'ResourceExplorer.exe'; Snapin = '' }
    StatusMessageViewer = @{ Title = 'Status Message Viewer'; Root = 'Console'; Program = 'i386\statview.exe'; Snapin = '' }
    AmtKvm              = @{ Title = 'Intel AMT KVM Viewer'; Root = 'Amt'; Program = 'KVMView.exe'; Snapin = '' }
    AmtAlarm            = @{ Title = 'Intel AMT Alarm Clock'; Root = 'Amt'; Program = 'AlarmExt.exe'; Snapin = '' }
    AmtMpsView          = @{ Title = 'Intel AMT Management Presence Server View'; Root = 'Amt'; Program = 'MPSView.exe'; Snapin = '' }
}

# Folders below the administrative shares of a device.
$script:hashtableToolFolder = [ordered]@{
    'C$'                       = 'C$'
    'ADMIN$'                   = 'ADMIN$'
    'WMI Repository (WBEM)'    = 'ADMIN$\System32\wbem'
    'Client Logs'              = 'ADMIN$\CCM\Logs'
    'Client Setup Logs'        = 'ADMIN$\ccmsetup\Logs'
    'Windows Temporary Files'  = 'ADMIN$\Temp'
    'Windows Logs'             = 'ADMIN$\Logs'
}

#region Private helpers

function Start-DeviceToolProcess {
    # .SYNOPSIS
    # Starts a program and waits a short time to see whether it ends at once.
    #
    # .DESCRIPTION
    # The only place where this file starts a program. It exists as a function so
    # that tests can replace it.
    #
    # .PARAMETER FilePath
    # The full path of the program.
    #
    # .PARAMETER ArgumentList
    # The arguments. The caller builds each one from validated values.
    #
    # .PARAMETER WaitMilliseconds
    # How long to wait for an early exit.
    #
    # .PARAMETER SignedIn
    # Start the program with the signed-in account, also when the session has a credential.
    #
    # .PARAMETER ComputerName
    # The device of the session. The program does not start when the alternate account already failed on it.
    #
    # .EXAMPLE
    # Start-DeviceToolProcess -FilePath $strProgram -ArgumentList @('/v:WS01')
    #
    # # Returns ProcessId, Exited and ExitCode.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ProcessId, Exited, ExitCode.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$ArgumentList = @(),

        [Parameter(Mandatory = $false)]
        [int]$WaitMilliseconds = 2000,

        [Parameter(Mandatory = $false)]
        [switch]$SignedIn,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$ComputerName = ''
    )

    process {
        # With a credential of the session, the program starts with the alternate account for network connections.
        $objProcess = Start-InspectorProcess -FilePath $FilePath -ArgumentList $ArgumentList -SignedIn:$SignedIn.IsPresent -ComputerName $ComputerName
        # Reading the handle keeps the exit code readable after the process ends.
        $null = $objProcess.Handle
        $boolExited = $objProcess.WaitForExit($WaitMilliseconds)
        $intExitCode = $null
        if ($boolExited) {
            $intExitCode = $objProcess.ExitCode
        }
        [pscustomobject]@{ ProcessId = $objProcess.Id; Exited = $boolExited; ExitCode = $intExitCode }
    }
}

function Set-DeviceToolClipboard {
    # .SYNOPSIS
    # Puts a text on the clipboard of this computer.
    #
    # .PARAMETER Text
    # The text.
    #
    # .EXAMPLE
    # Set-DeviceToolClipboard -Text 'WS01'
    #
    # # WS01 is on the clipboard.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # None.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. It exists so that tests can replace it.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Text
    )

    process {
        Set-Clipboard -Value $Text -ErrorAction Stop
    }
}

function Get-DeviceToolShortName {
    # .SYNOPSIS
    # Returns a device name without its DNS suffix. An IPv4 address stays whole.
    #
    # .PARAMETER ComputerName
    # The device name or IPv4 address.
    #
    # .EXAMPLE
    # Get-DeviceToolShortName -ComputerName 'ws01.example.com'
    #
    # # Returns ws01.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The short name.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$ComputerName
    )

    process {
        if ($ComputerName -match '^\d{1,3}(\.\d{1,3}){3}\z') {
            return $ComputerName
        }
        ($ComputerName -split '\.')[0]
    }
}

function Get-DeviceToolResourceId {
    # .SYNOPSIS
    # Returns the resource ID of one device from the SMS Provider. It only reads.
    #
    # .PARAMETER ComputerName
    # The device name, already validated by the caller.
    #
    # .PARAMETER SiteServer
    # The SMS Provider.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .EXAMPLE
    # Get-DeviceToolResourceId -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'ABC'
    #
    # # Returns the resource IDs of the devices with that name.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [uint32[]] One value for each matching record.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. It exists so that tests can replace it.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([uint32])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode
    )

    process {
        # SMS_R_System.Name holds the computer name without the DNS suffix.
        $strQuery = "SELECT ResourceID FROM SMS_R_System WHERE Name = '{0}' AND (Obsolete IS NULL OR Obsolete = 0)" -f (Get-DeviceToolShortName -ComputerName $ComputerName)
        # The credential of the session is the default. Windows refuses a credential for a connection to this computer.
        $objCredentialUse = $null
        if (-not (Test-InspectorLocalComputer -ComputerName $SiteServer)) {
            $objCredentialUse = Resolve-InspectorCredential -ComputerName $SiteServer -Credential $null
        }
        $hashtableQuery = @{ Namespace = ('root\sms\site_{0}' -f $SiteCode); Query = $strQuery; ErrorAction = 'Stop' }
        $objCimSession = $null
        try {
            if ($null -ne $objCredentialUse) {
                $objCimSession = New-CimSession -ComputerName $SiteServer -Credential $objCredentialUse -ErrorAction Stop
                $hashtableQuery['CimSession'] = $objCimSession
            } else {
                $hashtableQuery['ComputerName'] = $SiteServer
            }
            foreach ($objRow in @(Get-CimInstance @hashtableQuery)) {
                [uint32]$objRow.ResourceID
            }
        } catch {
            $exceptionRefused = Register-InspectorCredentialFailure -ComputerName $SiteServer -Credential $objCredentialUse -ErrorRecord $_
            if ($null -ne $exceptionRefused) {
                throw $exceptionRefused
            }
            throw
        } finally {
            if ($null -ne $objCimSession) {
                Remove-CimSession -CimSession $objCimSession -ErrorAction SilentlyContinue
            }
        }
    }
}

function Get-DeviceToolProgramPath {
    # .SYNOPSIS
    # Returns the full path of one tool on this computer and whether it is there.
    #
    # .PARAMETER Name
    # The tool name, a key of the tool list.
    #
    # .EXAMPLE
    # Get-DeviceToolProgramPath -Name 'Services'
    #
    # # Returns Available, Path, SnapinPath and Message.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Available, Path, SnapinPath, Message.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Name
    )

    process {
        $hashtableTool = $script:hashtableToolDefinition[$Name]
        $strSystem = [System.Environment]::SystemDirectory
        switch ($hashtableTool.Root) {
            'System' { $strRoot = $strSystem }
            'Windows' { $strRoot = $env:SystemRoot }
            'Amt' {
                # The Intel vPro tools are not part of Windows or of this application. An administrator puts them in the vPro folder of the application.
                $strRoot = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'vPro'
                if (-not (Test-Path -LiteralPath (Join-Path -Path $strRoot -ChildPath $hashtableTool.Program) -PathType Leaf)) {
                    return [pscustomobject]@{ Available = $false; Path = (Join-Path -Path $strRoot -ChildPath $hashtableTool.Program); SnapinPath = ''; Message = ('{0} is not on this computer. Put the Intel vPro tools in this folder: {1}' -f $hashtableTool.Title, $strRoot) }
                }
            }
            default {
                $strModule = Resolve-ConfigurationManagerModulePath
                if ([string]::IsNullOrEmpty($strModule)) {
                    return [pscustomobject]@{ Available = $false; Path = ''; SnapinPath = ''; Message = ('{0} comes with the Configuration Manager console, which is not installed on this computer.' -f $hashtableTool.Title) }
                }
                $strRoot = Split-Path -Path $strModule -Parent
            }
        }
        $strPath = Join-Path -Path $strRoot -ChildPath $hashtableTool.Program
        $strSnapin = ''
        if ($hashtableTool.Snapin) {
            $strSnapin = Join-Path -Path $strSystem -ChildPath $hashtableTool.Snapin
        }
        foreach ($strFile in @($strPath, $strSnapin)) {
            if ($strFile -and -not (Test-Path -LiteralPath $strFile -PathType Leaf)) {
                return [pscustomobject]@{ Available = $false; Path = $strPath; SnapinPath = $strSnapin; Message = ('{0} is not on this computer: {1} is missing.' -f $hashtableTool.Title, $strFile) }
            }
        }
        [pscustomobject]@{ Available = $true; Path = $strPath; SnapinPath = $strSnapin; Message = '' }
    }
}

#endregion Private helpers

#region Public functions

function Test-DeviceInspectorToolTarget {
    # .SYNOPSIS
    # Checks a device name before a tool gets it.
    #
    # .DESCRIPTION
    # A name is valid when it holds only letters, digits, dots, hyphens and
    # underscores and starts with a letter or a digit. The function sends nothing
    # to the device.
    #
    # .PARAMETER ComputerName
    # The device name or IPv4 address.
    #
    # .EXAMPLE
    # Test-DeviceInspectorToolTarget -ComputerName 'WS01'
    #
    # # Valid is $true.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Valid, IsLocal, Reason.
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
        [string]$ComputerName
    )

    process {
        $boolValid = $ComputerName -match '^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z'
        $boolLocal = $false
        $strReason = ''
        if (-not $boolValid) {
            $strReason = 'Enter a device name with letters, digits, dots, hyphens and underscores only.'
        } else {
            $boolLocal = [bool](Test-InspectorLocalComputer -ComputerName $ComputerName)
        }
        [pscustomobject]@{ ComputerName = $ComputerName; Valid = $boolValid; IsLocal = $boolLocal; Reason = $strReason }
    }
}

function Get-DeviceInspectorTool {
    # .SYNOPSIS
    # Lists the admin tools and whether this computer has each one.
    #
    # .EXAMPLE
    # Get-DeviceInspectorTool
    #
    # # Name, Title, Available, Path and Message for each tool.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Name, Title, Available, Path, Message.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ()

    process {
        foreach ($strName in $script:hashtableToolDefinition.Keys) {
            $objProgram = Get-DeviceToolProgramPath -Name $strName
            [pscustomobject]@{
                Name      = $strName
                Title     = $script:hashtableToolDefinition[$strName].Title
                Available = $objProgram.Available
                Path      = $objProgram.Path
                Message   = $objProgram.Message
            }
        }
    }
}

function Start-DeviceInspectorTool {
    # .SYNOPSIS
    # Starts an admin tool of this computer for a device.
    #
    # .DESCRIPTION
    # Starts one tool of a fixed list with the device name. The function builds
    # every argument. The tool runs as the current user and applies its own access
    # checks on the device. A tool such as Computer Management or Registry Editor
    # can change the device after it opens. Registry Editor has no switch for a
    # remote computer: the function puts the device name on the clipboard, for
    # File, Connect Network Registry. With DryRun the function does the same checks
    # and starts nothing.
    #
    # Resource Explorer needs the SMS Provider, the site code and the resource ID.
    # Without ResourceId, the function reads it from the SMS Provider.
    # Status Message Viewer needs the SMS Provider.
    #
    # .PARAMETER Name
    # The tool.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER SiteServer
    # The SMS Provider, for Resource Explorer and Status Message Viewer.
    #
    # .PARAMETER SiteCode
    # The site code, for Resource Explorer.
    #
    # .PARAMETER ResourceId
    # The resource ID of the device, for Resource Explorer.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .EXAMPLE
    # Start-DeviceInspectorTool -Name ComputerManagement -ComputerName 'WS01' -DryRun
    #
    # # Lists the program and the arguments. Nothing starts.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Non-throwing contract: a failure gives Succeeded $false and a Summary. A wrong
    # parameter value throws.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('RemoteDesktop', 'ComputerManagement', 'SystemInformation', 'RemoteAssistance', 'RemoteRegistry', 'EventViewer', 'Services', 'ResourceExplorer', 'StatusMessageViewer', 'AmtKvm', 'AmtAlarm', 'AmtMpsView')]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$SiteServer,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 4294967295)]
        [uint32]$ResourceId,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun
    )

    process {
        $boolDryRun = $DryRun.IsPresent
        $strTitle = $script:hashtableToolDefinition[$Name].Title
        $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $scriptBlockEnd = {
            param([bool]$boolSucceeded, [string]$strSummary)
            New-DeviceInspectorActionRecord -Action ('Tool: {0}' -f $strTitle) -ComputerName $ComputerName -DryRun $boolDryRun -Succeeded $boolSucceeded -Summary $strSummary -Steps ([string[]]$listStep.ToArray()) -Detail ([string[]]$listDetail.ToArray()) -Account (Get-DeviceInspectorActionAccount -Function 'Start-DeviceInspectorTool' -ComputerName $ComputerName -Parameter @{ Name = $Name; SiteServer = $SiteServer })
        }

        $objProgram = Get-DeviceToolProgramPath -Name $Name
        if (-not $objProgram.Available) {
            return & $scriptBlockEnd $false $objProgram.Message
        }

        $arrArgument = @()
        switch ($Name) {
            'RemoteDesktop' { $arrArgument = @('/v:{0}' -f $ComputerName) }
            'ComputerManagement' { $arrArgument = @(('"{0}"' -f $objProgram.SnapinPath), ('/computer:{0}' -f $ComputerName)) }
            'EventViewer' { $arrArgument = @(('"{0}"' -f $objProgram.SnapinPath), ('/computer:{0}' -f $ComputerName)) }
            'Services' { $arrArgument = @(('"{0}"' -f $objProgram.SnapinPath), ('/computer={0}' -f $ComputerName)) }
            'SystemInformation' { $arrArgument = @('/computer', $ComputerName) }
            'RemoteAssistance' { $arrArgument = @('/offerra', $ComputerName) }
            'RemoteRegistry' { $arrArgument = @() }
            { $_ -in 'AmtKvm', 'AmtAlarm', 'AmtMpsView' } { $arrArgument = @('-host', $ComputerName) }
            'StatusMessageViewer' {
                if (-not $SiteServer) {
                    return & $scriptBlockEnd $false 'Status Message Viewer needs the SMS Provider. Connect to the site first.'
                }
                $arrArgument = @(('/SMS:SERVER={0}' -f $SiteServer), ('/SMS:SYSTEM={0}' -f (Get-DeviceToolShortName -ComputerName $ComputerName)))
            }
            'ResourceExplorer' {
                if (-not $SiteServer -or -not $SiteCode) {
                    return & $scriptBlockEnd $false 'Resource Explorer needs the SMS Provider and the site code. Connect to the site first.'
                }
                $intResourceId = $ResourceId
                if (-not $PSBoundParameters.ContainsKey('ResourceId')) {
                    try {
                        $arrId = @(Get-DeviceToolResourceId -ComputerName $ComputerName -SiteServer $SiteServer -SiteCode $SiteCode)
                    } catch {
                        $listDetail.Add(('Resource ID read: {0}' -f $_.Exception.Message))
                        return & $scriptBlockEnd $false 'The resource ID of the device cannot be read from the site. The action log has the reason.'
                    }
                    if ($arrId.Count -ne 1) {
                        return & $scriptBlockEnd $false ('The site has {0} devices with this name. Resource Explorer needs exactly one.' -f $arrId.Count)
                    }
                    $intResourceId = $arrId[0]
                }
                $arrArgument = @(('-sms:ResourceId={0}' -f $intResourceId), ('-sms:Connection=\\{0}\root\sms\site_{1}' -f $SiteServer, $SiteCode))
            }
        }

        $strCommand = ('"{0}" {1}' -f $objProgram.Path, ($arrArgument -join ' ')).TrimEnd()
        if ($boolDryRun) {
            if ($Name -eq 'RemoteRegistry') {
                $listStep.Add(('Dry run: would put {0} on the clipboard.' -f $ComputerName))
            }
            $listStep.Add(('Dry run: would start: {0}' -f $strCommand))
            return & $scriptBlockEnd $true ('Dry run: {0} is ready. Nothing started.' -f $strTitle)
        }
        if ($Name -eq 'RemoteRegistry') {
            try {
                Set-DeviceToolClipboard -Text $ComputerName
                $listStep.Add(('{0} is on the clipboard. In Registry Editor, select File, then Connect Network Registry.' -f $ComputerName))
            } catch {
                $listDetail.Add(('Clipboard: {0}' -f $_.Exception.Message))
                $listStep.Add('The device name could not be put on the clipboard.')
            }
        }
        $listStep.Add(('Starting: {0}' -f $strCommand))
        try {
            # The AMT tools sign in to the AMT interface themselves: they get no network identity of the session credential.
            $objStarted = Start-DeviceToolProcess -FilePath $objProgram.Path -ArgumentList $arrArgument -ComputerName $ComputerName -SignedIn:($Name -like 'Amt*')
        } catch {
            $listDetail.Add(('Start: {0}' -f $_.Exception.Message))
            return & $scriptBlockEnd $false ('{0} did not start. The action log has the reason.' -f $strTitle)
        }
        if ($objStarted.Exited -and $objStarted.ExitCode -ne 0) {
            return & $scriptBlockEnd $false ('{0} closed at once (exit code {1}).' -f $strTitle, $objStarted.ExitCode)
        }
        & $scriptBlockEnd $true ('{0} was started. The tool shows whether the connection to the device succeeds.' -f $strTitle)
    }
}

function Get-DeviceInspectorFolder {
    # .SYNOPSIS
    # Lists the folders of a device that File Explorer can open.
    #
    # .DESCRIPTION
    # Returns the fixed folders and, with SettingsPath, the folders of a settings
    # file: {"folders":[{"name":"Temp","path":"C$\\Temp"}]}. A path starts at an
    # administrative share (a drive letter with $, or ADMIN$) and holds folder
    # names only. It sends nothing to the device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER SettingsPath
    # Optional. The settings file with more folders.
    #
    # .EXAMPLE
    # Get-DeviceInspectorFolder -ComputerName 'WS01'
    #
    # # Name and Path for each folder.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Name, Path.
    #
    # .NOTES
    # Throws when the settings file cannot be read or holds a path that is not
    # allowed.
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
        [ValidateNotNullOrEmpty()]
        [string]$SettingsPath
    )

    process {
        $hashtableFolder = [ordered]@{}
        foreach ($strKey in $script:hashtableToolFolder.Keys) {
            $hashtableFolder[$strKey] = $script:hashtableToolFolder[$strKey]
        }
        if ($SettingsPath -and (Test-Path -LiteralPath $SettingsPath -PathType Leaf)) {
            try {
                $objSettings = Get-Content -LiteralPath $SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json -ErrorAction Stop
            } catch {
                throw 'The folder settings file is not valid JSON.'
            }
            if ($null -ne $objSettings -and $null -ne $objSettings.PSObject.Properties['folders']) {
                foreach ($objEntry in @($objSettings.folders)) {
                    $strName = ''
                    $strPath = ''
                    if ($null -ne $objEntry -and $null -ne $objEntry.PSObject.Properties['name'] -and $null -ne $objEntry.PSObject.Properties['path']) {
                        $strName = [string]$objEntry.name
                        $strPath = [string]$objEntry.path
                    }
                    # A segment that ends in a dot or a space, which includes . and .., is refused.
                    if ($strName -notmatch '^[A-Za-z0-9 _()$.-]{1,64}\z' -or
                        $strPath -notmatch '^(?:[A-Za-z]\$|ADMIN\$)(?:\\[A-Za-z0-9 _.()-]+)*\z' -or
                        @($strPath -split '\\' | Where-Object { $_ -match '[. ]\z' }).Count -gt 0) {
                        throw 'The folder settings file holds a name or a path that is not allowed. A path starts at C$ or ADMIN$ and holds folder names only.'
                    }
                    $hashtableFolder[$strName] = $strPath
                }
            }
        }
        foreach ($strKey in $hashtableFolder.Keys) {
            [pscustomobject]@{ Name = $strKey; Path = ('\\{0}\{1}' -f $ComputerName, $hashtableFolder[$strKey]) }
        }
    }
}

function Open-DeviceInspectorFolder {
    # .SYNOPSIS
    # Opens a folder of a device in File Explorer on this computer.
    #
    # .DESCRIPTION
    # Takes the name of a folder of Get-DeviceInspectorFolder, checks that the
    # path is a folder, and starts explorer.exe with it. A file is never opened.
    # With DryRun the function does the same checks and starts nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Folder
    # The folder name.
    #
    # .PARAMETER SettingsPath
    # Optional. The settings file with more folders.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .EXAMPLE
    # Open-DeviceInspectorFolder -ComputerName 'WS01' -Folder 'Client Logs' -DryRun
    #
    # # Lists the path. Nothing starts.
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
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Folder,

        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]$SettingsPath,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun
    )

    process {
        $boolDryRun = $DryRun.IsPresent
        $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $scriptBlockEnd = {
            param([bool]$boolSucceeded, [string]$strSummary)
            New-DeviceInspectorActionRecord -Action 'Tool: Open folder' -ComputerName $ComputerName -DryRun $boolDryRun -Succeeded $boolSucceeded -Summary $strSummary -Steps ([string[]]$listStep.ToArray()) -Detail ([string[]]$listDetail.ToArray()) -Account (Get-DeviceInspectorActionAccount -Function 'Open-DeviceInspectorFolder' -ComputerName $ComputerName)
        }
        $hashtableList = @{ ComputerName = $ComputerName }
        if ($SettingsPath) {
            $hashtableList['SettingsPath'] = $SettingsPath
        }
        try {
            $arrFolder = @(Get-DeviceInspectorFolder @hashtableList)
        } catch {
            return & $scriptBlockEnd $false $_.Exception.Message
        }
        $objFolder = @($arrFolder | Where-Object { $_.Name -eq $Folder }) | Select-Object -First 1
        if ($null -eq $objFolder) {
            return & $scriptBlockEnd $false 'The folder is not in the folder list.'
        }
        # With a credential of the session, the share session of the device uses it, for the check and for File Explorer.
        $strShareProblem = Open-InspectorSessionShare -ComputerName $ComputerName
        if ($strShareProblem) {
            return & $scriptBlockEnd $false $strShareProblem
        }
        $boolFolder = $false
        try {
            $boolFolder = Test-Path -LiteralPath $objFolder.Path -PathType Container -ErrorAction Stop
        } catch {
            $listDetail.Add(('Folder check: {0}' -f $_.Exception.Message))
        }
        if (-not $boolFolder) {
            return & $scriptBlockEnd $false ('The folder cannot be reached: {0}. The device is off, the share is blocked, the folder is missing or this account has no access.' -f $objFolder.Path)
        }
        if ($boolDryRun) {
            $listStep.Add(('Dry run: would open: {0}' -f $objFolder.Path))
            return & $scriptBlockEnd $true 'Dry run: the folder is reachable. Nothing opened.'
        }
        $listStep.Add(('Opening: {0}' -f $objFolder.Path))
        try {
            # explorer.exe hands the folder to the running shell and ends with exit code 1.
            $null = Start-DeviceToolProcess -FilePath (Join-Path -Path $env:SystemRoot -ChildPath 'explorer.exe') -ArgumentList @('"{0}"' -f $objFolder.Path) -SignedIn
        } catch {
            $listDetail.Add(('Start: {0}' -f $_.Exception.Message))
            return & $scriptBlockEnd $false 'File Explorer did not start. The action log has the reason.'
        }
        & $scriptBlockEnd $true ('File Explorer was asked to open {0}.' -f $objFolder.Path)
    }
}

function Get-DeviceInspectorToolLastLaunch {
    # .SYNOPSIS
    # Returns the last tool or folder start from the action log.
    #
    # .DESCRIPTION
    # Reads the action log that Write-DeviceInspectorActionLog writes. Dry runs do
    # not count. A missing log or no start gives no output. It changes nothing.
    #
    # .PARAMETER Path
    # The action log file.
    #
    # .PARAMETER ComputerName
    # Optional. Only the starts for this device name (not case sensitive).
    #
    # .EXAMPLE
    # Get-DeviceInspectorToolLastLaunch -Path $strLog
    #
    # # StartedAt, Account, ComputerName, Action, Outcome and Summary.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: StartedAt, Account, ComputerName, Action, Outcome, Summary.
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
        [string]$Path,

        [Parameter(Mandatory = $false)]
        [string]$ComputerName
    )

    process {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            return
        }
        $objLast = $null
        foreach ($strLine in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
            $arrField = $strLine -split ' \| ', 8
            if ($strLine.StartsWith('    ') -or $arrField.Count -ne 8 -or -not $arrField[4].StartsWith('Tool: ') -or $arrField[5] -ne 'RUN') {
                continue
            }
            if ($ComputerName -and $arrField[3] -ne $ComputerName) {
                continue
            }
            $objLast = [pscustomobject]@{
                StartedAt    = $arrField[0]
                Account      = $arrField[2]
                ComputerName = $arrField[3]
                Action       = $arrField[4].Substring(6)
                Outcome      = $arrField[6]
                Summary      = $arrField[7]
            }
        }
        if ($null -ne $objLast) {
            $objLast
        }
    }
}

#endregion Public functions
