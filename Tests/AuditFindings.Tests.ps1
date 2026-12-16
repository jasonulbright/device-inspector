#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = 'The stubs keep the test from changing the computer.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'Stub functions run in the scope of the called script.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test inputs are fake device names.')]
[System.Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'The function under test reads the variable from the test scope.')]
param ()

# Regression tests of the shipped scripts and of the action log. Every command that could
# change the computer is a function of the test. Nothing is repaired, reinstalled or reset.

AfterAll {
    Remove-Variable -Name 'diAudit*' -Scope Global -ErrorAction SilentlyContinue
    Remove-Module -Name DeviceInspectorCommon -Force -ErrorAction SilentlyContinue
}

BeforeAll {
    $script:strRoot = Split-Path -Path $PSScriptRoot -Parent
    Import-Module -Name (Join-Path -Path $script:strRoot -ChildPath 'Module\DeviceInspectorCommon.psd1') -Force

    function Get-ShippedScript([string]$Name) { Join-Path -Path $script:strRoot -ChildPath (Join-Path -Path 'Scripts' -ChildPath $Name) }
}

Describe 'Programs that must outlive the remote session' {
    BeforeEach {
        $script:strWindir = $env:windir
        $env:windir = Join-Path -Path $TestDrive -ChildPath 'win'
        $null = New-Item -ItemType File -Path (Join-Path -Path $env:windir -ChildPath 'CCM\ccmrepair.exe') -Force
        $global:diAuditListCommand = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $global:diAuditIntReturn = 0
        function Start-Process { throw 'a child of the remote session ends with it' }
        function Invoke-CimMethod {
            param($Namespace, $ClassName, $MethodName, $Arguments)
            if ($MethodName -eq 'Create') {
                $global:diAuditListCommand.Add($Arguments.CommandLine)
                [pscustomobject]@{ ReturnValue = $global:diAuditIntReturn }
            }
        }
        function Get-CimInstance { }
        function Remove-CimInstance { }
        function Get-ScheduledTask { }
        function Get-ItemProperty { [pscustomobject]@{ 'Local SMS Path' = (Join-Path -Path $env:windir -ChildPath 'CCM') } }
        function New-Object {
            $objStore = [pscustomobject]@{}
            $objStore | Add-Member -MemberType ScriptMethod -Name RefreshServerComplianceState -Value { }
            $objStore
        }
    }
    AfterEach {
        $env:windir = $script:strWindir
    }

    It '<Script> starts <Program> with Win32_Process.Create' -ForEach @(
        @{ Script = 'DO\Repair the client.ps1'; Program = 'CCM\ccmrepair.exe'; Tail = '' }
        @{ Script = 'DO\Repair client database when files are missing.ps1'; Program = 'CCM\ccmrepair.exe'; Tail = '' }
        @{ Script = 'DO\Start the client upgrade task.ps1'; Program = 'ccmsetup\ccmsetup.exe'; Tail = ' /AutoUpgrade' }
        @{ Script = 'DO\Reset inventory and policy.ps1'; Program = 'CCM\ccmeval.exe'; Tail = '' }
    ) {
        $null = & (Get-ShippedScript $Script)
        $global:diAuditListCommand | Should -Be @(('"{0}"{1}' -f (Join-Path -Path $env:windir -ChildPath $Program), $Tail))
        $global:diAuditIntReturn = 9
        { & (Get-ShippedScript $Script) } | Should -Throw -ExpectedMessage '*return value 9*'
    }
}

