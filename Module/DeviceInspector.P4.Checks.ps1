Set-StrictMode -Version Latest

# Read-only checks of the client of one device, as it is now. The report of
# DeviceInspector.P4.Health.ps1 shows the state at the last evaluation; these rows show
# the state at the time of the read. The file is dot-sourced in the module scope, after
# DeviceInspectorActions.ps1, because the read uses Invoke-ActionDeviceScript.
#
# Nothing here changes a device (Tests\P4.Checks.Tests.ps1 holds the guard). Repairs
# belong to Client Health. The expected values are the ones of the Microsoft Learn page
# "Client health checks":
# https://learn.microsoft.com/intune/configmgr/core/clients/manage/client-health-checks
# A fact that cannot be read gives Unknown, never Failed.

#region Remote script blocks

# Read only. Returns the facts that the checks need. A $null fact means: not read.
$script:scriptBlockClientCheckRead = {
    $ErrorActionPreference = 'Stop'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $objFact = @{
        Service = $null; TaskState = 'Unknown'; TaskLastRun = ''; RegistryLastRun = ''
        ClientVersion = $null; DiskSize = $null; DiskFree = $null
        DeviceUtcNow = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
    }
    try {
        $objFact.Service = @(Get-CimInstance -ClassName 'Win32_Service' -Filter "Name='CcmExec' OR Name='Winmgmt' OR Name='BITS' OR Name='wuauserv' OR Name='lppsvc'" | ForEach-Object {
                [pscustomobject]@{ Name = [string]$_.Name; State = [string]$_.State; StartMode = [string]$_.StartMode }
            })
    } catch {
        $listDetail.Add(('Service read: {0}' -f $_.Exception.Message))
    }
    try {
        $arrTask = @(Get-ScheduledTask | Where-Object { $_.TaskPath -eq '\Microsoft\Configuration Manager\' } | Where-Object {
                @($_.Actions | Where-Object { $null -ne $_.PSObject.Properties['Execute'] -and [string]$_.Execute -match '(^|\\)ccmeval\.exe"?$' }).Count -gt 0
            })
        $objFact.TaskState = 'Missing'
        if ($arrTask.Count -gt 0) {
            $objFact.TaskState = [string]$arrTask[0].State
            $objInfo = $arrTask[0] | Get-ScheduledTaskInfo
            # A task that never ran reports a date before the year 2000.
            if ($null -ne $objInfo.LastRunTime -and ([datetime]$objInfo.LastRunTime).Year -ge 2000) {
                $objFact.TaskLastRun = ([datetime]$objInfo.LastRunTime).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
            }
        }
    } catch {
        $listDetail.Add(('Scheduled task read: {0}' -f $_.Exception.Message))
    }
    try {
        $objEval = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\CCM\CcmEval' -ErrorAction SilentlyContinue
        if ($null -ne $objEval -and $null -ne $objEval.PSObject.Properties['LastEvalTime']) {
            $objFact.RegistryLastRun = [string]$objEval.LastEvalTime
        }
    } catch {
        $listDetail.Add(('CcmEval registry read: {0}' -f $_.Exception.Message))
    }
    try {
        $objFact.ClientVersion = [string](Get-CimInstance -Namespace 'root\ccm' -ClassName 'SMS_Client').ClientVersion
    } catch {
        $listDetail.Add(('Client WMI read: {0}' -f $_.Exception.Message))
    }
    try {
        $objDisk = Get-CimInstance -ClassName 'Win32_LogicalDisk' -Filter ("DeviceID='{0}'" -f $env:SystemDrive)
        if ($null -ne $objDisk) {
            $objFact.DiskSize = $objDisk.Size
            $objFact.DiskFree = $objDisk.FreeSpace
        }
    } catch {
        $listDetail.Add(('Disk read: {0}' -f $_.Exception.Message))
    }
    $objFact['Detail'] = @($listDetail)
    [pscustomobject]$objFact
}

#endregion Remote script blocks

#region Parsers

