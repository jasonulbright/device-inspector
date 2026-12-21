#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# No test reaches a device or starts a program.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P12.RemoteControl.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    function New-FakeRead {
        param ($PolicyCount = 1, $Enabled = $true, $AccessLevel = 2, $PermissionRequired = $true, $UnattendedAllowed = $true, $ServiceState = 'Running', $UserSignedIn = $true)
        [pscustomobject]@{
            PolicyCount = $PolicyCount; Enabled = $Enabled; AccessLevel = $AccessLevel; PermissionRequired = $PermissionRequired
            UnattendedAllowed = $UnattendedAllowed; ServiceState = $ServiceState; UserSignedIn = $UserSignedIn; Detail = @()
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Remote control file' {
    It 'changes nothing on a device and starts a program in one helper only' {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$null)
        $arrCommand = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
        foreach ($strCommand in 'Invoke-CimMethod', 'Set-CimInstance', 'Remove-CimInstance', 'Set-ItemProperty', 'Start-Service', 'Invoke-Command', 'Invoke-Expression') {
            $arrCommand | Should -Not -Contain $strCommand
        }
        # The one helper is Start-InspectorProcess (P29): it starts the viewer with the signed-in account or with the alternate credential.
        @($arrCommand | Where-Object { $_ -eq 'Start-Process' }).Count | Should -Be 0
        @($arrCommand | Where-Object { $_ -eq 'Start-InspectorProcess' }).Count | Should -Be 1
    }
}

Describe 'Get-DeviceInspectorRemoteViewer' {
    It 'finds the viewer next to the console module' {
        $strBin = Join-Path -Path $TestDrive -ChildPath 'bin'
        $null = New-Item -ItemType Directory -Path (Join-Path $strBin 'i386') -Force
        Set-Content -LiteralPath (Join-Path $strBin 'i386\CmRcViewer.exe') -Value 'x'
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { Join-Path $strBin 'ConfigurationManager.psd1' }
        InModuleScope DeviceInspectorCommon {
            $objViewer = Get-DeviceInspectorRemoteViewer
            $objViewer.Available | Should -BeTrue
            $objViewer.Path | Should -BeLike '*\bin\i386\CmRcViewer.exe'
        }
    }

    It 'says that the console is missing' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { $null }
        InModuleScope DeviceInspectorCommon {
            $objViewer = Get-DeviceInspectorRemoteViewer
            $objViewer.Available | Should -BeFalse
            $objViewer.Message | Should -BeLike '*console is not installed*'
        }
    }

    It 'says that the viewer file is missing' {
        Mock -ModuleName DeviceInspectorCommon Resolve-ConfigurationManagerModulePath { Join-Path $TestDrive 'none\ConfigurationManager.psd1' }
        InModuleScope DeviceInspectorCommon {
            (Get-DeviceInspectorRemoteViewer).Message | Should -BeLike '*CmRcViewer.exe is missing.'
        }
    }
}

Describe 'Get-DeviceInspectorRemoteControlStatus' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceInspectorRemoteViewer { [pscustomobject]@{ Available = $true; Path = 'C:\c\CmRcViewer.exe'; Version = '1'; Message = '' } }
    }

    It 'allows the start and reports the consent setting <Required>' -ForEach @(
        @{ Required = $true; Text = 'The signed-in user must approve the session.' }
        @{ Required = $false; Text = 'The client settings do not require the approval of the user.' }
    ) {
        $objRead = New-FakeRead -PermissionRequired $Required
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { $objRead }
        InModuleScope DeviceInspectorCommon -Parameters @{ Text = $Text } {
            param($Text)
            $objStatus = Get-DeviceInspectorRemoteControlStatus -ComputerName 'WS01'
            $objStatus.CanLaunch | Should -BeTrue
            $objStatus.Consent | Should -Be $Text
            $objStatus.Notes.Count | Should -Be 0
        }
    }

    It 'blocks on <Name>' -ForEach @(
        @{ Name = 'remote control off'; Change = @{ Enabled = $false }; Text = '*turned off*' }
        @{ Name = 'No Access'; Change = @{ AccessLevel = 0 }; Text = '*No Access*' }
    ) {
        $objRead = New-FakeRead @Change
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { $objRead }
        InModuleScope DeviceInspectorCommon -Parameters @{ Text = $Text } {
            param($Text)
            $objStatus = Get-DeviceInspectorRemoteControlStatus -ComputerName 'WS01'
            $objStatus.CanLaunch | Should -BeFalse
            $objStatus.BlockReason | Should -BeLike $Text
        }
    }

    It 'does not block on <Name>' -ForEach @(
        @{ Name = 'view only'; Change = @{ AccessLevel = 1 }; Text = '*View Only*' }
        @{ Name = 'no signed-in user'; Change = @{ UnattendedAllowed = $false; UserSignedIn = $false }; Text = '*No desktop session*' }
        @{ Name = 'a stopped service'; Change = @{ ServiceState = 'Stopped' }; Text = '*Stopped*' }
        @{ Name = 'a missing service'; Change = @{ ServiceState = 'Not installed' }; Text = '*(CmRcService) is not installed*' }
        @{ Name = 'unreadable settings'; Change = @{ PolicyCount = 0; Enabled = $null; AccessLevel = $null; PermissionRequired = $null; UnattendedAllowed = $null }; Text = '*cannot be read*' }
    ) {
        $objRead = New-FakeRead @Change
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { $objRead }
        InModuleScope DeviceInspectorCommon -Parameters @{ Text = $Text } {
            param($Text)
            $objStatus = Get-DeviceInspectorRemoteControlStatus -ComputerName 'WS01'
            $objStatus.CanLaunch | Should -BeTrue
            ($objStatus.Notes -join ' ') | Should -BeLike $Text
        }
    }

    It 'allows the start when the device does not answer over WinRM' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'WinRM cannot complete the operation.' }
        InModuleScope DeviceInspectorCommon {
            $objStatus = Get-DeviceInspectorRemoteControlStatus -ComputerName 'WS01'
            $objStatus.CanLaunch | Should -BeTrue
            $objStatus.SettingsRead | Should -BeFalse
            $objStatus.Detail[0] | Should -BeLike '*WinRM cannot*'
        }
    }

    It 'blocks when there is no viewer' {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceInspectorRemoteViewer { [pscustomobject]@{ Available = $false; Path = ''; Version = ''; Message = 'no console' } }
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { New-FakeRead }
        InModuleScope DeviceInspectorCommon {
            (Get-DeviceInspectorRemoteControlStatus -ComputerName 'WS01').BlockReason | Should -Be 'no console'
        }
    }

    It 'rejects the device name <Name>' -ForEach @(
        @{ Name = '/?' }, @{ Name = '-WS01' }, @{ Name = 'WS01 \\evil' }, @{ Name = 'WS01"' }, @{ Name = "WS01`n" }, @{ Name = '' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            param($Name)
            { Get-DeviceInspectorRemoteControlStatus -ComputerName $Name } | Should -Throw
            { Start-DeviceInspectorRemoteControl -ComputerName $Name } | Should -Throw
            { Start-DeviceInspectorRemoteControl -ComputerName 'WS01' -SiteServer $Name } | Should -Throw
        }
    }
}

