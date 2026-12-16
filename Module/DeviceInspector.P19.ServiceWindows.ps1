Set-StrictMode -Version Latest

# Maintenance windows (service windows) of one device. The module dot-sources this file
# after DeviceInspectorActions.ps1, so its functions use the module helpers.
# The script blocks named scriptBlockRead* only read the device; a test parses them and
# rejects every call that changes state. The script blocks named scriptBlockChange*
# change the device. Each of them takes the dry run as a mandatory first argument.
#
# A local window is a CCM_ServiceWindow instance with PolicySource LOCAL in
# root\ccm\Policy\Machine\RequestedConfig. The client copies it to ActualConfig on its
# own, with no policy trigger. Only local windows are changed; windows of the site are
# never touched. A delete saves the whole instance in the registry of the device before
# it removes it, so it can be put back after a dropped connection or a restart.

# Below HKLM, 64-bit view. No function takes it from a caller.
$script:strServiceWindowBackupKey = 'SOFTWARE\DeviceInspector\ServiceWindowBackup'

$script:hashtableServiceWindowType = @{
    1 = 'All deployments'
    2 = 'Programs'
    3 = 'Restart required'
    4 = 'Software updates'
    5 = 'Task sequences'
    6 = 'Non-working hours'
}

$script:hashtableServiceWindowTypeName = @{
    AllPrograms     = 1
    Program         = 2
    RebootRequired  = 3
    SoftwareUpdate  = 4
    TaskSequence    = 5
    NonWorkingHours = 6
}

#region Remote script blocks that read

# Runs on the device. ActualConfig holds the windows in effect; RequestedConfig holds the
# source of each window.
$script:scriptBlockReadServiceWindow = {
    $ErrorActionPreference = 'Stop'
    $listActual = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listRequested = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        foreach ($objWindow in @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_ServiceWindow')) {
            $listActual.Add([pscustomobject]@{ ServiceWindowId = [string]$objWindow.ServiceWindowID; Type = [int]$objWindow.ServiceWindowType; Schedules = [string]$objWindow.Schedules })
        }
    } catch {
        $listProblem.Add('The maintenance windows in effect cannot be read. The log file has the reason.')
        $listDetail.Add(('ActualConfig: {0}' -f $_.Exception.Message))
    }
    try {
        foreach ($objWindow in @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\RequestedConfig' -ClassName 'CCM_ServiceWindow')) {
            $listRequested.Add([pscustomobject]@{ ServiceWindowId = [string]$objWindow.ServiceWindowID; Type = [int]$objWindow.ServiceWindowType; Schedules = [string]$objWindow.Schedules; PolicySource = [string]$objWindow.PolicySource })
        }
    } catch {
        $listProblem.Add('The source of the maintenance windows cannot be read. The log file has the reason.')
        $listDetail.Add(('RequestedConfig: {0}' -f $_.Exception.Message))
    }
    [pscustomobject]@{ Actual = @($listActual); Requested = @($listRequested); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

# Runs on the device. Lists the saved copies of deleted local windows.
$script:scriptBlockReadServiceWindowBackup = {
    param ([Parameter(Mandatory = $true)][string]$BackupKey)

    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $objBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        $objRoot = $objBase.OpenSubKey($BackupKey, $false)
        if ($null -ne $objRoot) {
            foreach ($strId in $objRoot.GetSubKeyNames()) {
                $objCopy = $objRoot.OpenSubKey($strId, $false)
                $listItem.Add([pscustomobject]@{
                        BackupId        = $strId
                        ServiceWindowId = [string]$objCopy.GetValue('ServiceWindowID', '')
                        Type            = [int]$objCopy.GetValue('ServiceWindowType', 0)
                        Schedules       = [string]$objCopy.GetValue('Schedules', '')
                        SavedAt         = [string]$objCopy.GetValue('SavedAt', '')
                        Complete        = ([int]$objCopy.GetValue('Complete', 0) -eq 1)
                    })
                $objCopy.Dispose()
            }
            $objRoot.Dispose()
        }
        $objBase.Dispose()
    } catch {
        $listProblem.Add('The saved copies cannot be read. The log file has the reason.')
        $listDetail.Add(('Backup key: {0}' -f $_.Exception.Message))
    }
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    # The clock of the device, to tell if a window is open now.
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail); DeviceNow = [datetime]::Now.ToString('yyyy-MM-ddTHH:mm:ss', $objCulture); DeviceUtcNow = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss', $objCulture) }
}

#endregion Remote script blocks that read

#region Remote script blocks that change

