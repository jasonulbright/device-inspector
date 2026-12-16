#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Turn on WinRM over DCOM (Module\DeviceInspector.P10.WinRm.ps1). No test reaches a
# device. The device script runs with stand-ins for the service, firewall and remoting
# cmdlets, on registry keys under a test key that the test makes and removes.
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'Stand-ins for the device script.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseSupportsShouldProcess', '', Justification = 'Stand-ins have the parameters of the real cmdlets.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidAssignmentToAutomaticVariable', '', Justification = 'The stand-in has the Profile parameter of Set-NetFirewallRule.')]
param ()

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Names and command line' {
    It 'rejects the computer name <Name>' -ForEach @(@{ Name = 'a b' }, @{ Name = 'x;calc' }, @{ Name = 'a$(1)' }, @{ Name = '' }) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            { Enable-DeviceInspectorWinRm -ComputerName $Name -DryRun } | Should -Throw
        }
    }

    It 'takes no command or script from a caller' {
        InModuleScope DeviceInspectorCommon {
            foreach ($strName in 'Enable-DeviceInspectorWinRm', 'Restore-DeviceInspectorWinRm') {
                $arrParameter = @((Get-Command $strName).Parameters.Keys | Where-Object { $_ -notin [System.Management.Automation.PSCmdlet]::CommonParameters })
                ($arrParameter | Sort-Object) -join ',' | Should -Be 'ComputerName,Credential,DryRun,ExpectedDeviceId,TimeoutSeconds'
            }
        }
    }

    It 'builds a command line under the Windows limit for <Operation>' -ForEach @(@{ Operation = 'Enable' }, @{ Operation = 'Restore' }) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Operation = $Operation } {
            $strLine = Get-WinRmCommandLine -Operation $Operation -RunId ([guid]::NewGuid()) -WindowsDirectory 'C:\Windows'
            $strLine.Length | Should -BeLessThan 32000
            $strText = [System.Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($strLine -split ' ')[-1]))
            $arrError = $null
            $null = [System.Management.Automation.Language.Parser]::ParseInput($strText, [ref]$null, [ref]$arrError)
            @($arrError).Count | Should -Be 0
            $strText | Should -BeLike ("`$strOperation='{0}'*" -f $Operation)
        }
    }
}