Describe 'CcmExec starts again after a failed step' {
    BeforeEach {
        $global:diAuditListService = New-Object -TypeName 'System.Collections.Generic.List[string]'
        function Stop-Service { param($Name, [switch]$Force, $ErrorAction) $global:diAuditListService.Add("Stop $Name") }
        function Start-Service { param($Name, $ErrorAction) $global:diAuditListService.Add("Start $Name") }
    }

    It 'after a certificate that cannot be deleted, on a reset of the identity' {
        function Get-ChildItem { [pscustomobject]@{ PSPath = 'Cert:\fake' } }
        function Remove-Item { throw 'access denied' }
        { & (Get-ShippedScript 'DO\Reset the client identity.ps1') -ConfigFile (Join-Path -Path $TestDrive -ChildPath 'none.ini') } | Should -Throw -ExpectedMessage '*access denied*'
        $global:diAuditListService | Should -Be @('Stop CcmExec', 'Start CcmExec')
    }

    It 'and <_> reports a log that cannot be renamed' -ForEach @('DO\Repair client certificate.ps1', 'DO\Repair client certificate (PKI).ps1') {
        Set-Content -LiteralPath (Join-Path -Path $TestDrive -ChildPath 'ClientIDManagerStartup.log') -Value 'Failed to find the certificate in the store'
        function Get-ItemProperty { [pscustomobject]@{ MachineGuid = 'no-such-guid' } }
        function Get-ChildItem { }
        function Rename-Item { throw 'a viewer holds the file' }
        $arrOut = & (Get-ShippedScript $_) -LogDirectory $TestDrive
        $arrOut -join ' ' | Should -Match 'was not renamed: a viewer holds the file'
        $global:diAuditListService | Should -Be @('Stop CcmExec', 'Start CcmExec')
    }

    It 'after a repository salvage that cannot start Winmgmt' {
        function winmgmt.exe { $global:LASTEXITCODE = 0; 'inconsistent' }
        function Start-Service {
            param($Name, $ErrorAction)
            $global:diAuditListService.Add("Start $Name")
            if ($Name -eq 'Winmgmt') { throw 'no start' }
        }
        { & (Get-ShippedScript 'FIX\Repair WMI.ps1') } | Should -Throw -ExpectedMessage '*no start*'
        $global:diAuditListService | Should -Contain 'Start CcmExec'
    }
}

Describe 'Start process writes no argument to the action log' {
    BeforeAll {
        $objAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path -Path $script:strRoot -ChildPath 'DeviceInspector.Pages.ps1'), [ref]$null, [ref]$null)
        $script:strFunction = $objAst.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-ProcessStart' }, $true).Extent.Text
    }
    BeforeEach {
        . ([scriptblock]::Create($script:strFunction))
        $global:diAuditListDetail = New-Object -TypeName 'System.Collections.Generic.List[string[]]'
        function Add-LogLine { }
        function Invoke-DeviceAction { param($Name, $Function, $Parameters, $Message, $Detail, $Context, $AfterRun) $global:diAuditListDetail.Add([string[]]$Detail) }
    }

    It 'logs the program of <Line>' -ForEach @(
        @{ Line = 'net use \\srv\share Secret1 /user:x'; Program = 'net' }
        @{ Line = '"C:\Tools\a b.exe" /password:Secret1'; Program = 'C:\Tools\a b.exe' }
        @{ Line = 'C:\Program Files\a.exe Secret1'; Program = 'C:\Program' }
    ) {
        $txtRunCommand = [pscustomobject]@{ Text = $Line }
        Invoke-ProcessStart
        $strLog = Join-Path -Path $TestDrive -ChildPath ([guid]::NewGuid().ToString('N') + '.log')
        $objRecord = New-DeviceInspectorActionRecord -Action 'Start process' -ComputerName 'WS01' -DryRun $false -Succeeded $false -Outcome 'STARTED' -Summary 'The run started.' -Steps $global:diAuditListDetail[0]
        $null = Write-DeviceInspectorActionLog -Path $strLog -Result $objRecord
        $strText = Get-Content -LiteralPath $strLog -Raw
        $strText | Should -Match ([regex]::Escape("Program: $Program"))
        $strText | Should -Not -Match 'Secret1'
    }

    It 'starts no run for a command line that the parameter check would repeat in its error' {
        $txtRunCommand = [pscustomobject]@{ Text = "a.exe`tSecret1" }
        Invoke-ProcessStart
        $global:diAuditListDetail.Count | Should -Be 0
    }
}

