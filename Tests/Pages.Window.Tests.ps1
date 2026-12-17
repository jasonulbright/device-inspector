#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Window tests of the pages of services, health, client actions, processes, compliance baselines, device facts and
# deployments (DeviceInspector.Pages.ps1). The real main window is loaded, the real page file runs on it, and the
# reads of the device are functions of this test with the shape of the module results. No device is contacted and no
# action runs: Invoke-DeviceAction records each call. The last part shows each grid of each page and measures it.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The STA runspace hands state between the stubs and the scenario through global variables.')]
param ()

BeforeDiscovery {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed -and -not $env:SUITE_WINDOW_GUARD_REPORTED) { Write-Host ('Window tests skipped: {0}.' -f $script:WindowGuard.Reason) }
    $script:Grids = @(
        @{ Grid = 'gridServices'; View = 'viewServices' }
        @{ Grid = 'gridHealthChecks'; View = 'viewHealth' }, @{ Grid = 'gridClientChecks'; View = 'viewHealth'; Combo = 'cboHealthShow'; Index = 1 }, @{ Grid = 'gridComponents'; View = 'viewHealth'; Combo = 'cboHealthShow'; Index = 2 }
        @{ Grid = 'gridClientActions'; View = 'viewActions' }, @{ Grid = 'gridActionHistory'; View = 'viewActions' }
        @{ Grid = 'gridProcesses'; View = 'viewProcesses' }
        @{ Grid = 'gridBaselines'; View = 'viewBaselines' }, @{ Grid = 'gridBaselineItems'; View = 'viewBaselines' }
        @{ Grid = 'gridHardware'; View = 'viewFacts' }, @{ Grid = 'gridEvents'; View = 'viewFacts'; Combo = 'cboFactsShow'; Index = 1 }, @{ Grid = 'gridAgentSettings'; View = 'viewFacts'; Combo = 'cboFactsShow'; Index = 2 }, @{ Grid = 'gridPower'; View = 'viewFacts'; Combo = 'cboFactsShow'; Index = 3 }, @{ Grid = 'gridVariables'; View = 'viewFacts'; Combo = 'cboFactsShow'; Index = 4 }
        @{ Grid = 'gridDeployedApps'; View = 'viewDeployments' }, @{ Grid = 'gridDeployedPrograms'; View = 'viewDeployments'; Combo = 'cboDeploymentShow'; Index = 1 }, @{ Grid = 'gridProductDetail'; View = 'viewDeployments'; Combo = 'cboDeploymentShow'; Index = 2 }
    )
    $script:LayoutCases = @(foreach ($g in $script:Grids) { foreach ($t in 'dark', 'light') { @{ Grid = $g.Grid; Theme = $t } } })
}

