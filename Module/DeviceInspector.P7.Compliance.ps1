# Compliance baselines of one device: the list from the client, the report of one
# baseline, and the evaluation. The file is dot-sourced by the module after the
# actions file, because the evaluation uses Invoke-ActionOnDevice.
#
# Only the script block scriptBlockBaselineEvaluation changes anything. Every other
# part of this file only reads, and the guard test of this file checks that.
#
# The client class root\ccm\dcm:SMS_DesiredConfiguration has no page on Microsoft
# Learn. The property names, the method parameters and the value lists come from
# the class on a client.

Set-StrictMode -Version Latest

#region Remote script blocks

# Runs on the device. Reads the baselines that the client holds. It changes nothing.
$script:scriptBlockBaselineRead = {
    $ErrorActionPreference = 'Stop'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    try {
        $arrInstance = @(Get-CimInstance -Namespace 'root\ccm\dcm' -ClassName 'SMS_DesiredConfiguration')
    } catch {
        return [pscustomobject]@{ Read = $false; Baselines = @(); Detail = [string]$_.Exception.Message }
    }
    $arrRow = @(foreach ($objInstance in $arrInstance) {
            $strLast = ''
            if ($null -ne $objInstance.LastEvalTime) {
                $strLast = ([datetime]$objInstance.LastEvalTime).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
            }
            [pscustomobject]@{
                Name            = [string]$objInstance.Name
                DisplayName     = [string]$objInstance.DisplayName
                Version         = [string]$objInstance.Version
                IsMachineTarget = [bool]$objInstance.IsMachineTarget
                ComplianceCode  = $objInstance.LastComplianceStatus
                StatusCode      = $objInstance.Status
                LastEvaluation  = $strLast
                Report          = [string]$objInstance.ComplianceDetails
            }
        })
    [pscustomobject]@{ Read = $true; Baselines = $arrRow; Detail = '' }
}

