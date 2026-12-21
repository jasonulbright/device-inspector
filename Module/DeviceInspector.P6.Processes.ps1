# Processes of a device: list them with their owner, start one and stop one.
# The module dot-sources this file after DeviceInspectorActions.ps1 and uses its
# record and connection helpers. The read block and the read functions only read.
# Each change has a dry run that skips every call that changes state, and the
# window runs it only with Enable actions on and after a confirmation.

# Images that Windows or a service needs. The tool never stops them. The device
# asks Windows too (IsProcessCritical), so this list is not the only check.
$script:arrDeviceInspectorCriticalImage = @(
    'System Idle Process', 'System', 'Secure System', 'Registry', 'Memory Compression',
    'smss.exe', 'csrss.exe', 'wininit.exe', 'winlogon.exe', 'services.exe', 'lsass.exe',
    'LsaIso.exe', 'svchost.exe', 'fontdrvhost.exe', 'dwm.exe'
)

#region Remote script blocks

# Runs on the device. Only reads: Win32_Process and its GetOwner method.
$script:scriptBlockProcessList = {
    param (
        [Parameter(Mandatory = $true)][string[]]$CriticalImage,
        [Parameter(Mandatory = $true)][int]$RecentSeconds
    )

    $ErrorActionPreference = 'Stop'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $strFormat = 'yyyy-MM-ddTHH:mm:ss.ffffffZ'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $arrInstance = @(Get-CimInstance -ClassName 'Win32_Process')
    $dateNow = [datetime]::UtcNow

    # The processes that carry this connection: this one and its parents.
    $hashtableById = @{}
    foreach ($objInstance in $arrInstance) { $hashtableById[[int64]$objInstance.ProcessId] = $objInstance }
    $listOwnChain = New-Object -TypeName 'System.Collections.Generic.List[int64]'
    $longNext = [int64]$PID
    while ($longNext -gt 4 -and $hashtableById.ContainsKey($longNext) -and -not $listOwnChain.Contains($longNext)) {
        $listOwnChain.Add($longNext)
        $longNext = [int64]$hashtableById[$longNext].ParentProcessId
    }

    $intNoOwner = 0
    $listProcess = New-Object -TypeName 'System.Collections.Generic.List[object]'
    foreach ($objInstance in $arrInstance) {
        $longId = [int64]$objInstance.ProcessId
        $strName = [string]$objInstance.Name
        $strOwner = ''
        try {
            $objOwner = Invoke-CimMethod -InputObject $objInstance -MethodName 'GetOwner'
            if ([int64]$objOwner.ReturnValue -eq 0 -and -not [string]::IsNullOrEmpty([string]$objOwner.User)) {
                $strOwner = [string]$objOwner.User
                if (-not [string]::IsNullOrEmpty([string]$objOwner.Domain)) {
                    $strOwner = '{0}\{1}' -f $objOwner.Domain, $objOwner.User
                }
            }
        } catch {
            # A process can end between the list and this call.
            if ($listDetail.Count -lt 5) { $listDetail.Add(('Owner of process {0}: {1}' -f $longId, $_.Exception.Message)) }
        }
        if ($strOwner.Length -eq 0 -and $longId -gt 4) { $intNoOwner++ }
        $strStarted = ''
        $longAge = [int64]-1
        if ($null -ne $objInstance.CreationDate) {
            $dateStart = ([datetime]$objInstance.CreationDate).ToUniversalTime()
            $strStarted = $dateStart.ToString($strFormat, $objCulture)
            $longAge = [int64][math]::Max(0, [math]::Floor(($dateNow - $dateStart).TotalSeconds))
        }
        $strReason = ''
        if ($longId -le 4 -or $CriticalImage -contains $strName) {
            $strReason = 'Windows needs this process.'
        } elseif ($listOwnChain.Contains($longId)) {
            $strReason = 'This process carries the connection of the tool.'
        }
        $listProcess.Add([pscustomobject]@{
                Name            = $strName
                ProcessId       = $longId
                ParentProcessId = [int64]$objInstance.ParentProcessId
                Owner           = $strOwner
                SessionId       = [int64]$objInstance.SessionId
                ThreadCount     = [int64]$objInstance.ThreadCount
                WorkingSetBytes = [int64]$objInstance.WorkingSetSize
                StartedAt       = $strStarted
                AgeSeconds      = $longAge
                IsRecent        = ($longAge -ge 0 -and $longAge -le $RecentSeconds)
                ExecutablePath  = [string]$objInstance.ExecutablePath
                CommandLine     = [string]$objInstance.CommandLine
                ProtectedReason = $strReason
            })
    }
    if ($intNoOwner -gt 0) {
        $listProblem.Add(('The owner of {0} processes cannot be read.' -f $intNoOwner))
    }
    [pscustomobject]@{
        ReadAt    = $dateNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
        Processes = @($listProcess.ToArray())
        Problems  = @($listProblem)
        Detail    = @($listDetail)
    }
}

