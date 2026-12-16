Set-StrictMode -Version Latest

# Client maintenance: the maintenance schedules of the client (Z-068 to Z-084), the
# resets of single client states (Z-085 to Z-090) and the session and power actions
# (Z-273, Z-274, Z-276). The device restart (Z-275) and the client repair (Z-256) are
# client actions of their own and are not repeated here. The file is dot-sourced in the
# module scope after DeviceInspectorActions.ps1 and DeviceInspector.P20.Guard.ps1.
#
# Every change block takes the dry run as the first argument. A reset acts only when the
# state that it resets is there, and reads the state again after the change.

#region Remote script blocks

# Triggers one schedule with SMS_Client.TriggerSchedule.
$script:scriptBlockP20Schedule = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ScheduleId,
        [Parameter(Mandatory = $true)][string]$Title
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $objClient = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
        if ($null -eq $objClient) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'The Configuration Manager client is not installed on the device.'; Steps = @($listStep) }
        }
        $listStep.Add(('Client version {0} answers.' -f [string]$objClient.ClientVersion))
        if ($DryRun) {
            $listStep.Add(('Dry run: would trigger {0} {1}.' -f $Title, $ScheduleId))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the client answers. Nothing changed.'; Steps = @($listStep) }
        }
        $objReturn = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = $ScheduleId }
    } catch {
        if ($null -ne $_.Exception.PSObject.Properties['NativeErrorCode'] -and [string]$_.Exception.NativeErrorCode -eq 'NotFound') {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('This client does not have the schedule of {0}. Nothing changed.' -f $Title); Steps = @($listStep); Detail = @('TriggerSchedule {0}: {1}' -f $ScheduleId, $_.Exception.Message) }
        }
        return [pscustomobject]@{ Succeeded = $false; Summary = ('The client did not start {0}. The action log has the reason.' -f $Title); Steps = @($listStep); Detail = @('TriggerSchedule: {0}' -f $_.Exception.Message) }
    }
    if ($null -ne $objReturn -and $null -ne $objReturn.PSObject.Properties['ReturnValue'] -and $null -ne $objReturn.ReturnValue -and [int64]$objReturn.ReturnValue -ne 0) {
        return [pscustomobject]@{ Succeeded = $false; Summary = ('The client did not start {0} (return value {1}).' -f $Title, $objReturn.ReturnValue); Steps = @($listStep) }
    }
    $listStep.Add(('Triggered {0} {1}.' -f $Title, $ScheduleId))
    [pscustomobject]@{ Succeeded = $true; Summary = ('The client started {0}. The client log shows the result.' -f $Title); Steps = @($listStep) }
}

