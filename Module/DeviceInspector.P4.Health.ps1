Set-StrictMode -Version Latest

# Client health of one device: the report of the client health evaluation (CcmEval) and the
# installed client components. The file is dot-sourced in the module scope, after
# DeviceInspectorActions.ps1, because the reads use Invoke-ActionDeviceScript.
#
# Everything here reads only (Tests\P4.Health.Tests.ps1 holds the guard). Nothing runs
# CcmEval: an evaluation can repair the client, and repairs belong to Client Health.
#
# The report has no page on Microsoft Learn. Its form comes from CcmEval.xsd and from
# CcmEvalReport.xml on a lab client. The result texts come from the same report and from
# CcmEval.exe. A text that is not in the list below is Unknown.
# https://learn.microsoft.com/intune/configmgr/core/clients/manage/client-health-checks

#region Remote script blocks

# Read only. Returns the raw report text, the CcmEval registry values, the installed
# components and their client settings. A part that cannot be read has its own error
# text, so one failure does not hide the other parts.
$script:scriptBlockHealthRead = {
    $ErrorActionPreference = 'Stop'
    $objCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
    $objResult = @{
        ClientFound = $null; AgentPath = ''; ReportPath = ''; ReportState = 'Unknown'; ReportText = ''
        NotifyOnly = ''; RegistryLastEvaluation = ''; EvaluationIntervalMinute = $null
        ComponentState = 'Unknown'; Component = @(); ConfigState = 'Unknown'; Config = @()
        DeviceUtcNow = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', $objCulture)
    }
    try {
        $objResult.ClientFound = ($null -ne (Get-CimInstance -ClassName 'Win32_Service' -Filter "Name='CcmExec'"))
    } catch {
        $listDetail.Add(('Service read: {0}' -f $_.Exception.Message))
    }
    $strPath = ''
    try {
        $objProperty = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\SMS\Client\Configuration\Client Properties' -ErrorAction SilentlyContinue
        if ($null -ne $objProperty -and $null -ne $objProperty.PSObject.Properties['Local SMS Path']) {
            $strPath = [string]$objProperty.'Local SMS Path'
        }
    } catch {
        $listDetail.Add(('Client path read: {0}' -f $_.Exception.Message))
    }
    if ([string]::IsNullOrWhiteSpace($strPath)) {
        $strPath = Join-Path -Path $env:windir -ChildPath 'CCM'
    }
    $objResult.AgentPath = $strPath.TrimEnd('\')
    $objResult.ReportPath = Join-Path -Path $objResult.AgentPath -ChildPath 'CcmEvalReport.xml'
    try {
        if (-not (Test-Path -LiteralPath $objResult.ReportPath -PathType Leaf)) {
            $objResult.ReportState = 'Missing'
        } elseif ((Get-Item -LiteralPath $objResult.ReportPath).Length -gt 4MB) {
            $objResult.ReportState = 'TooLarge'
        } else {
            $objResult.ReportText = [string](Get-Content -LiteralPath $objResult.ReportPath -Raw)
            $objResult.ReportState = 'Read'
        }
    } catch {
        $listDetail.Add(('Report read: {0}' -f $_.Exception.Message))
    }
    try {
        $objEval = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\CCM\CcmEval' -ErrorAction SilentlyContinue
        if ($null -ne $objEval) {
            if ($null -ne $objEval.PSObject.Properties['NotifyOnly']) { $objResult.NotifyOnly = [string]$objEval.NotifyOnly }
            if ($null -ne $objEval.PSObject.Properties['LastEvalTime']) { $objResult.RegistryLastEvaluation = [string]$objEval.LastEvalTime }
            if ($null -ne $objEval.PSObject.Properties['EvaluationInterval']) { $objResult.EvaluationIntervalMinute = $objEval.EvaluationInterval }
        }
    } catch {
        $listDetail.Add(('CcmEval registry read: {0}' -f $_.Exception.Message))
    }
    try {
        $objResult.Component = @(Get-CimInstance -Namespace 'root\ccm' -ClassName 'CCM_InstalledComponent' | ForEach-Object {
                [pscustomobject]@{ Name = [string]$_.Name; DisplayName = [string]$_.DisplayName; Version = [string]$_.Version }
            })
        $objResult.ComponentState = 'Read'
    } catch {
        $listDetail.Add(('Component read: {0}' -f $_.Exception.Message))
    }
    try {
        $objResult.Config = @(Get-CimInstance -Namespace 'root\ccm\Policy\Machine\ActualConfig' -ClassName 'CCM_ComponentClientConfig' | ForEach-Object {
                if (-not [string]::IsNullOrEmpty([string]$_.ComponentName)) {
                    [pscustomobject]@{ ComponentName = [string]$_.ComponentName; Enabled = $_.Enabled }
                }
            })
        $objResult.ConfigState = 'Read'
    } catch {
        $listDetail.Add(('Component setting read: {0}' -f $_.Exception.Message))
    }
    $objResult['Detail'] = @($listDetail)
    [pscustomobject]$objResult
}

#endregion Remote script blocks

#region Parsers

function ConvertTo-DeviceInspectorHealthStatus {
    # .SYNOPSIS
    # Turns the result text of one health check into a status name.
    #
    # .PARAMETER Text
    # The element text of a HealthCheck or Step element of the report.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorHealthStatus -Text 'Remediation Succeeded'
    #
    # # Returns Remediated.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] Passed, Remediated, Failed, RemediationFailed, NotApplicable, NotEvaluated
    # or Unknown.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    process {
        switch -Exact ($Text.Trim()) {
            'Passed' { return 'Passed' }
            'Remediation Succeeded' { return 'Remediated' }
            'Failed' { return 'Failed' }
            'Remediation Failed' { return 'RemediationFailed' }
            'Not Applicable' { return 'NotApplicable' }
            'Not Evaluated - Dependency Failed' { return 'NotEvaluated' }
        }
        'Unknown'
    }
}

