#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# No test reaches a device. Every call of a device script block mocks each command that changes state.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P5.ClientActions.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    function Invoke-Block {
        param([string]$BlockName, [object[]]$ArgumentList)
        InModuleScope DeviceInspectorCommon -Parameters @{ BlockName = $BlockName; ArgumentList = $ArgumentList } {
            param($BlockName, $ArgumentList)
            $objBlock = Get-Variable -Name $BlockName -Scope Script -ValueOnly
            & $objBlock @ArgumentList
        }
    }

    function New-FakeSchedule {
        param([string[]]$Trigger)
        New-CimInstance -ClientOnly -ClassName 'CCM_Scheduler_ScheduledMessage' -Property @{ Triggers = $Trigger }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Client action file' {
    It 'runs no state-changing command outside the device script blocks' {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$null)
        $arrFunction = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true))
        $arrFunction.Count | Should -Be 3
        foreach ($objFunction in $arrFunction) {
            $arrCommand = @($objFunction.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
            foreach ($strCommand in 'Invoke-CimMethod', 'Remove-CimInstance', 'Set-CimInstance', 'Restart-Service', 'Start-Process', 'gpupdate.exe', 'Invoke-Command') {
                $arrCommand | Should -Not -Contain $strCommand -Because $objFunction.Name
            }
        }
    }
}

Describe 'Get-DeviceInspectorClientAction' {
    It 'lists each name of the ValidateSet once' {
        InModuleScope DeviceInspectorCommon {
            $arrSet = (Get-Command Invoke-DeviceInspectorClientAction).Parameters['Name'].Attributes |
                Where-Object { $_ -is [System.Management.Automation.ValidateSetAttribute] } | ForEach-Object { $_.ValidValues }
            @(Get-DeviceInspectorClientAction).Name | Should -Be $arrSet
        }
    }

    It 'uses the documented schedule ID for <Name>' -ForEach @(
        @{ Name = 'RequestMachinePolicy'; Id = '021' }, @{ Name = 'EvaluateMachinePolicy'; Id = '022' }
        @{ Name = 'MachinePolicyCleanup'; Id = '040' }, @{ Name = 'ValidateMachinePolicy'; Id = '042' }
        @{ Name = 'RequestUserPolicy'; Id = '026' }, @{ Name = 'EvaluateUserPolicy'; Id = '027' }
        @{ Name = 'UserPolicyCleanup'; Id = '041' }, @{ Name = 'ValidateUserPolicy'; Id = '043' }
        @{ Name = 'ApplicationEvaluation'; Id = '121' }, @{ Name = 'UpdateScan'; Id = '113' }
        @{ Name = 'UpdateEvaluation'; Id = '108' }, @{ Name = 'HardwareInventory'; Id = '001' }
        @{ Name = 'SoftwareInventory'; Id = '002' }, @{ Name = 'FullSoftwareInventory'; Id = '002' }
        @{ Name = 'DiscoveryData'; Id = '003' }, @{ Name = 'FileCollection'; Id = '010' }
        @{ Name = 'IdmifCollection'; Id = '011' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name; Id = $Id } {
            param($Name, $Id)
            (Get-DeviceInspectorClientAction -Name $Name).ScheduleId | Should -Be ('{{00000000-0000-0000-0000-000000000{0}}}' -f $Id)
        }
    }
}

Describe 'Invoke-DeviceInspectorClientAction' {
    It 'sends <Name> to the device with dry run <DryRun> first' -ForEach @(
        @{ Name = 'UpdateScan'; DryRun = $true; Count = 3 }
        @{ Name = 'FullSoftwareInventory'; DryRun = $false; Count = 4 }
        @{ Name = 'RequestUserPolicy'; DryRun = $false; Count = 3 }
        @{ Name = 'ResetPolicy'; DryRun = $true; Count = 2 }
        @{ Name = 'RestartClientService'; DryRun = $false; Count = 6 }
        @{ Name = 'GroupPolicyUpdate'; DryRun = $false; Count = 1 }
        @{ Name = 'RestartDevice'; DryRun = $true; Count = 3 }
        @{ Name = 'RepairClient'; DryRun = $true; Count = 2 }
    ) {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('s') } }
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name; DryRun = $DryRun } {
            param($Name, $DryRun)
            $objResult = Invoke-DeviceInspectorClientAction -ComputerName 'WS01' -Name $Name -DryRun:$DryRun
            $objResult.Succeeded | Should -BeTrue
            $objResult.DryRun | Should -Be $DryRun
            $objResult.Action | Should -Be (Get-DeviceInspectorClientAction -Name $Name).Title
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList[0] -eq $DryRun -and $ArgumentList.Count -eq $Count }
    }

    It 'returns a failed result without the exception text when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
        InModuleScope DeviceInspectorCommon {
            $objResult = Invoke-DeviceInspectorClientAction -ComputerName 'WS01' -Name RestartDevice
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -Not -Match 'WinRM cannot complete'
            @($objResult.Detail) | Should -Be @('WinRM cannot complete the operation.')
        }
    }

    It 'restarts CcmExec with the service script of the services file' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('s') } }
        InModuleScope DeviceInspectorCommon {
            $null = Invoke-DeviceInspectorClientAction -ComputerName 'WS01' -Name RestartClientService
            Should -Invoke Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter {
                $ScriptBlock -eq $script:scriptBlockServiceAction -and $ArgumentList[1] -eq 'Restart' -and $ArgumentList[2] -eq 'CcmExec' -and $ArgumentList[3] -eq $true
            }
        }
    }

    It 'refuses a wrong device name' {
        InModuleScope DeviceInspectorCommon {
            { Invoke-DeviceInspectorClientAction -ComputerName 'a\b' -Name UpdateScan } | Should -Throw
        }
    }
}