BeforeAll {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed) { return }
    . "$PSScriptRoot\WindowConfig.ps1"
    . "$PSScriptRoot\WindowMeasure.ps1"

    # Runs in the STA runspace: the whole page scenario on one window. It returns one object with what each step saw.
    $script:Scenario = {
        Import-Module (Join-Path $Root 'Module\DeviceInspectorCommon.psd1') -Force -DisableNameChecking
        $window = Open-TestWindow -XamlPath (Join-Path $Root 'MainWindow.xaml') -Dark $true -Width 1280 -Height 900
        try {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Root 'start-deviceinspector.ps1'), [ref]$null, [ref]$null)
        foreach ($name in 'Get-ActionTargetName', 'Get-ActionTargetResourceId', 'Test-DeviceActionReady', 'Get-ActionBlockText', 'Get-ActionGateText', 'Set-RunTooltip', 'Set-MenuItemState') {
            $def = $ast.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $name }, $true)
            . ([scriptblock]::Create($def.Extent.Text))
        }

        # The shell of the pages.
        $global:DiCall = New-Object System.Collections.ArrayList
        $global:DiLog = New-Object System.Collections.ArrayList
        $global:DiFail = $false
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS01'; SiteServer = 'cm01.contoso.com'; SiteCode = 'MCM'; Site = $null; Device = [pscustomobject]@{ Name = 'WS01' } }
        $script:ActionsEnabled = $false
        $script:IsBusy = $false
        $script:ActiveView = 'Device'
        $script:ButtonTips = @{}
        $script:RunList = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
        $script:ActionLogPath = Join-Path ([System.IO.Path]::GetTempPath()) ('di-pages-{0}.log' -f [guid]::NewGuid().ToString('N'))
        $script:LogComputer = ''
        $global:Prefs = @{ ServiceFilter = ''; HideTaskSequence = $false }
        function Add-LogLine { param($Message) [void]$global:DiLog.Add([string]$Message) }
        function Set-StatusText { param($Text) }
        function Write-ErrorLog { param($Message) }
        function Update-StatusBarSummary { }
        function Update-ControlState { Update-PageControlState }
        # The admin pages have their own test (AdminPages.Window.Tests.ps1).
        function Clear-AdminPageView { }
        function Update-AdminControlState { }
        function Save-DiPreferences { param($Prefs) }
        function Set-ActiveView { param($View) $script:ActiveView = $View }
        function Select-RowUnderPointer { param($Grid, $MouseArgs) }
        function Invoke-LogList { $script:LogComputer = 'WS01'; $window.FindName('gridLogFiles').ItemsSource = @([pscustomobject]@{ Name = 'PolicyAgent.log' }, [pscustomobject]@{ Name = 'CcmEval.log' }); Select-PendingLog }
        function Show-ValueDialog { param($Title, $Prompt, $Value, $Choices, $CheckText) [pscustomobject]@{ Value = '8530'; Choice = 'ADV_RetryCount'; Checked = $true } }
        function Invoke-DeviceAction {
            param($Name, $Message, $Function, $Parameters = @{}, $AfterRun, $Context, $Detail)
            [void]$global:DiCall.Add([pscustomobject]@{ Name = $Name; Message = $Message; Function = $Function; Parameters = $Parameters; Context = $Context })
        }
        function Start-BackgroundWork {
            param($Title, $Step, $Work, $Arguments, $OnDone)
            $state = @{ Result = $null; ErrorMsg = $null; ToolMessage = $null; Done = $false; Step = $Step }
            & $Work $Arguments $state
            & $OnDone $state
        }

        # The reads of the device.
        $script:at = '2026-12-13T15:02:11Z'
        function Get-DeviceInspectorService {
            param($ComputerName)
            if ($global:DiFail) { throw 'secret text of the exception' }
            $rows = @(
                [pscustomobject]@{ Name = 'CcmExec'; DisplayName = 'SMS Agent Host'; State = 'Running'; StartType = 'Automatic'; Role = 'Client'; IsClientRelated = $true; StartName = 'LocalSystem'; ProcessId = 10; Outcome = ''; PathName = 'C:\Windows\CCM\CcmExec.exe'; RequiredServices = @(); DependentServices = @() }
                [pscustomobject]@{ Name = 'Spooler'; DisplayName = 'Print Spooler'; State = 'Stopped'; StartType = 'Manual'; Role = ''; IsClientRelated = $false; StartName = 'LocalSystem'; ProcessId = 0; Outcome = ''; PathName = 'C:\Windows\System32\spoolsv.exe'; RequiredServices = @(); DependentServices = @() })
            [pscustomobject]@{ ComputerName = $ComputerName; ReadAt = $script:at; Succeeded = $true; Summary = ''; Services = $rows; Detail = @() }
        }
        function Get-DeviceInspectorHealth {
            param($ComputerName)
            [pscustomobject]@{ ComputerName = $ComputerName; Succeeded = $true; Summary = 'Checks: 1 passed.'; EvaluationTime = $script:at; NotifyOnly = $false; LogName = 'CcmEval.log'; Detail = @()
                Checks = @([pscustomobject]@{ Id = '1'; Description = 'Check one'; Status = 'Passed'; ResultType = '200'; ResultCode = '0'; ResultDetail = '' })
                Components = @([pscustomobject]@{ Name = 'CcmFramework'; DisplayName = 'CCM Framework'; Version = '5'; EnabledText = 'Yes' }) }
        }
        function Get-DeviceInspectorClientCheck {
            param($ComputerName)
            [pscustomobject]@{ ComputerName = $ComputerName; Succeeded = $true; Summary = 'Client checks: 1 passed.'; Detail = @(); Checks = @([pscustomobject]@{ Id = 'WMI'; Description = 'WMI'; Status = 'Passed'; Detail = 'ok' }) }
        }
        function Get-DeviceInspectorProcessList {
            param($ComputerName)
            $rows = @(
                [pscustomobject]@{ Name = 'notepad.exe'; ProcessId = 4321; ParentProcessId = 1; Owner = 'u'; SessionId = 1; ThreadCount = 2; WorkingSetBytes = 10485760; StartedAt = '2026-12-13T15:02:11.000000Z'; IsRecent = $true; ExecutablePath = 'C:\Windows\notepad.exe'; CommandLine = 'notepad.exe'; ProtectedReason = '' }
                [pscustomobject]@{ Name = 'csrss.exe'; ProcessId = 500; ParentProcessId = 1; Owner = 'SYSTEM'; SessionId = 0; ThreadCount = 9; WorkingSetBytes = 1048576; StartedAt = '2026-12-13T15:02:11.000000Z'; IsRecent = $false; ExecutablePath = ''; CommandLine = ''; ProtectedReason = 'Windows needs this process.' })
            [pscustomobject]@{ ComputerName = $ComputerName; ReadAt = $script:at; Count = 2; Processes = $rows; Problems = @(); Detail = @() }
        }
        function Get-DeviceInspectorBaselineList {
            param($ComputerName)
            $rows = @([pscustomobject]@{ Name = 'ScopeId_1/Baseline_1'; DisplayName = 'Baseline one'; Version = '3'; IsMachineTarget = $true; Compliance = 'Compliant'; LastEvaluation = $script:at; Status = 'Evaluated'; Report = '<x/>' })
            [pscustomobject]@{ ComputerName = $ComputerName; Read = $true; Summary = '1 baseline.'; Baselines = $rows; Total = 1; Compliant = 1; NonCompliant = 0; Other = 0; ProblemDetail = @() }
        }
        function ConvertFrom-DeviceInspectorComplianceReport {
            param($Report)
            [pscustomobject]@{ Read = $true; Summary = ''; Items = @([pscustomobject]@{ Name = 'Item'; Type = 'CI'; Version = '1'; Compliance = 'Compliant'; Severity = ''; Detected = $true; Depth = 0; Violations = @() }) }
        }
        function Get-DeviceInspectorHardwareFact {
            param($ComputerName)
            [pscustomobject]@{ Computer = $null; Bios = [pscustomobject]@{ Manufacturer = 'B'; Version = '1'; ReleaseDate = ''; SerialNumber = 'S'; SecureBoot = $true }; Volumes = @(); PhysicalDisks = @(); BitLockerRead = $true; BitLocker = @(); NetworkAdapters = @(); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorClientEvent {
            param($ComputerName)
            [pscustomobject]@{ Events = @([pscustomobject]@{ Time = $script:at; Log = 'Application'; Provider = 'CcmEval'; EventId = 1; Level = 'Error'; Message = 'text' }); MatchCount = 1; Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorAgentSetting {
            param($ComputerName)
            [pscustomobject]@{ SiteCode = 'MCM'; AutoAssignment = $true; HttpPort = 80; HttpsPort = 443; DnsSuffix = ''; InternetManagementPoint = ''; ProxyManagementPoint = ''; ServerLocatorPoint = ''; ClientId = 'G'; LogPath = 'C:\l'; LogShare = '\\ws01\c$\l'; SetupPath = 'C:\s'; SetupShare = '\\ws01\c$\s'; CachePath = 'C:\c'; CacheShare = '\\ws01\c$\c'; Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorPowerSetting {
            param($ComputerName)
            [pscustomobject]@{ PlanName = 'Balanced'; Settings = @([pscustomobject]@{ Name = 'Display'; OnPowerText = '10 minutes'; OnBatteryText = '5 minutes' }) }
        }
        function Get-DeviceInspectorCollectionVariable {
            param($ComputerName, $SiteServer, $SiteCode)
            $global:DiVariableSite = '{0}|{1}' -f $SiteServer, $SiteCode
            [pscustomobject]@{ Variables = @([pscustomobject]@{ Name = 'V'; CollectionId = 'MCM00012'; OnDevice = $true; Value = 'x'; ValueState = 'Read' }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorDeployedApplication {
            param($ComputerName)
            if ($global:DiFailDeployment) { return [pscustomobject]@{ Items = @(); Problems = @('Applications were not read.'); ProblemDetail = @() } }
            $rows = @(
                [pscustomobject]@{ Id = 'ScopeId_1/Application_1'; Revision = '3'; IsMachineTarget = $true; Name = 'Device app'; Publisher = 'p'; SoftwareVersion = '2'; Description = 'd'; ApplicabilityState = 'Applicable'; ResolvedState = 'Available'; InstallState = 'NotInstalled'; EvaluationState = 1; ErrorText = ''; Deadline = ''; LastEvaluation = $script:at; UserUIExperience = $true; AllowedActions = @('Install'); InProgressActions = @() }
                [pscustomobject]@{ Id = 'ScopeId_1/Application_2'; Revision = '1'; IsMachineTarget = $false; Name = 'User app'; Publisher = 'p'; SoftwareVersion = '1'; Description = ''; ApplicabilityState = 'Applicable'; ResolvedState = 'Installed'; InstallState = 'Installed'; EvaluationState = 1; ErrorText = ''; Deadline = ''; LastEvaluation = $script:at; UserUIExperience = $true; AllowedActions = @('Uninstall'); InProgressActions = @() })
            [pscustomobject]@{ Items = $rows; Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorDeployedProgram {
            param($ComputerName)
            [pscustomobject]@{ Items = @([pscustomobject]@{ Type = 'Package'; Source = 'Policy'; Name = 'Package one'; PackageName = 'P'; PackageID = 'MCM00012'; ProgramID = 'Install'; AdvertisementID = 'MCM20001'; Version = '1'; CommandLine = 'setup.exe'; IsRequired = $true; RepeatRunBehavior = 'RerunIfFail'; LastRunStatus = 'Succeeded'; LastRunTime = $script:at; Expires = ''; RestartRequired = $false; Policy = @{ ADV_RetryCount = 3 } }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorInstalledProductDetail {
            param($ComputerName)
            [pscustomobject]@{ Items = @([pscustomobject]@{ View = '64-bit'; KeyName = 'k'; Name = 'Product'; InstallLocation = 'C:\p'; InstallSource = 'C:\s'; EstimatedSizeKB = 2048 }); Problems = @() }
        }

        foreach ($view in 'Services', 'Health', 'Actions', 'Processes', 'Baselines', 'Facts', 'Deployments') { Set-Variable -Name ('btnView{0}' -f $view) -Value $window.FindName('btnView{0}' -f $view) }

        Set-Variable -Name gridLogFiles -Value $window.FindName('gridLogFiles')
        # The tool pages have their own tests (ToolPages.Window.Tests.ps1).
        function Clear-ToolPageView { }
        function Update-ToolPageControlState { }
        . (Join-Path $Root 'DeviceInspector.Pages.ps1')

        $out = @{}
        function Press($name) { $window.FindName($name).RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
        function OpenMenu($gridName) { $window.FindName($gridName).ContextMenu.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.ContextMenu]::OpenedEvent))) }
        function MenuEntry($gridName, $name) { Get-PageMenuItem -Items $window.FindName($gridName).ContextMenu.Items -Name $name }
        function Choose($gridName, $name) { (MenuEntry $gridName $name).RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.MenuItem]::ClickEvent))) }
        function RowCount($name) { @($window.FindName($name).ItemsSource).Count }
        function BoxText($name) { [string]$window.FindName($name).Text }
        function SelectFirst($gridName) { $window.FindName($gridName).SelectedIndex = 0 }
        function LastCall { $global:DiCall[$global:DiCall.Count - 1] }

        # Services
        Press 'btnServicesRefresh'
        $out.ServiceCount = RowCount 'gridServices'
        $window.FindName('txtServiceFilter').Text = 'spool*'
        $out.ServiceFiltered = RowCount 'gridServices'
        $window.FindName('txtServiceFilter').Text = ''
        SelectFirst 'gridServices'
        $out.ServiceDetail = BoxText 'txtServiceDetail'
        OpenMenu 'gridServices'
        $out.StopOffEnabled = (MenuEntry 'gridServices' 'menuServiceStop').IsEnabled
        $out.StopOffTip = [string](MenuEntry 'gridServices' 'menuServiceStop').ToolTip
        $script:ActionsEnabled = $true
        Update-ControlState
        OpenMenu 'gridServices'
        $out.StopOnEnabled = (MenuEntry 'gridServices' 'menuServiceStop').IsEnabled
        Choose 'gridServices' 'menuServiceStop'
        $out.StopCall = LastCall
        Choose 'gridServices' 'menuStartDisabled'
        $out.StartTypeCall = LastCall

        # Health
        Press 'btnHealthRefresh'
        $out.Health = @((RowCount 'gridHealthChecks'), (RowCount 'gridClientChecks'), (RowCount 'gridComponents'))
        $window.FindName('cboHealthShow').SelectedIndex = 2
        $out.HealthShown = @([string]$window.FindName('gridHealthChecks').Visibility, [string]$window.FindName('gridComponents').Visibility)
        $window.FindName('cboHealthShow').SelectedIndex = 0

        # Client actions
        Update-ActionHistory
        $out.ActionCount = RowCount 'gridClientActions'
        $out.ActionTotal = @(Get-DeviceInspectorClientAction).Count
        $grid = $window.FindName('gridClientActions')
        $grid.SelectedItem = @($grid.ItemsSource | Where-Object Name -EQ 'RestartDevice')[0]
        $out.RunEnabled = $window.FindName('btnRunClientAction').IsEnabled
        Press 'btnRunClientAction'
        $out.ActionCall = LastCall
        $grid.SelectedItem = @($grid.ItemsSource | Where-Object Name -EQ 'RequestMachinePolicy')[0]
        Press 'btnActionLog'
        $out.LogView = $script:ActiveView
        $out.LogRow = [string]$window.FindName('gridLogFiles').SelectedItem.Name

        # Processes
        Press 'btnProcessRefresh'
        $out.ProcessCount = RowCount 'gridProcesses'
        $processes = $window.FindName('gridProcesses')
        $processes.SelectedItem = @($processes.ItemsSource | Where-Object Name -EQ 'csrss.exe')[0]
        OpenMenu 'gridProcesses'
        $out.ProtectedEnabled = (MenuEntry 'gridProcesses' 'menuProcessStop').IsEnabled
        $out.ProtectedTip = [string](MenuEntry 'gridProcesses' 'menuProcessStop').ToolTip
        $processes.SelectedItem = @($processes.ItemsSource | Where-Object Name -EQ 'notepad.exe')[0]
        Choose 'gridProcesses' 'menuProcessStop'
        $out.ProcessCall = LastCall
        $window.FindName('txtRunCommand').Text = 'cmd.exe /c exit 0'
        Press 'btnStartProcess'
        $out.StartProcessCall = LastCall
        $window.FindName('txtProcessFilter').Text = 'notepad'
        $out.ProcessFiltered = RowCount 'gridProcesses'
        $out.MemoryText = [string]@($processes.ItemsSource)[0].MemoryText
        $out.StartedText = [string]@($processes.ItemsSource)[0].StartedText

        # Baselines
        Press 'btnBaselineRefresh'
        $out.BaselineCount = RowCount 'gridBaselines'
        SelectFirst 'gridBaselines'
        $out.ItemCount = RowCount 'gridBaselineItems'
        Press 'btnBaselineEvaluate'
        $out.BaselineCall = LastCall
        $window.FindName('txtBaselineFilter').Text = 'Baseline'
        $out.FilterKeepsItems = @([int][bool]$window.FindName('gridBaselines').SelectedItem, (RowCount 'gridBaselineItems'))
        $window.FindName('txtBaselineFilter').Text = ''

        # Device facts
        $combo = $window.FindName('cboFactsShow')
        $factGrids = 'gridHardware', 'gridEvents', 'gridAgentSettings', 'gridPower', 'gridVariables'
        $out.FactCount = @(for ($i = 0; $i -lt 5; $i++) { $combo.SelectedIndex = $i; Press 'btnFactsRefresh'; RowCount $factGrids[$i] })
        $out.VariableSite = $global:DiVariableSite
        $combo.SelectedIndex = 2
        $window.FindName('gridAgentSettings').SelectedItem = @($window.FindName('gridAgentSettings').ItemsSource | Where-Object ChangeName -EQ 'HttpPort')[0]
        Choose 'gridAgentSettings' 'menuSettingChange'
        $out.SettingCall = LastCall

        # Deployments
        Press 'btnDeploymentsRefresh'
        $out.AppCount = RowCount 'gridDeployedApps'
        $apps = $window.FindName('gridDeployedApps')
        $apps.SelectedItem = @($apps.ItemsSource | Where-Object Name -EQ 'User app')[0]
        OpenMenu 'gridDeployedApps'
        $out.UserAppEnabled = (MenuEntry 'gridDeployedApps' 'menuAppUninstall').IsEnabled
        $apps.SelectedItem = @($apps.ItemsSource | Where-Object Name -EQ 'Device app')[0]
        OpenMenu 'gridDeployedApps'
        $out.DeviceAppMenu = @((MenuEntry 'gridDeployedApps' 'menuAppInstall').IsEnabled, (MenuEntry 'gridDeployedApps' 'menuAppUninstall').IsEnabled, (MenuEntry 'gridDeployedApps' 'menuAppCancel').IsEnabled)
        Choose 'gridDeployedApps' 'menuAppInstall'
        $out.AppCall = LastCall
        $window.FindName('cboDeploymentShow').SelectedIndex = 1
        Press 'btnDeploymentsRefresh'
        SelectFirst 'gridDeployedPrograms'
        $out.ProgramDetail = BoxText 'txtDeploymentDetail'
        # The same kind again: the grid keeps the selected row, and the details must show it.
        $window.FindName('cboDeploymentShow').SelectedIndex = 0
        $window.FindName('cboDeploymentShow').SelectedIndex = 1
        $out.ProgramDetailAgain = BoxText 'txtDeploymentDetail'
        Choose 'gridDeployedPrograms' 'menuProgramRerun'
        $out.RerunCall = LastCall
        Choose 'gridDeployedPrograms' 'menuProgramPolicy'
        $out.PolicyCall = LastCall
        $window.FindName('cboDeploymentShow').SelectedIndex = 2
        Press 'btnDeploymentsRefresh'
        $out.SizeText = [string]@($window.FindName('gridProductDetail').ItemsSource)[0].SizeText
        Press 'btnEvalGlobal'
        $out.EvalCall = LastCall

        # A read that fails shows a fixed text.
        $global:DiFail = $true
        Press 'btnServicesRefresh'
        $out.FailSummary = BoxText 'txtServiceSummary'
        $out.FailCount = RowCount 'gridServices'
        $out.FailLog = $global:DiLog -join "`n"
        $global:DiFail = $false

        # A deployment read that returns problems and no row is a failed read.
        $global:DiFailDeployment = $true
        $window.FindName('cboDeploymentShow').SelectedIndex = 0
        Press 'btnDeploymentsRefresh'
        $out.DeploymentFail = BoxText 'txtDeploymentSummary'
        $global:DiFailDeployment = $false

        # The inspection of another device clears the pages.
        Press 'btnServicesRefresh'
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS02'; SiteServer = ''; SiteCode = ''; Site = $null; Device = [pscustomobject]@{ Name = 'WS02' } }
        Clear-PageView -ComputerName (Get-ActionTargetName)
        $out.AfterOtherDevice = @((RowCount 'gridServices'), (RowCount 'gridHealthChecks'), (RowCount 'gridProcesses'), (RowCount 'gridBaselines'), (RowCount 'gridProductDetail'))
        # A failure text of one device does not stay for the next, and a pending log name does not either.
        $global:DiFail = $true
        Press 'btnServicesRefresh'
        $global:DiFail = $false
        $script:PendingLogName = 'PolicyAgent.log'
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS03'; SiteServer = ''; SiteCode = ''; Site = $null; Device = [pscustomobject]@{ Name = 'WS03' } }
        Clear-PageView -ComputerName (Get-ActionTargetName)
        $out.FailThenOther = BoxText 'txtServiceSummary'
        $out.PendingLog = [string]$script:PendingLogName
        [pscustomobject]$out
        }
        finally { $window.Close() }
    }

    # The STA runspace reports only the message of an error, so the wrapper adds where it happened.
    $wrapped = [scriptblock]::Create(("try {{`n{0}`n}} catch {{ throw ('{{0}} | {{1}}' -f `$_, `$_.ScriptStackTrace) }}" -f $script:Scenario.ToString()))
    $script:Result = @(Invoke-WpfSta -Arguments @{} -Script $wrapped)[-1]

    # Every grid of every page, in both themes, at the minimum size and at the design size.
    $script:Layout = @{}
    $design = Get-DesignSize
    foreach ($dark in $true, $false) {
        foreach ($size in @(@{ W = 1024; H = 720 }, @{ W = $design.W; H = $design.H })) {
            $key = '{0}|{1}' -f $(if ($dark) { 'dark' } else { 'light' }), $size.W
            $grids = @(
                'gridServices|viewServices||0', 'gridHealthChecks|viewHealth|cboHealthShow|0', 'gridClientChecks|viewHealth|cboHealthShow|1', 'gridComponents|viewHealth|cboHealthShow|2',
                'gridClientActions|viewActions||0', 'gridActionHistory|viewActions||0', 'gridProcesses|viewProcesses||0', 'gridBaselines|viewBaselines||0', 'gridBaselineItems|viewBaselines||0',
                'gridHardware|viewFacts|cboFactsShow|0', 'gridEvents|viewFacts|cboFactsShow|1', 'gridAgentSettings|viewFacts|cboFactsShow|2', 'gridPower|viewFacts|cboFactsShow|3', 'gridVariables|viewFacts|cboFactsShow|4',
                'gridDeployedApps|viewDeployments|cboDeploymentShow|0', 'gridDeployedPrograms|viewDeployments|cboDeploymentShow|1', 'gridProductDetail|viewDeployments|cboDeploymentShow|2')
            $script:Layout[$key] = @(Invoke-WpfSta -Arguments @{ Dark = $dark; Config = $script:AppConfig; Rows = $script:SampleRows; Grids = $grids; W = $size.W; H = $size.H } -Script {
                    $cfg = $Arguments.Config
                    $w = Open-TestWindow -XamlPath (Join-Path $Root $cfg.Xaml) -Dark $Arguments.Dark -Width $Arguments.W -Height $Arguments.H
                    try {
                        foreach ($spec in $Arguments.Grids) {
                            $name, $view, $comboName, $index = $spec -split '\|'
                            foreach ($v in $cfg.Views) { $w.FindName($v.Container).Visibility = if ($v.Container -eq $view) { 'Visible' } else { 'Collapsed' } }
                            $container = $w.FindName($view)
                            foreach ($other in $Arguments.Rows.Keys) { $g = $w.FindName($other); if ($comboName -and $g.Parent -eq $container) { $g.Visibility = if ($other -eq $name) { 'Visible' } else { 'Collapsed' } } }
                            if ($comboName) { $w.FindName($comboName).SelectedIndex = [int]$index }
                            $grid = $w.FindName($name)
                            $grid.ItemsSource = @($Arguments.Rows[$name])
                            $grid.SelectedIndex = 0
                            Initialize-ShellTheme -Window $w -Dark $Arguments.Dark -Views $cfg.Views -OptionsButtonName $cfg.OptionsButton -LogLabelName $cfg.LogLabel -ActiveView @($cfg.Views | Where-Object { $_.Container -eq $view })[0].Name
                            $headers = @(Get-VisualDescendants $grid | Where-Object { $_ -is [System.Windows.Controls.Primitives.DataGridColumnHeadersPresenter] })
                            $rows = @(Get-VisualDescendants $grid | Where-Object { $_ -is [System.Windows.Controls.DataGridRow] })
                            [pscustomobject]@{
                                Grid = $name; Height = $grid.ActualHeight; HeaderHeight = $(if ($headers) { $headers[0].ActualHeight } else { 0 }); Rows = $rows.Count
                                Sideways = @(Get-VisualDescendants $grid | Where-Object { $_ -is [System.Windows.Controls.ScrollViewer] } | Select-Object -First 1 | Where-Object { $_.ExtentWidth -gt ($_.ViewportWidth + 1) }).Count
                                Text = @(Get-TextContrast $w); Clipped = @(Get-ClippedText $w); Offscreen = @(Get-OffscreenControls $w)
                            }
                        }
                    }
                    finally { $w.Close() }
                })
        }
    }
}

AfterAll {
    if ($script:WindowGuard.Allowed) { Close-WpfSession }
}

Describe 'Services page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'lists the services, filters them and shows the detail of a row' {
        $script:Result.ServiceCount | Should -Be 2
        $script:Result.ServiceFiltered | Should -Be 1
        $script:Result.ServiceDetail | Should -Match 'SMS Agent Host \(CcmExec\)'
    }

    It 'keeps the menu off while Enable Actions is off and says why' {
        $script:Result.StopOffEnabled | Should -BeFalse
        $script:Result.StopOffTip | Should -Be 'Turn on Enable Actions first.'
        $script:Result.StopOnEnabled | Should -BeTrue
    }

    It 'sends a stop and a startup type change through the guard, with the CcmExec warning' {
        $script:Result.StopCall.Function | Should -Be 'Invoke-DeviceInspectorServiceAction'
        $script:Result.StopCall.Parameters.Operation | Should -Be 'Stop'
        @($script:Result.StopCall.Parameters.Name) | Should -Be @('CcmExec')
        $script:Result.StopCall.Message | Should -Match 'CcmExec is the Configuration Manager client'
        $script:Result.StartTypeCall.Function | Should -Be 'Invoke-DeviceInspectorServiceStartTypeChange'
        $script:Result.StartTypeCall.Parameters.StartType | Should -Be 'Disabled'
    }

    It 'shows a fixed text when the read fails and keeps the exception text out of the window' {
        $script:Result.FailSummary | Should -Match '^The services were not listed'
        $script:Result.FailSummary | Should -Not -Match 'secret'
        $script:Result.FailLog | Should -Not -Match 'secret'
        $script:Result.FailCount | Should -Be 0
    }
}

Describe 'Health page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'fills the report, the checks and the components, and shows one of them' {
        $script:Result.Health | Should -Be @(1, 1, 1)
        $script:Result.HealthShown | Should -Be @('Collapsed', 'Visible')
    }
}

