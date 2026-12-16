#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# Module\DeviceInspector.P7.Compliance.ps1: the compliance baselines.
# No test reaches a device: the remote calls are mocked.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFeatureFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P7.Compliance.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    # The form of a report that a client gives, cut to the parts
    # that the parser reads.
    $script:strReport = @'
<ConfigurationItemReport Version="2" Type="Baseline" CIComplianceState="NonCompliant" CISeverity="Warning">
  <CIProperties><Name>Baseline A</Name><Description/></CIProperties>
  <ConstraintViolations Count="0"/>
  <ReferencedConfigurationItems>
    <ConfigurationItemReport Version="3" Type="OperatingSystem" CIComplianceState="NonCompliant" CIApplicablityState="Applicable" CISeverity="Warning" IsDetected="true" Policy="Required">
      <CIProperties><Name>Item A</Name></CIProperties>
      <ConstraintViolations Count="1">
        <ConstraintViolation Severity="Warning" DiscoveryFailure="True">
          <RuleName>Value is Set</RuleName>
          <SettingInformation>
            <InstanceData><Instance RuleExpression="Equals Set" InstanceSource="" CurrentValue="NULL"/></InstanceData>
            <SettingName>Setting A</SettingName><SettingType>Script</SettingType>
          </SettingInformation>
        </ConstraintViolation>
      </ConstraintViolations>
      <ReferencedConfigurationItems/>
    </ConfigurationItemReport>
    <ConfigurationItemReport Version="1" Type="Baseline" CIComplianceState="Compliant">
      <CIProperties><Name>Inner baseline</Name></CIProperties>
      <ReferencedConfigurationItems>
        <ConfigurationItemReport Version="1" Type="OperatingSystem" CIComplianceState="Compliant">
          <CIProperties><Name>Inner item</Name></CIProperties>
        </ConfigurationItemReport>
      </ReferencedConfigurationItems>
    </ConfigurationItemReport>
  </ReferencedConfigurationItems>
</ConfigurationItemReport>
'@
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the compliance file' {
    BeforeAll {
        $arrError = $null
        $script:objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFeatureFile, [ref]$null, [ref]$arrError)
        $script:intParseError = @($arrError).Count
        $script:objChangeBlock = $script:objAst.Find({ param($objNode)
                $objNode -is [System.Management.Automation.Language.AssignmentStatementAst] -and $objNode.Left.Extent.Text -eq '$script:scriptBlockBaselineEvaluation' }, $true)
        $script:arrCommand = @($script:objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true))
    }

    It 'parses without an error' {
        $script:intParseError | Should -Be 0
        $script:objChangeBlock | Should -Not -BeNullOrEmpty
    }

    It 'calls Invoke-CimMethod only in the evaluation block, one time, for TriggerEvaluation' {
        $arrCall = @($script:arrCommand | Where-Object { $_.GetCommandName() -eq 'Invoke-CimMethod' })
        $arrCall.Count | Should -Be 1
        $arrCall[0].Extent.StartOffset | Should -BeGreaterThan $script:objChangeBlock.Extent.StartOffset
        $arrCall[0].Extent.EndOffset | Should -BeLessThan $script:objChangeBlock.Extent.EndOffset
        $arrCall[0].Extent.Text | Should -Match "-MethodName 'TriggerEvaluation'"
    }

    It 'calls no other command that changes state' {
        $arrForbidden = @(
            'Set-CimInstance', 'New-CimInstance', 'Remove-CimInstance', 'Invoke-WmiMethod', 'Set-WmiInstance', 'Remove-WmiObject',
            'Set-ItemProperty', 'New-ItemProperty', 'Remove-ItemProperty', 'Remove-Item', 'New-Item', 'Set-Item',
            'Set-Content', 'Add-Content', 'Out-File', 'Copy-Item', 'Move-Item', 'Set-Service', 'Start-Service',
            'Stop-Service', 'Restart-Service', 'Start-Process', 'Stop-Process', 'Restart-Computer', 'Stop-Computer'
        )
        @($script:arrCommand | ForEach-Object { $_.GetCommandName() } | Where-Object { $arrForbidden -contains $_ }) | Should -BeNullOrEmpty
        (Get-Content -LiteralPath $script:strFeatureFile -Raw) | Should -Not -Match '(?i)New-Object\s+-ComObject|\[wmi(class)?\]'
    }
}

