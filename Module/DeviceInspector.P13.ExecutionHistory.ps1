Set-StrictMode -Version Latest

# Execution history of programs and task sequences on one device. The module dot-sources
# this file, so its functions belong to DeviceInspectorCommon and use its helpers.
# The script blocks named scriptBlockRead* only read the device; a test parses them and
# rejects every call that changes state. The script blocks named scriptBlockChange*
# change the device. Each of them takes the dry run as a mandatory first argument.
#
# A delete saves the whole entry on the device before it removes it, so the entry can be
# put back after a dropped connection or a restart of the device.

# Both keys are below HKLM, 64-bit view. No function takes them from a caller.
$script:strExecutionHistoryKey = 'SOFTWARE\Microsoft\SMS\Mobile Client\Software Distribution\Execution History'
$script:strExecutionHistoryBackupKey = 'SOFTWARE\DeviceInspector\ExecutionHistoryBackup'

#region Remote script blocks that read

# Runs on the device. Lists every entry: Execution History\<System or SID>\<package>\<entry>.
$script:scriptBlockReadExecutionHistory = {
    param ([Parameter(Mandatory = $true)][string]$HistoryKey)

    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture

    # The client stores the times as local time of the device.
    $scriptBlockTime = {
        param([string]$strRaw)
        $datetimeValue = [datetime]::MinValue
        if (-not [datetime]::TryParseExact($strRaw, 'yyyy/MM/dd HH:mm:ss', $objCulture, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$datetimeValue)) {
            return ''
        }
        return $datetimeValue.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
    }

    # A program with a run request on the device must keep its history.
    $arrRequest = @()
    $boolRequestKnown = $true
    try {
        $arrRequest = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CCM_ExecutionRequestEx' | ForEach-Object { '{0}|{1}' -f [string]$_.ContentID, [string]$_.ProgramID })
    } catch {
        $boolRequestKnown = $false
        $listProblem.Add('The run requests of the client cannot be read, so no entry can be deleted. The log file has the reason.')
        $listDetail.Add(('Run requests: {0}' -f $_.Exception.Message))
    }

    try {
        $objBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
        $objRoot = $objBase.OpenSubKey($HistoryKey, $false)
        if ($null -ne $objRoot) {
            foreach ($strContext in $objRoot.GetSubKeyNames()) {
                $objContext = $objRoot.OpenSubKey($strContext, $false)
                foreach ($strPackage in $objContext.GetSubKeyNames()) {
                    $objPackage = $objContext.OpenSubKey($strPackage, $false)
                    foreach ($strEntry in $objPackage.GetSubKeyNames()) {
                        $objEntry = $objPackage.OpenSubKey($strEntry, $false)
                        $strProgram = [string]$objEntry.GetValue('_ProgramID', '')
                        $strState = [string]$objEntry.GetValue('_State', '')
                        $strStart = [string]$objEntry.GetValue('_RunStartTime', '')
                        $strCode = [string]$objEntry.GetValue('SuccessOrFailureCode', '')
                        $longCode = [long]0
                        $objCode = $null
                        if ([long]::TryParse($strCode, [ref]$longCode)) {
                            $objCode = $longCode
                        }
                        $strBlocked = ''
                        if ($strContext -notmatch '^(System|S-1-[0-9-]{1,180})\z' -or $strPackage -notmatch '^[A-Za-z0-9]{8}\z' -or $strEntry -notmatch '^\{?[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\}?\z') {
                            $strBlocked = 'The registry key names do not have the expected form.'
                        } elseif ($objEntry.SubKeyCount -gt 0) {
                            $strBlocked = 'The entry has subkeys, which the tool does not expect.'
                        } elseif ($strProgram -eq '' -or $strStart -eq '') {
                            $strBlocked = 'The entry has no program ID or no start time.'
                        } elseif (@('Success', 'Failure') -notcontains $strState) {
                            $strBlocked = ('The state is "{0}". Only a finished run (Success or Failure) can be deleted.' -f $strState)
                        } elseif (-not $boolRequestKnown) {
                            $strBlocked = 'The run requests of the client cannot be read.'
                        } elseif ($arrRequest -contains ('{0}|{1}' -f $strPackage, $strProgram)) {
                            $strBlocked = 'The client has a run request for this program now.'
                        }
                        $strMark = 'Other'
                        if ($strState -eq 'Success') {
                            $strMark = 'OK'
                        } elseif ($strState -eq 'Failure') {
                            $strMark = 'Failed'
                        }
                        $listItem.Add([pscustomobject]@{
                                Context             = $strContext
                                User                = $strContext
                                PackageId           = $strPackage
                                EntryName           = $strEntry
                                ProgramId           = $strProgram
                                State               = $strState
                                StateMark           = $strMark
                                Started             = (& $scriptBlockTime $strStart)
                                StartedRaw          = $strStart
                                Finished            = (& $scriptBlockTime ([string]$objEntry.GetValue('_RunFinishTime', '')))
                                ResultCode          = $objCode
                                ResultReason        = [string]$objEntry.GetValue('SuccessOrFailureReason', '')
                                DeleteBlockedReason = $strBlocked
                            })
                        $objEntry.Dispose()
                    }
                    $objPackage.Dispose()
                }
                $objContext.Dispose()
            }
            $objRoot.Dispose()
        }
        $objBase.Dispose()
    } catch {
        $listProblem.Add('The execution history cannot be read completely. The log file has the reason.')
        $listDetail.Add(('Execution history: {0}' -f $_.Exception.Message))
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

# Runs on the device. Translates security identifiers to account names.
$script:scriptBlockReadAccountName = {
    param ([Parameter(Mandatory = $true)][string[]]$Sid)

    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    foreach ($strSid in $Sid) {
        $strName = ''
        try {
            $strName = (New-Object -TypeName 'System.Security.Principal.SecurityIdentifier' -ArgumentList $strSid).Translate([System.Security.Principal.NTAccount]).Value
        } catch {
            $listProblem.Add(('The device has no account name for {0}.' -f $strSid))
            $listDetail.Add(('{0}: {1}' -f $strSid, $_.Exception.Message))
        }
        $listItem.Add([pscustomobject]@{ Sid = $strSid; Name = $strName })
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

# Runs on the device. Lists the saved copies of deleted entries.
$script:scriptBlockReadExecutionHistoryBackup = {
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
                        BackupId  = $strId
                        SavedAt   = [string]$objCopy.GetValue('SavedAt', '')
                        Context   = [string]$objCopy.GetValue('Context', '')
                        PackageId = [string]$objCopy.GetValue('PackageId', '')
                        EntryName = [string]$objCopy.GetValue('EntryName', '')
                        ProgramId = [string]$objCopy.GetValue('ProgramId', '')
                        Complete  = ([int]$objCopy.GetValue('Complete', 0) -eq 1)
                    })
                $objCopy.Dispose()
            }
            $objRoot.Dispose()
        }
        $objBase.Dispose()
    } catch {
        $listProblem.Add('The saved copies cannot be read. The log file has the reason.')
        $listDetail.Add(('Saved copies: {0}' -f $_.Exception.Message))
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

#endregion Remote script blocks that read

#region Remote script blocks that change

# Runs on the device. For each entry: checks that it is still the entry that the caller
# saw and that no run request exists, saves a copy, reads the copy back, then deletes the
# entry. Target holds "context|package|entry|start time" texts.
$script:scriptBlockChangeExecutionHistoryDelete = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string[]]$Target,
        [Parameter(Mandatory = $true)][string]$HistoryKey,
        [Parameter(Mandatory = $true)][string]$BackupKey
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $intDone = 0
    # One text for each value, with its kind, so that two keys can be compared.
    $scriptBlockImage = {
        param($objKey)
        @(foreach ($strName in @($objKey.GetValueNames() | Sort-Object)) {
                $objValue = $objKey.GetValue($strName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                '{0}|{1}|{2}' -f $strName, $objKey.GetValueKind($strName), (@($objValue) -join [string][char]0)
            }) -join "`n"
    }
    try {
        $arrRequest = @(Get-CimInstance -Namespace 'root\ccm\SoftMgmtAgent' -ClassName 'CCM_ExecutionRequestEx' | ForEach-Object { '{0}|{1}' -f [string]$_.ContentID, [string]$_.ProgramID })
    } catch {
        $listDetail.Add(('Run requests: {0}' -f $_.Exception.Message))
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The run requests of the client cannot be read. Nothing changed. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    }
    $arrRequired = @()
    $boolPolicyKnown = $true
    try {
        $arrRequired = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_SoftwareDistribution' |
                Where-Object { $_.ADV_MandatoryAssignments } |
                ForEach-Object { '{0}|{1}' -f [string]$_.PKG_PackageID, [string]$_.PRG_ProgramID })
    } catch {
        $boolPolicyKnown = $false
        $listDetail.Add(('Machine policy: {0}' -f $_.Exception.Message))
    }
    $objBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    foreach ($strTarget in $Target) {
        $arrPart = $strTarget.Split([char[]]'|', 4)
        $strContext = $arrPart[0]
        $strPackage = $arrPart[1]
        $strEntry = $arrPart[2]
        $strStart = $arrPart[3]
        $strLabel = '{0}\{1}\{2}' -f $strContext, $strPackage, $strEntry
        $strPackagePath = '{0}\{1}\{2}' -f $HistoryKey, $strContext, $strPackage
        $boolDeleteStarted = $false
        $strBackupId = ''
        try {
            $objEntry = $objBase.OpenSubKey(('{0}\{1}' -f $strPackagePath, $strEntry), $false)
            if ($null -eq $objEntry) {
                $listStep.Add(('{0}: the entry is not on the device now. Nothing changed for it.' -f $strLabel))
                continue
            }
            $strProgram = [string]$objEntry.GetValue('_ProgramID', '')
            $strState = [string]$objEntry.GetValue('_State', '')
            $strRefusal = ''
            if ([string]$objEntry.GetValue('_RunStartTime', '') -ne $strStart) {
                $strRefusal = 'the program ran again after the list was read. Read the list again.'
            } elseif ($objEntry.SubKeyCount -gt 0) {
                $strRefusal = 'the entry has subkeys, which the tool does not expect.'
            } elseif ($strProgram -eq '') {
                $strRefusal = 'the entry has no program ID.'
            } elseif (@('Success', 'Failure') -notcontains $strState) {
                $strRefusal = ('the state is "{0}", not a finished run.' -f $strState)
            } elseif ($arrRequest -contains ('{0}|{1}' -f $strPackage, $strProgram)) {
                $strRefusal = 'the client has a run request for this program now.'
            }
            if ($strRefusal) {
                $objEntry.Dispose()
                $listStep.Add(('{0}: not deleted, {1}' -f $strLabel, $strRefusal))
                continue
            }
            $listStep.Add(('{0}: program {1}, state {2}, started {3}.' -f $strLabel, $strProgram, $strState, $strStart))
            if (-not $boolPolicyKnown) {
                $listStep.Add('The machine policy cannot be read. A deployment of this program can run it again.')
            } elseif ($arrRequired -contains ('{0}|{1}' -f $strPackage, $strProgram)) {
                $listStep.Add('A required deployment of this program is in the machine policy. Without this entry the client can run it again.')
            } else {
                $listStep.Add('The content of this program can run again when a deployment asks for it.')
            }
            if ($DryRun) {
                $objEntry.Dispose()
                $listStep.Add(('Dry run: would save a copy and delete {0}.' -f $strLabel))
                $intDone++
                continue
            }
            $strImage = & $scriptBlockImage $objEntry
            $strBackupId = [guid]::NewGuid().ToString()
            $objCopy = $objBase.CreateSubKey(('{0}\{1}' -f $BackupKey, $strBackupId))
            $objCopy.SetValue('Context', $strContext)
            $objCopy.SetValue('PackageId', $strPackage)
            $objCopy.SetValue('EntryName', $strEntry)
            $objCopy.SetValue('ProgramId', $strProgram)
            $objCopy.SetValue('SavedAt', [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture))
            $objValueCopy = $objCopy.CreateSubKey('Values')
            foreach ($strName in $objEntry.GetValueNames()) {
                $objValueCopy.SetValue($strName, $objEntry.GetValue($strName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames), $objEntry.GetValueKind($strName))
            }
            $objEntry.Dispose()
            if ((& $scriptBlockImage $objValueCopy) -cne $strImage) {
                throw 'The saved copy differs from the entry.'
            }
            # A restore uses only a copy with this mark.
            $objCopy.SetValue('Complete', 1, [Microsoft.Win32.RegistryValueKind]::DWord)
            $objCopy.Flush()
            $objValueCopy.Dispose()
            $objCopy.Dispose()
            $listStep.Add(('Saved a copy, backup ID {0}.' -f $strBackupId))
            $objPackage = $objBase.OpenSubKey($strPackagePath, $true)
            $boolDeleteStarted = $true
            # DeleteSubKey fails on a key with subkeys, so it cannot remove more than this entry.
            $objPackage.DeleteSubKey($strEntry)
            $objPackage.Dispose()
            $listStep.Add(('Deleted {0}.' -f $strLabel))
            $intDone++
        } catch {
            $listDetail.Add(('{0}: {1}' -f $strLabel, $_.Exception.Message))
            if ($boolDeleteStarted) {
                $listStep.Add(('{0}: the delete failed. The saved copy {1} remains.' -f $strLabel, $strBackupId))
            } else {
                $listStep.Add(('{0}: not deleted, a step before the delete failed.' -f $strLabel))
            }
        }
    }
    $objBase.Dispose()
    $strSummary = 'Deleted {0} of {1} history entries. A restore with the backup ID puts an entry back.' -f $intDone, $Target.Count
    if ($DryRun) {
        $strSummary = 'Dry run: {0} of {1} history entries can be deleted. Nothing changed.' -f $intDone, $Target.Count
    }
    [pscustomobject]@{ Succeeded = ($intDone -eq $Target.Count); Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
}