function ConvertFrom-DeviceInspectorXmlText {
    # .SYNOPSIS
    # Loads XML text without a document type and without external references.
    #
    # .PARAMETER Text
    # The XML text.
    #
    # .EXAMPLE
    # $objDocument = ConvertFrom-DeviceInspectorXmlText -Text '<Steps/>'
    #
    # # $objDocument is an [xml] document.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [xml] The document. The function throws when the text is not XML.
    #
    # .NOTES
    # PRIVATE/INTERNAL HELPER. Not part of the public API surface. Parameters,
    # return shape, and positional contract may change without notice. The report
    # comes from the device, so the reader accepts no DTD and resolves nothing.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([xml])]
    param (
        [Parameter(Mandatory = $true)]
        [string]$Text
    )

    process {
        $objSetting = New-Object -TypeName 'System.Xml.XmlReaderSettings'
        $objSetting.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
        $objSetting.XmlResolver = $null
        $objReader = [System.Xml.XmlReader]::Create((New-Object -TypeName 'System.IO.StringReader' -ArgumentList $Text.TrimStart([char]0xFEFF)), $objSetting)
        try {
            $objDocument = New-Object -TypeName 'System.Xml.XmlDocument'
            $objDocument.XmlResolver = $null
            $objDocument.Load($objReader)
        } finally {
            $objReader.Dispose()
        }
        $PSCmdlet.WriteObject($objDocument, $false)
    }
}

