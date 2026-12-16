#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Tests of the adapters of the pages of steps P20 to P26 (Module\DeviceInspector.PageActions.ps1), and of the change
# flow for named targets (Invoke-DeviceAction -TargetName of start-deviceinspector.ps1). No device and no site is
# contacted: the functions of the steps are mocks, and the window functions are functions of this test.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseDeclaredVarsMoreThanAssignments', '', Justification = 'The extracted functions read these script variables.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidUsingComputerNameHardcoded', '', Justification = 'Test names. No computer is contacted.')]
param ()

BeforeAll {
    $script:Root = Split-Path -Path $PSScriptRoot -Parent
    Import-Module (Join-Path $script:Root 'Module\DeviceInspectorCommon.psd1') -Force -DisableNameChecking
}

Describe 'Adapters that return one action record' {
    It 'keeps the row of each device of a collection change' {
        Mock -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorCollectionBatch {
            [pscustomobject]@{
                Record = New-DeviceInspectorActionRecord -Action 'Add' -ComputerName 'WS01, WS02' -DryRun $true -Succeeded $true -Summary 'Planned.' -Steps @()
                Result = @([pscustomobject]@{ Hostname = 'WS01'; Status = 'Planned' }, [pscustomobject]@{ Hostname = 'WS02'; Status = 'Planned' })
            }
        }
        $record = Invoke-DeviceInspectorPageCollectionBatch -ComputerName 'WS01', 'WS02' -SiteServer 'cm01' -SiteCode 'MCM' -CollectionId 'MCM00012' -Operation Add -DryRun
        @($record.ResultRows).Count | Should -Be 2
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorCollectionBatch -ParameterFilter { @($ComputerName).Count -eq 2 -and $DryRun -and -not $PSBoundParameters.ContainsKey('ExpectedResourceId') }
    }

    It 'fails the record of a script run when one device did not succeed, and confirms a disruptive script only on a run' {
        Mock -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorScript {
            [pscustomobject]@{ Allowed = $true; Summary = '1 of 2.'; Results = @([pscustomobject]@{ ComputerName = 'WS01'; Status = 'Succeeded'; Detail = '' }, [pscustomobject]@{ ComputerName = 'WS02'; Status = 'Failed'; Detail = 'x' }) }
        }
        $record = Invoke-DeviceInspectorPageScript -ComputerName 'WS01', 'WS02' -Script ([pscustomobject]@{ Name = 'S' }) -Policy ([pscustomobject]@{})
        $record.Succeeded | Should -BeFalse
        @($record.ResultRows).Count | Should -Be 2
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorScript -ParameterFilter { $ConfirmDisruptive }
        $null = Invoke-DeviceInspectorPageScript -ComputerName 'WS01' -Script ([pscustomobject]@{ Name = 'S' }) -Policy ([pscustomobject]@{}) -DryRun
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorScript -ParameterFilter { $DryRun -and -not $ConfirmDisruptive }
    }

    It 'sends the confirmation of a catalog action only on a run and keeps the output out of the record steps' {
        Mock -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorCatalogAction {
            [pscustomobject]@{ Name = 'A'; Status = 'Succeeded'; Summary = 'Done.'; Output = 'private output'; Error = ''; AuditError = '' }
        }
        $record = Invoke-DeviceInspectorPageCatalogAction -ComputerName 'WS01' -ActionId 'pack.a'
        $record.OutputText | Should -Be 'private output'
        (@($record.Steps) + @($record.Summary) -join ' ') | Should -Not -Match 'private output'
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorCatalogAction -ParameterFilter { $Confirmed -and $ConfirmDestructive }
        $null = Invoke-DeviceInspectorPageCatalogAction -ComputerName 'WS01' -ActionId 'pack.a' -DryRun
        Should -Invoke -ModuleName DeviceInspectorCommon Invoke-DeviceInspectorCatalogAction -ParameterFilter { $DryRun -and -not $Confirmed -and -not $ConfirmDestructive }
    }

    It 'installs no pack on a dry run' {
        Mock -ModuleName DeviceInspectorCommon Test-DeviceInspectorPack { [pscustomobject]@{ Passed = $true; Problems = @() } }
        Mock -ModuleName DeviceInspectorCommon Install-DeviceInspectorPack { [pscustomobject]@{ Name = 'p' } }
        (Invoke-DeviceInspectorPagePackInstall -ComputerName 'PC' -Source 'C:\p' -DryRun).Succeeded | Should -BeTrue
        Should -Invoke -ModuleName DeviceInspectorCommon Install-DeviceInspectorPack -Times 0 -Exactly
    }
}

