Set-StrictMode -Version Latest

# Windows services of one device: the Configuration Manager client, the Windows services
# that the client needs, and the other services. The file is dot-sourced in the module
# scope, after DeviceInspectorActions.ps1, because the changes use Invoke-ActionOnDevice.
#
# The read script block and the read functions change nothing (Tests\P3.Services.Tests.ps1
# holds the guard). Every change runs through one of the two change script blocks, with the
# dry run as the mandatory first argument: the same code path reads the state and lists the
# steps, and skips each call that changes the device.

#region Remote script blocks

# Read only. Returns every Windows service with its role for the client and its direct
# dependencies. The roles follow the Microsoft Learn pages "Client health checks" and
# "Prerequisites for deploying clients to Windows computers".
$script:scriptBlockServiceRead = {
    $ErrorActionPreference = 'Stop'
    $hashtableRole = @{
        'CcmExec' = 'Client'; 'ccmsetup' = 'Client'; 'CmRcService' = 'Client'; 'smstsmgr' = 'Client'
        'Winmgmt' = 'Prerequisite'; 'BITS' = 'Prerequisite'; 'wuauserv' = 'Prerequisite'; 'msiserver' = 'Prerequisite'
        'Schedule' = 'Prerequisite'; 'lppsvc' = 'Prerequisite'; 'lpasvc' = 'Prerequisite'; 'WinDefend' = 'Prerequisite'; 'WdNisSvc' = 'Prerequisite'
    }
    $arrService = @(Get-CimInstance -ClassName Win32_Service)
    $hashtableService = @{}
    foreach ($objService in $arrService) {
        $hashtableService[[string]$objService.Name] = $objService
    }
    # Antecedent is the service that is needed. Dependent is the service that needs it.
    $hashtableRequired = @{}
    $hashtableDependent = @{}
    foreach ($objLink in @(Get-CimInstance -ClassName Win32_DependentService)) {
        $strNeeded = [string]$objLink.Antecedent.Name
        $strNeeds = [string]$objLink.Dependent.Name
        if (-not $hashtableRequired.ContainsKey($strNeeds)) { $hashtableRequired[$strNeeds] = New-Object -TypeName 'System.Collections.Generic.List[string]' }
        if (-not $hashtableDependent.ContainsKey($strNeeded)) { $hashtableDependent[$strNeeded] = New-Object -TypeName 'System.Collections.Generic.List[string]' }
        $hashtableRequired[$strNeeds].Add($strNeeded)
        $hashtableDependent[$strNeeded].Add($strNeeds)
    }
    # A service that a client or prerequisite service needs, directly or not, is a dependency.
    $queueName = New-Object -TypeName 'System.Collections.Generic.Queue[string]'
    foreach ($strName in @($hashtableRole.Keys)) {
        if ($hashtableService.ContainsKey($strName)) { $queueName.Enqueue($strName) }
    }
    while ($queueName.Count -gt 0) {
        $strName = $queueName.Dequeue()
        foreach ($strNeeded in @($hashtableRequired[$strName])) {
            if ($strNeeded -and $hashtableService.ContainsKey($strNeeded) -and -not $hashtableRole.ContainsKey($strNeeded)) {
                $hashtableRole[$strNeeded] = 'Dependency'
                $queueName.Enqueue($strNeeded)
            }
        }
    }
    $scriptBlockLink = {
        param ($listName)
        foreach ($strLink in @($listName | Sort-Object)) {
            if (-not $strLink) { continue }
            $objLinked = $hashtableService[$strLink]
            if ($null -eq $objLinked) {
                [pscustomobject]@{ Name = $strLink; DisplayName = ''; State = '' }
            } else {
                [pscustomobject]@{ Name = [string]$objLinked.Name; DisplayName = [string]$objLinked.DisplayName; State = [string]$objLinked.State }
            }
        }
    }
    foreach ($objService in $arrService) {
        $strName = [string]$objService.Name
        $strRole = [string]$hashtableRole[$strName]
        # The wake-up proxy service is matched by its display name.
        if (-not $strRole -and [string]$objService.DisplayName -like '*Wake-up Proxy*') { $strRole = 'Client' }
        $strStartType = [string]$objService.StartMode
        if ($strStartType -eq 'Auto') {
            $strStartType = 'Automatic'
            if ([bool]$objService.DelayedAutoStart) { $strStartType = 'Automatic (Delayed Start)' }
        }
        [pscustomobject]@{
            Name              = $strName
            DisplayName       = [string]$objService.DisplayName
            Caption           = [string]$objService.Caption
            State             = [string]$objService.State
            StartMode         = [string]$objService.StartMode
            DelayedAutoStart  = [bool]$objService.DelayedAutoStart
            StartType         = $strStartType
            PathName          = [string]$objService.PathName
            StartName         = [string]$objService.StartName
            ProcessId         = [long]$objService.ProcessId
            ExitCode          = [long]$objService.ExitCode
            AcceptStop        = [bool]$objService.AcceptStop
            Role              = $strRole
            IsClientRelated   = [bool]$strRole
            RequiredServices  = @(& $scriptBlockLink $hashtableRequired[$strName])
            DependentServices = @(& $scriptBlockLink $hashtableDependent[$strName])
            Outcome           = ''
        }
    }
}

