#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Packages, programs and application deployments (Module\DeviceInspector.P9.Deployments.ps1).
# No test reaches a device: the connection function and the CIM cmdlets are mocked.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P9.Deployments.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    InModuleScope DeviceInspectorCommon {
        function script:New-TestApplication {
            param ([string]$Id = 'ScopeId_A/Application_B', [string]$InstallState = 'NotInstalled', [int]$EvaluationState = 3, [string[]]$Allowed = @('Install'), [string[]]$InProgress = @())
            [pscustomobject]@{
                Id = $Id; Revision = '2'; IsMachineTarget = $true; Name = 'Test App'; InstallState = $InstallState
                EvaluationState = $EvaluationState; ErrorCode = 0; AllowedActions = $Allowed; InProgressActions = $InProgress; LastEvalTime = $null
            }
        }
        function script:New-TestPolicy {
            param ([string]$ClassName = 'CCM_SoftwareDistribution', [bool]$Required = $true)
            New-CimInstance -ClientOnly -ClassName $ClassName -Property @{
                ADV_AdvertisementID = 'XYZ20000'; PKG_PackageID = 'XYZ00001'; PRG_ProgramID = 'Run'; PKG_Name = 'Test Package'
                ADV_RepeatRunBehavior = 'RerunNever'; ADV_MandatoryAssignments = $Required; ADV_RetryCount = [uint32]3; PRG_CommandLine = 'cmd /c exit 0'
            }
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the P9 reads' {
    It 'runs only read commands in the read script blocks and the read functions' {
        $arrAllowed = 'Get-CimInstance', 'Get-ItemProperty', 'Get-ChildItem', 'Get-Command', 'Get-SuiteErrorText', 'Where-Object', 'Sort-Object', 'Select-Object', 'ForEach-Object', 'New-Object', 'Add-Member', 'Invoke-ActionDeviceRead', 'Invoke-ActionDeviceScript'
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$arrError)
        @($arrError).Count | Should -Be 0
        $arrBlock = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and $n.Left.Extent.Text -like '$script:scriptBlockRead*' }, $true))
        $arrFunction = @($objAst.FindAll({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -match '^(Get|Select)-' }, $true))
        $arrBlock.Count | Should -Be 3
        $arrFunction.Count | Should -Be 5
        foreach ($objNode in @($arrBlock) + @($arrFunction)) {
            $arrCommand = @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $null -ne $_ })
            @($arrCommand | Where-Object { $arrAllowed -notcontains $_ }) | Should -BeNullOrEmpty
            # A call operator may run only a local helper block.
            @($objNode.FindAll({ param($n) $n -is [System.Management.Automation.Language.CommandAst] -and $null -eq $n.GetCommandName() -and $n.CommandElements[0].Extent.Text -notlike '$scriptBlock*' }, $true)) | Should -BeNullOrEmpty
        }
    }

    It 'sends only read script blocks from <Name>' -ForEach @(@{ Name = 'Get-DeviceInspectorDeployedApplication' }, @{ Name = 'Get-DeviceInspectorDeployedProgram' }, @{ Name = 'Get-DeviceInspectorInstalledProductDetail' }) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            Mock Invoke-ActionDeviceScript { [pscustomobject]@{ Items = @(); Problems = @(); ProblemDetail = @() } }
            $null = & $Name -ComputerName 'WS01'
            Should -Invoke Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter {
                @($script:scriptBlockReadDeployedApplication, $script:scriptBlockReadDeployedProgram, $script:scriptBlockReadInstalledProductDetail) -contains $ScriptBlock
            }
        }
    }

    It 'returns a fixed problem text when the device does not answer' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
            $objResult = Get-DeviceInspectorDeployedProgram -ComputerName 'WS01'
            $objResult.Items.Count | Should -Be 0
            $objResult.Problems | Should -Be @('Cannot read WS01. The log file has the reason.')
            $objResult.ProblemDetail | Should -Be @('WinRM cannot complete the operation.')
        }
    }
}

