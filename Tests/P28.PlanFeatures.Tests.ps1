#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'A mock body runs in the module scope and counts its calls in a global variable.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'Mock bodies and test blocks read the variables through closures and parameters.')]
param ()

# The Intel AMT tool launchers, the App-V 4.6 functions, the RuckZuck install and the code of the pages that use them.
# No test reaches a device, an internet service or a program. Every command of a device script block that changes
# state is mocked, and the program start of the launchers is mocked.

BeforeAll {
    $script:strRepository = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $script:strRepository -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    function Invoke-Block {
        param([string]$BlockName, [object[]]$ArgumentList)
        InModuleScope DeviceInspectorCommon -Parameters @{ BlockName = $BlockName; ArgumentList = $ArgumentList } {
            param($BlockName, $ArgumentList)
            $objBlock = Get-Variable -Name $BlockName -Scope Script -ValueOnly
            & $objBlock @ArgumentList
        }
    }

    function Get-CommandName {
        param([string]$RelativePath)
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strRepository -ChildPath $RelativePath), [ref]$null, [ref]$null)
        @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.CommandAst] }, $true) | ForEach-Object { $_.GetCommandName() })
    }
}

AfterAll {
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

Describe 'Intel AMT tools' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Start-DeviceToolProcess { [pscustomobject]@{ ProcessId = 9; Exited = $false; ExitCode = $null } }
    }

    It 'passes only the device name to <Name> and starts the program of the vPro folder' -ForEach @(
        @{ Name = 'AmtKvm' }, @{ Name = 'AmtAlarm' }, @{ Name = 'AmtMpsView' }
    ) {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceToolProgramPath { [pscustomobject]@{ Available = $true; Path = 'C:\app\vPro\tool.exe'; SnapinPath = ''; Message = '' } }
        InModuleScope DeviceInspectorCommon -Parameters @{ Name = $Name } {
            param($Name)
            (Start-DeviceInspectorTool -Name $Name -ComputerName 'WS01').Succeeded | Should -BeTrue
        }
        Should -Invoke -ModuleName DeviceInspectorCommon Start-DeviceToolProcess -Times 1 -Exactly -ParameterFilter { $FilePath -eq 'C:\app\vPro\tool.exe' -and ($ArgumentList -join ' ') -eq '-host WS01' -and $ComputerName -eq 'WS01' -and $SignedIn }
    }

    It 'starts nothing in a dry run' {
        Mock -ModuleName DeviceInspectorCommon Get-DeviceToolProgramPath { [pscustomobject]@{ Available = $true; Path = 'C:\app\vPro\KVMView.exe'; SnapinPath = ''; Message = '' } }
        $objResult = InModuleScope DeviceInspectorCommon { Start-DeviceInspectorTool -Name AmtKvm -ComputerName 'WS01' -DryRun }
        $objResult.Succeeded | Should -BeTrue
        $objResult.DryRun | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Start-DeviceToolProcess -Times 0 -Exactly
    }

    It 'refuses when the tool is not in the vPro folder and starts nothing' {
        $objResult = InModuleScope DeviceInspectorCommon {
            Mock Test-Path { $false } -ParameterFilter { $PathType -eq 'Leaf' }
            Start-DeviceInspectorTool -Name AmtKvm -ComputerName 'WS01'
        }
        $objResult.Succeeded | Should -BeFalse
        $objResult.Summary | Should -BeLike '*vPro*'
        Should -Invoke -ModuleName DeviceInspectorCommon Start-DeviceToolProcess -Times 0 -Exactly
    }

    It 'lists the three tools with a reason when the folder is missing' {
        InModuleScope DeviceInspectorCommon {
            Mock Test-Path { $false } -ParameterFilter { $PathType -eq 'Leaf' }
            $arrTool = @(Get-DeviceInspectorTool | Where-Object { $_.Name -like 'Amt*' })
            $arrTool.Count | Should -Be 3
            foreach ($objTool in $arrTool) {
                $objTool.Available | Should -BeFalse
                $objTool.Message | Should -BeLike '*Put the Intel vPro tools*'
            }
        }
    }

    It 'rejects a device name with a character that could change the arguments' {
        InModuleScope DeviceInspectorCommon {
            { Start-DeviceInspectorTool -Name AmtKvm -ComputerName 'WS01 -x' } | Should -Throw
        }
    }

    It 'has no download in the launcher file' {
        $arrCommand = Get-CommandName -RelativePath 'Module\DeviceInspector.P24.ToolLaunchers.ps1'
        foreach ($strCommand in 'Invoke-WebRequest', 'Invoke-RestMethod', 'Start-BitsTransfer', 'Expand-Archive', 'msiexec.exe') { $arrCommand | Should -Not -Contain $strCommand }
    }
}

