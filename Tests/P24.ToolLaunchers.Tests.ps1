#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
param ()

# No test reaches a device or starts a program.

BeforeAll {
    $strRepositoryPath = Split-Path -Path $PSScriptRoot -Parent
    $script:strFile = Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspector.P24.ToolLaunchers.ps1'
    Import-Module -Name (Join-Path -Path $strRepositoryPath -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Tool launcher file' {
    It 'starts programs in one helper only and takes no command line' {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile($script:strFile, [ref]$null, [ref]$null)
        $arrCommand = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
        foreach ($strCommand in 'Invoke-Expression', 'Invoke-Item', 'Invoke-Command', 'Invoke-CimMethod', 'Set-ItemProperty', 'cmd.exe', 'powershell.exe') {
            $arrCommand | Should -Not -Contain $strCommand
        }
        # The one helper is Start-InspectorProcess (P29): it starts the program with the signed-in account or with the alternate credential.
        @($arrCommand | Where-Object { $_ -eq 'Start-Process' }).Count | Should -Be 0
        @($arrCommand | Where-Object { $_ -eq 'Start-InspectorProcess' }).Count | Should -Be 1
        $arrParameter = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $objNode.Name -like '*DeviceInspector*' }, $true) |
                ForEach-Object { $_.Body.ParamBlock.Parameters } | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($strName in 'FilePath', 'ArgumentList', 'Command', 'CommandLine', 'Arguments', 'Program', 'Credential') {
            $arrParameter | Should -Not -Contain $strName
        }
    }
}

Describe 'Test-DeviceInspectorToolTarget' {
    It 'refuses <Name>' -ForEach @(
        @{ Name = '' }, @{ Name = '/?' }, @{ Name = '-WS01' }, @{ Name = 'WS01 /admin' }, @{ Name = 'WS01"' }, @{ Name = 'WS01\C$' }, @{ Name = "WS01`n" }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            param($Name)
            (Test-DeviceInspectorToolTarget -ComputerName $Name).Valid | Should -BeFalse
            if ($Name) {
                { Start-DeviceInspectorTool -Name Services -ComputerName $Name } | Should -Throw
                { Open-DeviceInspectorFolder -ComputerName $Name -Folder 'C$' } | Should -Throw
                { Start-DeviceInspectorTool -Name StatusMessageViewer -ComputerName 'WS01' -SiteServer $Name } | Should -Throw
            }
        }
    }

    It 'accepts a device name' {
        InModuleScope DeviceInspectorCommon {
            (Test-DeviceInspectorToolTarget -ComputerName 'ws01.example.com').Valid | Should -BeTrue
        }
    }
}

