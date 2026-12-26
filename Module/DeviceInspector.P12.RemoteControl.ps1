Set-StrictMode -Version Latest

# ConfigMgr Remote Control. Dot-source this file in the module after
# DeviceInspectorActions.ps1, because it uses Invoke-ActionDeviceScript and
# New-DeviceInspectorActionRecord from that file.
# The viewer runs on this computer. Nothing here writes to the device or to the site.
# The client enforces its own consent and access settings, and the viewer gets no
# switch that changes them.

#region Device script block

# Runs on the device and reads only: the remote control client settings that are in
# effect, the state of the remote control service, and whether a desktop shell runs.
$script:scriptBlockRemoteControlStatus = {
    $ErrorActionPreference = 'Stop'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $objResult = [ordered]@{
        PolicyCount        = $null
        Enabled            = $null
        AccessLevel        = $null
        PermissionRequired = $null
        UnattendedAllowed  = $null
        ServiceState       = ''
        UserSignedIn       = $null
    }
    try {
        $arrPolicy = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_RemoteToolsConfig')
        $objResult.PolicyCount = $arrPolicy.Count
        if ($arrPolicy.Count -eq 1) {
            $objResult.Enabled = $arrPolicy[0].Enabled
            $objResult.AccessLevel = $arrPolicy[0].AccessLevel
            $objResult.PermissionRequired = $arrPolicy[0].PermissionRequired
            $objResult.UnattendedAllowed = $arrPolicy[0].AllowRemCtrlToUnattended
        }
    } catch {
        $listDetail.Add(('Client settings read: {0}' -f $_.Exception.Message))
    }
    try {
        $objService = @(Get-CimInstance -ClassName 'Win32_Service' -Filter "Name = 'CmRcService'") | Select-Object -First 1
        $objResult.ServiceState = 'Not installed'
        if ($null -ne $objService) {
            $objResult.ServiceState = [string]$objService.State
        }
    } catch {
        $listDetail.Add(('Service read: {0}' -f $_.Exception.Message))
    }
    try {
        $objResult.UserSignedIn = (@(Get-CimInstance -ClassName 'Win32_Process' -Filter "Name = 'explorer.exe'").Count -gt 0)
    } catch {
        $listDetail.Add(('Process read: {0}' -f $_.Exception.Message))
    }
    $objResult.Detail = @($listDetail)
    [pscustomobject]$objResult
}

#endregion Device script block

#region Private helpers

