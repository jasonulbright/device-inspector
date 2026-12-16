#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# Module\DeviceInspector.P4.Health.ps1: the client health report and the installed
# components. The test dot-sources the file into the module, so it works before and after
# the module file does the same. No test reaches a device: the remote call is mocked.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFeatureFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P4.Health.ps1'
    $objModule = Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force -PassThru
    . $objModule { . $args[0] } $script:strFeatureFile
    foreach ($strName in 'Get-DeviceInspectorHealth', 'ConvertFrom-DeviceInspectorCcmEvalReport', 'ConvertTo-DeviceInspectorHealthStatus', 'ConvertTo-DeviceInspectorComponentRow', 'ConvertTo-DeviceInspectorHealthJson') {
        $objCommand = & $objModule { Get-Command -Name $args[0] -CommandType Function } $strName
        Set-Item -Path ('function:script:{0}' -f $strName) -Value $objCommand.ScriptBlock
    }

    # The form of the report of a lab client, cut to four checks.
    $script:strReport = @'
<ClientHealthReport xmlns:ns="https://schemas.microsoft.com/SystemsManagementServer/2008/05/ClientHealth"><Summary EvaluationTime="2026-12-16T02:22:22Z" Version="1.2">Remediation Succeeded</Summary><HealthChecks><HealthCheck ID="A" Description="Check A" ResultCode="0" ResultType="0" ResultDetail="" StepDetail="">Passed</HealthCheck><HealthCheck ID="B" Description="Check B" ResultCode="0" ResultType="0" ResultDetail="" StepDetail="&lt;Steps&gt;&lt;Step ResultCode=&quot;702&quot; ResultType=&quot;202&quot; ResultDetail=&quot;CcmExec#CCMEVALPARAMSEP#ActiveNoPending&quot;&gt;Failed&lt;/Step&gt;&lt;Step ResultCode=&quot;0&quot; ResultType=&quot;0&quot; ResultDetail=&quot;&quot;&gt;Remediation Succeeded&lt;/Step&gt;&lt;/Steps&gt;">Remediation Succeeded</HealthCheck><HealthCheck ID="C" Description="Check C" ResultCode="0" ResultType="0" ResultDetail="" StepDetail="">Not Applicable</HealthCheck><HealthCheck ID="D" Description="Check D" ResultCode="5" ResultType="2" ResultDetail="x" StepDetail="not xml">Remediation Failed</HealthCheck></HealthChecks></ClientHealthReport>
'@

    function New-TestRaw {
        param([string]$ReportState = 'Read', [string]$ReportText = $script:strReport, $ClientFound = $true)
        [pscustomobject]@{
            ClientFound = $ClientFound; AgentPath = 'C:\Windows\CCM'; ReportPath = 'C:\Windows\CCM\CcmEvalReport.xml'
            ReportState = $ReportState; ReportText = $ReportText; NotifyOnly = 'FALSE'; RegistryLastEvaluation = '2026-12-16T02:22:21Z'
            EvaluationIntervalMinute = 1440; ComponentState = 'Read'
            Component = @([pscustomobject]@{ Name = 'SmsB'; DisplayName = 'B agent'; Version = '5.0' }, [pscustomobject]@{ Name = 'SmsA'; DisplayName = 'A agent'; Version = '5.0' })
            ConfigState = 'Read'; Config = @([pscustomobject]@{ ComponentName = 'SmsA'; Enabled = $false }); Detail = @()
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the health file' {
    BeforeAll {
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFeatureFile, [ref]$null, [ref]$arrError)
        $script:intParseError = @($arrError).Count
        $script:arrCommandName = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ })
        $script:strText = Get-Content -LiteralPath $script:strFeatureFile -Raw
    }

    It 'parses without an error' {
        $script:intParseError | Should -Be 0
    }

    It 'calls no command that changes a device' {
        $arrChange = @($script:arrCommandName | Where-Object { $_ -match '^(Set|New|Remove|Start|Stop|Restart|Invoke|Register|Unregister|Enable|Disable|Clear|Add|Rename|Move|Copy|Out)-' -and $_ -notin 'Set-StrictMode', 'New-Object', 'Invoke-ActionDeviceScript' })
        $arrChange | Should -BeNullOrEmpty
    }

    It 'does not name CcmEval.exe in a command' {
        $script:strText | Should -Not -Match '(?i)&\s*\S*ccmeval\.exe|Start-Process'
    }
}

Describe 'ConvertTo-DeviceInspectorHealthStatus' {
    It 'maps <Text> to <Status>' -ForEach @(
        @{ Text = 'Passed'; Status = 'Passed' }
        @{ Text = 'Remediation Succeeded'; Status = 'Remediated' }
        @{ Text = 'Failed'; Status = 'Failed' }
        @{ Text = 'Remediation Failed'; Status = 'RemediationFailed' }
        @{ Text = 'Not Applicable'; Status = 'NotApplicable' }
        @{ Text = 'Not Evaluated - Dependency Failed'; Status = 'NotEvaluated' }
        @{ Text = 'Something else'; Status = 'Unknown' }
        @{ Text = ''; Status = 'Unknown' }
    ) {
        ConvertTo-DeviceInspectorHealthStatus -Text $Text | Should -Be $Status
    }
}