# Runs on the device. Asks the client to evaluate the named baselines, then waits for
# the result. The evaluation runs the scripts of the configuration items on the
# device, so it counts as a change.
$script:scriptBlockBaselineEvaluation = {
    param (
        [Parameter(Mandatory = $true)][bool]$DryRun,
        [Parameter(Mandatory = $true)][object[]]$Baseline,
        [Parameter(Mandatory = $true)][int]$TimeoutSecond
    )

    $ErrorActionPreference = 'Stop'
    $listStep = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $arrComplianceName = @('Non-compliant', 'Compliant', 'Not applicable', 'Unknown', 'Error', 'Not evaluated')
    $scriptBlockText = {
        param($objValue)
        if ($null -ne $objValue -and [int]$objValue -ge 0 -and [int]$objValue -lt $arrComplianceName.Count) {
            return $arrComplianceName[[int]$objValue]
        }
        return ('value {0}' -f $objValue)
    }
    $scriptBlockEnd = {
        param([bool]$boolSucceeded, [string]$strSummary)
        [pscustomobject]@{ Succeeded = $boolSucceeded; Summary = $strSummary; Steps = @($listStep); Detail = @($listDetail) }
    }
    $scriptBlockRead = {
        Get-CimInstance -Namespace 'root\ccm\dcm' -ClassName 'SMS_DesiredConfiguration'
    }

    try {
        $arrAll = @(& $scriptBlockRead)
    } catch {
        $listDetail.Add(('Baseline read: {0}' -f $_.Exception.Message))
        return (& $scriptBlockEnd $false 'The compliance baselines cannot be read. The action log has the reason.')
    }

    $listTarget = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $intMissing = 0
    # An instance is one name, one version and one target. Only the instances that were asked for are evaluated.
    foreach ($objWanted in $Baseline) {
        $arrMatch = @($arrAll | Where-Object { [string]$_.Name -eq [string]$objWanted.Name -and [string]$_.Version -eq [string]$objWanted.Version -and [bool]$_.IsMachineTarget -eq [bool]$objWanted.IsMachineTarget })
        if ($arrMatch.Count -eq 0) {
            $intMissing++
            $listStep.Add(('The client has no baseline {0}, version {1}.' -f $objWanted.Name, $objWanted.Version))
            continue
        }
        $objMatch = $arrMatch[0]
        $listTarget.Add([pscustomobject]@{
                Name            = [string]$objMatch.Name
                DisplayName     = [string]$objMatch.DisplayName
                Version         = [string]$objMatch.Version
                IsMachineTarget = [bool]$objMatch.IsMachineTarget
                Before          = $objMatch.LastComplianceStatus
                BeforeTime      = $objMatch.LastEvalTime
                Started         = $false
                Busy            = $false
                Done            = $false
            })
    }
    if ($listTarget.Count -eq 0) {
        return (& $scriptBlockEnd $false 'Nothing to evaluate: the client has none of these baselines. List the baselines again.')
    }

    if ($DryRun) {
        foreach ($objTarget in $listTarget) {
            $listStep.Add(('Dry run: would evaluate {0}, version {1}, compliance now {2}.' -f $objTarget.DisplayName, $objTarget.Version, (& $scriptBlockText $objTarget.Before)))
        }
        return (& $scriptBlockEnd ($intMissing -eq 0) ('Dry run: would evaluate {0} baseline(s). Nothing changed.' -f $listTarget.Count))
    }

    $intRefused = 0
    foreach ($objTarget in $listTarget) {
        try {
            $hashtableArgument = @{ Name = $objTarget.Name; Version = $objTarget.Version; IsMachineTarget = $objTarget.IsMachineTarget }
            $objReturn = Invoke-CimMethod -Namespace 'root\ccm\dcm' -ClassName 'SMS_DesiredConfiguration' -MethodName 'TriggerEvaluation' -Arguments $hashtableArgument
            if ($null -ne $objReturn -and $null -ne $objReturn.PSObject.Properties['ReturnValue'] -and [int64]$objReturn.ReturnValue -ne 0) {
                $intRefused++
                $listStep.Add(('{0}: the client refused the evaluation (return value {1}).' -f $objTarget.DisplayName, $objReturn.ReturnValue))
                continue
            }
            $objTarget.Started = $true
            $listStep.Add(('{0}, version {1}: evaluation started.' -f $objTarget.DisplayName, $objTarget.Version))
        } catch {
            $intRefused++
            $listStep.Add(('{0}: the evaluation did not start.' -f $objTarget.DisplayName))
            $listDetail.Add(('TriggerEvaluation {0}: {1}' -f $objTarget.Name, $_.Exception.Message))
        }
    }
    $arrStarted = @($listTarget | Where-Object { $_.Started })
    if ($arrStarted.Count -eq 0) {
        return (& $scriptBlockEnd $false 'No evaluation started. The action log has the reason.')
    }
    if ($TimeoutSecond -le 0) {
        return (& $scriptBlockEnd ($intRefused + $intMissing -eq 0) ('Started {0} evaluation(s). The result was not waited for.' -f $arrStarted.Count))
    }

    # Status 0 is Idle and 4 is Failure. An evaluation ended when the status is one of
    # them and either the evaluation time moved or the client was busy before. A client
    # can also answer with its earlier result and no change: after 15 polls the state
    # that shows then is the result. An old status 4 is so not read as a new failure.
    $objWatch = [System.Diagnostics.Stopwatch]::StartNew()
    $listResult = New-Object -TypeName 'System.Collections.Generic.List[object]'
    $intPoll = 0
    while ($true) {
        Start-Sleep -Seconds 2
        $intPoll++
        try {
            $arrNow = @(& $scriptBlockRead)
        } catch {
            $listDetail.Add(('Baseline read during the wait: {0}' -f $_.Exception.Message))
            $arrNow = @()
        }
        foreach ($objTarget in @($arrStarted | Where-Object { -not $_.Done })) {
            $objNow = @($arrNow | Where-Object { [string]$_.Name -eq $objTarget.Name -and [string]$_.Version -eq $objTarget.Version -and [bool]$_.IsMachineTarget -eq $objTarget.IsMachineTarget }) | Select-Object -First 1
            if ($null -eq $objNow) {
                continue
            }
            $intStatus = [int]$objNow.Status
            if ($intStatus -ne 0 -and $intStatus -ne 4) {
                $objTarget.Busy = $true
                continue
            }
            if ($objTarget.Busy -or $objNow.LastEvalTime -ne $objTarget.BeforeTime -or $intPoll -ge 15) {
                $objTarget.Done = $true
                $listResult.Add([pscustomobject]@{ Failed = ($intStatus -eq 4); Code = $objNow.LastComplianceStatus })
                $listStep.Add(('{0}: compliance before {1}, after {2}.' -f $objTarget.DisplayName, (& $scriptBlockText $objTarget.Before), (& $scriptBlockText $objNow.LastComplianceStatus)))
                if ($intStatus -eq 4) {
                    $listStep.Add(('{0}: the client reports a failed evaluation.' -f $objTarget.DisplayName))
                }
            }
        }
        if (@($arrStarted | Where-Object { -not $_.Done }).Count -eq 0 -or $objWatch.Elapsed.TotalSeconds -ge $TimeoutSecond) {
            break
        }
    }
    $arrOpen = @($arrStarted | Where-Object { -not $_.Done })
    foreach ($objTarget in $arrOpen) {
        $listStep.Add(('{0}: no result after {1} seconds. The client can still be at work.' -f $objTarget.DisplayName, $TimeoutSecond))
    }
    $intCompliant = @($listResult | Where-Object { -not $_.Failed -and $null -ne $_.Code -and [int]$_.Code -eq 1 }).Count
    $intNonCompliant = @($listResult | Where-Object { -not $_.Failed -and $null -ne $_.Code -and [int]$_.Code -eq 0 }).Count
    $intFailed = @($listResult | Where-Object { $_.Failed }).Count
    $boolSucceeded = ($intRefused + $intMissing + $intFailed + $arrOpen.Count) -eq 0
    $strSummary = 'Evaluated {0} of {1} baseline(s): {2} compliant, {3} non-compliant. The client can give the same result again for 15 minutes.' -f $listResult.Count, $listTarget.Count, $intCompliant, $intNonCompliant
    & $scriptBlockEnd $boolSucceeded $strSummary
}