function ConvertTo-DeviceInspectorClientCheckRow {
    # .SYNOPSIS
    # Turns the facts of a device into check rows.
    #
    # .DESCRIPTION
    # Each row has a status: Passed, Failed or Unknown. Unknown means that the fact was
    # not read, so the check gives no verdict.
    #
    # .PARAMETER Fact
    # The object that the device read returns.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorClientCheckRow -Fact $objFact
    #
    # # Returns one row for each check.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Id, Description, Status, Detail.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [psobject]$Fact
    )

    process {
        $scriptBlockRow = {
            param ([string]$strId, [string]$strDescription, [string]$strStatus, [string]$strDetail)
            [pscustomobject]@{ Id = $strId; Description = $strDescription; Status = $strStatus; Detail = $strDetail }
        }
        $scriptBlockVerdict = {
            param ([bool]$boolPassed)
            if ($boolPassed) { return 'Passed' }
            'Failed'
        }
        # Name, description of the service, allowed start modes, must run.
        $arrRule = @(
            @{ Name = 'CcmExec'; Text = 'SMS Agent Host'; Mode = @('Auto'); Run = $true }
            @{ Name = 'Winmgmt'; Text = 'Windows Management Instrumentation'; Mode = @('Auto'); Run = $true }
            @{ Name = 'BITS'; Text = 'Background Intelligent Transfer Service'; Mode = @('Auto', 'Manual'); Run = $false }
            @{ Name = 'wuauserv'; Text = 'Windows Update'; Mode = @('Auto', 'Manual'); Run = $false }
            @{ Name = 'lppsvc'; Text = 'Microsoft Policy Platform'; Mode = @('Manual'); Run = $false }
        )
        $hashtableModeText = @{ Auto = 'Automatic'; Manual = 'Manual'; Disabled = 'Disabled' }
        foreach ($hashtableRule in $arrRule) {
            $strName = $hashtableRule.Name
            $arrId = @(('{0}.Exists' -f $strName), ('{0}.StartType' -f $strName))
            if ($hashtableRule.Run) { $arrId += ('{0}.Running' -f $strName) }
            # A description that ends in Service does not say the word twice.
            $strSubject = $hashtableRule.Text -replace ' Service$', ''
            $arrText = @(
                ('{0} Service Exists' -f $strSubject)
                ('{0} Start Type Is {1}' -f $hashtableRule.Text, (@($hashtableRule.Mode | ForEach-Object { $hashtableModeText[$_] }) -join ' or '))
                ('{0} Service Runs' -f $strSubject)
            )
            if ($null -eq $Fact.Service) {
                for ($intIndex = 0; $intIndex -lt $arrId.Count; $intIndex++) {
                    & $scriptBlockRow $arrId[$intIndex] $arrText[$intIndex] 'Unknown' 'The services cannot be read.'
                }
                continue
            }
            $objService = @($Fact.Service | Where-Object { $_.Name -eq $strName }) | Select-Object -First 1
            if ($null -eq $objService) {
                & $scriptBlockRow $arrId[0] $arrText[0] 'Failed' ('The service {0} does not exist.' -f $strName)
                continue
            }
            & $scriptBlockRow $arrId[0] $arrText[0] 'Passed' ''
            $strMode = [string]$objService.StartMode
            $strModeText = $strMode
            if ($hashtableModeText.ContainsKey($strMode)) { $strModeText = $hashtableModeText[$strMode] }
            & $scriptBlockRow $arrId[1] $arrText[1] (& $scriptBlockVerdict ($hashtableRule.Mode -contains $strMode)) ('Start type {0}.' -f $strModeText)
            if ($hashtableRule.Run) {
                & $scriptBlockRow $arrId[2] $arrText[2] (& $scriptBlockVerdict ([string]$objService.State -eq 'Running')) ('State {0}.' -f $objService.State)
            }
        }

        if ($null -eq $Fact.ClientVersion -or [string]::IsNullOrEmpty([string]$Fact.ClientVersion)) {
            # A read that fails does not tell a missing client from a broken WMI.
            & $scriptBlockRow 'Client.Wmi' 'Client WMI Provider Answers' 'Unknown' 'root\ccm:SMS_Client gave no version.'
        } else {
            & $scriptBlockRow 'Client.Wmi' 'Client WMI Provider Answers' 'Passed' ('Client version {0}.' -f $Fact.ClientVersion)
        }

        $strTaskText = 'Client Health Evaluation Task Exists'
        $strRecentText = 'Client Health Evaluation Ran in the Past Three Days'
        switch ([string]$Fact.TaskState) {
            'Unknown' { & $scriptBlockRow 'CcmEval.Task' $strTaskText 'Unknown' 'The scheduled tasks cannot be read.' }
            'Missing' { & $scriptBlockRow 'CcmEval.Task' $strTaskText 'Failed' 'No task runs CcmEval.exe.' }
            'Disabled' { & $scriptBlockRow 'CcmEval.Task' $strTaskText 'Failed' 'The task is disabled.' }
            default { & $scriptBlockRow 'CcmEval.Task' $strTaskText 'Passed' ('Task state {0}.' -f $Fact.TaskState) }
        }
        $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
        $objStyle = [System.Globalization.DateTimeStyles]::AssumeUniversal
        $objNow = [System.DateTimeOffset]::MinValue
        $boolNow = [System.DateTimeOffset]::TryParse([string]$Fact.DeviceUtcNow, $objCulture, $objStyle, [ref]$objNow)
        $objLast = $null
        foreach ($strTime in @([string]$Fact.TaskLastRun, [string]$Fact.RegistryLastRun)) {
            $objTime = [System.DateTimeOffset]::MinValue
            if ([System.DateTimeOffset]::TryParse($strTime, $objCulture, $objStyle, [ref]$objTime) -and ($null -eq $objLast -or $objTime -gt $objLast)) {
                $objLast = $objTime
            }
        }
        if ($boolNow -and $null -ne $objLast) {
            $strLast = $objLast.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
            & $scriptBlockRow 'CcmEval.Recent' $strRecentText (& $scriptBlockVerdict (($objNow - $objLast).TotalDays -le 3)) ('Last run {0}.' -f $strLast)
        } else {
            & $scriptBlockRow 'CcmEval.Recent' $strRecentText 'Unknown' 'No time of a last run was read.'
        }

        $strDiskText = 'More Than 1 Percent of the System Drive Is Free'
        if ($null -eq $Fact.DiskSize -or $null -eq $Fact.DiskFree -or [double]$Fact.DiskSize -le 0) {
            & $scriptBlockRow 'Disk.Free' $strDiskText 'Unknown' 'The system drive cannot be read.'
        } else {
            $doublePercent = 100.0 * [double]$Fact.DiskFree / [double]$Fact.DiskSize
            & $scriptBlockRow 'Disk.Free' $strDiskText (& $scriptBlockVerdict ($doublePercent -gt 1)) ([string]::Format($objCulture, 'Free {0:0.0} percent.', $doublePercent))
        }
    }
}