function ConvertFrom-DeviceInspectorCcmEvalReport {
    # .SYNOPSIS
    # Parses the text of CcmEvalReport.xml.
    #
    # .DESCRIPTION
    # Gives the evaluation time, the summary text and one row for each health check. A
    # check has its ID, description, result text, status, result code, result type,
    # result detail and the steps of a remediation. The function reads no file.
    #
    # .PARAMETER Text
    # The content of the report.
    #
    # .EXAMPLE
    # $objReport = ConvertFrom-DeviceInspectorCcmEvalReport -Text (Get-Content -LiteralPath $strPath -Raw)
    #
    # # $objReport.Checks holds one row for each check.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Valid, Error, EvaluationTime (ISO 8601 UTC or empty), Version,
    # SummaryResult, Checks.
    #
    # .NOTES
    # Non-throwing contract: a text that is not a report gives Valid $false and Error.
    #
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    process {
        $scriptBlockFail = {
            param ([string]$strError)
            [pscustomobject]@{ Valid = $false; Error = $strError; EvaluationTime = ''; Version = ''; SummaryResult = ''; Checks = @() }
        }
        if ([string]::IsNullOrWhiteSpace($Text)) {
            return (& $scriptBlockFail 'The report is empty.')
        }
        try {
            $objDocument = ConvertFrom-DeviceInspectorXmlText -Text $Text
        } catch {
            return (& $scriptBlockFail 'The report is not valid XML.')
        }
        $objSummary = $objDocument.SelectSingleNode('/ClientHealthReport/Summary')
        if ($null -eq $objSummary) {
            return (& $scriptBlockFail 'The file is not a client health report.')
        }
        $strTime = ''
        $objTime = [System.DateTimeOffset]::MinValue
        $objStyle = [System.Globalization.DateTimeStyles]::AssumeUniversal
        if ([System.DateTimeOffset]::TryParse($objSummary.GetAttribute('EvaluationTime'), [System.Globalization.CultureInfo]::InvariantCulture, $objStyle, [ref]$objTime)) {
            $strTime = $objTime.UtcDateTime.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
        }
        $arrCheck = @(foreach ($objNode in @($objDocument.SelectNodes('/ClientHealthReport/HealthChecks/HealthCheck'))) {
                $arrStep = @()
                $strStep = $objNode.GetAttribute('StepDetail')
                if (-not [string]::IsNullOrWhiteSpace($strStep)) {
                    try {
                        $objStepDocument = ConvertFrom-DeviceInspectorXmlText -Text $strStep
                        $arrStep = @(foreach ($objStep in @($objStepDocument.SelectNodes('/Steps/Step'))) {
                                [pscustomobject]@{
                                    Result       = $objStep.InnerText.Trim()
                                    Status       = ConvertTo-DeviceInspectorHealthStatus -Text $objStep.InnerText
                                    ResultCode   = $objStep.GetAttribute('ResultCode')
                                    ResultType   = $objStep.GetAttribute('ResultType')
                                    ResultDetail = $objStep.GetAttribute('ResultDetail').Replace('#CCMEVALPARAMSEP#', ', ')
                                }
                            })
                    } catch {
                        Write-Debug -Message ('StepDetail is not XML: {0}' -f $_.Exception.Message)
                    }
                }
                [pscustomobject]@{
                    Id           = $objNode.GetAttribute('ID')
                    Description  = $objNode.GetAttribute('Description')
                    Result       = $objNode.InnerText.Trim()
                    Status       = ConvertTo-DeviceInspectorHealthStatus -Text $objNode.InnerText
                    ResultCode   = $objNode.GetAttribute('ResultCode')
                    ResultType   = $objNode.GetAttribute('ResultType')
                    ResultDetail = $objNode.GetAttribute('ResultDetail').Replace('#CCMEVALPARAMSEP#', ', ')
                    Steps        = $arrStep
                }
            })
        [pscustomobject]@{
            Valid          = $true
            Error          = ''
            EvaluationTime = $strTime
            Version        = $objSummary.GetAttribute('Version')
            SummaryResult  = $objSummary.InnerText.Trim()
            Checks         = $arrCheck
        }
    }
}