# Runs on the device. Ends one process. The caller names it by process ID, image
# name and start time, so a reused process ID never ends another process. The
# block holds an open handle from the check to the end call: Windows does not give
# the ID to a new process while a handle is open.
$script:scriptBlockProcessStop = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string[]]$CriticalImage,
        [Parameter(Mandatory = $true)][int64]$ProcessId,
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$StartedAt
    )

    $ErrorActionPreference = 'Stop'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $strFormat = 'yyyy-MM-ddTHH:mm:ss.ffffffZ'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockEnd = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }
    $scriptBlockRead = {
        Get-CimInstance -ClassName 'Win32_Process' -Filter ('ProcessId = {0}' -f $ProcessId) | Select-Object -First 1
    }
    $scriptBlockSame = {
        param($objInstance)
        if ($null -eq $objInstance -or $null -eq $objInstance.CreationDate) { return $false }
        $strNow = ([datetime]$objInstance.CreationDate).ToUniversalTime().ToString($strFormat, $objCulture)
        return ($strNow -eq $StartedAt -and [string]$objInstance.Name -eq $Name)
    }

    if ($ProcessId -le 4 -or $CriticalImage -contains $Name) {
        return (& $scriptBlockEnd $false ('{0} (process {1}) is a process that Windows needs. The tool does not stop it.' -f $Name, $ProcessId))
    }
    try {
        $objTarget = & $scriptBlockRead
        if ($null -eq $objTarget) {
            return (& $scriptBlockEnd $false ('Process {0} does not run now. List the processes again.' -f $ProcessId))
        }
        if ($CriticalImage -contains [string]$objTarget.Name) {
            return (& $scriptBlockEnd $false ('Process {0} is {1}, a process that Windows needs. The tool does not stop it.' -f $ProcessId, $objTarget.Name))
        }
        if (-not (& $scriptBlockSame $objTarget)) {
            return (& $scriptBlockEnd $false ('Process ID {0} now belongs to another process. Nothing was stopped. List the processes again.' -f $ProcessId))
        }
        $listStep.Add(('Process {0} {1}, started {2}.' -f $ProcessId, $Name, $StartedAt))
        $longNext = [int64]$PID
        $listSeen = New-Object -TypeName 'System.Collections.Generic.List[int64]'
        while ($longNext -gt 4 -and -not $listSeen.Contains($longNext)) {
            if ($longNext -eq $ProcessId) {
                return (& $scriptBlockEnd $false ('Process {0} carries the connection of the tool. The tool does not stop it.' -f $ProcessId))
            }
            $listSeen.Add($longNext)
            $objParent = Get-CimInstance -ClassName 'Win32_Process' -Filter ('ProcessId = {0}' -f $longNext) | Select-Object -First 1
            if ($null -eq $objParent) { break }
            $longNext = [int64]$objParent.ParentProcessId
        }
    } catch {
        $listDetail.Add(('Process read: {0}' -f $_.Exception.Message))
        return (& $scriptBlockEnd $false 'The processes of the device cannot be read. The action log has the reason.')
    }

    $ptrProcess = [System.IntPtr]::Zero
    try {
        try {
            if (-not ('DeviceInspectorNative.ProcessCheck' -as [type])) {
                Add-Type -Namespace 'DeviceInspectorNative' -Name 'ProcessCheck' -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern System.IntPtr OpenProcess(uint access, bool inherit, uint processId);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool IsProcessCritical(System.IntPtr process, out bool critical);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool CloseHandle(System.IntPtr handle);
'@
            }
            # 0x1000 is PROCESS_QUERY_LIMITED_INFORMATION.
            $ptrProcess = [DeviceInspectorNative.ProcessCheck]::OpenProcess(0x1000, $false, [uint32]$ProcessId)
            if ($ptrProcess -eq [System.IntPtr]::Zero) {
                throw ('OpenProcess failed with error {0}.' -f [System.Runtime.InteropServices.Marshal]::GetLastWin32Error())
            }
            $boolCritical = $false
            if (-not [DeviceInspectorNative.ProcessCheck]::IsProcessCritical($ptrProcess, [ref]$boolCritical)) {
                throw ('IsProcessCritical failed with error {0}.' -f [System.Runtime.InteropServices.Marshal]::GetLastWin32Error())
            }
        } catch {
            $listDetail.Add(('Critical process check: {0}' -f $_.Exception.Message))
            return (& $scriptBlockEnd $false ('The device cannot check whether process {0} is critical. The tool does not stop it.' -f $ProcessId))
        }
        if ($boolCritical) {
            return (& $scriptBlockEnd $false ('Windows marks {0} (process {1}) as critical. The tool does not stop it.' -f $Name, $ProcessId))
        }
        $listStep.Add('Windows does not mark the process as critical.')
        try {
            $objTarget = & $scriptBlockRead
            if (-not (& $scriptBlockSame $objTarget)) {
                return (& $scriptBlockEnd $false ('Process {0} ended or changed during the check. Nothing was stopped.' -f $ProcessId))
            }
            if ($DryRun) {
                $listStep.Add(('Dry run: would call Win32_Process.Terminate for process {0}.' -f $ProcessId))
                return (& $scriptBlockEnd $true 'Dry run: the process runs and can be stopped. Nothing changed.')
            }
            $objReturn = Invoke-CimMethod -InputObject $objTarget -MethodName 'Terminate' -Arguments @{ Reason = [uint32]1 }
        } catch {
            $listDetail.Add(('Terminate: {0}' -f $_.Exception.Message))
            return (& $scriptBlockEnd $false ('Process {0} did not stop. The action log has the reason.' -f $ProcessId))
        }
        if ([int64]$objReturn.ReturnValue -ne 0) {
            $listStep.Add(('Terminate returned {0}.' -f $objReturn.ReturnValue))
            return (& $scriptBlockEnd $false ('Process {0} did not stop (return value {1}).' -f $ProcessId, $objReturn.ReturnValue))
        }
        $listStep.Add('Terminate returned 0.')
    } finally {
        if ($ptrProcess -ne [System.IntPtr]::Zero) {
            $null = [DeviceInspectorNative.ProcessCheck]::CloseHandle($ptrProcess)
        }
    }

    try {
        $boolRuns = $true
        for ($intTry = 0; $intTry -lt 20 -and $boolRuns; $intTry++) {
            $boolRuns = & $scriptBlockSame (& $scriptBlockRead)
            if ($boolRuns) { Start-Sleep -Milliseconds 500 }
        }
    } catch {
        $listDetail.Add(('Read after Terminate: {0}' -f $_.Exception.Message))
        return (& $scriptBlockEnd $false ('Windows accepted the stop of process {0}, but the device cannot confirm that it ended.' -f $ProcessId))
    }
    if ($boolRuns) {
        return (& $scriptBlockEnd $false ('Windows accepted the stop, but process {0} still runs after 10 seconds.' -f $ProcessId))
    }
    $listStep.Add(('Process {0} is gone.' -f $ProcessId))
    & $scriptBlockEnd $true ('{0} (process {1}) stopped.' -f $Name, $ProcessId)
}

