#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# No test reaches a device. One test runs sections of the read block on this computer.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P25.WorkstationReport.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
    # The module does not dot-source the file yet. Load it into the module scope.
    . (Get-Module -Name DeviceInspectorCommon) { . $args[0] } $script:strFile

    function New-FakeReport {
        [pscustomobject]@{
            ComputerName = 'WS01'; CollectedAt = '2026-01-02T03:04:05Z'; Reached = $true; Message = ''
            Sections = @(
                [pscustomobject]@{ Key = 'Identity'; Title = 'Identity'; Status = 'OK'; Rows = @([pscustomobject]@{ Name = 'Model'; Value = '<b>&' }) }
                [pscustomobject]@{ Key = 'Tpm'; Title = 'TPM'; Status = 'Failed'; Rows = @() }
                [pscustomobject]@{ Key = 'VendorUpdates'; Title = 'Vendor updates'; Status = 'Not read'; Rows = @() }
            )
            Detail = @('TPM: secret raw reason')
        }
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Workstation report device block' {
    It 'runs no command that changes the device' {
        $strBlock = InModuleScope DeviceInspectorCommon { $script:scriptBlockWorkstationReport.ToString() }
        $objAst = [System.Management.Automation.Language.Parser]::ParseInput($strBlock, [ref]$null, [ref]$null)
        $arrCommand = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() } | Where-Object { $_ })
        foreach ($strCommand in $arrCommand) {
            $strCommand | Should -BeIn @('Get-CimInstance', 'Invoke-CimMethod', 'Get-ItemProperty', 'Get-ChildItem', 'Get-MpComputerStatus', 'Get-NetFirewallProfile', 'Get-WinEvent', 'Get-Date', 'Test-Path', 'New-Object', 'Where-Object', 'ForEach-Object', 'Sort-Object', 'Select-Object')
        }
        @($arrCommand | Where-Object { $_ -eq 'Invoke-CimMethod' }).Count | Should -Be 1
        $strBlock | Should -Match "-MethodName 'DetermineIfRebootPending'"
        $strBlock | Should -Not -Match 'RecoveryPassword|GetKeyProtector'
    }

    It 'reads the sections of this computer and keeps a failed section alone' {
        InModuleScope DeviceInspectorCommon {
            $arrResult = @(& $script:scriptBlockWorkstationReport @('Identity', 'OperatingSystem', 'Hardware', 'Uptime', 'InstalledSoftware', 'Nothing') 3 1)
            $arrResult.Count | Should -Be 5
            foreach ($objResult in $arrResult) { $objResult.Error | Should -BeNullOrEmpty }
            ($arrResult | Where-Object { $_.Key -eq 'InstalledSoftware' }).Rows.Count | Should -BeLessOrEqual 4
            Mock Get-CimInstance { throw 'broken' }
            $arrFailed = @(& $script:scriptBlockWorkstationReport @('Identity', 'PendingRestart') 1 1)
            $arrFailed[0].Error | Should -Be 'broken'
            $arrFailed[1].Error | Should -Not -Be 'broken'
        }
    }
}

Describe 'Get-DeviceInspectorReportSection' {
    It 'hides the sections of the settings file and of the parameter' {
        $strSettings = Join-Path -Path $TestDrive -ChildPath 'report.json'
        Set-Content -LiteralPath $strSettings -Value '{"workstationReport":{"hidden":["Tpm"]}}'
        InModuleScope DeviceInspectorCommon -Parameters @{ Settings = $strSettings } {
            param($Settings)
            $arrSection = @(Get-DeviceInspectorReportSection -SettingsPath $Settings -HiddenSection 'Firewall')
            $arrSection.Count | Should -Be 18
            @($arrSection | Where-Object { -not $_.Shown } | ForEach-Object { $_.Key }) | Should -Be @('Tpm', 'Firewall')
        }
    }

    It 'throws a fixed message for a broken settings file' {
        $strSettings = Join-Path -Path $TestDrive -ChildPath 'broken.json'
        Set-Content -LiteralPath $strSettings -Value '{ nope'
        InModuleScope DeviceInspectorCommon -Parameters @{ Settings = $strSettings } {
            param($Settings)
            { Get-DeviceInspectorReportSection -SettingsPath $Settings } | Should -Throw '*not valid JSON*'
        }
    }
}

