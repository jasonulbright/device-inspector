#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Window tests of the pages of client maintenance, device lookup, scripts, the action catalog, tools, the report and
# event monitoring (DeviceInspector.AdminPages.ps1). The real main window is loaded, the real page files run on it, and
# the reads are functions of this test with the shape of the module results. No device and no site is contacted and no
# action runs: Invoke-DeviceAction records each call. The last part shows each grid of each page and measures it.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The STA runspace hands state between the stubs and the scenario through global variables.')]
param ()

BeforeDiscovery {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed -and -not $env:SUITE_WINDOW_GUARD_REPORTED) { Write-Host ('Window tests skipped: {0}.' -f $script:WindowGuard.Reason) }
    $script:LayoutCases = @(foreach ($g in 'gridMaintActions', 'gridRepairs', 'gridDcom', 'gridCandidates', 'gridCard', 'gridCatalog', 'gridMembers', 'gridBatchResult', 'gridScripts', 'gridSaved', 'gridScriptResults', 'gridCatalogActions', 'gridTools', 'gridFolders', 'gridReport', 'gridWatch') {
            foreach ($t in 'dark', 'light') { @{ Grid = $g; Theme = $t } }
        })
}

BeforeAll {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed) { return }
    . "$PSScriptRoot\WindowConfig.ps1"
    . "$PSScriptRoot\WindowMeasure.ps1"

    $script:Scenario = {
        Import-Module (Join-Path $Root 'Module\DeviceInspectorCommon.psd1') -Force -DisableNameChecking
        $window = Open-TestWindow -XamlPath (Join-Path $Root 'MainWindow.xaml') -Dark $true -Width 1280 -Height 900
        try {
        $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $Root 'start-deviceinspector.ps1'), [ref]$null, [ref]$null)
        foreach ($name in 'Get-ActionTargetName', 'Get-ActionTargetResourceId', 'Test-DeviceActionReady', 'Get-ActionBlockText', 'Get-ActionGateText', 'Set-RunTooltip', 'Set-MenuItemState', 'ConvertTo-TitleCaseText') {
            $def = $ast.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $name }, $true)
            . ([scriptblock]::Create($def.Extent.Text))
        }

        $global:DiCall = New-Object System.Collections.ArrayList
        $global:DiLog = New-Object System.Collections.ArrayList
        $global:DiFail = $false
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS01'; SiteServer = 'cm01.contoso.com'; SiteCode = 'MCM'; Site = $null; Device = [pscustomobject]@{ Name = 'WS01' } }
        $script:ActionsEnabled = $true
        $script:IsBusy = $false
        $script:ActiveView = 'Device'
        $script:ButtonTips = @{}
        $script:RunList = New-Object 'System.Collections.ObjectModel.ObservableCollection[object]'
        $script:ActionLogPath = Join-Path ([System.IO.Path]::GetTempPath()) ('di-pages-{0}.log' -f [guid]::NewGuid().ToString('N'))
        $script:LogComputer = ''
        $global:Prefs = @{ ServiceFilter = ''; HideTaskSequence = $false; SMSProvider = 'cm01.contoso.com'; SiteCode = 'MCM' }
        function Add-LogLine { param($Message) [void]$global:DiLog.Add([string]$Message) }
        function Set-StatusText { param($Text) }
        function Write-ErrorLog { param($Message) }
        function Update-StatusBarSummary { }
        function Update-ControlState { Update-PageControlState }
        function Save-DiPreferences { param($Prefs) }
        function Set-ActiveView { param($View) $script:ActiveView = $View }
        function Select-RowUnderPointer { param($Grid, $MouseArgs) }
        function Show-ThemedMessage { param($Owner, $Title, $Message, $Buttons, $Icon) 'No' }
        function Invoke-DeviceAction {
            param($Name, $Message, $Function, $Parameters = @{}, $AfterRun, $Context, $Detail, [switch]$SiteAction, [string[]]$TargetName)
            [void]$global:DiCall.Add([pscustomobject]@{ Name = $Name; Message = $Message; Function = $Function; Parameters = $Parameters; TargetName = $TargetName; AfterRun = $AfterRun; Context = $Context })
        }
        function Start-BackgroundWork {
            param($Title, $Step, $Work, $Arguments, $OnDone)
            $state = @{ Result = $null; ErrorMsg = $null; ToolMessage = $null; Done = $false; Step = $Step }
            & $Work $Arguments $state
            & $OnDone $state
        }

        # The reads.
        $script:at = '2026-12-13T15:02:11Z'
        function Get-DeviceInspectorWmiRepositoryState { param($ComputerName) [pscustomobject]@{ ComputerName = $ComputerName; State = 'Consistent'; ExitCode = 0; Text = 'WMI repository is consistent' } }
        function Get-DeviceInspectorDcomPermission {
            param($ComputerName)
            if ($global:DiFail) { throw 'secret text of the exception' }
            [pscustomobject]@{ Name = 'MachineLaunchRestriction'; Sddl = 'O:BAG:BAD:(A;;CC;;;WD)'; Succeeded = $true; Note = '' }
        }
        function Get-DeviceInspectorClientSetupDefault { param($ComputerName) [pscustomobject]@{ ManagementPoint = 'cm01.contoso.com'; SiteCode = 'MCM'; ClientVersion = '5'; ClientService = $true; CacheSizeMB = 5120; UsePkiCert = $false; Property = $null; SetupRunning = $false; SetupFile = $true } }
        function Find-DeviceInspectorDevice {
            param($SearchText, $SiteServer, $SiteCode)
            [pscustomobject]@{ Status = 'Found'; Message = ''; MatchedBy = 'Name'; Candidate = @([pscustomobject]@{ Name = 'WS07'; ResourceId = 16777230; Domain = 'CONTOSO' })
                Device = [pscustomobject]@{ Name = 'WS07'; ResourceId = 16777230; Domain = 'CONTOSO'; OperatingSystem = 'Windows'; SerialNumber = 'S'; MacAddress = @('00:11', '00:22'); LastHardwareScan = $script:at; LastLogonUser = 'u'; DistinguishedName = 'CN=WS07'; AdLastLogon = $script:at } }
        }
        function Get-DeviceInspectorCollectionCatalog { param($SiteServer, $SiteCode) [pscustomobject]@{ Count = 2; Warning = ''; Collection = @([pscustomobject]@{ CollectionID = 'MCM00012'; Name = 'Pilot'; MemberCount = 2; Comment = ''; IsBuiltIn = $false }, [pscustomobject]@{ CollectionID = 'SMS00001'; Name = 'All Systems'; MemberCount = 9; Comment = ''; IsBuiltIn = $true }) } }
        function Get-DeviceInspectorCollectionMemberList {
            param($SiteServer, $SiteCode, $CollectionId)
            foreach ($n in 'WS01', 'WS02', 'WS03') { [pscustomobject]@{ Name = $n; ResourceId = 16777221; Domain = 'CONTOSO'; RuleSource = 'Direct'; LastSeen = $script:at } }
        }
        function Get-DeviceInspectorScriptLibrary {
            [pscustomobject]@{ Name = 'Get-Uptime'; Tier = 'Shipped'; Folder = ''; Description = 'Uptime'; Status = 'Valid'; Changes = $false; Disruptive = $false; Sha256 = 'AB' }
            [pscustomobject]@{ Name = 'Clear-Temp'; Tier = 'User'; Folder = 'Disk'; Description = 'Temp'; Status = 'NotSigned'; Changes = $true; Disruptive = $false; Sha256 = 'CD' }
        }
        function Get-DeviceInspectorScriptPreview { param($Script) 'Get-CimInstance Win32_OperatingSystem' }
        function Get-DeviceInspectorSavedScript { [pscustomobject]@{ Name = 'Mine'; Text = 'hostname'; LastRun = '' } }
        function Get-DeviceInspectorScriptStoreWarning { '' }
        function Test-DeviceInspectorScriptRun { param($Script, $Policy, [switch]$MultiDevice) [pscustomobject]@{ Allowed = $true; Reason = '' } }
        function Get-DeviceInspectorScriptConfirmText { param($Script, $ComputerName) 'Run the script.' }
        function Get-DeviceInspectorActionCatalog {
            param($ComputerName)
            [pscustomobject]@{ Message = ''; Problems = @(); Actions = @(
                    [pscustomobject]@{ Id = 'builtin.one'; Name = 'Flush the DNS cache'; Category = 'Network'; Tooltip = 'Flushes.'; Source = 'Built-in'; RunsOn = 'Target'; ConfirmationTier = 'normal'; Parameters = @(); PackSha256 = ''; DisabledReason = '' }
                    [pscustomobject]@{ Id = 'pack.two'; Name = 'Pack action'; Category = 'Packs'; Tooltip = 'Pack.'; Source = 'Pack'; RunsOn = 'Target'; ConfirmationTier = 'destructive'; Parameters = @(); PackSha256 = 'EF'; DisabledReason = 'The pack changed.' }) }
        }
        function Get-DeviceInspectorParameterForm { param($Action, $ComputerName) [pscustomobject]@{ Header = 'Parameters'; Fields = @([pscustomobject]@{ Name = 'Force'; Label = 'Force'; Type = 'Boolean'; Help = 'Force it.'; Value = 'false'; Choices = @() }, [pscustomobject]@{ Name = 'Mode'; Label = 'Mode'; Type = 'Choice'; Help = ''; Value = 'A'; Choices = @('A', 'B') }) } }
        function Test-DeviceInspectorParameterValue { param($Definition, $Value, [switch]$LocalPath) [pscustomobject]@{ Valid = $true; Values = $Value; Errors = @() } }
        function Get-DeviceInspectorActionConfirmText { param($Action, $ComputerName) 'Run it.' }
        function Get-DeviceInspectorTool {
            [pscustomobject]@{ Name = 'ComputerManagement'; Title = 'Computer Management'; Available = $true; Path = 'C:\Windows\System32\compmgmt.msc'; Message = '' }
        }
        function Get-DeviceInspectorFolder { param($ComputerName) [pscustomobject]@{ Name = 'Client logs'; Path = '\\WS01\c$\Windows\CCM\Logs' } }
        function Get-DeviceInspectorToolLastLaunch { param($Path, $ComputerName) }
        function Get-DeviceInspectorWorkstationReport {
            param($ComputerName, $HiddenSection)
            $global:DiHidden = @($HiddenSection)
            [pscustomobject]@{ ComputerName = $ComputerName; CollectedAt = $script:at; Sections = @(
                    [pscustomobject]@{ Key = 'Identity'; Title = 'Identity'; Status = 'OK'; Rows = @([pscustomobject]@{ Name = 'Name'; Value = 'WS01' }) }
                    [pscustomobject]@{ Key = 'Tpm'; Title = 'TPM'; Status = 'Failed'; Rows = @() }) }
        }
        function Get-DeviceInspectorPolicyBody { param($DownloadSource, $ManagementPoint) [pscustomobject]@{ Succeeded = $true; Summary = 'Read.'; Xml = '<Policy/>' } }

        # The watch runs in a runspace of its own, with functions of this test.
        function New-WatchRunspaceStub {
            $rs = [runspacefactory]::CreateRunspace()
            $rs.Open()
            $ps = [powershell]::Create()
            $ps.Runspace = $rs
            [void]$ps.AddScript({
                    function global:Start-DeviceInspectorClientEventWatch { param($ComputerName) [pscustomobject]@{ ComputerName = $ComputerName; ManagementPoint = 'cm01.contoso.com' } }
                    function global:Receive-DeviceInspectorClientEvent { param($Watch) [pscustomobject]@{ Time = [datetime]'2026-12-13T15:02:11'; ClassName = 'CCM_PolicyAgent_PolicyDownloadStarted'; Properties = @(); IsPolicyDownloadStart = $true; DownloadSource = 'http://cm01/SMS_MP/x' } }
                    function global:Stop-DeviceInspectorClientEventWatch { param($Watch) }
                })
            [void]$ps.Invoke()
            $ps.Dispose()
            return $rs
        }
        function Close-SuiteBgRunspace { param($Runspace) if ($Runspace) { $Runspace.Dispose() } }

        foreach ($view in 'Services', 'Health', 'Actions', 'Processes', 'Baselines', 'Facts', 'Deployments') { Set-Variable -Name ('btnView{0}' -f $view) -Value $window.FindName('btnView{0}' -f $view) }
        Set-Variable -Name gridLogFiles -Value $window.FindName('gridLogFiles')
        Set-Variable -Name gridDeviceList -Value $window.FindName('gridDeviceList')
        # The tool pages have their own tests (ToolPages.Window.Tests.ps1).
        function Clear-ToolPageView { }
        function Update-ToolPageControlState { }
        . (Join-Path $Root 'DeviceInspector.Pages.ps1')
        . (Join-Path $Root 'DeviceInspector.AdminPages.ps1')
        $script:RealNewWatchRunspace = ${function:New-WatchRunspace}
        function New-WatchRunspace { New-WatchRunspaceStub }

        $out = @{}
        function Press($name) { $window.FindName($name).RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
        function RowCount($name) { @($window.FindName($name).ItemsSource).Count }
        function BoxText($name) { [string]$window.FindName($name).Text }
        function SelectFirst($gridName) { $window.FindName($gridName).SelectedIndex = 0 }
        function IsOn($name) { [bool]$window.FindName($name).IsEnabled }
        function LastCall { $global:DiCall[$global:DiCall.Count - 1] }

        # Maintenance
        $out.MaintCount = RowCount 'gridMaintActions'
        $out.RunBeforeSelect = IsOn 'btnMaintRun'
        SelectFirst 'gridMaintActions'
        Update-ControlState
        Press 'btnMaintRun'
        $out.MaintCall = LastCall
        $window.FindName('cboMaintShow').SelectedIndex = 1
        $out.RepairCount = RowCount 'gridRepairs'
        SelectFirst 'gridRepairs'
        Press 'btnMaintRun'
        $out.RepairCall = LastCall
        Press 'btnWmiCheck'
        $out.WmiText = BoxText 'txtMaintSummary'
        $window.FindName('cboMaintShow').SelectedIndex = 3
        $global:DiFail = $true
        Press 'btnDcomRead'
        $out.DcomFail = BoxText 'txtMaintSummary'
        $global:DiFail = $false
        Press 'btnDcomRead'
        SelectFirst 'gridDcom'
        Press 'btnDcomReset'
        $out.DcomCall = LastCall
        $window.FindName('cboMaintShow').SelectedIndex = 2
        Press 'btnSetupRead'
        $out.SetupMp = BoxText 'txtSetupMp'
        Press 'btnSetupInstall'
        $out.InstallCall = LastCall
        $before = $global:DiCall.Count
        $window.FindName('txtSetupCode').Text = 'x y'
        Press 'btnSetupInstall'
        $out.BadSiteCalls = $global:DiCall.Count - $before

        # The Client Reinstall values of Options reach the install, its confirmation and the install script.
        $global:Prefs.ReinstallManagementPoint = 'mp02.contoso.com'
        $global:Prefs.ReinstallSource = 'C:\ClientSource'
        $global:Prefs.ReinstallNoCrlCheck = $true
        $global:Prefs.ReinstallArgument = 'FSP=fsp01.contoso.com'
        Press 'btnSetupRead'
        $out.SavedMp = BoxText 'txtSetupMp'
        Press 'btnSetupInstall'
        $out.OptionCall = LastCall
        Press 'btnSetupScript'
        $out.OptionScript = BoxText 'txtSetupScript'
        foreach ($name in 'ReinstallManagementPoint', 'ReinstallSource', 'ReinstallNoCrlCheck', 'ReinstallArgument') { $global:Prefs.Remove($name) }

        # Lookup
        $window.FindName('txtLookupText').Text = 'WS07'
        Press 'btnLookupFind'
        $out.Card = @((RowCount 'gridCandidates'), (RowCount 'gridCard'))
        $window.FindName('txtReimageId').Text = 'MCM00020'
        Press 'btnReimage'
        $out.ReimageCall = LastCall
        Press 'btnSiteDelete'
        $out.DeleteCall = LastCall
        # The hook of the removal acts on a real success only, not on a dry run or a failure.
        $deleteCard = @((RowCount 'gridCandidates'), (RowCount 'gridCard'))
        foreach ($result in @(@{ Succeeded = $true; DryRun = $true }, @{ Succeeded = $false; DryRun = $false })) {
            & $out.DeleteCall.AfterRun ([pscustomobject]$result) $out.DeleteCall.Context
        }
        $out.DeleteKept = @((RowCount 'gridCandidates'), (RowCount 'gridCard')) + @([string](BoxText 'txtLookupSummary') -match 'deleted')
        $out.DeleteDryCard = $deleteCard
        & $out.DeleteCall.AfterRun ([pscustomobject]@{ Succeeded = $true; DryRun = $false }) $out.DeleteCall.Context
        $out.DeleteDone = @((RowCount 'gridCandidates'), (RowCount 'gridCard'), (BoxText 'txtLookupSummary'))
        Press 'btnLookupFind'

        # The watch runspace takes the connection options of the settings.
        $global:DiShellRunspace = $null
        function New-SuiteBgRunspace { param($ModulePath, $LogPath) 'runspace-of-the-watch' }
        function Set-ShellRunspaceConnection { param($Runspace) $global:DiShellRunspace = $Runspace }
        Set-Variable -Name __modulePath -Value 'module'
        $script:ToolLogPath = 'tool.log'
        $out.WatchRunspace = & $script:RealNewWatchRunspace
        $out.WatchConnection = $global:DiShellRunspace
        $window.FindName('cboLookupShow').SelectedIndex = 1
        Press 'btnCatalogRead'
        $window.FindName('txtCatalogFilter').Text = 'pilot'
        $out.CatalogFiltered = RowCount 'gridCatalog'
        SelectFirst 'gridCatalog'
        Press 'btnUseCollection'
        $out.UsedCollection = BoxText 'txtBatchCollection'
        Press 'btnMembersRead'
        $members = $window.FindName('gridMembers')
        [void]$members.SelectedItems.Add($members.Items[0])
        [void]$members.SelectedItems.Add($members.Items[2])
        $out.RemoveContent = [string]$window.FindName('btnMembersRemove').Content
        Press 'btnMembersRemove'
        $out.MemberCall = LastCall
        $window.FindName('txtBatchNames').Text = "WS10`r`nWS11`r`nws10"
        $out.AddContent = [string]$window.FindName('btnBatchAdd').Content
        Press 'btnBatchAdd'
        $out.AddCall = LastCall
        $window.FindName('txtBatchCollection').Text = 'MCM00099'
        $out.MembersAfterIdChange = RowCount 'gridMembers'

        # Scripts
        Press 'btnScriptScan'
        $out.ScriptCount = RowCount 'gridScripts'
        SelectFirst 'gridScripts'
        $out.Preview = BoxText 'txtScriptPreview'
        Press 'btnScriptRun'
        $out.ScriptCall = LastCall
        $window.FindName('txtScriptTargets').Text = 'WS01, WS02'
        $out.ListedContent = [string]$window.FindName('btnScriptRunList').Content
        Press 'btnScriptRunList'
        $out.ListedCall = LastCall
        $window.FindName('cboScriptShow').SelectedIndex = 1
        SelectFirst 'gridSaved'
        $out.EditorText = BoxText 'txtScriptEditor'
        $out.OptOut = @([bool]$window.FindName('chkScriptUnsigned').IsChecked, [bool]$window.FindName('chkScriptAnySigner').IsChecked)

        # Action catalog
        Press 'btnCatalogList'
        $out.ActionNames = @($window.FindName('gridCatalogActions').ItemsSource | ForEach-Object ActionText)
        SelectFirst 'gridCatalogActions'
        $out.FieldCount = $window.FindName('panelParameters').Children.Count
        Press 'btnCatalogRun'
        $out.CatalogCall = LastCall
        $window.FindName('gridCatalogActions').SelectedIndex = 1
        $out.DisabledRun = IsOn 'btnCatalogRun'

        # Tools
        Press 'btnToolsList'
        $out.ToolCounts = @((RowCount 'gridTools'), (RowCount 'gridFolders'))
        SelectFirst 'gridTools'
        Press 'btnToolStart'
        $out.ToolCall = LastCall
        SelectFirst 'gridFolders'
        Press 'btnFolderOpen'
        $out.FolderCall = LastCall

        # Report
        $out.SectionCount = $window.FindName('panelSections').Children.Count
        $window.FindName('panelSections').Children[0].IsChecked = $false
        Press 'btnReportRead'
        $out.Hidden = $global:DiHidden
        $out.ReportRows = @($window.FindName('gridReport').ItemsSource | ForEach-Object { '{0}|{1}|{2}' -f $_.Section, $_.Name, $_.Value })

        # Event monitoring
        Press 'btnWatchStart'
        [void]$script:WatchStart.Handle.AsyncWaitHandle.WaitOne(20000)
        Receive-EventWatch
        Receive-EventWatch
        $out.WatchCount = $script:WatchRows.Count
        SelectFirst 'gridWatch'
        Press 'btnPolicyBody'
        $out.PolicyText = BoxText 'txtWatchDetail'
        Press 'btnWatchStop'
        $out.AfterStop = @([bool]$script:Watch, (IsOn 'btnWatchStart'))

        # The inspection of another device clears the pages of the device and stops the watch.
        Press 'btnWatchStart'
        [void]$script:WatchStart.Handle.AsyncWaitHandle.WaitOne(20000)
        Receive-EventWatch
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS02'; SiteServer = ''; SiteCode = ''; Site = $null; Device = [pscustomobject]@{ Name = 'WS02' } }
        Clear-PageView -ComputerName (Get-ActionTargetName)
        $out.AfterOtherDevice = @((RowCount 'gridDcom'), (RowCount 'gridTools'), (RowCount 'gridFolders'), (RowCount 'gridReport'), $script:WatchRows.Count, [int][bool]$script:Watch, (BoxText 'txtSetupValues').Length)

        # A read of one device that ends after another device is on screen is dropped.
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS03'; SiteServer = ''; SiteCode = ''; Site = $null; Device = [pscustomobject]@{ Name = 'WS03' } }
        $script:AdminRead = @{ Label = 'x'; Computer = 'WS02'; OnResult = { param($r) $global:DiLate = $true }; OnFail = { } }
        $global:DiLate = $false
        Complete-AdminRead -Result @(1) -ErrorMessage ''
        $out.Late = $global:DiLate
        $out.Log = $global:DiLog -join "`n"
        [pscustomobject]$out
        }
        finally { $window.Close() }
    }

    # The test files share one STA session. Functions that the scenario defines (stubs and page code) must not stay in it for the next file.
    $wrapped = [scriptblock]::Create(("`$diBefore = @{{}}; Get-ChildItem function: | ForEach-Object {{ `$diBefore[`$_.Name] = `$_.ScriptBlock }}`ntry {{`n{0}`n}} catch {{ throw ('{{0}} | {{1}}' -f `$_, `$_.ScriptStackTrace) }}`nfinally {{ Get-ChildItem function: | Where-Object {{ -not `$_.ModuleName -and [string]`$diBefore[`$_.Name] -ne [string]`$_.ScriptBlock }} | ForEach-Object {{ if (`$diBefore[`$_.Name]) {{ Set-Item -LiteralPath ('function:global:{{0}}' -f `$_.Name) -Value `$diBefore[`$_.Name] -Force }} else {{ Remove-Item -LiteralPath ('function:{{0}}' -f `$_.Name) -Force }} }} }}" -f $script:Scenario.ToString()))
    $script:Result = @(Invoke-WpfSta -Arguments @{} -Script $wrapped)[-1]

    # Every grid of every page, in both themes, at the minimum size and at the design size.
    $script:Layout = @{}
    $design = Get-DesignSize
    foreach ($dark in $true, $false) {
        foreach ($size in @(@{ W = 1024; H = 720 }, @{ W = $design.W; H = $design.H })) {
            $key = '{0}|{1}' -f $(if ($dark) { 'dark' } else { 'light' }), $size.W
            # grid|view|combo|index|panel
            $grids = @(
                'gridMaintActions|viewMaintenance|cboMaintShow|0|', 'gridRepairs|viewMaintenance|cboMaintShow|1|', 'gridDcom|viewMaintenance|cboMaintShow|3|',
                'gridCandidates|viewLookup|cboLookupShow|0|panelLookup', 'gridCard|viewLookup|cboLookupShow|0|panelLookup', 'gridCatalog|viewLookup|cboLookupShow|1|panelCatalog',
                'gridMembers|viewLookup|cboLookupShow|2|panelBatch', 'gridBatchResult|viewLookup|cboLookupShow|2|panelBatch',
                'gridScripts|viewScripts|cboScriptShow|0|panelScriptLibrary', 'gridSaved|viewScripts|cboScriptShow|1|panelScriptEditor', 'gridScriptResults|viewScripts|cboScriptShow|2|panelScriptResults',
                'gridCatalogActions|viewCatalog|||', 'gridTools|viewTools|||', 'gridFolders|viewTools|||', 'gridReport|viewReport|||', 'gridWatch|viewMonitor|||')
            $script:Layout[$key] = @(Invoke-WpfSta -Arguments @{ Dark = $dark; Config = $script:AppConfig; Rows = $script:SampleRows; Grids = $grids; W = $size.W; H = $size.H } -Script {
                    $cfg = $Arguments.Config
                    $w = Open-TestWindow -XamlPath (Join-Path $Root $cfg.Xaml) -Dark $Arguments.Dark -Width $Arguments.W -Height $Arguments.H
                    try {
                        foreach ($spec in $Arguments.Grids) {
                            $name, $view, $comboName, $index, $panel = $spec -split '\|'
                            foreach ($v in $cfg.Views) { $w.FindName($v.Container).Visibility = if ($v.Container -eq $view) { 'Visible' } else { 'Collapsed' } }
                            if ($view -eq 'viewMaintenance') { foreach ($n in 'gridMaintActions', 'gridRepairs', 'gridDcom') { $w.FindName($n).Visibility = if ($n -eq $name) { 'Visible' } else { 'Collapsed' } } }
                            if ($panel) {
                                $panels = switch ($view) { 'viewLookup' { 'panelLookup', 'panelCatalog', 'panelBatch' } default { 'panelScriptLibrary', 'panelScriptEditor', 'panelScriptResults' } }
                                foreach ($p in $panels) { $w.FindName($p).Visibility = if ($p -eq $panel) { 'Visible' } else { 'Collapsed' } }
                            }
                            if ($comboName) { $w.FindName($comboName).SelectedIndex = [int]$index }
                            $grid = $w.FindName($name)
                            $grid.ItemsSource = @($Arguments.Rows[$name])
                            $grid.SelectedIndex = 0
                            Initialize-ShellTheme -Window $w -Dark $Arguments.Dark -Views $cfg.Views -OptionsButtonName $cfg.OptionsButton -LogLabelName $cfg.LogLabel -ActiveView @($cfg.Views | Where-Object { $_.Container -eq $view })[0].Name
                            $headers = @(Get-VisualDescendants $grid | Where-Object { $_ -is [System.Windows.Controls.Primitives.DataGridColumnHeadersPresenter] })
                            $rows = @(Get-VisualDescendants $grid | Where-Object { $_ -is [System.Windows.Controls.DataGridRow] })
                            [pscustomobject]@{
                                Grid = $name; Height = $grid.ActualHeight; HeaderHeight = $(if ($headers) { $headers[0].ActualHeight } else { 0 }); Rows = $rows.Count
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

Describe 'Maintenance page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'runs a maintenance action and a repair through the guard, only after a selection' {
        $script:Result.MaintCount | Should -BeGreaterThan 20
        $script:Result.RunBeforeSelect | Should -BeFalse
        $script:Result.MaintCall.Function | Should -Be 'Invoke-DeviceInspectorMaintenanceAction'
        $script:Result.RepairCount | Should -Be 6
        $script:Result.RepairCall.Function | Should -Be 'Invoke-DeviceInspectorRepair'
        $script:Result.RepairCall.Parameters.Name | Should -Be 'SalvageWmiRepository'
        $script:Result.WmiText | Should -Be 'WS01: the WMI repository is consistent.'
    }

    It 'reads and resets a DCOM permission, and shows a fixed text when the read fails' {
        $script:Result.DcomFail | Should -Match '^The permissions were not read'
        $script:Result.Log | Should -Not -Match 'secret'
        $script:Result.DcomCall.Parameters.Name | Should -Be 'MachineLaunchRestriction'
    }

    It 'installs the client with the values of the boxes and refuses a bad site code' {
        $script:Result.SetupMp | Should -Be 'cm01.contoso.com'
        $script:Result.InstallCall.Function | Should -Be 'Invoke-DeviceInspectorClientInstall'
        $script:Result.InstallCall.Parameters.SiteCode | Should -Be 'MCM'
        $script:Result.BadSiteCalls | Should -Be 0
    }

    It 'passes the Client Reinstall values of Options to the install, the confirmation and the install script' {
        $script:Result.SavedMp | Should -Be 'mp02.contoso.com'
        $parameters = $script:Result.OptionCall.Parameters
        $parameters.ManagementPoint | Should -Be 'mp02.contoso.com'
        $parameters.Source | Should -Be 'C:\ClientSource'
        $parameters.NoCrlCheck | Should -BeTrue
        $parameters.SetupArgument | Should -Be 'FSP=fsp01.contoso.com'
        $script:Result.OptionCall.Message | Should -Match 'Command line: ccmsetup\.exe .*/mp:mp02\.contoso\.com .*/NoCRLCheck .*FSP=fsp01\.contoso\.com'
        $script:Result.OptionScript | Should -Match 'NoCRLCheck'
        $script:Result.OptionScript | Should -Match 'fsp01\.contoso\.com'
    }
}

Describe 'Device Lookup page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'acts on the found device only, with its resource ID' {
        $script:Result.Card | Should -Be @(1, 10)
        @($script:Result.ReimageCall.TargetName) | Should -Be @('WS07')
        $script:Result.ReimageCall.Parameters.ExpectedResourceId | Should -Be 16777230
        $script:Result.DeleteCall.Function | Should -Be 'Remove-DeviceInspectorSiteDevice'
        @($script:Result.DeleteCall.TargetName) | Should -Be @('WS07')
    }

    It 'keeps the lookup after a dry run or a failed removal and clears it after a real one' {
        $script:Result.DeleteKept | Should -Be @($script:Result.DeleteDryCard[0], $script:Result.DeleteDryCard[1], $false)
        $script:Result.DeleteDone[0] | Should -Be 0
        $script:Result.DeleteDone[1] | Should -Be 0
        $script:Result.DeleteDone[2] | Should -Match 'The record is deleted'
    }

    It 'removes exactly the selected members and shows their number' {
        $script:Result.CatalogFiltered | Should -Be 1
        $script:Result.UsedCollection | Should -Be 'MCM00012'
        $script:Result.RemoveContent | Should -Be 'Remove Selected (2)...'
        @($script:Result.MemberCall.TargetName) | Should -Be @('WS01', 'WS03')
        $script:Result.MemberCall.Parameters.Operation | Should -Be 'Remove'
        $script:Result.MembersAfterIdChange | Should -Be 0
    }

    It 'adds the listed devices once each and shows their number' {
        $script:Result.AddContent | Should -Be 'Add Devices (2)...'
        @($script:Result.AddCall.TargetName) | Should -Be @('WS10', 'WS11')
        $script:Result.AddCall.Parameters.CollectionId | Should -Be 'MCM00012'
    }
}

Describe 'Scripts page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'runs the selected script on the inspected device and on the listed devices' {
        $script:Result.ScriptCount | Should -Be 2
        $script:Result.Preview | Should -Match 'Win32_OperatingSystem'
        $script:Result.ScriptCall.Function | Should -Be 'Invoke-DeviceInspectorPageScript'
        $script:Result.ScriptCall.TargetName | Should -BeNullOrEmpty
        $script:Result.ListedContent | Should -Be 'Run on Listed Devices (2)...'
        @($script:Result.ListedCall.TargetName) | Should -Be @('WS01', 'WS02')
    }

    It 'fills the editor from a saved script and starts with both signature options off' {
        $script:Result.EditorText | Should -Be 'hostname'
        $script:Result.OptOut | Should -Be @($false, $false)
    }
}

Describe 'Action Catalog page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'builds the parameter fields, runs through the guard and keeps an unavailable action off' {
        $script:Result.ActionNames | Should -Be @('Flush the DNS Cache', 'Pack action')
        $script:Result.FieldCount | Should -BeGreaterThan 3
        $script:Result.CatalogCall.Parameters.ActionId | Should -Be 'builtin.one'
        $script:Result.CatalogCall.Parameters.Parameter.Mode | Should -Be 'A'
        $script:Result.DisabledRun | Should -BeFalse
    }
}

