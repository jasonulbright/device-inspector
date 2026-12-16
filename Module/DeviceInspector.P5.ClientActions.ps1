Set-StrictMode -Version Latest

# Client actions on one device. Dot-source this file in the module after
# DeviceInspectorActions.ps1, because it uses Invoke-ActionOnDevice from that file.
# Every action has a dry run: it reads the current state and lists the steps, and
# skips every call that changes state.

#region Remote script blocks

# Runs on the device. Triggers one machine schedule with SMS_Client.TriggerSchedule.
# The client actions and the maintenance actions both use it. With RequirePolicy a
# schedule that the client policy does not hold (for example software inventory when
# the site does not enable it) is reported before any change. The internal maintenance
# schedules are not in the client policy, so they run without that check. With
# FullReport the inventory status record is deleted first, so the client sends a full
# report.
$script:scriptBlockMachineSchedule = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ScheduleId,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $false)][bool]$FullReport = $false,
        [Parameter(Mandatory = $false)][bool]$RequirePolicy = $true
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary, [string[]]$arrDetail = @())
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($arrDetail) }
    }
    try {
        $objClient = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
    } catch {
        return & $scriptBlockResult $false 'The Configuration Manager client does not answer. The action log has the reason.' @('Client read: {0}' -f $_.Exception.Message)
    }
    if ($null -eq $objClient) {
        return & $scriptBlockResult $false 'The Configuration Manager client is not installed on the device.'
    }
    $listStep.Add(('Client version {0} answers.' -f [string]$objClient.ClientVersion))
    if ($RequirePolicy) {
        try {
            $arrSchedule = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_Scheduler_ScheduledMessage' -Filter ("ScheduledMessageID = '{0}'" -f $ScheduleId))
        } catch {
            return & $scriptBlockResult $false 'The schedules of the client policy cannot be read. The action log has the reason.' @('Schedule read: {0}' -f $_.Exception.Message)
        }
        if ($arrSchedule.Count -eq 0) {
            return & $scriptBlockResult $false ('The client policy has no {0} schedule, so nothing ran. The client settings of the site do not enable it for this device, or the client has not received policy.' -f $Title)
        }
    }
    $arrStatus = @()
    if ($FullReport) {
        try {
            $arrStatus = @(Get-CimInstance -Namespace 'root\ccm\invagt' -ClassName 'InventoryActionStatus' -Filter ("InventoryActionID = '{0}'" -f $ScheduleId))
        } catch {
            return & $scriptBlockResult $false 'The inventory status cannot be read. The action log has the reason.' @('Status read: {0}' -f $_.Exception.Message)
        }
        if ($arrStatus.Count -eq 0) {
            $listStep.Add('No inventory status record exists. The next cycle sends a full report.')
        }
    }
    if ($DryRun) {
        foreach ($objStatus in $arrStatus) {
            $listStep.Add(('Dry run: would delete the InventoryActionStatus record {0} in root\ccm\invagt.' -f $ScheduleId))
        }
        $listStep.Add(('Dry run: would trigger {0} {1}.' -f $Title, $ScheduleId))
        if (-not $RequirePolicy) {
            return & $scriptBlockResult $true 'Dry run: the client answers. Nothing changed.'
        }
        return & $scriptBlockResult $true 'Dry run: the client has the schedule. Nothing changed.'
    }
    foreach ($objStatus in $arrStatus) {
        try {
            Remove-CimInstance -InputObject $objStatus
        } catch {
            return & $scriptBlockResult $false 'The inventory status record cannot be deleted. The schedule was not triggered. The action log has the reason.' @('Delete of the status record: {0}' -f $_.Exception.Message)
        }
        $listStep.Add(('Deleted the InventoryActionStatus record {0}.' -f $ScheduleId))
    }
    try {
        $objReturn = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = $ScheduleId }
    } catch {
        if ($null -ne $_.Exception.PSObject.Properties['NativeErrorCode'] -and [string]$_.Exception.NativeErrorCode -eq 'NotFound') {
            return & $scriptBlockResult $false ('This client does not have the schedule of {0}. Nothing changed.' -f $Title) @('TriggerSchedule {0}: {1}' -f $ScheduleId, $_.Exception.Message)
        }
        $listStep.Add(('{0} failed.' -f $Title))
        return & $scriptBlockResult $false ('The client did not start {0}. The action log has the reason.' -f $Title) @('{0}: {1}' -f $Title, $_.Exception.Message)
    }
    if ($null -ne $objReturn -and $null -ne $objReturn.PSObject.Properties['ReturnValue'] -and $null -ne $objReturn.ReturnValue -and [int64]$objReturn.ReturnValue -ne 0) {
        $listStep.Add(('{0} failed: TriggerSchedule returned {1}.' -f $Title, $objReturn.ReturnValue))
        return & $scriptBlockResult $false ('The client did not start {0} (return value {1}).' -f $Title, $objReturn.ReturnValue)
    }
    $listStep.Add(('Triggered {0} {1}.' -f $Title, $ScheduleId))
    & $scriptBlockResult $true ('The client accepted the request for {0}. The client log shows the progress.' -f $Title)
}