Describe 'Get-DeviceInspectorWorkstationReport' {
    It 'does not read a hidden section and marks a failed section' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript {
            [pscustomobject]@{ Key = 'Identity'; Rows = @([pscustomobject]@{ Name = 'Model'; Value = 'M1' }); Error = '' }
            [pscustomobject]@{ Key = 'OperatingSystem'; Rows = @(); Error = 'raw reason' }
        }
        InModuleScope DeviceInspectorCommon {
            $objReport = Get-DeviceInspectorWorkstationReport -ComputerName 'WS01' -HiddenSection 'Tpm' -VendorUpdate @([pscustomobject]@{ Name = 'BIOS'; Value = '1.2' })
            $objReport.Reached | Should -BeTrue
            $objReport.Sections.Count | Should -Be 17
            ($objReport.Sections | Where-Object { $_.Key -eq 'Identity' }).Rows[0].Value | Should -Be 'M1'
            ($objReport.Sections | Where-Object { $_.Key -eq 'OperatingSystem' }).Status | Should -Be 'Failed'
            ($objReport.Sections | Where-Object { $_.Key -eq 'VendorUpdates' }).Rows[0].Name | Should -Be 'BIOS'
            ($objReport.Detail -join ' ') | Should -BeLike '*raw reason*'
            Should -Invoke Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList[0] -notcontains 'Tpm' -and $ArgumentList[0] -notcontains 'VendorUpdates' }
        }
    }

    It 'returns Reached false when the device does not answer' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'WinRM cannot connect' }
        InModuleScope DeviceInspectorCommon {
            $objReport = Get-DeviceInspectorWorkstationReport -ComputerName 'WS01'
            $objReport.Reached | Should -BeFalse
            $objReport.Message | Should -Not -BeLike '*cannot connect*'
            @($objReport.Sections | Where-Object { $_.Status -ne 'Not read' }).Count | Should -Be 0
        }
    }
}

Describe 'Workstation report output' {
    It 'encodes values in HTML and leaves out the raw reasons' {
        $objReport = New-FakeReport
        InModuleScope DeviceInspectorCommon -Parameters @{ Report = $objReport } {
            param($Report)
            $strHtml = ConvertTo-DeviceInspectorWorkstationReportHtml -Report $Report
            $strHtml | Should -BeLike '*&lt;b&gt;&amp;*'
            $strHtml | Should -Not -BeLike '*<script*'
            $strHtml | Should -Not -BeLike '*secret raw reason*'
            $strText = ConvertTo-DeviceInspectorWorkstationReportText -Report $Report
            $strText | Should -BeLike '*Model: <b>&*'
            $strText | Should -BeLike '*could not be read*'
            $strText | Should -Not -BeLike '*secret raw reason*'
        }
    }

    It 'writes a file, and nothing on a dry run' {
        $objReport = New-FakeReport
        $strPath = Join-Path -Path $TestDrive -ChildPath 'out\report.html'
        InModuleScope DeviceInspectorCommon -Parameters @{ Report = $objReport; Path = $strPath } {
            param($Report, $Path)
            (Export-DeviceInspectorWorkstationReport -Report $Report -Path $Path -DryRun).Mode | Should -Be 'DRY RUN'
            Test-Path -LiteralPath $Path | Should -BeFalse
            (Export-DeviceInspectorWorkstationReport -Report $Report -Path $Path).Succeeded | Should -BeTrue
            Get-Content -LiteralPath $Path -Raw | Should -BeLike '<!DOCTYPE html>*'
            { Export-DeviceInspectorWorkstationReport -Report $Report -Path 'x.ps1' } | Should -Throw
        }
    }

    It 'copies the text, and nothing on a dry run' {
        $objReport = New-FakeReport
        Mock -ModuleName DeviceInspectorCommon Set-Clipboard { }
        InModuleScope DeviceInspectorCommon -Parameters @{ Report = $objReport } {
            param($Report)
            (Copy-DeviceInspectorWorkstationReport -Report $Report -DryRun).Succeeded | Should -BeTrue
            Should -Invoke Set-Clipboard -Times 0 -Exactly
            (Copy-DeviceInspectorWorkstationReport -Report $Report).Succeeded | Should -BeTrue
            Should -Invoke Set-Clipboard -Times 1 -Exactly
        }
    }
}