Describe 'Tools and Report pages' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'starts a tool and opens a folder of the inspected device through the guard' {
        $script:Result.ToolCounts | Should -Be @(1, 1)
        $script:Result.ToolCall.Function | Should -Be 'Start-DeviceInspectorTool'
        @($script:Result.ToolCall.TargetName) | Should -Be @('WS01')
        $script:Result.FolderCall.Parameters.Folder | Should -Be 'Client logs'
    }

    It 'leaves a cleared section out of the read and shows a failed section' {
        $script:Result.SectionCount | Should -BeGreaterThan 10
        @($script:Result.Hidden) | Should -Be @('Identity')
        $script:Result.ReportRows | Should -Contain 'TPM|Status|Failed'
    }
}

Describe 'Event Monitoring page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'starts a watch, lists the events, reads a policy and stops' {
        $script:Result.WatchCount | Should -BeGreaterThan 0
        $script:Result.PolicyText | Should -Be '<Policy/>'
        $script:Result.AfterStop | Should -Be @($false, $true)
    }

    It 'gives the runspace of the watch the WinRM port and SSL of Options' {
        $script:Result.WatchRunspace | Should -Be 'runspace-of-the-watch'
        $script:Result.WatchConnection | Should -Be 'runspace-of-the-watch'
    }
}