# Runs on the device. Creates one local one-time window.
$script:scriptBlockChangeServiceWindowCreate = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ServiceWindowId,
        [Parameter(Mandatory = $true)][int]$Type,
        [Parameter(Mandatory = $true)][string]$Schedules,
        # Device local time, yyyy-MM-ddTHH:mm.
        [Parameter(Mandatory = $true)][string]$Start,
        [Parameter(Mandatory = $true)][string]$End
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $datetimeStart = [datetime]::ParseExact($Start, 'yyyy-MM-ddTHH:mm', $objCulture)
    $datetimeEnd = [datetime]::ParseExact($End, 'yyyy-MM-ddTHH:mm', $objCulture)
    $datetimeNow = Get-Date
    if ($datetimeEnd -le $datetimeNow) {
        return & $scriptBlockResult $false 'The window ends before the current time of the device. Nothing changed.'
    }
    try {
        $arrWindow = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_ServiceWindow')
    } catch {
        $listDetail.Add(('Window read: {0}' -f $_.Exception.Message))
        return & $scriptBlockResult $false 'The maintenance windows of the client cannot be read. Nothing changed. The action log has the reason.'
    }
    if ($Type -ne 6) {
        if (@($arrWindow | Where-Object { [int]$_.ServiceWindowType -ne 6 }).Count -eq 0) {
            $listStep.Add('The device has no other maintenance window. While this window exists, deployments that obey maintenance windows run only inside it.')
        }
        if ($datetimeStart -le $datetimeNow) {
            $listStep.Add('The window is open now. A required deployment can install, and a waiting restart can happen.')
        }
        try {
            $objReboot = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ClientUtilities' -MethodName 'DetermineIfRebootPending'
            if ([bool]$objReboot.RebootPending -or [bool]$objReboot.IsHardRebootPending) {
                $listStep.Add('A restart is pending on the device. The client can restart it inside this window.')
            }
        } catch {
            $listDetail.Add(('Restart state: {0}' -f $_.Exception.Message))
            $listStep.Add('The restart state of the device cannot be read.')
        }
    }
    $listStep.Add(('Window {0}: type {1}, {2} to {3}, device time, schedule {4}.' -f $ServiceWindowId, $Type, $Start, $End, $Schedules))
    if ($DryRun) {
        $listStep.Add('Dry run: would create the local window in RequestedConfig.')
        return & $scriptBlockResult $true 'Dry run: the window can be created. Nothing changed.'
    }
    try {
        $hashtableProperty = @{
            PolicyID          = $ServiceWindowId
            PolicyInstanceID  = $ServiceWindowId
            PolicyRuleID      = 'NONE'
            PolicySource      = 'LOCAL'
            PolicyVersion     = '1.0'
            ServiceWindowID   = $ServiceWindowId
            ServiceWindowType = [uint32]$Type
            Schedules         = $Schedules
        }
        $null = New-CimInstance -Namespace 'root\ccm\Policy\Machine\RequestedConfig' -ClassName 'CCM_ServiceWindow' -Property $hashtableProperty
    } catch {
        $listDetail.Add(('Create: {0}' -f $_.Exception.Message))
        return & $scriptBlockResult $false 'The window cannot be created. The action log has the reason.'
    }
    $listStep.Add('Created the local window in RequestedConfig.')
    $boolEffective = $false
    for ($intTry = 0; $intTry -lt 30 -and -not $boolEffective; $intTry++) {
        try {
            $boolEffective = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_ServiceWindow' | Where-Object { [string]$_.ServiceWindowID -eq $ServiceWindowId }).Count -gt 0
        } catch {
            $listDetail.Add(('Check after the create: {0}' -f $_.Exception.Message))
        }
        if (-not $boolEffective) { Start-Sleep -Seconds 2 }
    }
    if ($boolEffective) {
        $listStep.Add('The client uses the window now (ActualConfig).')
        return & $scriptBlockResult $true ('Created the local maintenance window {0}.' -f $ServiceWindowId)
    }
    $listStep.Add('The window is not in ActualConfig yet. A machine policy evaluation copies it.')
    & $scriptBlockResult $true ('Created the local maintenance window {0}. The client did not copy it yet.' -f $ServiceWindowId)
}