# Resets one client state. The state is read first. No state to reset means no change.
$script:scriptBlockP20StateReset = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('PausedSoftwareDistribution', 'ProvisioningMode', 'SystemTaskExcludes', 'CacheCopyCallback', 'ComplianceState', 'BoundaryGroupCache')][string]$State,
        [Parameter(Mandatory = $true)][string]$BusyText,
        [Parameter(Mandatory = $false)][double]$MinHours = 4
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strStateKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Software Distribution\State'
    $strDistributionKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Software Distribution'
    $strExecKey = 'HKLM:\SOFTWARE\Microsoft\CCM\CcmExec'
    $scriptBlockValue = {
        param([string]$strPath, [string]$strName)
        $objKey = Get-ItemProperty -LiteralPath $strPath -ErrorAction SilentlyContinue
        if ($null -eq $objKey -or $null -eq $objKey.PSObject.Properties[$strName]) {
            return $null
        }
        return $objKey.$strName
    }
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep) }
    }

    try {
        $strBusy = [string](& ([scriptblock]::Create($BusyText)))
        if ($strBusy) {
            return (& $scriptBlockResult $false ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy))
        }
        switch ($State) {
            'PausedSoftwareDistribution' {
                $intPaused = [int](& $scriptBlockValue $strStateKey 'Paused')
                $listStep.Add(('Software distribution state: Paused is {0}.' -f $intPaused))
                if ($intPaused -eq 0) { return (& $scriptBlockResult $true 'Software distribution is not paused. Nothing changed.') }
                if ($DryRun) {
                    $listStep.Add('Dry run: would set Paused and PausedCookie to 0.')
                    return (& $scriptBlockResult $true 'Dry run: software distribution is paused. Nothing changed.')
                }
                Set-ItemProperty -LiteralPath $strStateKey -Name 'Paused' -Value 0 -Type DWord
                Set-ItemProperty -LiteralPath $strStateKey -Name 'PausedCookie' -Value 0 -Type DWord
                if ([int](& $scriptBlockValue $strStateKey 'Paused') -ne 0) { return (& $scriptBlockResult $false 'The pause flag is still set after the reset.') }
                return (& $scriptBlockResult $true 'The pause flag of software distribution is removed.')
            }
            'ProvisioningMode' {
                $strMode = ([string](& $scriptBlockValue $strExecKey 'ProvisioningMode')).Trim()
                $listStep.Add(('ProvisioningMode is "{0}".' -f $strMode))
                if ($strMode -ine 'true') { return (& $scriptBlockResult $true 'The client is not in provisioning mode. Nothing changed.') }
                $lngSeconds = [int64]0
                if (-not [int64]::TryParse([string](& $scriptBlockValue $strExecKey 'ProvisioningEnabledTime'), [ref]$lngSeconds) -or $lngSeconds -le 0) {
                    return (& $scriptBlockResult $false 'The start time of provisioning mode is not known. A task sequence can be running. Nothing changed.')
                }
                $dblHours = [math]::Round(([datetime]::UtcNow - (New-Object -TypeName 'System.DateTime' -ArgumentList 1970, 1, 1, 0, 0, 0, ([System.DateTimeKind]::Utc)).AddSeconds($lngSeconds)).TotalHours, 1)
                $listStep.Add(('Provisioning mode started {0} hours ago. The limit is {1} hours.' -f $dblHours, $MinHours))
                if ($dblHours -lt $MinHours) { return (& $scriptBlockResult $false 'The client is in provisioning mode for less than the limit. A task sequence can be running. Nothing changed.') }
                if ($DryRun) {
                    $listStep.Add('Dry run: would call SMS_Client.SetClientProvisioningMode with bEnable false.')
                    return (& $scriptBlockResult $true 'Dry run: the client is in provisioning mode. Nothing changed.')
                }
                $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'SetClientProvisioningMode' -Arguments @{ bEnable = $false }
                for ($intTry = 0; $intTry -lt 10 -and ([string](& $scriptBlockValue $strExecKey 'ProvisioningMode')).Trim() -ieq 'true'; $intTry++) {
                    Start-Sleep -Seconds 1
                }
                if (([string](& $scriptBlockValue $strExecKey 'ProvisioningMode')).Trim() -ieq 'true') { return (& $scriptBlockResult $false 'The client is still in provisioning mode.') }
                return (& $scriptBlockResult $true 'The client left provisioning mode.')
            }
            'SystemTaskExcludes' {
                $strExclude = [string](& $scriptBlockValue $strExecKey 'SystemTaskExcludes')
                $listStep.Add(('SystemTaskExcludes is "{0}".' -f $strExclude))
                if (-not $strExclude) { return (& $scriptBlockResult $true 'No system task is excluded. Nothing changed.') }
                if ($DryRun) {
                    $listStep.Add('Dry run: would set SystemTaskExcludes to an empty value.')
                    return (& $scriptBlockResult $true 'Dry run: system tasks are excluded. Nothing changed.')
                }
                Set-ItemProperty -LiteralPath $strExecKey -Name 'SystemTaskExcludes' -Value '' -Type String
                if ([string](& $scriptBlockValue $strExecKey 'SystemTaskExcludes')) { return (& $scriptBlockResult $false 'SystemTaskExcludes still has a value.') }
                return (& $scriptBlockResult $true 'SystemTaskExcludes is empty. The value before the reset is in the steps.')
            }
            'CacheCopyCallback' {
                if ($null -eq (& $scriptBlockValue $strDistributionKey 'IsCacheCopyNeededCallBack')) {
                    return (& $scriptBlockResult $true 'The value IsCacheCopyNeededCallBack is not there. Nothing changed.')
                }
                $listStep.Add(('IsCacheCopyNeededCallBack is "{0}".' -f [string](& $scriptBlockValue $strDistributionKey 'IsCacheCopyNeededCallBack')))
                if ($DryRun) {
                    $listStep.Add('Dry run: would delete the value IsCacheCopyNeededCallBack.')
                    return (& $scriptBlockResult $true 'Dry run: the value is there. Nothing changed.')
                }
                Remove-ItemProperty -LiteralPath $strDistributionKey -Name 'IsCacheCopyNeededCallBack'
                if ($null -ne (& $scriptBlockValue $strDistributionKey 'IsCacheCopyNeededCallBack')) { return (& $scriptBlockResult $false 'The value is still there.') }
                return (& $scriptBlockResult $true 'The value IsCacheCopyNeededCallBack is deleted.')
            }
            'ComplianceState' {
                if ($DryRun) {
                    $listStep.Add('Dry run: would call RefreshServerComplianceState of the client update store.')
                    return (& $scriptBlockResult $true 'Dry run: the device answers. Nothing changed.')
                }
                $objStore = New-Object -ComObject 'Microsoft.CCM.UpdatesStore'
                $objStore.RefreshServerComplianceState()
                $listStep.Add('Called RefreshServerComplianceState.')
                return (& $scriptBlockResult $true 'The client sends its full update compliance state to the site. StateMessage.log shows the messages.')
            }
            'BoundaryGroupCache' {
                $arrCache = @(Get-CimInstance -Namespace 'root\ccm\LocationServices' -ClassName 'BoundaryGroupCache')
                $listStep.Add(('Boundary group cache entries: {0}.' -f $arrCache.Count))
                if ($arrCache.Count -eq 0) { return (& $scriptBlockResult $true 'The boundary group cache is empty. Nothing changed.') }
                if ($DryRun) {
                    $listStep.Add(('Dry run: would delete {0} cache entries.' -f $arrCache.Count))
                    return (& $scriptBlockResult $true 'Dry run: the cache has entries. Nothing changed.')
                }
                foreach ($objEntry in $arrCache) { Remove-CimInstance -InputObject $objEntry }
                $arrLeft = @(Get-CimInstance -Namespace 'root\ccm\LocationServices' -ClassName 'BoundaryGroupCache')
                $listStep.Add(('Entries after the delete: {0}. The client can write the cache again at once.' -f $arrLeft.Count))
                return (& $scriptBlockResult $true 'The boundary group cache is deleted.')
            }
        }
    } catch {
        [pscustomobject]@{ Succeeded = $false; Summary = 'The reset failed. The action log has the reason.'; Steps = @($listStep); Detail = @('{0}: {1}' -f $State, $_.Exception.Message) }
    }
}