# Changes. Start, stop or restart the named services. All checks run before the first change.
$script:scriptBlockServiceAction = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string]$Operation,
        [Parameter(Mandatory = $true)][string[]]$Name,
        [Parameter(Mandatory = $true)][bool]$IncludeDependent,
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$BusyText = ''
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param ([bool]$Succeeded, [string]$Summary)
        [pscustomobject]@{ Succeeded = $Succeeded; Summary = $Summary; Steps = @($listStep); Detail = @($listDetail) }
    }
    try {
        $hashtableService = @{}
        foreach ($objService in @(Get-CimInstance -ClassName Win32_Service)) {
            $hashtableService[[string]$objService.Name] = $objService
        }
        $hashtableDependent = @{}
        foreach ($objLink in @(Get-CimInstance -ClassName Win32_DependentService)) {
            $strNeeded = [string]$objLink.Antecedent.Name
            if (-not $hashtableDependent.ContainsKey($strNeeded)) { $hashtableDependent[$strNeeded] = New-Object -TypeName 'System.Collections.Generic.List[string]' }
            $hashtableDependent[$strNeeded].Add([string]$objLink.Dependent.Name)
        }
    } catch {
        $listDetail.Add(('Service read: {0}' -f $_.Exception.Message))
        return & $scriptBlockResult $false 'Cannot read the services of the device. The action log has the reason.'
    }

    $arrMissing = @($Name | Where-Object { -not $hashtableService.ContainsKey($_) })
    if ($arrMissing.Count -gt 0) {
        return & $scriptBlockResult $false ('The device has no service with the name {0}. Nothing changed.' -f ($arrMissing -join ', '))
    }
    $arrName = @($Name | ForEach-Object { [string]$hashtableService[$_].Name } | Select-Object -Unique)

    # Stop order: each running service comes after the running services that need it.
    $listStop = New-Object -TypeName 'System.Collections.Generic.List[string]'
    if ($Operation -ne 'Start') {
        $hashtableSeen = @{}
        $scriptBlockVisit = {
            param ([string]$ServiceName)
            if ($hashtableSeen.ContainsKey($ServiceName)) { return }
            $hashtableSeen[$ServiceName] = $true
            foreach ($strChild in @($hashtableDependent[$ServiceName])) {
                if ($strChild -and $hashtableService.ContainsKey($strChild) -and $hashtableService[$strChild].State -ne 'Stopped') {
                    & $scriptBlockVisit ([string]$hashtableService[$strChild].Name)
                }
            }
            if ($hashtableService[$ServiceName].State -ne 'Stopped') { $listStop.Add($ServiceName) }
        }
        foreach ($strName in $arrName) {
            & $scriptBlockVisit $strName
        }
        $arrExtra = @($listStop | Where-Object { $arrName -notcontains $_ })
        if ($arrExtra.Count -gt 0 -and -not $IncludeDependent) {
            return & $scriptBlockResult $false ('Running services need the selection: {0}. Include the dependent services to stop them. Nothing changed.' -f ($arrExtra -join ', '))
        }
        if ($listStop -contains 'WinRM') {
            return & $scriptBlockResult $false 'The WinRM service carries this connection. The tool does not stop it. Nothing changed.'
        }
        $arrFixed = @($listStop | Where-Object { -not $hashtableService[$_].AcceptStop })
        if ($arrFixed.Count -gt 0) {
            return & $scriptBlockResult $false ('These services do not accept a stop: {0}. Nothing changed.' -f ($arrFixed -join ', '))
        }
        # A stop of the client or of a service that it installs with breaks work in progress.
        # ccmsetup is not in the list, so that a hung client setup can be stopped.
        $arrGuarded = @($listStop | Where-Object { @('CcmExec', 'smstsmgr', 'Winmgmt', 'msiserver', 'wuauserv', 'BITS') -contains $_ })
        if ($BusyText -and $arrGuarded.Count -gt 0) {
            # A restart of CcmExec is a remedy for a stuck state, so a state only warns.
            $arrWarningTarget = @()
            if ($Operation -eq 'Restart' -and $listStop -contains 'CcmExec') { $arrWarningTarget = @(, $listStep) }
            try {
                $strBusy = [string](& ([scriptblock]::Create($BusyText)) @arrWarningTarget)
            } catch {
                $strBusy = 'it is not known whether an installation runs'
            }
            if ($strBusy) {
                return & $scriptBlockResult $false ('Nothing changed: {0} on the device. Try again when it ends.' -f $strBusy)
            }
        }
    }

    # Start order: the selection and the dependents that ran, in the reverse of the stop order.
    $listStart = New-Object -TypeName 'System.Collections.Generic.List[string]'
    if ($Operation -eq 'Start') {
        foreach ($strName in $arrName) {
            if ($hashtableService[$strName].State -eq 'Running') { $listStep.Add(('{0} already runs.' -f $strName)) } else { $listStart.Add($strName) }
        }
    } elseif ($Operation -eq 'Restart') {
        for ($intIndex = $listStop.Count - 1; $intIndex -ge 0; $intIndex--) { $listStart.Add($listStop[$intIndex]) }
        foreach ($strName in $arrName) {
            if (-not $listStart.Contains($strName)) { $listStart.Add($strName) }
        }
    } else {
        foreach ($strName in $arrName) {
            if ($hashtableService[$strName].State -eq 'Stopped') { $listStep.Add(('{0} is already stopped.' -f $strName)) }
        }
    }
    $arrDisabled = @($listStart | Where-Object { $hashtableService[$_].StartMode -eq 'Disabled' })
    if ($arrDisabled.Count -gt 0) {
        return & $scriptBlockResult $false ('These services have the start type Disabled: {0}. Change the start type first. Nothing changed.' -f ($arrDisabled -join ', '))
    }

    # Calls one method and waits for the state. Returns $true when the service reached it.
    $scriptBlockChange = {
        param ([string]$ServiceName, [string]$Method, [string]$Target, [string]$Verb)
        if ($DryRun) {
            $listStep.Add(('Dry run: would {0} {1}.' -f $Verb, $ServiceName))
            return $true
        }
        try {
            # Recorded before the call: a stop that reports a time-out, or a call that fails
            # after the request left, can still stop the service later.
            if ($Method -eq 'StopService') { $listStopped.Add($ServiceName) }
            $objReturn = Invoke-CimMethod -InputObject $hashtableService[$ServiceName] -MethodName $Method
            if ($Method -eq 'StopService' -and [int]$objReturn.ReturnValue -notin 0, 7) { $null = $listRefused.Add($ServiceName) }
            # 10 of StartService means that the service already runs.
            if ([int]$objReturn.ReturnValue -ne 0 -and -not ($Method -eq 'StartService' -and [int]$objReturn.ReturnValue -eq 10)) {
                $listStep.Add(('Cannot {0} {1}: return value {2} of {3}.' -f $Verb, $ServiceName, $objReturn.ReturnValue, $Method))
                return $false
            }
            $datetimeEnd = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
            do {
                $objNow = @(Get-CimInstance -ClassName Win32_Service | Where-Object { $_.Name -eq $ServiceName })[0]
                if ($objNow.State -eq $Target) {
                    $listStep.Add(('{0}: {1}.' -f $ServiceName, $Target))
                    return $true
                }
                Start-Sleep -Milliseconds 500
            } while ([datetime]::UtcNow -lt $datetimeEnd)
            $listStep.Add(('{0} did not reach the state {1} in {2} seconds. It is {3}.' -f $ServiceName, $Target, $TimeoutSeconds, $objNow.State))
            return $false
        } catch {
            $listDetail.Add(('{0} {1}: {2}' -f $Method, $ServiceName, $_.Exception.Message))
            $listStep.Add(('Cannot {0} {1}.' -f $Verb, $ServiceName))
            return $false
        }
    }

    $boolFailed = $false
    $listStopped = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listStarted = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listRefused = New-Object -TypeName 'System.Collections.Generic.List[string]'
    try {
        foreach ($strName in $listStop) {
            if (-not (& $scriptBlockChange $strName 'StopService' 'Stopped' 'stop')) { $boolFailed = $true; break }
        }
        if (-not $boolFailed) {
            foreach ($strName in $listStart) {
                $listStarted.Add($strName)
                if (-not (& $scriptBlockChange $strName 'StartService' 'Running' 'start')) { $boolFailed = $true }
            }
        }
    } finally {
        # A restart starts again what it stopped, also a service whose stop completes late.
        if ($Operation -eq 'Restart' -and -not $DryRun) {
            for ($intIndex = $listStopped.Count - 1; $intIndex -ge 0; $intIndex--) {
                $strName = $listStopped[$intIndex]
                if ($listStarted.Contains($strName)) { continue }
                # The stop can take much longer than the wait of the caller, so this wait is longer.
                $datetimeEnd = [datetime]::UtcNow.AddSeconds($TimeoutSeconds + 120)
                do {
                    $strState = [string]@(Get-CimInstance -ClassName Win32_Service | Where-Object { $_.Name -eq $strName })[0].State
                    # A refused stop leaves nothing to wait for. Each other stop can still come.
                    if ($strState -eq 'Stopped' -or ($listRefused.Contains($strName) -and $strState -ne 'Stop Pending')) { break }
                    Start-Sleep -Milliseconds 500
                } while ([datetime]::UtcNow -lt $datetimeEnd)
                if ($listRefused.Contains($strName) -and $strState -eq 'Running') { continue }
                if (-not (& $scriptBlockChange $strName 'StartService' 'Running' 'start')) { $boolFailed = $true }
            }
        }
    }

    if ($boolFailed) {
        return & $scriptBlockResult $false ('The {0} did not finish. The steps show what ran.' -f $Operation.ToLowerInvariant())
    }
    if ($DryRun) {
        return & $scriptBlockResult $true 'Dry run: the steps are listed. Nothing changed.'
    }
    & $scriptBlockResult $true ('{0} done: {1}.' -f $Operation, ($arrName -join ', '))
}