# Runs on the device. Starts one user policy schedule for each signed-in user.
# SMS_Client.TriggerSchedule finds machine schedules only: it returns Not found
# for the user schedule IDs, also when the user calls it. So this block gives the
# schedule in the policy namespace of the user a one-minute trigger and no launch
# conditions, waits until the scheduler history of the user shows a new run, and writes
# both old values back. Without the change of the conditions, a schedule that needs an
# idle computer (user policy evaluation and cleanup) waits instead of running.
$script:scriptBlockUserSchedule = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ScheduleId,
        [Parameter(Mandatory = $true)][string]$Title,
        [Parameter(Mandatory = $false)][int]$WaitSeconds = 90
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strTemporary = 'SimpleInterval;Minutes=1;MaxRandomDelayMinutes=0'
    $strFilter = "ScheduledMessageID = '{0}'" -f $ScheduleId
    try {
        $arrSid = @(foreach ($objProcess in @(Get-CimInstance -ClassName 'Win32_Process' -Filter "Name = 'explorer.exe'")) {
                [string](Invoke-CimMethod -InputObject $objProcess -MethodName 'GetOwnerSid').Sid
            }) | Where-Object { $_ } | Sort-Object -Unique
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The signed-in users cannot be read. The action log has the reason.'; Steps = @($listStep); Detail = @('User read: {0}' -f $_.Exception.Message) }
    }
    $arrSid = @($arrSid)
    if ($arrSid.Count -eq 0) {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'No user is signed in to the device. A user policy action needs a signed-in user.'; Steps = @($listStep) }
    }
    $intDone = 0
    foreach ($strSid in $arrSid) {
        $strNamespace = 'root\ccm\Policy\{0}\ActualConfig' -f ($strSid -replace '-', '_')
        try {
            $objSchedule = @(Get-CimInstance -Namespace $strNamespace -ClassName 'CCM_Scheduler_ScheduledMessage' -Filter $strFilter) | Select-Object -First 1
        } catch {
            $objSchedule = $null
            $listDetail.Add(('{0}: {1}' -f $strSid, $_.Exception.Message))
        }
        if ($null -eq $objSchedule) {
            $listStep.Add(('User {0}: the client has no {1} schedule for this user.' -f $strSid, $Title))
            continue
        }
        $arrOld = [string[]]@($objSchedule.Triggers)
        $intOldCondition = [uint32]$objSchedule.LaunchConditions
        # The old values are saved on the device before the change. A later run puts them
        # back when a session ended before its own restore.
        $strRecord = 'HKLM:\SOFTWARE\DeviceInspector\Restore\UserSchedule_{0}_{1}' -f $strSid, $ScheduleId
        # A SYSTEM task puts the saved values back when this process stops before its
        # own restore, or when the device restarts.
        $objHash = [System.Security.Cryptography.SHA256]::Create()
        $byteHash = $objHash.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(('{0}|{1}' -f $strSid, $ScheduleId)))
        $objHash.Dispose()
        $strTask = 'DeviceInspector restore {0}' -f ([System.BitConverter]::ToString($byteHash) -replace '-', '').Substring(0, 32)
        if (($arrOld -join '|') -eq $strTemporary) {
            $objRecord = $null
            if (Test-Path -LiteralPath $strRecord) {
                $objRecord = Get-ItemProperty -LiteralPath $strRecord -ErrorAction SilentlyContinue
            }
            if ($null -eq $objRecord) {
                $listStep.Add(('User {0}: the schedule already has the temporary trigger and the device has no saved values. Nothing changed.' -f $strSid))
                continue
            }
            $datetimeSaved = [datetime]::MinValue
            if ([datetime]::TryParse([string]$objRecord.SavedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$datetimeSaved) -and ([datetime]::UtcNow - $datetimeSaved.ToUniversalTime()).TotalSeconds -lt ($WaitSeconds + 60)) {
                $listStep.Add(('User {0}: a run of this schedule is in progress. Nothing changed.' -f $strSid))
                continue
            }
            $arrOld = [string[]]@($objRecord.Triggers)
            $intOldCondition = [uint32]$objRecord.LaunchConditions
            if (-not $DryRun) {
                try {
                    Set-CimInstance -InputObject $objSchedule -Property @{ Triggers = $arrOld; LaunchConditions = $intOldCondition }
                    Remove-Item -LiteralPath $strRecord -Force
                    Unregister-ScheduledTask -TaskName $strTask -Confirm:$false -ErrorAction SilentlyContinue
                    $objSchedule = @(Get-CimInstance -Namespace $strNamespace -ClassName 'CCM_Scheduler_ScheduledMessage' -Filter $strFilter) | Select-Object -First 1
                } catch {
                    $listStep.Add(('User {0}: the saved trigger cannot be put back. Nothing ran.' -f $strSid))
                    $listDetail.Add(('{0}: restore of the saved values: {1}' -f $strSid, $_.Exception.Message))
                    continue
                }
                $listStep.Add(('User {0}: put back the trigger that an earlier run left changed.' -f $strSid))
            } else {
                $listStep.Add(('Dry run: would put back the saved trigger of user {0}.' -f $strSid))
            }
        }
        if ($DryRun) {
            $listStep.Add(('Dry run: would start {0} {1} for user {2}. Its trigger is {3}, launch conditions {4}; both come back after the run.' -f $Title, $ScheduleId, $strSid, ($arrOld -join ' | '), $intOldCondition))
            $intDone++
            continue
        }
        $scriptBlockLastRun = {
            $objHistory = @(Get-CimInstance -Namespace 'root\ccm\scheduler' -ClassName 'CCM_Scheduler_History' -Filter ("ScheduleID = '{0}' AND UserSID = '{1}'" -f $ScheduleId, $strSid)) | Select-Object -First 1
            if ($null -eq $objHistory) { return '' }
            [string]$objHistory.LastTriggerTime
        }
        $boolRan = $false
        try {
            $strBefore = [string](& $scriptBlockLastRun)
            $null = New-Item -Path $strRecord -Force
            $null = New-ItemProperty -LiteralPath $strRecord -Name 'Triggers' -Value $arrOld -PropertyType MultiString -Force
            $null = New-ItemProperty -LiteralPath $strRecord -Name 'LaunchConditions' -Value ([int]$intOldCondition) -PropertyType DWord -Force
            $null = New-ItemProperty -LiteralPath $strRecord -Name 'SavedAt' -Value ([datetime]::UtcNow.ToString('o')) -PropertyType String -Force
            $strRestore = @'
$ErrorActionPreference = 'Stop'
if (Test-Path -LiteralPath '__RECORD__') {
    $objRecord = Get-ItemProperty -LiteralPath '__RECORD__'
    $objNow = @(Get-CimInstance -Namespace '__NAMESPACE__' -ClassName 'CCM_Scheduler_ScheduledMessage' -Filter "__FILTER__") | Select-Object -First 1
    # A schedule without the temporary trigger came from the site or a restore. It stays.
    if ($null -ne $objNow -and (@($objNow.Triggers) -join '|') -eq '__TEMPORARY__') {
        Set-CimInstance -InputObject $objNow -Property @{ Triggers = [string[]]@($objRecord.Triggers); LaunchConditions = [uint32]$objRecord.LaunchConditions }
    }
    Remove-Item -LiteralPath '__RECORD__' -Force
}
Unregister-ScheduledTask -TaskName '__TASK__' -Confirm:$false -ErrorAction SilentlyContinue
'@
            $strRestore = $strRestore.Replace('__RECORD__', $strRecord).Replace('__NAMESPACE__', $strNamespace).Replace('__FILTER__', $strFilter).Replace('__TEMPORARY__', $strTemporary).Replace('__TASK__', $strTask)
            try {
                $strEncoded = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($strRestore))
                $objAction = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand {0}' -f $strEncoded)
                $intDelay = [Math]::Max(600, $WaitSeconds + 120)
                $arrTrigger = @((New-ScheduledTaskTrigger -AtStartup), (New-ScheduledTaskTrigger -Once -At (Get-Date).AddSeconds($intDelay)))
                $objPrincipal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
                $objSetting = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
                $null = Register-ScheduledTask -TaskName $strTask -Action $objAction -Trigger $arrTrigger -Principal $objPrincipal -Settings $objSetting -Force
            } catch {
                # Without the task the schedule stays as it is.
                Remove-Item -LiteralPath $strRecord -Force
                throw
            }
            Set-CimInstance -InputObject $objSchedule -Property @{ Triggers = [string[]]@($strTemporary); LaunchConditions = [uint32]0 }
            try {
                $objClock = [System.Diagnostics.Stopwatch]::StartNew()
                do {
                    Start-Sleep -Seconds 3
                    $boolRan = ([string](& $scriptBlockLastRun) -ne $strBefore)
                } while (-not $boolRan -and $objClock.Elapsed.TotalSeconds -lt $WaitSeconds)
            } finally {
                try {
                    $objNow = @(Get-CimInstance -Namespace $strNamespace -ClassName 'CCM_Scheduler_ScheduledMessage' -Filter $strFilter) | Select-Object -First 1
                    Set-CimInstance -InputObject $objNow -Property @{ Triggers = $arrOld; LaunchConditions = $intOldCondition }
                    Remove-Item -LiteralPath $strRecord -Force
                    Unregister-ScheduledTask -TaskName $strTask -Confirm:$false -ErrorAction SilentlyContinue
                } catch {
                    $boolRan = $false
                    $listStep.Add(('User {0}: the schedule was NOT restored. Trigger was: {1}. Launch conditions were: {2}.' -f $strSid, ($arrOld -join ' | '), $intOldCondition))
                    $listDetail.Add(('{0}: restore: {1}' -f $strSid, $_.Exception.Message))
                }
            }
        } catch {
            $listDetail.Add(('{0}: {1}' -f $strSid, $_.Exception.Message))
        }
        if ($boolRan) {
            $intDone++
            $listStep.Add(('Started {0} {1} for user {2}.' -f $Title, $ScheduleId, $strSid))
        } else {
            $listStep.Add(('User {0}: the run of {1} is not confirmed.' -f $strSid, $Title))
        }
    }
    $boolSucceeded = ($intDone -eq $arrSid.Count)
    $strSummary = '{0} ran for {1} of {2} signed-in users.' -f $Title, $intDone, $arrSid.Count
    if ($DryRun) {
        $strSummary = 'Dry run: {0} of {1} signed-in users have the schedule. Nothing changed.' -f $intDone, $arrSid.Count
    }
    [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
}