Describe 'Deployed application read' {
    It 'shapes a row and adds an error text for an error code' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ Id = 'a'; Revision = '1'; IsMachineTarget = $true; Name = 'Test App'; ErrorCode = [uint32]2147942402; EvaluationState = 4; AllowedActions = @('Install'); LastEvalTime = [datetime]::new(2026, 1, 2, 3, 4, 5, [System.DateTimeKind]::Utc).ToLocalTime() } }
            Mock Invoke-ActionDeviceScript { & $ScriptBlock $false }
            $objRow = (Get-DeviceInspectorDeployedApplication -ComputerName 'WS01').Items[0]
            # The mock is what Get-CimInstance returns for the raw value 03:04:05+000 of the client SDK: 03:04:05 device time.
            $objRow.LastEvaluation | Should -Be ([datetime]::new(2026, 1, 2, 3, 4, 5, [System.DateTimeKind]::Local).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture))
            $objRow.AllowedActions | Should -Be @('Install')
            $objRow.InProgressActions.Count | Should -Be 0
            $objRow.ErrorText | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'Allowed actions of one application' {
    It 'reads the single instance for the full list' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-CimInstance -ClientOnly -ClassName 'CCM_Application' -Property @{ Id = 'a'; Name = 'Test App'; IsMachineTarget = $true; AllowedActions = [string[]]@('Install'); Revision = '1'; InstallState = 'Installed'; EvaluationState = [uint32]1; ErrorCode = [uint32]0; InProgressActions = [string[]]@(); LastEvalTime = [datetime]::UtcNow } } -ParameterFilter { $ClassName -eq 'CCM_Application' }
            Mock Get-CimInstance { New-CimInstance -ClientOnly -ClassName 'CCM_Application' -Property @{ Id = 'a'; Name = 'Test App'; IsMachineTarget = $true; AllowedActions = [string[]]@('Install', 'Uninstall'); Revision = '1'; InstallState = 'Installed'; EvaluationState = [uint32]1; ErrorCode = [uint32]0; InProgressActions = [string[]]@(); LastEvalTime = [datetime]::UtcNow } } -ParameterFilter { $null -ne $InputObject }
            (& $script:scriptBlockReadDeployedApplication $false).Items[0].AllowedActions | Should -Be @('Install', 'Uninstall')
            (& $script:scriptBlockChangeDeployedApplication $true 'Uninstall' @('a') 0).Succeeded | Should -BeTrue
        }
    }
}

Describe 'Deployed program read' {
    It 'merges the client SDK and the machine policy' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ PackageID = 'XYZ00001'; ProgramID = 'Run'; Name = 'Run'; }; [pscustomobject]@{ PackageID = 'XYZ00002'; ProgramID = 'Only' } } -ParameterFilter { $ClassName -eq 'CCM_Program' }
            Mock Get-CimInstance { New-TestPolicy; New-TestPolicy -ClassName 'CCM_TaskSequence' } -ParameterFilter { $ClassName -eq 'CCM_SoftwareDistribution' }
            Mock Get-ChildItem { [pscustomobject]@{ PSPath = 'one' }, [pscustomobject]@{ PSPath = 'two' } } -ParameterFilter { $Path -like '*XYZ00001' }
            Mock Get-ChildItem { } -ParameterFilter { $Path -like '*XYZ00002' }
            Mock Get-ItemProperty { [pscustomobject]@{ _ProgramID = 'Run'; _RunStartTime = '2026/01/01 10:00:00'; _State = 'Failure'; SuccessOrFailureCode = '1' } } -ParameterFilter { $Path -eq 'one' }
            Mock Get-ItemProperty { [pscustomobject]@{ _ProgramID = 'Run'; _RunStartTime = '2026/01/02 10:00:00'; _State = 'Success'; SuccessOrFailureCode = '0' } } -ParameterFilter { $Path -eq 'two' }
            $objRaw = & $script:scriptBlockReadDeployedProgram
            $objRaw.Items.Count | Should -Be 3
            $objRaw.Items[0].Source | Should -Be 'Client SDK and machine policy'
            $objRaw.Items[0].IsRequired | Should -BeTrue
            $objRaw.Items[0].LastRunStatus | Should -Be 'Success'
            $objRaw.Items[0].LastRunTime | Should -Match '^2026-01-0[23]T'
            $objRaw.Items[0].Policy['PRG_CommandLine'] | Should -Be 'cmd /c exit 0'
            $objRaw.Items[1].Type | Should -Be 'Task sequence'
            $objRaw.Items[2].Source | Should -Be 'Client SDK'
        }
    }

    It 'gives no date for the 1970 epoch of a program with no expiry or last run' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance {
                # The device writes the epoch as its local clock time with +000, and Get-CimInstance reads that as UTC.
                $datetimeClock = [datetime]::new(1970, 1, 1, 0, 0, 0, [System.DateTimeKind]::Utc).ToLocalTime()
                $datetimeEpoch = [datetime]::SpecifyKind($datetimeClock, [System.DateTimeKind]::Utc).ToLocalTime()
                [pscustomobject]@{ PackageID = 'XYZ00002'; ProgramID = 'Only'; LastRunTime = $datetimeEpoch; ActivationTime = $datetimeEpoch; ExpirationTime = $datetimeEpoch }
            } -ParameterFilter { $ClassName -eq 'CCM_Program' }
            Mock Get-CimInstance { } -ParameterFilter { $ClassName -ne 'CCM_Program' }
            Mock Get-ChildItem { }
            $objRow = @((& $script:scriptBlockReadDeployedProgram).Items)[0]
            $objRow.LastRunTime | Should -Be ''
            $objRow.Available | Should -Be ''
            $objRow.Expires | Should -Be ''
        }
    }
}