Describe 'App-V 4.6 read' {
    It 'sends the read block to the device and returns the shape of a read' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Items = @([pscustomobject]@{ Kind = 'Application'; Name = 'Viewer' }); Problems = @(); ProblemDetail = @() } }
        $objResult = InModuleScope DeviceInspectorCommon { Get-DeviceInspectorAppV -ComputerName 'WS01' }
        @($objResult.Items).Count | Should -Be 1
        $objResult.ComputerName | Should -Be 'WS01'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly
    }

    It 'turns a connection failure into a problem text' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { throw 'raw reason' }
        $objResult = InModuleScope DeviceInspectorCommon { Get-DeviceInspectorAppV -ComputerName 'WS01' }
        @($objResult.Items).Count | Should -Be 0
        $objResult.Problems[0] | Should -Not -BeLike '*raw reason*'
        $objResult.ProblemDetail[0] | Should -Be 'raw reason'
    }

    Context 'The block that runs on the device' {
        It 'reports a device without the client' {
            Mock -ModuleName DeviceInspectorCommon Get-CimClass { throw 'Invalid namespace' }
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVRead' -ArgumentList @()
            @($objResult.Items).Count | Should -Be 0
            $objResult.Problems[0] | Should -BeLike '*App-V 4.6 client is not installed*'
        }

        It 'reads applications, packages and the cache setting' {
            Mock -ModuleName DeviceInspectorCommon Get-CimClass { 'class' }
            Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Name = 'Viewer'; Version = '1.0'; PackageGUID = 'g'; Loading = $false; GlobalRunningCount = 2; LastLaunchOnSystem = $null; CachedOsdPath = 'c.osd'; OriginalOsdPath = 'o.osd' } } -ParameterFilter { $ClassName -eq 'Application' }
            Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Name = 'Viewer'; Version = '1'; PackageGUID = 'g'; SftPath = 'x.sft'; TotalSize = 10; CachedSize = 5; CachedPercentage = 50; InUse = $false; Locked = $false } } -ParameterFilter { $ClassName -eq 'Package' }
            Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
            $objKey = [pscustomobject]@{}
            $objKey | Add-Member -MemberType ScriptMethod -Name GetValue -Value { param($Name) if ($Name -eq 'FileSize') { '6144' } else { 'D' } }
            Mock -ModuleName DeviceInspectorCommon Get-Item -MockWith ({ $objKey }.GetNewClosure())
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVRead' -ArgumentList @()
            @($objResult.Problems).Count | Should -Be 0
            @($objResult.Items | Where-Object Kind -EQ 'Application').Count | Should -Be 1
            @($objResult.Items | Where-Object Kind -EQ 'Package').Count | Should -Be 1
            @($objResult.Items | Where-Object Kind -EQ 'Cache').Count | Should -Be 2
            ($objResult.Items | Where-Object Kind -EQ 'Application').RunningCount | Should -Be 2
            ($objResult.Items | Where-Object { $_.Name -eq 'Cache Size Value' }).Value | Should -Be '6144'
        }

        It 'keeps the other kind when one class cannot be read' {
            Mock -ModuleName DeviceInspectorCommon Get-CimClass { 'class' }
            Mock -ModuleName DeviceInspectorCommon Get-CimInstance { throw 'denied' } -ParameterFilter { $ClassName -eq 'Application' }
            Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Name = 'P'; Version = '1'; PackageGUID = 'g'; SftPath = ''; TotalSize = 1; CachedSize = 1; CachedPercentage = 100; InUse = $false; Locked = $false } } -ParameterFilter { $ClassName -eq 'Package' }
            Mock -ModuleName DeviceInspectorCommon Test-Path { $false }
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVRead' -ArgumentList @()
            @($objResult.Items).Count | Should -Be 1
            @($objResult.Problems).Count | Should -Be 1
            $objResult.Problems[0] | Should -Not -BeLike '*denied*'
        }
    }
}