# Disconnects or signs out the user sessions, or shuts the device down. The sessions
# are those that run a Windows shell; this does not depend on the language of quser.
$script:scriptBlockP20Session = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('Disconnect', 'Logoff', 'Shutdown')][string]$Operation,
        [Parameter(Mandatory = $true)][string]$BusyText,
        [Parameter(Mandatory = $false)][int]$DelaySeconds = 60
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $strBusy = [string](& ([scriptblock]::Create($BusyText)))
        if ($strBusy) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy); Steps = @($listStep) }
        }
        $arrSession = @(Get-Process -Name 'explorer' -ErrorAction SilentlyContinue | ForEach-Object { [int]$_.SessionId } | Sort-Object -Unique)
        $strList = 'none'
        if ($arrSession.Count -gt 0) { $strList = $arrSession -join ', ' }
        $listStep.Add(('User sessions, which lose unsaved work: {0}.' -f $strList))
        if ($Operation -ne 'Shutdown' -and $arrSession.Count -eq 0) {
            return [pscustomobject]@{ Succeeded = $true; Summary = 'No user session is open. Nothing changed.'; Steps = @($listStep) }
        }
        if ($DryRun) {
            $strCommand = 'shutdown.exe /s /f /t {0}' -f $DelaySeconds
            if ($Operation -eq 'Disconnect') { $strCommand = 'tsdiscon.exe for each session' }
            if ($Operation -eq 'Logoff') { $strCommand = 'logoff.exe for each session' }
            $listStep.Add(('Dry run: would run {0}.' -f $strCommand))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the device answers. Nothing changed.'; Steps = @($listStep) }
        }
        if ($Operation -eq 'Shutdown') {
            $objProcess = Start-Process -FilePath 'shutdown.exe' -ArgumentList ('/s /f /t {0} /d p:0:0 /c "Shutdown requested by an administrator."' -f $DelaySeconds) -Wait -PassThru -WindowStyle Hidden
            if ($objProcess.ExitCode -ne 0) {
                return [pscustomobject]@{ Succeeded = $false; Summary = ('shutdown.exe failed with exit code {0}.' -f $objProcess.ExitCode); Steps = @($listStep) }
            }
            return [pscustomobject]@{ Succeeded = $true; Summary = ('The device shuts down in {0} seconds.' -f $DelaySeconds); Steps = @($listStep) }
        }
        $strProgram = 'tsdiscon.exe'
        if ($Operation -eq 'Logoff') { $strProgram = 'logoff.exe' }
        $intFailed = 0
        foreach ($intSession in $arrSession) {
            $objProcess = Start-Process -FilePath $strProgram -ArgumentList ([string]$intSession) -Wait -PassThru -WindowStyle Hidden
            $listStep.Add(('{0} {1}: exit code {2}.' -f $strProgram, $intSession, $objProcess.ExitCode))
            if ($objProcess.ExitCode -ne 0) { $intFailed++ }
        }
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The session action failed. The action log has the reason.'; Steps = @($listStep); Detail = @('{0}: {1}' -f $Operation, $_.Exception.Message) }
    }
    [pscustomobject]@{ Succeeded = ($intFailed -eq 0); Summary = ('{0} of {1} sessions: {2} done.' -f $Operation, $arrSession.Count, ($arrSession.Count - $intFailed)); Steps = @($listStep) }
}