Describe 'Client actions page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'lists every client action of the module' {
        $script:Result.ActionCount | Should -Be $script:Result.ActionTotal
        $script:Result.ActionCount | Should -BeGreaterThan 20
    }

    It 'runs an action through the guard with its warning' {
        $script:Result.RunEnabled | Should -BeTrue
        $script:Result.ActionCall.Function | Should -Be 'Invoke-DeviceInspectorClientAction'
        $script:Result.ActionCall.Parameters.Name | Should -Be 'RestartDevice'
        $script:Result.ActionCall.Message | Should -Match 'Forced restart'
    }

    It 'opens the client log of an action on the Logs page' {
        $script:Result.LogView | Should -Be 'Logs'
        $script:Result.LogRow | Should -Be 'PolicyAgent.log'
    }
}

Describe 'Processes page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'lists, filters and formats the memory' {
        $script:Result.ProcessCount | Should -Be 2
        $script:Result.ProcessFiltered | Should -Be 1
        $script:Result.MemoryText | Should -Be '10.0 MB'
        $script:Result.StartedText | Should -Be '2026-12-13T15:02:11Z'
    }

    It 'keeps Stop Process off for a protected process and says why' {
        $script:Result.ProtectedEnabled | Should -BeFalse
        $script:Result.ProtectedTip | Should -Be 'Windows needs this process.'
    }

    It 'stops and starts a process through the guard' {
        $script:Result.ProcessCall.Function | Should -Be 'Invoke-DeviceInspectorProcessStop'
        $script:Result.ProcessCall.Parameters.ProcessId | Should -Be 4321
        $script:Result.ProcessCall.Parameters.StartedAt | Should -Be '2026-12-13T15:02:11.000000Z'
        $script:Result.StartProcessCall.Function | Should -Be 'Invoke-DeviceInspectorProcessStart'
        $script:Result.StartProcessCall.Parameters.CommandLine | Should -Be 'cmd.exe /c exit 0'
    }
}