function ConvertTo-DeviceInspectorComponentRow {
    # .SYNOPSIS
    # Joins the installed components with their client settings.
    #
    # .DESCRIPTION
    # Enabled is $true or $false only when the client settings of the component agree on
    # one value. A component with no setting, or with different values, has $null.
    #
    # .PARAMETER Component
    # Objects with Name, DisplayName and Version.
    #
    # .PARAMETER Config
    # Objects with ComponentName and Enabled.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorComponentRow -Component $arrComponent -Config $arrConfig
    #
    # # One row for each component, sorted by display name.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] Name, DisplayName, Version, Enabled, EnabledText.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Component = @(),

        [Parameter(Mandatory = $false)]
        [AllowEmptyCollection()]
        [object[]]$Config = @()
    )

    process {
        foreach ($objComponent in @($Component | Sort-Object -Property DisplayName, Name)) {
            $arrValue = @($Config | Where-Object { $_.ComponentName -eq $objComponent.Name -and $null -ne $_.Enabled } | ForEach-Object { [bool]$_.Enabled } | Select-Object -Unique)
            $objEnabled = $null
            $strEnabled = 'Unknown'
            if ($arrValue.Count -eq 1) {
                $objEnabled = $arrValue[0]
                $strEnabled = 'No'
                if ($objEnabled) { $strEnabled = 'Yes' }
            }
            [pscustomobject]@{
                Name        = [string]$objComponent.Name
                DisplayName = [string]$objComponent.DisplayName
                Version     = [string]$objComponent.Version
                Enabled     = $objEnabled
                EnabledText = $strEnabled
            }
        }
    }
}

#endregion Parsers

#region Public functions