# Changes. Sets the start type of the named services with sc.exe, because
# Win32_Service.ChangeStartMode has no value for a delayed automatic start.
$script:scriptBlockServiceStartType = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][string[]]$Name,
        [Parameter(Mandatory = $true)][string]$StartType
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $scriptBlockResult = {
        param ([bool]$Succeeded, [string]$Summary)
        [pscustomobject]@{ Succeeded = $Succeeded; Summary = $Summary; Steps = @($listStep); Detail = @($listDetail) }
    }
    $hashtableValue = @{ Automatic = 'auto'; AutomaticDelayedStart = 'delayed-auto'; Manual = 'demand'; Disabled = 'disabled' }
    $scriptBlockText = {
        param ($objService)
        if ($objService.StartMode -ne 'Auto') { return [string]$objService.StartMode }
        if ($objService.DelayedAutoStart) { return 'AutomaticDelayedStart' }
        'Automatic'
    }
    try {
        $hashtableService = @{}
        foreach ($objService in @(Get-CimInstance -ClassName Win32_Service)) {
            $hashtableService[[string]$objService.Name] = $objService
        }
    } catch {
        $listDetail.Add(('Service read: {0}' -f $_.Exception.Message))
        return & $scriptBlockResult $false 'Cannot read the services of the device. The action log has the reason.'
    }
    $arrMissing = @($Name | Where-Object { -not $hashtableService.ContainsKey($_) })
    if ($arrMissing.Count -gt 0) {
        return & $scriptBlockResult $false ('The device has no service with the name {0}. Nothing changed.' -f ($arrMissing -join ', '))
    }
    $arrName = @($Name | ForEach-Object { [string]$hashtableService[$_].Name } | Select-Object -Unique)
    if ($StartType -eq 'Disabled' -and $arrName -contains 'WinRM') {
        return & $scriptBlockResult $false 'The WinRM service carries this connection. The tool does not disable it. Nothing changed.'
    }

    $boolFailed = $false
    foreach ($strName in $arrName) {
        $strBefore = & $scriptBlockText $hashtableService[$strName]
        if ($strBefore -eq $StartType) {
            $listStep.Add(('{0} already has the start type {1}.' -f $strName, $StartType))
            continue
        }
        if ($DryRun) {
            $listStep.Add(('Dry run: would change the start type of {0} from {1} to {2}.' -f $strName, $strBefore, $StartType))
            continue
        }
        try {
            $arrOutput = @(& sc.exe config $strName start= $hashtableValue[$StartType])
            if ($LASTEXITCODE -ne 0) {
                $boolFailed = $true
                $listStep.Add(('Cannot change the start type of {0}: exit code {1} of sc.exe.' -f $strName, $LASTEXITCODE))
                $listDetail.Add(('sc.exe {0}: {1}' -f $strName, ($arrOutput -join ' ')))
                continue
            }
            $objNow = @(Get-CimInstance -ClassName Win32_Service | Where-Object { $_.Name -eq $strName })[0]
            $strAfter = & $scriptBlockText $objNow
            if ($strAfter -ne $StartType) {
                $boolFailed = $true
                $listStep.Add(('The start type of {0} reads back as {1}, not {2}.' -f $strName, $strAfter, $StartType))
                continue
            }
            $listStep.Add(('Changed the start type of {0} from {1} to {2}.' -f $strName, $strBefore, $StartType))
        } catch {
            $boolFailed = $true
            $listDetail.Add(('Start type {0}: {1}' -f $strName, $_.Exception.Message))
            $listStep.Add(('Cannot change the start type of {0}.' -f $strName))
        }
    }
    if ($boolFailed) {
        return & $scriptBlockResult $false 'At least one start type did not change. The steps show what ran.'
    }
    if ($DryRun) {
        return & $scriptBlockResult $true 'Dry run: the steps are listed. Nothing changed.'
    }
    & $scriptBlockResult $true ('Start type {0}: {1}.' -f $StartType, ($arrName -join ', '))
}