# Runs on the device. Saves and deletes local windows. With AllLocal it takes every local
# window except non-working hours, which the user sets in Software Center.
$script:scriptBlockChangeServiceWindowDelete = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$ServiceWindowId,
        [Parameter(Mandatory = $true)][bool]$AllLocal,
        [Parameter(Mandatory = $true)][string]$BackupKey
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }
    try {
        $arrAll = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\RequestedConfig' -ClassName 'CCM_ServiceWindow')
    } catch {
        $listDetail.Add(('Window read: {0}' -f $_.Exception.Message))
        return & $scriptBlockResult $false 'The maintenance windows of the client cannot be read. Nothing changed. The action log has the reason.'
    }
    $listTarget = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $intRefused = 0
    if ($AllLocal) {
        foreach ($objWindow in @($arrAll | Where-Object { [string]$_.PolicySource -eq 'LOCAL' -and [int]$_.ServiceWindowType -ne 6 })) { $listTarget.Add($objWindow) }
    } else {
        foreach ($strId in $ServiceWindowId) {
            $arrMatch = @($arrAll | Where-Object { [string]$_.ServiceWindowID -eq $strId })
            $arrLocal = @($arrMatch | Where-Object { [string]$_.PolicySource -eq 'LOCAL' })
            if ($arrMatch.Count -eq 0) {
                $intRefused++
                $listStep.Add(('{0}: the window is not on the device. Nothing changed for it.' -f $strId))
            } elseif ($arrLocal.Count -ne $arrMatch.Count) {
                $intRefused++
                $listStep.Add(('{0}: a window of the site, not a local window. Nothing changed for it.' -f $strId))
            } else {
                foreach ($objWindow in $arrLocal) { $listTarget.Add($objWindow) }
            }
        }
    }
    if ($listTarget.Count -eq 0) {
        return & $scriptBlockResult ($AllLocal -and $intRefused -eq 0) 'No local maintenance window to delete. Nothing changed.'
    }
    $intDone = 0
    $listDeleted = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($objWindow in $listTarget) {
        $strId = [string]$objWindow.ServiceWindowID
        $listStep.Add(('{0}: type {1}, schedule {2}.' -f $strId, [int]$objWindow.ServiceWindowType, [string]$objWindow.Schedules))
        if ($DryRun) {
            $listStep.Add(('Dry run: would save a copy and delete {0}.' -f $strId))
            $intDone++
            continue
        }
        $strBackupId = [guid]::NewGuid().ToString()
        $boolDeleteStarted = $false
        try {
            $objBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
            $objCopy = $objBase.CreateSubKey(('{0}\{1}' -f $BackupKey, $strBackupId))
            foreach ($strName in 'PolicyID', 'PolicyInstanceID', 'PolicyRuleID', 'PolicySource', 'PolicyVersion', 'ServiceWindowID', 'Schedules') {
                $objCopy.SetValue($strName, [string]$objWindow.$strName)
                if ([string]$objCopy.GetValue($strName) -cne [string]$objWindow.$strName) { throw 'The saved copy differs from the window.' }
            }
            $objCopy.SetValue('ServiceWindowType', [int]$objWindow.ServiceWindowType, [Microsoft.Win32.RegistryValueKind]::DWord)
            if ($null -ne $objWindow.PolicyPrecedence) {
                $objCopy.SetValue('PolicyPrecedence', [int]$objWindow.PolicyPrecedence, [Microsoft.Win32.RegistryValueKind]::DWord)
            }
            if ($null -ne $objWindow.LastUpdateTime) {
                $objCopy.SetValue('LastUpdateTime', [long]$objWindow.LastUpdateTime, [Microsoft.Win32.RegistryValueKind]::QWord)
            }
            $objCopy.SetValue('SavedAt', [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture))
            # A restore uses only a copy with this mark.
            $objCopy.SetValue('Complete', 1, [Microsoft.Win32.RegistryValueKind]::DWord)
            $objCopy.Flush()
            $objCopy.Dispose()
            $objBase.Dispose()
            $listStep.Add(('Saved a copy, backup ID {0}.' -f $strBackupId))
            $boolDeleteStarted = $true
            Remove-CimInstance -InputObject $objWindow
            $listStep.Add(('Deleted {0}.' -f $strId))
            $listDeleted.Add($strId)
            $intDone++
        } catch {
            $listDetail.Add(('{0}: {1}' -f $strId, $_.Exception.Message))
            if ($boolDeleteStarted) {
                $listStep.Add(('{0}: the delete failed. The saved copy {1} remains.' -f $strId, $strBackupId))
            } else {
                $listStep.Add(('{0}: not deleted, the copy could not be saved.' -f $strId))
            }
        }
    }
    # Without a window that holds them, installs and restarts wait for nothing.
    $arrGoneId = @($listDeleted)
    if ($DryRun) { $arrGoneId = @($listTarget | ForEach-Object { [string]$_.ServiceWindowID }) }
    $boolHeld = @($listTarget | Where-Object { [int]$_.ServiceWindowType -ne 6 -and $arrGoneId -contains [string]$_.ServiceWindowID }).Count -gt 0
    if ($boolHeld -and @($arrAll | Where-Object { [int]$_.ServiceWindowType -ne 6 -and $arrGoneId -notcontains [string]$_.ServiceWindowID }).Count -eq 0) {
        $listStep.Add('No maintenance window remains on the device. Required installs and restarts can run at any time, also at once.')
    }
    if ($DryRun) {
        return & $scriptBlockResult ($intRefused -eq 0) ('Dry run: {0} local windows can be deleted. Nothing changed.' -f $intDone)
    }
    $boolGone = $listDeleted.Count -eq 0
    for ($intTry = 0; $intTry -lt 30 -and -not $boolGone; $intTry++) {
        try {
            $boolGone = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_ServiceWindow' | Where-Object { $listDeleted -contains [string]$_.ServiceWindowID }).Count -eq 0
        } catch {
            $listDetail.Add(('Check after the delete: {0}' -f $_.Exception.Message))
        }
        if (-not $boolGone) { Start-Sleep -Seconds 2 }
    }
    if (-not $boolGone) {
        $listStep.Add('ActualConfig still holds a deleted window. A machine policy evaluation removes it.')
    }
    & $scriptBlockResult ($intDone -eq $listTarget.Count -and $intRefused -eq 0) ('Deleted {0} of {1} local windows. A restore with the backup ID puts a window back.' -f $intDone, $listTarget.Count)
}