Describe 'Start-DeviceInspectorRemoteControl' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceInspectorRemoteViewer { [pscustomobject]@{ Available = $true; Path = 'C:\c\CmRcViewer.exe'; Version = '1'; Message = '' } }
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { New-FakeRead }
        Mock -ModuleName DeviceInspectorCommon Start-RemoteViewerProcess { [pscustomobject]@{ ProcessId = 42; Exited = $false; ExitCode = $null } }
    }

    It 'starts nothing on a dry run' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Start-DeviceInspectorRemoteControl -ComputerName 'WS01' -SiteServer 'sms01' -DryRun
            $objResult.Succeeded | Should -BeTrue
            $objResult.Mode | Should -Be 'DRY RUN'
            ($objResult.Steps -join "`n") | Should -BeLike '*would start: "C:\c\CmRcViewer.exe" WS01 \\sms01*'
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-RemoteViewerProcess -Times 0 -Exactly
    }

    It 'starts the viewer with the device and the site server only' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Start-DeviceInspectorRemoteControl -ComputerName 'WS01' -SiteServer 'sms01'
            $objResult.Succeeded | Should -BeTrue
            $objResult.Summary | Should -BeLike '*process 42*'
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-RemoteViewerProcess -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'C:\c\CmRcViewer.exe' -and $ArgumentList.Count -eq 2 -and $ArgumentList[0] -eq 'WS01' -and $ArgumentList[1] -eq '\\sms01'
        }
    }

    It 'starts without a site server and says so' {
        InModuleScope DeviceInspectorCommon {
            $objResult = Start-DeviceInspectorRemoteControl -ComputerName 'WS01'
            ($objResult.Steps -join ' ') | Should -BeLike '*no status messages*'
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-RemoteViewerProcess -Times 1 -Exactly -ParameterFilter { $ArgumentList.Count -eq 1 }
    }

    It 'starts nothing when the client settings block' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { New-FakeRead -Enabled $false }
        InModuleScope DeviceInspectorCommon {
            $objResult = Start-DeviceInspectorRemoteControl -ComputerName 'WS01'
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*turned off*'
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-RemoteViewerProcess -Times 0 -Exactly
    }

    It 'fails when the viewer closes at once' {
        Mock -ModuleName DeviceInspectorCommon Start-RemoteViewerProcess { [pscustomobject]@{ ProcessId = 42; Exited = $true; ExitCode = 3 } }
        InModuleScope DeviceInspectorCommon {
            $objResult = Start-DeviceInspectorRemoteControl -ComputerName 'WS01'
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*exit code 3*'
        }
    }

    It 'keeps the exception text out of the summary when the start fails' {
        Mock -ModuleName DeviceInspectorCommon Start-RemoteViewerProcess { throw 'raw reason' }
        InModuleScope DeviceInspectorCommon {
            $objResult = Start-DeviceInspectorRemoteControl -ComputerName 'WS01'
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -Not -BeLike '*raw reason*'
            ($objResult.Detail -join ' ') | Should -BeLike '*raw reason*'
        }
    }
}

Describe 'Get-DeviceInspectorRemoteControlLastLaunch' {
    It 'returns the last real start of the device from the action log' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Log = (Join-Path $TestDrive 'actions.log') } {
            param($Log)
            Get-DeviceInspectorRemoteControlLastLaunch -Path $Log | Should -BeNullOrEmpty
            foreach ($arrValue in @(@('WS01', $false, 'one'), @('WS02', $false, 'two'), @('WS01', $true, 'dry'))) {
                $objRecord = New-DeviceInspectorActionRecord -Action 'Remote Control' -ComputerName $arrValue[0] -DryRun $arrValue[1] -Succeeded $true -Summary $arrValue[2] -Steps @()
                $null = Write-DeviceInspectorActionLog -Path $Log -Result $objRecord
            }
            (Get-DeviceInspectorRemoteControlLastLaunch -Path $Log).Summary | Should -Be 'two'
            (Get-DeviceInspectorRemoteControlLastLaunch -Path $Log -ComputerName 'ws01').Summary | Should -Be 'one'
            Get-DeviceInspectorRemoteControlLastLaunch -Path $Log -ComputerName 'WS09' | Should -BeNullOrEmpty
        }
    }
}