#endregion Remote script blocks

#region Read functions

function Get-DeviceInspectorService {
    # .SYNOPSIS
    # Reads the Windows services of a device, with their role for the Configuration Manager client.
    #
    # .DESCRIPTION
    # Read only. Each row has the name, display name, caption, state, start type, binary path,
    # account, process ID, Role (Client, Prerequisite, Dependency or empty), IsClientRelated,
    # the direct RequiredServices and DependentServices, and an empty Outcome for the window.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # Optional. Return only these service names, for the reload of single services.
    #
    # .PARAMETER ClientRelatedOnly
    # Return only the services with a Role.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorService -ComputerName 'WS01' -ClientRelatedOnly).Services
    #
    # # Lists the client services and the services that they need.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, ReadAt, Succeeded, Summary, Services, Detail.
    #
    # .NOTES
    # Non-throwing contract: a failure gives Succeeded $false, a Summary and Detail.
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
        [string[]]$Name,

        [Parameter(Mandatory = $false)]
        [switch]$ClientRelatedOnly,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableArgument = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockServiceRead }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        $strReadAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        try {
            $arrService = @(Invoke-ActionDeviceScript @hashtableArgument | Sort-Object -Property DisplayName, Name)
        } catch {
            return [pscustomobject]@{
                ComputerName = $ComputerName
                ReadAt       = $strReadAt
                Succeeded    = $false
                Summary      = 'Cannot read the services of {0}. The log file has the reason.' -f $ComputerName
                Services     = @()
                Detail       = @([string]$_.Exception.Message)
            }
        }
        if ($PSBoundParameters.ContainsKey('Name')) {
            $arrService = @($arrService | Where-Object { $Name -contains $_.Name })
        }
        if ($ClientRelatedOnly) {
            $arrService = @($arrService | Where-Object { $_.IsClientRelated })
        }
        [pscustomobject]@{
            ComputerName = $ComputerName
            ReadAt       = $strReadAt
            Succeeded    = $true
            Summary      = 'Services: {0}. Running: {1}.' -f $arrService.Count, @($arrService | Where-Object { $_.State -eq 'Running' }).Count
            Services     = $arrService
            Detail       = @()
        }
    }
}