Describe 'Select-DeviceInspectorDeployment' {
    It 'filters by text, target experience, install state and type' {
        InModuleScope DeviceInspectorCommon {
            $arrRow = @(
                [pscustomobject]@{ Name = 'Alpha'; InstallState = 'Installed'; UserUIExperience = $true }
                [pscustomobject]@{ Name = 'Beta'; InstallState = 'NotInstalled'; UserUIExperience = $false }
                [pscustomobject]@{ Name = 'Gamma'; Type = 'Task sequence'; LastRunStatus = 'Failed' }
            )
            @(Select-DeviceInspectorDeployment -InputObject $arrRow -Filter 'alp').Name | Should -Be 'Alpha'
            @(Select-DeviceInspectorDeployment -InputObject $arrRow -UserExperienceOnly).Name | Should -Be @('Alpha', 'Gamma')
            @(Select-DeviceInspectorDeployment -InputObject $arrRow -NotInstalledOnly).Name | Should -Be @('Beta', 'Gamma')
            @(Select-DeviceInspectorDeployment -InputObject $arrRow -HideTaskSequence).Name | Should -Be @('Alpha', 'Beta')
        }
    }
}

Describe 'Application action on the device' {
    BeforeAll {
        InModuleScope DeviceInspectorCommon {
            Mock Start-Sleep { }
        }
    }

    It 'calls no method in a dry run' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestApplication }
            Mock Invoke-CimMethod { }
            $objRaw = & $script:scriptBlockChangeDeployedApplication $true 'Install' @('ScopeId_A/Application_B') 0
            $objRaw.Succeeded | Should -BeTrue
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'refuses an action that the client does not allow, and an unknown ID' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestApplication }
            Mock Invoke-CimMethod { }
            (& $script:scriptBlockChangeDeployedApplication $false 'Uninstall' @('ScopeId_A/Application_B') 0).Succeeded | Should -BeFalse
            (& $script:scriptBlockChangeDeployedApplication $false 'Cancel' @('ScopeId_A/Application_B') 0).Succeeded | Should -BeFalse
            (& $script:scriptBlockChangeDeployedApplication $false 'Install' @('none') 0).Steps[0] | Should -Match 'no device-targeted deployment'
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'installs with the revision of the device and no forced restart' {
        InModuleScope DeviceInspectorCommon {
            $script:boolCalled = $false
            Mock Get-CimInstance { if ($script:boolCalled) { New-TestApplication -InstallState 'Installed' -EvaluationState 1 } else { New-TestApplication } }
            Mock Invoke-CimMethod { $script:boolCalled = $true; [pscustomobject]@{ ReturnValue = 0 } }
            $objRaw = & $script:scriptBlockChangeDeployedApplication $false 'Install' @('ScopeId_A/Application_B') 0
            $objRaw.Succeeded | Should -BeTrue
            $objRaw.Summary | Should -Be 'Install: 1 of 1 finished.'
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter {
                $MethodName -eq 'Install' -and $Arguments.Revision -eq '2' -and $Arguments.IsRebootIfNeeded -eq $false -and $Arguments.IsMachineTarget
            }
        }
    }

    It 'sends Cancel without the enforce arguments' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestApplication -EvaluationState 8 }
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }
            (& $script:scriptBlockChangeDeployedApplication $false 'Cancel' @('ScopeId_A/Application_B') 0).Succeeded | Should -BeTrue
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'Cancel' -and $Arguments.Count -eq 3 }
        }
    }

    It 'fails when the client returns a code' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestApplication }
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }
            $objRaw = & $script:scriptBlockChangeDeployedApplication $false 'Install' @('ScopeId_A/Application_B') 0
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Steps[-1] | Should -Match 'returned 5'
        }
    }

    It 'does not report success while the job runs' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestApplication -EvaluationState 12 }
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }
            $objRaw = & $script:scriptBlockChangeDeployedApplication $false 'Install' @('ScopeId_A/Application_B') 0
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Steps[-1] | Should -Match 'not finished'
        }
    }
}