Describe 'Compliance baselines page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'lists the baselines, shows the items and evaluates the selected instance' {
        $script:Result.BaselineCount | Should -Be 1
        $script:Result.ItemCount | Should -Be 1
        $script:Result.BaselineCall.Function | Should -Be 'Invoke-DeviceInspectorBaselineEvaluation'
        @($script:Result.BaselineCall.Parameters.Baseline).Count | Should -Be 1
        $script:Result.BaselineCall.Parameters.Baseline[0].Name | Should -Be 'ScopeId_1/Baseline_1'
        $script:Result.BaselineCall.Parameters.Baseline[0].Version | Should -Be '3'
        $script:Result.BaselineCall.Parameters.Baseline[0].IsMachineTarget | Should -BeTrue
    }
}

Describe 'Device facts page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'reads each of the five kinds into its grid' {
        $script:Result.FactCount.Count | Should -Be 5
        foreach ($n in $script:Result.FactCount) { $n | Should -BeGreaterThan 0 }
        $script:Result.VariableSite | Should -Be 'cm01.contoso.com|MCM'
    }

    It 'changes a client agent setting through the guard' {
        $script:Result.SettingCall.Function | Should -Be 'Set-DeviceInspectorAgentSetting'
        $script:Result.SettingCall.Parameters.Name | Should -Be 'HttpPort'
        $script:Result.SettingCall.Parameters.Value | Should -Be '8530'
        $script:Result.SettingCall.Parameters.RestartAgent | Should -BeTrue
    }
}