# Runs on the device. SMS_Client.ResetPolicy with flag 1 purges the existing policy.
$script:scriptBlockPolicyReset = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$BusyText = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $strBusy = if ($BusyText) { [string](& ([scriptblock]::Create($BusyText))) } else { '' }
        if ($strBusy) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy); Steps = @($listStep) }
        }
        $objClient = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
        if ($null -eq $objClient) {
            return [pscustomobject]@{ Succeeded = $false; Summary = 'The Configuration Manager client is not installed on the device.'; Steps = @($listStep) }
        }
        $listStep.Add(('Client version {0} answers.' -f [string]$objClient.ClientVersion))
        if ($DryRun) {
            $listStep.Add('Dry run: would call SMS_Client.ResetPolicy with flag 1 (purge all local policy).')
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the client answers. Nothing changed.'; Steps = @($listStep) }
        }
        $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'ResetPolicy' -Arguments @{ uFlags = [uint32]1 }
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The policy reset failed. The action log has the reason.'; Steps = @($listStep); Detail = @('ResetPolicy: {0}' -f $_.Exception.Message) }
    }
    $listStep.Add('Called SMS_Client.ResetPolicy with flag 1.')
    [pscustomobject]@{ Succeeded = $true; Summary = 'The client purged its local policy. Request machine policy to get it again.'; Steps = @($listStep) }
}