function Get-DeviceInspectorHealth {
    # .SYNOPSIS
    # Reads the client health report and the installed client components of a device.
    #
    # .DESCRIPTION
    # Read only. It reads the report that the last client health evaluation wrote. It
    # does not start an evaluation. The counts: PassCount is Passed, WarnCount is
    # Remediated (the check failed and was repaired), FailCount is Failed and
    # RemediationFailed, OtherCount is every other status.
    #
    # .PARAMETER ComputerName
    # The device name.
    #
    # .PARAMETER Credential
    # An optional credential for the WinRM connection.
    #
    # .EXAMPLE
    # (Get-DeviceInspectorHealth -ComputerName 'WS01').Checks
    #
    # # Lists the checks of the last evaluation.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [pscustomobject] ComputerName, ReadAt, Succeeded, Summary, ClientFound, AgentPath,
    # ReportPath, ReportFound, EvaluationTime, SummaryResult, PassCount, WarnCount,
    # FailCount, OtherCount, Checks, NotifyOnly, RegistryLastEvaluation,
    # EvaluationIntervalMinute, ComponentsRead, Components, LogName, Detail.
    # NotifyOnly $true means that the client does not repair what the evaluation finds.
    # LogName is the log file for Read-DeviceInspectorClientLog.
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
            Succeeded = $false; Summary = ''; ClientFound = $null; AgentPath = ''; ReportPath = ''; ReportFound = $false
            EvaluationTime = ''; SummaryResult = ''; PassCount = 0; WarnCount = 0; FailCount = 0; OtherCount = 0
            Checks = @(); NotifyOnly = $null; RegistryLastEvaluation = ''; EvaluationIntervalMinute = $null
            ComponentsRead = $false; Components = @(); LogName = 'CcmEval.log'; Detail = @()
        }
        $hashtableArgument = @{ ComputerName = $ComputerName; ScriptBlock = $script:scriptBlockHealthRead }
        if ($PSBoundParameters.ContainsKey('Credential')) {
            $hashtableArgument['Credential'] = $Credential
        }
        try {
            $objRaw = @(Invoke-ActionDeviceScript @hashtableArgument) | Select-Object -Last 1
        } catch {
            $objOutput.Summary = 'Cannot read the client health of {0}. The log file has the reason.' -f $ComputerName
            $objOutput.Detail = @([string]$_.Exception.Message)
            return $objOutput
        }
        if ($null -eq $objRaw -or $null -eq $objRaw.PSObject.Properties['ReportState']) {
            $objOutput.Summary = 'The device returned no result.'
            return $objOutput
        }
        $objOutput.ClientFound = $objRaw.ClientFound
        $objOutput.AgentPath = [string]$objRaw.AgentPath
        $objOutput.ReportPath = [string]$objRaw.ReportPath
        $objOutput.RegistryLastEvaluation = [string]$objRaw.RegistryLastEvaluation
        $objOutput.EvaluationIntervalMinute = $objRaw.EvaluationIntervalMinute
        if ([string]$objRaw.NotifyOnly -eq 'TRUE') { $objOutput.NotifyOnly = $true }
        if ([string]$objRaw.NotifyOnly -eq 'FALSE') { $objOutput.NotifyOnly = $false }
        $listDetail = New-Object -TypeName 'System.Collections.Generic.List[string]'
        foreach ($strDetail in @($objRaw.Detail)) {
            if ($strDetail) { $listDetail.Add([string]$strDetail) }
        }
        $objOutput.ComponentsRead = ([string]$objRaw.ComponentState -eq 'Read')
        $objOutput.Components = @(ConvertTo-DeviceInspectorComponentRow -Component @($objRaw.Component) -Config @($objRaw.Config))

        $strReport = ''
        switch ([string]$objRaw.ReportState) {
            'Read' {
                $objReport = ConvertFrom-DeviceInspectorCcmEvalReport -Text ([string]$objRaw.ReportText)
                if ($objReport.Valid) {
                    $objOutput.ReportFound = $true
                    $objOutput.EvaluationTime = $objReport.EvaluationTime
                    $objOutput.SummaryResult = $objReport.SummaryResult
                    $objOutput.Checks = @($objReport.Checks)
                    $objOutput.PassCount = @($objReport.Checks | Where-Object { $_.Status -eq 'Passed' }).Count
                    $objOutput.WarnCount = @($objReport.Checks | Where-Object { $_.Status -eq 'Remediated' }).Count
                    $objOutput.FailCount = @($objReport.Checks | Where-Object { $_.Status -in 'Failed', 'RemediationFailed' }).Count
                    $objOutput.OtherCount = @($objReport.Checks).Count - $objOutput.PassCount - $objOutput.WarnCount - $objOutput.FailCount
                    $objOutput.Succeeded = $true
                    $strReport = 'Checks: {0} passed, {1} remediated, {2} failed, {3} other.' -f $objOutput.PassCount, $objOutput.WarnCount, $objOutput.FailCount, $objOutput.OtherCount
                } else {
                    $strReport = $objReport.Error
                }
            }
            'Missing' {
                $objOutput.Succeeded = $true
                $strReport = 'The device has no client health report.'
            }
            'TooLarge' { $strReport = 'The client health report is too large to read.' }
            default { $strReport = 'The client health report cannot be read. The log file has the reason.' }
        }
        if ($objOutput.ClientFound -is [bool] -and -not $objOutput.ClientFound) {
            $strReport = 'The Configuration Manager client is not installed. {0}' -f $strReport
        }
        $objOutput.Summary = $strReport
        $objOutput.Detail = @($listDetail)
        $objOutput
    }
}

function ConvertTo-DeviceInspectorHealthJson {
    # .SYNOPSIS
    # Gives the JSON text of one check row or component row, for Copy row as JSON.
    #
    # .PARAMETER Row
    # A row of Checks or Components of Get-DeviceInspectorHealth, or a row of
    # Get-DeviceInspectorClientCheck.
    #
    # .EXAMPLE
    # ConvertTo-DeviceInspectorHealthJson -Row $objHealth.Checks[0]
    #
    # # Returns the JSON text of the first check.
    #
    # .INPUTS
    # None. You can't pipe objects to this function.
    #
    # .OUTPUTS
    # [string] JSON.
    #
    # .NOTES
    # Positional parameters: none.
    #
    # Version: 1.0.20261215.0
    [CmdletBinding(PositionalBinding = $false)]
    [OutputType([string])]
    param (
        [Parameter(Mandatory = $true)]
        [psobject]$Row
    )

    process {
        ConvertTo-Json -InputObject $Row -Depth 4
    }
}

#endregion Public functions
