Set-StrictMode -Version Latest

# Packages, programs and application deployments of one device. The module dot-sources
# this file, so its functions belong to DeviceInspectorCommon and use its helpers.
# The script blocks named scriptBlockRead* only read the device; a test parses them and
# rejects every command that changes state. The script blocks named scriptBlockChange*
# change the device. Each of them takes the dry run as a mandatory first argument.

#region Remote script blocks that read

# Runs on the device. Lists CCM_Application with the fields that a list shows.
$script:scriptBlockReadDeployedApplication = {
    param ([Parameter(Mandatory = $true)][bool]$IncludeIcon)

    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockValue = {
        param($objInstance, [string]$strName)
        $objProperty = $objInstance.PSObject.Properties[$strName]
        if ($null -eq $objProperty) {
            return $null
        }
        return $objProperty.Value
    }
    $scriptBlockTime = {
        param($objValue)
        if ($null -eq $objValue) {
            return ''
        }
        return ([datetime]$objValue).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
    }
    try {
        foreach ($objListed in @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Application')) {
            # A listed instance can name fewer allowed actions than the client offers.
            # The read of the single instance computes them, one more read for each application.
            $objApplication = $objListed
            if ($objListed -is [Microsoft.Management.Infrastructure.CimInstance]) {
                $objApplication = Get-CimInstance -InputObject $objListed
            }
            $strIcon = ''
            if ($IncludeIcon) {
                $strIcon = [string](& $scriptBlockValue $objApplication 'Icon')
            }
            $listItem.Add([pscustomobject]@{
                    Id                = [string](& $scriptBlockValue $objApplication 'Id')
                    Revision          = [string](& $scriptBlockValue $objApplication 'Revision')
                    IsMachineTarget   = [bool](& $scriptBlockValue $objApplication 'IsMachineTarget')
                    Name              = [string](& $scriptBlockValue $objApplication 'Name')
                    Publisher         = [string](& $scriptBlockValue $objApplication 'Publisher')
                    SoftwareVersion   = [string](& $scriptBlockValue $objApplication 'SoftwareVersion')
                    Description       = [string](& $scriptBlockValue $objApplication 'Description')
                    ApplicabilityState = [string](& $scriptBlockValue $objApplication 'ApplicabilityState')
                    ResolvedState     = [string](& $scriptBlockValue $objApplication 'ResolvedState')
                    InstallState      = [string](& $scriptBlockValue $objApplication 'InstallState')
                    EvaluationState   = [int](& $scriptBlockValue $objApplication 'EvaluationState')
                    ErrorCode         = [long](& $scriptBlockValue $objApplication 'ErrorCode')
                    PercentComplete   = [int](& $scriptBlockValue $objApplication 'PercentComplete')
                    LastEvaluation    = (& $scriptBlockTime (& $scriptBlockValue $objApplication 'LastEvalTime'))
                    LastInstall       = (& $scriptBlockTime (& $scriptBlockValue $objApplication 'LastInstallTime'))
                    Deadline          = (& $scriptBlockTime (& $scriptBlockValue $objApplication 'Deadline'))
                    Released          = (& $scriptBlockTime (& $scriptBlockValue $objApplication 'ReleaseDate'))
                    IsPreflightOnly   = [bool](& $scriptBlockValue $objApplication 'IsPreflightOnly')
                    UserUIExperience  = [bool](& $scriptBlockValue $objApplication 'UserUIExperience')
                    AllowedActions    = [string[]]@(& $scriptBlockValue $objApplication 'AllowedActions' | Where-Object { $null -ne $_ })
                    InProgressActions = [string[]]@(& $scriptBlockValue $objApplication 'InProgressActions' | Where-Object { $null -ne $_ })
                    Icon              = $strIcon
                })
        }
    } catch {
        $listProblem.Add('Application deployments: the read failed. The log file has the reason.')
        $listDetail.Add(('Application deployments: {0}' -f $_.Exception.Message))
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

# Runs on the device. Lists the programs and task sequences of the client SDK
# (CCM_Program) and of the machine policy (CCM_SoftwareDistribution, which also holds
# CCM_TaskSequence), one row for each PackageID and ProgramID and advertisement.
$script:scriptBlockReadDeployedProgram = {
    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockValue = {
        param($objInstance, [string]$strName)
        if ($null -eq $objInstance) {
            return $null
        }
        $objProperty = $objInstance.PSObject.Properties[$strName]
        if ($null -eq $objProperty) {
            return $null
        }
        return $objProperty.Value
    }
    $scriptBlockTime = {
        param($objValue)
        if ($null -eq $objValue) {
            return ''
        }
        return ([datetime]$objValue).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
    }

    # The newest run of one program in the execution history of the computer, or $null.
    # CCM_Program does not list a required deployment that is not published, and the
    # history stores the start time as local time.
    $scriptBlockHistory = {
        param([string]$strPackageId, [string]$strProgramId)
        $strKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Software Distribution\Execution History\System\{0}' -f $strPackageId
        $objNewest = $null
        foreach ($objKey in @(Get-ChildItem -Path $strKey -ErrorAction SilentlyContinue)) {
            $objValue = Get-ItemProperty -Path $objKey.PSPath -ErrorAction SilentlyContinue
            if ($null -eq $objValue -or [string]$objValue._ProgramID -ne $strProgramId) {
                continue
            }
            $datetimeStart = [datetime]::MinValue
            if (-not [datetime]::TryParseExact([string]$objValue._RunStartTime, 'yyyy/MM/dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$datetimeStart)) {
                continue
            }
            if ($null -eq $objNewest -or $datetimeStart -gt $objNewest.Start) {
                $objNewest = [pscustomobject]@{ Start = $datetimeStart; State = [string]$objValue._State; ExitCode = [string]$objValue.SuccessOrFailureCode }
            }
        }
        return $objNewest
    }

    # Command lines lose the value of each argument whose name looks like a secret.
    $scriptBlockMask = {
        param([string]$strLine)
        $strName = '[A-Za-z0-9_.-]*(?:pass|pwd|pw|secret|token|apikey|productkey|licensekey|cred)[A-Za-z0-9_.-]*'
        $strQuoted = '"[^"]*"|''[^'']*'''
        # A quoted "name=value" argument is a secret up to its closing quote.
        $strLine = [regex]::Replace($strLine, ('(?i)(["''])((?:/|--?)?{0}\s*[=:]\s*)(?:(?!\1).)+(\1|\z)' -f $strName), '$1$2********$3')
        $strLine = [regex]::Replace($strLine, ('(?i)({0}\s*[=:]\s*)(?!\*{{8}})({1}|\S+)' -f $strName, $strQuoted), '$1********')
        [regex]::Replace($strLine, ('(?i)((?<=\s)(?:/|--?){0}\s+)(?![-/])({1}|\S+)' -f $strName, $strQuoted), '$1********')
    }

    $arrProgram = @()
    try {
        $arrProgram = @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Program')
    } catch {
        $listProblem.Add('Programs of the client SDK: the read failed. The log file has the reason.')
        $listDetail.Add(('Programs of the client SDK: {0}' -f $_.Exception.Message))
    }
    $arrPolicy = @()
    try {
        $arrPolicy = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_SoftwareDistribution')
    } catch {
        $listProblem.Add('Deployments of the machine policy: the read failed. The log file has the reason.')
        $listDetail.Add(('Deployments of the machine policy: {0}' -f $_.Exception.Message))
    }

    $hashtableProgram = @{}
    foreach ($objProgram in $arrProgram) {
        $hashtableProgram[('{0}|{1}' -f [string]$objProgram.PackageID, [string]$objProgram.ProgramID)] = $objProgram
    }
    $hashtableSeen = @{}
    $arrSource = @(foreach ($objPolicy in $arrPolicy) {
            $strKey = '{0}|{1}' -f [string](& $scriptBlockValue $objPolicy 'PKG_PackageID'), [string](& $scriptBlockValue $objPolicy 'PRG_ProgramID')
            $hashtableSeen[$strKey] = $true
            @{ Key = $strKey; Policy = $objPolicy; Program = $hashtableProgram[$strKey] }
        }
        foreach ($strKey in $hashtableProgram.Keys) {
            if (-not $hashtableSeen.ContainsKey($strKey)) {
                @{ Key = $strKey; Policy = $null; Program = $hashtableProgram[$strKey] }
            }
        })

    foreach ($hashtableRow in $arrSource) {
        $objPolicy = $hashtableRow.Policy
        $objProgram = $hashtableRow.Program
        $strPackageId, $strProgramId = $hashtableRow.Key.Split([char[]]'|', 2)
        $hashtablePolicy = [ordered]@{}
        if ($null -ne $objPolicy) {
            foreach ($objProperty in @($objPolicy.CimInstanceProperties | Where-Object { $_.Name -match '^(ADV|PKG|PRG|TS)_' -and $_.Name -ne 'TS_Sequence' } | Sort-Object -Property Name)) {
                $hashtablePolicy[$objProperty.Name] = $objProperty.Value
                if ($objProperty.Name -eq 'PRG_CommandLine') {
                    $hashtablePolicy[$objProperty.Name] = & $scriptBlockMask ([string]$objProperty.Value)
                }
            }
        }
        $boolTaskSequence = [bool](& $scriptBlockValue $objProgram 'TaskSequence')
        if ($null -ne $objPolicy -and $objPolicy.CimClass.CimClassName -eq 'CCM_TaskSequence') {
            $boolTaskSequence = $true
        }
        $strSource = 'Client SDK'
        if ($null -ne $objPolicy) {
            $strSource = 'Machine policy'
            if ($null -ne $objProgram) {
                $strSource = 'Client SDK and machine policy'
            }
        }
        $strName = [string](& $scriptBlockValue $objProgram 'Name')
        if ([string]::IsNullOrEmpty($strName)) {
            $strName = [string](& $scriptBlockValue $objPolicy 'PRG_ProgramName')
        }
        $strPackageName = [string](& $scriptBlockValue $objProgram 'PackageName')
        if ([string]::IsNullOrEmpty($strPackageName)) {
            $strPackageName = [string](& $scriptBlockValue $objPolicy 'PKG_Name')
        }
        $strType = 'Program'
        if ($boolTaskSequence) {
            $strType = 'Task sequence'
        }
        $strLastStatus = [string](& $scriptBlockValue $objProgram 'LastRunStatus')
        $longExitCode = [long](& $scriptBlockValue $objProgram 'LastExitCode')
        $strLastRun = & $scriptBlockTime (& $scriptBlockValue $objProgram 'LastRunTime')
        try {
            $objHistory = & $scriptBlockHistory $strPackageId $strProgramId
            if ($null -ne $objHistory) {
                $strLastStatus = $objHistory.State
                $strLastRun = & $scriptBlockTime $objHistory.Start
                [void][long]::TryParse($objHistory.ExitCode, [ref]$longExitCode)
            }
        } catch {
            $listDetail.Add(('Execution history of {0}: {1}' -f $strPackageId, $_.Exception.Message))
        }
        $listItem.Add([pscustomobject]@{
                Type              = $strType
                Source            = $strSource
                Name              = $strName
                PackageName       = $strPackageName
                PackageID         = $strPackageId
                ProgramID         = $strProgramId
                AdvertisementID   = [string](& $scriptBlockValue $objPolicy 'ADV_AdvertisementID')
                Manufacturer      = [string](& $scriptBlockValue $objPolicy 'PKG_Manufacturer')
                Version           = [string](& $scriptBlockValue $objPolicy 'PKG_version')
                SourceVersion     = [string](& $scriptBlockValue $objPolicy 'PKG_SourceVersion')
                Language          = [string](& $scriptBlockValue $objPolicy 'PKG_Language')
                CommandLine       = & $scriptBlockMask ([string](& $scriptBlockValue $objPolicy 'PRG_CommandLine'))
                IsRequired        = [bool](& $scriptBlockValue $objPolicy 'ADV_MandatoryAssignments')
                RepeatRunBehavior = [string](& $scriptBlockValue $objPolicy 'ADV_RepeatRunBehavior')
                Published         = [bool](& $scriptBlockValue $objProgram 'Published')
                EvaluationState   = [int](& $scriptBlockValue $objProgram 'EvaluationState')
                LastRunStatus     = $strLastStatus
                LastExitCode      = $longExitCode
                LastRunTime       = $strLastRun
                Available         = (& $scriptBlockTime (& $scriptBlockValue $objProgram 'ActivationTime'))
                Expires           = (& $scriptBlockTime (& $scriptBlockValue $objProgram 'ExpirationTime'))
                RestartRequired   = [bool](& $scriptBlockValue $objProgram 'RestartRequired')
                Policy            = $hashtablePolicy
            })
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

# Runs on the device. Reads the values of the uninstall keys that the inspection does
# not carry: install folder, install source and estimated size.
$script:scriptBlockReadInstalledProductDetail = {
    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $arrKeyPath = @(
        @{ View = '64-bit'; Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*' }
        @{ View = '32-bit'; Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*' }
    )
    $scriptBlockValue = {
        param($objEntry, [string]$strName)
        $objProperty = $objEntry.PSObject.Properties[$strName]
        if ($null -eq $objProperty -or $null -eq $objProperty.Value) {
            return ''
        }
        return [string]$objProperty.Value
    }
    try {
        foreach ($hashtableKeyPath in $arrKeyPath) {
            foreach ($objEntry in @(Get-ItemProperty -Path $hashtableKeyPath.Path -ErrorAction SilentlyContinue)) {
                if ([string]::IsNullOrWhiteSpace((& $scriptBlockValue $objEntry 'DisplayName'))) {
                    continue
                }
                $longSize = [long]0
                [void][long]::TryParse((& $scriptBlockValue $objEntry 'EstimatedSize'), [ref]$longSize)
                $listItem.Add([pscustomobject]@{
                        View            = $hashtableKeyPath.View
                        KeyName         = [string]$objEntry.PSChildName
                        Name            = (& $scriptBlockValue $objEntry 'DisplayName').Trim()
                        InstallLocation = (& $scriptBlockValue $objEntry 'InstallLocation')
                        InstallSource   = (& $scriptBlockValue $objEntry 'InstallSource')
                        EstimatedSizeKB = $longSize
                    })
            }
        }
    } catch {
        $listProblem.Add('Installed software: the read failed. The log file has the reason.')
        $listDetail.Add(('Installed software: {0}' -f $_.Exception.Message))
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

#endregion Remote script blocks that read

#region Remote script blocks that change

# Runs on the device. Calls Install, Uninstall, Repair or Cancel of CCM_Application for
# device-targeted applications, then reads their state until it settles or the wait
# ends. The device reads the revision and the allowed actions itself.
$script:scriptBlockChangeDeployedApplication = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][ValidateSet('Install', 'Uninstall', 'Repair', 'Cancel')][string]$Operation,
        [Parameter(Mandatory = $true)][string[]]$ApplicationId,
        [Parameter(Mandatory = $true)][int]$WaitSecond
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockList = {
        param($objInstance, [string]$strName)
        $objProperty = $objInstance.PSObject.Properties[$strName]
        if ($null -eq $objProperty) {
            return @()
        }
        return @($objProperty.Value | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
    }
    $scriptBlockRead = {
        @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Application' | Where-Object { $_.IsMachineTarget })
    }
    $scriptBlockStateText = {
        param($objApplication)
        return ('install state {0}, evaluation state {1}, error code 0x{2:X8}' -f [string]$objApplication.InstallState, [int]$objApplication.EvaluationState, [long]$objApplication.ErrorCode)
    }
    try {
        $arrAll = @(& $scriptBlockRead)
    } catch {
        $listDetail.Add(('Application read: {0}' -f $_.Exception.Message))
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The application deployments of the client cannot be read. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    }

    $listTarget = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $intRefused = 0
    foreach ($strId in $ApplicationId) {
        $objApplication = $arrAll | Where-Object { [string]$_.Id -eq $strId } | Select-Object -First 1
        if ($null -eq $objApplication) {
            $intRefused++
            $listStep.Add(('Skipped {0}: the client has no device-targeted deployment with this ID.' -f $strId))
            continue
        }
        # A listed instance can name fewer allowed actions than the client offers.
        if ($objApplication -is [Microsoft.Management.Infrastructure.CimInstance]) {
            try {
                $objApplication = Get-CimInstance -InputObject $objApplication
            } catch {
                $listDetail.Add(('Application read of {0}: {1}' -f $strId, $_.Exception.Message))
            }
        }
        $strName = [string]$objApplication.Name
        if ($Operation -eq 'Cancel') {
            $boolAllowed = (@(& $scriptBlockList $objApplication 'InProgressActions').Count -gt 0) -or (@(5, 6, 7, 8, 9, 10, 17, 18, 19, 20, 21, 28) -contains [int]$objApplication.EvaluationState)
            $strRefusal = 'no job is pending'
        } else {
            $boolAllowed = @(& $scriptBlockList $objApplication 'AllowedActions') -contains $Operation
            $strRefusal = 'the client does not allow this action now'
        }
        if (-not $boolAllowed) {
            $intRefused++
            $listStep.Add(('Skipped {0}: {1} ({2}).' -f $strName, $strRefusal, (& $scriptBlockStateText $objApplication)))
            continue
        }
        $listTarget.Add([pscustomobject]@{
                Id             = $strId
                Revision       = [string]$objApplication.Revision
                Name           = $strName
                LastEvaluation = $objApplication.LastEvalTime
                Activity       = $false
                Result         = ''
            })
        $listStep.Add(('{0}, revision {1}: {2}.' -f $strName, [string]$objApplication.Revision, (& $scriptBlockStateText $objApplication)))
    }
    if ($listTarget.Count -eq 0) {
        return [pscustomobject]@{ Succeeded = $false; Summary = ('{0}: no application can take this action.' -f $Operation); Steps = @($listStep) }
    }
    if ($DryRun) {
        foreach ($objTarget in $listTarget) {
            $listStep.Add(('Dry run: would call CCM_Application.{0} for {1}.' -f $Operation, $objTarget.Name))
        }
        return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the client allows the action. Nothing changed.'; Steps = @($listStep) }
    }

    $listAccepted = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    foreach ($objTarget in $listTarget) {
        $hashtableArgument = @{ Id = $objTarget.Id; Revision = $objTarget.Revision; IsMachineTarget = $true }
        if ($Operation -ne 'Cancel') {
            $hashtableArgument['EnforcePreference'] = [uint32]0
            $hashtableArgument['Priority'] = 'High'
            $hashtableArgument['IsRebootIfNeeded'] = $false
        }
        try {
            $objReturn = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Application' -MethodName $Operation -Arguments $hashtableArgument
        } catch {
            $intRefused++
            $listStep.Add(('{0} of {1} failed.' -f $Operation, $objTarget.Name))
            $listDetail.Add(('{0} {1}: {2}' -f $Operation, $objTarget.Name, $_.Exception.Message))
            continue
        }
        if ($null -ne $objReturn -and $null -ne $objReturn.PSObject.Properties['ReturnValue'] -and $null -ne $objReturn.ReturnValue -and [long]$objReturn.ReturnValue -ne 0) {
            $intRefused++
            $listStep.Add(('{0} of {1} returned {2}.' -f $Operation, $objTarget.Name, $objReturn.ReturnValue))
            continue
        }
        $listStep.Add(('The client accepted {0} of {1}.' -f $Operation, $objTarget.Name))
        $listAccepted.Add($objTarget)
    }

    $arrBusy = @(5, 6, 7, 10, 11, 12, 15, 20, 22, 23, 26, 27)
    $arrFailed = @(4, 16, 24, 25)
    $arrHold = @(8, 9, 17, 18, 19, 21, 28)
    $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
    do {
        $arrOpen = @($listAccepted | Where-Object { $_.Result -eq '' })
        if ($arrOpen.Count -eq 0) {
            break
        }
        if ($WaitSecond -gt 0) {
            Start-Sleep -Seconds 5
        }
        try {
            $arrNow = @(& $scriptBlockRead)
        } catch {
            $listDetail.Add(('State read after the request: {0}' -f $_.Exception.Message))
            break
        }
        foreach ($objTarget in $arrOpen) {
            $objApplication = $arrNow | Where-Object { [string]$_.Id -eq $objTarget.Id } | Select-Object -First 1
            if ($null -eq $objApplication) {
                continue
            }
            $intState = [int]$objApplication.EvaluationState
            $boolBusy = (@(& $scriptBlockList $objApplication 'InProgressActions').Count -gt 0) -or ($arrBusy -contains $intState)
            if ($boolBusy -or $objApplication.LastEvalTime -ne $objTarget.LastEvaluation) {
                $objTarget.Activity = $true
            }
            if ($boolBusy) {
                continue
            }
            # A state that is left from an earlier run stays for a short time after the request.
            $boolSettled = $objTarget.Activity -or $objWatch.Elapsed.TotalSeconds -ge 45
            $strInstallState = [string]$objApplication.InstallState
            $boolReached = switch ($Operation) {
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
    } while ($objWatch.Elapsed.TotalSeconds -lt $WaitSecond)

    foreach ($objTarget in @($listAccepted | Where-Object { $_.Result -eq '' })) {
        $listStep.Add(('After the request: {0}: not finished when the wait ended. The client continues.' -f $objTarget.Name))
    }
    $intDone = @($listAccepted | Where-Object { $_.Result -like 'Done*' }).Count
    $intRestart = @($listAccepted | Where-Object { $_.Result -eq 'Done, restart pending' }).Count
    $strSummary = '{0}: {1} of {2} finished.' -f $Operation, $intDone, $ApplicationId.Count
    if ($intRestart -gt 0) {
        $strSummary = '{0} A restart of the device is needed. The tool never restarts the device.' -f $strSummary
    }
    if ($intDone -lt $ApplicationId.Count) {
        $strSummary = '{0} The steps show each application.' -f $strSummary
    }
    [pscustomobject]@{ Succeeded = ($intDone -eq $ApplicationId.Count -and $intRefused -eq 0); Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
}

# Runs on the device. Runs one program or task sequence again. A required deployment has
# a schedule message in the machine policy: the block sets the deployment to rerun
# always, triggers that message and puts the old values back. An available deployment
# has none: the block calls CCM_ProgramsManager.ExecutePrograms.
$script:scriptBlockChangeProgramRerun = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$ProgramId,
        [Parameter(Mandatory = $true)][int]$WaitSecond
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $strPolicyNamespace = 'root\ccm\Policy\Machine\ActualConfig'
    # The newest run of one program in the execution history of the computer, or $null.
    # CCM_Program does not list a required deployment that is not published, and the
    # history stores the start time as local time.
    $scriptBlockHistory = {
        param([string]$strPackageId, [string]$strProgramId)
        $strKey = 'HKLM:\SOFTWARE\Microsoft\SMS\Mobile Client\Software Distribution\Execution History\System\{0}' -f $strPackageId
        $objNewest = $null
        foreach ($objKey in @(Get-ChildItem -Path $strKey -ErrorAction SilentlyContinue)) {
            $objValue = Get-ItemProperty -Path $objKey.PSPath -ErrorAction SilentlyContinue
            if ($null -eq $objValue -or [string]$objValue._ProgramID -ne $strProgramId) {
                continue
            }
            $datetimeStart = [datetime]::MinValue
            if (-not [datetime]::TryParseExact([string]$objValue._RunStartTime, 'yyyy/MM/dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::AssumeLocal, [ref]$datetimeStart)) {
                continue
            }
            if ($null -eq $objNewest -or $datetimeStart -gt $objNewest.Start) {
                $objNewest = [pscustomobject]@{ Start = $datetimeStart; State = [string]$objValue._State; ExitCode = [string]$objValue.SuccessOrFailureCode }
            }
        }
        return $objNewest
    }
    $scriptBlockReadProgram = {
        Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_Program' |
            Where-Object { [string]$_.PackageID -eq $PackageId -and [string]$_.ProgramID -eq $ProgramId } |
            Select-Object -First 1
    }
    try {
        $arrPolicy = @(Get-CimInstance -Namespace $strPolicyNamespace -ClassName 'CCM_SoftwareDistribution' |
                Where-Object { [string]$_.PKG_PackageID -eq $PackageId -and [string]$_.PRG_ProgramID -eq $ProgramId })
        $arrMessage = @(Get-CimInstance -Namespace $strPolicyNamespace -ClassName 'CCM_Scheduler_ScheduledMessage')
        $objProgram = & $scriptBlockReadProgram
        $objBefore = & $scriptBlockHistory $PackageId $ProgramId
    } catch {
        $listDetail.Add(('Policy read: {0}' -f $_.Exception.Message))
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The deployments of the client cannot be read. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    }

    $objPolicy = $null
    $strMessageId = ''
    # An available deployment can have a schedule message too, so only a required one takes this path.
    foreach ($objCandidate in @($arrPolicy | Where-Object { $_.ADV_MandatoryAssignments })) {
        $strPrefix = '{0}-{1}-' -f [string]$objCandidate.ADV_AdvertisementID, $PackageId
        $objMessage = $arrMessage | Where-Object { ([string]$_.ScheduledMessageID).StartsWith($strPrefix, [System.StringComparison]::OrdinalIgnoreCase) } | Select-Object -First 1
        if ($null -ne $objMessage) {
            $objPolicy = $objCandidate
            $strMessageId = [string]$objMessage.ScheduledMessageID
            break
        }
    }
    if ($null -eq $objPolicy -and $null -eq $objProgram) {
        return [pscustomobject]@{ Succeeded = $false; Summary = ('The client has no program {0} of package {1} that can run now.' -f $ProgramId, $PackageId); Steps = @($listStep) }
    }
    $datetimeBefore = [datetime]::MinValue
    if ($null -ne $objBefore) {
        $datetimeBefore = $objBefore.Start
        $listStep.Add(('Program {0} of package {1}: last run {2:s}, state {3}, exit code {4}.' -f $ProgramId, $PackageId, $objBefore.Start, $objBefore.State, $objBefore.ExitCode))
    } else {
        $listStep.Add(('Program {0} of package {1}: no earlier run in the execution history.' -f $ProgramId, $PackageId))
    }

    if ($DryRun) {
        if ($null -ne $objPolicy) {
            $listStep.Add(('Dry run: would set ADV_RepeatRunBehavior (now {0}) to RerunAlways and ADV_MandatoryAssignments to True for {1}, trigger {2}, then put both values back.' -f [string]$objPolicy.ADV_RepeatRunBehavior, [string]$objPolicy.ADV_AdvertisementID, $strMessageId))
        } else {
            $listStep.Add('Dry run: would call CCM_ProgramsManager.ExecutePrograms.')
        }
        return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the program is on the client. Nothing changed.'; Steps = @($listStep) }
    }

    # The old values are saved on the device before the change, and a task puts them
    # back after a restart or when this process stops before its own restore.
    $strRestoreRoot = 'HKLM:\SOFTWARE\DeviceInspector\Restore'
    $strRecord = ''
    $strTask = ''
    $scriptBlockRestore = $null
    if ($null -ne $objPolicy) {
        $objHash = [System.Security.Cryptography.SHA256]::Create()
        $byteHash = $objHash.ComputeHash([System.Text.Encoding]::UTF8.GetBytes(('{0}|{1}|{2}' -f [string]$objPolicy.ADV_AdvertisementID, $PackageId, $ProgramId)))
        $objHash.Dispose()
        $strHash = ([System.BitConverter]::ToString($byteHash) -replace '-', '').Substring(0, 32)
        $strRecord = '{0}\Rerun_{1}' -f $strRestoreRoot, $strHash
        $strTask = 'DeviceInspector restore {0}' -f $strHash
        $strRestore = @'
$ErrorActionPreference = 'Stop'
$objRecord = Get-ItemProperty -LiteralPath '__RECORD__'
foreach ($objNow in @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_SoftwareDistribution' |
            Where-Object { [string]$_.ADV_AdvertisementID -eq $objRecord.AdvertisementId -and [string]$_.PKG_PackageID -eq $objRecord.PackageId -and [string]$_.PRG_ProgramID -eq $objRecord.ProgramId })) {
    # A policy that no longer holds both changed values came from the site. It stays.
    if ([string]$objNow.ADV_RepeatRunBehavior -eq 'RerunAlways' -and [bool]$objNow.ADV_MandatoryAssignments) {
        Set-CimInstance -InputObject $objNow -Property @{ ADV_RepeatRunBehavior = [string]$objRecord.RepeatRunBehavior; ADV_MandatoryAssignments = [bool]$objRecord.MandatoryAssignments }
    }
}
Remove-Item -LiteralPath '__RECORD__' -Recurse -Force
Unregister-ScheduledTask -TaskName '__TASK__' -Confirm:$false -ErrorAction SilentlyContinue
'@
        $strRestore = $strRestore.Replace('__RECORD__', $strRecord).Replace('__TASK__', $strTask)
        $scriptBlockRestore = [scriptblock]::Create($strRestore)
        if (Test-Path -LiteralPath $strRecord) {
            $datetimeSaved = [datetime]::MinValue
            $objRecord = Get-ItemProperty -LiteralPath $strRecord -ErrorAction SilentlyContinue
            if ($null -ne $objRecord -and [datetime]::TryParse([string]$objRecord.SavedAt, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$datetimeSaved) -and ([datetime]::UtcNow - $datetimeSaved.ToUniversalTime()).TotalMinutes -lt 10) {
                return [pscustomobject]@{ Succeeded = $false; Summary = 'Another rerun of this deployment changed the local policy a short time ago. Wait 10 minutes. Nothing changed.'; Steps = @($listStep) }
            }
            try {
                & $scriptBlockRestore
                $listStep.Add('Put back the policy values that an earlier rerun left changed.')
            } catch {
                $listDetail.Add(('Restore of an earlier rerun: {0}' -f $_.Exception.Message))
            }
            return [pscustomobject]@{ Succeeded = $false; Summary = 'An earlier rerun left a saved policy record. Run the action again after the old values are back.'; Steps = @($listStep); Detail = @($listDetail) }
        }
    }

    $hashtableOld = $null
    $boolRecord = $false
    $boolChanged = $false
    $strRefusal = ''
    $boolStarted = $false
    $strResult = ''
    try {
        try {
            if ($null -ne $objPolicy) {
                if (-not (Test-Path -LiteralPath $strRestoreRoot)) {
                    $null = New-Item -Path $strRestoreRoot -Force
                }
                # Without -Force this fails when another session made the record first.
                $null = New-Item -Path $strRecord
                $boolRecord = $true
                $hashtableOld = @{
                    AdvertisementId      = [string]$objPolicy.ADV_AdvertisementID
                    PackageId            = $PackageId
                    ProgramId            = $ProgramId
                    RepeatRunBehavior    = [string]$objPolicy.ADV_RepeatRunBehavior
                    MandatoryAssignments = [string][int][bool]$objPolicy.ADV_MandatoryAssignments
                    SavedAt              = [datetime]::UtcNow.ToString('o')
                }
                foreach ($strName in @($hashtableOld.Keys)) {
                    $varValue = $hashtableOld[$strName]
                    $strKind = 'String'
                    if ($strName -eq 'MandatoryAssignments') {
                        $varValue = [int]$varValue
                        $strKind = 'DWord'
                    }
                    $null = New-ItemProperty -LiteralPath $strRecord -Name $strName -Value $varValue -PropertyType $strKind -Force
                }
                $strEncoded = [System.Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($strRestore))
                $objAction = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -EncodedCommand {0}' -f $strEncoded)
                $arrTrigger = @((New-ScheduledTaskTrigger -AtStartup), (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(10)))
                $objPrincipal = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
                $objSetting = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
                $null = Register-ScheduledTask -TaskName $strTask -Action $objAction -Trigger $arrTrigger -Principal $objPrincipal -Settings $objSetting -Force
                $boolChanged = $true
                Set-CimInstance -InputObject $objPolicy -Property @{ ADV_RepeatRunBehavior = 'RerunAlways'; ADV_MandatoryAssignments = $true }
                $listStep.Add(('Set {0} to RerunAlways and required in the local policy.' -f [string]$objPolicy.ADV_AdvertisementID))
                $objReturn = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = $strMessageId }
                $listStep.Add(('Triggered the schedule {0}.' -f $strMessageId))
            } else {
                $objReturn = Invoke-CimMethod -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_ProgramsManager' -MethodName 'ExecutePrograms' -Arguments @{ CCMPrograms = [CimInstance[]]@($objProgram); SDKCallerId = 'DeviceInspector' }
                $listStep.Add('Called ExecutePrograms.')
            }
            if ($null -ne $objReturn -and $null -ne $objReturn.PSObject.Properties['ReturnValue'] -and $null -ne $objReturn.ReturnValue -and [long]$objReturn.ReturnValue -ne 0) {
                $listStep.Add(('The client returned {0}.' -f $objReturn.ReturnValue))
                $strRefusal = 'The client refused the run (return value {0}).' -f $objReturn.ReturnValue
            }
        } catch {
            $listStep.Add('The run request failed.')
            $listDetail.Add(('Run request: {0}' -f $_.Exception.Message))
            $strRefusal = 'The client did not accept the run. The action log has the reason.'
        }

        # The old values go back as soon as the client starts the run, or after 12 polls
        # of 5 seconds. The long wait for the result runs with the old values in place.
        if ($null -ne $hashtableOld -and $strRefusal -eq '') {
            for ($intPoll = 0; $intPoll -lt 12; $intPoll++) {
                Start-Sleep -Seconds 5
                try {
                    $objNow = & $scriptBlockHistory $PackageId $ProgramId
                } catch {
                    break
                }
                if ($null -ne $objNow -and $objNow.Start -gt $datetimeBefore) {
                    break
                }
            }
        }
    } finally {
        # Only the record that this run made is removed or used.
        if ($boolRecord) {
            if (-not $boolChanged) {
                Remove-Item -LiteralPath $strRecord -Recurse -Force
                Unregister-ScheduledTask -TaskName $strTask -Confirm:$false -ErrorAction SilentlyContinue
            } else {
                try {
                    & $scriptBlockRestore
                    $listStep.Add('Put the old values of the local policy back.')
                } catch {
                    $listStep.Add('The old values of the local policy could not be put back. A task on the device tries again in 10 minutes and at the next start.')
                    $listDetail.Add(('Policy restore: {0}' -f $_.Exception.Message))
                }
            }
        }
    }

    if ($strRefusal -eq '') {
        $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
        do {
            try {
                $objNow = & $scriptBlockHistory $PackageId $ProgramId
            } catch {
                $listDetail.Add(('State read after the request: {0}' -f $_.Exception.Message))
                break
            }
            if ($null -ne $objNow -and $objNow.Start -gt $datetimeBefore) {
                $boolStarted = $true
                if ($objNow.State -match '^(Success|Fail)') {
                    $strResult = $objNow.State
                    $listStep.Add(('After the request: run of {0:s}, state {1}, exit code {2}.' -f $objNow.Start, $objNow.State, $objNow.ExitCode))
                    break
                }
            }
            if ($WaitSecond -le 0) {
                break
            }
            Start-Sleep -Seconds 5
        } while ($objWatch.Elapsed.TotalSeconds -lt $WaitSecond)
    }

    $boolSucceeded = $true
    if ($strRefusal -ne '') {
        $boolSucceeded = $false
        $strSummary = $strRefusal
    } elseif ($strResult -like 'Success*') {
        $strSummary = 'The program ran again and the client reports success.'
    } elseif ($strResult -like 'Fail*') {
        $boolSucceeded = $false
        $strSummary = 'The program ran again and the client reports a failure. execmgr.log has the reason.'
    } elseif ($boolStarted) {
        $strSummary = 'The program started. It was not finished when the wait ended.'
    } else {
        $strSummary = 'The client accepted the request. No new run shows yet. execmgr.log shows the progress.'
    }
    [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
}

# Runs on the device. Writes one property of a deployment in the local machine policy
# and reads it back. The next policy change from the site replaces the value.
$script:scriptBlockChangeDeploymentPolicy = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$AdvertisementId,
        [Parameter(Mandatory = $true)][string]$PackageId,
        [Parameter(Mandatory = $true)][string]$ProgramId,
        [Parameter(Mandatory = $true)][string]$PropertyName,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Value
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockReadPolicy = {
        Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_SoftwareDistribution' |
            Where-Object { [string]$_.ADV_AdvertisementID -eq $AdvertisementId -and [string]$_.PKG_PackageID -eq $PackageId -and [string]$_.PRG_ProgramID -eq $ProgramId } |
            Select-Object -First 1
    }
    try {
        $objPolicy = & $scriptBlockReadPolicy
    } catch {
        $listDetail.Add(('Policy read: {0}' -f $_.Exception.Message))
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The deployment policy cannot be read. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    }
    if ($null -eq $objPolicy) {
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The deployment is not in the machine policy of the device now.'; Steps = @($listStep) }
    }
    $objProperty = $objPolicy.CimInstanceProperties[$PropertyName]
    if ($null -eq $objProperty) {
        return [pscustomobject]@{ Succeeded = $false; Summary = ('The deployment has no property {0}.' -f $PropertyName); Steps = @($listStep) }
    }
    try {
        $objNewValue = switch ([string]$objProperty.CimType) {
            'Boolean' { [System.Boolean]::Parse($Value) }
            'UInt32' { [uint32]$Value }
            'String' { $Value }
            'DateTime' { [datetime]::Parse($Value, [System.Globalization.CultureInfo]::InvariantCulture) }
            default { throw ('Type {0} is not supported.' -f $_) }
        }
    } catch {
        $listDetail.Add(('Value conversion: {0}' -f $_.Exception.Message))
        return [pscustomobject]@{ Succeeded = $false; Summary = ('The value does not fit the type {0} of {1}.' -f $objProperty.CimType, $PropertyName); Steps = @($listStep); Detail = @($listDetail) }
    }
    $listStep.Add(('{0} is now: {1}' -f $PropertyName, $objProperty.Value))
    if ($DryRun) {
        $listStep.Add(('Dry run: would set {0} to: {1}' -f $PropertyName, $objNewValue))
        return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the property is writable as given. Nothing changed.'; Steps = @($listStep) }
    }
    try {
        Set-CimInstance -InputObject $objPolicy -Property @{ $PropertyName = $objNewValue }
        $objAfter = (& $scriptBlockReadPolicy).CimInstanceProperties[$PropertyName].Value
    } catch {
        $listDetail.Add(('Policy write: {0}' -f $_.Exception.Message))
        return [pscustomobject]@{ Succeeded = $false; Summary = 'The local policy was not written. The action log has the reason.'; Steps = @($listStep); Detail = @($listDetail) }
    }
    $listStep.Add(('{0} after the write: {1}' -f $PropertyName, $objAfter))
    [pscustomobject]@{ Succeeded = ($objAfter -eq $objNewValue); Summary = ('Wrote {0} in the local policy. The next policy change from the site replaces it.' -f $PropertyName); Steps = @($listStep) }
}

# Runs on the device. Triggers one client schedule of application management.
$script:scriptBlockChangeApplicationEvaluation = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$ScheduleId,
        [Parameter(Mandatory = $true)][string]$Name
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        $objClient = Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client'
        $listStep.Add(('Client version {0} answers.' -f [string]$objClient.ClientVersion))
        if ($DryRun) {
            $listStep.Add(('Dry run: would trigger {0} {1}.' -f $Name, $ScheduleId))
            return [pscustomobject]@{ Succeeded = $true; Summary = 'Dry run: the client answers. Nothing changed.'; Steps = @($listStep) }
        }
        $null = Invoke-CimMethod -Namespace 'root\ccm' -ClassName 'SMS_Client' -MethodName 'TriggerSchedule' -Arguments @{ sScheduleID = $ScheduleId }
    } catch {
        $listDetail.Add(('{0}: {1}' -f $Name, $_.Exception.Message))
        return [pscustomobject]@{ Succeeded = $false; Summary = ('{0} did not start. The action log has the reason.' -f $Name); Steps = @($listStep); Detail = @($listDetail) }
    }
    $listStep.Add(('Triggered {0} {1}.' -f $Name, $ScheduleId))
    [pscustomobject]@{ Succeeded = $true; Summary = ('The client started: {0}.' -f $Name); Steps = @($listStep) }
}

#endregion Remote script blocks that change

#region Private helpers

function Invoke-DeploymentReadOnDevice {
    # .SYNOPSIS
    # Runs one read script block on the device and shapes its output.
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
    # Invoke-DeploymentReadOnDevice -ComputerName 'WS01' -ScriptBlock $script:scriptBlockReadDeployedProgram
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

        [Parameter(Mandatory = $false)]
        [object[]]$ArgumentList = @(),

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

#region Public functions that read

function Get-DeviceInspectorDeployedApplication {
    # .SYNOPSIS
    # Lists the application deployments of the client on a device.
    #
    # .DESCRIPTION
    # Read-only. Reads CCM_Application in root\ccm\ClientSDK over WinRM. An
    # administrator session sees the device-targeted applications. Each row holds the
    # name, publisher, version, revision, the applicability, resolved, install and
    # evaluation states, the error code with its text, the target, the times and the
    # actions that the client allows.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER IncludeIcon
    # Also read the icon of each application (base64 text).
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorDeployedApplication -ComputerName 'WS01').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail.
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
        [switch]$IncludeIcon,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadDeployedApplication
            ArgumentList = @($IncludeIcon.IsPresent)
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        $objResult = Invoke-DeploymentReadOnDevice @hashtableRead
        foreach ($objItem in $objResult.Items) {
            $strErrorText = ''
            # The error text comes from the computer that runs the tool.
            if ([long]$objItem.ErrorCode -ne 0 -and (Get-Command -Name Get-SuiteErrorText -ErrorAction SilentlyContinue)) {
                $intCode = [System.BitConverter]::ToInt32([System.BitConverter]::GetBytes([uint32][long]$objItem.ErrorCode), 0)
                $strErrorText = ([string](Get-SuiteErrorText -Code $intCode)).Trim()
            }
            $objItem | Add-Member -NotePropertyName 'ErrorText' -NotePropertyValue $strErrorText -Force
        }
        $objResult
    }
}

function Get-DeviceInspectorDeployedProgram {
    # .SYNOPSIS
    # Lists the program and task sequence deployments of the client on a device.
    #
    # .DESCRIPTION
    # Read-only. Merges CCM_Program of the client SDK with CCM_SoftwareDistribution of
    # the machine policy. The last run comes from the execution history of the computer. Each row holds the type, the source, the identifiers, the
    # package data, the command line, the last run result, the times and the Policy
    # property (all ADV_, PKG_, PRG_ and TS_ values of the deployment).
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorDeployedProgram -ComputerName 'WS01').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail.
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
            ScriptBlock  = $script:scriptBlockReadDeployedProgram
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        Invoke-DeploymentReadOnDevice @hashtableRead
    }
}

function Get-DeviceInspectorInstalledProductDetail {
    # .SYNOPSIS
    # Reads the install folder, install source and size of the installed software.
    #
    # .DESCRIPTION
    # Read-only. The inspection lists the uninstall entries. This function adds the
    # values that the inspection does not carry. View and KeyName join the two lists.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorInstalledProductDetail -ComputerName 'WS01').Items
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail.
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
            ScriptBlock  = $script:scriptBlockReadInstalledProductDetail
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableRead['Credential'] = $Credential
        }
        Invoke-DeploymentReadOnDevice @hashtableRead
    }
}

function Select-DeviceInspectorDeployment {
    # .SYNOPSIS
    # Filters application, program and installed software rows.
    #
    # .DESCRIPTION
    # Keeps the rows that match every given condition.
    #
    # .PARAMETER InputObject
    # The rows.
    #
    # .PARAMETER Filter
    # A text that the name, publisher, manufacturer, package name, package ID, program
    # ID or application ID holds. Not case-sensitive. No wildcards.
    #
    # .PARAMETER UserExperienceOnly
    # Drop applications that do not show to the user (UserUIExperience False).
    #
    # .PARAMETER NotInstalledOnly
    # Drop applications that are installed and programs whose last run succeeded.
    #
    # .PARAMETER HideTaskSequence
    # Drop task sequence rows.
    #
    # .EXAMPLE
    # Select-DeviceInspectorDeployment -InputObject $arrRow -Filter '7-Zip'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [object[]] The rows that match.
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
        [object[]]$InputObject,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Filter = '',

        [Parameter(Mandatory = $false)]
        [switch]$UserExperienceOnly,

        [Parameter(Mandatory = $false)]
        [switch]$NotInstalledOnly,

        [Parameter(Mandatory = $false)]
        [switch]$HideTaskSequence
    )

    process {
        $arrName = 'Name', 'Publisher', 'Manufacturer', 'PackageName', 'PackageID', 'ProgramID', 'Id'
        foreach ($objRow in $InputObject) {
            $hashtableValue = @{}
            foreach ($objProperty in $objRow.PSObject.Properties) {
                $hashtableValue[$objProperty.Name] = $objProperty.Value
            }
            if ($UserExperienceOnly -and $hashtableValue.ContainsKey('UserUIExperience') -and -not $hashtableValue['UserUIExperience']) {
                continue
            }
            if ($NotInstalledOnly -and (([string]$hashtableValue['InstallState'] -eq 'Installed') -or ([string]$hashtableValue['LastRunStatus'] -like 'Success*'))) {
                continue
            }
            if ($HideTaskSequence -and [string]$hashtableValue['Type'] -eq 'Task sequence') {
                continue
            }
            if ($Filter.Length -gt 0) {
                $arrHit = @($arrName | Where-Object { ([string]$hashtableValue[$_]).IndexOf($Filter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
                if ($arrHit.Count -eq 0) {
                    continue
                }
            }
            $objRow
        }
    }
}

function Get-DeviceInspectorDeploymentLogName {
    # .SYNOPSIS
    # Returns the client logs that belong to a kind of deployment.
    #
    # .DESCRIPTION
    # The names are for the log view of the tool.
    #
    # .PARAMETER Kind
    # Application or Program.
    #
    # .EXAMPLE
    # Get-DeviceInspectorDeploymentLogName -Kind Program
    #
    # # execmgr.log, smsts.log, TSManager.log
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string[]] Log file names.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateSet('Application', 'Program')]
        [string]$Kind
    )

    process {
        [string[]]$arrName = @('execmgr.log', 'smsts.log', 'TSManager.log')
        if ($Kind -eq 'Application') {
            $arrName = @('AppEnforce.log', 'AppDiscovery.log', 'AppIntentEval.log', 'CAS.log', 'ContentTransferManager.log', 'DataTransferService.log')
        }
        foreach ($strName in $arrName) {
            [string]$strName
        }
    }
}

#endregion Public functions that read

#region Public functions that change

function Invoke-DeviceInspectorDeploymentAction {
    # .SYNOPSIS
    # Installs, uninstalls, repairs or cancels deployed applications on a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM. The device reads each application again and calls
    # the CCM_Application method only when the client allows the action (AllowedActions;
    # for Cancel, a pending job). Only device-targeted applications. No restart is
    # forced. The run waits for the outcome. With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Operation
    # Install, Uninstall, Repair or Cancel.
    #
    # .PARAMETER ApplicationId
    # The Id values of the applications, from Get-DeviceInspectorDeployedApplication.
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
    # Invoke-DeviceInspectorDeploymentAction -ComputerName 'WS01' -Operation Install -ApplicationId 'ScopeId_X/Application_Y' -DryRun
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
        [ValidatePattern('^[A-Za-z0-9_./-]{1,200}\z')]
        [string[]]$ApplicationId,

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
            Action       = ('{0} deployed application' -f $Operation)
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeDeployedApplication
            ArgumentList = @($Operation, [string[]]$ApplicationId, $WaitSecond)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Invoke-DeviceInspectorProgramRerun {
    # .SYNOPSIS
    # Runs a deployed program or task sequence on a device again.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM. For a required deployment it sets the local policy
    # to rerun always and required, triggers the schedule of the deployment, and puts
    # the old values back when the run starts, or after 60 seconds. The old values are
    # also saved on the device, and a scheduled task puts them back after a restart. For an available deployment it calls
    # CCM_ProgramsManager.ExecutePrograms. With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER PackageId
    # The package ID.
    #
    # .PARAMETER ProgramId
    # The program ID. A task sequence has the program ID *.
    #
    # .PARAMETER WaitSecond
    # The longest wait for the end of the run.
    #
    # .PARAMETER DryRun
    # Check the deployment and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorProgramRerun -ComputerName 'WS01' -PackageId 'XYZ00001' -ProgramId 'Install' -DryRun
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
        [ValidatePattern('^[A-Za-z0-9]{8}\z')]
        [string]$PackageId,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[^\\"\x00-\x1F]{1,255}\z')]
        [string]$ProgramId,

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
            Action       = 'Rerun program'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeProgramRerun
            ArgumentList = @($PackageId, $ProgramId, $WaitSecond)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Set-DeviceInspectorDeploymentPolicyValue {
    # .SYNOPSIS
    # Writes one value of a program deployment in the local policy of a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM. The value is converted to the type of the property
    # (String, Boolean, UInt32 or DateTime). No other property can be written, so a
    # caller cannot change what the client runs. The
    # next policy change from the site replaces the value. With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER AdvertisementId
    # The ADV_AdvertisementID of the deployment.
    #
    # .PARAMETER PackageId
    # The package ID.
    #
    # .PARAMETER ProgramId
    # The program ID.
    #
    # .PARAMETER PropertyName
    # ADV_MandatoryAssignments, ADV_RepeatRunBehavior, ADV_RetryCount or
    # ADV_RetryInterval.
    #
    # .PARAMETER Value
    # The new value as text.
    #
    # .PARAMETER DryRun
    # Read the value and list the write only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Set-DeviceInspectorDeploymentPolicyValue -ComputerName 'WS01' -AdvertisementId 'XYZ20000' -PackageId 'XYZ00001' -ProgramId 'Install' -PropertyName 'ADV_RepeatRunBehavior' -Value 'RerunAlways' -DryRun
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
        [ValidatePattern('^[A-Za-z0-9]{8}\z')]
        [string]$AdvertisementId,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[A-Za-z0-9]{8}\z')]
        [string]$PackageId,

        [Parameter(Mandatory = $true)]
        [ValidatePattern('^[^\\"\x00-\x1F]{1,255}\z')]
        [string]$ProgramId,

        [Parameter(Mandatory = $true)]
        [ValidateSet('ADV_MandatoryAssignments', 'ADV_RepeatRunBehavior', 'ADV_RetryCount', 'ADV_RetryInterval')]
        [string]$PropertyName,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Value,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Change deployment policy value'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeDeploymentPolicy
            ArgumentList = @($AdvertisementId, $PackageId, $ProgramId, $PropertyName, $Value)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Invoke-DeviceInspectorApplicationEvaluation {
    # .SYNOPSIS
    # Triggers an application management cycle of the client on a device.
    #
    # .DESCRIPTION
    # Calls SMS_Client.TriggerSchedule with the schedule of the application manager
    # machine policy action (121), user policy action (122) or global evaluation
    # action (123). With DryRun it changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Cycle
    # MachinePolicy, UserPolicy or GlobalEvaluation.
    #
    # .PARAMETER DryRun
    # Check the client only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorApplicationEvaluation -ComputerName 'WS01' -Cycle GlobalEvaluation
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] See New-DeviceInspectorActionRecord.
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
        [ValidateSet('MachinePolicy', 'UserPolicy', 'GlobalEvaluation')]
        [string]$Cycle,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableCycle = @{
            MachinePolicy    = @('{00000000-0000-0000-0000-000000000121}', 'Application manager policy action')
            UserPolicy       = @('{00000000-0000-0000-0000-000000000122}', 'Application manager user policy action')
            GlobalEvaluation = @('{00000000-0000-0000-0000-000000000123}', 'Application manager global evaluation action')
        }
        $hashtableAction = @{
            Action       = $hashtableCycle[$Cycle][1]
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockChangeApplicationEvaluation
            ArgumentList = @($hashtableCycle[$Cycle])
            DryRun       = $DryRun
        }
        # MachinePolicy is the client action ApplicationEvaluation, so both run the same block.
        if ($Cycle -eq 'MachinePolicy') {
            $hashtableAction['ScriptBlock'] = $script:scriptBlockMachineSchedule
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions that change