function Start-RemoteViewerProcess {
    # .SYNOPSIS
    # Starts the viewer and waits a short time to see whether it stays open.
    #
    # .DESCRIPTION
    # The only place where this file starts a program. It exists as a function so
    # that tests can replace it.
    #
    # .PARAMETER FilePath
    # The full path of CmRcViewer.exe.
    #
    # .PARAMETER ArgumentList
    # The arguments. The caller validates each one.
    #
    # .PARAMETER WaitMilliseconds
    # How long to wait for an early exit.
    #
    # .PARAMETER ComputerName
    # The device of the session. The viewer does not start when the alternate account already failed on it.
    #
    # .EXAMPLE
    # Start-RemoteViewerProcess -FilePath $strViewer -ArgumentList @('WS01')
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

        [Parameter(Mandatory = $true)]
        [string[]]$ArgumentList,

        [Parameter(Mandatory = $false)]
        [int]$WaitMilliseconds = 3000,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$ComputerName = ''
    )

    process {
        # With a credential of the session, the viewer starts with the alternate account for network connections.
        $objProcess = Start-InspectorProcess -FilePath $FilePath -ArgumentList $ArgumentList -WorkingDirectory ([System.IO.Path]::GetDirectoryName($FilePath)) -ComputerName $ComputerName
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

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorRemoteViewer {
    # .SYNOPSIS
    # Finds the ConfigMgr Remote Control viewer of the console on this computer.
    #
    # .DESCRIPTION
    # CmRcViewer.exe comes with the ConfigMgr console, in bin\i386 below the folder
    # of ConfigurationManager.psd1. It changes nothing.
    #
    # .EXAMPLE
    # Get-DeviceInspectorRemoteViewer
    #
    # # Available is $true and Path names CmRcViewer.exe when the console is installed.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Available, Path, Version, Message.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ()

    process {
        $strModule = Resolve-ConfigurationManagerModulePath
        if ([string]::IsNullOrEmpty($strModule)) {
            return [pscustomobject]@{ Available = $false; Path = ''; Version = ''; Message = 'The Configuration Manager console is not installed on this computer. The Remote Control viewer comes only with the console.' }
        }
        $strPath = Join-Path -Path (Split-Path -Path $strModule -Parent) -ChildPath 'i386\CmRcViewer.exe'
        if (-not (Test-Path -LiteralPath $strPath -PathType Leaf)) {
            return [pscustomobject]@{ Available = $false; Path = $strPath; Version = ''; Message = ('The console has no Remote Control viewer: {0} is missing.' -f $strPath) }
        }
        [pscustomobject]@{ Available = $true; Path = $strPath; Version = [string](Get-Item -LiteralPath $strPath).VersionInfo.FileVersion; Message = '' }
    }
}

function Get-DeviceInspectorRemoteControlStatus {
    # .SYNOPSIS
    # Tells whether Remote Control can start for a device, and why not.
    #
    # .DESCRIPTION
    # Finds the viewer on this computer and reads the remote control client settings
    # of the device over WinRM. It changes nothing. CanLaunch is $false only on a
    # certain fact: no viewer, remote control turned off in the client settings, or
    # the access level No Access. When the device cannot be read, the viewer can
    # still connect, so CanLaunch stays $true and Notes tells what is not known.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM read. The viewer does not get it.
    #
    # .EXAMPLE
    # Get-DeviceInspectorRemoteControlStatus -ComputerName 'WS01'
    #
    # # CanLaunch, BlockReason, Consent and Notes for WS01.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, CanLaunch, BlockReason, ViewerPath,
    # SettingsRead, Enabled, AccessLevel, PermissionRequired, UnattendedAllowed,
    # ServiceState, UserSignedIn, Consent, Notes, Detail.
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

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objViewer = Get-DeviceInspectorRemoteViewer
        $listNote = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $objRaw = $null
        $hashtableRead = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockRemoteControlStatus }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        try {
            $objRaw = @(Invoke-ActionDeviceScript @hashtableRead) | Select-Object -Last 1
        } catch {
            $listDetail.Add(('Device read: {0}' -f $_.Exception.Message))
        }

        $objStatus = [ordered]@{
            ComputerName       = $ComputerName
            CanLaunch          = $true
            BlockReason        = ''
            ViewerPath         = $objViewer.Path
            SettingsRead       = $false
            Enabled            = $null
            AccessLevel        = $null
            PermissionRequired = $null
            UnattendedAllowed  = $null
            ServiceState       = ''
            UserSignedIn       = $null
            Consent            = 'Not known. The client settings of the device decide whether the user must approve.'
        }
        if ($null -eq $objRaw) {
            $listNote.Add('The device does not answer over WinRM, so its remote control settings are not known. The viewer connects by its own port, and the client applies its settings.')
        } else {
            foreach ($strDetail in @($objRaw.Detail)) {
                $listDetail.Add($strDetail)
            }
            foreach ($strName in 'Enabled', 'AccessLevel', 'PermissionRequired', 'UnattendedAllowed', 'UserSignedIn') {
                $objStatus[$strName] = $objRaw.$strName
            }
            $objStatus.ServiceState = [string]$objRaw.ServiceState
            $objStatus.SettingsRead = ($objRaw.PolicyCount -eq 1)
            if (-not $objStatus.SettingsRead) {
                $listNote.Add('The remote control settings of the client cannot be read on the device.')
            }
        }

        if ($true -eq $objStatus.PermissionRequired) {
            $objStatus.Consent = 'The signed-in user must approve the session.'
        } elseif ($false -eq $objStatus.PermissionRequired) {
            $objStatus.Consent = 'The client settings do not require the approval of the user.'
        }

        if (-not $objViewer.Available) {
            $objStatus.BlockReason = $objViewer.Message
        } elseif ($false -eq $objStatus.Enabled) {
            $objStatus.BlockReason = 'Remote control is turned off in the client settings of this device.'
        } elseif ($null -ne $objStatus.AccessLevel -and [int]$objStatus.AccessLevel -eq 0) {
            $objStatus.BlockReason = 'The client settings of this device give remote control the access level No Access.'
        }
        $objStatus.CanLaunch = ($objStatus.BlockReason -eq '')

        if ($null -ne $objStatus.AccessLevel -and [int]$objStatus.AccessLevel -eq 1) {
            $listNote.Add('The access level is View Only.')
        }
        if ($false -eq $objStatus.UnattendedAllowed) {
            $strUser = ''
            if ($false -eq $objStatus.UserSignedIn) {
                $strUser = ' No desktop session shows on the device now.'
            }
            $listNote.Add(('The client accepts a session only while a user is signed in and the device is not locked.{0}' -f $strUser))
        }
        if ($true -eq $objStatus.Enabled -and $objStatus.ServiceState -eq 'Not installed') {
            $listNote.Add('The remote control service of the client (CmRcService) is not installed on the device.')
        } elseif ($true -eq $objStatus.Enabled -and $objStatus.ServiceState -ne '' -and $objStatus.ServiceState -ne 'Running') {
            $listNote.Add(('The remote control service of the client (CmRcService) is in the state {0}.' -f $objStatus.ServiceState))
        }
        $objStatus.Notes = [string[]]$listNote.ToArray()
        $objStatus.Detail = [string[]]$listDetail.ToArray()
        [pscustomobject]$objStatus
    }
}