Describe 'App-V 4.6 action' {
    It 'sends the dry run flag first and the item after it' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @() } }
        $objResult = InModuleScope DeviceInspectorCommon { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Application -Operation Load -Name 'Viewer' -Version '1.0' -DryRun }
        $objResult.Action | Should -Be 'App-V load application'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList[0] -eq $true -and $ArgumentList[1] -eq 'Application' -and $ArgumentList[2] -eq 'Load' -and $ArgumentList[3] -eq 'Viewer' -and $ArgumentList[4] -eq '1.0' }
    }

    It 'rejects an operation that is not in the list' {
        InModuleScope DeviceInspectorCommon { { Invoke-DeviceInspectorAppVAction -ComputerName 'WS01' -Target Package -Operation Format -Name 'x' } | Should -Throw }
    }

    Context 'The block that runs on the device' {
        BeforeEach {
            Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
            Mock -ModuleName DeviceInspectorCommon Get-CimInstance { [pscustomobject]@{ Name = 'Viewer'; Version = '1.0' } }
        }

        It 'lists the sftmime command of <Operation> in a dry run and starts nothing' -ForEach @(
            @{ Operation = 'Load'; Expected = 'LOAD APP:"Viewer 1.0"' }
            @{ Operation = 'Unload'; Expected = 'UNLOAD APP:"Viewer 1.0"' }
            @{ Operation = 'Repair'; Expected = 'REPAIR APP:"Viewer 1.0"' }
            @{ Operation = 'Delete'; Expected = 'DELETE APP:"Viewer 1.0"' }
        ) {
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Application', $Operation, 'Viewer', '1.0')
            $objResult.Succeeded | Should -BeTrue
            ($objResult.Steps -join ' ') | Should -BeLike ('*' + $Expected + '*')
            ($objResult.Steps -join ' ') | Should -Not -BeLike '*Started*'
        }

        It 'uses the package form and the global switch for a package delete' {
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Package', 'Delete', 'Viewer', '')
            ($objResult.Steps -join ' ') | Should -BeLike '*DELETE PACKAGE:"Viewer" /global*'
        }

        It 'refuses a repair of a package' {
            (Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Package', 'Repair', 'Viewer', '')).Succeeded | Should -BeFalse
        }

        It 'refuses a name or a version that ends in a backslash' {
            (Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Application', 'Load', 'Viewer\', '1.0')).Succeeded | Should -BeFalse
            (Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Application', 'Load', 'Viewer', '1.0\')).Succeeded | Should -BeFalse
        }

        It 'refuses a name with a quote before it reads anything' {
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Application', 'Load', 'Vie"wer', '1.0')
            $objResult.Succeeded | Should -BeFalse
            Should -Invoke -ModuleName DeviceInspectorCommon Get-CimInstance -Times 0 -Exactly
        }

        It 'refuses an item that the client does not list' {
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Application', 'Load', 'Other', '1.0')
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*no App-V application*'
        }

        It 'refuses when the version of the application differs' {
            (Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($true, 'Application', 'Load', 'Viewer', '2.0')).Succeeded | Should -BeFalse
        }

        It 'refuses when sftmime.exe is not on the device' {
            Mock -ModuleName DeviceInspectorCommon Test-Path { $false }
            $objResult = Invoke-Block -BlockName 'scriptBlockAppVAction' -ArgumentList @($false, 'Application', 'Load', 'Viewer', '1.0')
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*sftmime.exe*not on the device*'
        }
    }
}

Describe 'RuckZuck install' {
    It 'sends the dry run flag first and the product values after it' {
        Mock -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript { [pscustomobject]@{ Succeeded = $true; Summary = 'ok'; Steps = @() } }
        $objResult = InModuleScope DeviceInspectorCommon { Install-DeviceInspectorRuckZuckPackage -ComputerName 'WS01' -ProductName '7-Zip' -Manufacturer 'Igor Pavlov' -ProductVersion '24.09' -DryRun }
        $objResult.Action | Should -Be 'Install RuckZuck package'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-ActionDeviceScript -Times 1 -Exactly -ParameterFilter { $ArgumentList.Count -eq 4 -and $ArgumentList[0] -eq $true -and $ArgumentList[1] -eq '7-Zip' -and $ArgumentList[2] -eq 'Igor Pavlov' -and $ArgumentList[3] -eq '24.09' }
    }

    It 'takes no program path, no command line and no script text' {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strRepository -ChildPath 'Module\DeviceInspector.P28.RuckZuckInstall.ps1'), [ref]$null, [ref]$null)
        $arrParameter = @($objAst.FindAll({ param($objNode) $objNode -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) |
                ForEach-Object { $_.Body.ParamBlock.Parameters } | ForEach-Object { $_.Name.VariablePath.UserPath })
        foreach ($strName in 'FilePath', 'Path', 'ArgumentList', 'Command', 'CommandLine', 'Arguments', 'Program', 'Script', 'Url', 'Uri') { $arrParameter | Should -Not -Contain $strName }
    }

    It 'never downloads or runs service text' {
        $arrCommand = Get-CommandName -RelativePath 'Module\DeviceInspector.P28.RuckZuckInstall.ps1'
        foreach ($strCommand in 'Invoke-Expression', 'Invoke-WebRequest', 'Invoke-RestMethod', 'Start-BitsTransfer', 'Invoke-Command', 'msiexec.exe', 'iex') { $arrCommand | Should -Not -Contain $strCommand }
        (Get-Content -LiteralPath (Join-Path -Path $script:strRepository -ChildPath 'Module\DeviceInspector.P28.RuckZuckInstall.ps1') -Raw) | Should -Not -Match 'DownloadString|DownloadFile|WebClient'
    }

    Context 'The block that runs on the device' {
        BeforeEach {
            $objValid = [pscustomobject]@{ Status = 'Valid'; SignerCertificate = [pscustomobject]@{ Subject = 'CN=RuckZuck Test' } }
            Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
            Mock -ModuleName DeviceInspectorCommon Get-AuthenticodeSignature -MockWith ({ $objValid }.GetNewClosure())
            Mock -ModuleName DeviceInspectorCommon Get-Content { @('line one', 'line two') }
            Mock -ModuleName DeviceInspectorCommon Remove-Item { }
            Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { }
            $objDone = [pscustomobject]@{ Id = 5; Handle = 1; ExitCode = 0 }
            $objDone | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) $true }
            $objDone | Add-Member -MemberType ScriptMethod -Name Kill -Value { }
            Mock -ModuleName DeviceInspectorCommon Start-Process -MockWith ({ $objDone }.GetNewClosure())
        }

        It 'lists the command in a dry run, names the signer and starts nothing' {
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($true, '7-Zip', 'Igor Pavlov', '24.09')
            $objResult.Succeeded | Should -BeTrue
            ($objResult.Steps -join ' ') | Should -BeLike '*CN=RuckZuck Test*'
            ($objResult.Steps -join ' ') | Should -BeLike '*install --name "7-Zip" --vendor "Igor Pavlov" --version "24.09"*'
            Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
        }

        It 'leaves out the vendor and the version when they are empty' {
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($true, '7-Zip', '', '')
            ($objResult.Steps -join ' ') | Should -BeLike '*install --name "7-Zip".*'
        }

        It 'starts the client with the product values only and reports exit code 0' {
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', 'Igor Pavlov', '24.09')
            $objResult.Succeeded | Should -BeTrue
            Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 1 -Exactly -ParameterFilter { $ArgumentList -eq 'install --name "7-Zip" --vendor "Igor Pavlov" --version "24.09"' -and $RedirectStandardOutput }
            Should -Invoke -ModuleName DeviceInspectorCommon Remove-Item -Times 1 -Exactly
        }

        It 'fails on an exit code that is not 0 and keeps the output tail in the detail' {
            $objFail = [pscustomobject]@{ Id = 6; Handle = 1; ExitCode = 1603 }
            $objFail | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) $true }
            $objFail | Add-Member -MemberType ScriptMethod -Name Kill -Value { }
            Mock -ModuleName DeviceInspectorCommon Start-Process -MockWith ({ $objFail }.GetNewClosure())
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', '', '')
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*1603*'
            ($objResult.Detail -join ' ') | Should -BeLike '*line two*'
        }

        It 'stops a client that does not end in time' {
            $objSlow = [pscustomobject]@{ Id = 7; Handle = 1; ExitCode = 0; Killed = $false }
            $objSlow | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) $false }
            $objSlow | Add-Member -MemberType ScriptMethod -Name Kill -Value { $this.Killed = $true }
            Mock -ModuleName DeviceInspectorCommon Start-Process -MockWith ({ $objSlow }.GetNewClosure())
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', '', '', 1)
            $objResult.Succeeded | Should -BeFalse
            $objSlow.Killed | Should -BeTrue
        }

        It 'reports the detection before and after the run and changes nothing for it' {
            $global:RzDetectCalls = 0
            Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { $global:RzDetectCalls++; if ($global:RzDetectCalls -gt 2) { [pscustomobject]@{ DisplayName = '7-Zip 24.09 (x64)'; DisplayVersion = '24.09' } } }
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', '', '')
            Remove-Variable -Name RzDetectCalls -Scope Global
            $objResult.Succeeded | Should -BeTrue
            ($objResult.Steps -join ' ') | Should -BeLike '*Detection before: not found*'
            ($objResult.Steps -join ' ') | Should -BeLike '*Detection after: found, version 24.09*'
            $objResult.Summary | Should -BeLike '*is on the device*'
        }

        It 'says so when the product is not in the uninstall keys after the run' {
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', '', '')
            $objResult.Succeeded | Should -BeTrue
            $objResult.Summary | Should -BeLike '*not in the uninstall keys*'
        }

        It 'starts nothing when the wanted version is on the device already' {
            Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ DisplayName = '7-Zip 24.09 (x64)'; DisplayVersion = '24.09' } }
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', '', '24.09')
            $objResult.Succeeded | Should -BeTrue
            $objResult.Summary | Should -BeLike '*on the device already*'
            Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
        }

        It 'does not count a longer product name as the product' {
            Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ DisplayName = 'GitHub Desktop'; DisplayVersion = '24.09' } }
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($true, 'Git', '', '24.09')
            ($objResult.Steps -join ' ') | Should -BeLike '*Detection before: not found*'
        }

        It 'says in a dry run that the wanted version is on the device already' {
            Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ DisplayName = '7-Zip 24.09 (x64)'; DisplayVersion = '24.09' } }
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($true, '7-Zip', '', '24.09')
            ($objResult.Steps -join ' ') | Should -BeLike '*A real run starts nothing*'
        }

        It 'lists the detection in a dry run' {
            Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ DisplayName = '7-Zip'; DisplayVersion = '23.01' } }
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($true, '7-Zip', '', '24.09')
            ($objResult.Steps -join ' ') | Should -BeLike '*Detection before: found on the device, version 23.01*'
        }

        It 'refuses a client without a valid signature' {
            $objValid.Status = 'NotSigned'
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', '', '')
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*no valid signature*'
            Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
        }

        It 'refuses when the client is not on the device' {
            Mock -ModuleName DeviceInspectorCommon Test-Path { $false }
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, '7-Zip', '', '')
            $objResult.Succeeded | Should -BeFalse
            $objResult.Summary | Should -BeLike '*RZGet.exe*not on the device*'
        }

        It 'refuses a value with a quote or a control character' -ForEach @(
            @{ Product = 'Bad"Name'; Vendor = ''; Version = '' }
            @{ Product = '7-Zip'; Vendor = "Ven`tdor"; Version = '' }
            @{ Product = '7-Zip'; Vendor = ''; Version = 'a"b' }
            @{ Product = 'Name\'; Vendor = ''; Version = '' }
            @{ Product = '7-Zip'; Vendor = 'Vendor\'; Version = '' }
        ) {
            $objResult = Invoke-Block -BlockName 'scriptBlockRuckZuckInstall' -ArgumentList @($false, $Product, $Vendor, $Version)
            $objResult.Succeeded | Should -BeFalse
            Should -Invoke -ModuleName DeviceInspectorCommon Start-Process -Times 0 -Exactly
        }
    }
}