# Runs on the device. Computer policy only: the user part of gpupdate would refresh
# the policy of the account that opened the remote session, not of the signed-in user.
# The answer N refuses any offer of gpupdate to sign out or restart.
$script:scriptBlockGroupPolicyUpdate = {
    param ([Parameter(Mandatory = $true)][bool]$DryRun)

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    if ($DryRun) {
        $listStep.Add('Dry run: would run gpupdate.exe /target:computer /force /wait:300.')
        return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the device answers. Nothing changed.'; Steps = @($listStep) }
    }
    try {
        $ErrorActionPreference = 'Continue'
        $arrOutput = @('N', 'N' | gpupdate.exe /target:computer /force /wait:300 2>&1)
        $intCode = $LASTEXITCODE
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'gpupdate did not run. The action log has the reason.'; Steps = @($listStep); Detail = @('gpupdate: {0}' -f $_.Exception.Message) }
    }
    foreach ($objLine in $arrOutput) {
        $strLine = ([string]$objLine).Trim()
        if ($strLine) { $listStep.Add($strLine) }
    }
    $strSummary = 'gpupdate refreshed the computer policy (exit code 0). The lines above show its report.'
    if ($intCode -ne 0) {
        $strSummary = 'gpupdate failed with exit code {0}.' -f $intCode
    }
    [pscustomobject]@{ Succeeded = ($intCode -eq 0); Summary = $strSummary; Steps = @($listStep) }
}