Describe 'Program rerun on the device' {
    BeforeAll {
        InModuleScope DeviceInspectorCommon {
            Mock Start-Sleep { }
            Mock Get-CimInstance { New-CimInstance -ClientOnly -ClassName 'CCM_Program' -Property @{ PackageID = 'XYZ00001'; ProgramID = 'Run' } } -ParameterFilter { $ClassName -eq 'CCM_Program' }
            Mock Get-CimInstance { New-TestPolicy } -ParameterFilter { $ClassName -eq 'CCM_SoftwareDistribution' }
            Mock Set-CimInstance { $script:listWrite.Add($Property.Clone()) }
            Mock Get-ChildItem { }
            Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0 } }
            # The policy shows what the block wrote last.
            Mock Get-CimInstance {
                $objPolicy = New-TestPolicy
                if ($script:listWrite.Count -gt 0) {
                    $objPolicy.ADV_RepeatRunBehavior = $script:listWrite[$script:listWrite.Count - 1].ADV_RepeatRunBehavior
                }
                $objPolicy
            } -ParameterFilter { $ClassName -eq 'CCM_SoftwareDistribution' }
            # The saved record of the old values, in place of the registry.
            Mock Test-Path { $script:hashtableRecord.Count -gt 0 } -ParameterFilter { $LiteralPath -like '*DeviceInspector*' }
            Mock New-Item { }
            Mock New-ItemProperty { $script:hashtableRecord[$Name] = $Value }
            Mock Get-ItemProperty { [pscustomobject]$script:hashtableRecord } -ParameterFilter { $LiteralPath -like '*DeviceInspector*' }
            Mock Remove-Item { $script:hashtableRecord = @{} } -ParameterFilter { $LiteralPath -like '*DeviceInspector*' }
            Mock Register-ScheduledTask { }
            Mock Unregister-ScheduledTask { }
        }
    }

    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:hashtableRecord = @{}
        }
    }

    It 'saves the old values and registers a restore task before the change' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $script:strSaved = ''
            Mock Set-CimInstance {
                if ($script:listWrite.Count -eq 0) { $script:strSaved = [string]$script:hashtableRecord.RepeatRunBehavior }
                $script:listWrite.Add($Property.Clone())
            }
            $null = & $script:scriptBlockChangeProgramRerun $false 'XYZ00001' 'Run' 0
            $script:strSaved | Should -Be 'RerunNever'
            $script:hashtableRecord.Count | Should -Be 0
            Should -Invoke Register-ScheduledTask -Times 1 -Exactly
            Should -Invoke Unregister-ScheduledTask -Times 1 -Exactly
        }
    }

    It 'keeps the record of another session and changes nothing when it cannot make its own' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            Mock New-Item { throw 'A key in this path already exists.' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $objRaw = & $script:scriptBlockChangeProgramRerun $false 'XYZ00001' 'Run' 0
            $objRaw.Succeeded | Should -BeFalse
            Should -Invoke Set-CimInstance -Times 0 -Exactly
            Should -Invoke Remove-Item -Times 0 -Exactly
        }
    }

    It 'refuses while a new saved record exists' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $script:hashtableRecord = @{ SavedAt = [datetime]::UtcNow.ToString('o') }
            $objRaw = & $script:scriptBlockChangeProgramRerun $false 'XYZ00001' 'Run' 0
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Summary | Should -Match 'Nothing changed'
            Should -Invoke Set-CimInstance -Times 0 -Exactly
        }
    }

    It 'changes nothing in a dry run' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $objRaw = & $script:scriptBlockChangeProgramRerun $true 'XYZ00001' 'Run' 0
            $objRaw.Succeeded | Should -BeTrue
            $objRaw.Steps[-1] | Should -Match 'RerunAlways'
            Should -Invoke Set-CimInstance -Times 0 -Exactly
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'sets rerun always, triggers the schedule of a required deployment and puts the old values back' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $objRaw = & $script:scriptBlockChangeProgramRerun $false 'XYZ00001' 'Run' 0
            $objRaw.Succeeded | Should -BeTrue
            $script:listWrite.Count | Should -Be 2
            $script:listWrite[0].ADV_RepeatRunBehavior | Should -Be 'RerunAlways'
            $script:listWrite[1].ADV_RepeatRunBehavior | Should -Be 'RerunNever'
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'TriggerSchedule' -and $Arguments.sScheduleID -eq 'XYZ20000-XYZ00001-AAAAAAAA' }
        }
    }

    It 'puts the old values back when the trigger fails' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            Mock Invoke-CimMethod { throw 'Generic failure' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $objRaw = & $script:scriptBlockChangeProgramRerun $false 'XYZ00001' 'Run' 0
            $objRaw.Succeeded | Should -BeFalse
            $script:listWrite.Count | Should -Be 2
            $objRaw.Summary | Should -Match 'did not accept'
            @($objRaw.Steps)[-1] | Should -Match 'old values'
        }
    }

    It 'reports the new run of the execution history' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            $script:intRead = 0
            Mock Get-ChildItem { [pscustomobject]@{ PSPath = 'one' } }
            Mock Get-ItemProperty { $script:intRead++; [pscustomobject]@{ _ProgramID = 'Run'; _RunStartTime = ('2026/01/0{0} 10:00:00' -f [Math]::Min($script:intRead, 2)); _State = 'Failure'; SuccessOrFailureCode = '7' } }
            $objRaw = & $script:scriptBlockChangeProgramRerun $false 'XYZ00001' 'Run' 0
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Summary | Should -Match 'reports a failure'
        }
    }

    It 'calls ExecutePrograms for an available deployment, even when it has a schedule message' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestPolicy -Required $false } -ParameterFilter { $ClassName -eq 'CCM_SoftwareDistribution' }
            Mock Get-CimInstance { [pscustomobject]@{ ScheduledMessageID = 'XYZ20000-XYZ00001-AAAAAAAA' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
            $script:listWrite = New-Object -TypeName 'System.Collections.Generic.List[object]'
            (& $script:scriptBlockChangeProgramRerun $false 'XYZ00001' 'Run' 0).Succeeded | Should -BeTrue
            Should -Invoke Set-CimInstance -Times 0 -Exactly
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'ExecutePrograms' }
        }
    }
}