# Runs on the device. Starts one process with Win32_Process.Create. It runs as the
# account of the connection, with no window that a person at the device can see.
$script:scriptBlockProcessStart = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$CommandLine
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockEnd = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }
    # The log gets the program only: arguments can hold a password.
    $strProgram = ''
    if ($CommandLine -match '^\s*"([^"]+)"') {
        $strProgram = $Matches[1]
    } else {
        # A path with spaces and no quotes counts only when that file is on the device.
        # Otherwise the first word is the program, so no argument reaches the log.
        $strProgram = ($CommandLine.Trim() -split '\s+')[0]
        foreach ($objMatch in [regex]::Matches($CommandLine, '(?i)\.(?:exe|com|bat|cmd)(?=\s|\z)')) {
            $strPath = $CommandLine.Substring(0, $objMatch.Index + $objMatch.Length).TrimStart()
            if ($strPath -match '^[A-Za-z]:\\[^"<>|*?]*\z' -and (Test-Path -LiteralPath $strPath -PathType Leaf)) {
                $strProgram = $strPath
                break
            }
        }
    }
    $listStep.Add(('Program: {0}' -f $strProgram))
    if ($DryRun) {
        try {
            $null = Get-CimClass -ClassName 'Win32_Process'
        } catch {
            $listDetail.Add(('Class read: {0}' -f $_.Exception.Message))
            return (& $scriptBlockEnd $false 'Win32_Process cannot be read on the device. The action log has the reason.')
        }
        $listStep.Add('Dry run: would call Win32_Process.Create with this command line.')
        return (& $scriptBlockEnd $true 'Dry run: the device answers. Nothing changed.')
    }
    try {
        $objReturn = Invoke-CimMethod -ClassName 'Win32_Process' -MethodName 'Create' -Arguments @{ CommandLine = $CommandLine }
    } catch {
        $listDetail.Add(('Create: {0}' -f $_.Exception.Message))
        return (& $scriptBlockEnd $false 'The process did not start. The action log has the reason.')
    }
    if ([int64]$objReturn.ReturnValue -ne 0) {
        $listStep.Add(('Create returned {0}.' -f $objReturn.ReturnValue))
        return (& $scriptBlockEnd $false ('The process did not start (return value {0}).' -f $objReturn.ReturnValue))
    }
    $listStep.Add(('Started process ID {0}.' -f $objReturn.ProcessId))
    & $scriptBlockEnd $true ('The process started with process ID {0}. It runs with no window on the device.' -f $objReturn.ProcessId)
}