Describe 'Start-DeviceInspectorTool' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceToolProgramPath { [pscustomobject]@{ Available = $true; Path = 'C:\p\tool.exe'; SnapinPath = 'C:\p\snap.msc'; Message = '' } }
        Mock -ModuleName DeviceInspectorCommon Start-DeviceToolProcess { [pscustomobject]@{ ProcessId = 42; Exited = $false; ExitCode = $null } }
        Mock -ModuleName DeviceInspectorCommon Set-DeviceToolClipboard { }
        Mock -ModuleName DeviceInspectorCommon Get-DeviceToolResourceId { [uint32]16777220 }
    }

    It 'builds the arguments of <Name>' -ForEach @(
        @{ Name = 'RemoteDesktop'; Expected = '/v:WS01' }
        @{ Name = 'ComputerManagement'; Expected = '"C:\p\snap.msc" /computer:WS01' }
        @{ Name = 'EventViewer'; Expected = '"C:\p\snap.msc" /computer:WS01' }
        @{ Name = 'Services'; Expected = '"C:\p\snap.msc" /computer=WS01' }
        @{ Name = 'SystemInformation'; Expected = '/computer WS01' }
        @{ Name = 'RemoteAssistance'; Expected = '/offerra WS01' }
        @{ Name = 'RemoteRegistry'; Expected = '' }
        @{ Name = 'StatusMessageViewer'; Expected = '/SMS:SERVER=sms01 /SMS:SYSTEM=WS01' }
        @{ Name = 'ResourceExplorer'; Expected = '-sms:ResourceId=16777220 -sms:Connection=\\sms01\root\sms\site_ABC' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name; Expected = $Expected } {
            param($Name, $Expected)
            $objResult = Start-DeviceInspectorTool -Name $Name -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'ABC'
            $objResult.Succeeded | Should -BeTrue
            Should -Invoke Start-DeviceToolProcess -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\p\tool.exe' -and ($ArgumentList -join ' ') -eq $Expected }
        }
    }

    It 'gives Status Message Viewer the name <Expected> for <Name>' -ForEach @(
        @{ Name = 'ws01.example.com'; Expected = '/SMS:SYSTEM=ws01' }
        @{ Name = '192.168.1.20'; Expected = '/SMS:SYSTEM=192.168.1.20' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name; Expected = $Expected } {
            param($Name, $Expected)
            $null = Start-DeviceInspectorTool -Name StatusMessageViewer -ComputerName $Name -SiteServer 'sms01'
            Should -Invoke Start-DeviceToolProcess -Times 1 -Exactly -ParameterFilter { $ArgumentList[1] -eq $Expected }
        }
    }

    It 'starts and writes nothing on a dry run of <Name>' -ForEach @(
        @{ Name = 'RemoteRegistry' }, @{ Name = 'RemoteDesktop' }, @{ Name = 'ResourceExplorer' }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            param($Name)
            $objResult = Start-DeviceInspectorTool -Name $Name -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'ABC' -DryRun
            $objResult.Mode | Should -Be 'DRY RUN'
            $objResult.Succeeded | Should -BeTrue
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-DeviceToolProcess -Times 0 -Exactly
        Should -Invoke -ModuleName DeviceInspectorCommon Set-DeviceToolClipboard -Times 0 -Exactly
    }

    It 'copies the device name for Registry Editor' {
        InModuleScope DeviceInspectorCommon {
            $null = Start-DeviceInspectorTool -Name RemoteRegistry -ComputerName 'WS01'
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Set-DeviceToolClipboard -Times 1 -Exactly -ParameterFilter { $Text -eq 'WS01' }
    }

    It 'needs the site for <Name>' -ForEach @(@{ Name = 'ResourceExplorer' }, @{ Name = 'StatusMessageViewer' }) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            param($Name)
            (Start-DeviceInspectorTool -Name $Name -ComputerName 'WS01').Succeeded | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-DeviceToolProcess -Times 0 -Exactly
    }

    It 'starts no Resource Explorer when the site has <Count> devices with the name' -ForEach @(@{ Count = 0 }, @{ Count = 2 }) {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceToolResourceId { if ($Count -eq 2) { [uint32]1; [uint32]2 } }
        InModuleScope DeviceInspectorCommon {
            (Start-DeviceInspectorTool -Name ResourceExplorer -ComputerName 'WS01' -SiteServer 'sms01' -SiteCode 'ABC').Succeeded | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-DeviceToolProcess -Times 0 -Exactly
    }

    It 'says that a tool is not on this computer' {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceToolProgramPath { [pscustomobject]@{ Available = $false; Path = ''; SnapinPath = ''; Message = 'missing tool' } }
        InModuleScope DeviceInspectorCommon {
            (Start-DeviceInspectorTool -Name RemoteAssistance -ComputerName 'WS01').Summary | Should -Be 'missing tool'
        }
    }

    It 'fails when the tool closes with an error' {
        Mock -ModuleName DeviceInspectorCommon Start-DeviceToolProcess { [pscustomobject]@{ ProcessId = 1; Exited = $true; ExitCode = 5 } }
        InModuleScope DeviceInspectorCommon {
            (Start-DeviceInspectorTool -Name Services -ComputerName 'WS01').Summary | Should -BeLike '*exit code 5*'
        }
    }

    It 'keeps the exception text out of the summary' {
        Mock -ModuleName DeviceInspectorCommon Start-DeviceToolProcess { throw 'raw reason' }
        InModuleScope DeviceInspectorCommon {
            $objResult = Start-DeviceInspectorTool -Name Services -ComputerName 'WS01'
            $objResult.Summary | Should -Not -BeLike '*raw reason*'
            ($objResult.Detail -join ' ') | Should -BeLike '*raw reason*'
        }
    }
}

Describe 'Get-DeviceInspectorTool' {
    It 'lists each tool with a full path or a reason' {
        InModuleScope DeviceInspectorCommon {
            $arrTool = @(Get-DeviceInspectorTool)
            $arrTool.Count | Should -Be 12
            foreach ($objTool in $arrTool) {
                if ($objTool.Available) { [System.IO.Path]::IsPathRooted($objTool.Path) | Should -BeTrue } else { $objTool.Message | Should -Not -BeNullOrEmpty }
            }
        }
    }
}