Describe 'Machine schedule script on the device' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance {
            switch ($ClassName) {
                'SMS_Client' { [pscustomobject]@{ ClientVersion = '5.00.1' } }
                'CCM_Scheduler_ScheduledMessage' { [pscustomobject]@{ ScheduledMessageID = 'x' } }
                'InventoryActionStatus' { New-CimInstance -ClientOnly -ClassName 'InventoryActionStatus' -Property @{ InventoryActionID = 'x' } }
            }
        }
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = $null } }
        Mock -ModuleName DeviceInspectorCommon Remove-CimInstance { }
    }

    It 'changes nothing in a dry run' {
        (Invoke-Block scriptBlockMachineSchedule @($true, '{id}', 'Title', $true)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimInstance -Times 0 -Exactly
    }

    It 'triggers the schedule and keeps the status record without FullReport' {
        (Invoke-Block scriptBlockMachineSchedule @($false, '{id}', 'Title')).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'TriggerSchedule' -and $Arguments.sScheduleID -eq '{id}' }
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimInstance -Times 0 -Exactly
    }

    It 'deletes the status record for a full report' {
        (Invoke-Block scriptBlockMachineSchedule @($false, '{id}', 'Title', $true)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimInstance -Times 1 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 1 -Exactly
    }

    It 'deletes and triggers nothing when the policy has no such schedule' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
        $objResult = Invoke-Block scriptBlockMachineSchedule @($false, '{id}', 'Software Inventory', $true)
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Match 'no Software inventory schedule'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimInstance -Times 0 -Exactly
    }

    It 'fails on a return value other than 0' {
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }
        (Invoke-Block scriptBlockMachineSchedule @($false, '{id}', 'Title')).Succeeded | Should -BeFalse
    }
}