Describe 'Deployments page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'offers only the actions that the client allows, and none for a user-targeted application' {
        $script:Result.AppCount | Should -Be 2
        $script:Result.UserAppEnabled | Should -BeFalse
        $script:Result.DeviceAppMenu | Should -Be @($true, $false, $false)
    }

    It 'sends the application, program and evaluation actions through the guard' {
        $script:Result.AppCall.Function | Should -Be 'Invoke-DeviceInspectorDeploymentAction'
        @($script:Result.AppCall.Parameters.ApplicationId) | Should -Be @('ScopeId_1/Application_1')
        $script:Result.RerunCall.Function | Should -Be 'Invoke-DeviceInspectorProgramRerun'
        $script:Result.RerunCall.Parameters.PackageId | Should -Be 'MCM00012'
        $script:Result.PolicyCall.Function | Should -Be 'Set-DeviceInspectorDeploymentPolicyValue'
        $script:Result.PolicyCall.Parameters.PropertyName | Should -Be 'ADV_RetryCount'
        $script:Result.EvalCall.Parameters.Cycle | Should -Be 'GlobalEvaluation'
    }

    It 'shows the policy of a program and the size of an installed product' {
        $script:Result.ProgramDetail | Should -Match 'ADV_RetryCount: 3'
        $script:Result.ProgramDetailAgain | Should -Be $script:Result.ProgramDetail
        $script:Result.SizeText | Should -Be '2.0 MB'
    }
}