#endregion Remote script blocks

#region Public functions

function Get-DeviceInspectorProcessList {
    # .SYNOPSIS
    # Lists the processes of a device with their owner.
    #
    # .DESCRIPTION
    # Runs one fixed script block on the device with Invoke-Command. It reads
    # Win32_Process and calls only its GetOwner method. Call it again to refresh.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER RecentSeconds
    # A process that started at most this many seconds ago (device clock) has
    # IsRecent $true.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objList = Get-DeviceInspectorProcessList -ComputerName 'WS01'
    #
    # # $objList.Processes[0].Name, .ProcessId, .Owner
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, ReadAt (UTC), Count, Processes, Problems and
    # Detail. Each process has Name, ProcessId, ParentProcessId, Owner, SessionId,
    # ThreadCount, WorkingSetBytes, StartedAt (UTC), AgeSeconds, IsRecent,
    # ExecutablePath, CommandLine and ProtectedReason. A process with a
    # ProtectedReason cannot be stopped.
    #
    # .NOTES
    # Throws when the device does not answer.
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

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 86400)]
        [int]$RecentSeconds = 60,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableArgument = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockProcessList
            ArgumentList = @([string[]]$script:arrDeviceInspectorCriticalImage, $RecentSeconds)
            ErrorAction  = 'Stop'
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        $objRaw = Invoke-InspectorRemoteCommand -Argument $hashtableArgument

        $arrProcess = @(@($objRaw.Processes) | Where-Object { $null -ne $_ } |
                Sort-Object -Property Name, ProcessId |
                Select-Object -Property Name, ProcessId, ParentProcessId, Owner, SessionId, ThreadCount, WorkingSetBytes, StartedAt, AgeSeconds, IsRecent, ExecutablePath, CommandLine, ProtectedReason)
        [pscustomobject]@{
            ComputerName = $ComputerName
            ReadAt       = [string]$objRaw.ReadAt
            Count        = $arrProcess.Count
            Processes    = $arrProcess
            Problems     = [string[]]@($objRaw.Problems | Where-Object { $null -ne $_ })
            Detail       = [string[]]@($objRaw.Detail | Where-Object { $null -ne $_ })
        }
    }
}