Describe 'User schedule script on the device' {
    BeforeEach {
        $script:intRead = 0
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance {
            switch ($ClassName) {
                'Win32_Process' { New-CimInstance -ClientOnly -ClassName 'Win32_Process' -Property @{ Name = 'explorer.exe' } }
                'CCM_Scheduler_ScheduledMessage' { New-CimInstance -ClientOnly -ClassName 'CCM_Scheduler_ScheduledMessage' -Property @{ Triggers = [string[]]@('SimpleInterval;Minutes=15'); LaunchConditions = [uint32]10 } }
                'CCM_Scheduler_History' { $script:intRead++; [pscustomobject]@{ LastTriggerTime = $script:intRead } }
            }
        }
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ Sid = 'S-1-5-21-1' } }
        Mock -ModuleName DeviceInspectorCommon Set-CimInstance { }
        Mock -ModuleName DeviceInspectorCommon Start-Sleep { }
        # The saved values of the schedule, in place of the registry.
        Mock -ModuleName DeviceInspectorCommon Test-Path { $false }
        Mock -ModuleName DeviceInspectorCommon New-Item { }
        Mock -ModuleName DeviceInspectorCommon New-ItemProperty { }
        Mock -ModuleName DeviceInspectorCommon Remove-Item { }
        # The restore task, in place of the task scheduler.
        Mock -ModuleName DeviceInspectorCommon New-ScheduledTaskAction { $script:strTaskArgument = $Argument; New-CimInstance -ClientOnly -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ClassName 'MSFT_TaskAction' }
        # Register-ScheduledTask binds only parts of its own CIM classes.
        Mock -ModuleName DeviceInspectorCommon New-ScheduledTaskTrigger { New-CimInstance -ClientOnly -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ClassName 'MSFT_TaskTrigger' }
        Mock -ModuleName DeviceInspectorCommon New-ScheduledTaskPrincipal { $script:strTaskUser = $UserId; New-CimInstance -ClientOnly -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ClassName 'MSFT_TaskPrincipal' }
        Mock -ModuleName DeviceInspectorCommon New-ScheduledTaskSettingsSet { New-CimInstance -ClientOnly -Namespace 'Root/Microsoft/Windows/TaskScheduler' -ClassName 'MSFT_TaskSettings' }
        Mock -ModuleName DeviceInspectorCommon Register-ScheduledTask { }
        Mock -ModuleName DeviceInspectorCommon Unregister-ScheduledTask { }
    }

    It 'registers a SYSTEM restore task and removes it after the restore' {
        (Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title', 1)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Register-ScheduledTask -Times 1 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Unregister-ScheduledTask -Times 1 -Exactly
        # A mock body writes to the scope of this file, not to the scope of the module.
        $script:strTaskUser | Should -Be 'S-1-5-18'
        $strScript = [System.Text.Encoding]::Unicode.GetString([System.Convert]::FromBase64String(($script:strTaskArgument -split ' ')[-1]))
        $strScript | Should -Match 'UserSchedule_S-1-5-21-1_\{id\}'
        $strScript | Should -Match 'S_1_5_21_1\\ActualConfig'
        $strScript | Should -Not -Match '__[A-Z]+__'
        { [scriptblock]::Create($strScript) } | Should -Not -Throw
    }

    It 'changes no schedule when the restore task cannot be registered' {
        Mock -ModuleName DeviceInspectorCommon Register-ScheduledTask { throw 'no task' }
        (Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title', 1)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -Times 0 -Exactly
    }

    It 'saves the old values before the change and removes them after the restore' {
        (Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title', 1)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon New-ItemProperty -Times 1 -Exactly -ParameterFilter { $Name -eq 'Triggers' -and $Value[0] -eq 'SimpleInterval;Minutes=15' }
        Should -Invoke -ModuleName DeviceInspectorCommon New-ItemProperty -Times 1 -Exactly -ParameterFilter { $Name -eq 'LaunchConditions' -and $Value -eq 10 }
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-Item -Times 1 -Exactly
    }

    It 'puts back the saved values when it finds the temporary trigger of an ended run' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { New-CimInstance -ClientOnly -ClassName 'CCM_Scheduler_ScheduledMessage' -Property @{ Triggers = [string[]]@('SimpleInterval;Minutes=1;MaxRandomDelayMinutes=0'); LaunchConditions = [uint32]0 } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ Triggers = [string[]]@('SimpleInterval;Minutes=15'); LaunchConditions = 10; SavedAt = '2000-01-01T00:00:00.0000000Z' } }
        $null = Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title', 0)
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -ParameterFilter { $Property.Triggers[0] -eq 'SimpleInterval;Minutes=15' -and $Property.LaunchConditions -eq 10 }
    }

    It 'changes nothing while another run of the schedule is new' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { New-CimInstance -ClientOnly -ClassName 'CCM_Scheduler_ScheduledMessage' -Property @{ Triggers = [string[]]@('SimpleInterval;Minutes=1;MaxRandomDelayMinutes=0'); LaunchConditions = [uint32]0 } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_ScheduledMessage' }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ Triggers = [string[]]@('a'); LaunchConditions = 1; SavedAt = [datetime]::UtcNow.ToString('o') } }
        $objResult = Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title', 90)
        $objResult.Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -Times 0 -Exactly
    }

    It 'changes nothing in a dry run' {
        (Invoke-Block scriptBlockUserSchedule @($true, '{id}', 'Title')).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -Times 0 -Exactly
    }

    It 'sets the temporary trigger without conditions and writes the old values back' {
        (Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title', 1)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -Times 1 -Exactly -ParameterFilter { $Property.Triggers[0] -eq 'SimpleInterval;Minutes=1;MaxRandomDelayMinutes=0' -and $Property.LaunchConditions -eq 0 }
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -Times 1 -Exactly -ParameterFilter { $Property.Triggers[0] -eq 'SimpleInterval;Minutes=15' -and $Property.LaunchConditions -eq 10 }
    }

    It 'restores the trigger and fails when the history does not change' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ LastTriggerTime = 'same' } } -ParameterFilter { $ClassName -eq 'CCM_Scheduler_History' }
        (Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title', 0)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -Times 1 -Exactly -ParameterFilter { $Property.Triggers[0] -eq 'SimpleInterval;Minutes=15' }
    }

    It 'fails when no user is signed in' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { } -ParameterFilter { $ClassName -eq 'Win32_Process' }
        $objResult = Invoke-Block scriptBlockUserSchedule @($false, '{id}', 'Title')
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Match 'No user is signed in'
        Should -Invoke -ModuleName DeviceInspectorCommon Set-CimInstance -Times 0 -Exactly
    }
}

