#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# No test reaches a device or an internet service. Every call of a device script block
# mocks each command that changes state.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    # CM01 and CI hosts can lack the Defender cmdlets, so the tests define stand-ins to mock.
    function global:Get-MpComputerStatus { }
    function global:Set-MpPreference { param([bool]$DisableRealtimeMonitoring) $null = $DisableRealtimeMonitoring }

    function Invoke-Block {
        param([string]$BlockName, [object[]]$ArgumentList)
        InModuleScope DeviceInspectorCommon -Parameters @{ BlockName = $BlockName; ArgumentList = $ArgumentList } {
            param($BlockName, $ArgumentList)
            $objBlock = Get-Variable -Name $BlockName -Scope Script -ValueOnly
            & $objBlock @ArgumentList
        }
    }

    function New-FakeStatus {
        param([bool]$RealTime = $true, [bool]$Tamper = $false, $QuickStart = [datetime]'2026-01-01', [bool]$Enabled = $true)
        [pscustomobject]@{ AntivirusEnabled = $Enabled; RealTimeProtectionEnabled = $RealTime; IsTamperProtected = $Tamper; QuickScanStartTime = $QuickStart; FullScanStartTime = 'f' }
    }
}

AfterAll {
    Remove-Item -Path 'function:\Get-MpComputerStatus', 'function:\Set-MpPreference' -ErrorAction SilentlyContinue
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Defender functions' {
    BeforeEach {
        $script:intRead = 0
        Mock -ModuleName DeviceInspectorCommon Start-Sleep { }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Invoke-CimMethod { [pscustomobject]@{ ReturnValue = 0; ProcessId = 7 } }
        Mock -ModuleName DeviceInspectorCommon Set-MpPreference { }
    }

    It 'refuses Off without the confirmation and does not connect' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { }
        $objResult = InModuleScope DeviceInspectorCommon { Set-DeviceInspectorDefenderRealTimeProtection -ComputerName 'WS01' -State Off }
        $objResult.Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 0 -Exactly
    }

    It 'sends the dry run first' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @() } }
        InModuleScope DeviceInspectorCommon {
            (Start-DeviceInspectorDefenderScan -ComputerName 'WS01' -ScanType Full -DryRun).Action | Should -Be 'Defender full scan'
            (Set-DeviceInspectorDefenderRealTimeProtection -ComputerName 'WS01' -State On).Succeeded | Should -BeTrue
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList[0] -eq $true -and $ArgumentList[1] -eq 'Full' }
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList[0] -eq $false -and $ArgumentList[1] -eq $true }
    }

    It 'starts no scan in a dry run or without an active antivirus' {
        Mock -ModuleName DeviceInspectorCommon Get-MpComputerStatus { New-FakeStatus }
        (Invoke-Block scriptBlockDefenderScan @($true, 'Quick')).Succeeded | Should -BeTrue
        Mock -ModuleName DeviceInspectorCommon Get-MpComputerStatus { New-FakeStatus -Enabled $false }
        (Invoke-Block scriptBlockDefenderScan @($false, 'Quick')).Succeeded | Should -BeFalse
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 0 -Exactly
    }

    It 'starts MpCmdRun with scan type 1 and succeeds on a new start time' {
        Mock -ModuleName DeviceInspectorCommon Get-MpComputerStatus { $script:intRead++; New-FakeStatus -QuickStart ([datetime]'2026-01-01').AddMinutes($script:intRead) }
        (Invoke-Block scriptBlockDefenderScan @($false, 'Quick')).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-CimMethod -Times 1 -Exactly -ParameterFilter { $Arguments.CommandLine -like '*MpCmdRun.exe" -Scan -ScanType 1' }
    }

    It 'fails when no new scan start shows' {
        Mock -ModuleName DeviceInspectorCommon Get-MpComputerStatus { New-FakeStatus }
        (Invoke-Block scriptBlockDefenderScan @($false, 'Quick', 0)).Succeeded | Should -BeFalse
    }

    It 'changes nothing: dry run <DryRun>, wanted <Enable>, real time <RealTime>, tamper <Tamper>' -ForEach @(
        @{ DryRun = $true; Enable = $false; RealTime = $true; Tamper = $false; Succeeded = $true }
        @{ DryRun = $false; Enable = $true; RealTime = $true; Tamper = $false; Succeeded = $true }
        @{ DryRun = $false; Enable = $false; RealTime = $true; Tamper = $true; Succeeded = $false }
    ) {
        Mock -ModuleName DeviceInspectorCommon Get-MpComputerStatus { New-FakeStatus -RealTime $RealTime -Tamper $Tamper }
        (Invoke-Block scriptBlockDefenderRealTime @($DryRun, $Enable)).Succeeded | Should -Be $Succeeded
        Should -Invoke -ModuleName DeviceInspectorCommon Set-MpPreference -Times 0 -Exactly
    }

    It 'turns protection off and confirms the new state' {
        Mock -ModuleName DeviceInspectorCommon Get-MpComputerStatus { $script:intRead++; New-FakeStatus -RealTime ($script:intRead -eq 1) }
        (Invoke-Block scriptBlockDefenderRealTime @($false, $false)).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Set-MpPreference -Times 1 -Exactly -ParameterFilter { $DisableRealtimeMonitoring -eq $true }
    }

    It 'fails when the device keeps the old state' {
        Mock -ModuleName DeviceInspectorCommon Get-MpComputerStatus { New-FakeStatus -RealTime $true }
        $objResult = Invoke-Block scriptBlockDefenderRealTime @($false, $false, 0)
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -Match 'kept real-time protection on'
    }
}