# Runs on the device. Reports the pending restart state and the signed-in users, then
# asks Windows for a forced restart after the delay. shutdown.exe /a stops it in time.
$script:scriptBlockDeviceRestart = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $false)][int]$DelaySeconds = 60,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$BusyText = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $strBusy = if ($BusyText) { [string](& ([scriptblock]::Create($BusyText)) $listStep) } else { '' }
    } catch {
        $strBusy = 'it is not known whether an installation runs'
    }
    if ($strBusy) {
        return [pscustomobject]@{ Succeeded = $false; Summary = ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy); Steps = @($listStep) }
    }
    try {
        $objPending = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUtilities' -MethodName 'DetermineIfRebootPending'
        $listStep.Add(('Restart pending for the client: {0}.' -f [bool]($objPending.RebootPending -or $objPending.IsHardRebootPending)))
    } catch {
        $listStep.Add('The pending restart state of the client cannot be read.')
    }
    try {
        $arrUser = @(foreach ($objProcess in @(Get-CimInstance -ClassName 'Win32_Process' -Filter "Name = 'explorer.exe'")) {
                $objOwner = Invoke-CimMethod -InputObject $objProcess -MethodName 'GetOwner'
                '{0}\{1}' -f $objOwner.Domain, $objOwner.User
            }) | Sort-Object -Unique
        $arrUser = @($arrUser)
        if ($arrUser.Count -eq 0) {
            $listStep.Add('No user is signed in.')
        } else {
            $listStep.Add(('Signed-in users, who lose unsaved work: {0}.' -f ($arrUser -join ', ')))
        }
    } catch {
        $listStep.Add('The signed-in users cannot be read.')
    }
    if ($DryRun) {
        $listStep.Add(('Dry run: would run shutdown.exe /r /f /t {0}.' -f $DelaySeconds))
        return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the device answers. Nothing changed.'; Steps = @($listStep) }
    }
    try {
        $objProcess = Start-Process -FilePath 'shutdown.exe' -ArgumentList ('/r /f /t {0} /d p:0:0 /c "Restart requested by an administrator."' -f $DelaySeconds) -Wait -PassThru -WindowStyle Hidden
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The restart request failed. The action log has the reason.'; Steps = @($listStep); Detail = @('shutdown: {0}' -f $_.Exception.Message) }
    }
    if ($objProcess.ExitCode -ne 0) {
        return [pscustomobject]@{ Succeeded = $false; Summary = ('shutdown.exe failed with exit code {0}. The device does not restart from this request.' -f $objProcess.ExitCode); Steps = @($listStep) }
    }
    $listStep.Add(('Windows accepted the restart request. Delay: {0} seconds.' -f $DelaySeconds))
    [pscustomobject]@{ Succeeded = $true; Summary = ('The device restarts in {0} seconds.' -f $DelaySeconds); Steps = @($listStep) }
}