# Runs on the device. Puts saved windows back. A window that now exists with other data
# stays as it is, and its copy remains.
$script:scriptBlockChangeServiceWindowRestore = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string[]]$BackupId,
        [Parameter(Mandatory = $true)][string]$BackupKey,
        # The copies of windows that are open at this time.
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$OpenBackupId,
        [Parameter(Mandatory = $true)][bool]$OpenUnknown
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $intDone = 0
    if ($OpenUnknown) { $listStep.Add('The saved copies cannot be checked for a window that is open now.') }
    foreach ($strId in $BackupId) {
        try {
            $objBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
            $objCopy = $objBase.OpenSubKey(('{0}\{1}' -f $BackupKey, $strId), $false)
            if ($null -eq $objCopy) {
                $listStep.Add(('{0}: no saved copy with this ID.' -f $strId))
                continue
            }
            if ([int]$objCopy.GetValue('Complete', 0) -ne 1 -or [string]$objCopy.GetValue('PolicySource', '') -ne 'LOCAL') {
                $listStep.Add(('{0}: the saved copy is not complete or not valid. It is not used.' -f $strId))
                continue
            }
            $hashtableProperty = @{ ServiceWindowType = [uint32][int]$objCopy.GetValue('ServiceWindowType', 0) }
            foreach ($strName in 'PolicyID', 'PolicyInstanceID', 'PolicyRuleID', 'PolicySource', 'PolicyVersion', 'ServiceWindowID', 'Schedules') {
                $hashtableProperty[$strName] = [string]$objCopy.GetValue($strName, '')
            }
            if ($null -ne $objCopy.GetValue('PolicyPrecedence', $null)) { $hashtableProperty['PolicyPrecedence'] = [uint32][int]$objCopy.GetValue('PolicyPrecedence') }
            if ($null -ne $objCopy.GetValue('LastUpdateTime', $null)) { $hashtableProperty['LastUpdateTime'] = [uint64][long]$objCopy.GetValue('LastUpdateTime') }
            $objCopy.Dispose()
            $strWindow = $hashtableProperty['ServiceWindowID']
            $arrNow = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\RequestedConfig' -ClassName 'CCM_ServiceWindow' | Where-Object { [string]$_.ServiceWindowID -eq $strWindow })
            $boolSame = @($arrNow | Where-Object { [string]$_.PolicyID -ceq $hashtableProperty['PolicyID'] -and [string]$_.Schedules -ceq $hashtableProperty['Schedules'] -and [int]$_.ServiceWindowType -eq [int]$hashtableProperty['ServiceWindowType'] }).Count -gt 0
            if ($arrNow.Count -gt 0 -and -not $boolSame) {
                $listStep.Add(('{0}: the window exists with other data. It stays as it is, and the saved copy {1} remains.' -f $strWindow, $strId))
                continue
            }
            if (-not $boolSame -and $OpenBackupId -contains $strId) {
                $listStep.Add(('{0}: the window is open now. A required deployment can install, and a waiting restart can happen.' -f $strWindow))
            }
            if ($DryRun) {
                $listStep.Add(('Dry run: would restore {0} from copy {1}.' -f $strWindow, $strId))
                $intDone++
                continue
            }
            if (-not $boolSame) {
                $null = New-CimInstance -Namespace 'root\ccm\Policy\Machine\RequestedConfig' -ClassName 'CCM_ServiceWindow' -Property $hashtableProperty
            }
            $listStep.Add(('Restored {0}.' -f $strWindow))
            $intDone++
            $objRoot = $objBase.OpenSubKey($BackupKey, $true)
            $objRoot.DeleteSubKeyTree($strId)
            $objRoot.Dispose()
            $objBase.Dispose()
        } catch {
            $listDetail.Add(('{0}: {1}' -f $strId, $_.Exception.Message))
            $listStep.Add(('{0}: the restore failed. The saved copy remains.' -f $strId))
        }
    }
    $strSummary = 'Restored {0} of {1} maintenance windows.' -f $intDone, $BackupId.Count
    if ($DryRun) { $strSummary = 'Dry run: {0} of {1} maintenance windows can be restored. Nothing changed.' -f $intDone, $BackupId.Count }
    [pscustomobject]@{ Succeeded = ($intDone -eq $BackupId.Count); Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
}

#endregion Remote script blocks that change

#region Schedule tokens

function ConvertFrom-DeviceInspectorSchedule {
    # .SYNOPSIS
    # Decodes a Configuration Manager schedule string into one object for each token.
    #
    # .DESCRIPTION
    # A token has 16 hexadecimal digits. Times are the clock time of the client, or UTC
    # when IsUtc is true. DayOfWeek is 1 (Sunday) to 7. WeekOrder 0 is the last week.
    # MonthDay 0 is the last day of the month. A token with no valid start date has
    # StartTime null.
    #
    # .PARAMETER ScheduleString
    # The value of the Schedules property.
    #
    # .EXAMPLE
    # ConvertFrom-DeviceInspectorSchedule -ScheduleString '008D8E0030100008'
    #
    # # Every 1 day from 2026-08-13 04:00, 6 hours.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Token, Kind, IsUtc, StartTime, DurationMinutes, DaySpan,
    # HourSpan, MinuteSpan, DayOfWeek, Weeks, WeekOrder, Months, MonthDay, OffsetDay, Text.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][AllowEmptyString()][string]$ScheduleString)

    process {
        if ($ScheduleString.Length % 16 -ne 0 -or $ScheduleString -notmatch '^[0-9A-Fa-f]*\z') { return }
        for ($intAt = 0; $intAt -lt $ScheduleString.Length; $intAt += 16) {
            $strToken = $ScheduleString.Substring($intAt, 16)
            $longValue = [System.Convert]::ToUInt64($strToken, 16)
            $scriptBlockBit = { param([int]$intShift, [int]$intWidth) [int](($longValue -shr $intShift) -band ([uint64](([uint64]1 -shl $intWidth) - 1))) }
            $intType = & $scriptBlockBit 19 3
            $arrKind = @('Unknown', 'OneTime', 'Interval', 'Weekly', 'MonthlyByWeekday', 'MonthlyByDate', 'MonthlyByWeekdayOffset', 'Unknown')
            $strKind = $arrKind[$intType]
            $objStart = $null
            try {
                $objStart = New-Object -TypeName System.DateTime -ArgumentList ((& $scriptBlockBit 38 6) + 1970), (& $scriptBlockBit 44 4), (& $scriptBlockBit 48 5), (& $scriptBlockBit 53 5), (& $scriptBlockBit 58 6), 0
            } catch {
                Write-Debug -Message $_.Exception.Message
            }
            $objToken = [pscustomobject]@{
                Token           = $strToken
                Kind            = $strKind
                IsUtc           = ((& $scriptBlockBit 0 1) -eq 1)
                StartTime       = $objStart
                DurationMinutes = (& $scriptBlockBit 22 5) * 1440 + (& $scriptBlockBit 27 5) * 60 + (& $scriptBlockBit 32 6)
                DaySpan         = 0
                HourSpan        = 0
                MinuteSpan      = 0
                DayOfWeek       = 0
                Weeks           = 0
                WeekOrder       = 0
                Months          = 0
                MonthDay        = 0
                OffsetDay       = 0
                Text            = ''
            }
            if ($strKind -eq 'Interval') {
                $objToken.DaySpan = & $scriptBlockBit 3 5
                $objToken.HourSpan = & $scriptBlockBit 8 5
                $objToken.MinuteSpan = & $scriptBlockBit 13 6
            } elseif ($strKind -eq 'Weekly') {
                $objToken.DayOfWeek = & $scriptBlockBit 16 3
                $objToken.Weeks = & $scriptBlockBit 13 3
            } elseif ($strKind -eq 'MonthlyByWeekday' -or $strKind -eq 'MonthlyByWeekdayOffset') {
                $objToken.DayOfWeek = & $scriptBlockBit 16 3
                $objToken.Months = & $scriptBlockBit 12 4
                $objToken.WeekOrder = & $scriptBlockBit 9 3
                if ($strKind -eq 'MonthlyByWeekdayOffset') { $objToken.OffsetDay = & $scriptBlockBit 6 3 }
            } elseif ($strKind -eq 'MonthlyByDate') {
                $objToken.MonthDay = & $scriptBlockBit 14 5
                $objToken.Months = & $scriptBlockBit 10 4
            }

            $strDay = ''
            if ($objToken.DayOfWeek -gt 0) { $strDay = [string][System.DayOfWeek]($objToken.DayOfWeek - 1) }
            $strOrder = @('last', 'first', 'second', 'third', 'fourth', 'fifth', 'sixth', 'seventh')[$objToken.WeekOrder]
            $strText = switch ($strKind) {
                'OneTime' { 'One time' }
                'Interval' {
                    if ($objToken.DaySpan -gt 0) { 'Every {0} days' -f $objToken.DaySpan }
                    elseif ($objToken.HourSpan -gt 0) { 'Every {0} hours' -f $objToken.HourSpan }
                    else { 'Every {0} minutes' -f $objToken.MinuteSpan }
                }
                'Weekly' { 'Every {0} weeks on {1}' -f $objToken.Weeks, $strDay }
                'MonthlyByWeekday' { 'Every {0} months on the {1} {2}' -f $objToken.Months, $strOrder, $strDay }
                'MonthlyByWeekdayOffset' { 'Every {0} months, {3} days after the {1} {2}' -f $objToken.Months, $strOrder, $strDay, $objToken.OffsetDay }
                'MonthlyByDate' {
                    if ($objToken.MonthDay -eq 0) { 'Every {0} months on the last day' -f $objToken.Months }
                    else { 'Every {0} months on day {1}' -f $objToken.Months, $objToken.MonthDay }
                }
                default { 'Unknown schedule' }
            }
            $objToken.Text = $strText
            $objToken
        }
    }
}