function Select-DeviceInspectorService {
    # .SYNOPSIS
    # Filters service rows with a comma list of terms.
    #
    # .DESCRIPTION
    # A row passes when its name or display name matches one term. A term with * or ? is a
    # wildcard pattern. A term without them matches any part of the text. Case does not count.
    # An empty filter passes every row.
    #
    # .PARAMETER Service
    # The rows of Get-DeviceInspectorService.
    #
    # .PARAMETER Filter
    # The terms, separated by commas.
    #
    # .PARAMETER ClientRelatedOnly
    # Pass only the services with a Role.
    #
    # .EXAMPLE
    # Select-DeviceInspectorService -Service $arrRow -Filter 'ccm*, update'
    #
    # # Returns the rows that start with ccm or that contain update.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] The rows that pass.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyCollection()]
        [object[]]$Service,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Filter = '',

        [Parameter(Mandatory = $false)]
        [switch]$ClientRelatedOnly
    )

    process {
        $arrPattern = @($Filter.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object {
                if ($_.IndexOfAny([char[]]'*?') -ge 0) { $_ } else { '*{0}*' -f [System.Management.Automation.WildcardPattern]::Escape($_) }
            })
        foreach ($objService in $Service) {
            if ($ClientRelatedOnly -and -not $objService.IsClientRelated) {
                continue
            }
            if ($arrPattern.Count -eq 0 -or @($arrPattern | Where-Object { $objService.Name -like $_ -or $objService.DisplayName -like $_ }).Count -gt 0) {
                $objService
            }
        }
    }
}