Describe 'Get-DeviceInspectorBaselineList' {
    It 'names the states, sorts the rows and counts them' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command {
            [pscustomobject]@{ Read = $true; Detail = ''; Baselines = @(
                    [pscustomobject]@{ Name = 'S/B2'; DisplayName = 'Zeta'; Version = '2'; IsMachineTarget = $true; ComplianceCode = [uint32]0; StatusCode = [uint32]0; LastEvaluation = '2026-01-02T03:04:05Z'; Report = '<a/>' }
                    [pscustomobject]@{ Name = 'S/B1'; DisplayName = 'Alpha'; Version = '1'; IsMachineTarget = $true; ComplianceCode = [uint32]1; StatusCode = [uint32]3; LastEvaluation = ''; Report = '' }
                    [pscustomobject]@{ Name = 'S/B3'; DisplayName = 'Mid'; Version = '1'; IsMachineTarget = $false; ComplianceCode = [uint32]3; StatusCode = $null; LastEvaluation = ''; Report = '' }
                ) }
        }
        $objList = Get-DeviceInspectorBaselineList -ComputerName 'WS01'
        $objList.Read | Should -BeTrue
        @($objList.Baselines.DisplayName) | Should -Be @('Alpha', 'Mid', 'Zeta')
        @($objList.Baselines.Compliance) | Should -Be @('Compliant', 'Unknown', 'Non-compliant')
        @($objList.Baselines.Status) | Should -Be @('In progress', '', 'Idle')
        $objList.Total | Should -Be 3
        $objList.Compliant | Should -Be 1
        $objList.NonCompliant | Should -Be 1
        $objList.Other | Should -Be 1
        $objList.Summary | Should -Be '3 baseline(s): 1 compliant, 1 non-compliant, 1 other.'
    }

    It 'says that there is no baseline' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { [pscustomobject]@{ Read = $true; Detail = ''; Baselines = @() } }
        $objList = Get-DeviceInspectorBaselineList -ComputerName 'WS01'
        $objList.Total | Should -Be 0
        $objList.Summary | Should -Be 'The client has no compliance baselines.'
    }

    It 'keeps exception text out of the summary when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { throw 'WinRM cannot complete the operation.' }
        $objList = Get-DeviceInspectorBaselineList -ComputerName 'WS01'
        $objList.Read | Should -BeFalse
        $objList.Summary | Should -Be 'WS01 did not answer. The baselines were not read.'
        @($objList.ProblemDetail) | Should -Be @('WinRM cannot complete the operation.')
    }

    It 'reports a client that cannot be read' {
        Mock -ModuleName DeviceInspectorCommon Invoke-Command { [pscustomobject]@{ Read = $false; Baselines = @(); Detail = 'Invalid namespace' } }
        $objList = Get-DeviceInspectorBaselineList -ComputerName 'WS01'
        $objList.Read | Should -BeFalse
        @($objList.ProblemDetail) | Should -Be @('Invalid namespace')
    }
}

Describe 'Select-DeviceInspectorBaseline' {
    It 'filters "<Filter>" to <Count> row(s)' -ForEach @(
        @{ Filter = ''; Count = 2 }
        @{ Filter = 'smb'; Count = 1 }
        @{ Filter = 'baseline_2'; Count = 1 }
        @{ Filter = '*'; Count = 0 }
    ) {
        $arrRow = @(
            [pscustomobject]@{ DisplayName = 'SMB signing'; Name = 'S/Baseline_1' }
            [pscustomobject]@{ DisplayName = 'Firewall'; Name = 'S/Baseline_2' }
        )
        @(Select-DeviceInspectorBaseline -Baseline $arrRow -Filter $Filter).Count | Should -Be $Count
    }
}