function ConvertTo-DeviceInspectorScheduleToken {
    # .SYNOPSIS
    # Encodes a one-time schedule token from a start and a duration.
    #
    # .DESCRIPTION
    # The start is a clock time of the device; seconds are dropped. The token holds years
    # 1970 to 2033 and a duration below 32 days.
    #
    # .PARAMETER Start
    # The start time.
    #
    # .PARAMETER DurationMinutes
    # The length of the window.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorScheduleToken -Start '2027-03-14 22:30' -DurationMinutes 95
    #
    # # 7ACE3E6308080000
    #
    # .OUTPUTS
    # [string] 16 hexadecimal digits.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)][datetime]$Start,
        [Parameter(Mandatory = $true)][ValidateRange(1, 44639)][int]$DurationMinutes
    )

    process {
        if ($Start.Year -lt 1970 -or $Start.Year -gt 2033) { throw 'A schedule token holds the years 1970 to 2033.' }
        $intDay = [math]::Floor($DurationMinutes / 1440)
        $intHour = [math]::Floor(($DurationMinutes % 1440) / 60)
        $intMinute = $DurationMinutes % 60
        $longValue = [uint64]0
        foreach ($arrPart in @(
                @($Start.Minute, 58), @($Start.Hour, 53), @($Start.Day, 48), @($Start.Month, 44), @(($Start.Year - 1970), 38),
                @($intMinute, 32), @($intHour, 27), @($intDay, 22), @(1, 19))) {
            $longValue = $longValue -bor (([uint64]$arrPart[0]) -shl $arrPart[1])
        }
        '{0:X16}' -f $longValue
    }
}