# Runs on the device. Starts ccmrepair.exe of the installed client through
# Win32_Process.Create, so the repair continues after the remote session closes.
$script:scriptBlockClientRepair = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$BusyText = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $strBusy = if ($BusyText) { [string](& ([scriptblock]::Create($BusyText)) $listStep) } else { '' }
        if ($strBusy) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy); Steps = @($listStep) }
        }
        $strFolder = [string](Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\SMS\Client\Configuration\Client Properties' -Name 'Local SMS Path' -ErrorAction SilentlyContinue).'Local SMS Path'
        if (-not $strFolder) {
            $strFolder = Join-Path -Path $env:windir -ChildPath 'CCM'
        }
        $strPath = Join-Path -Path $strFolder -ChildPath 'ccmrepair.exe'
        if (-not (Test-Path -LiteralPath $strPath -PathType Leaf)) {
            return [pscustomobject]@{ Succeeded = $false; Summary = ('{0} is not on the device. Nothing ran.' -f $strPath); Steps = @($listStep) }
        }
        $listStep.Add(('Found {0}.' -f $strPath))
        if ($DryRun) {
            $listStep.Add(('Dry run: would start {0}.' -f $strPath))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the repair program is on the device. Nothing changed.'; Steps = @($listStep) }
        }
        $objReturn = Invoke-CimMethod -ClassName 'Win32_Process' -MethodName 'Create' -Arguments @{ CommandLine = ('"{0}"' -f $strPath) }
    } catch {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The client repair did not start. The action log has the reason.'; Steps = @($listStep); Detail = @('ccmrepair: {0}' -f $_.Exception.Message) }
    }
    if ([int64]$objReturn.ReturnValue -ne 0) {
        return [pscustomobject]@{ Succeeded = $false; Summary = ('The client repair did not start (return value {0}).' -f $objReturn.ReturnValue); Steps = @($listStep) }
    }
    $listStep.Add(('Started the client repair, process {0}.' -f $objReturn.ProcessId))
    [pscustomobject]@{ Succeeded = $true; Summary = 'The client repair started. It runs after this action ends. CcmRepair.log shows the progress and the result.'; Steps = @($listStep) }
}

#endregion Remote script blocks

#region Public functions