# Runs on the device. Puts saved entries back. An entry that now holds other data stays
# as it is. A part of an earlier restore is completed.
$script:scriptBlockChangeExecutionHistoryRestore = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string[]]$BackupId,
        [Parameter(Mandatory = $true)][string]$HistoryKey,
        [Parameter(Mandatory = $true)][string]$BackupKey
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $intDone = 0
    $scriptBlockImage = {
        param($objKey)
        foreach ($strName in @($objKey.GetValueNames() | Sort-Object)) {
            $objValue = $objKey.GetValue($strName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            '{0}|{1}|{2}' -f $strName, $objKey.GetValueKind($strName), (@($objValue) -join [string][char]0)
        }
    }
    $objBase = [Microsoft.Win32.RegistryKey]::OpenBaseKey([Microsoft.Win32.RegistryHive]::LocalMachine, [Microsoft.Win32.RegistryView]::Registry64)
    foreach ($strId in $BackupId) {
        try {
            $objCopy = $objBase.OpenSubKey(('{0}\{1}' -f $BackupKey, $strId), $false)
            if ($null -eq $objCopy) {
                $listStep.Add(('{0}: no saved copy with this ID.' -f $strId))
                continue
            }
            $strContext = [string]$objCopy.GetValue('Context', '')
            $strPackage = [string]$objCopy.GetValue('PackageId', '')
            $strEntry = [string]$objCopy.GetValue('EntryName', '')
            $boolComplete = [int]$objCopy.GetValue('Complete', 0) -eq 1
            if (-not $boolComplete -or $strContext -notmatch '^(System|S-1-[0-9-]{1,180})\z' -or $strPackage -notmatch '^[A-Za-z0-9]{8}\z' -or $strEntry -notmatch '^\{?[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\}?\z') {
                $objCopy.Dispose()
                $listStep.Add(('{0}: the saved copy is not complete or not valid. It is not used.' -f $strId))
                continue
            }
            $objValueCopy = $objCopy.OpenSubKey('Values', $false)
            $strPath = '{0}\{1}\{2}\{3}' -f $HistoryKey, $strContext, $strPackage, $strEntry
            $strLabel = '{0}\{1}\{2}' -f $strContext, $strPackage, $strEntry
            $arrSaved = @(& $scriptBlockImage $objValueCopy)
            $objNow = $objBase.OpenSubKey($strPath, $false)
            if ($null -ne $objNow) {
                $arrForeign = @(& $scriptBlockImage $objNow | Where-Object { $arrSaved -cnotcontains $_ })
                $objNow.Dispose()
                if ($arrForeign.Count -gt 0) {
                    $listStep.Add(('{0}: the entry exists with other data. It stays as it is, and the saved copy {1} remains.' -f $strLabel, $strId))
                    continue
                }
            }
            if ($DryRun) {
                $listStep.Add(('Dry run: would restore {0} from copy {1}.' -f $strLabel, $strId))
                $intDone++
                continue
            }
            $objNew = $objBase.CreateSubKey($strPath)
            foreach ($strName in $objValueCopy.GetValueNames()) {
                $objNew.SetValue($strName, $objValueCopy.GetValue($strName, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames), $objValueCopy.GetValueKind($strName))
            }
            $arrNew = @(& $scriptBlockImage $objNew)
            $objNew.Flush()
            $objNew.Dispose()
            $objValueCopy.Dispose()
            $objCopy.Dispose()
            if (($arrNew -join "`n") -cne ($arrSaved -join "`n")) {
                throw 'The restored entry differs from the saved copy.'
            }
            $listStep.Add(('Restored {0}.' -f $strLabel))
            $intDone++
            $objRoot = $objBase.OpenSubKey($BackupKey, $true)
            $objRoot.DeleteSubKeyTree($strId)
            $objRoot.Dispose()
        } catch {
            $listDetail.Add(('{0}: {1}' -f $strId, $_.Exception.Message))
            $listStep.Add(('{0}: the restore failed. The saved copy remains.' -f $strId))
        }
    }
    $objBase.Dispose()
    $strSummary = 'Restored {0} of {1} history entries.' -f $intDone, $BackupId.Count
    if ($DryRun) {
        $strSummary = 'Dry run: {0} of {1} history entries can be restored. Nothing changed.' -f $intDone, $BackupId.Count
    }
    [pscustomobject]@{ Succeeded = ($intDone -eq $BackupId.Count); Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
}

#endregion Remote script blocks that change

#region Private helpers

function Invoke-ExecutionHistoryRead {
    # .SYNOPSIS
    # Runs one read script block of this file on the device and shapes its output.
    #
    # .DESCRIPTION
    # A connection failure becomes a result with no items and a text in Problems.
    # The exception text goes to ProblemDetail only.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ScriptBlock
    # A read script block that returns Items, Problems and ProblemDetail.
    #
    # .PARAMETER ArgumentList
    # The arguments of the script block.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-ExecutionHistoryRead -ComputerName 'WS01' -ScriptBlock $script:scriptBlockReadExecutionHistory -ArgumentList @($script:strExecutionHistoryKey)
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail.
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
        [string]$ComputerName,

        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock,

        [Parameter(Mandatory = $true)]
        [object[]]$ArgumentList,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{
            ComputerName = $ComputerName
            ScriptBlock  = $ScriptBlock
            ArgumentList = $ArgumentList
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        $arrItem = @()
        $arrProblem = @()
        $arrDetail = @()
        try {
            $objRaw = @(Invoke-ActionDeviceScript @hashtableInvoke) | Select-Object -Last 1
            if ($null -eq $objRaw) {
                $arrProblem = @('The device returned no result.')
            } else {
                $arrItem = @($objRaw.Items | Where-Object { $null -ne $_ })
                $arrProblem = @($objRaw.Problems | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
                $arrDetail = @($objRaw.ProblemDetail | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
            }
        } catch {
            $arrProblem = @('Cannot read {0}. The log file has the reason.' -f $ComputerName)
            $arrDetail = @([string]$_.Exception.Message)
        }
        [pscustomobject]@{
            ComputerName  = $ComputerName
            ReadAt        = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            Items         = [object[]]$arrItem
            Problems      = [string[]]$arrProblem
            ProblemDetail = [string[]]$arrDetail
        }
    }
}

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorExecutionHistory {
    # .SYNOPSIS
    # Lists the execution history of programs and task sequences on a device.
    #
    # .DESCRIPTION
    # Read-only. Reads the Execution History registry key of the client over WinRM.
    # SourcePath is the key and Count is the number of entries. Each row holds Context
    # and User (System or a SID), PackageId, EntryName, ProgramId, State, StateMark
    # (OK, Failed, Other), Started and Finished (UTC), StartedRaw, ResultCode,
    # ResultReason, ErrorText and DeleteBlockedReason (empty when a delete is allowed).
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorExecutionHistory -ComputerName 'WS01').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail,
    # SourcePath, Count.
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

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadExecutionHistory
            ArgumentList = @($script:strExecutionHistoryKey)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        $objResult = Invoke-ExecutionHistoryRead @hashtableRead
        foreach ($objItem in $objResult.Items) {
            $strErrorText = ''
            # The error text comes from the computer that runs the tool. Only a value
            # outside the small exit codes of a program is an error code of Windows.
            if ($null -ne $objItem.ResultCode -and ([long]$objItem.ResultCode -lt 0 -or [long]$objItem.ResultCode -gt 65535) -and (Get-Command -Name Get-SuiteErrorText -ErrorAction SilentlyContinue)) {
                $longCode = [long]$objItem.ResultCode
                if ($longCode -gt [int]::MaxValue) {
                    $longCode -= 4294967296
                }
                if ($longCode -ge [int]::MinValue -and $longCode -le [int]::MaxValue) {
                    $strErrorText = ([string](Get-SuiteErrorText -Code ([int]$longCode))).Trim()
                }
            }
            $objItem | Add-Member -NotePropertyName 'ErrorText' -NotePropertyValue $strErrorText -Force
        }
        $objResult | Add-Member -NotePropertyName 'SourcePath' -NotePropertyValue ('HKLM\{0}' -f $script:strExecutionHistoryKey)
        $objResult | Add-Member -NotePropertyName 'Count' -NotePropertyValue $objResult.Items.Count
        $objResult
    }
}

function Select-DeviceInspectorExecutionHistory {
    # .SYNOPSIS
    # Keeps the history rows that match a filter text.
    #
    # .DESCRIPTION
    # A row matches when the text is part of its package ID, program ID, user or SID.
    # The match ignores case, and wildcard characters are plain text. An empty filter
    # keeps every row.
    #
    # .PARAMETER Item
    # The rows from Get-DeviceInspectorExecutionHistory.
    #
    # .PARAMETER Filter
    # The filter text.
    #
    # .EXAMPLE
    # Select-DeviceInspectorExecutionHistory -Item $objHistory.Items -Filter 'XYZ00001'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [object[]] The matching rows.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([object[]])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Item,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Filter = ''
    )

    process {
        $strFilter = $Filter.Trim()
        foreach ($objItem in $Item) {
            if ($strFilter.Length -eq 0) {
                $objItem
                continue
            }
            foreach ($strValue in @($objItem.PackageId, $objItem.ProgramId, $objItem.User, $objItem.Context)) {
                if (([string]$strValue).IndexOf($strFilter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    $objItem
                    break
                }
            }
        }
    }
}

function ConvertTo-DeviceInspectorExecutionHistoryJson {
    # .SYNOPSIS
    # Returns history rows as JSON text, for the clipboard.
    #
    # .PARAMETER Item
    # One row or more.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorExecutionHistoryJson -Item $objHistory.Items[0]
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] A JSON object for one row, a JSON array for more.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [object[]]$Item
    )

    process {
        $arrRow = @($Item | Select-Object -Property Context, User, PackageId, EntryName, ProgramId, State, Started, Finished, ResultCode, ResultReason)
        if ($arrRow.Count -eq 1) {
            return ConvertTo-Json -InputObject $arrRow[0]
        }
        ConvertTo-Json -InputObject $arrRow
    }
}

