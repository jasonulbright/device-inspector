#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# Module\DeviceInspector.P4.Checks.ps1: the read-only checks of the client. No test
# reaches a device: the remote call is mocked.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFeatureFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P4.Checks.ps1'
    $objModule = Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force -PassThru
    . $objModule { . $args[0] } $script:strFeatureFile
    foreach ($strName in 'Get-DeviceInspectorClientCheck', 'ConvertTo-DeviceInspectorClientCheckRow') {
        $objCommand = & $objModule { Get-Command -Name $args[0] -CommandType Function } $strName
        Set-Item -Path ('function:script:{0}' -f $strName) -Value $objCommand.ScriptBlock
    }

    function New-TestFact {
        param([hashtable]$Change = @{})
        $hashtableFact = @{
            Service = @(
                [pscustomobject]@{ Name = 'CcmExec'; State = 'Running'; StartMode = 'Auto' }
                [pscustomobject]@{ Name = 'Winmgmt'; State = 'Running'; StartMode = 'Auto' }
                [pscustomobject]@{ Name = 'BITS'; State = 'Stopped'; StartMode = 'Manual' }
                [pscustomobject]@{ Name = 'wuauserv'; State = 'Stopped'; StartMode = 'Manual' }
                [pscustomobject]@{ Name = 'lppsvc'; State = 'Stopped'; StartMode = 'Manual' }
            )
            TaskState = 'Ready'; TaskLastRun = '2026-12-15T02:00:00Z'; RegistryLastRun = ''
            ClientVersion = '5.00.9146.1009'; DiskSize = [uint64]1000; DiskFree = [uint64]200
            DeviceUtcNow = '2026-12-16T02:00:00Z'; Detail = @()
        }
        foreach ($strKey in $Change.Keys) { $hashtableFact[$strKey] = $Change[$strKey] }
        [pscustomobject]$hashtableFact
    }

    function Get-TestStatus {
        param([object]$Fact, [string]$Id)
        (ConvertTo-DeviceInspectorClientCheckRow -Fact $Fact | Where-Object { $_.Id -eq $Id }).Status
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Read-only guard of the check file' {
    BeforeAll {
        $arrError = $null
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFeatureFile, [ref]$null, [ref]$arrError)
        $script:intParseError = @($arrError).Count
        $script:arrCommandName = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ })
    }

    It 'parses without an error' {
        $script:intParseError | Should -Be 0
    }

    It 'calls no command that changes a device' {
        $arrChange = @($script:arrCommandName | Where-Object { $_ -match '^(Set|New|Remove|Start|Stop|Restart|Invoke|Register|Unregister|Enable|Disable|Clear|Add|Rename|Move|Copy|Out)-' -and $_ -notin 'Set-StrictMode', 'New-Object', 'Invoke-ActionDeviceScript' })
        $arrChange | Should -BeNullOrEmpty
    }
}

Describe 'ConvertTo-DeviceInspectorClientCheckRow' {
    It 'passes every check of a good device' {
        $arrRow = @(ConvertTo-DeviceInspectorClientCheckRow -Fact (New-TestFact))
        $arrRow.Count | Should -Be 16
        @($arrRow | Where-Object { $_.Status -ne 'Passed' }) | Should -BeNullOrEmpty
    }

    It 'fails a stopped client service and a wrong start type' {
        $arrService = @((New-TestFact).Service)
        $arrService[0] = [pscustomobject]@{ Name = 'CcmExec'; State = 'Stopped'; StartMode = 'Disabled' }
        $objFact = New-TestFact -Change @{ Service = $arrService }
        Get-TestStatus -Fact $objFact -Id 'CcmExec.Running' | Should -Be 'Failed'
        Get-TestStatus -Fact $objFact -Id 'CcmExec.StartType' | Should -Be 'Failed'
    }

    It 'fails only the existence check of a missing service' {
        $objFact = New-TestFact -Change @{ Service = @((New-TestFact).Service | Where-Object { $_.Name -ne 'lppsvc' }) }
        $arrRow = @(ConvertTo-DeviceInspectorClientCheckRow -Fact $objFact | Where-Object { $_.Id -like 'lppsvc.*' })
        $arrRow.Count | Should -Be 1
        $arrRow[0].Status | Should -Be 'Failed'
    }

    It 'gives Unknown, not Failed, for facts that were not read' {
        $objFact = New-TestFact -Change @{ Service = $null; TaskState = 'Unknown'; TaskLastRun = ''; ClientVersion = $null; DiskSize = $null }
        $arrRow = @(ConvertTo-DeviceInspectorClientCheckRow -Fact $objFact)
        @($arrRow | Where-Object { $_.Status -ne 'Unknown' }) | Should -BeNullOrEmpty
    }

    It 'rates the last evaluation at <Last> as <Status>' -ForEach @(
        @{ Last = '2026-12-13T02:00:00Z'; Status = 'Passed' }
        @{ Last = '2026-12-12T01:00:00Z'; Status = 'Failed' }
    ) {
        Get-TestStatus -Fact (New-TestFact -Change @{ TaskLastRun = $Last }) -Id 'CcmEval.Recent' | Should -Be $Status
    }

    It 'takes the later of the task time and the registry time' {
        $objFact = New-TestFact -Change @{ TaskLastRun = '2026-12-01T00:00:00Z'; RegistryLastRun = '2026-12-15T00:00:00Z' }
        Get-TestStatus -Fact $objFact -Id 'CcmEval.Recent' | Should -Be 'Passed'
    }

    It 'fails a disabled or missing task' {
        Get-TestStatus -Fact (New-TestFact -Change @{ TaskState = 'Disabled' }) -Id 'CcmEval.Task' | Should -Be 'Failed'
        Get-TestStatus -Fact (New-TestFact -Change @{ TaskState = 'Missing' }) -Id 'CcmEval.Task' | Should -Be 'Failed'
    }

    It 'fails a full system drive' {
        Get-TestStatus -Fact (New-TestFact -Change @{ DiskFree = [uint64]10 }) -Id 'Disk.Free' | Should -Be 'Failed'
    }
}

Describe 'Get-DeviceInspectorClientCheck' {
    It 'gives the rows and the counts' {
        Mock -ModuleName DeviceInspectorCommon -CommandName Invoke-ActionDeviceScript -MockWith { New-TestFact }
        $objCheck = Get-DeviceInspectorClientCheck -ComputerName 'WS01'
        $objCheck.Succeeded | Should -BeTrue
        $objCheck.PassCount | Should -Be 16
        $objCheck.FailCount | Should -Be 0
    }

    It 'gives a result and no exception when the connection fails' {
        Mock -ModuleName DeviceInspectorCommon -CommandName Invoke-ActionDeviceScript -MockWith { throw 'no route' }
        $objCheck = Get-DeviceInspectorClientCheck -ComputerName 'WS01'
        $objCheck.Succeeded | Should -BeFalse
        $objCheck.Detail | Should -Be @('no route')
    }

    It 'refuses a device name with a separator' {
        { Get-DeviceInspectorClientCheck -ComputerName 'a;b' } | Should -Throw
    }
}
