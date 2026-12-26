Set-StrictMode -Version Latest

# Applications that are available to a user. The client shows them to that user only,
# so the reads and the changes run in the session of the signed-in user. The device
# registers a one-time scheduled task for that user, with an interactive logon and no
# password. The task runs the fixed script of this file and writes its result to the
# registry of the user. The device reads the result and removes the task and the key.
# The task also removes itself when its trigger expires, so a lost connection leaves no
# task behind. A dot-source of this file into DeviceInspectorCommon gives it the helpers
# of that module.

#region Script that runs in the session of the user

# Runs as the signed-in user. Its only argument is the request, as base64 JSON, so no
# value of the caller becomes part of the script text.
$script:scriptBlockUserSession = {
    param ([string]$Request)

    $ErrorActionPreference = 'Stop'
    $objRequest = [System.Text.Encoding]::UTF8.GetString([System.Convert]::FromBase64String($Request)) | ConvertFrom-Json
    $strOperation = [string]$objRequest.Operation
    $boolDryRun = [bool]$objRequest.DryRun
    $arrApplicationId = [string[]]@($objRequest.ApplicationId | Where-Object { $_ })
    $intWaitSecond = [int]$objRequest.WaitSecond
    $strRootKey = 'HKCU:\Software\DeviceInspector\UserRun'
    $strRunKey = '{0}\{1}' -f $strRootKey, [string]$objRequest.RunId
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[object]'

    # Keys that a run with a lost connection left behind.
    foreach ($objKey in @(Get-ChildItem -Path $strRootKey -ErrorAction SilentlyContinue)) {
        $objStamp = Get-ItemProperty -Path $objKey.PSPath -Name 'Stamp' -ErrorAction SilentlyContinue
        if ($null -ne $objStamp -and [datetime]::UtcNow.Ticks - [long]$objStamp.Stamp -gt [timespan]::FromDays(1).Ticks) {
            Remove-Item -Path $objKey.PSPath -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    $null = New-Item -Path $strRunKey -Force
    Set-ItemProperty -Path $strRunKey -Name 'Stamp' -Value ([string][datetime]::UtcNow.Ticks)

    $scriptBlockWrite = {
        param([bool]$boolSucceeded, [string]$strSummary, [bool]$boolDone)
        $hashtableResult = @{
            Succeeded = $boolSucceeded
            Summary   = $strSummary
            Steps     = [object[]]$listStep.ToArray()
            Detail    = [object[]]$listDetail.ToArray()
            Items     = [object[]]$listItem.ToArray()
        }
        Set-ItemProperty -Path $strRunKey -Name 'Result' -Value (ConvertTo-Json -InputObject $hashtableResult -Depth 4 -Compress)
        if ($boolDone) {
            Set-ItemProperty -Path $strRunKey -Name 'Done' -Value 1
        }
    }
    $scriptBlockList = {
        param($objInstance, [string]$strName)
        $objProperty = $objInstance.PSObject.Properties[$strName]
        if ($null -eq $objProperty) {
            return @()
        }
        return @($objProperty.Value | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
    }
    $scriptBlockValue = {
        param($objInstance, [string]$strName)
        $objProperty = $objInstance.PSObject.Properties[$strName]
        if ($null -eq $objProperty) {
            return $null
        }
        return $objProperty.Value
    }
    $scriptBlockRead = {
        @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Application' | Where-Object { -not $_.IsMachineTarget })
    }
    # A listed instance can name fewer allowed actions than the client offers.
    $scriptBlockSingle = {
        param($objApplication)
        if ($objApplication -is [Microsoft.Management.Infrastructure.CimInstance]) {
            try {
                return (Get-CimInstance -InputObject $objApplication)
            } catch {
                $listDetail.Add(('Application read of {0}: {1}' -f [string]$objApplication.Id, $_.Exception.Message))
            }
        }
        return $objApplication
    }
    $scriptBlockStateText = {
        param($objApplication)
        return ('install state {0}, evaluation state {1}, error code 0x{2:X8}' -f [string]$objApplication.InstallState, [int]$objApplication.EvaluationState, [long]$objApplication.ErrorCode)
    }

    try {
        $arrAll = @(& $scriptBlockRead)
        if ($strOperation -eq 'List') {
            foreach ($objListed in $arrAll) {
                $objApplication = & $scriptBlockSingle $objListed
                $listItem.Add([pscustomobject]@{
                        Id                = [string](& $scriptBlockValue $objApplication 'Id')
                        Revision          = [string](& $scriptBlockValue $objApplication 'Revision')
                        IsMachineTarget   = $false
                        Name              = [string](& $scriptBlockValue $objApplication 'Name')
                        Publisher         = [string](& $scriptBlockValue $objApplication 'Publisher')
                        SoftwareVersion   = [string](& $scriptBlockValue $objApplication 'SoftwareVersion')
                        InstallState      = [string](& $scriptBlockValue $objApplication 'InstallState')
                        EvaluationState   = [int](& $scriptBlockValue $objApplication 'EvaluationState')
                        ErrorCode         = [long](& $scriptBlockValue $objApplication 'ErrorCode')
                        PercentComplete   = [int](& $scriptBlockValue $objApplication 'PercentComplete')
                        AllowedActions    = [string[]]@(& $scriptBlockList $objApplication 'AllowedActions')
                        InProgressActions = [string[]]@(& $scriptBlockList $objApplication 'InProgressActions')
                    })
            }
            & $scriptBlockWrite $true ('{0} applications are available to the user.' -f $listItem.Count) $true
            return
        }

        $listTarget = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
        foreach ($strId in $arrApplicationId) {
            $arrMatch = @($arrAll | Where-Object { [string]$_.Id -eq $strId })
            if ($arrMatch.Count -ne 1) {
                $listStep.Add(('Skipped {0}: the user has {1} deployments with this ID. The action needs exactly one.' -f $strId, $arrMatch.Count))
                continue
            }
            $objApplication = & $scriptBlockSingle $arrMatch[0]
            if ($strOperation -eq 'Cancel') {
                $boolAllowed = (@(& $scriptBlockList $objApplication 'InProgressActions').Count -gt 0) -or (@(5, 6, 7, 8, 9, 10, 17, 18, 19, 20, 21, 28) -contains [int]$objApplication.EvaluationState)
                $strRefusal = 'no job is pending'
            } else {
                $boolAllowed = @(& $scriptBlockList $objApplication 'AllowedActions') -contains $strOperation
                $strRefusal = 'the client does not allow this action now'
            }
            if (-not $boolAllowed) {
                $listStep.Add(('Skipped {0}: {1} ({2}).' -f [string]$objApplication.Name, $strRefusal, (& $scriptBlockStateText $objApplication)))
                continue
            }
            $listStep.Add(('{0}, revision {1}: {2}.' -f [string]$objApplication.Name, [string]$objApplication.Revision, (& $scriptBlockStateText $objApplication)))
            $listTarget.Add([pscustomobject]@{
                    Id             = $strId
                    Revision       = [string]$objApplication.Revision
                    Name           = [string]$objApplication.Name
                    LastEvaluation = & $scriptBlockValue $objApplication 'LastEvalTime'
                    Activity       = $false
                    Result         = ''
                })
        }
        if ($listTarget.Count -eq 0) {
            & $scriptBlockWrite $false ('{0}: no application can take this action.' -f $strOperation) $true
            return
        }
        if ($boolDryRun) {
            foreach ($objTarget in $listTarget) {
                $listStep.Add(('Dry run: would call CCM_Application.{0} for {1} as the signed-in user.' -f $strOperation, $objTarget.Name))
            }
            & $scriptBlockWrite ($listTarget.Count -eq $arrApplicationId.Count) 'Dry run: the client allows the action. Nothing changed.' $true
            return
        }

        $listAccepted = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
        foreach ($objTarget in $listTarget) {
            $hashtableArgument = @{ Id = $objTarget.Id; Revision = $objTarget.Revision; IsMachineTarget = $false }
            if ($strOperation -ne 'Cancel') {
                $hashtableArgument['EnforcePreference'] = [uint32]0
                $hashtableArgument['Priority'] = 'High'
                $hashtableArgument['IsRebootIfNeeded'] = $false
            }
            try {
                $objReturn = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Application' -MethodName $strOperation -Arguments $hashtableArgument
            } catch {
                $listStep.Add(('{0} of {1} failed.' -f $strOperation, $objTarget.Name))
                $listDetail.Add(('{0} {1}: {2}' -f $strOperation, $objTarget.Name, $_.Exception.Message))
                continue
            }
            if ($null -ne $objReturn -and $null -ne $objReturn.PSObject.Properties['ReturnValue'] -and $null -ne $objReturn.ReturnValue -and [long]$objReturn.ReturnValue -ne 0) {
                $listStep.Add(('{0} of {1} returned {2}.' -f $strOperation, $objTarget.Name, $objReturn.ReturnValue))
                continue
            }
            $listStep.Add(('The client accepted {0} of {1}.' -f $strOperation, $objTarget.Name))
            $listAccepted.Add($objTarget)
        }
        & $scriptBlockWrite $false 'The client has the request. The outcome is not known yet.' $false

        $arrBusy = @(5, 6, 7, 10, 11, 12, 15, 20, 22, 23, 26, 27)
        $arrFailed = @(4, 16, 24, 25)
        $arrHold = @(8, 9, 17, 18, 19, 21, 28)
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        do {
            $arrOpen = @($listAccepted | Where-Object { $_.Result -eq '' })
            if ($arrOpen.Count -eq 0) {
                break
            }
            if ($intWaitSecond -gt 0) {
                Start-Sleep -Seconds 5
            }
            $arrNow = @(& $scriptBlockRead)
            foreach ($objTarget in $arrOpen) {
                $objApplication = $arrNow | Where-Object { [string]$_.Id -eq $objTarget.Id } | Select-Object -First 1
                if ($null -eq $objApplication) {
                    continue
                }
                $intState = [int]$objApplication.EvaluationState
                $boolBusy = (@(& $scriptBlockList $objApplication 'InProgressActions').Count -gt 0) -or ($arrBusy -contains $intState)
                if ($boolBusy -or (& $scriptBlockValue $objApplication 'LastEvalTime') -ne $objTarget.LastEvaluation) {
                    $objTarget.Activity = $true
                }
                if ($boolBusy) {
                    continue
                }
                # A state that is left from an earlier run stays for a short time after the request.
                $boolSettled = $objTarget.Activity -or $objWatch.Elapsed.TotalSeconds -ge 45
                $strInstallState = [string]$objApplication.InstallState
                $boolReached = switch ($strOperation) {
                    'Install' { $strInstallState -eq 'Installed' }
                    'Uninstall' { $strInstallState -eq 'NotInstalled' }
                    'Repair' { $strInstallState -eq 'Installed' -and $objTarget.Activity -and $arrFailed -notcontains $intState }
                    'Cancel' { $true }
                }
                if (@(13, 14) -contains $intState) {
                    $objTarget.Result = 'Done, restart pending'
                } elseif ($boolReached) {
                    $objTarget.Result = 'Done'
                } elseif ($boolSettled -and $arrFailed -contains $intState) {
                    $objTarget.Result = 'Failed'
                } elseif ($boolSettled -and $arrHold -contains $intState) {
                    $objTarget.Result = 'Waiting'
                }
                if ($objTarget.Result -ne '') {
                    $listStep.Add(('After the request: {0}: {1}, {2}.' -f $objTarget.Name, $objTarget.Result, (& $scriptBlockStateText $objApplication)))
                }
            }
        } while ($objWatch.Elapsed.TotalSeconds -lt $intWaitSecond)

        foreach ($objTarget in @($listAccepted | Where-Object { $_.Result -eq '' })) {
            $listStep.Add(('After the request: {0}: not finished when the wait ended. The client continues.' -f $objTarget.Name))
        }
        $intDone = @($listAccepted | Where-Object { $_.Result -like 'Done*' }).Count
        $strSummary = '{0}: {1} of {2} finished.' -f $strOperation, $intDone, $arrApplicationId.Count
        if (@($listAccepted | Where-Object { $_.Result -eq 'Done, restart pending' }).Count -gt 0) {
            $strSummary = '{0} A restart of the device is needed. The tool never restarts the device.' -f $strSummary
        }
        & $scriptBlockWrite ($intDone -eq $arrApplicationId.Count) $strSummary $true
    } catch {
        $listDetail.Add(('User session: {0}' -f $_.Exception.Message))
        & $scriptBlockWrite $false 'The run in the session of the user failed. The action log has the reason.' $true
    }
}

#endregion Script that runs in the session of the user

#region Remote script blocks

# Runs on the device. Lists the users that have a desktop session (the owner of an
# explorer.exe process).
$script:scriptBlockReadSignedInUser = {
    $ErrorActionPreference = 'Stop'
    $hashtableUser = @{}
    foreach ($objProcess in @(Get-CimInstance -ClassName 'Win32_Process' -Filter "Name = 'explorer.exe'")) {
        $strSid = [string](Invoke-CimMethod -InputObject $objProcess -MethodName 'GetOwnerSid').Sid
        if ($strSid -notmatch '^S-1-(5-21|12-1)-[0-9-]+\z') {
            continue
        }
        $objOwner = Invoke-CimMethod -InputObject $objProcess -MethodName 'GetOwner'
        $hashtableUser[$strSid] = [pscustomobject]@{
            Sid       = $strSid
            UserName  = '{0}\{1}' -f [string]$objOwner.Domain, [string]$objOwner.User
            SessionId = [int]$objProcess.SessionId
        }
    }
    @($hashtableUser.Values)
}

# Runs on the device as administrator. Starts the user script as one signed-in user and
# returns its result. A dry run of a change runs the same path; the user script then
# calls no method.
$script:scriptBlockChangeAsUser = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('List', 'Install', 'Uninstall', 'Repair', 'Cancel')][string]$Operation,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][string[]]$ApplicationId,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$UserName,
        [Parameter(Mandatory = $true)][int]$WaitSecond,
        [Parameter(Mandatory = $true)][string]$UserScript,
        [Parameter(Mandatory = $true)][string]$SignedInScript
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockEnd = {
        param([bool]$boolSucceeded, [string]$strSummary, [object[]]$arrItem = @(), [string]$strUser = '')
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail); Items = @($arrItem); UserName = $strUser }
    }
    try {
        $arrUser = @(& ([scriptblock]::Create($SignedInScript)))
    } catch {
        $listDetail.Add(('Signed-in users: {0}' -f $_.Exception.Message))
        return (& $scriptBlockEnd $false 'The signed-in users cannot be read. The action log has the reason.')
    }
    if ($UserName) {
        $arrMatch = @($arrUser | Where-Object { $_.UserName -eq $UserName })
    } else {
        $arrMatch = $arrUser
    }
    if ($arrMatch.Count -eq 0) {
        $strWho = 'No user is signed in to the device'
        if ($UserName) {
            $strWho = '{0} is not signed in to the device' -f $UserName
        }
        return (& $scriptBlockEnd $false ('{0}. An application of a user needs that user signed in.' -f $strWho))
    }
    if ($arrMatch.Count -gt 1) {
        return (& $scriptBlockEnd $false ('More than one user is signed in: {0}. Name the user.' -f (@($arrMatch | ForEach-Object { $_.UserName }) -join ', ')))
    }
    $objUser = $arrMatch[0]
    $listStep.Add(('User {0} is signed in, session {1}.' -f $objUser.UserName, $objUser.SessionId))

    $strRunId = [guid]::NewGuid().ToString('N')
    $strTaskName = 'DeviceInspector-UserRun-{0}' -f $strRunId
    $strRunKey = 'Registry::HKEY_USERS\{0}\Software\DeviceInspector\UserRun\{1}' -f $objUser.Sid, $strRunId
    $hashtableRequest = @{ RunId = $strRunId; Operation = $Operation; DryRun = $DryRun; ApplicationId = [object[]]@($ApplicationId); WaitSecond = $WaitSecond }
    $strRequest = [System.Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject $hashtableRequest -Compress)))
    # Indentation is removed to keep the encoded command under the length limit.
    $strBody = ($UserScript -split "`r?`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and -not $_.StartsWith('#') }) -join "`n"
    $strEncoded = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes(("& {{`n{0}`n}} '{1}'" -f $strBody, $strRequest)))

    $strConsoleHost = Join-Path -Path $env:SystemRoot -ChildPath 'System32\conhost.exe'
    $strPowerShell = Join-Path -Path $env:SystemRoot -ChildPath 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $strArgument = '--headless "{0}" -NoProfile -NonInteractive -EncodedCommand {1}' -f $strPowerShell, $strEncoded
    # Windows limits a command line to 32767 characters, with the quoted program path.
    if ($strConsoleHost.Length + $strArgument.Length + 3 -ge 32767) {
        return (& $scriptBlockEnd $false 'The request is too long for one run. Select fewer applications.' @() $objUser.UserName)
    }

    $boolRegistered = $false
    $objResult = $null
    $boolDone = $false
    try {
        # A headless console host opens no window, so the run does not take the focus of the user.
        $objAction = New-ScheduledTaskAction -Execute $strConsoleHost -Argument $strArgument
        $objPrincipal = New-ScheduledTaskPrincipal -UserId $objUser.UserName -LogonType Interactive -RunLevel Limited
        # The trigger is in the past, so it never fires. Its end lets the task delete itself.
        $objTrigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(-1)
        $objTrigger.EndBoundary = (Get-Date).AddSeconds($WaitSecond + 600).ToString('s')
        $objSettings = New-ScheduledTaskSettingsSet -DeleteExpiredTaskAfter (New-TimeSpan -Seconds 0) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Seconds ($WaitSecond + 300))
        $null = Register-ScheduledTask -TaskName $strTaskName -Action $objAction -Principal $objPrincipal -Trigger $objTrigger -Settings $objSettings
        $boolRegistered = $true
        Start-ScheduledTask -TaskName $strTaskName
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        do {
            Start-Sleep -Seconds 2
            $objValue = Get-ItemProperty -Path $strRunKey -ErrorAction SilentlyContinue
            if ($null -ne $objValue) {
                if ($null -ne $objValue.PSObject.Properties['Result']) {
                    $objResult = $objValue.Result | ConvertFrom-Json
                }
                $boolDone = $null -ne $objValue.PSObject.Properties['Done']
            }
            # Without a key after 60 seconds, the script did not start in the session.
            $boolStarted = $null -ne $objValue -or $objWatch.Elapsed.TotalSeconds -lt 60
        } while (-not $boolDone -and $boolStarted -and $objWatch.Elapsed.TotalSeconds -lt ($WaitSecond + 120))
    } catch {
        $listDetail.Add(('Run as user: {0}' -f $_.Exception.Message))
    } finally {
        if ($boolRegistered) {
            try {
                Unregister-ScheduledTask -TaskName $strTaskName -Confirm:$false
            } catch {
                $listStep.Add(('The task {0} could not be removed. It removes itself when its trigger expires.' -f $strTaskName))
                $listDetail.Add(('Task removal: {0}' -f $_.Exception.Message))
            }
        }
        # A script that still runs writes to its key. The next run removes old keys.
        if ($boolDone) {
            Remove-Item -Path $strRunKey -Recurse -Force -ErrorAction SilentlyContinue
        }
    }

    if ($null -eq $objResult) {
        return (& $scriptBlockEnd $false ('No result came from the session of {0}. Inspect the applications to see their state.' -f $objUser.UserName) @() $objUser.UserName)
    }
    foreach ($strStep in @($objResult.Steps)) {
        $listStep.Add([string]$strStep)
    }
    foreach ($strDetail in @($objResult.Detail)) {
        $listDetail.Add([string]$strDetail)
    }
    $strSummary = [string]$objResult.Summary
    if (-not $boolDone) {
        $strSummary = 'The run in the session of the user did not end in time. The client continues. Inspect the applications to see their state.'
    }
    & $scriptBlockEnd ($boolDone -and [bool]$objResult.Succeeded) $strSummary @($objResult.Items) $objUser.UserName
}

#endregion Remote script blocks

#region Public functions that read

function Get-DeviceInspectorSignedInUser {
    # .SYNOPSIS
    # Lists the users that are signed in to a device.
    #
    # .DESCRIPTION
    # Read-only. A user is signed in when an explorer.exe process runs as that user.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Get-DeviceInspectorSignedInUser -ComputerName 'WS01'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Sid, UserName, SessionId. A connection failure throws.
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
        $hashtableInvoke = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockReadSignedInUser }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        Invoke-ActionDeviceScript @hashtableInvoke | Where-Object { $null -ne $_ } | Select-Object -Property Sid, UserName, SessionId
    }
}

function Get-DeviceInspectorUserApplication {
    # .SYNOPSIS
    # Lists the applications that are available to a signed-in user of a device.
    #
    # .DESCRIPTION
    # Changes nothing in the client. Reads CCM_Application as the user, through a
    # one-time scheduled task that the function removes again. The client has no policy
    # for an available application of a user until the application is requested, so
    # the list holds required applications and applications that were requested
    # before. Invoke-DeviceInspectorUserApplicationRequest brings a new one. The
    # result comes from the session of the user, so a program of that user can change
    # it. It is not proof of the state of the device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER UserName
    # DOMAIN\user. Needed only when more than one user is signed in.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorUserApplication -ComputerName 'WS01').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, UserName, ReadAt, Items, Problems,
    # ProblemDetail.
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
        [ValidatePattern('^[^\\/"'']{1,64}\\[^\\/"'']{1,104}\z')]
        [string]$UserName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeAsUser
            ArgumentList = @($true, 'List', [string[]]@(), [string]$UserName, 60, $script:scriptBlockUserSession.ToString(), $script:scriptBlockReadSignedInUser.ToString())
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableInvoke['Credential'] = $Credential
        }
        $arrItem = @()
        $arrProblem = @()
        $arrDetail = @()
        $strUser = ''
        try {
            $objRaw = @(Invoke-ActionDeviceScript @hashtableInvoke) | Select-Object -Last 1
            if ($null -eq $objRaw) {
                $arrProblem = @('The device returned no result.')
            } else {
                $strUser = [string]$objRaw.UserName
                $arrItem = @($objRaw.Items | Where-Object { $null -ne $_ })
                $arrDetail = @($objRaw.Detail | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
                if (-not $objRaw.Succeeded) {
                    $arrProblem = @([string]$objRaw.Summary)
                }
            }
        } catch {
            $arrProblem = @('Cannot read {0}. The log file has the reason.' -f $ComputerName)
            $arrDetail = @([string]$_.Exception.Message)
        }
        foreach ($objItem in $arrItem) {
            $strErrorText = ''
            # The error text comes from the computer that runs the tool. The code comes
            # from the session of the user, so it can be any text.
            $longCode = [long]0
            $objCode = $objItem.PSObject.Properties['ErrorCode']
            if ($null -ne $objCode -and [long]::TryParse([string]$objCode.Value, [ref]$longCode) -and $longCode -ne 0 -and (Get-Command -Name Get-SuiteErrorText -ErrorAction SilentlyContinue)) {
                # The low 32 bits, as a signed number.
                $intCode = [System.BitConverter]::ToInt32([System.BitConverter]::GetBytes($longCode), 0)
                $strErrorText = ([string](Get-SuiteErrorText -Code $intCode)).Trim()
            }
            $objItem | Add-Member -NotePropertyName 'ErrorText' -NotePropertyValue $strErrorText -Force
        }
        [pscustomobject]@{
            ComputerName  = $ComputerName
            UserName      = $strUser
            ReadAt        = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            Items         = [object[]]$arrItem
            Problems      = [string[]]$arrProblem
            ProblemDetail = [string[]]$arrDetail
        }
    }
}

#endregion Public functions that read

#region Public functions that change

function Invoke-DeviceInspectorUserApplicationAction {
    # .SYNOPSIS
    # Installs, uninstalls, repairs or cancels applications that are available to a user.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM, in the session of the signed-in user. It refuses
    # when that user is not signed in. The client must allow the action (AllowedActions;
    # for Cancel, a pending job). No restart is forced. The run waits for the outcome.
    # With DryRun it calls no method. The outcome comes from the session of the user,
    # so a program of that user can change it. It is not proof of the state of the
    # device.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Operation
    # Install, Uninstall, Repair or Cancel.
    #
    # .PARAMETER ApplicationId
    # The Id values, from Get-DeviceInspectorUserApplication. 10 at most, because the
    # request travels on the command line of the task.
    #
    # .PARAMETER UserName
    # DOMAIN\user. Needed only when more than one user is signed in.
    #
    # .PARAMETER WaitSecond
    # The longest wait for the outcome. 0 reads the state once.
    #
    # .PARAMETER DryRun
    # Check the applications and list the calls only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorUserApplicationAction -ComputerName 'WS01' -Operation Install -ApplicationId 'ScopeId_X/Application_Y' -DryRun
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
    #
    # .NOTES
    # Non-throwing contract: a failure on the device gives Succeeded $false and a
    # Summary. A parameter outside its pattern throws before the function runs.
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
        [ValidateSet('Install', 'Uninstall', 'Repair', 'Cancel')]
        [string]$Operation,

        [Parameter(Mandatory = $true)]
        [ValidateCount(1, 10)]
        [ValidatePattern('^[A-Za-z0-9_./-]{1,200}\z')]
        [string[]]$ApplicationId,

        [Parameter(Mandatory = $false)]
        [ValidatePattern('^[^\\/"'']{1,64}\\[^\\/"'']{1,104}\z')]
        [string]$UserName,

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 3600)]
        [int]$WaitSecond = 600,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = ('{0} user application' -f $Operation)
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeAsUser
            ArgumentList = @($Operation, [string[]]$ApplicationId, [string]$UserName, $WaitSecond, $script:scriptBlockUserSession.ToString(), $script:scriptBlockReadSignedInUser.ToString())
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Get-DeviceInspectorUserApplicationCandidate {
    # .SYNOPSIS
    # Lists the applications of the site that an approval can send to a user.
    #
    # .DESCRIPTION
    # Reads the site only. An application is in the list when it has an available
    # deployment to a user collection that has the user as a member, which is what
    # Invoke-DeviceInspectorUserApplicationRequest needs. Membership through a user
    # group only is not recognized. Retired or expired applications and the
    # applications in ExcludeModelName are left out.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER UserName
    # DOMAIN\user.
    #
    # .PARAMETER ExcludeModelName
    # The model names that the client of the user lists.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive.
    #
    # .EXAMPLE
    # Get-DeviceInspectorUserApplicationCandidate -SiteServer 'sms01' -SiteCode 'XYZ' -UserName 'CONTOSO\user1'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Items (ModelName, Name, SoftwareVersion), Problems, ProblemDetail.
    #
    # .NOTES
    # Non-throwing contract: a failure gives a Problems text. A parameter outside its
    # pattern throws before the function runs.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261216.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[^\\/"'']{1,64}\\[^\\/"'']{1,104}\z')]
        [string]$UserName,

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [string[]]$ExcludeModelName = @(),

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $listItem = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $objConnection = $null
        try {
            $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
            if ($PSBoundParameters.ContainsKey('Credential')) {
                $hashtableConnect['Credential'] = $Credential
            }
            $objConnection = Connect-InspectorSite @hashtableConnect
            $strMember = $UserName.Replace('\', '\\')
            $arrDeployment = @(Get-CMApplicationDeployment -ErrorAction Stop | Where-Object { [int]$_.OfferTypeID -eq 2 })
            $hashtableMember = @{}
            $listName = New-Object -TypeName 'System.Collections.Generic.List[string]'
            foreach ($objDeployment in $arrDeployment) {
                $strCollection = [string]$objDeployment.TargetCollectionID
                if (-not $hashtableMember.ContainsKey($strCollection)) {
                    $hashtableMember[$strCollection] = @(Invoke-CMWmiQuery -Query ("SELECT ResourceID FROM SMS_FullCollectionMembership WHERE CollectionID = '{0}' AND SMSID = '{1}'" -f $strCollection, $strMember) -ErrorAction Stop).Count -gt 0
                }
                $strApplication = [string]$objDeployment.ApplicationName
                if ($hashtableMember[$strCollection] -and -not $listName.Contains($strApplication)) {
                    $listName.Add($strApplication)
                }
            }
            foreach ($strApplication in @($listName | Sort-Object)) {
                foreach ($objApplication in @(Get-CMApplication -Name $strApplication -DisableWildcardHandling -Fast -ErrorAction Stop -WarningAction SilentlyContinue)) {
                    if ($objApplication.IsExpired -or $ExcludeModelName -contains [string]$objApplication.ModelName) {
                        continue
                    }
                    $listItem.Add([pscustomobject]@{ ModelName = [string]$objApplication.ModelName; Name = [string]$objApplication.LocalizedDisplayName; SoftwareVersion = [string]$objApplication.SoftwareVersion })
                }
            }
        } catch {
            $listProblem.Add('The applications of the site cannot be read.')
            $listDetail.Add(('Application read: {0}' -f $_.Exception.Message))
        } finally {
            Disconnect-InspectorSite -Connection $objConnection
        }
        [pscustomobject]@{ Items = [object[]]$listItem.ToArray(); Problems = [string[]]$listProblem.ToArray(); ProblemDetail = [string[]]$listDetail.ToArray() }
    }
}

function Invoke-DeviceInspectorUserApplicationRequest {
    # .SYNOPSIS
    # Sends an application to a signed-in user of a device, or takes it back.
    #
    # .DESCRIPTION
    # Runs on the site with the ConfigurationManager cmdlets. Approve calls
    # SMS_UserApplicationRequest.CreateApprovedRequest with AutoInstall, so the client
    # gets the policy and installs the application after its next user policy. It is
    # for an application that is available to the user, with or without approval, that
    # the client does not list yet. It needs the user signed in to the device and an
    # available deployment to a user collection that has the user as a member. It
    # refuses when a request of this user for this device exists.
    #
    # Deny takes the request back. The application then leaves the list of the client
    # and stays installed, unless the site has the optional feature "Approve
    # application requests for users per device". Deny therefore refuses while the
    # application is installed. Uninstall it first. That check reads the list from the
    # session of the user, which a program of that user can change, so it guards
    # against a mistake and not against the user. With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER SiteServer
    # The SMS Provider computer.
    #
    # .PARAMETER SiteCode
    # The site code.
    #
    # .PARAMETER ModelName
    # The model name of the application (the Id of the client).
    #
    # .PARAMETER UserName
    # DOMAIN\user.
    #
    # .PARAMETER Operation
    # Approve or Deny.
    #
    # .PARAMETER DryRun
    # Check and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the site drive and the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorUserApplicationRequest -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'XYZ' -ModelName 'ScopeId_X/Application_Y' -UserName 'CONTOSO\user1' -Operation Approve -DryRun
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
        [ValidateNotNullOrEmpty()]
        [string]$SiteServer,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{3}\z')]
        [string]$SiteCode,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^ScopeId_[0-9A-Fa-f-]{36}/Application_[0-9A-Fa-f-]{36}\z')]
        [string]$ModelName,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[^\\/"'']{1,64}\\[^\\/"'']{1,104}\z')]
        [string]$UserName,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Approve', 'Deny')]
        [string]$Operation,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $boolDryRun = $DryRun.IsPresent
        $strAction = '{0} user application request' -f $Operation
        $strShortName = $ComputerName.Split('.')[0]
        $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $scriptBlockEnd = {
            param([bool]$boolSucceeded, [string]$strSummary)
            New-DeviceInspectorActionRecord -Action $strAction -ComputerName $ComputerName -DryRun $boolDryRun -Succeeded $boolSucceeded -Summary $strSummary -Steps ([string[]]$listStep.ToArray()) -Detail ([string[]]$listDetail.ToArray()) -Account (Get-DeviceInspectorActionAccount -Function 'Invoke-DeviceInspectorUserApplicationRequest' -Parameter @{ SiteServer = $SiteServer } -Credential $Credential)
        }
        $objConnection = $null
        $boolSent = $false
        try {
            $hashtableDevice = @{ ComputerName = $ComputerName }
            if ($PSBoundParameters.ContainsKey('Credential')) {
                $hashtableDevice['Credential'] = $Credential
            }
            if ($Operation -eq 'Approve') {
                if (@(Get-DeviceInspectorSignedInUser @hashtableDevice | Where-Object { $_.UserName -eq $UserName }).Count -eq 0) {
                    return (& $scriptBlockEnd $false ('{0} is not signed in to the device. An application of a user needs that user signed in.' -f $UserName))
                }
                $listStep.Add(('User {0} is signed in to the device.' -f $UserName))
            } else {
                $objList = Get-DeviceInspectorUserApplication @hashtableDevice -UserName $UserName
                if (@($objList.Problems).Count -gt 0) {
                    $listDetail.AddRange([string[]]@($objList.ProblemDetail))
                    return (& $scriptBlockEnd $false ('The applications of {0} cannot be read, so the request stays. {1}' -f $UserName, @($objList.Problems)[0]))
                }
                if (@($objList.Items | Where-Object { $_.Id -eq $ModelName -and $_.InstallState -eq 'Installed' }).Count -gt 0) {
                    return (& $scriptBlockEnd $false 'The application is installed. Uninstall it first, then deny the request.')
                }
                $listStep.Add('The application is not installed for the user.')
            }
            $hashtableConnect = @{ SiteServer = $SiteServer; SiteCode = $SiteCode }
            if ($PSBoundParameters.ContainsKey('Credential')) {
                $hashtableConnect['Credential'] = $Credential
            }
            $objConnection = Connect-InspectorSite @hashtableConnect
            $listStep.Add(('Site {0} on {1} answers.' -f $SiteCode, $SiteServer))
            $arrDevice = @(Get-CMDevice -Name $strShortName -Fast -DisableWildcardHandling -ErrorAction Stop -WarningAction SilentlyContinue)
            if ($arrDevice.Count -ne 1) {
                return (& $scriptBlockEnd $false ('The site has {0} device records named {1}. The change needs exactly one.' -f $arrDevice.Count, $strShortName))
            }
            $strClientGuid = [string]$arrDevice[0].SMSID
            if (-not $strClientGuid) {
                return (& $scriptBlockEnd $false ('The device record of {0} has no client ID.' -f $strShortName))
            }
            $arrApplication = @(Get-CMApplication -ModelName $ModelName -Fast -ErrorAction Stop)
            if ($arrApplication.Count -ne 1) {
                return (& $scriptBlockEnd $false ('The site has {0} applications with the model name {1}.' -f $arrApplication.Count, $ModelName))
            }
            $strName = [string]$arrApplication[0].LocalizedDisplayName
            $listStep.Add(('Application {0}.' -f $strName))
            $arrRequest = @(Get-CMApprovalRequest -ModelName $ModelName -User $UserName -ErrorAction Stop | Where-Object { [string]$_.RequestedMachine -eq $strShortName })
            if ($Operation -eq 'Approve') {
                # The request reaches any user, so the site must already offer the application to this one.
                $strMember = $UserName.Replace('\', '\\')
                $arrDeployment = @(Get-CMApplicationDeployment -Name $strName -DisableWildcardHandling -ErrorAction Stop | Where-Object { [int]$_.OfferTypeID -eq 2 })
                $arrTarget = @($arrDeployment | Where-Object {
                        @(Invoke-CMWmiQuery -Query ("SELECT ResourceID FROM SMS_FullCollectionMembership WHERE CollectionID = '{0}' AND SMSID = '{1}'" -f [string]$_.TargetCollectionID, $strMember) -ErrorAction Stop).Count -gt 0
                    })
                if ($arrTarget.Count -eq 0) {
                    return (& $scriptBlockEnd $false ('{0} has no available deployment to a user collection that has {1} as a member. Membership through a user group only is not recognized.' -f $strName, $UserName))
                }
                if ($arrRequest.Count -gt 0) {
                    return (& $scriptBlockEnd $false ('The site already has a request of {0} for {1} on this device. Use the console to change it.' -f $UserName, $strName))
                }
                if ($boolDryRun) {
                    $listStep.Add(('Dry run: would call SMS_UserApplicationRequest.CreateApprovedRequest with AutoInstall for {0}.' -f $UserName))
                    return (& $scriptBlockEnd $true 'Dry run: the request can be created. Nothing changed.')
                }
                $boolSent = $true
                $objReturn = Invoke-CMWmiMethod -ClassName 'SMS_UserApplicationRequest' -MethodName 'CreateApprovedRequest' -Parameter @{ ApplicationID = $ModelName; AutoInstall = $true; ClientGUID = $strClientGuid; Comments = 'Approved with Device Inspector'; Username = $UserName } -ErrorAction Stop
                if ($null -ne $objReturn -and $null -ne $objReturn.PSObject.Properties['ReturnValue'] -and [long]$objReturn.ReturnValue -ne 0) {
                    return (& $scriptBlockEnd $false ('The site refused the request (return value {0}).' -f $objReturn.ReturnValue))
                }
                $listStep.Add('Created the approved request.')
                return (& $scriptBlockEnd $true ('{0} is approved for {1}. The client installs it after its next user policy. To undo: uninstall it, then deny the request.' -f $strName, $UserName))
            }
            if ($arrRequest.Count -ne 1) {
                return (& $scriptBlockEnd $false ('The site has {0} requests of {1} for {2} on this device. The change needs exactly one.' -f $arrRequest.Count, $UserName, $strName))
            }
            if ($boolDryRun) {
                $listStep.Add('Dry run: would call Deny-CMApprovalRequest for the request.')
                return (& $scriptBlockEnd $true 'Dry run: the request can be denied. Nothing changed.')
            }
            $boolSent = $true
            Deny-CMApprovalRequest -InputObject $arrRequest[0] -Comment 'Denied with Device Inspector' -ErrorAction Stop | Out-Null
            $listStep.Add('Denied the request.')
            & $scriptBlockEnd $true ('The approval of {0} for {1} is taken back.' -f $strName, $UserName)
        } catch {
            $strRaw = $_.Exception.Message
            if ($_.Exception.Data.Contains('RawText')) {
                $strRaw = [string]$_.Exception.Data['RawText']
            }
            $listDetail.Add($strRaw)
            $strSummary = 'The request was not changed. The action log has the reason.'
            if ($boolSent) {
                $strSummary = 'The site gave an error after the change was sent. Check the approval requests in the console.'
            }
            & $scriptBlockEnd $false $strSummary
        } finally {
            if ($null -ne $objConnection) {
                Disconnect-InspectorSite -Connection $objConnection
            }
        }
    }
}

#endregion Public functions that change