Describe 'ConvertFrom-DeviceInspectorComplianceReport' {
    It 'lists the items, the inner baseline items and the broken rule' {
        $objDetail = ConvertFrom-DeviceInspectorComplianceReport -Report $script:strReport
        $objDetail.Read | Should -BeTrue
        $objDetail.Name | Should -Be 'Baseline A'
        $objDetail.Compliance | Should -Be 'Non-compliant'
        @($objDetail.Items.Name) | Should -Be @('Item A', 'Inner baseline', 'Inner item')
        @($objDetail.Items.Depth) | Should -Be @(0, 0, 1)
        $objDetail.Items[0].Detected | Should -BeTrue
        $objDetail.Items[1].Detected | Should -BeNullOrEmpty
        $objDetail.Items[0].Purpose | Should -Be 'Required'
        $objDetail.Items[0].Applicability | Should -Be 'Applicable'
        $objViolation = @($objDetail.Items[0].Violations)
        $objViolation.Count | Should -Be 1
        $objViolation[0].Rule | Should -Be 'Value is Set'
        $objViolation[0].Setting | Should -Be 'Setting A'
        $objViolation[0].Expected | Should -Be 'Equals Set'
        $objViolation[0].CurrentValue | Should -Be 'NULL'
        $objViolation[0].DiscoveryFailure | Should -BeTrue
        $objDetail.Summary | Should -Be 'Non-compliant: 3 configuration item(s), 1 broken rule(s).'
    }

    It 'gives Read false for <Case>' -ForEach @(
        @{ Case = 'no report'; Report = '' }
        @{ Case = 'damaged XML'; Report = '<ConfigurationItemReport>' }
        @{ Case = 'another root'; Report = '<a/>' }
        @{ Case = 'a document type definition'; Report = '<!DOCTYPE a [<!ENTITY b "c">]><ConfigurationItemReport>&b;</ConfigurationItemReport>' }
    ) {
        (ConvertFrom-DeviceInspectorComplianceReport -Report $Report).Read | Should -BeFalse
    }
}

Describe 'ConvertTo-DeviceInspectorBaselineJson' {
    It 'holds the row and the items, without the raw report' {
        $objRow = [pscustomobject]@{ DisplayName = 'Baseline A'; Compliance = 'Non-compliant'; Report = $script:strReport }
        $objJson = ConvertTo-DeviceInspectorBaselineJson -Baseline $objRow | ConvertFrom-Json
        $objJson.DisplayName | Should -Be 'Baseline A'
        $objJson.PSObject.Properties['Report'] | Should -BeNullOrEmpty
        @($objJson.Items).Count | Should -Be 3
        $objJson.Items[0].Violations[0].CurrentValue | Should -Be 'NULL'
    }
}

Describe 'Invoke-DeviceInspectorBaselineEvaluation' {
    It 'passes DryRun, the baseline list and the time as three arguments' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('one') } }
        $objResult = Invoke-DeviceInspectorBaselineEvaluation -ComputerName 'WS01' -Baseline @{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }, @{ Name = 'S/B2'; Version = '1'; IsMachineTarget = $false } -TimeoutSecond 5 -DryRun
        $objResult.Action | Should -Be 'Evaluate compliance baseline'
        $objResult.Mode | Should -Be 'DRY RUN'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter {
            $ArgumentList.Count -eq 3 -and $ArgumentList[0] -eq $true -and @($ArgumentList[1]).Count -eq 2 -and $ArgumentList[2] -eq 5
        }
    }

    It 'returns a failed result when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'no route' }
        $objResult = Invoke-DeviceInspectorBaselineEvaluation -ComputerName 'WS01' -Baseline @{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Not -Match 'no route'
        @($objResult.Detail) | Should -Be @('no route')
    }
}