Describe 'RuckZuck catalog' {
    BeforeAll {
        $script:strCatalog = '[{"ProductName":"7-Zip","ShortName":"7-Zip","Manufacturer":"Igor Pavlov","ProductVersion":"1.0","Description":"Archiver\u202e [x]","Downloads":5,"Categories":["Compression"],"ProductURL":"https://www.7-zip.org/","IconHash":"1"},{"ProductName":"Bad","ShortName":"bad","ProductURL":"file://c/x","Categories":[]},{"ProductName":""}]'
    }

    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Invoke-RuckZuckCatalogRequest { $script:strCatalog }
        Mock -ModuleName DeviceInspectorCommon Start-RuckZuckBrowser { }
    }

    It 'reads entries as plain text and drops an address that is not a web address' {
        $arrEntry = @(InModuleScope DeviceInspectorCommon { Get-DeviceInspectorRuckZuckCatalog })
        $arrEntry.Count | Should -Be 2
        $arrEntry[0].Description | Should -Be 'Archiver  [x]'
        $arrEntry[0].Downloads | Should -Be 5
        $arrEntry[1].ProductUrl | Should -Be ''
    }

    It 'refuses an answer that is not a catalog' {
        Mock -ModuleName DeviceInspectorCommon Invoke-RuckZuckCatalogRequest { '<html>' }
        { InModuleScope DeviceInspectorCommon { Get-DeviceInspectorRuckZuckCatalog } } | Should -Throw '*not a catalog*'
    }

    It 'searches literally, groups and opens only a web address' {
        InModuleScope DeviceInspectorCommon {
            $arrEntry = @(Get-DeviceInspectorRuckZuckCatalog)
            @(Select-DeviceInspectorRuckZuckPackage -Catalog $arrEntry -Text 'pavlov').Count | Should -Be 1
            @(Select-DeviceInspectorRuckZuckPackage -Catalog $arrEntry -Text '[x]').Count | Should -Be 1
            @(Select-DeviceInspectorRuckZuckPackage -Catalog $arrEntry -Text '*').Count | Should -Be 0
            @(Select-DeviceInspectorRuckZuckPackage -Catalog $arrEntry -Category 'Compression').Count | Should -Be 1
            @(Get-DeviceInspectorRuckZuckCategory -Catalog $arrEntry).Category | Should -Be @('', 'Compression')
            Open-DeviceInspectorRuckZuckProductPage -Package $arrEntry[1] | Should -Be ''
            Open-DeviceInspectorRuckZuckProductPage -Package $arrEntry[0] -DryRun | Should -Be 'https://www.7-zip.org/'
            $null = Open-DeviceInspectorRuckZuckProductPage -Package $arrEntry[0]
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-RuckZuckBrowser -Times 1 -Exactly
    }

    It 'has no command that installs or runs catalog content' {
        $strFile = Join-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -ChildPath 'Module\DeviceInspector.P28.RuckZuck.ps1'
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($strFile, [ref]$null, [ref]$null)
        $arrCommand = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
        foreach ($strCommand in 'Invoke-Expression', 'Invoke-Command', 'msiexec.exe') {
            $arrCommand | Should -Not -Contain $strCommand
        }
    }
}