function Get-DeviceInspectorClientAction {
    # .SYNOPSIS
    # Returns the list of client actions of Invoke-DeviceInspectorClientAction.
    #
    # .DESCRIPTION
    # Each entry holds the name, the title, the kind, the schedule ID (empty when the
    # action is not a schedule), a warning for the confirmation text (empty when the
    # action needs no special warning) and the client logs that show the progress.
    # Policy update (request and evaluate) and full hardware inventory have their own
    # functions and are not in this list.
    #
    # .PARAMETER Name
    # Optional. Return this entry only.
    #
    # .EXAMPLE
    # Get-DeviceInspectorClientAction -Name UpdateScan
    #
    # # Title 'Software Updates Scan', LogName ScanAgent.log.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Name, Title, Kind, ScheduleId, Warning, LogName.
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
        $arrRow = @(
            @('RequestMachinePolicy', 'Machine Policy Request', 'Schedule', '021', '', 'PolicyAgent.log'),
            @('EvaluateMachinePolicy', 'Machine Policy Evaluation', 'Schedule', '022', 'Applies policy. A required deployment can start.', 'PolicyEvaluator.log'),
            @('MachinePolicyCleanup', 'Machine Policy Agent Cleanup', 'Schedule', '040', '', 'PolicyAgent.log'),
            @('ValidateMachinePolicy', 'Machine Policy Validation', 'Schedule', '042', '', 'PolicyAgent.log'),
            @('RequestUserPolicy', 'User Policy Request', 'UserSchedule', '026', '', 'PolicyAgent.log'),
            @('EvaluateUserPolicy', 'User Policy Evaluation', 'UserSchedule', '027', 'Applies user policy. A required deployment can start.', 'PolicyEvaluator.log'),
            @('UserPolicyCleanup', 'User Policy Agent Cleanup', 'UserSchedule', '041', '', 'PolicyAgent.log'),
            @('ValidateUserPolicy', 'User Policy Validation', 'UserSchedule', '043', '', 'PolicyAgent.log'),
            @('ApplicationEvaluation', 'Application Deployment Evaluation', 'Schedule', '121', 'Can start installs.', 'AppIntentEval.log;execmgr.log'),
            @('UpdateScan', 'Software Updates Scan', 'Schedule', '113', '', 'ScanAgent.log'),
            @('UpdateEvaluation', 'Software Updates Deployment Evaluation', 'Schedule', '108', 'Can start update installation.', 'UpdatesDeployment.log'),
            @('HardwareInventory', 'Hardware Inventory', 'Schedule', '001', '', 'InventoryAgent.log'),
            @('SoftwareInventory', 'Software Inventory', 'Schedule', '002', '', 'InventoryAgent.log'),
            @('FullSoftwareInventory', 'Full Software Inventory', 'FullInventory', '002', 'Resets the software inventory state. The client sends a full report.', 'InventoryAgent.log'),
            @('DiscoveryData', 'Discovery Data Record (Heartbeat)', 'Schedule', '003', '', 'InventoryAgent.log'),
            @('FileCollection', 'File Collection', 'Schedule', '010', 'Uploads files to the site.', 'InventoryAgent.log'),
            @('IdmifCollection', 'IDMIF Collection', 'Schedule', '011', '', 'InventoryAgent.log'),
            @('ResetPolicy', 'Policy Reset', 'PolicyReset', '', 'Deletes all local policy. The client can run deployed programs again.', 'PolicyAgent.log'),
            @('RestartClientService', 'SMS Agent Host Restart', 'ServiceRestart', '', 'Stops client work that is in progress.', 'CcmExec.log'),
            @('GroupPolicyUpdate', 'Group Policy Update (Computer)', 'GroupPolicy', '', '', ''),
            @('RestartDevice', 'Device Restart', 'Restart', '', 'Forced restart. Signed-in users lose unsaved work.', ''),
            @('RepairClient', 'Client Repair', 'Repair', '', 'Repairs the Configuration Manager client. The client is not available during the repair.', 'CcmRepair.log')
        )
        foreach ($arrValue in $arrRow) {
            if ($Name -and $arrValue[0] -ne $Name) {
                continue
            }
            $strScheduleId = ''
            if ($arrValue[3]) {
                $strScheduleId = '{{00000000-0000-0000-0000-000000000{0}}}' -f $arrValue[3]
            }
            [pscustomobject]@{
                Name       = $arrValue[0]
                Title      = $arrValue[1]
                Kind       = $arrValue[2]
                ScheduleId = $strScheduleId
                Warning    = $arrValue[4]
                LogName    = [string[]]@($arrValue[5] -split ';' | Where-Object { $_ })
            }
        }
    }
}