function Select-DeviceInspectorProcess {
    # .SYNOPSIS
    # Returns the processes that match a filter text.
    #
    # .DESCRIPTION
    # The text matches any part of the name, the process ID, the executable path or
    # the command line. Case does not matter. Wildcard characters are plain text.
    # An empty text returns all processes.
    #
    # .PARAMETER Process
    # The processes of Get-DeviceInspectorProcessList.
    #
    # .PARAMETER Text
    # The filter text.
    #
    # .EXAMPLE
    # @(Select-DeviceInspectorProcess -Process $objList.Processes -Text 'ccm').Count
    #
    # # The number of matching processes.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] The matching processes. Wrap the call in @() to count them.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [object[]]$Process,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Text = ''
    )

    process {
        $strText = $Text.Trim()
        foreach ($objProcess in @($Process)) {
            if ($null -eq $objProcess) { continue }
            if ($strText.Length -eq 0) {
                $objProcess
                continue
            }
            foreach ($strValue in @([string]$objProcess.Name, [string]$objProcess.ProcessId, [string]$objProcess.ExecutablePath, [string]$objProcess.CommandLine)) {
                if ($strValue.IndexOf($strText, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    $objProcess
                    break
                }
            }
        }
    }
}

function ConvertTo-DeviceInspectorProcessJson {
    # .SYNOPSIS
    # Returns one process row as JSON text.
    #
    # .DESCRIPTION
    # For the copy of a row. The command line and the path of a row are plain
    # properties and need no function.
    #
    # .PARAMETER Process
    # One process of Get-DeviceInspectorProcessList.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorProcessJson -Process $objList.Processes[0]
    #
    # # { "Name": "...", "ProcessId": 4, ... }
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The JSON text.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [pscustomobject]$Process
    )

    process {
        $Process | ConvertTo-Json -Depth 2
    }
}

function Invoke-DeviceInspectorProcessStop {
    # .SYNOPSIS
    # Stops one process on a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM with Win32_Process.Terminate. The caller names
    # the process by process ID, image name and start time from the process list.
    # The device refuses when the ID now belongs to another process, when the
    # process is one that Windows needs (a fixed list, or IsProcessCritical), when
    # the check cannot run, and when the process carries the connection of the
    # tool. With DryRun it does the same checks and stops nothing. A stop of
    # several processes is one call for each process.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER ProcessId
    # The process ID.
    #
    # .PARAMETER Name
    # The image name of the row.
    #
    # .PARAMETER StartedAt
    # The StartedAt text of the row.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorProcessStop -ComputerName 'WS01' -ProcessId $objRow.ProcessId -Name $objRow.Name -StartedAt $objRow.StartedAt -DryRun
    #
    # # Checks the process. Nothing changes.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Non-throwing contract: a failure gives Succeeded $false and a Summary. A
    # parameter outside its pattern throws before the function runs.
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
        [ValidateRange(0, 4294967295)]
        [int64]$ProcessId,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [ValidatePattern('^(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{6}Z)?\z')]
        [string]$StartedAt,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Stop process'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockProcessStop
            ArgumentList = @([string[]]$script:arrDeviceInspectorCriticalImage, $ProcessId, $Name, $StartedAt)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Invoke-DeviceInspectorProcessStart {
    # .SYNOPSIS
    # Starts a process on a device from a command line.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM with Win32_Process.Create. The process runs as
    # the account of the connection, with no window that a person at the device
    # can see. Give a full path when the program is not in the search path of the
    # WMI service. The action log gets the program
    # path only, not the arguments. With DryRun nothing starts.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER CommandLine
    # The command line.
    #
    # .PARAMETER DryRun
    # List the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorProcessStart -ComputerName 'WS01' -CommandLine 'C:\Windows\System32\gpupdate.exe /force' -DryRun
    #
    # # Lists the command line. Nothing changes.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord. The property ProcessId
    # holds the ID of the new process, or 0.
    #
    # .NOTES
    # Non-throwing contract: a failure gives Succeeded $false and a Summary.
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
        [ValidatePattern('^(?=.*\S)[^\x00-\x1F]{1,8191}\z')]
        [string]$CommandLine,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Start process'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockProcessStart
            ArgumentList = @($CommandLine)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        $objResult = Invoke-ActionOnDevice @hashtableAction
        $longId = [int64]0
        foreach ($strStep in @($objResult.Steps)) {
            if ($strStep -match '^Started process ID (\d+)\.\z') { $longId = [int64]$Matches[1] }
        }
        Add-Member -InputObject $objResult -NotePropertyName 'ProcessId' -NotePropertyValue $longId -Force
        $objResult
    }
}

#endregion Public functions
