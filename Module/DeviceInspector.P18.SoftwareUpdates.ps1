Set-StrictMode -Version Latest

# Software updates of one device. The module dot-sources this file after
# DeviceInspectorActions.ps1, so its functions use the module helpers.
# The script blocks named scriptBlockRead* only read the device; a test parses them and
# rejects every call that changes state. This file has no change script block: an install
# runs through Invoke-DeviceInspectorUpdateInstall, and no function restarts a device.
# An install has no undo. After a dropped connection the client continues the job, and
# Get-DeviceInspectorSoftwareUpdate shows its state.

#region Remote script blocks that read

# Runs on the device. The client SDK lists the deployed updates that the device still needs.
$script:scriptBlockReadSoftwareUpdate = {
    param ([Parameter(Mandatory = $false)][string[]]$UpdateId = @())

    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $scriptBlockTime = {
        param($objValue)
        if ($null -eq $objValue) { return $null }
        ([datetime]$objValue).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
    }
    try {
        foreach ($objUpdate in @(Get-CimInstance -Namespace 'root\ccm\ClientSDK' -ClassName 'CCM_SoftwareUpdate')) {
            if (@($UpdateId).Count -gt 0 -and @($UpdateId) -notcontains [string]$objUpdate.UpdateID) { continue }
            $listItem.Add([pscustomobject]@{
                    UpdateId                    = [string]$objUpdate.UpdateID
                    ArticleId                   = [string]$objUpdate.ArticleID
                    BulletinId                  = [string]$objUpdate.BulletinID
                    Title                       = [string]$objUpdate.Name
                    Publisher                   = [string]$objUpdate.Publisher
                    Description                 = [string]$objUpdate.Description
                    ComplianceState             = [int]$objUpdate.ComplianceState
                    EvaluationState             = [int]$objUpdate.EvaluationState
                    PercentComplete             = [int]$objUpdate.PercentComplete
                    ErrorCode                   = [long]$objUpdate.ErrorCode
                    ContentSize                 = [long]$objUpdate.ContentSize
                    Deadline                    = & $scriptBlockTime $objUpdate.Deadline
                    AvailableFrom               = & $scriptBlockTime $objUpdate.StartTime
                    IsUpgrade                   = [bool]$objUpdate.IsUpgrade
                    OverrideServiceWindows      = [bool]$objUpdate.OverrideServiceWindows
                    RebootOutsideServiceWindows = [bool]$objUpdate.RebootOutsideServiceWindows
                    Url                         = [string]$objUpdate.URL
                })
        }
    } catch {
        $listProblem.Add('The updates of the client policy cannot be read. The log file has the reason.')
        $listDetail.Add(('CCM_SoftwareUpdate: {0}' -f $_.Exception.Message))
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

# Runs on the device. The update store holds the scan status of every detected update.
$script:scriptBlockReadUpdateStatus = {
    $ErrorActionPreference = 'Stop'
    $listItem = New-Object -TypeName 'System.Collections.Generic.List[pscustomobject]'
    $listProblem = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    try {
        foreach ($objStatus in @(Get-CimInstance -Namespace 'root\ccm\SoftwareUpdates\UpdatesStore' -ClassName 'CCM_UpdateStatus')) {
            $strScan = $null
            if ($null -ne $objStatus.ScanTime) {
                $strScan = ([datetime]$objStatus.ScanTime).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
            }
            $listItem.Add([pscustomobject]@{
                    ArticleId      = [string]$objStatus.Article
                    BulletinId     = [string]$objStatus.Bulletin
                    Language       = [string]$objStatus.Language
                    RevisionNumber = [long]$objStatus.RevisionNumber
                    ScanTime       = $strScan
                    SourceVersion  = [long]$objStatus.SourceVersion
                    Status         = [string]$objStatus.Status
                    Title          = [string]$objStatus.Title
                    UniqueId       = [string]$objStatus.UniqueId
                    ProductId      = [string]$objStatus.ProductID
                })
        }
    } catch {
        $listProblem.Add('The update store of the client cannot be read. The log file has the reason.')
        $listDetail.Add(('CCM_UpdateStatus: {0}' -f $_.Exception.Message))
    }
    [pscustomobject]@{ Items = @($listItem); Problems = @($listProblem); ProblemDetail = @($listDetail) }
}

#endregion Remote script blocks that read

#region Private helpers

function Invoke-SoftwareUpdateRead {
    # .SYNOPSIS
    # Runs one read script block of this file on the device and shapes its output.
    #
    # .DESCRIPTION
    # A connection failure gives no items and a fixed text in Problems. The exception
    # text goes to ProblemDetail only.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][string]$ComputerName,
        [Parameter(Mandatory = $true)][scriptblock]$ScriptBlock,
        [Parameter(Mandatory = $false)][object[]]$ArgumentList = @(),
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableInvoke = @{ ComputerName = $ComputerName; ScriptBlock = $ScriptBlock; ArgumentList = $ArgumentList }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableInvoke['Credential'] = $Credential }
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

function Add-SoftwareUpdateRowText {
    # .SYNOPSIS
    # Adds the texts and marks of one update row that the device sent as numbers.
    #
    # .DESCRIPTION
    # StateMark is Idle, Busy, Waiting, Restart, Done or Failed, from the evaluation state.
    # Overdue is true for a required update with a deadline in the past.
    #
    # .OUTPUTS
    # [pscustomobject] The same row with more properties.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ([Parameter(Mandatory = $true)][object]$Item)

    process {
        $intState = [int]$Item.EvaluationState
        $strMark = 'Waiting'
        if (@(0, 1) -contains $intState) { $strMark = 'Idle' }
        elseif (@(2, 3, 4, 5, 6, 7, 11, 20) -contains $intState) { $strMark = 'Busy' }
        elseif (@(8, 9, 10) -contains $intState) { $strMark = 'Restart' }
        elseif ($intState -eq 12) { $strMark = 'Done' }
        elseif ($intState -eq 13) { $strMark = 'Failed' }

        $arrCompliance = @('Required', 'Installed', 'Unknown or not applicable', 'Evaluation error', 'Not evaluated', 'Not updated', 'Not configured')
        $intCompliance = [int]$Item.ComplianceState
        $strCompliance = 'State {0}' -f $intCompliance
        if ($intCompliance -ge 0 -and $intCompliance -lt $arrCompliance.Count) { $strCompliance = $arrCompliance[$intCompliance] }

        $strOutcome = $strCompliance
        if ($strMark -eq 'Failed') { $strOutcome = 'Failed' }
        elseif ($strMark -eq 'Restart') { $strOutcome = 'Restart pending' }
        elseif ($strMark -eq 'Done') { $strOutcome = 'Install complete' }
        elseif ($strMark -eq 'Busy') { $strOutcome = 'In progress' }
        elseif ($strMark -eq 'Waiting') { $strOutcome = 'Waiting' }

        $strErrorText = ''
        $longCode = [long]$Item.ErrorCode
        if ($longCode -ne 0 -and (Get-Command -Name Get-SuiteErrorText -ErrorAction SilentlyContinue)) {
            if ($longCode -gt [int]::MaxValue) { $longCode -= 4294967296 }
            if ($longCode -ge [int]::MinValue -and $longCode -le [int]::MaxValue) {
                $strErrorText = ([string](Get-SuiteErrorText -Code ([int]$longCode))).Trim()
            }
        }

        $boolOverdue = $false
        if ($intCompliance -eq 0 -and -not [string]::IsNullOrEmpty([string]$Item.Deadline)) {
            $datetimeDeadline = [datetime]::Parse([string]$Item.Deadline, [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind)
            $boolOverdue = $datetimeDeadline.ToUniversalTime() -lt [datetime]::UtcNow
        }

        foreach ($arrPair in @(
                @('Compliance', $strCompliance),
                @('EvaluationText', (ConvertTo-UpdateStateName -EvaluationState $intState)),
                @('StateMark', $strMark),
                @('Outcome', $strOutcome),
                @('ErrorText', $strErrorText),
                @('IsRequired', ($intCompliance -eq 0)),
                @('IsMandatory', ($intCompliance -eq 0 -and -not [string]::IsNullOrEmpty([string]$Item.Deadline))),
                @('Overdue', $boolOverdue))) {
            $Item | Add-Member -NotePropertyName $arrPair[0] -NotePropertyValue $arrPair[1] -Force
        }
        $Item
    }
}

function Start-RemoteConsoleProcess {
    # .SYNOPSIS
    # Starts the local console process. It exists as a function so that tests can replace it.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$ArgumentList
    )

    process {
        Start-Process -FilePath $FilePath -ArgumentList $ArgumentList
    }
}

#endregion Private helpers

#region Public functions

function Get-DeviceInspectorSoftwareUpdate {
    # .SYNOPSIS
    # Lists the deployed software updates that a device still needs, with counts.
    #
    # .DESCRIPTION
    # Read-only. Reads CCM_SoftwareUpdate over WinRM. The client SDK returns the updates
    # that are deployed to the device, applicable and not yet installed, so Installed
    # counts only rows that the client still lists. Times are UTC. ContentSize is the
    # value of the client, which it sets after the download.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER UpdateId
    # Optional. Read these updates only, for the follow-up after an install.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorSoftwareUpdate -ComputerName 'WS01').StatusText
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, ReadAt, Items, Problems, ProblemDetail,
    # Total, Required, Installed, StatusText. A row holds UpdateId, ArticleId, BulletinId,
    # Title, Publisher, Description, ComplianceState, Compliance, EvaluationState,
    # EvaluationText, StateMark, Outcome, PercentComplete, ErrorCode, ErrorText,
    # ContentSize, Deadline, AvailableFrom, IsUpgrade, IsRequired, IsMandatory, Overdue,
    # OverrideServiceWindows, RebootOutsideServiceWindows and Url.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $false)][ValidatePattern('^[A-Za-z0-9_{}/.-]{1,200}\z')][string[]]$UpdateId = @(),
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockReadSoftwareUpdate
            ArgumentList = @(, [string[]]@($UpdateId))
        }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableRead['Credential'] = $Credential }
        $objResult = Invoke-SoftwareUpdateRead @hashtableRead
        $objResult.Items = [object[]]@($objResult.Items | ForEach-Object { Add-SoftwareUpdateRowText -Item $_ })
        $intRequired = @($objResult.Items | Where-Object { $_.IsRequired }).Count
        $intInstalled = @($objResult.Items | Where-Object { $_.ComplianceState -eq 1 }).Count
        $strStatus = 'Updates: {0}. Required: {1}. Installed: {2}.' -f $objResult.Items.Count, $intRequired, $intInstalled
        if ($objResult.Problems.Count -gt 0) { $strStatus = $objResult.Problems[0] }
        $objResult | Add-Member -NotePropertyName 'Total' -NotePropertyValue $objResult.Items.Count
        $objResult | Add-Member -NotePropertyName 'Required' -NotePropertyValue $intRequired
        $objResult | Add-Member -NotePropertyName 'Installed' -NotePropertyValue $intInstalled
        $objResult | Add-Member -NotePropertyName 'StatusText' -NotePropertyValue $strStatus
        $objResult
    }
}