function Start-DeviceInspectorRemoteControl {
    # .SYNOPSIS
    # Opens the ConfigMgr Remote Control viewer for a device.
    #
    # .DESCRIPTION
    # Runs Get-DeviceInspectorRemoteControlStatus and, when nothing blocks, starts
    # CmRcViewer.exe on this computer with the device name and, when given, the site
    # server, which receives the remote control status messages. The function builds
    # the whole command line. The viewer runs as the current user. With DryRun it
    # does the same checks and starts nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER SiteServer
    # The site server for the status messages of the session.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM read. The viewer does not get it.
    #
    # .EXAMPLE
    # Start-DeviceInspectorRemoteControl -ComputerName 'WS01' -SiteServer 'sms01.example.com' -DryRun
    #
    # # Lists the viewer and the arguments. Nothing starts.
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
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}\z')]
        [string]$SiteServer,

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
            New-DeviceInspectorActionRecord -Action 'Remote Control' -ComputerName $ComputerName -DryRun $boolDryRun -Succeeded $boolSucceeded -Summary $strSummary -Steps ([string[]]$listStep.ToArray()) -Detail ([string[]]$listDetail.ToArray()) -Account (Get-DeviceInspectorActionAccount -Function 'Start-DeviceInspectorRemoteControl' -ComputerName $ComputerName -Parameter @{ SiteServer = $SiteServer })
        }

        $hashtableStatus = @{ ComputerName = $ComputerName }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableStatus['Credential'] = $Credential
        }
        $objStatus = Get-DeviceInspectorRemoteControlStatus @hashtableStatus
        foreach ($strDetail in $objStatus.Detail) {
            $listDetail.Add($strDetail)
        }
        foreach ($strNote in $objStatus.Notes) {
            $listStep.Add($strNote)
        }
        if (-not $objStatus.CanLaunch) {
            return & $scriptBlockEnd $false $objStatus.BlockReason
        }
        $listStep.Add(('Consent: {0}' -f $objStatus.Consent))

        $arrArgument = @($ComputerName)
        if ($PSBoundParameters.ContainsKey('SiteServer')) {
            $arrArgument += '\\{0}' -f $SiteServer
        } else {
            $listStep.Add('No site server is given, so the site gets no status messages of this session.')
        }
        $strCommand = '"{0}" {1}' -f $objStatus.ViewerPath, ($arrArgument -join ' ')
        if ($boolDryRun) {
            $listStep.Add(('Dry run: would start: {0}' -f $strCommand))
            return & $scriptBlockEnd $true 'Dry run: the viewer is ready. Nothing started.'
        }
        $listStep.Add(('Starting: {0}' -f $strCommand))
        try {
            $objStarted = Start-RemoteViewerProcess -FilePath $objStatus.ViewerPath -ArgumentList $arrArgument -ComputerName $ComputerName
        } catch {
            $listDetail.Add(('Viewer start: {0}' -f $_.Exception.Message))
            return & $scriptBlockEnd $false 'The Remote Control viewer did not start. The action log has the reason.'
        }
        if ($objStarted.Exited) {
            return & $scriptBlockEnd $false ('The Remote Control viewer closed at once (exit code {0}).' -f $objStarted.ExitCode)
        }
        & $scriptBlockEnd $true ('The Remote Control viewer is open (process {0}). The viewer shows whether the connection succeeds.' -f $objStarted.ProcessId)
    }
}

function Get-DeviceInspectorRemoteControlLastLaunch {
    # .SYNOPSIS
    # Returns the last Remote Control start from the action log.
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
    # Get-DeviceInspectorRemoteControlLastLaunch -Path $strLog
    #
    # # StartedAt, Account, ComputerName, Outcome and Summary of the last start.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: StartedAt, Account, ComputerName, Outcome, Summary.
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
            if ($strLine.StartsWith('    ') -or $arrField.Count -ne 8 -or $arrField[4] -ne 'Remote Control' -or $arrField[5] -ne 'RUN') {
                continue
            }
            if ($ComputerName -and $arrField[3] -ne $ComputerName) {
                continue
            }
            $objLast = [pscustomobject]@{
                StartedAt    = $arrField[0]
                Account      = $arrField[2]
                ComputerName = $arrField[3]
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