Describe 'Page state' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'keeps the items of the selected baseline when the filter changes' {
        $script:Result.FilterKeepsItems[1] | Should -Be $script:Result.FilterKeepsItems[0]
    }

    It 'shows the failure text when a deployment read returns no row and a problem' {
        $script:Result.DeploymentFail | Should -Match '^The deployments were not listed\.'
    }

    It 'asks for the refresh of the page after a failed change too' {
        $script:Result.BaselineCall.Context.AlwaysRefresh | Should -BeTrue
        $script:Result.RerunCall.Context.AlwaysRefresh | Should -BeTrue
    }

    It 'clears a failure text and a pending log name of the previous device' {
        $script:Result.FailThenOther | Should -Be 'Inspect a device, then select List Services.'
        $script:Result.PendingLog | Should -BeNullOrEmpty
    }

    It 'clears every page when another device is inspected' {
        $script:Result.AfterOtherDevice | Should -Be @(0, 0, 0, 0, 0)
    }
}

Describe 'Page layout of <Grid> in the <Theme> theme' -ForEach $script:LayoutCases -Skip:(-not $script:WindowGuard.Allowed) {
    It 'shows rows, headers on one line, no clipped text, no control outside the window and readable text' {
        foreach ($key in @($script:Layout.Keys | Where-Object { $_.StartsWith($Theme + '|') })) {
            $m = @($script:Layout[$key] | Where-Object Grid -EQ $Grid)[0]
            $m.Rows | Should -BeGreaterThan 0 -Because $key
            $m.Height | Should -BeGreaterThan 60 -Because $key
            $m.HeaderHeight | Should -BeLessOrEqual 26.5 -Because $key
            @($m.Clipped) | Should -BeNullOrEmpty -Because $key
            @($m.Offscreen) | Should -BeNullOrEmpty -Because $key
            $m.Sideways | Should -Be 0 -Because ('the grid does not scroll sideways, ' + $key)
            @($m.Text | Where-Object { $_.Ratio -lt 4.5 }) | Should -BeNullOrEmpty -Because $key
        }
    }
}