Describe 'Page state of the admin pages' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'clears the device pages and stops the watch when another device is inspected' {
        $script:Result.AfterOtherDevice | Should -Be @(0, 0, 0, 0, 0, 0, 0)
    }

    It 'drops a result that arrives after the device changed' {
        $script:Result.Late | Should -BeFalse
    }
}

Describe 'Admin page layout of <Grid> in the <Theme> theme' -ForEach $script:LayoutCases -Skip:(-not $script:WindowGuard.Allowed) {
    It 'shows rows, headers on one line, no clipped text, no control outside the window and readable text' {
        foreach ($key in @($script:Layout.Keys | Where-Object { $_.StartsWith($Theme + '|') })) {
            $m = @($script:Layout[$key] | Where-Object Grid -EQ $Grid)[0]
            $m.Rows | Should -BeGreaterThan 0 -Because $key
            $m.Height | Should -BeGreaterThan 60 -Because $key
            $m.HeaderHeight | Should -BeLessOrEqual 26.5 -Because $key
            @($m.Clipped) | Should -BeNullOrEmpty -Because $key
            @($m.Offscreen) | Should -BeNullOrEmpty -Because $key
            @($m.Text | Where-Object { $_.Ratio -lt 4.5 }) | Should -BeNullOrEmpty -Because $key
        }
    }
}