function Select-DeviceInspectorSoftwareUpdate {
    # .SYNOPSIS
    # Keeps the update rows that match a filter text and the Required only option.
    #
    # .DESCRIPTION
    # The text matches part of the article ID (with or without KB), title, bulletin ID or
    # update ID. The match ignores case, and wildcard characters are plain text.
    #
    # .PARAMETER Item
    # The rows from Get-DeviceInspectorSoftwareUpdate.
    #
    # .PARAMETER Filter
    # The filter text.
    #
    # .PARAMETER RequiredOnly
    # Keep required rows only.
    #
    # .EXAMPLE
    # Select-DeviceInspectorSoftwareUpdate -Item $objUpdates.Items -Filter 'KB5043080' -RequiredOnly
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
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Item,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Filter = '',
        [Parameter(Mandatory = $false)][switch]$RequiredOnly
    )

    process {
        $strFilter = $Filter.Trim()
        foreach ($objItem in $Item) {
            if ($RequiredOnly -and -not $objItem.IsRequired) { continue }
            if ($strFilter.Length -eq 0) { $objItem; continue }
            foreach ($strValue in @($objItem.ArticleId, ('KB{0}' -f $objItem.ArticleId), $objItem.Title, $objItem.BulletinId, $objItem.UpdateId)) {
                if (([string]$strValue).IndexOf($strFilter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                    $objItem
                    break
                }
            }
        }
    }
}