function Get-DeviceInspectorScheduleOccurrence {
    # .SYNOPSIS
    # Gives the occurrences of one decoded schedule token that overlap a time range.
    #
    # .PARAMETER Schedule
    # One object from ConvertFrom-DeviceInspectorSchedule.
    #
    # .PARAMETER From
    # The start of the range, in the clock of the schedule.
    #
    # .PARAMETER To
    # The end of the range.
    #
    # .EXAMPLE
    # Get-DeviceInspectorScheduleOccurrence -Schedule $objToken -From (Get-Date) -To (Get-Date).AddDays(7)
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Start, End.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][object]$Schedule,
        [Parameter(Mandatory = $true)][datetime]$From,
        [Parameter(Mandatory = $true)][datetime]$To
    )

    process {
        if ($null -eq $Schedule.StartTime) { return }
        $datetimeFirst = [datetime]$Schedule.StartTime
        $objLength = [timespan]::FromMinutes($Schedule.DurationMinutes)
        $scriptBlockEmit = {
            param([datetime]$datetimeStart)
            $datetimeEnd = $datetimeStart + $objLength
            if ($datetimeStart -lt $To -and $datetimeEnd -gt $From) { [pscustomobject]@{ Start = $datetimeStart; End = $datetimeEnd } }
        }
        if ($Schedule.Kind -eq 'OneTime') {
            & $scriptBlockEmit $datetimeFirst
            return
        }
        if ($Schedule.Kind -eq 'Interval' -or $Schedule.Kind -eq 'Weekly') {
            $objStep = New-TimeSpan -Days $Schedule.DaySpan -Hours $Schedule.HourSpan -Minutes $Schedule.MinuteSpan
            if ($Schedule.Kind -eq 'Weekly') {
                if ($Schedule.DayOfWeek -lt 1) { return }
                $datetimeFirst = $datetimeFirst.AddDays((($Schedule.DayOfWeek - 1) - [int]$datetimeFirst.DayOfWeek + 7) % 7)
                $objStep = New-TimeSpan -Days (7 * [math]::Max(1, $Schedule.Weeks))
            }
            if ($objStep.Ticks -le 0) {
                & $scriptBlockEmit $datetimeFirst
                return
            }
            $longSkip = [long][math]::Max(0, [math]::Floor((($From - $objLength) - $datetimeFirst).Ticks / $objStep.Ticks))
            $datetimeNext = $datetimeFirst.AddTicks($longSkip * $objStep.Ticks)
            while ($datetimeNext -lt $To) {
                & $scriptBlockEmit $datetimeNext
                $datetimeNext = $datetimeNext + $objStep
            }
            return
        }
        if ($Schedule.Kind -notlike 'Monthly*') { return }
        $intStep = [math]::Max(1, $Schedule.Months)
        $datetimeMonth = New-Object -TypeName System.DateTime -ArgumentList $datetimeFirst.Year, $datetimeFirst.Month, 1
        # One earlier month is needed, because an offset or a long window can cross a month.
        while ($datetimeMonth.AddMonths($intStep) -lt $From.AddMonths(-2)) { $datetimeMonth = $datetimeMonth.AddMonths($intStep) }
        while ($datetimeMonth -lt $To) {
            $intDays = [datetime]::DaysInMonth($datetimeMonth.Year, $datetimeMonth.Month)
            $intDay = 0
            if ($Schedule.Kind -eq 'MonthlyByDate') {
                $intDay = $Schedule.MonthDay
                if ($intDay -eq 0) { $intDay = $intDays }
                if ($intDay -gt $intDays) { $intDay = 0 }
            } else {
                $arrDay = @(1..$intDays | Where-Object { [int]$datetimeMonth.AddDays($_ - 1).DayOfWeek -eq ($Schedule.DayOfWeek - 1) })
                if ($Schedule.WeekOrder -eq 0) { $intDay = $arrDay[-1] }
                elseif ($Schedule.WeekOrder -le $arrDay.Count) { $intDay = $arrDay[$Schedule.WeekOrder - 1] }
            }
            if ($intDay -gt 0) {
                $datetimeStart = $datetimeMonth.AddDays($intDay - 1 + $Schedule.OffsetDay).Add($datetimeFirst.TimeOfDay)
                if ($datetimeStart -ge $datetimeFirst) { & $scriptBlockEmit $datetimeStart }
            }
            $datetimeMonth = $datetimeMonth.AddMonths($intStep)
        }
    }
}

#endregion Schedule tokens

#region Private helpers

function Invoke-ServiceWindowRead {
    # .SYNOPSIS
    # Runs one read script block of this file and turns a failure into Problems.
    #
    # .OUTPUTS
    # [object] The output of the script block, or an object with Problems and ProblemDetail.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][scriptblock]$ScriptBlock,
        [Parameter(Mandatory = $false)][object[]]$ArgumentList = @(),
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{ ComputerName = $ComputerName; ScriptBlock = $ScriptBlock; ArgumentList = $ArgumentList }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableInvoke['Credential'] = $Credential }
        try {
            $objRaw = @(Invoke-ActionDeviceScript @hashtableInvoke) | Select-Object -Last 1
            if ($null -ne $objRaw) { return $objRaw }
            [pscustomobject]@{ Problems = @('The device returned no result.'); ProblemDetail = @() }
        } catch {
            [pscustomobject]@{ Problems = @('Cannot read {0}. The log file has the reason.' -f $ComputerName); ProblemDetail = @([string]$_.Exception.Message) }
        }
    }
}

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorServiceWindow {
    # .SYNOPSIS
    # Lists the maintenance windows of a device, local and from the site.
    #
    # .DESCRIPTION
    # Read-only. Reads CCM_ServiceWindow of ActualConfig and RequestedConfig over WinRM.
    # IsLocal marks a local window (PolicySource LOCAL), IsEffective a window that the
    # client uses. Calling it again reloads the windows.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorServiceWindow -ComputerName 'WS01').Items
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail.
    # A row holds ServiceWindowId, Type, TypeName, PolicySource, IsLocal, IsEffective,
    # ScheduleString, Schedules and RecurrenceText.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockReadServiceWindow }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableRead['Credential'] = $Credential }
        $objRaw = Invoke-ServiceWindowRead @hashtableRead
        $arrActual = @()
        $arrRequested = @()
        if ($null -ne $objRaw.PSObject.Properties['Actual']) { $arrActual = @($objRaw.Actual | Where-Object { $null -ne $_ }) }
        if ($null -ne $objRaw.PSObject.Properties['Requested']) { $arrRequested = @($objRaw.Requested | Where-Object { $null -ne $_ }) }
        $arrActualId = @($arrActual | ForEach-Object { $_.ServiceWindowId })
        $arrPending = @($arrRequested | Where-Object { $arrActualId -notcontains $_.ServiceWindowId })
        $arrItem = foreach ($objWindow in @($arrActual) + @($arrPending)) {
            $objSource = $arrRequested | Where-Object { $_.ServiceWindowId -eq $objWindow.ServiceWindowId } | Select-Object -First 1
            $strSource = ''
            if ($null -ne $objSource) { $strSource = [string]$objSource.PolicySource }
            $strTypeName = 'Type {0}' -f $objWindow.Type
            if ($script:hashtableServiceWindowType.ContainsKey([int]$objWindow.Type)) { $strTypeName = $script:hashtableServiceWindowType[[int]$objWindow.Type] }
            $arrSchedule = @(ConvertFrom-DeviceInspectorSchedule -ScheduleString $objWindow.Schedules)
            [pscustomobject]@{
                ServiceWindowId = $objWindow.ServiceWindowId
                Type            = [int]$objWindow.Type
                TypeName        = $strTypeName
                PolicySource    = $strSource
                IsLocal         = ($strSource -eq 'LOCAL')
                IsEffective     = ($arrActualId -contains $objWindow.ServiceWindowId)
                ScheduleString  = $objWindow.Schedules
                Schedules       = $arrSchedule
                RecurrenceText  = (@($arrSchedule | ForEach-Object { $_.Text }) -join '; ')
            }
        }
        [pscustomobject]@{
            ComputerName  = $ComputerName
            ReadAt        = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            Items         = [object[]]@($arrItem)
            Problems      = [string[]]@($objRaw.Problems | Where-Object { $null -ne $_ })
            ProblemDetail = [string[]]@($objRaw.ProblemDetail | Where-Object { $null -ne $_ })
        }
    }
}