Describe 'Remedies for a stuck state' {
    BeforeEach {
        Mock -ModuleName DeviceInspectorCommon Get-Process { }
        Mock -ModuleName DeviceInspectorCommon Get-CimInstance {
            switch ($ClassName) {
                'SMS_Client' { [pscustomobject]@{ ClientVersion = '5.00' } }
                'CCM_SoftwareUpdate' { [pscustomobject]@{ EvaluationState = 7 } }
                'CCM_Application' { throw 'cannot be read' }
                'Win32_Service' {
                    foreach ($strName in 'CcmExec', 'ccmsetup') { [pscustomobject]@{ Name = $strName; State = 'Running'; StartMode = 'Auto'; AcceptStop = $true } }
                }
            }
        }
        Mock -ModuleName DeviceInspectorCommon Get-ItemProperty { [pscustomobject]@{ 'Local SMS Path' = 'C:\Windows\CCM\' } }
        Mock -ModuleName DeviceInspectorCommon Test-Path { $true }
    }

    It '<Block> goes on and warns about a stuck update and an unreadable class' -ForEach @(
        @{ Block = 'scriptBlockDeviceRestart'; Before = @($true, 60) }
        @{ Block = 'scriptBlockClientRepair'; Before = @($true) }
        @{ Block = 'scriptBlockServiceAction'; Before = @($true, 'Restart', [string[]]@('CcmExec'), $true, 1) }
    ) {
        InModuleScope DeviceInspectorCommon -Parameters @{ Block = $Block; Before = $Before } {
            param($Block, $Before)
            $arrArgument = @($Before) + $script:scriptBlockP20Busy.ToString()
            $objRaw = & (Get-Variable -Name $Block -Scope Script -ValueOnly) @arrArgument
            $objRaw.Succeeded | Should -BeTrue -Because $objRaw.Summary
            $objRaw.Steps -join ' ' | Should -Match 'Warning: the client reports that a software update installation runs'
            $objRaw.Steps -join ' ' | Should -Match 'Warning: .*CCM_Application cannot be read'
        }
    }

    It '<Block> is refused while a task sequence process runs' -ForEach @(
        @{ Block = 'scriptBlockDeviceRestart'; Before = @($false, 60) }
        @{ Block = 'scriptBlockClientRepair'; Before = @($false) }
        @{ Block = 'scriptBlockServiceAction'; Before = @($false, 'Restart', [string[]]@('CcmExec'), $true, 1) }
    ) {
        Mock -ModuleName DeviceInspectorCommon Get-Process { [pscustomobject]@{ Id = 1 } } -ParameterFilter { $Name -contains 'TSManager' }
        InModuleScope DeviceInspectorCommon -Parameters @{ Block = $Block; Before = $Before } {
            param($Block, $Before)
            $arrArgument = @($Before) + $script:scriptBlockP20Busy.ToString()
            $objRaw = & (Get-Variable -Name $Block -Scope Script -ValueOnly) @arrArgument
            $objRaw.Succeeded | Should -BeFalse
            $objRaw.Summary | Should -Match 'a task sequence runs'
        }
    }

    It 'still refuses a stop of CcmExec for a stuck update' {
        InModuleScope DeviceInspectorCommon {
            $objRaw = & $script:scriptBlockServiceAction $true 'Stop' @('CcmExec') $true 1 $script:scriptBlockP20Busy.ToString()
            $objRaw.Succeeded | Should -BeFalse
        }
    }

    It 'stops a hung ccmsetup while client setup runs' {
        Mock -ModuleName DeviceInspectorCommon Get-Process { [pscustomobject]@{ Id = 1 } }
        InModuleScope DeviceInspectorCommon {
            $objRaw = & $script:scriptBlockServiceAction $true 'Stop' @('ccmsetup') $true 1 $script:scriptBlockP20Busy.ToString()
            $objRaw.Succeeded | Should -BeTrue -Because $objRaw.Summary
        }
    }
}