function ConvertTo-DeviceInspectorSoftwareUpdateJson {
    # .SYNOPSIS
    # Gives one update row as JSON text for the clipboard.
    #
    # .PARAMETER Item
    # One row from Get-DeviceInspectorSoftwareUpdate or Get-DeviceInspectorUpdateStatus.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorSoftwareUpdateJson -Item $objUpdates.Items[0] | Set-Clipboard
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
    param ([Parameter(Mandatory = $true)][object]$Item)

    process {
        $Item | Select-Object -Property * -ExcludeProperty PSComputerName, RunspaceId, PSShowComputerName | ConvertTo-Json -Depth 3
    }
}

function Install-DeviceInspectorSoftwareUpdate {
    # .SYNOPSIS
    # Installs the selected, all required or all mandatory updates of a device.
    #
    # .DESCRIPTION
    # Reads the updates, picks the IDs of the scope and passes them to
    # Invoke-DeviceInspectorUpdateInstall. Selected takes UpdateId. Required takes every
    # required (approved, missing) update. Mandatory takes the required updates with a
    # deadline. An empty pick ends here: the install function reads an empty list as all
    # updates, so it is never called with one. The function never restarts the device.
    # The client can restart it when the deployment permits that. An install has no undo.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Scope
    # Selected, Required or Mandatory.
    #
    # .PARAMETER UpdateId
    # The update IDs for Selected.
    #
    # .PARAMETER DryRun
    # List the updates only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Install-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -Scope Mandatory -DryRun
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
        [Parameter(Mandatory = $true)][ValidateSet('Selected', 'Required', 'Mandatory')][string]$Scope,
        [Parameter(Mandatory = $false)][ValidatePattern('^[A-Za-z0-9_{}/.-]{1,200}\z')][string[]]$UpdateId = @(),
        [Parameter(Mandatory = $false)][switch]$DryRun,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $strAction = @{
            Selected  = 'Install selected pending updates'
            Required  = 'Install all required updates'
            Mandatory = 'Install all mandatory updates'
        }[$Scope]
        $hashtableCommon = @{ ComputerName = $ComputerName }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableCommon['Credential'] = $Credential }
        $scriptBlockRefuse = {
            param([string]$strSummary, [string[]]$arrDetail)
            New-DeviceInspectorActionRecord -Action $strAction -ComputerName $ComputerName -DryRun $DryRun.IsPresent -Succeeded $false -Summary $strSummary -Steps @() -Detail $arrDetail
        }
        if ($Scope -eq 'Selected' -and @($UpdateId).Count -eq 0) {
            return & $scriptBlockRefuse 'No update is selected. Nothing changed.' @()
        }
        $objRead = Get-DeviceInspectorSoftwareUpdate @hashtableCommon
        if ($objRead.Problems.Count -gt 0) {
            return & $scriptBlockRefuse ('{0} Nothing changed.' -f $objRead.Problems[0]) $objRead.ProblemDetail
        }
        $arrPick = @($objRead.Items | Where-Object { $_.IsRequired })
        if ($Scope -eq 'Selected') { $arrPick = @($arrPick | Where-Object { @($UpdateId) -contains $_.UpdateId }) }
        if ($Scope -eq 'Mandatory') { $arrPick = @($arrPick | Where-Object { $_.IsMandatory }) }
        if ($arrPick.Count -eq 0) {
            return & $scriptBlockRefuse 'No update to install: the client policy has no required update in this scope. Nothing changed.' @()
        }
        $objRecord = Invoke-DeviceInspectorUpdateInstall @hashtableCommon -UpdateId ([string[]]@($arrPick | ForEach-Object { $_.UpdateId })) -DryRun:$DryRun
        $objRecord.Action = $strAction
        $intReboot = @($arrPick | Where-Object { $_.RebootOutsideServiceWindows }).Count
        $strRestart = 'The tool does not restart the device. The client can restart it as the deployment sets; {0} of {1} updates can restart outside maintenance windows.' -f $intReboot, $arrPick.Count
        $objRecord.Steps = [string[]](@($objRecord.Steps) + $strRestart)
        $objRecord
    }
}