Describe 'Deployment policy value' {
    It 'refuses the command line' {
        InModuleScope DeviceInspectorCommon {
            { Set-DeviceInspectorDeploymentPolicyValue -ComputerName 'WS01' -AdvertisementId 'XYZ20000' -PackageId 'XYZ00001' -ProgramId 'Run' -PropertyName 'PRG_CommandLine' -Value 'cmd /c exit 0' } | Should -Throw
        }
    }

    It 'writes nothing in a dry run and refuses a value of the wrong type' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-CimInstance { New-TestPolicy }
            Mock Set-CimInstance { }
            (& $script:scriptBlockChangeDeploymentPolicy $true 'XYZ20000' 'XYZ00001' 'Run' 'ADV_RetryCount' '5').Succeeded | Should -BeTrue
            (& $script:scriptBlockChangeDeploymentPolicy $false 'XYZ20000' 'XYZ00001' 'Run' 'ADV_RetryCount' 'many').Succeeded | Should -BeFalse
            (& $script:scriptBlockChangeDeploymentPolicy $false 'XYZ20000' 'XYZ00001' 'Run' 'ADV_Nothing' '1').Succeeded | Should -BeFalse
            Should -Invoke Set-CimInstance -Times 0 -Exactly
        }
    }

    It 'refuses a key property' {
        InModuleScope DeviceInspectorCommon {
            { Set-DeviceInspectorDeploymentPolicyValue -ComputerName 'WS01' -AdvertisementId 'XYZ20000' -PackageId 'XYZ00001' -ProgramId 'Run' -PropertyName 'PKG_PackageID' -Value 'x' } | Should -Throw
        }
    }
}