function Resolve-DeviceInspectorExecutionHistoryUser {
    # .SYNOPSIS
    # Translates the SIDs of history rows to account names on the device.
    #
    # .DESCRIPTION
    # Read-only. Runs on the device over WinRM. A SID with no account name gets an
    # empty Name and a line in Problems.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Sid
    # The SIDs, from the Context property of the rows.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Resolve-DeviceInspectorExecutionHistoryUser -ComputerName 'WS01' -Sid 'S-1-5-18'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items (Sid, Name), Problems, ProblemDetail.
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
        [ValidatePattern('^S-1-[0-9-]{1,180}\z')]
        [string[]]$Sid,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadAccountName
            ArgumentList = @(, [string[]]@($Sid | Select-Object -Unique))
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        Invoke-ExecutionHistoryRead @hashtableRead
    }
}

function Get-DeviceInspectorExecutionHistoryBackup {
    # .SYNOPSIS
    # Lists the saved copies of deleted history entries on a device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorExecutionHistoryBackup -ComputerName 'WS01').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items (BackupId, SavedAt,
    # Context, PackageId, EntryName, ProgramId, Complete), Problems, ProblemDetail.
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

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadExecutionHistoryBackup
            ArgumentList = @($script:strExecutionHistoryBackupKey)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        Invoke-ExecutionHistoryRead @hashtableRead
    }
}