function Wait-DeviceInspectorSoftwareUpdate {
    # .SYNOPSIS
    # Follows the state of updates after an install until no job is in progress.
    #
    # .DESCRIPTION
    # Read-only. Reads the updates every IntervalSeconds. An update that the client no
    # longer lists is reported in GoneUpdateId; the client drops installed updates.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER UpdateId
    # The updates to follow.
    #
    # .PARAMETER TimeoutSeconds
    # The longest time to follow.
    #
    # .PARAMETER IntervalSeconds
    # The time between two reads.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Wait-DeviceInspectorSoftwareUpdate -ComputerName 'WS01' -UpdateId $arrId
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Completed, Items, GoneUpdateId, Problems, ProblemDetail.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_{}/.-]{1,200}\z')][string[]]$UpdateId,
        [Parameter(Mandatory = $false)][ValidateRange(0, 7200)][int]$TimeoutSeconds = 600,
        [Parameter(Mandatory = $false)][ValidateRange(0, 600)][int]$IntervalSeconds = 15,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{ ComputerName = $ComputerName; UpdateId = $UpdateId }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableRead['Credential'] = $Credential }
        $datetimeEnd = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
        do {
            $objRead = Get-DeviceInspectorSoftwareUpdate @hashtableRead
            $boolBusy = @($objRead.Items | Where-Object { $_.StateMark -eq 'Busy' }).Count -gt 0
            $boolDone = $objRead.Problems.Count -eq 0 -and -not $boolBusy
            if ($boolDone -or [datetime]::UtcNow -ge $datetimeEnd) { break }
            Start-Sleep -Seconds $IntervalSeconds
        } while ($true)
        $arrSeen = @($objRead.Items | ForEach-Object { $_.UpdateId })
        $arrGone = @()
        if ($objRead.Problems.Count -eq 0) { $arrGone = @($UpdateId | Where-Object { $arrSeen -notcontains $_ }) }
        [pscustomobject]@{
            ComputerName  = $ComputerName
            Completed     = $boolDone
            Items         = $objRead.Items
            GoneUpdateId  = [string[]]$arrGone
            Problems      = $objRead.Problems
            ProblemDetail = $objRead.ProblemDetail
        }
    }
}