Describe 'Update functions' {
    BeforeEach {
        $script:strRoot = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path (Join-Path $script:strRoot 'Module')
        Set-Content -LiteralPath (Join-Path $script:strRoot 'Module\DeviceInspectorCommon.psd1') -Value "@{ ModuleVersion = '2026.01.01.0001' }"
        Mock -ModuleName DeviceInspectorCommon Get-SuiteInstallInfo { [pscustomobject]@{ Installed = $false; Version = '' } }
        Mock -ModuleName DeviceInspectorCommon Get-SuiteLatestRelease { [pscustomobject]@{ Version = '2026.01.02.0002'; Url = 'https://example.test/r' } }
        Mock -ModuleName DeviceInspectorCommon Get-SuiteUpdateState { [pscustomobject]@{ Latest = '2026.02.01.0001'; Available = $true; ReleaseUrl = 'u'; Checked = $true; Error = '' } }
        Mock -ModuleName DeviceInspectorCommon Get-SuiteUpdateDownload { 'C:\x\SuiteSetup.exe' }
        Mock -ModuleName DeviceInspectorCommon Start-SuiteUpdateInstaller { 'b' }
    }

    It 'gives a copy that is not in the suite a notice and no install' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            $objState = Get-DeviceInspectorUpdateState -Path $Root
            $objState.Source | Should -Be 'Release'
            $objState.Available | Should -BeTrue
            $objState.CanInstall | Should -BeFalse
            (Install-DeviceInspectorUpdate -Path $Root).Succeeded | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteUpdateDownload -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteLatestRelease -ParameterFilter { $Repo -eq 'jasonulbright/device-inspector' }
    }

    It 'looks nothing up when the automatic check is off or not due' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            (Get-DeviceInspectorUpdateState -Path $Root -Automatic -Enabled $false).Checked | Should -BeFalse
            (Get-DeviceInspectorUpdateState -Path $Root -Automatic -LastCheckUtc ([datetime]::UtcNow.ToString('o'))).Checked | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteLatestRelease -Times 0 -Exactly
    }

    It 'runs the automatic check for a copy outside the suite and gives the time to store' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            $objRun = Invoke-DeviceInspectorAutomaticUpdateCheck -Path $Root -Enabled $true -IntervalHours 24 -LastCheckUtc ''
            $objRun.Ran | Should -BeTrue
            $objRun.State.Available | Should -BeTrue
            $objRun.LastCheckUtc | Should -Match '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteLatestRelease -Times 1 -Exactly
    }

    It 'runs no automatic check when it is off or the interval has not passed' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            $objOff = Invoke-DeviceInspectorAutomaticUpdateCheck -Path $Root -Enabled $false -IntervalHours 24 -LastCheckUtc ''
            $objOff.Ran | Should -BeFalse
            $objOff.LastCheckUtc | Should -Be ''
            $strNow = [datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [cultureinfo]::InvariantCulture)
            (Invoke-DeviceInspectorAutomaticUpdateCheck -Path $Root -Enabled $true -IntervalHours 24 -LastCheckUtc $strNow).Ran | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteLatestRelease -Times 0 -Exactly
    }

    It 'stores no time when the lookup failed, so the next start tries again' {
        Mock -ModuleName DeviceInspectorCommon Get-SuiteLatestRelease { throw 'offline' }
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            $objRun = Invoke-DeviceInspectorAutomaticUpdateCheck -Path $Root -Enabled $true -IntervalHours 24 -LastCheckUtc ''
            $objRun.Ran | Should -BeFalse
            $objRun.State.Error | Should -Not -BeNullOrEmpty
            $objRun.LastCheckUtc | Should -Be ''
        }
    }

    It 'leaves the automatic check to the suite in a suite install' {
        Mock -ModuleName DeviceInspectorCommon Get-SuiteInstallInfo { [pscustomobject]@{ Installed = $true; Version = '2026.01.01.0001' } }
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            (Invoke-DeviceInspectorAutomaticUpdateCheck -Path $Root -Enabled $true -IntervalHours 24 -LastCheckUtc '').Ran | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteLatestRelease -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteUpdateState -Times 0 -Exactly
    }

    It 'downloads nothing in a dry run, and installs a suite update after the checks' {
        Mock -ModuleName DeviceInspectorCommon Get-SuiteInstallInfo { [pscustomobject]@{ Installed = $true; Version = '2026.01.01.0001' } }
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            $objDry = Install-DeviceInspectorUpdate -Path $Root -DryRun
            $objDry.Succeeded | Should -BeTrue
            $objDry.MustClose | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Get-SuiteUpdateDownload -Times 0 -Exactly
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            (Install-DeviceInspectorUpdate -Path $Root).MustClose | Should -BeTrue
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-SuiteUpdateInstaller -Times 1 -Exactly
    }

    It 'starts nothing when the check of the installer fails' {
        Mock -ModuleName DeviceInspectorCommon Get-SuiteInstallInfo { [pscustomobject]@{ Installed = $true; Version = '2026.01.01.0001' } }
        Mock -ModuleName DeviceInspectorCommon Get-SuiteUpdateDownload { throw 'Signature is NotSigned' }
        InModuleScope DeviceInspectorCommon -Parameters @{ Root = $script:strRoot } {
            param($Root)
            $objResult = Install-DeviceInspectorUpdate -Path $Root
            $objResult.Succeeded | Should -BeFalse
            @($objResult.Detail) | Should -Be @('Signature is NotSigned')
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-SuiteUpdateInstaller -Times 0 -Exactly
    }
}