function Invoke-DeviceInspectorClientAction {
    # .SYNOPSIS
    # Runs one client action on a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM. Get-DeviceInspectorClientAction lists the names.
    # User policy actions run for each signed-in user. With DryRun the function reads
    # the state and lists the steps, and changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The name of the action.
    #
    # .PARAMETER DryRun
    # Read the state and list the steps only.
    #
    # .PARAMETER DelaySeconds
    # For RestartDevice only: the seconds before the restart. The default is 60.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorClientAction -ComputerName 'WS01' -Name UpdateScan -DryRun
    #
    # # Lists the schedule. Nothing changes.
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
        [ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [ValidateSet('RequestMachinePolicy', 'EvaluateMachinePolicy', 'MachinePolicyCleanup', 'ValidateMachinePolicy',
            'RequestUserPolicy', 'EvaluateUserPolicy', 'UserPolicyCleanup', 'ValidateUserPolicy', 'ApplicationEvaluation',
            'UpdateScan', 'UpdateEvaluation', 'HardwareInventory', 'SoftwareInventory', 'FullSoftwareInventory',
            'DiscoveryData', 'FileCollection', 'IdmifCollection', 'ResetPolicy', 'RestartClientService',
            'GroupPolicyUpdate', 'RestartDevice', 'RepairClient')]
        [string]$Name,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 3600)]
        [int]$DelaySeconds = 60,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objAction = Get-DeviceInspectorClientAction -Name $Name
        $arrArgument = @()
        switch ($objAction.Kind) {
            'Schedule' {
                $objBlock = $script:scriptBlockMachineSchedule
                $arrArgument = @($objAction.ScheduleId, $objAction.Title)
            }
            'FullInventory' {
                $objBlock = $script:scriptBlockMachineSchedule
                $arrArgument = @($objAction.ScheduleId, $objAction.Title, $true)
            }
            'UserSchedule' {
                $objBlock = $script:scriptBlockUserSchedule
                $arrArgument = @($objAction.ScheduleId, $objAction.Title)
            }
            'PolicyReset' {
                $objBlock = $script:scriptBlockPolicyReset
                $arrArgument = @($script:scriptBlockP20Busy.ToString())
            }
            'ServiceRestart' {
                # The restart of the services file, so the two ways to restart CcmExec do the same.
                $objBlock = $script:scriptBlockServiceAction
                $arrArgument = @('Restart', [string[]]@('CcmExec'), $true, 60, $script:scriptBlockP20Busy.ToString())
            }
            'GroupPolicy' { $objBlock = $script:scriptBlockGroupPolicyUpdate }
            'Restart' {
                $objBlock = $script:scriptBlockDeviceRestart
                $arrArgument = @($DelaySeconds, $script:scriptBlockP20Busy.ToString())
            }
            'Repair' {
                $objBlock = $script:scriptBlockClientRepair
                $arrArgument = @($script:scriptBlockP20Busy.ToString())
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

function Get-DeviceInspectorClientActionHistory {
    # .SYNOPSIS
    # Returns the last action runs of a device from the action log.
    #
    # .DESCRIPTION
    # Reads the action log that Write-DeviceInspectorActionLog writes. One run is one
    # entry: the result line of an action ID replaces its STARTED line. The newest run
    # comes first. A missing log file gives no output.
    #
    # .PARAMETER Path
    # The action log file.
    #
    # .PARAMETER ComputerName
    # Optional. Only the runs on this device name (not case sensitive).
    #
    # .PARAMETER Count
    # The largest number of runs to return. The default is 20.
    #
    # .EXAMPLE
    # Get-DeviceInspectorClientActionHistory -Path $strLog -ComputerName 'WS01'
    #
    # # The last 20 runs on WS01, with Outcome, Summary and Detail.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: StartedAt, ActionId, Account, ComputerName, Action,
    # Mode, Outcome, Summary, Detail.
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
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 1000)]
        [int]$Count = 20
    )

    process {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
            return
        }
        $listRun = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $hashtableIndex = @{}
        $objRun = $null
        foreach ($strLine in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
            if ($strLine.StartsWith('    ')) {
                if ($null -ne $objRun) {
                    $objRun.Detail = @($objRun.Detail) + $strLine.Substring(4)
                }
                continue
            }
            $arrField = $strLine -split ' \| ', 8
            $objRun = $null
            if ($arrField.Count -ne 8 -or ($ComputerName -and $arrField[3] -ne $ComputerName)) {
                continue
            }
            $objRun = [pscustomobject]@{
                StartedAt    = $arrField[0]
                ActionId     = $arrField[1]
                Account      = $arrField[2]
                ComputerName = $arrField[3]
                Action       = $arrField[4]
                Mode         = $arrField[5]
                Outcome      = $arrField[6]
                Summary      = $arrField[7]
                Detail       = @()
            }
            $strId = $arrField[1]
            if ($strId -ne '-' -and $hashtableIndex.ContainsKey($strId)) {
                $listRun[$hashtableIndex[$strId]] = $objRun
                continue
            }
            if ($strId -ne '-') {
                $hashtableIndex[$strId] = $listRun.Count
            }
            $listRun.Add($objRun)
        }
        $intLast = [Math]::Max(0, $listRun.Count - $Count)
        for ($intIndex = $listRun.Count - 1; $intIndex -ge $intLast; $intIndex--) {
            $listRun[$intIndex]
        }
    }
}

#endregion Public functions