#endregion Remote script blocks

function Get-DeviceInspectorMaintenanceAction {
    # .SYNOPSIS
    # Lists the client maintenance actions.
    #
    # .DESCRIPTION
    # Changes nothing. Kind is Schedule, State or Session. FeatureId is the row of the
    # feature list. Warning is the text that the confirmation shows.
    #
    # .PARAMETER Name
    # Optional. Returns this action only.
    #
    # .EXAMPLE
    # Get-DeviceInspectorMaintenanceAction -Name 'RefreshLocations'
    #
    # # Returns the Location Service Refresh Locations Task with its schedule ID.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Name, Title, Kind, FeatureId, ScheduleId, Operation, Warning, LogName.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $false)]
        [string]$Name
    )

    process {
        # Name, title, kind, feature, schedule suffix or operation, warning, log.
        $arrRow = @(
            @('MachineAuthentication', 'Client machine authentication cycle', 'Schedule', 'Z-068', '012', '', 'ClientIDManagerStartup.log'),
            @('ClearProxyCache', 'Clearing proxy settings cache', 'Schedule', 'Z-069', '037', 'Clears the cached proxy settings.', 'LocationServices.log'),
            @('RefreshLocations', 'Location Service refresh locations', 'Schedule', 'Z-070', '024', '', 'LocationServices.log'),
            @('TimeoutLocations', 'Location Service timeout refresh', 'Schedule', 'Z-071', '025', 'Expires the location data and requests it again.', 'LocationServices.log'),
            @('PeerDPStatus', 'Peer DP status report', 'Schedule', 'Z-072', '061', 'Sends a status report.', 'CAS.log'),
            @('PeerDPPendingCheck', 'Peer DP pending package check', 'Schedule', 'Z-073', '062', 'Starts a package check.', 'CAS.log'),
            @('RefreshDefaultMP', 'Refresh default management point', 'Schedule', 'Z-074', '023', 'Can change the default management point.', 'ClientLocation.log'),
            @('CertificateMaintenance', 'Certificate maintenance', 'Schedule', 'Z-075', '051', 'Refreshes certificate data.', 'CertificateMaintenance.log'),
            @('StatePolicyCacheCleanout', 'State system policy cache cleanout', 'Schedule', 'Z-076', '112', 'Cleans state data.', 'StateMessage.log'),
            @('StateBulkSendHigh', 'State system policy bulk send high', 'Schedule', 'Z-077', '115', 'Sends state messages.', 'StateMessage.log'),
            @('StateBulkSendLow', 'State system policy bulk send low', 'Schedule', 'Z-078', '116', 'Sends state messages.', 'StateMessage.log'),
            @('SendUnsentStateMessage', 'Send unsent state messages', 'Schedule', 'Z-079', '111', 'Sends state messages.', 'StateMessage.log'),
            @('ExternalEventDetection', 'External event detection', 'Schedule', 'Z-080', '223', '', 'ExternalEventAgent.log'),
            @('MeteringUsageReport', 'Software metering usage report', 'Schedule', 'Z-081', '031', 'Sends a usage report.', 'SWMTRReportGen.log'),
            @('SourceListUpdate', 'Windows Installer source list update', 'Schedule', 'Z-082', '107', 'Changes MSI source lists.', 'SrcUpdateMgr.log'),
            @('AmtStatusCheck', 'AMT status check policy', 'Schedule', 'Z-083', '120', 'Runs the AMT provisioning cycle. Current clients do not have AMT provisioning.', ''),
            @('PowerSummarizer', 'Power management start summarizer', 'Schedule', 'Z-084', '131', 'Summarizes power data.', 'PwrProvider.log'),
            @('ResetPausedSoftwareDistribution', 'Reset paused software distribution', 'State', 'Z-085', 'PausedSoftwareDistribution', 'Paused deployments can run again.', 'execmgr.log'),
            @('ResetProvisioningMode', 'Reset provisioning mode', 'State', 'Z-086', 'ProvisioningMode', 'The client processes policy again. Never do this during a task sequence.', 'CcmExec.log'),
            @('ResetSystemTaskExcludes', 'Reset SystemTaskExcludes', 'State', 'Z-087', 'SystemTaskExcludes', 'The excluded system tasks run again.', 'CcmExec.log'),
            @('DeleteCacheCopyCallback', 'Delete IsCacheCopyNeededCallBack', 'State', 'Z-088', 'CacheCopyCallback', 'Deletes a registry value.', 'execmgr.log'),
            @('RefreshComplianceState', 'Send the full update compliance state', 'State', 'Z-089', 'ComplianceState', 'Sends state messages.', 'StateMessage.log'),
            @('DeleteBoundaryGroupCache', 'Delete cached boundary groups', 'State', 'Z-090', 'BoundaryGroupCache', 'Deletes the boundary group cache.', 'LocationServices.log'),
            @('DisconnectSessions', 'Disconnect all user sessions', 'Session', 'Z-273', 'Disconnect', 'Disconnects every user session, also remote sessions.', ''),
            @('LogoffSessions', 'Sign out all users', 'Session', 'Z-274', 'Logoff', 'Ends every user session. Unsaved work is lost.', ''),
            @('ShutdownDevice', 'Shut down the device', 'Session', 'Z-276', 'Shutdown', 'Forced shutdown. Signed-in users lose unsaved work.', '')
        )
        foreach ($arrValue in $arrRow) {
            if ($Name -and $arrValue[0] -ne $Name) {
                continue
            }
            $strScheduleId = ''
            $strOperation = ''
            if ($arrValue[2] -eq 'Schedule') {
                $strScheduleId = '{{00000000-0000-0000-0000-000000000{0}}}' -f $arrValue[4]
            } else {
                $strOperation = $arrValue[4]
            }
            [pscustomobject]@{
                Name       = $arrValue[0]
                Title      = $arrValue[1]
                Kind       = $arrValue[2]
                FeatureId  = $arrValue[3]
                ScheduleId = $strScheduleId
                Operation  = $strOperation
                Warning    = $arrValue[5]
                LogName    = $arrValue[6]
            }
        }
    }
}

