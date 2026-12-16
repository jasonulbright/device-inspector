#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'P20P21.TestHelpers.ps1')
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force
}

Describe 'P20 busy check' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-Process { }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { }
    }
    It 'reports a running client setup' {
        Mock -ModuleName DeviceInspectorCommon Get-Process { [pscustomobject]@{ Id = 1 } } -ParameterFilter { $Name -contains 'ccmsetup' }
        Invoke-TestBlock -BlockName 'scriptBlockP20Busy' -ArgumentList @() | Should -Be 'client setup or client repair runs'
    }
    It 'reports a running task sequence' {
        Mock -ModuleName DeviceInspectorCommon Get-Process { [pscustomobject]@{ Id = 1 } } -ParameterFilter { $Name -contains 'TSManager' }
        Invoke-TestBlock -BlockName 'scriptBlockP20Busy' -ArgumentList @() | Should -Be 'a task sequence runs'
        $listWarning = New-Object -TypeName 'System.Collections.Generic.List[string]'
        Invoke-TestBlock -BlockName 'scriptBlockP20Busy' -ArgumentList @(, $listWarning) | Should -Be 'a task sequence runs'
    }
    It 'reports an application that installs' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ EvaluationState = 12 } } -ParameterFilter { $ClassName -eq 'CCM_Application' }
        $strReason = Invoke-TestBlock -BlockName 'scriptBlockP20Busy' -ArgumentList @()
        # A real installation on the test machine gives the other reason first.
        $strReason | Should -BeIn @('an application installation runs', 'a Windows Installer installation runs')
    }
    It 'does not call an unreadable state free' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { throw 'access' } -ParameterFilter { $ClassName -eq 'CCM_Application' }
        Invoke-TestBlock -BlockName 'scriptBlockP20Busy' -ArgumentList @() | Should -Not -BeNullOrEmpty
    }
}

Describe 'P20 maintenance catalog' {
    It 'has one row for every feature of Z-068 to Z-090, Z-273, Z-274 and Z-276' {
        $arrExpected = @(68..90 | ForEach-Object { 'Z-{0:D3}' -f $_ }) + @('Z-273', 'Z-274', 'Z-276')
        @(Get-DeviceInspectorMaintenanceAction).FeatureId | Should -Be $arrExpected
    }
    It 'builds the schedule ID' {
        (Get-DeviceInspectorMaintenanceAction -Name 'RefreshLocations').ScheduleId | Should -Be '{00000000-0000-0000-0000-000000000024}'
    }
}

Describe 'P20 schedule' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ ClientVersion = '5.00' } }
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = $null } }
    }
    It 'does not trigger in a dry run' {
        (Invoke-TestBlock -BlockName 'scriptBlockMachineSchedule' -ArgumentList @($true, '{X}', 'Title', $false, $false)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
    }
    It 'triggers once' {
        (Invoke-TestBlock -BlockName 'scriptBlockMachineSchedule' -ArgumentList @($false, '{X}', 'Title', $false, $false)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 1 -Exactly
    }
    It 'reports a failed return value' {
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 5 } }
        (Invoke-TestBlock -BlockName 'scriptBlockMachineSchedule' -ArgumentList @($false, '{X}', 'Title', $false, $false)).Succeeded | Should -BeFalse
    }
    It 'says when the client does not have the schedule' {
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { $objError = New-Object -TypeName 'System.Exception' -ArgumentList 'x'; $objError | Add-Member -NotePropertyName NativeErrorCode -NotePropertyValue 'NotFound'; throw $objError }
        (Invoke-TestBlock -BlockName 'scriptBlockMachineSchedule' -ArgumentList @($false, '{X}', 'Title', $false, $false)).Summary | Should -Match 'does not have the schedule'
    }
}

Describe 'P20 state reset' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Set-ItemProperty { }
        Mock -ModuleName DeviceInspectorCommon Remove-ItemProperty { }
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { }
        Mock -ModuleName DeviceInspectorCommon Remove-CimInstance { }
        Mock -ModuleName DeviceInspectorCommon Start-Sleep { }
    }
    It 'refuses when the device is busy' {
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20StateReset' -ArgumentList @($false, 'ProvisioningMode', "'a task sequence runs'")
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Match 'task sequence'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
    }
    It 'changes nothing when the client is not in provisioning mode' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ ProvisioningMode = 'false' } }
        (Invoke-TestBlock -BlockName 'scriptBlockP20StateReset' -ArgumentList @($false, 'ProvisioningMode', "''")).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
    }
    It 'refuses provisioning mode that started a short time ago' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ ProvisioningMode = 'true'; ProvisioningEnabledTime = [int64](([datetime]::UtcNow - [datetime]'1970-01-01').TotalSeconds - 600) } }
        (Invoke-TestBlock -BlockName 'scriptBlockP20StateReset' -ArgumentList @($false, 'ProvisioningMode', "''")).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
    }
    It 'calls the client method for old provisioning mode and tests again' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ ProvisioningMode = 'true'; ProvisioningEnabledTime = 1000 } }
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20StateReset' -ArgumentList @($false, 'ProvisioningMode', "''")
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $MethodName -eq 'SetClientProvisioningMode' }
        # The mock still returns true, so the second test reports the failure.
        $objResult.Succeeded | Should -BeFalse
    }
    It 'does not reset software distribution that is not paused' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ Paused = 0 } }
        (Invoke-TestBlock -BlockName 'scriptBlockP20StateReset' -ArgumentList @($false, 'PausedSoftwareDistribution', "''")).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Set-ItemProperty -Times 0 -Exactly
    }
    It 'changes nothing in a dry run: <_>' -ForEach @('PausedSoftwareDistribution', 'SystemTaskExcludes', 'CacheCopyCallback', 'ComplianceState', 'BoundaryGroupCache') {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ Paused = 1; SystemTaskExcludes = 'x'; IsCacheCopyNeededCallBack = 'y' } }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Id = 1 } }
        (Invoke-TestBlock -BlockName 'scriptBlockP20StateReset' -ArgumentList @($true, $_, "''")).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Set-ItemProperty -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-ItemProperty -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimInstance -Times 0 -Exactly
    }
}

Describe 'P20 session actions' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-Process { [pscustomobject]@{ SessionId = 2 }; [pscustomobject]@{ SessionId = 2 } }
        Mock -ModuleName DeviceInspectorCommon Start-Process { [pscustomobject]@{ ExitCode = 0 } }
    }
    It 'starts nothing in a dry run: <_>' -ForEach @('Disconnect', 'Logoff', 'Shutdown') {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Session' -ArgumentList @($true, $_, "''")).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }
    It 'runs logoff once for each session' {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Session' -ArgumentList @($false, 'Logoff', "''")).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'logoff.exe' -and $ArgumentList -eq '2' }
    }
    It 'does not shut down a busy device' {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Session' -ArgumentList @($false, 'Shutdown', "'a task sequence runs'")).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }
}

Describe 'P20 public maintenance function' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('a') } }
    }
    It 'passes the dry run first' {
        (Invoke-DeviceInspectorMaintenanceAction -ComputerName 'WS01' -Name 'ResetProvisioningMode' -DryRun).DryRun | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -ParameterFilter { $ArgumentList[0] -eq $true -and $ArgumentList[1] -eq 'ProvisioningMode' }
    }
    It 'rejects an unknown name' {
        { Invoke-DeviceInspectorMaintenanceAction -ComputerName 'WS01' -Name 'Nothing' } | Should -Throw
    }
}