#endregion Remote script blocks

#region Public functions

function Get-DeviceInspectorBaselineList {
    # .SYNOPSIS
    # Reads the compliance baselines of the client on one device.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM and reads root\ccm\dcm:SMS_DesiredConfiguration.
    # It changes nothing. Each row holds the report of the last evaluation as the
    # client stores it (property Report). Pass it to
    # ConvertFrom-DeviceInspectorComplianceReport for the configuration items.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # $objList = Get-DeviceInspectorBaselineList -ComputerName 'WS01'
    #
    # # $objList.Summary = '3 baselines: 2 compliant, 1 non-compliant, 0 other.'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: ComputerName, Read, Summary, Baselines, Total,
    # Compliant, NonCompliant, Other, ProblemDetail. A row of Baselines has: Name,
    # DisplayName, Version, IsMachineTarget, ComplianceCode, Compliance, StatusCode,
    # Status, LastEvaluation (ISO 8601, UTC, empty when never evaluated), Report.
    #
    # .NOTES
    # Non-throwing contract: a failure gives Read $false and a Summary without
    # exception text. The text goes to ProblemDetail.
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
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $scriptBlockResult = {
            param([bool]$boolRead, [string]$strSummary, [object[]]$arrBaseline, [string[]]$arrDetail)
            $intCompliant = @($arrBaseline | Where-Object { $_.Compliance -eq 'Compliant' }).Count
            $intNonCompliant = @($arrBaseline | Where-Object { $_.Compliance -eq 'Non-compliant' }).Count
            [pscustomobject]@{
                ComputerName  = $ComputerName
                Read          = $boolRead
                Summary       = $strSummary
                Baselines     = @($arrBaseline)
                Total         = @($arrBaseline).Count
                Compliant     = $intCompliant
                NonCompliant  = $intNonCompliant
                Other         = @($arrBaseline).Count - $intCompliant - $intNonCompliant
                ProblemDetail = @($arrDetail)
            }
        }
        $hashtableArgument = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockBaselineRead; ErrorAction = 'Stop' }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        try {
            $objRaw = @(Invoke-InspectorRemoteCommand -Argument $hashtableArgument) | Select-Object -Last 1
        } catch {
            return (& $scriptBlockResult $false ('{0} did not answer. The baselines were not read.' -f $ComputerName) @() @([string]$_.Exception.Message))
        }
        if ($null -eq $objRaw -or -not $objRaw.Read) {
            $arrDetail = @()
            if ($null -ne $objRaw) {
                $arrDetail = @([string]$objRaw.Detail)
            }
            return (& $scriptBlockResult $false ('The compliance baselines of {0} cannot be read. The client may be missing or stopped.' -f $ComputerName) @() $arrDetail)
        }
        $arrComplianceName = @('Non-compliant', 'Compliant', 'Not applicable', 'Unknown', 'Error', 'Not evaluated')
        $arrStatusName = @('Idle', 'Evaluation started', 'Downloading documents', 'In progress', 'Failure', 'Reporting')
        $scriptBlockName = {
            param($objValue, [string[]]$arrName)
            if ($null -eq $objValue) {
                return ''
            }
            if ([int]$objValue -ge 0 -and [int]$objValue -lt $arrName.Count) {
                return $arrName[[int]$objValue]
            }
            return [string]$objValue
        }
        $arrRow = @(foreach ($objItem in @($objRaw.Baselines)) {
                [pscustomobject]@{
                    Name            = [string]$objItem.Name
                    DisplayName     = [string]$objItem.DisplayName
                    Version         = [string]$objItem.Version
                    IsMachineTarget = [bool]$objItem.IsMachineTarget
                    ComplianceCode  = $objItem.ComplianceCode
                    Compliance      = [string](& $scriptBlockName $objItem.ComplianceCode $arrComplianceName)
                    StatusCode      = $objItem.StatusCode
                    Status          = [string](& $scriptBlockName $objItem.StatusCode $arrStatusName)
                    LastEvaluation  = [string]$objItem.LastEvaluation
                    Report          = [string]$objItem.Report
                }
            })
        $arrRow = @($arrRow | Sort-Object -Property DisplayName, Version)
        $objResult = & $scriptBlockResult $true '' $arrRow @()
        if ($objResult.Total -eq 0) {
            $objResult.Summary = 'The client has no compliance baselines.'
        } else {
            $objResult.Summary = '{0} baseline(s): {1} compliant, {2} non-compliant, {3} other.' -f $objResult.Total, $objResult.Compliant, $objResult.NonCompliant, $objResult.Other
        }
        $objResult
    }
}