function Invoke-DeviceInspectorMaintenanceAction {
    # .SYNOPSIS
    # Runs one client maintenance action on a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM. A state reset and a session action refuse during a
    # task sequence, client setup or installation. A state reset changes nothing when the
    # state is not there. With DryRun the function reads and lists only.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The action name from Get-DeviceInspectorMaintenanceAction.
    #
    # .PARAMETER DelaySeconds
    # The delay of the shutdown.
    #
    # .PARAMETER DryRun
    # Read the state and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorMaintenanceAction -ComputerName 'WS01' -Name 'ResetProvisioningMode' -DryRun
    #
    # # Reads the provisioning mode of WS01. Nothing changes.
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
        [string]$Name,

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 3600)]
        [int]$DelaySeconds = 60,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $arrAction = @(Get-DeviceInspectorMaintenanceAction -Name $Name)
        if ($arrAction.Count -ne 1) {
            throw ('Unknown maintenance action "{0}".' -f $Name)
        }
        $objAction = $arrAction[0]
        switch ($objAction.Kind) {
            'Schedule' {
                $objBlock = $script:scriptBlockP20Schedule
                $arrArgument = @($objAction.ScheduleId, $objAction.Title)
            }
            'State' {
                $objBlock = $script:scriptBlockP20StateReset
                $arrArgument = @($objAction.Operation, $script:scriptBlockP20Busy.ToString())
            }
            'Session' {
                $objBlock = $script:scriptBlockP20Session
                $arrArgument = @($objAction.Operation, $script:scriptBlockP20Busy.ToString(), $DelaySeconds)
            }
        }
        $hashtableAction = @{
            Action       = $objAction.Title
            ComputerName = $ComputerName
            ScriptBlock  = $objBlock
            ArgumentList = $arrArgument
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}