function Get-DeviceInspectorUpdateStatus {
    # .SYNOPSIS
    # Lists the scan status of every update that the device detected.
    #
    # .DESCRIPTION
    # Read-only. Reads CCM_UpdateStatus in root\ccm\SoftwareUpdates\UpdatesStore over
    # WinRM. ScanTime is UTC.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorUpdateStatus -ComputerName 'WS01').Items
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
        [Parameter(Mandatory = $true)][ValidatePattern('^[A-Za-z0-9_.-]{1,255}\z')][string]$ComputerName,
        [Parameter(Mandatory = $false)][System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableRead = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockReadUpdateStatus }
        if ($PSBoundParameters.ContainsKey('Credential')) { $hashtableRead['Credential'] = $Credential }
        Invoke-SoftwareUpdateRead @hashtableRead
    }
}

function Select-DeviceInspectorUpdateStatus {
    # .SYNOPSIS
    # Keeps the status rows for Missing only, Hide duplicates and a filter text.
    #
    # .DESCRIPTION
    # A duplicate is a row with the same article ID, bulletin ID and product ID. The row
    # with the highest revision stays. Rows without article and bulletin ID are never
    # duplicates. UniqueId and ProductId stay on every row; a window shows them when
    # duplicates are shown.
    #
    # .PARAMETER Item
    # The rows from Get-DeviceInspectorUpdateStatus.
    #
    # .PARAMETER MissingOnly
    # Keep rows with the status Missing.
    #
    # .PARAMETER HideDuplicates
    # Keep one row of each duplicate set.
    #
    # .PARAMETER Filter
    # Part of the article ID, bulletin ID or title.
    #
    # .EXAMPLE
    # Select-DeviceInspectorUpdateStatus -Item $objStatus.Items -MissingOnly -HideDuplicates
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
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Item,
        [Parameter(Mandatory = $false)][switch]$MissingOnly,
        [Parameter(Mandatory = $false)][switch]$HideDuplicates,
        [Parameter(Mandatory = $false)][AllowEmptyString()][string]$Filter = ''
    )

    process {
        $strFilter = $Filter.Trim()
        $arrRow = @($Item | Where-Object {
                (-not $MissingOnly -or $_.Status -eq 'Missing') -and
                ($strFilter.Length -eq 0 -or ('KB{0} {1} {2}' -f $_.ArticleId, $_.BulletinId, $_.Title).IndexOf($strFilter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0)
            })
        if ($HideDuplicates) {
            $arrRow = @($arrRow | Group-Object -Property {
                    if ($_.ArticleId -or $_.BulletinId) { '{0}|{1}|{2}' -f $_.ArticleId, $_.BulletinId, $_.ProductId } else { $_.UniqueId }
                } | ForEach-Object { $_.Group | Sort-Object -Property RevisionNumber -Descending | Select-Object -First 1 })
        }
        $arrRow | Sort-Object -Property ArticleId, Title
    }
}