Describe 'The evaluation block on the device' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:intReadCount = 0
            Mock Start-Sleep { }
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = [uint32]0; JobId = 'x' } }
            # The first read is the state before. Later reads show a new evaluation.
            Mock Get-CimInstance {
                $script:intReadCount++
                $intCode = 0
                $objTime = [datetime]'2026-01-01'
                if ($script:intReadCount -gt 1) {
                    $intCode = 1
                    $objTime = [datetime]'2026-01-02'
                }
                [pscustomobject]@{ Name = 'S/B1'; DisplayName = 'Baseline A'; Version = '2'; IsMachineTarget = $true; LastComplianceStatus = $intCode; Status = 0; LastEvalTime = $objTime }
            }
        }
    }

    It 'changes nothing in a dry run' {
        InModuleScope DeviceInspectorCommon {
            $objResult = & $script:scriptBlockBaselineEvaluation $true @(@{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }) 30
            $objResult.Succeeded | Should -BeTrue
            $objResult.Steps | Should -Be @('Dry run: would evaluate Baseline A, version 2, compliance now Non-compliant.')
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'triggers the baseline and follows it to the result' {
        InModuleScope DeviceInspectorCommon {
            $objResult = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }) 30
            $objResult.Succeeded | Should -BeTrue
            $objResult.Summary | Should -Be 'Evaluated 1 of 1 baseline(s): 1 compliant, 0 non-compliant. The client can give the same result again for 15 minutes.'
            $objResult.Steps | Should -Contain 'Baseline A: compliance before Non-compliant, after Compliant.'
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter {
                $MethodName -eq 'TriggerEvaluation' -and $Arguments.Name -eq 'S/B1' -and $Arguments.Version -eq '2' -and $Arguments.IsMachineTarget -eq $true -and $Arguments.Count -eq 3
            }
        }
    }

    It 'does not wait when the time is 0' {
        InModuleScope DeviceInspectorCommon {
            $objResult = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }) 0
            $objResult.Summary | Should -Be 'Started 1 evaluation(s). The result was not waited for.'
            Should -Invoke Start-Sleep -Times 0 -Exactly
        }
    }

    It 'fails for a baseline that the client does not have' {
        InModuleScope DeviceInspectorCommon {
            $objResult = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'S/None'; Version = '1'; IsMachineTarget = $true }) 30
            $objResult.Succeeded | Should -BeFalse
            $objResult.Steps | Should -Contain 'The client has no baseline S/None, version 1.'
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'evaluates only the instance with the given version and target' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance {
                foreach ($arrValue in @(@('1', $true), @('2', $true), @('2', $false))) {
                    [pscustomobject]@{ Name = 'S/B1'; DisplayName = 'Baseline A'; Version = $arrValue[0]; IsMachineTarget = $arrValue[1]; LastComplianceStatus = 1; Status = 0; LastEvalTime = $null }
                }
            }
            $objResult = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }) 0
            $objResult.Summary | Should -Be 'Started 1 evaluation(s). The result was not waited for.'
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $Arguments.Version -eq '2' -and $Arguments.IsMachineTarget -eq $true }
        }
    }

    It 'reports a refused evaluation' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = [uint32]5 } }
            $objResult = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }) 30
            $objResult.Succeeded | Should -BeFalse
            $objResult.Steps | Should -Contain 'Baseline A: the client refused the evaluation (return value 5).'
        }
    }

    It 'reports an evaluation that has no result in time' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ Name = 'S/B1'; DisplayName = 'Baseline A'; Version = '2'; IsMachineTarget = $true; LastComplianceStatus = 1; Status = 3; LastEvalTime = $null } }
            $objResult = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'S/B1'; Version = '2'; IsMachineTarget = $true }) 1
            $objResult.Succeeded | Should -BeFalse
            $objResult.Steps | Should -Contain 'Baseline A: no result after 1 seconds. The client can still be at work.'
        }
    }
}

Describe 'Baseline evaluation on the device' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:intRead = 0
            Mock Start-Sleep { }
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }
        }
    }

    It 'does not take an old failure status as the new result' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance {
                $script:intRead++
                $intStatus = 4
                $intCode = 0
                $strTime = 'old'
                if ($script:intRead -gt 3) { $intStatus = 0; $intCode = 1; $strTime = 'new' }
                [pscustomobject]@{ Name = 'B'; DisplayName = 'B'; Version = '2'; IsMachineTarget = $true; Status = $intStatus; LastComplianceStatus = $intCode; LastEvalTime = $strTime }
            }
            $objRaw = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'B'; Version = '2'; IsMachineTarget = $true }) 60
            $objRaw.Succeeded | Should -BeTrue
        }
    }

    It 'takes an unchanged state as the result after 15 polls, per version' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance {
                $script:intRead++
                [pscustomobject]@{ Name = 'B'; DisplayName = 'B'; Version = '1'; IsMachineTarget = $true; Status = 0; LastComplianceStatus = 1; LastEvalTime = 'old' }
                [pscustomobject]@{ Name = 'B'; DisplayName = 'B'; Version = '2'; IsMachineTarget = $true; Status = 0; LastComplianceStatus = 0; LastEvalTime = 'old' }
            }
            $objRaw = & $script:scriptBlockBaselineEvaluation $false @(@{ Name = 'B'; Version = '1'; IsMachineTarget = $true }, @{ Name = 'B'; Version = '2'; IsMachineTarget = $true }) 600
            $script:intRead | Should -Be 16
            $objRaw.Summary | Should -Match '1 compliant, 1 non-compliant'
        }
    }
}