function Get-DeviceInspectorServiceWindowCalendar {
    # .SYNOPSIS
    # Gives the calendar entries of maintenance windows for a number of days.
    #
    # .DESCRIPTION
    # Makes no connection. Start and End are the clock time of the device; a UTC schedule
    # is converted to the clock of this computer.
    #
    # .PARAMETER Window
    # The rows from Get-DeviceInspectorServiceWindow.
    #
    # .PARAMETER StartDate
    # The first day.
    #
    # .PARAMETER Days
    # The number of visible days.
    #
    # .PARAMETER HideBusinessHours
    # Leave out the windows of the type non-working hours, which hold the business hours setting.
    #
    # .EXAMPLE
    # Get-DeviceInspectorServiceWindowCalendar -Window $objWindows.Items -StartDate (Get-Date) -Days 7
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Start, End, ServiceWindowId, Type, TypeName, IsLocal,
    # RecurrenceText, ToolTip.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Window,
        [Parameter(Mandatory = $false)][datetime]$StartDate = [datetime]::Today,
        [Parameter(Mandatory = $false)][ValidateRange(1, 62)][int]$Days = 7,
        [Parameter(Mandatory = $false)][switch]$HideBusinessHours
    )

    process {
        $datetimeFrom = $StartDate.Date
        $datetimeTo = $datetimeFrom.AddDays($Days)
        $arrEntry = foreach ($objWindow in $Window) {
            if ($HideBusinessHours -and $objWindow.Type -eq 6) { continue }
            foreach ($objSchedule in @($objWindow.Schedules)) {
                # The range is in the clock of this computer, the occurrences of a UTC schedule are in UTC.
                $datetimeScheduleFrom = $datetimeFrom
                $datetimeScheduleTo = $datetimeTo
                if ($objSchedule.IsUtc) {
                    $datetimeScheduleFrom = [datetime]::SpecifyKind($datetimeFrom, 'Local').ToUniversalTime()
                    $datetimeScheduleTo = [datetime]::SpecifyKind($datetimeTo, 'Local').ToUniversalTime()
                }
                foreach ($objOccurrence in @(Get-DeviceInspectorScheduleOccurrence -Schedule $objSchedule -From $datetimeScheduleFrom -To $datetimeScheduleTo)) {
                    $datetimeStart = $objOccurrence.Start
                    $datetimeEnd = $objOccurrence.End
                    if ($objSchedule.IsUtc) {
                        $datetimeStart = [datetime]::SpecifyKind($datetimeStart, 'Utc').ToLocalTime()
                        $datetimeEnd = [datetime]::SpecifyKind($datetimeEnd, 'Utc').ToLocalTime()
                    }
                    [pscustomobject]@{
                        Start           = $datetimeStart
                        End             = $datetimeEnd
                        ServiceWindowId = $objWindow.ServiceWindowId
                        Type            = $objWindow.Type
                        TypeName        = $objWindow.TypeName
                        IsLocal         = $objWindow.IsLocal
                        RecurrenceText  = $objSchedule.Text
                        ToolTip         = ('{0}. ID {1}. {2}.' -f $objSchedule.Text, $objWindow.ServiceWindowId, $objWindow.TypeName)
                    }
                }
            }
        }
        $arrEntry | Sort-Object -Property Start, Type
    }
}

function New-DeviceInspectorServiceWindow {
    # .SYNOPSIS
    # Creates a local one-time maintenance window on a device.
    #
    # .DESCRIPTION
    # Writes one instance with PolicySource LOCAL to RequestedConfig over WinRM. The ID is
    # made before the connection, and the result carries it, so a window can be found and
    # deleted after a dropped connection. Remove-DeviceInspectorServiceWindow undoes it.
    # With DryRun the function checks the device and lists the warnings only.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Start
    # The start in the clock time of the device. Seconds are dropped.
    #
    # .PARAMETER DurationMinutes
    # 5 to 1439 minutes; a maintenance window is shorter than 24 hours.
    #
    # .PARAMETER Type
    # AllPrograms, Program, RebootRequired, SoftwareUpdate, TaskSequence or NonWorkingHours.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # New-DeviceInspectorServiceWindow -ComputerName 'WS01' -Start '2027-01-10 22:00' -DurationMinutes 120 -Type SoftwareUpdate -DryRun
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord, plus ServiceWindowId.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][datetime]$Start,
        [Parameter(Mandatory = $true)][ValidateRange(5, 1439)][int]$DurationMinutes,
        [Parameter(Mandatory = $true)][ValidateSet('AllPrograms', 'Program', 'RebootRequired', 'SoftwareUpdate', 'TaskSequence', 'NonWorkingHours')][string]$Type,
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
        $datetimeStart = $Start.Date.AddHours($Start.Hour).AddMinutes($Start.Minute)
        $strId = [guid]::NewGuid().ToString()
        $hashtableAction = @{
            Action       = 'Create local maintenance window'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeServiceWindowCreate
            ArgumentList = @(
                $strId,
                $script:hashtableServiceWindowTypeName[$Type],
                (ConvertTo-DeviceInspectorScheduleToken -Start $datetimeStart -DurationMinutes $DurationMinutes),
                $datetimeStart.ToString('yyyy-MM-ddTHH:mm', $objCulture),
                $datetimeStart.AddMinutes($DurationMinutes).ToString('yyyy-MM-ddTHH:mm', $objCulture)
            )
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableAction['Credential'] = $Credential }
        $objRecord = Invoke-ActionOnDevice @hashtableAction
        $objRecord | Add-Member -NotePropertyName 'ServiceWindowId' -NotePropertyValue $strId
        if (-not $objRecord.Succeeded -and -not $DryRun) {
            $objRecord.Summary = '{0} The ID of the window is {1}.' -f $objRecord.Summary, $strId
        }
        $objRecord
    }
}