function Remove-DeviceInspectorExecutionHistory {
    # .SYNOPSIS
    # Deletes execution history entries on a device, after it saves a copy of each.
    #
    # .DESCRIPTION
    # Without its history entry the client can run the program again. The device saves
    # a copy of each entry below HKLM\SOFTWARE\DeviceInspector before the delete.
    # Restore-DeviceInspectorExecutionHistory puts it back. An entry is not deleted
    # when it changed after the list was read, when it is not a finished run, or when
    # the client has a run request for the program. With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Entry
    # Rows from Get-DeviceInspectorExecutionHistory. Only Context, PackageId,
    # EntryName and StartedRaw are used.
    #
    # .PARAMETER DryRun
    # Check the entries and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Remove-DeviceInspectorExecutionHistory -ComputerName 'WS01' -Entry $objRow -DryRun
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Non-throwing contract for device failures. An entry with a name outside its
    # pattern throws before the function connects to the device.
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
        [ValidateCount(1, 200)]
        [object[]]$Entry,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $arrTarget = [string[]]@(foreach ($objEntry in $Entry) {
                $strContext = [string]$objEntry.Context
                $strPackage = [string]$objEntry.PackageId
                $strName = [string]$objEntry.EntryName
                $strStart = [string]$objEntry.StartedRaw
                if ($strContext -notmatch '^(System|S-1-[0-9-]{1,180})\z' -or
                    $strPackage -notmatch '^[A-Za-z0-9]{8}\z' -or
                    $strName -notmatch '^\{?[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}\}?\z' -or
                    $strStart -notmatch '^\d{4}/\d{2}/\d{2} \d{2}:\d{2}:\d{2}\z') {
                    throw 'An entry has no valid context, package ID, entry name or start time.'
                }
                '{0}|{1}|{2}|{3}' -f $strContext, $strPackage, $strName, $strStart
            })
        $hashtableAction = @{
            Action       = 'Delete execution history'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeExecutionHistoryDelete
            ArgumentList = @($arrTarget, $script:strExecutionHistoryKey, $script:strExecutionHistoryBackupKey)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Restore-DeviceInspectorExecutionHistory {
    # .SYNOPSIS
    # Puts deleted execution history entries back from their saved copies.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM. An entry that now exists with other data is not
    # overwritten. The saved copy is removed only after the restored entry matches it.
    # With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER BackupId
    # The IDs from Get-DeviceInspectorExecutionHistoryBackup.
    #
    # .PARAMETER DryRun
    # Check the copies and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Restore-DeviceInspectorExecutionHistory -ComputerName 'WS01' -BackupId '0f8fad5b-d9cb-469f-a165-70867728950e' -DryRun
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
        [ValidateCount(1, 200)]
        [ValidatePattern('^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}\z')]
        [string[]]$BackupId,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Restore execution history'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeExecutionHistoryRestore
            ArgumentList = @([string[]]$BackupId, $script:strExecutionHistoryKey, $script:strExecutionHistoryBackupKey)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