Describe 'Guards of Enable and Restore' {
    BeforeEach {
        InModuleScope DeviceInspectorCommon {
            $script:objState = [pscustomobject]@{
                Name = 'WS01'; DeviceId = 'WS01|1111'; WindowsDirectory = 'C:\Windows'; ServiceState = 'Stopped'; ServiceStartMode = 'Manual'
                Listeners = @(); FirewallRules = @(); PolicyRefuses = $false; HasRecord = $false
            }
                    Mock Test-InspectorLocalComputer { $false }
                    Mock New-WinRmDcomSession { 'session' }
                    Mock Read-WinRmDeviceState { $script:objState }
                    Mock Test-DeviceInspectorWinRm { [pscustomobject]@{ Answers = $false } }
                    Mock Invoke-WinRmRegistryMethod { }
                    Mock Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; ProcessId = 42 } }
                    Mock Wait-WinRmDeviceResult { [pscustomobject]@{ Code = 'Enabled'; Steps = @('done'); Error = '' } }
        }
    }

    It 'starts nothing in a dry run and gives the device ID' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Enable-DeviceInspectorWinRm -ComputerName 'ws01.contoso.com' -DryRun
            $objResult.Succeeded | Should -BeTrue
            $objResult.Mode | Should -Be 'DRY RUN'
            $objResult.DeviceId | Should -Be 'WS01|1111'
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'refuses when <Case>' -ForEach @(
        @{ Case = 'no device ID is given'; Id = ''; Property = 'HasRecord'; Value = $false; Answers = $false; Like = 'Do a dry run first*' }
        @{ Case = 'the device changed'; Id = 'WS01|2222'; Property = 'HasRecord'; Value = $false; Answers = $false; Like = '*not the one of the dry run*' }
        @{ Case = 'another computer answers the name'; Id = 'WS01|1111'; Property = 'Name'; Value = 'WS99'; Answers = $false; Like = 'The computer that answered is WS99*' }
        @{ Case = 'WinRM answers'; Id = 'WS01|1111'; Property = 'HasRecord'; Value = $false; Answers = $true; Like = 'WinRM already answers*' }
        @{ Case = 'Group Policy does not allow it'; Id = 'WS01|1111'; Property = 'PolicyRefuses'; Value = $true; Answers = $false; Like = 'Group Policy*' }
        @{ Case = 'the service is disabled'; Id = 'WS01|1111'; Property = 'ServiceStartMode'; Value = 'Disabled'; Answers = $false; Like = '*is disabled*' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Id = $Id; Property = $Property; Value = $Value; Answers = $Answers; Like = $Like } {
            $script:objState.$Property = $Value
            $script:boolAnswers = $Answers
            Mock Test-DeviceInspectorWinRm { [pscustomobject]@{ Answers = $script:boolAnswers } }
            $objResult = Enable-DeviceInspectorWinRm -ComputerName 'WS01' -ExpectedDeviceId $Id
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike $Like
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'refuses when the device shows WinRM on but it cannot be reached' {
        InModuleScope DeviceInspectorCommon {
            $script:objState.ServiceState = 'Running'
            $script:objState.Listeners = @('*+HTTP')
            $script:objState.FirewallRules = @('WINRM-HTTP-In-TCP')
            (Enable-DeviceInspectorWinRm -ComputerName 'WS01' -ExpectedDeviceId 'WS01|1111').Summary | Should -BeLike '*cannot reach it*'
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }

    It 'refuses this computer before it connects' {
        InModuleScope DeviceInspectorCommon {
            Mock Test-InspectorLocalComputer { $true }
            (Enable-DeviceInspectorWinRm -ComputerName 'localhost' -DryRun).Succeeded | Should -BeFalse
            Should -Invoke New-WinRmDcomSession -Times 0 -Exactly
        }
    }

    It 'keeps the reason of a failed DCOM read out of the summary' {
        InModuleScope DeviceInspectorCommon {
            Mock New-WinRmDcomSession { throw 'RPC text' }
            $objResult = Enable-DeviceInspectorWinRm -ComputerName 'WS01' -DryRun
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -Not -BeLike '*RPC text*'
            $objResult.Detail -join ' ' | Should -BeLike '*RPC text*'
        }
    }

    It 'reports <Code> from the device as <Succeeded>' -ForEach @(
        @{ Code = 'RolledBack'; Succeeded = $false }, @{ Code = 'RollbackFailed'; Succeeded = $false }, @{ Code = 'Failed'; Succeeded = $false }, @{ Code = 'Enabled'; Succeeded = $true }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Code = $Code; Succeeded = $Succeeded } {
            $script:strCode = $Code
            $script:intTest = 0
            Mock Wait-WinRmDeviceResult { [pscustomobject]@{ Code = $script:strCode; Steps = @(); Error = '' } }
            Mock Test-DeviceInspectorWinRm { $script:intTest++; [pscustomobject]@{ Answers = ($script:intTest -gt 1) } }
            (Enable-DeviceInspectorWinRm -ComputerName 'WS01' -ExpectedDeviceId 'WS01|1111').Succeeded | Should -Be $Succeeded
        }
    }

    It 'does not call a run a success when no result comes' {
        InModuleScope DeviceInspectorCommon {
            Mock Wait-WinRmDeviceResult { $null }
            $objResult = Enable-DeviceInspectorWinRm -ComputerName 'WS01' -ExpectedDeviceId 'WS01|1111'
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*not known*'
        }
    }

    It 'says that a failed restore can be partial' {
        InModuleScope DeviceInspectorCommon {
            $script:objState.HasRecord = $true
            Mock Wait-WinRmDeviceResult { [pscustomobject]@{ Code = 'Failed'; Steps = @(); Error = 'x' } }
            (Restore-DeviceInspectorWinRm -ComputerName 'WS01' -ExpectedDeviceId 'WS01|1111').Summary | Should -BeLike '*partly back*'
        }
    }

    It 'restores only when the device has a record' {
        InModuleScope DeviceInspectorCommon {
            (Restore-DeviceInspectorWinRm -ComputerName 'WS01' -DryRun).Succeeded | Should -BeFalse
            $script:objState.HasRecord = $true
            (Restore-DeviceInspectorWinRm -ComputerName 'WS01' -DryRun).Succeeded | Should -BeTrue
            Should -Invoke Invoke-CimMethod -Times 0 -Exactly
        }
    }
}

Describe 'Device script' {
    BeforeAll {
        $script:strRoot = 'SOFTWARE\DeviceInspectorTest-P10'
        $script:objHive = [Microsoft.Win32.Registry]::LocalMachine
        $script:boolAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

        # Runs the device script on the test key. The stand-ins change only $script:dev
        # and keys under the test key.
        function Invoke-DeviceScript {
            param ([string]$Operation, [switch]$FailEnable, [switch]$FailRule)
            $strText = (. (Get-Module DeviceInspectorCommon) { $script:scriptBlockChangeWinRm }).ToString()
            $strText = $strText.Replace("'SOFTWARE\DeviceInspector\WinRM'", "'$($script:strRoot)\State'")
            $strText = $strText.Replace("'SOFTWARE\Microsoft\Windows\CurrentVersion\WSMAN'", "'$($script:strRoot)\WSMAN'")
            $strText = $strText.Replace("'SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'", "'$($script:strRoot)\System'")
            $strText = $strText.Replace("'SYSTEM\CurrentControlSet\Services\WinRM'", "'$($script:strRoot)\Svc'")
            $strText = $strText.Replace('Global\DeviceInspectorWinRm', 'Local\DeviceInspectorWinRmTest')
            & {
                param($strOperation, $strRunId, $strText, $boolFail, $boolFailRule)
                function Get-CimInstance { param($ClassName, $Filter) [pscustomobject]@{ State = $script:dev.State; StartMode = $script:dev.Start } }
                function Get-Service { param($Name) [pscustomobject]@{ Status = $script:dev.State } }
                function Stop-Service { param($Name, [switch]$Force) $script:dev.State = 'Stopped' }
                function Start-Service { param($Name) $script:dev.State = 'Running' }
                function Set-Service { param($Name, $StartupType) $script:dev.Start = @{ Automatic = 'Auto'; Manual = 'Manual'; Disabled = 'Disabled' }[$StartupType] }
                function Get-NetFirewallRule { param($Name) @($script:dev.Rules.Values | Where-Object { $_.Name -like $Name }) }
                function Get-NetFirewallAddressFilter { process { [pscustomobject]@{ RemoteAddress = $_.Address } } }
                function Disable-NetFirewallRule { param($Name) $script:dev.Rules[$Name].Enabled = 'False' }
                function Set-NetFirewallRule { param($Name, $Enabled, $Profile, $RemoteAddress) if ($boolFailRule) { throw 'access denied' }; $script:dev.Rules[$Name].Enabled = $Enabled; $script:dev.Rules[$Name].Profile = $Profile -join ', '; $script:dev.Rules[$Name].Address = @($RemoteAddress) }
                function Enable-PSRemoting {
                    param([switch]$Force, [switch]$Confirm)
                    $script:dev.State = 'Running'
                    $script:dev.Start = 'Auto'
                    $script:dev.Rules['WINRM-A'].Enabled = 'True'
                    $script:dev.Rules['WINRM-A'].Address = @('Any')
                    $script:dev.Rules['WINRM-NEW'] = [pscustomobject]@{ Name = 'WINRM-NEW'; Enabled = 'True'; Profile = 'Domain'; Address = @('Any') }
                    $objKey = $script:objHive.CreateSubKey("$($script:strRoot)\WSMAN\Listener\*+HTTP"); $objKey.SetValue('Port', 5985, 'DWord'); $objKey.Close()
                    $objKey = $script:objHive.CreateSubKey("$($script:strRoot)\WSMAN\Plugin\Microsoft.PowerShell"); $objKey.SetValue('ConfigXML', '<new/>'); $objKey.Close()
                    $objKey = $script:objHive.CreateSubKey("$($script:strRoot)\System"); $objKey.SetValue('LocalAccountTokenFilterPolicy', 1, 'DWord'); $objKey.Close()
                    if ($boolFail) { throw 'public network' }
                }
                . ([scriptblock]::Create($strText))
            } $Operation 'run1' $strText $FailEnable.IsPresent $FailRule.IsPresent
            $objKey = $script:objHive.OpenSubKey("$($script:strRoot)\State")
            $objResult = [string]$objKey.GetValue('Result') | ConvertFrom-Json
            $script:boolRecord = $null -ne $objKey.GetValue('Snapshot')
            $objKey.Close()
            $objResult
        }

        function Get-TestConfig {
            $objKey = $script:objHive.OpenSubKey("$($script:strRoot)\WSMAN\Plugin\Microsoft.PowerShell")
            $objKey.GetValue('ConfigXML')
            $objKey.Close()
        }
    }

    BeforeEach {
        $script:dev = @{ State = 'Stopped'; Start = 'Manual'; Rules = @{ 'WINRM-A' = [pscustomobject]@{ Name = 'WINRM-A'; Enabled = 'False'; Profile = 'Domain, Private'; Address = @('LocalSubnet') } } }
        if ($script:boolAdmin) {
            $script:objHive.DeleteSubKeyTree($script:strRoot, $false)
            foreach ($strKey in 'WSMAN\Listener', 'WSMAN\Service', 'System', 'Svc') { $script:objHive.CreateSubKey("$($script:strRoot)\$strKey").Close() }
            $objKey = $script:objHive.CreateSubKey("$($script:strRoot)\WSMAN\Plugin\Microsoft.PowerShell")
            $objKey.SetValue('ConfigXML', '<old/>')
            $objKey.Close()
        }
    }

    AfterAll {
        if ($script:boolAdmin) { $script:objHive.DeleteSubKeyTree($script:strRoot, $false) }
    }

    It 'records the state, turns on, and restores exactly' {
        if (-not $script:boolAdmin) { Set-ItResult -Skipped -Because 'needs an elevated session' }
        else {
            (Invoke-DeviceScript -Operation Enable).Code | Should -Be 'Enabled'
            $script:boolRecord | Should -BeTrue
            (Invoke-DeviceScript -Operation Restore).Code | Should -Be 'Restored'
            $script:boolRecord | Should -BeFalse
            $script:dev.State | Should -Be 'Stopped'
            $script:dev.Start | Should -Be 'Manual'
            $script:dev.Rules['WINRM-A'].Enabled | Should -Be 'False'
            $script:dev.Rules['WINRM-A'].Address | Should -Be 'LocalSubnet'
            $script:dev.Rules['WINRM-NEW'].Enabled | Should -Be 'False'
            Get-TestConfig | Should -Be '<old/>'
            $script:objHive.OpenSubKey("$($script:strRoot)\WSMAN\Listener\*+HTTP") | Should -BeNullOrEmpty
            $script:objHive.OpenSubKey("$($script:strRoot)\System").GetValue('LocalAccountTokenFilterPolicy') | Should -BeNullOrEmpty
        }
    }

    It 'puts the state back at once when the turn on fails' {
        if (-not $script:boolAdmin) { Set-ItResult -Skipped -Because 'needs an elevated session' }
        else {
            $objResult = Invoke-DeviceScript -Operation Enable -FailEnable
            $objResult.Code | Should -Be 'RolledBack'
            $objResult.Error | Should -BeLike '*public network*'
            $script:boolRecord | Should -BeFalse
            $script:dev.State | Should -Be 'Stopped'
            Get-TestConfig | Should -Be '<old/>'
        }
    }

    It 'keeps the first record when a second run comes' {
        if (-not $script:boolAdmin) { Set-ItResult -Skipped -Because 'needs an elevated session' }
        else {
            $null = Invoke-DeviceScript -Operation Enable
            $null = Invoke-DeviceScript -Operation Enable
            $null = Invoke-DeviceScript -Operation Restore
            $script:dev.Start | Should -Be 'Manual'
            Get-TestConfig | Should -Be '<old/>'
        }
    }

    It 'restores the service when a recorded firewall rule is gone' {
        if (-not $script:boolAdmin) { Set-ItResult -Skipped -Because 'needs an elevated session' }
        else {
            $null = Invoke-DeviceScript -Operation Enable
            $script:dev.Rules.Remove('WINRM-A')
            $objResult = Invoke-DeviceScript -Operation Restore
            $objResult.Code | Should -Be 'Restored'
            $objResult.Steps -join ' ' | Should -BeLike '*WINRM-A is not on the device*'
            $script:dev.Start | Should -Be 'Manual'
            $script:dev.State | Should -Be 'Stopped'
            $script:boolRecord | Should -BeFalse
        }
    }

    It 'restores the service and keeps the record when a firewall rule fails' {
        if (-not $script:boolAdmin) { Set-ItResult -Skipped -Because 'needs an elevated session' }
        else {
            $null = Invoke-DeviceScript -Operation Enable
            $objResult = Invoke-DeviceScript -Operation Restore -FailRule
            $objResult.Code | Should -Be 'Failed'
            $objResult.Error | Should -BeLike '*access denied*'
            $script:dev.Start | Should -Be 'Manual'
            $script:boolRecord | Should -BeTrue
        }
    }

    It 'says that there is no record' {
        if (-not $script:boolAdmin) { Set-ItResult -Skipped -Because 'needs an elevated session' }
        else {
            (Invoke-DeviceScript -Operation Restore).Code | Should -Be 'NoRecord'
        }
    }
}