function Remove-DeviceInspectorServiceWindow {
    # .SYNOPSIS
    # Deletes local maintenance windows of a device. Windows of the site are refused.
    #
    # .DESCRIPTION
    # Saves each window in the registry of the device, then deletes it. Restore-
    # DeviceInspectorServiceWindow puts it back. AllLocal takes every local window except
    # the type non-working hours.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ServiceWindowId
    # The windows to delete.
    #
    # .PARAMETER AllLocal
    # Delete every local window that is not of the type non-working hours.
    #
    # .PARAMETER DryRun
    # List the windows only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Remove-DeviceInspectorServiceWindow -ComputerName 'WS01' -AllLocal -DryRun
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false, DefaultParameterSetName = 'Id')]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true, ParameterSetName = 'Id')][ValidatePattern('^\{?[0-9A-Za-z-]{1,64}\}?\z')][string[]]$ServiceWindowId,
        [Parameter(Mandatory = $true, ParameterSetName = 'AllLocal')][switch]$AllLocal,
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $arrId = @()
        $strAction = 'Delete all local maintenance windows'
        if (-not $AllLocal) {
            $arrId = @($ServiceWindowId)
            $strAction = 'Delete local maintenance windows'
        }
        $hashtableAction = @{
            Action       = $strAction
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeServiceWindowDelete
            ArgumentList = @([string[]]$arrId, $AllLocal.IsPresent, $script:strServiceWindowBackupKey)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableAction['Credential'] = $Credential }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Get-DeviceInspectorServiceWindowBackup {
    # .SYNOPSIS
    # Lists the saved copies of deleted local maintenance windows on a device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorServiceWindowBackup -ComputerName 'WS01').Items
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Items, Problems, ProblemDetail.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadServiceWindowBackup
            ArgumentList = @($script:strServiceWindowBackupKey)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableRead['Credential'] = $Credential }
        $objRaw = Invoke-ServiceWindowRead @hashtableRead
        $arrItem = @()
        if ($null -ne $objRaw.PSObject.Properties['Items']) { $arrItem = @($objRaw.Items | Where-Object { $null -ne $_ }) }
        [pscustomobject]@{
            Items         = [object[]]$arrItem
            Problems      = [string[]]@($objRaw.Problems | Where-Object { $null -ne $_ })
            ProblemDetail = [string[]]@($objRaw.ProblemDetail | Where-Object { $null -ne $_ })
        }
    }
}

function Restore-DeviceInspectorServiceWindow {
    # .SYNOPSIS
    # Puts deleted local maintenance windows back from their saved copies.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER BackupId
    # The IDs from Get-DeviceInspectorServiceWindowBackup.
    #
    # .PARAMETER DryRun
    # Check the copies only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Restore-DeviceInspectorServiceWindow -ComputerName 'WS01' -BackupId $strId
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
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidatePattern('^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\z')][string[]]$BackupId,
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Restore local maintenance windows'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeServiceWindowRestore
            ArgumentList = @()
            DryRun       = $DryRun
        }
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadServiceWindowBackup
            ArgumentList = @($script:strServiceWindowBackupKey)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableRead['Credential'] = $Credential }
        $objSaved = Invoke-ServiceWindowRead @hashtableRead
        $boolUnknown = $null -eq $objSaved.PSObject.Properties['DeviceNow'] -or @($objSaved.Problems | Where-Object { $null -ne $_ }).Count -gt 0
        $listOpen = New-Object -TypeName 'System.Collections.Generic.List[string]'
        if (-not $boolUnknown) {
            $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
            $datetimeLocal = [datetime]::ParseExact($objSaved.DeviceNow, 'yyyy-MM-ddTHH:mm:ss', $objCulture)
            $datetimeUtc = [datetime]::ParseExact($objSaved.DeviceUtcNow, 'yyyy-MM-ddTHH:mm:ss', $objCulture)
            foreach ($objCopy in @($objSaved.Items | Where-Object { $null -ne $_ -and $BackupId -contains $_.BackupId -and $_.Type -ne 6 })) {
                foreach ($objSchedule in @(ConvertFrom-DeviceInspectorSchedule -ScheduleString $objCopy.Schedules)) {
                    $datetimeNow = $datetimeLocal
                    if ($objSchedule.IsUtc) { $datetimeNow = $datetimeUtc }
                    $arrOpen = @(Get-DeviceInspectorScheduleOccurrence -Schedule $objSchedule -From $datetimeNow -To $datetimeNow.AddSeconds(1) | Where-Object { $_.Start -le $datetimeNow })
                    if ($arrOpen.Count -gt 0) { $listOpen.Add([string]$objCopy.BackupId) }
                }
            }
        }
        $hashtableAction['ArgumentList'] = @([string[]]$BackupId, $script:strServiceWindowBackupKey, [string[]]$listOpen.ToArray(), $boolUnknown)
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableAction['Credential'] = $Credential }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