Describe 'Public change functions' {
    It 'pass the dry run as the first argument' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @() } }
            $null = Invoke-DeviceInspectorDeploymentAction -ComputerName 'WS01' -Operation Install -ApplicationId 'a', 'b' -DryRun
            $null = Invoke-DeviceInspectorProgramRerun -ComputerName 'WS01' -PackageId 'XYZ00001' -ProgramId 'Run' -DryRun
            $null = Set-DeviceInspectorDeploymentPolicyValue -ComputerName 'WS01' -AdvertisementId 'XYZ20000' -PackageId 'XYZ00001' -ProgramId 'Run' -PropertyName 'ADV_RetryCount' -Value '1' -DryRun
            $objResult = Invoke-DeviceInspectorApplicationEvaluation -ComputerName 'WS01' -Cycle GlobalEvaluation -DryRun
            $objResult.Mode | Should -Be 'DRY RUN'
            Should -Invoke Invoke-ActionDeviceScript -Times 4 -Exactly -ParameterFilter { $ArgumentList[0] -eq $true }
        }
    }

    It 'triggers schedule <Number> for <Cycle>' -ForEach @(@{ Cycle = 'MachinePolicy'; Number = '121' }, @{ Cycle = 'GlobalEvaluation'; Number = '123' }) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Cycle = $Cycle; Number = $Number } {
            Mock Invoke-ActionDeviceScript { & $ScriptBlock @ArgumentList }
            Mock Get-CimInstance { [pscustomobject]@{ ClientVersion = '5.0' } }
            Mock Invoke-CimMethod { }
            (Invoke-DeviceInspectorApplicationEvaluation -ComputerName 'WS01' -Cycle $Cycle).Succeeded | Should -BeTrue
            Should -Invoke Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $Arguments.sScheduleID -eq ('{{00000000-0000-0000-0000-000000000{0}}}' -f $Number) }
        }
    }

    It 'runs the user cycle as the user schedule of each signed-in user' {
        InModuleScope DeviceInspectorCommon {
            Mock Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = ([string]$ScriptBlock -eq [string]$script:scriptBlockUserSchedule -and $ArgumentList[1] -eq '{00000000-0000-0000-0000-000000000122}'); Summary = 'ok'; Steps = @() } }
            (Invoke-DeviceInspectorApplicationEvaluation -ComputerName 'WS01' -Cycle UserPolicy).Succeeded | Should -BeTrue
        }
    }

    It 'returns the log names of each kind' {
        InModuleScope DeviceInspectorCommon {
            Get-DeviceInspectorDeploymentLogName -Kind Application | Should -Contain 'AppEnforce.log'
            Get-DeviceInspectorDeploymentLogName -Kind Program | Should -Contain 'execmgr.log'
        }
    }
}

Describe 'Secrets in the program rows' {
    It 'masks a quoted argument up to its closing quote: <CommandLine>' -ForEach @(
        @{ CommandLine = 'msiexec /i a.msi "PASSWORD=hidden one two" /q'; Expected = 'msiexec /i a.msi "PASSWORD=********" /q' }
        @{ CommandLine = "setup.exe '/pwd:hidden one' -x"; Expected = "setup.exe '/pwd:********' -x" }
        @{ CommandLine = 'setup.exe "SQLPASSWORD=hidden one'; Expected = 'setup.exe "SQLPASSWORD=********' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ CommandLine = $CommandLine; Expected = $Expected } {
            param($CommandLine, $Expected)
            $script:strLine = $CommandLine
            Mock Get-ChildItem { }
            Mock Get-CimInstance { } -ParameterFilter { $ClassName -eq 'CCM_Program' }
            Mock Get-CimInstance {
                New-CimInstance -ClientOnly -ClassName 'CCM_SoftwareDistribution' -Property @{ PKG_PackageID = 'XYZ00001'; PRG_ProgramID = 'p'; PRG_CommandLine = $script:strLine }
            } -ParameterFilter { $ClassName -eq 'CCM_SoftwareDistribution' }
            $objRaw = & $script:scriptBlockReadDeployedProgram
            $objRaw.Items[0].CommandLine | Should -BeExactly $Expected
        }
    }

    It 'masks password arguments and leaves out the task sequence' {
        InModuleScope DeviceInspectorCommon {
            Mock Get-ChildItem { }
            Mock Get-CimInstance { } -ParameterFilter { $ClassName -eq 'CCM_Program' }
            Mock Get-CimInstance {
                New-CimInstance -ClientOnly -ClassName 'CCM_TaskSequence' -Property @{
                    PKG_PackageID = 'XYZ00001'; PRG_ProgramID = '*'; TS_Sequence = '<step>secret-one</step>'
                    PRG_CommandLine = 'setup.exe /password=secret-two /q PWD="secret three" -token secret-four'
                }
            } -ParameterFilter { $ClassName -eq 'CCM_SoftwareDistribution' }
            $objRaw = & $script:scriptBlockReadDeployedProgram
            ($objRaw.Items | ConvertTo-Json -Depth 4) | Should -Not -Match 'secret-one|secret-two|secret three|secret-four'
            $objRaw.Items[0].CommandLine | Should -Be 'setup.exe /password=******** /q PWD=******** -token ********'
            $objRaw.Items[0].Policy.PRG_CommandLine | Should -Be $objRaw.Items[0].CommandLine
        }
    }
}