Describe 'ConvertFrom-DeviceInspectorCcmEvalReport' {
    It 'reads the summary, the checks and the remediation steps' {
        $objReport = ConvertFrom-DeviceInspectorCcmEvalReport -Text $script:strReport
        $objReport.Valid | Should -BeTrue
        $objReport.EvaluationTime | Should -Be '2026-12-16T02:22:22Z'
        $objReport.SummaryResult | Should -Be 'Remediation Succeeded'
        @($objReport.Checks).Count | Should -Be 4
        @($objReport.Checks[0].Steps).Count | Should -Be 0
        @($objReport.Checks[1].Steps).Count | Should -Be 2
        $objReport.Checks[1].Steps[0].ResultDetail | Should -Be 'CcmExec, ActiveNoPending'
        $objReport.Checks[3].Status | Should -Be 'RemediationFailed'
        @($objReport.Checks[3].Steps).Count | Should -Be 0
    }

    It 'gives Valid false for <Name>' -ForEach @(
        @{ Name = 'an empty text'; Text = '' }
        @{ Name = 'a text that is not XML'; Text = 'abc <' }
        @{ Name = 'another XML document'; Text = '<a/>' }
        @{ Name = 'a document type'; Text = '<!DOCTYPE ClientHealthReport [<!ENTITY x "y">]><ClientHealthReport><Summary>&x;</Summary></ClientHealthReport>' }
    ) {
        $objReport = ConvertFrom-DeviceInspectorCcmEvalReport -Text $Text
        $objReport.Valid | Should -BeFalse
        $objReport.Error | Should -Not -BeNullOrEmpty
    }
}

Describe 'ConvertTo-DeviceInspectorComponentRow' {
    It 'sorts, and gives the enabled state only when the settings agree' {
        $arrComponent = @('C', 'A', 'B', 'D' | ForEach-Object { [pscustomobject]@{ Name = $_; DisplayName = $_; Version = '1' } })
        $arrConfig = @(
            [pscustomobject]@{ ComponentName = 'A'; Enabled = $true }
            [pscustomobject]@{ ComponentName = 'A'; Enabled = $null }
            [pscustomobject]@{ ComponentName = 'B'; Enabled = $false }
            [pscustomobject]@{ ComponentName = 'C'; Enabled = $true }
            [pscustomobject]@{ ComponentName = 'C'; Enabled = $false }
        )
        $arrRow = @(ConvertTo-DeviceInspectorComponentRow -Component $arrComponent -Config $arrConfig)
        $arrRow.Name | Should -Be @('A', 'B', 'C', 'D')
        $arrRow.EnabledText | Should -Be @('Yes', 'No', 'Unknown', 'Unknown')
    }

    It 'gives no row for no component' {
        @(ConvertTo-DeviceInspectorComponentRow).Count | Should -Be 0
    }
}

Describe 'Get-DeviceInspectorHealth' {
    It 'gives the counts, the checks and the components' {
        Mock -ModuleName DeviceInspectorCommon -CommandName Invoke-ActionDeviceScript -MockWith { New-TestRaw }
        $objHealth = Get-DeviceInspectorHealth -ComputerName 'WS01'
        $objHealth.Succeeded | Should -BeTrue
        $objHealth.PassCount | Should -Be 1
        $objHealth.WarnCount | Should -Be 1
        $objHealth.FailCount | Should -Be 1
        $objHealth.OtherCount | Should -Be 1
        $objHealth.NotifyOnly | Should -BeFalse
        $objHealth.LogName | Should -Be 'CcmEval.log'
        $objHealth.Components[0].DisplayName | Should -Be 'A agent'
        $objHealth.Components[0].EnabledText | Should -Be 'No'
    }

    It 'succeeds with no report and says so' {
        Mock -ModuleName DeviceInspectorCommon -CommandName Invoke-ActionDeviceScript -MockWith { New-TestRaw -ReportState 'Missing' -ReportText '' -ClientFound $false }
        $objHealth = Get-DeviceInspectorHealth -ComputerName 'WS01'
        $objHealth.Succeeded | Should -BeTrue
        $objHealth.ReportFound | Should -BeFalse
        $objHealth.Summary | Should -Match 'not installed'
        $objHealth.Summary | Should -Match 'no client health report'
    }

    It 'fails for a report that cannot be used (<State>)' -ForEach @(
        @{ State = 'Read' }
        @{ State = 'TooLarge' }
        @{ State = 'Unknown' }
    ) {
        Mock -ModuleName DeviceInspectorCommon -CommandName Invoke-ActionDeviceScript -MockWith { New-TestRaw -ReportState $State -ReportText 'bad' }
        (Get-DeviceInspectorHealth -ComputerName 'WS01').Succeeded | Should -BeFalse
    }

    It 'gives a result and no exception when the connection fails' {
        Mock -ModuleName DeviceInspectorCommon -CommandName Invoke-ActionDeviceScript -MockWith { throw 'no route' }
        $objHealth = Get-DeviceInspectorHealth -ComputerName 'WS01'
        $objHealth.Succeeded | Should -BeFalse
        $objHealth.Summary | Should -Not -Match 'no route'
        $objHealth.Detail | Should -Be @('no route')
    }

    It 'refuses the device name <Name>' -ForEach @(
        @{ Name = 'a;b' }
        @{ Name = 'a b' }
        @{ Name = '.hidden' }
    ) {
        { Get-DeviceInspectorHealth -ComputerName $Name } | Should -Throw
    }
}

Describe 'ConvertTo-DeviceInspectorHealthJson' {
    It 'gives the row with its steps' {
        $objReport = ConvertFrom-DeviceInspectorCcmEvalReport -Text $script:strReport
        $objRow = ConvertTo-DeviceInspectorHealthJson -Row $objReport.Checks[1] | ConvertFrom-Json
        $objRow.Id | Should -Be 'B'
        @($objRow.Steps).Count | Should -Be 2
    }
}