function Select-DeviceInspectorBaseline {
    # .SYNOPSIS
    # Filters baseline rows by a text in the display name or the name.
    #
    # .PARAMETER Baseline
    # The rows of Get-DeviceInspectorBaselineList.
    #
    # .PARAMETER Filter
    # The text. It is compared without case and has no wildcards. Empty keeps all rows.
    #
    # .EXAMPLE
    # Select-DeviceInspectorBaseline -Baseline $objList.Baselines -Filter 'smb'
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] The matching rows.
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
        [object[]]$Baseline,

        [Parameter(Mandatory = $false)]
        [AllowEmptyString()]
        [string]$Filter = ''
    )

    process {
        $strFilter = $Filter.Trim()
        foreach ($objRow in $Baseline) {
            if ($strFilter.Length -eq 0 -or
                ([string]$objRow.DisplayName).IndexOf($strFilter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 -or
                ([string]$objRow.Name).IndexOf($strFilter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                $objRow
            }
        }
    }
}

function ConvertFrom-DeviceInspectorComplianceReport {
    # .SYNOPSIS
    # Turns the compliance report of one baseline into configuration item rows.
    #
    # .DESCRIPTION
    # The client stores the report of the last evaluation as XML. The function reads
    # the baseline line, one row for each configuration item (also the items of a
    # baseline inside the baseline), and the broken rules of each item with the value
    # that the device has. The XML is read with document type definitions refused.
    #
    # .PARAMETER Report
    # The Report property of a row of Get-DeviceInspectorBaselineList.
    #
    # .EXAMPLE
    # $objDetail = ConvertFrom-DeviceInspectorComplianceReport -Report $objList.Baselines[0].Report
    #
    # # $objDetail.Items[0].Violations lists the rules that the device breaks.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Properties: Read, Summary, Name, Version, Compliance,
    # Severity, Items. An item has: Name, Type, Version, Compliance, Applicability,
    # Severity, Detected ($null when the report does not say), Purpose, Depth,
    # Violations. A violation has: Rule, Setting, SettingType, Severity, Expected,
    # CurrentValue, Source, DiscoveryFailure.
    #
    # .NOTES
    # Non-throwing contract: an empty or damaged report gives Read $false.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Report
    )

    process {
        $scriptBlockEmpty = {
            param([string]$strSummary)
            [pscustomobject]@{ Read = $false; Summary = $strSummary; Name = ''; Version = ''; Compliance = ''; Severity = ''; Items = @() }
        }
        if ([string]::IsNullOrWhiteSpace($Report)) {
            return (& $scriptBlockEmpty 'The client has no report for this baseline. Evaluate it first.')
        }
        $objSettings = New-Object -TypeName 'System.Xml.XmlReaderSettings'
        $objSettings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $objSettings.XmlResolver = $null
        $objDocument = New-Object -TypeName 'System.Xml.XmlDocument'
        $objDocument.XmlResolver = $null
        try {
            $objReader = [System.Xml.XmlReader]::Create((New-Object -TypeName 'System.IO.StringReader' -ArgumentList $Report), $objSettings)
            try {
                $objDocument.Load($objReader)
            } finally {
                $objReader.Dispose()
            }
        } catch {
            return (& $scriptBlockEmpty 'The report of this baseline cannot be read.')
        }
        $objRoot = $objDocument.DocumentElement
        if ($objRoot.LocalName -ne 'ConfigurationItemReport') {
            return (& $scriptBlockEmpty 'The report of this baseline has an unknown form.')
        }

        $scriptBlockText = {
            param($objNode, [string]$strPath)
            $objFound = $objNode.SelectSingleNode($strPath)
            if ($null -eq $objFound) {
                return ''
            }
            return [string]$objFound.InnerText
        }
        $scriptBlockState = {
            param([string]$strState)
            if ($strState -eq 'NonCompliant') {
                return 'Non-compliant'
            }
            return $strState
        }
        $listItem = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $objStack = New-Object -TypeName 'System.Collections.Generic.Stack[object]'
        $arrChild = @($objRoot.SelectNodes('ReferencedConfigurationItems/ConfigurationItemReport'))
        for ($intIndex = $arrChild.Count - 1; $intIndex -ge 0; $intIndex--) {
            $objStack.Push(@($arrChild[$intIndex], 0))
        }
        while ($objStack.Count -gt 0) {
            $arrEntry = $objStack.Pop()
            $objNode = $arrEntry[0]
            $intDepth = [int]$arrEntry[1]
            $arrViolation = @(foreach ($objViolation in @($objNode.SelectNodes('ConstraintViolations/ConstraintViolation'))) {
                    $arrInstance = @($objViolation.SelectNodes('SettingInformation/InstanceData/Instance'))
                    if ($arrInstance.Count -eq 0) {
                        $arrInstance = @($null)
                    }
                    foreach ($objInstance in $arrInstance) {
                        $strExpected = ''
                        $strCurrent = ''
                        $strSource = ''
                        if ($null -ne $objInstance) {
                            $strExpected = $objInstance.GetAttribute('RuleExpression')
                            $strCurrent = $objInstance.GetAttribute('CurrentValue')
                            $strSource = $objInstance.GetAttribute('InstanceSource')
                        }
                        [pscustomobject]@{
                            Rule             = [string](& $scriptBlockText $objViolation 'RuleName')
                            Setting          = [string](& $scriptBlockText $objViolation 'SettingInformation/SettingName')
                            SettingType      = [string](& $scriptBlockText $objViolation 'SettingInformation/SettingType')
                            Severity         = $objViolation.GetAttribute('Severity')
                            Expected         = $strExpected
                            CurrentValue     = $strCurrent
                            Source           = $strSource
                            DiscoveryFailure = ($objViolation.GetAttribute('DiscoveryFailure') -eq 'True')
                        }
                    }
                })
            $objDetected = $null
            if ($objNode.HasAttribute('IsDetected')) {
                $objDetected = ($objNode.GetAttribute('IsDetected') -eq 'true')
            }
            $listItem.Add([pscustomobject]@{
                    Name          = [string](& $scriptBlockText $objNode 'CIProperties/Name')
                    Type          = $objNode.GetAttribute('Type')
                    Version       = $objNode.GetAttribute('Version')
                    Compliance    = [string](& $scriptBlockState $objNode.GetAttribute('CIComplianceState'))
                    # The attribute name is spelled this way by the client.
                    Applicability = $objNode.GetAttribute('CIApplicablityState')
                    Severity      = $objNode.GetAttribute('CISeverity')
                    Detected      = $objDetected
                    Purpose       = $objNode.GetAttribute('Policy')
                    Depth         = $intDepth
                    Violations    = @($arrViolation)
                })
            $arrChild = @($objNode.SelectNodes('ReferencedConfigurationItems/ConfigurationItemReport'))
            for ($intIndex = $arrChild.Count - 1; $intIndex -ge 0; $intIndex--) {
                $objStack.Push(@($arrChild[$intIndex], ($intDepth + 1)))
            }
        }
        $strCompliance = [string](& $scriptBlockState $objRoot.GetAttribute('CIComplianceState'))
        $intBroken = 0
        foreach ($objItem in $listItem) {
            $intBroken += @($objItem.Violations).Count
        }
        [pscustomobject]@{
            Read       = $true
            Summary    = '{0}: {1} configuration item(s), {2} broken rule(s).' -f $strCompliance, $listItem.Count, $intBroken
            Name       = [string](& $scriptBlockText $objRoot 'CIProperties/Name')
            Version    = $objRoot.GetAttribute('Version')
            Compliance = $strCompliance
            Severity   = $objRoot.GetAttribute('CISeverity')
            Items      = @($listItem.ToArray())
        }
    }
}