function Get-DeviceInspectorSoftwareUpdateLogName {
    # .SYNOPSIS
    # Lists the client logs of software updates.
    #
    # .DESCRIPTION
    # Read-DeviceInspectorClientLog opens a log with Available true. WindowsUpdate.log is
    # not in the client log folder, so it is listed as not available.
    #
    # .EXAMPLE
    # Get-DeviceInspectorSoftwareUpdateLogName
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Name, Available.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param ()

    process {
        foreach ($strName in 'UpdatesDeployment.log', 'UpdatesHandler.log', 'WUAHandler.log', 'ScanAgent.log') {
            [pscustomobject]@{ Name = $strName; Available = $true }
        }
        [pscustomobject]@{ Name = 'WindowsUpdate.log'; Available = $false }
    }
}

function Open-DeviceInspectorRemoteConsole {
    # .SYNOPSIS
    # Opens a local Windows PowerShell window with a remote session to a device.
    #
    # .DESCRIPTION
    # Starts powershell.exe on this computer with Enter-PSSession. No password is passed
    # or written to a file: with UserName, the new window asks for the password. The
    # session can change anything on the device. With DryRun nothing starts.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Port
    # Optional. The WinRM port. 0 means the default.
    #
    # .PARAMETER UseSsl
    # Connect with HTTPS.
    #
    # .PARAMETER UserName
    # Optional. The account for the session.
    #
    # .PARAMETER DryRun
    # Give the command line only.
    #
    # .EXAMPLE
    # Open-DeviceInspectorRemoteConsole -ComputerName 'WS01' -DryRun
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
        [Parameter(Mandatory = $false)][ValidateRange(0, 65535)][int]$Port = 0,
        [Parameter(Mandatory = $false)][switch]$UseSsl,
        [Parameter(Mandatory = $false)][ValidatePattern('^[A-Za-z0-9_.@\\ -]{0,256}\z')][string]$UserName = '',
        [Parameter(Mandatory = $false)][switch]$DryRun
    )

    process {
        $strCommand = "Enter-PSSession -ComputerName '{0}'" -f $ComputerName
        if ($Port -gt 0) { $strCommand = '{0} -Port {1}' -f $strCommand, $Port }
        if ($UseSsl) { $strCommand = '{0} -UseSSL' -f $strCommand }
        if ($UserName) { $strCommand = "{0} -Credential '{1}'" -f $strCommand, $UserName }
        $strFile = Join-Path -Path ([System.Environment]::SystemDirectory) -ChildPath 'WindowsPowerShell\v1.0\powershell.exe'
        $strArgument = '-NoExit -NoProfile -Command "{0}"' -f $strCommand
        $hashtableRecord = @{ Action = 'Open remote console'; ComputerName = $ComputerName; DryRun = $DryRun.IsPresent }
        if ($DryRun) {
            return New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $true -Summary 'Dry run: no window opened.' -Steps @(('Dry run: would start: powershell.exe {0}' -f $strArgument))
        }
        try {
            Start-RemoteConsoleProcess -FilePath $strFile -ArgumentList $strArgument
        } catch {
            return New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $false -Summary 'The console window did not open. The action log has the reason.' -Steps @() -Detail @([string]$_.Exception.Message)
        }
        New-DeviceInspectorActionRecord @hashtableRecord -Succeeded $true -Summary 'A console window opened. The window shows the result of the connection.' -Steps @(('Started: powershell.exe {0}' -f $strArgument))
    }
}

#endregion Public functions