function ConvertTo-DeviceInspectorServiceJson {
    # .SYNOPSIS
    # Converts service rows to JSON text, for a copy of the selected rows.
    #
    # .PARAMETER Service
    # One or more rows of Get-DeviceInspectorService.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorServiceJson -Service $objRow
    #
    # # Returns the JSON object of the row.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] One JSON object, or a JSON array for more than one row.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [object[]]$Service
    )

    process {
        # The remoting properties of a row are not part of the service.
        $arrRow = @($Service | Select-Object -Property * -ExcludeProperty PSComputerName, RunspaceId, PSShowComputerName)
        if ($arrRow.Count -eq 1) {
            return ConvertTo-Json -InputObject $arrRow[0] -Depth 3
        }
        ConvertTo-Json -InputObject $arrRow -Depth 3
    }
}

function Get-DeviceInspectorServiceWarning {
    # .SYNOPSIS
    # Returns the warning text for the confirmation of a service change, or an empty string.
    #
    # .PARAMETER Name
    # The service names of the selection.
    #
    # .PARAMETER Operation
    # Start, Stop, Restart, or the new start type.
    #
    # .EXAMPLE
    # Get-DeviceInspectorServiceWarning -Name 'CcmExec' -Operation Stop
    #
    # # Returns the warning about the client.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] The warning.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [string[]]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Start', 'Stop', 'Restart', 'Automatic', 'AutomaticDelayedStart', 'Manual', 'Disabled')]
        [string]$Operation
    )

    process {
        $listText = New-Object -TypeName 'System.Collections.Generic.List[string]'
        if ($Name -contains 'CcmExec') {
            if ($Operation -eq 'Stop') { $listText.Add('CcmExec is the Configuration Manager client. While it is stopped, the client gets no policy and runs no deployment.') }
            if ($Operation -eq 'Restart') { $listText.Add('CcmExec is the Configuration Manager client. A restart interrupts the work that the client runs now.') }
            if ($Operation -in 'Manual', 'Disabled') { $listText.Add('The client check expects the start type Automatic for CcmExec.') }
        }
        if ($Name -contains 'Winmgmt' -and $Operation -in 'Stop', 'Restart', 'Disabled') {
            $listText.Add('The Configuration Manager client and this tool need Winmgmt (WMI).')
        }
        if ($Operation -eq 'Disabled') {
            $listText.Add('A disabled service cannot start until you change its start type.')
        }
        $listText -join ' '
    }
}