function ConvertTo-DeviceInspectorBaselineJson {
    # .SYNOPSIS
    # Formats one baseline row and its configuration items as JSON.
    #
    # .DESCRIPTION
    # The JSON holds the fields of the row, without the raw XML report, and the items
    # that ConvertFrom-DeviceInspectorComplianceReport reads from that report.
    #
    # .PARAMETER Baseline
    # One row of Get-DeviceInspectorBaselineList.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorBaselineJson -Baseline $objList.Baselines[0]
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
        [pscustomobject]$Baseline
    )

    process {
        $objDetail = ConvertFrom-DeviceInspectorComplianceReport -Report ([string]$Baseline.Report)
        $hashtableRow = [ordered]@{}
        foreach ($objProperty in $Baseline.PSObject.Properties) {
            if ($objProperty.Name -ne 'Report') {
                $hashtableRow[$objProperty.Name] = $objProperty.Value
            }
        }
        $hashtableRow['Items'] = @($objDetail.Items)
        ConvertTo-Json -InputObject $hashtableRow -Depth 6
    }
}

function Invoke-DeviceInspectorBaselineEvaluation {
    # .SYNOPSIS
    # Evaluates one or more compliance baselines on a device and waits for the result.
    #
    # .DESCRIPTION
    # Runs on the device over WinRM and calls SMS_DesiredConfiguration.TriggerEvaluation
    # for each given instance, which the Name, Version and IsMachineTarget identify. It
    # does not set IsEnforced. An evaluation that starts this way can leave the
    # remediation script of a deployment unrun, also when remediation is on. Treat
    # the call as a change all the same: the client decides what it runs. The function then
    # reads the baselines until each one is idle again, or until the time is over.
    # With DryRun it lists the baselines that it would evaluate and changes nothing.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Baseline
    # One or more baseline rows. Each row gives Name (not the display name), Version and IsMachineTarget.
    #
    # .PARAMETER TimeoutSecond
    # How long to wait for the result. 0 starts the evaluation and does not wait.
    #
    # .PARAMETER DryRun
    # Read and list only.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # Invoke-DeviceInspectorBaselineEvaluation -ComputerName 'WS01' -Baseline $objRow -DryRun
    #
    # # Lists the baseline and its compliance. Nothing changes.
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
        [ValidateNotNullOrEmpty()]
        [psobject[]]$Baseline,

        [Parameter(Mandatory = $false)]
        [ValidateRange(0, 900)]
        [int]$TimeoutSecond = 180,

        [Parameter(Mandatory = $false)]
        [switch]$DryRun,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.PSCredential]$Credential
    )

    process {
        $hashtableAction = @{
            Action       = 'Evaluate compliance baseline'
            ComputerName = $ComputerName
            ScriptBlock  = $script:scriptBlockBaselineEvaluation
            ArgumentList = [object[]]::new(2)
            DryRun       = $DryRun
        }
        # Set by index, so the baseline list stays one argument.
        $hashtableAction['ArgumentList'][0] = [object[]]@($Baseline | ForEach-Object { @{ Name = [string]$_.Name; Version = [string]$_.Version; IsMachineTarget = [bool]$_.IsMachineTarget } })
        $hashtableAction['ArgumentList'][1] = $TimeoutSecond
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableAction['Credential'] = $Credential
        }
        Invoke-ActionOnDevice @hashtableAction
    }
}

#endregion Public functions