Describe 'Other device scripts' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance {
            if ($ClassName -eq 'SMS_Client') { [pscustomobject]@{ ClientVersion = '5.00.1' } }
        }
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; ProcessId = 4; RebootPending = $false; IsHardRebootPending = $false } }
        Mock -ModuleName DeviceInspectorCommon Get-Service { [pscustomobject]@{ Status = 'Running' } }
        Mock -ModuleName DeviceInspectorCommon Restart-Service { }
        Mock -ModuleName DeviceInspectorCommon Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ 'Local SMS Path' = 'C:\Windows\CCM\' } }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
    }

    It 'changes nothing in a dry run of <Block>' -ForEach @(
        @{ Block = 'scriptBlockPolicyReset' }, @{ Block = 'scriptBlockGroupPolicyUpdate' }
        @{ Block = 'scriptBlockDeviceRestart' }, @{ Block = 'scriptBlockClientRepair' }
    ) {
        (Invoke-Block $Block @($true)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Restart-Service -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly -ParameterFilter { $MethodName -in 'ResetPolicy', 'Create' }
    }

    It 'refuses <Block> while the device is busy' -ForEach @(
        @{ Block = 'scriptBlockPolicyReset'; Argument = @($false, "'a task sequence runs'") }
        @{ Block = 'scriptBlockDeviceRestart'; Argument = @($false, 60, "'a task sequence runs'") }
        @{ Block = 'scriptBlockClientRepair'; Argument = @($false, "'a task sequence runs'") }
    ) {
        $objResult = Invoke-Block $Block $Argument
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Match 'Nothing changed: a task sequence runs'
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly -ParameterFilter { $MethodName -in 'ResetPolicy', 'Create' }
    }

    It 'sends the busy check with <Name>' -ForEach @(
        @{ Name = 'ResetPolicy' }, @{ Name = 'RestartDevice' }, @{ Name = 'RepairClient' }, @{ Name = 'RestartClientService' }
    ) {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('s') } }
        $null = Invoke-DeviceInspectorClientAction -ComputerName 'WS01' -Name $Name -DryRun
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { [string]$ArgumentList[-1] -match 'TSManager' }
    }

    It 'resets the policy with flag 1' {
        (Invoke-Block scriptBlockPolicyReset @($false)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'ResetPolicy' -and $Arguments.uFlags -eq 1 }
    }

    It 'asks for a forced restart with the delay' {
        (Invoke-Block scriptBlockDeviceRestart @($false, 90)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'shutdown.exe' -and ($ArgumentList -join ' ') -like '/r /f /t 90 *' }
    }

    It 'starts ccmrepair.exe' {
        (Invoke-Block scriptBlockClientRepair @($false)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'Create' -and $Arguments.CommandLine -eq '"C:\Windows\CCM\ccmrepair.exe"' }
    }
}

Describe 'Get-DeviceInspectorClientActionHistory' {
    BeforeAll {
        $script:strLog = Join-Path -Path $TestDrive -ChildPath 'actions.log'
        Set-Content -LiteralPath $script:strLog -Value @(
            't1 | a1 | D\u | WS01 | Software updates scan | RUN | STARTED | started'
            't2 | - | D\u | WS02 | Software updates scan | RUN | OK | other device'
            't3 | a1 | D\u | WS01 | Software updates scan | RUN | OK | done | with a bar'
            '    step one'
            't4 | - | D\u | WS01 | Policy reset | DRY RUN | OK | dry'
        )
    }

    It 'returns one entry for each run of the device, newest first' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Log = $script:strLog } {
            param($Log)
            $arrRun = @(Get-DeviceInspectorClientActionHistory -Path $Log -ComputerName 'ws01')
            $arrRun.Count | Should -Be 2
            $arrRun[0].Action | Should -Be 'Policy Reset'
            $arrRun[1].Outcome | Should -Be 'OK'
            $arrRun[1].Summary | Should -Be 'done | with a bar'
            $arrRun[1].Detail | Should -Be @('step one')
            @(Get-DeviceInspectorClientActionHistory -Path $Log -Count 1).Count | Should -Be 1
            @(Get-DeviceInspectorClientActionHistory -Path ($Log + '.none')).Count | Should -Be 0
        }
    }
}