#endregion Parsers

#region Public functions

function Get-DeviceInspectorClientCheck {
    # .SYNOPSIS
    # Runs read-only checks of the Configuration Manager client of a device.
    #
    # .DESCRIPTION
    # Read only. Checks the client service and the services that the client needs, the
    # client WMI provider, the client health evaluation task and its last run, and the
    # free space of the system drive. It repairs nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorClientCheck -ComputerName 'WS01').Checks
    #
    # # Lists the checks with their status.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, ReadAt, Succeeded, Summary, PassCount, FailCount,
    # UnknownCount, Checks, Detail.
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
        [ValidatePattern('^[A-Za-z0-9_-][A-Za-z0-9_.-]{0,254}\z')]
        [string]$ComputerName,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $objOutput = [pscustomobject]@{
            ComputerName = $ComputerName
            ReadAt = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            Succeeded = $false; Summary = ''; PassCount = 0; FailCount = 0; UnknownCount = 0; Checks = @(); Detail = @()
        }
        $hashtableArgument = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockClientCheckRead }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        try {
            $objRaw = @(Invoke-ActionDeviceScript @hashtableArgument) | Select-Object -Last 1
        } catch {
            $objOutput.Summary = 'Cannot check the client of {0}. The log file has the reason.' -f $ComputerName
            $objOutput.Detail = @([string]$_.Exception.Message)
            return $objOutput
        }
        if ($null -eq $objRaw -or $null -eq $objRaw.PSObject.Properties['TaskState']) {
            $objOutput.Summary = 'The device returned no result.'
            return $objOutput
        }
        $objOutput.Checks = @(ConvertTo-DeviceInspectorClientCheckRow -Fact $objRaw)
        $objOutput.PassCount = @($objOutput.Checks | Where-Object { $_.Status -eq 'Passed' }).Count
        $objOutput.FailCount = @($objOutput.Checks | Where-Object { $_.Status -eq 'Failed' }).Count
        $objOutput.UnknownCount = @($objOutput.Checks | Where-Object { $_.Status -eq 'Unknown' }).Count
        $objOutput.Succeeded = $true
        $objOutput.Summary = 'Checks: {0} passed, {1} failed, {2} unknown.' -f $objOutput.PassCount, $objOutput.FailCount, $objOutput.UnknownCount
        $objOutput.Detail = @($objRaw.Detail | Where-Object { $_ } | ForEach-Object { [string]$_ })
        $objOutput
    }
}

#endregion Public functions
