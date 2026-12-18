#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# D-103 (Q-232): the labels that the module hands to a window are in Title Case: tool titles, folder names, prerequisite
# names, status message attribute names, the rows of the Device panel and of the workstation report. Body text, messages and
# tooltips stay in sentence case. A stored value, a preference key, a file name and a name that the person created do not
# change, and a saved value of an older version still loads. No test reaches a device.

BeforeDiscovery {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
}

BeforeAll {
    . "$PSScriptRoot\ThemeGuardHelpers.ps1"
    $script:strRepository = Split-Path -Path $PSScriptRoot -Parent
    function Read-ModuleText([string]$Name) { [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepository -ChildPath ('Module\' + $Name))) }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Window labels of the module in Title Case' {
    It 'gives every tool a title in Title Case' {
        $arrTool = @(Get-DeviceInspectorTool)
        $arrTool.Count | Should -BeGreaterThan 5
        foreach ($objTool in $arrTool) { Test-TitleCase ([string]$objTool.Title) | Should -BeTrue -Because $objTool.Title }
    }

    It 'gives every fixed device folder a name in Title Case' {
        $arrName = @(Get-DeviceInspectorFolder -ComputerName 'WS01' -SettingsPath (Join-Path -Path $TestDrive -ChildPath 'none.json') | ForEach-Object { [string]$_.Name })
        $arrName | Should -Contain 'Client Logs'
        foreach ($strName in $arrName) { Test-TitleCase $strName | Should -BeTrue -Because $strName }
    }

    It 'gives every prerequisite of the About window a name in Title Case' {
        $arrName = @(Get-DeviceInspectorPrerequisite | ForEach-Object { [string]$_.Name })
        $arrName.Count | Should -BeGreaterThan 3
        # A leading dot of a product name (.NET) is not a letter.
        foreach ($strName in $arrName) { Test-TitleCase ($strName -replace '^\.', '') | Should -BeTrue -Because $strName }
    }

    It 'gives every status message attribute a name in Title Case' {
        $strText = Read-ModuleText 'DeviceInspector.P16.StatusMessages.ps1'
        $arrName = @([regex]::Matches($strText, '(?m)^\s+\d{3}\s*=\s*''([^'']+)''\s*$') | ForEach-Object { $_.Groups[1].Value })
        $arrName.Count | Should -BeGreaterThan 10
        foreach ($strName in $arrName) { Test-TitleCase $strName | Should -BeTrue -Because $strName }
    }

    It 'gives every row group and row name of the Device panel and of the report a label in Title Case' {
        $arrLabel = [System.Collections.Generic.List[string]]::new()
        foreach ($strMatch in [regex]::Matches((Read-ModuleText 'DeviceInspectorCommon.psm1'), '& \$scriptBlockRow ''([^'']+)'' ''([^'']+)''')) {
            $arrLabel.Add($strMatch.Groups[1].Value); $arrLabel.Add($strMatch.Groups[2].Value)
        }
        foreach ($strMatch in [regex]::Matches((Read-ModuleText 'DeviceInspector.P25.WorkstationReport.ps1'), '& \$scriptBlockRow ''([^'']+)''')) { $arrLabel.Add($strMatch.Groups[1].Value) }
        foreach ($strMatch in [regex]::Matches((Read-ModuleText 'DeviceInspector.P25.WorkstationReport.ps1'), '(?m)^\s+\w+\s+=\s+''([^'']+)''\s*$')) { $arrLabel.Add($strMatch.Groups[1].Value) }
        $arrLabel.Count | Should -BeGreaterThan 40
        foreach ($strLabel in $arrLabel) { Test-TitleCase $strLabel | Should -BeTrue -Because $strLabel }
    }

    It 'gives every navigation group a name in Title Case, and the group headers and view buttons of the window too' {
        $arrGroup = @(Get-DeviceInspectorNavigationGroup)
        $arrGroup.Count | Should -BeGreaterThan 4
        foreach ($objGroup in $arrGroup) { Test-TitleCase ([string]$objGroup.Name) | Should -BeTrue -Because $objGroup.Name }
        [xml]$xml = [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepository -ChildPath 'MainWindow.xaml'))
        $arrHeader = @($xml.SelectNodes("//*[local-name()='Button'][starts-with(@*[local-name()='Name'], 'btnGroup')]//*[local-name()='TextBlock']") | ForEach-Object { $_.GetAttribute('Text') } | Where-Object { $_ -and $_ -notlike '{*' })
        $arrHeader.Count | Should -Be $arrGroup.Count
        foreach ($strHeader in $arrHeader) { Test-TitleCase $strHeader | Should -BeTrue -Because $strHeader }
        @($arrGroup.Name) | Should -Be $arrHeader
        $arrView = @($xml.SelectNodes("//*[local-name()='Button'][starts-with(@*[local-name()='Name'], 'btnView')]") | ForEach-Object { $_.GetAttribute('Content') } | Where-Object { $_ -and $_ -notlike '{*' })
        $arrView.Count | Should -BeGreaterThan 25
        foreach ($strView in $arrView) { Test-TitleCase $strView | Should -BeTrue -Because $strView }
    }

    It 'checks the rule on a sentence case label' {
        Test-TitleCase 'Client logs' | Should -BeFalse
        Test-TitleCase 'Operating system (device)' | Should -BeFalse
        Test-TitleCase 'Client Logs' | Should -BeTrue
    }
}

Describe 'Stored values and names stay as they were' {
    It 'opens a device folder by the name of an older version, because the name match ignores the case' {
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Start-DeviceToolProcess { [pscustomobject]@{ ProcessId = 1; Exited = $true; ExitCode = 1 } }
        InModuleScope DeviceInspectorCommon {
            (Open-DeviceInspectorFolder -ComputerName 'WS01' -Folder 'Client logs' -DryRun).Succeeded | Should -BeTrue
            (Open-DeviceInspectorFolder -ComputerName 'WS01' -Folder 'Client Logs' -DryRun).Succeeded | Should -BeTrue
        }
    }

    It 'keeps the folders that the person added with the name that the person wrote' {
        $strSettings = Join-Path -Path $TestDrive -ChildPath 'folders.json'
        Set-Content -LiteralPath $strSettings -Value '{"folders":[{"name":"my drop box","path":"D$\\Drop"}]}'
        $arrName = @(Get-DeviceInspectorFolder -ComputerName 'WS01' -SettingsPath $strSettings | ForEach-Object { [string]$_.Name })
        $arrName | Should -Contain 'my drop box'
    }

    It 'keeps the keys of the settings and the internal page names that older versions saved' {
        $hashtableDefault = Get-DeviceInspectorSettingDefault
        foreach ($strKey in 'PinnedPages', 'ReinstallSiteCode', 'ReinstallManagementPoint') { $hashtableDefault.ContainsKey($strKey) | Should -BeTrue -Because $strKey }
        $hashtableSaved = @{ PinnedPages = @('Device list', 'Logs') }
        @(Set-DeviceInspectorPinnedPage -Settings $hashtableSaved -Name 'Device list' -Unpin) | Should -Be @('Logs')
        $hashtableSaved = @{ PinnedPages = @('Device list', 'Logs') }
        @(Set-DeviceInspectorPinnedPage -Settings $hashtableSaved -Name 'Applications') | Should -Be @('Device list', 'Logs', 'Applications')
    }

    It 'keeps the internal page names, the text report headings and the export keys in sentence case' {
        $strCommon = Read-ModuleText 'DeviceInspectorCommon.psm1'
        $strCommon | Should -Match "'== Operating system \(device\) =='"
        $strCommon | Should -Match "'== Client health \(device\) =='"
        $strStart = [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepository -ChildPath 'start-deviceinspector.ps1'))
        $strStart | Should -Match "Name = 'Device list'"
    }
}

Describe 'The capture scripts find controls by the AutomationId' {
    It 'looks up no control of a window by a label that Title Case changed' {
        $arrFile = @(Get-ChildItem -LiteralPath (Join-Path -Path $script:strRepository -ChildPath 'tools') -Recurse -Filter '*.ps1')
        $arrFile.Count | Should -BeGreaterThan 0
        $arrOld = @('Client logs', 'Client setup logs', 'Windows temporary files', 'Windows logs', 'WMI repository (wbem)', 'Remote Assistance offer',
            'Operating system (device)', 'Client health (device)', 'Discovery data and hardware inventory', 'Application libraries')
        foreach ($objFile in $arrFile) {
            $strText = [System.IO.File]::ReadAllText($objFile.FullName)
            foreach ($strOld in $arrOld) { $strText | Should -Not -BeLike ('*''{0}''*' -f $strOld) -Because ('{0} in {1}' -f $strOld, $objFile.Name) }
        }
    }
}