#endregion Read functions

#region Change functions

function Invoke-DeviceInspectorServiceAction {
    # .SYNOPSIS
    # Starts, stops or restarts one or more services on a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM with Win32_Service StartService and StopService, and waits
    # for the new state. All checks run before the first change. A stop or restart is refused
    # when running services need the selection (use IncludeDependent), when it would stop
    # WinRM, or when a service does not accept a stop. A restart starts again what it stopped.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The service names.
    #
    # .PARAMETER Operation
    # Start, Stop or Restart.
    #
    # .PARAMETER IncludeDependent
    # Also stop the running services that need the selection.
    #
    # .PARAMETER TimeoutSeconds
    # The longest wait for each new state.
    #
    # .PARAMETER DryRun
    # Read the state and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorServiceAction -ComputerName 'WS01' -Name 'BITS' -Operation Restart -DryRun
    #
    # # Lists the steps. Nothing changes.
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
        [ValidatePattern('^[^\\/"\*\?\x00-\x1f]{1,256}\z')]
        [string[]]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Start', 'Stop', 'Restart')]
        [string]$Operation,

        [Parameter(Mandatory = $false)]
        [switch]$IncludeDependent,

        [Parameter(Mandatory = $false)]
        [ValidateRange(1, 600)]
        [int]$TimeoutSeconds = 60,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = '{0} service {1}' -f $Operation, ($Name -join ', ')
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockServiceAction
            ArgumentList = @($Operation, [string[]]$Name, $IncludeDependent.IsPresent, $TimeoutSeconds, $script:scriptBlockP20Busy.ToString())
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

function Invoke-DeviceInspectorServiceStartTypeChange {
    # .SYNOPSIS
    # Changes the start type of one or more services on a device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM with sc.exe config, then reads the start type again.
    # The function does not start or stop a service. It does not disable WinRM.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Name
    # The service names.
    #
    # .PARAMETER StartType
    # Automatic, AutomaticDelayedStart, Manual or Disabled.
    #
    # .PARAMETER DryRun
    # Read the start type and list the steps only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorServiceStartTypeChange -ComputerName 'WS01' -Name 'BITS' -StartType Manual -DryRun
    #
    # # Lists the change. Nothing changes.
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
        [ValidatePattern('^[^\\/"\*\?\x00-\x1f]{1,256}\z')]
        [string[]]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateSet('Automatic', 'AutomaticDelayedStart', 'Manual', 'Disabled')]
        [string]$StartType,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Start type {0} for service {1}' -f $StartType, ($Name -join ', ')
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockServiceStartType
            ArgumentList = @([string[]]$Name, $StartType)
            DryRun       = $DryRun
        }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Change functions