Describe 'Pages of Defender, App-V 4.6, RuckZuck and the program update' {
    BeforeAll {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strRepository -ChildPath 'DeviceInspector.AdminPages.ps1'), [ref]$null, [ref]$null)
        foreach ($strFunction in 'ConvertTo-AdminYesNo', 'Add-AdminProperty', 'ConvertTo-PackText', 'Get-AppVDetailText', 'Show-RzList', 'Invoke-EndpointScan', 'Invoke-EndpointRealTime', 'Invoke-AppVAction', 'Invoke-RzInstall', 'Invoke-RzProductPage') {
            $strName = $strFunction
            $objDef = $objAst.Find({ param($objNode) $objNode -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $objNode.Name -eq $strName }, $true)
            $objDef | Should -Not -BeNullOrEmpty -Because $strName
            . ([scriptblock]::Create($objDef.Extent.Text))
        }
        $script:strPageText = [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepository -ChildPath 'DeviceInspector.AdminPages.ps1'))
    }

    BeforeEach {
        $script:Calls = New-Object -TypeName 'System.Collections.ArrayList'
        $script:Log = New-Object -TypeName 'System.Collections.ArrayList'
        function Invoke-DeviceAction { param($Name, $Message, $Function, $Parameters = @{}, $Detail, $Context, $AfterRun) [void]$script:Calls.Add([pscustomobject]@{ Name = $Name; Message = $Message; Function = $Function; Parameters = $Parameters }) }
        function Get-ActionTargetName { 'WS01' }
        function Add-LogLine { param($Message) [void]$script:Log.Add([string]$Message) }
        function Write-ErrorLog { param($Message) $null = $Message }
        function Get-PageData { param($Key) if ($Key -eq 'AppV') { [pscustomobject]@{ ComputerName = 'WS01' } } }
        function Open-DeviceInspectorRuckZuckProductPage { param($Package) [string]$Package.ProductUrl }
    }

    It 'asks for the confirmation that names the device before it turns real-time protection off' {
        Invoke-EndpointRealTime -State 'Off'
        $script:Calls.Count | Should -Be 1
        $script:Calls[0].Function | Should -Be 'Set-DeviceInspectorDefenderRealTimeProtection'
        $script:Calls[0].Parameters.State | Should -Be 'Off'
        $script:Calls[0].Parameters.AcknowledgeProtectionOff | Should -BeTrue
        $script:Calls[0].Message | Should -BeLike '*WS01*'
    }

    It 'passes no acknowledgement for On' {
        Invoke-EndpointRealTime -State 'On'
        $script:Calls[0].Parameters.ContainsKey('AcknowledgeProtectionOff') | Should -BeFalse
    }

    It 'starts the <Type> scan through the change flow' -ForEach @(@{ Type = 'Quick' }, @{ Type = 'Full' }) {
        Invoke-EndpointScan -ScanType $Type
        $script:Calls[0].Function | Should -Be 'Start-DeviceInspectorDefenderScan'
        $script:Calls[0].Parameters.ScanType | Should -Be $Type
    }

    It 'sends the selected App-V application with its version' {
        $gridAppV = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ Kind = 'Application'; Name = 'Viewer'; Version = '1.0' } }
        Invoke-AppVAction -Operation 'Load'
        $script:Calls[0].Function | Should -Be 'Invoke-DeviceInspectorAppVAction'
        $script:Calls[0].Parameters.Target | Should -Be 'Application'
        $script:Calls[0].Parameters.Name | Should -Be 'Viewer'
        $script:Calls[0].Parameters.Version | Should -Be '1.0'
    }

    It 'sends nothing for a cache row or for a repair of a package' {
        $gridAppV = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ Kind = 'Cache'; Name = 'Cache Drive'; Version = '' } }
        Invoke-AppVAction -Operation 'Delete'
        $gridAppV = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ Kind = 'Package'; Name = 'P'; Version = '1' } }
        Invoke-AppVAction -Operation 'Repair'
        $script:Calls.Count | Should -Be 0
    }

    It 'warns in the confirmation of a delete' {
        $gridAppV = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ Kind = 'Package'; Name = 'P'; Version = '1' } }
        Invoke-AppVAction -Operation 'Delete'
        $script:Calls[0].Message | Should -BeLike '*Delete removes*'
    }

    It 'sends only the name, the vendor and the version of a package to the install' {
        $gridRz = [pscustomobject]@{ SelectedItem = [pscustomobject]@{ ProductName = '7-Zip'; Manufacturer = 'Igor Pavlov'; ProductVersion = '24.09'; ProductUrl = 'https://x.test/'; Description = 'secret text'; ShortName = 's' } }
        Invoke-RzInstall
        $script:Calls[0].Function | Should -Be 'Install-DeviceInspectorRuckZuckPackage'
        @($script:Calls[0].Parameters.Keys | Sort-Object) | Should -Be @('Manufacturer', 'ProductName', 'ProductVersion')
    }

    It 'installs nothing without a selected package' {
        $gridRz = [pscustomobject]@{ SelectedItem = $null }
        Invoke-RzInstall
        $script:Calls.Count | Should -Be 0
    }

    It 'shows the filtered catalog with the categories as text' {
        $script:RzCatalog = @(
            [pscustomobject]@{ ProductName = '7-Zip'; ShortName = '7zip'; Manufacturer = 'Igor Pavlov'; Description = ''; Categories = @('Compression', 'Tools') }
            [pscustomobject]@{ ProductName = 'Other'; ShortName = 'other'; Manufacturer = 'V'; Description = ''; Categories = @() })
        $txtRzFilter = [pscustomobject]@{ Text = 'zip' }
        $gridRz = [pscustomobject]@{ ItemsSource = $null }
        $txtRzSummary = [pscustomobject]@{ Text = '' }
        Show-RzList
        @($gridRz.ItemsSource).Count | Should -Be 1
        $gridRz.ItemsSource[0].CategoryText | Should -Be 'Compression, Tools'
        $txtRzSummary.Text | Should -BeLike '1 of 2 packages*'
    }

    It 'writes a detail text for each App-V kind' {
        Get-AppVDetailText -Item ([pscustomobject]@{ Kind = 'Application'; RunningCount = 2; LastLaunch = $null; CachedOsdPath = 'c.osd' }) | Should -BeLike 'Running: 2*c.osd'
        Get-AppVDetailText -Item ([pscustomobject]@{ Kind = 'Package'; CachedPercentage = 50; InUse = $true; Locked = $false; SftPath = 'x.sft' }) | Should -BeLike 'Cached: 50 percent. In use: Yes. Locked: No*'
        Get-AppVDetailText -Item ([pscustomobject]@{ Kind = 'Cache'; Value = '6144' }) | Should -Be '6144'
    }

    It 'uses the change flow for every change and runs no program of its own' {
        foreach ($strFunction in 'Invoke-EndpointScan', 'Invoke-EndpointRealTime', 'Invoke-AppVAction', 'Invoke-RzInstall') {
            $strText = [regex]::Match($script:strPageText, ('(?s)function ' + [regex]::Escape($strFunction) + ' \{.*?\r?\n\}')).Value
            $strText | Should -Match 'Invoke-DeviceAction' -Because $strFunction
            $strText | Should -Not -Match 'Invoke-Expression|Start-Process|Invoke-Command|Invoke-CimMethod' -Because $strFunction
        }
    }

    It 'has a control for each new view in the window file and in the shell' {
        $strShell = [System.IO.File]::ReadAllText((Join-Path -Path $script:strRepository -ChildPath 'start-deviceinspector.ps1'))
        foreach ($strView in 'Endpoint Protection', 'App-V 4.6', 'RuckZuck', 'Program Update') {
            $strShell | Should -BeLike ("*'" + $strView + "'*") -Because $strView
        }
    }
}