Describe 'Change flow for named targets' {
    BeforeAll {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Root 'start-deviceinspector.ps1'), [ref]$null, [ref]$null)
        $pageAst = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $script:Root 'DeviceInspector.AdminPages.ps1'), [ref]$null, [ref]$null)
        foreach ($pair in @(@($ast, 'Invoke-DeviceAction'), @($pageAst, 'Get-TargetBlockText'))) {
            $name = $pair[1]
            $def = $pair[0].Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $name }, $true)
            . ([scriptblock]::Create($def.Extent.Text))
        }
        function Add-LogLine { param($Message) [void]$script:LogLines.Add([string]$Message) }
        function Show-ActionConfirmDialog { param($Title, $Message, $Devices) $script:Confirmed = @($Devices); $script:Choice }
        function Start-ActionWork { param($Title, $Arguments, $Step) $script:Work += , $Arguments }
        function Update-StatusBarSummary { }
        function Get-ActionTargetResourceId { 0 }
        function Write-DeviceInspectorActionLog { param($Path, $Result) $script:Records += , $Result }
    }

    BeforeEach {
        $script:LogLines = New-Object System.Collections.ArrayList
        $script:Work = @(); $script:Records = @(); $script:Confirmed = @()
        $script:ActionsEnabled = $true; $script:IsBusy = $false; $script:Choice = 'Run'
        $script:RunList = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
        $script:ActionLogPath = 'unused'
        $script:Inspection = $null
    }

    It 'confirms the number of targets and passes exactly those names' {
        Invoke-DeviceAction -Name 'n' -Message 'm' -Function 'f' -TargetName 'WS01', 'WS02'
        $script:Confirmed | Should -Be @('WS01', 'WS02')
        @($script:Work[0].Parameters.ComputerName) | Should -Be @('WS01', 'WS02')
        $script:Work[0].Parameters.DryRun | Should -BeFalse
        $script:Records[0].Outcome | Should -Be 'STARTED'
    }

    It 'passes one target as one name and a dry run as a dry run' {
        $script:Choice = 'DryRun'
        Invoke-DeviceAction -Name 'n' -Message 'm' -Function 'f' -TargetName 'WS01'
        $script:Work[0].Parameters.ComputerName | Should -BeOfType ([string])
        $script:Work[0].Parameters.DryRun | Should -BeTrue
        $script:Records.Count | Should -Be 0
    }

    It 'starts nothing after Cancel' {
        $script:Choice = 'Cancel'
        Invoke-DeviceAction -Name 'n' -Message 'm' -Function 'f' -TargetName 'WS01'
        $script:Work.Count | Should -Be 0
    }

    It 'starts nothing while Enable Actions is off and asks no question' {
        $script:ActionsEnabled = $false
        Invoke-DeviceAction -Name 'n' -Message 'm' -Function 'f' -TargetName 'WS01'
        $script:Work.Count | Should -Be 0
        $script:Confirmed.Count | Should -Be 0
    }

    It 'starts nothing while an action runs on one of the targets' {
        $run = New-DeviceInspectorActionRun -ActionId (New-DeviceInspectorActionId) -Action 'x' -ComputerName 'WS02' -DryRun $false -ResourceId 0
        Register-DeviceInspectorActionRun -Runs $script:RunList -Run $run
        Invoke-DeviceAction -Name 'n' -Message 'm' -Function 'f' -TargetName 'WS01', 'WS02'
        $script:Work.Count | Should -Be 0
    }
}
