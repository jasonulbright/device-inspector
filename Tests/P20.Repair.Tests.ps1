#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

BeforeAll {
    . (Join-Path -Path $PSScriptRoot -ChildPath 'P20P21.TestHelpers.ps1')
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force
}

Describe 'P20 repair' {
    BeforeEach {
        $script:strOk = "[pscustomobject]@{ State = 'Consistent'; ExitCode = 0; Text = 'consistent' }"
        $script:strBad = "[pscustomobject]@{ State = 'Inconsistent'; ExitCode = 1358; Text = 'inconsistent' }"
        Mock -ModuleName DeviceInspectorCommon Stop-Service { }
        Mock -ModuleName DeviceInspectorCommon Start-Service { }
        Mock -ModuleName DeviceInspectorCommon Get-Service { $o = [pscustomobject]@{ Status = 'Running' }; $o | Add-Member -MemberType ScriptMethod -Name WaitForStatus -Value { } ; $o }
        Mock -ModuleName DeviceInspectorCommon Remove-Item { }
        Mock -ModuleName DeviceInspectorCommon Remove-CimInstance { }
        Mock -ModuleName DeviceInspectorCommon Start-Process { [pscustomobject]@{ ExitCode = 0 } }
        Mock -ModuleName DeviceInspectorCommon Start-Sleep { }
    }
    It 'refuses when the device is busy: <_>' -ForEach @('SalvageWmiRepository', 'ResetWmiRepository', 'DeleteClientNamespace', 'RegisterLibrary', 'CleanMessageQueue', 'DeleteClientCertificate') {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($false, $_, "'a task sequence runs'", $script:strBad)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Stop-Service -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
    }
    It 'does not repair a consistent repository' {
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($false, 'ResetWmiRepository', "''", $script:strOk)
        $objResult.Succeeded | Should -BeTrue
        $objResult.Summary | Should -Match 'Nothing changed'
    }
    It 'changes nothing in a dry run of an inconsistent repository' {
        $objResult = Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($true, 'ResetWmiRepository', "''", $script:strBad)
        ($objResult.Steps -join ' ') | Should -Match 'would run winmgmt /resetrepository'
    }
    It 'keeps the namespace of a client that answers' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Name = 'ccm' } }
        (Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($false, 'DeleteClientNamespace', "''", $script:strOk)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimInstance -Times 0 -Exactly
    }
    It 'reports a broken namespace in a dry run and deletes nothing' {
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Name = 'ccm' } }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance { throw 'invalid class' } -ParameterFilter { $ClassName -eq 'SMS_Client' }
        (Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($true, 'DeleteClientNamespace', "''", $script:strOk)).Summary | Should -Match 'broken'
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-CimInstance -Times 0 -Exactly
    }
    It 'stops no service for an empty message queue' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ 'Local SMS Path' = 'C:\Windows\CCM' } }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Get-ChildItem { }
        (Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($false, 'CleanMessageQueue', "''", $script:strOk)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Stop-Service -Times 0 -Exactly
    }
    It 'starts CcmExec again when a queue file cannot be deleted' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ 'Local SMS Path' = 'C:\Windows\CCM' } }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Get-ChildItem { [pscustomobject]@{ Extension = '.msg'; FullName = 'C:\x.msg' } }
        Mock -ModuleName DeviceInspectorCommon Remove-Item { throw 'locked' }
        (Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($false, 'CleanMessageQueue', "''", $script:strOk)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Start-Service -Times 1 -Exactly
    }
    It 'deletes no certificate when the backup fails' {
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Get-ChildItem { [pscustomobject]@{ PSPath = 'fake' } }
        Mock -ModuleName DeviceInspectorCommon Start-Process { [pscustomobject]@{ ExitCode = 1 } }
        (Invoke-TestBlock -BlockName 'scriptBlockP20Repair' -ArgumentList @($false, 'DeleteClientCertificate', "''", $script:strOk)).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Stop-Service -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-Item -Times 0 -Exactly
    }
}

Describe 'P20 DCOM permission' {
    BeforeAll {
        $objDescriptor = New-Object -TypeName 'System.Security.AccessControl.RawSecurityDescriptor' -ArgumentList 'O:BAG:BAD:(A;;CCDCSW;;;WD)'
        $arrByte = New-Object -TypeName 'byte[]' -ArgumentList $objDescriptor.BinaryLength
        $objDescriptor.GetBinaryForm($arrByte, 0)
        $script:arrP20TestByte = $arrByte
    }
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ MachineLaunchRestriction = $script:arrP20TestByte } } -ParameterFilter { $LiteralPath -eq 'HKLM:\SOFTWARE\Microsoft\Ole' }
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { } -ParameterFilter { $LiteralPath -like '*Policies*' }
        Mock -ModuleName DeviceInspectorCommon Remove-ItemProperty { }
        Mock -ModuleName DeviceInspectorCommon Start-Process { [pscustomobject]@{ ExitCode = 0 } }
    }
    It 'reads the SDDL' {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Dcom' -ArgumentList @($true, 'MachineLaunchRestriction', $false, '')).Sddl | Should -Match '^O:BAG:BAD:'
    }
    It 'deletes nothing in a dry run' {
        (Invoke-TestBlock -BlockName 'scriptBlockP20Dcom' -ArgumentList @($true, 'MachineLaunchRestriction', $true, "''")).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-ItemProperty -Times 0 -Exactly
    }
    It 'refuses when Group Policy sets the value' {
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ MachineLaunchRestriction = 'O:BA' } } -ParameterFilter { $LiteralPath -like '*Policies*' }
        (Invoke-TestBlock -BlockName 'scriptBlockP20Dcom' -ArgumentList @($false, 'MachineLaunchRestriction', $true, "''")).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Remove-ItemProperty -Times 0 -Exactly
    }
}

Describe 'P20 repair public functions' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @('a'); State = 'Consistent'; ExitCode = 0; Text = 't'; Sddl = 'O:BA' } }
    }
    It 'returns the WMI state' {
        (Get-DeviceInspectorWmiRepositoryState -ComputerName 'WS01').State | Should -Be 'Consistent'
    }
    It 'returns three DCOM rows' {
        @(Get-DeviceInspectorDcomPermission -ComputerName 'WS01').Count | Should -Be 3
    }
    It 'returns an action record' {
        (Invoke-DeviceInspectorRepair -ComputerName 'WS01' -Name 'CleanMessageQueue' -DryRun).DryRun | Should -BeTrue
        (Invoke-DeviceInspectorDcomPermissionReset -ComputerName 'WS01' -Name 'MachineAccessRestriction' -DryRun).Action | Should -Be 'Reset MachineAccessRestriction'
    }
}