Describe 'Device folders' {
    It 'lists the fixed folders and the folders of the settings file' {
        $strSettings = Join-Path -Path $TestDrive -ChildPath 'folders.json'
        Set-Content -LiteralPath $strSettings -Value '{"folders":[{"name":"Drop","path":"D$\\Drop Box"}]}'
        InModuleScope DeviceInspectorCommon -Parameters @{ Settings = $strSettings } {
            param($Settings)
            $arrFolder = @(Get-DeviceInspectorFolder -ComputerName 'WS01' -SettingsPath $Settings)
            ($arrFolder | Where-Object { $_.Name -eq 'Client Logs' }).Path | Should -Be '\\WS01\ADMIN$\CCM\Logs'
            ($arrFolder | Where-Object { $_.Name -eq 'Drop' }).Path | Should -Be '\\WS01\D$\Drop Box'
        }
    }

    It 'refuses the settings path <Path>' -ForEach @(
        @{ Path = 'C$\\..\\x' }, @{ Path = '\\\\evil\\share' }, @{ Path = 'share\\x' }, @{ Path = 'C$\\a.' }, @{ Path = 'C$\\a\" /x' }, @{ Path = 'C:\\Windows' }
    ) {
        $strSettings = Join-Path -Path $TestDrive -ChildPath 'bad.json'
        Set-Content -LiteralPath $strSettings -Value ('{{"folders":[{{"name":"Bad","path":"{0}"}}]}}' -f $Path)
        InModuleScope DeviceInspectorCommon -Parameters @{ Settings = $strSettings } {
            param($Settings)
            { Get-DeviceInspectorFolder -ComputerName 'WS01' -SettingsPath $Settings } | Should -Throw
        }
    }

    It 'opens a reachable folder, and nothing on a dry run' {
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
        Mock -ModuleName DeviceInspectorCommon Start-DeviceToolProcess { [pscustomobject]@{ ProcessId = 1; Exited = $true; ExitCode = 1 } }
        InModuleScope DeviceInspectorCommon {
            (Open-DeviceInspectorFolder -ComputerName 'WS01' -Folder 'C$' -DryRun).Succeeded | Should -BeTrue
            Should -Invoke Start-DeviceToolProcess -Times 0 -Exactly
            (Open-DeviceInspectorFolder -ComputerName 'WS01' -Folder 'C$').Succeeded | Should -BeTrue
            Should -Invoke Start-DeviceToolProcess -Times 1 -Exactly -ParameterFilter { $FilePath -like '*\explorer.exe' -and $ArgumentList[0] -eq '"\\WS01\C$"' }
        }
    }

    It 'opens nothing when the path is not a folder or not in the list' {
        Mock -ModuleName DeviceInspectorCommon Test-Path { $false }
        Mock -ModuleName DeviceInspectorCommon Start-DeviceToolProcess { }
        InModuleScope DeviceInspectorCommon {
            (Open-DeviceInspectorFolder -ComputerName 'WS01' -Folder 'C$').Succeeded | Should -BeFalse
            (Open-DeviceInspectorFolder -ComputerName 'WS01' -Folder 'C$\Windows\System32\calc.exe').Succeeded | Should -BeFalse
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-DeviceToolProcess -Times 0 -Exactly
    }
}

Describe 'Get-DeviceInspectorToolLastLaunch' {
    It 'returns the last real start from the action log' {
        InModuleScope DeviceInspectorCommon -Parameters @{ Log = (Join-Path $TestDrive 'actions.log') } {
            param($Log)
            Get-DeviceInspectorToolLastLaunch -Path $Log | Should -BeNullOrEmpty
            foreach ($arrValue in @(@('Tool: Services', 'WS01', $false), @('Tool: Event Viewer', 'WS02', $false), @('Tool: Services', 'WS03', $true), @('Other', 'WS01', $false))) {
                $objRecord = New-DeviceInspectorActionRecord -Action $arrValue[0] -ComputerName $arrValue[1] -DryRun $arrValue[2] -Succeeded $true -Summary 's' -Steps @()
                $null = Write-DeviceInspectorActionLog -Path $Log -Result $objRecord
            }
            (Get-DeviceInspectorToolLastLaunch -Path $Log).Action | Should -Be 'Event Viewer'
            (Get-DeviceInspectorToolLastLaunch -Path $Log -ComputerName 'ws01').Action | Should -Be 'Services'
        }
    }
}
