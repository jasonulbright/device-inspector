#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Window tests of the pages of DeviceInspector.ToolPages.ps1: remote access, applications of a user, execution history,
# client updates, maintenance windows, status messages, WMI, the site resource record and the Group Policy result. The real
# main window and the real page files run. The reads of the device and the site are functions of this test with the shape
# of the module results. No device is contacted and no action runs: Invoke-DeviceAction records each call. The last part
# shows each grid of each page and measures it.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The STA runspace hands state between the stubs and the scenario through global variables.')]
param ()

BeforeDiscovery {
    . "$PSScriptRoot\WindowHarness.ps1"
    $script:WindowGuard = Test-WindowTestsAllowed
    if (-not $script:WindowGuard.Allowed -and -not $env:SUITE_WINDOW_GUARD_REPORTED) { Write-Host ('Window tests skipped: {0}.' -f $script:WindowGuard.Reason) }
    $script:LayoutCases = @(foreach ($g in 'gridRemote', 'gridUserApps', 'gridHistory', 'gridHistoryBackups', 'gridClientUpdates', 'gridUpdateStatus', 'gridWindows', 'gridWindowCalendar', 'gridWindowBackups', 'gridMessages', 'gridWmiClasses', 'gridWmiInstances', 'gridWmiProperties', 'gridResource') {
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
        foreach ($name in 'Get-ActionTargetName', 'Get-ActionTargetResourceId', 'Test-DeviceActionReady', 'Test-ConnectActionReady', 'Get-ActionBlockText', 'Get-ActionGateText', 'Set-RunTooltip', 'Set-MenuItemState') {
            $def = $ast.Find({ param($x) $x -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $x.Name -eq $name }, $true)
            . ([scriptblock]::Create($def.Extent.Text))
        }

        $global:DiCall = New-Object System.Collections.ArrayList
        $global:DiLog = New-Object System.Collections.ArrayList
        $global:DiFail = $false
        $global:DiSwitchDevice = $false
        $global:DiAnswers = $false
        $global:DiHtml = ''
        $global:DiRead = @{}
        $script:Inspection = [pscustomobject]@{ ComputerName = 'WS01'; SiteServer = 'cm01.contoso.com'; SiteCode = 'MCM'; Site = [pscustomobject]@{ Found = $true; ResourceId = 16777220 }; Device = [pscustomobject]@{ Name = 'WS01' } }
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
        function Save-DiPreferences { param($Prefs) }
        function Set-ActiveView { param($View) $script:ActiveView = $View }
        function Select-RowUnderPointer { param($Grid, $MouseArgs) }
        function Show-ValueDialog {
            param($Title, $Prompt, $Value, $Choices, $CheckText, $ValueTip, $ChoiceTip, $OkTip, [switch]$NoValue)
            $global:DiRead['Dialog'] = [pscustomobject]@{ Title = $Title; Choices = @($Choices); ValueTip = $ValueTip; OkTip = $OkTip; NoValue = [bool]$NoValue }
            [pscustomobject]@{ Value = 'CONTOSO\user1'; Choice = [string]@($Choices)[0]; Checked = $false }
        }
        function Save-TextExport { param($Kind, $Extension, $Filter, $GetText) $global:DiHtml = & $GetText }
        function Invoke-DeviceAction {
            param($Name, $Message, $Function, $Parameters = @{}, $AfterRun, $Context, $Detail, [switch]$SiteAction, [switch]$NoWinRm)
            [void]$global:DiCall.Add([pscustomobject]@{ Name = $Name; Message = $Message; Function = $Function; Parameters = $Parameters; Site = [bool]$SiteAction; NoWinRm = [bool]$NoWinRm; Context = $Context })
        }
        function Start-BackgroundWork {
            param($Title, $Step, $Work, $Arguments, $OnDone)
            $state = @{ Result = $null; ErrorMsg = $null; ToolMessage = $null; Done = $false; Step = $Step }
            & $Work $Arguments $state
            if ($global:DiSwitchDevice) { $script:Inspection = [pscustomobject]@{ ComputerName = 'WS09'; SiteServer = ''; SiteCode = ''; Site = $null; Device = $null } }
            & $OnDone $state
        }

        # The reads of the device and the site.
        $script:at = '2026-12-13T15:02:11Z'
        function Get-DeviceInspectorWinRmState {
            param($ComputerName)
            [pscustomobject]@{ ComputerName = $ComputerName; Succeeded = $true; DeviceId = 'device-1'; ServiceState = 'Stopped'; ServiceStartMode = 'Manual'; Listeners = @(); FirewallRules = @(); PolicyRefuses = $false; HasRecord = $false; Answers = $global:DiAnswers; Detail = '' }
        }
        function Get-DeviceInspectorRemoteControlStatus {
            param($ComputerName)
            if ($global:DiFail) { throw 'secret text of the exception' }
            [pscustomobject]@{ ComputerName = $ComputerName; CanLaunch = $true; BlockReason = ''; Enabled = $true; AccessLevel = 2; ServiceState = 'Running'; UserSignedIn = $true; Consent = 'The signed-in user must approve the session.'; Notes = @(); Detail = @() }
        }
        function Get-DeviceInspectorRemoteControlLastLaunch { param($Path, $ComputerName) }
        function Get-DeviceInspectorSignedInUser {
            param($ComputerName)
            [pscustomobject]@{ Sid = 'S-1-5-21-1'; UserName = 'CONTOSO\user1'; SessionId = 2 }
        }
        function Get-DeviceInspectorUserApplication {
            param($ComputerName, $UserName)
            $rows = @(
                [pscustomobject]@{ Id = 'ScopeId_1/Application_1'; Revision = '1'; Name = 'App one'; Publisher = 'p'; SoftwareVersion = '1'; InstallState = 'NotInstalled'; EvaluationState = 1; PercentComplete = 0; ErrorText = ''; AllowedActions = @('Install'); InProgressActions = @() }
                [pscustomobject]@{ Id = 'ScopeId_1/Application_2'; Revision = '1'; Name = 'App two'; Publisher = 'p'; SoftwareVersion = '2'; InstallState = 'Installed'; EvaluationState = 1; PercentComplete = 0; ErrorText = ''; AllowedActions = @('Uninstall'); InProgressActions = @() })
            [pscustomobject]@{ ComputerName = $ComputerName; UserName = 'CONTOSO\user1'; ReadAt = $script:at; Items = $rows; Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorUserApplicationCandidate {
            param($SiteServer, $SiteCode, $UserName, $ExcludeModelName)
            $global:DiRead['Exclude'] = @($ExcludeModelName)
            [pscustomobject]@{ Items = @([pscustomobject]@{ ModelName = 'ScopeId_1/Application_9'; Name = 'App nine'; SoftwareVersion = '9' }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorExecutionHistory {
            param($ComputerName)
            $rows = @(
                [pscustomobject]@{ Context = 'System'; User = 'System'; PackageId = 'MCM00012'; EntryName = '11111111-1111-1111-1111-111111111111'; ProgramId = 'Install'; State = 'Success'; Started = '2026-12-13 15:02:11'; StartedRaw = '2026/12/13 15:02:11'; Finished = ''; ResultCode = 0; ResultReason = ''; ErrorText = ''; DeleteBlockedReason = '' }
                [pscustomobject]@{ Context = 'S-1-5-21-1'; User = 'S-1-5-21-1'; PackageId = 'MCM00013'; EntryName = '22222222-2222-2222-2222-222222222222'; ProgramId = 'Run'; State = 'Running'; Started = '2026-12-13 15:02:11'; StartedRaw = '2026/12/13 15:02:11'; Finished = ''; ResultCode = $null; ResultReason = ''; ErrorText = ''; DeleteBlockedReason = 'It did not finish.' })
            [pscustomobject]@{ ComputerName = $ComputerName; ReadAt = $script:at; Items = $rows; Problems = @(); ProblemDetail = @() }
        }
        function Resolve-DeviceInspectorExecutionHistoryUser {
            param($ComputerName, $Sid)
            [pscustomobject]@{ Items = @([pscustomobject]@{ Sid = 'S-1-5-21-1'; Name = 'CONTOSO\user1' }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorExecutionHistoryBackup {
            param($ComputerName)
            [pscustomobject]@{ Items = @([pscustomobject]@{ BackupId = '33333333-3333-3333-3333-333333333333'; SavedAt = $script:at; Context = 'System'; PackageId = 'MCM00012'; EntryName = 'e'; ProgramId = 'Install'; Complete = $true }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorSoftwareUpdate {
            param($ComputerName)
            $new = { param($Id, $Required, $Mandatory) [pscustomobject]@{ UpdateId = $Id; ArticleId = '5000000'; BulletinId = ''; Title = "Update $Id"; Publisher = 'Microsoft'; Description = 'd'; Compliance = $(if ($Required) { 'Required' } else { 'Installed' }); EvaluationText = 'Available'; PercentComplete = 0; Deadline = ''; AvailableFrom = ''; ErrorText = ''; Outcome = ''; Url = 'https://contoso.com'; IsRequired = $Required; IsMandatory = $Mandatory } }
            [pscustomobject]@{ ComputerName = $ComputerName; Items = @((& $new 'a' $true $true), (& $new 'b' $true $false), (& $new 'c' $false $false)); Problems = @(); ProblemDetail = @(); StatusText = '2 required.' }
        }
        function Get-DeviceInspectorUpdateStatus {
            param($ComputerName)
            [pscustomobject]@{ Items = @([pscustomobject]@{ ArticleId = '5000000'; BulletinId = ''; Language = ''; RevisionNumber = 1; ScanTime = $script:at; SourceVersion = 1; Status = 'Missing'; Title = 'Update a'; UniqueId = 'a'; ProductId = 'p' }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorServiceWindow {
            param($ComputerName)
            $rows = @(
                [pscustomobject]@{ ServiceWindowId = '{44444444-4444-4444-4444-444444444444}'; Type = 1; TypeName = 'All Programs'; IsLocal = $true; IsEffective = $true; RecurrenceText = 'Daily at 02:00'; Schedules = 'x' }
                [pscustomobject]@{ ServiceWindowId = '{55555555-5555-5555-5555-555555555555}'; Type = 4; TypeName = 'Software Update'; IsLocal = $false; IsEffective = $true; RecurrenceText = 'Weekly'; Schedules = 'y' }
                [pscustomobject]@{ ServiceWindowId = '{77777777-7777-7777-7777-777777777777}'; Type = 6; TypeName = 'Non-working hours'; IsLocal = $true; IsEffective = $true; RecurrenceText = 'Daily at 08:00'; Schedules = 'z' })
            [pscustomobject]@{ ComputerName = $ComputerName; Items = $rows; Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorServiceWindowCalendar {
            param($Window, $Days, [switch]$HideBusinessHours)
            $global:DiRead['Days'] = $Days
            [pscustomobject]@{ Start = [datetime]'2026-12-17 02:00'; End = [datetime]'2026-12-17 03:00'; ServiceWindowId = 'w'; Type = 1; TypeName = 'All Programs'; IsLocal = $true; RecurrenceText = 'Daily at 02:00' }
        }
        function Get-DeviceInspectorServiceWindowBackup {
            param($ComputerName)
            [pscustomobject]@{ Items = @([pscustomobject]@{ BackupId = '66666666-6666-6666-6666-666666666666'; ServiceWindowId = '{44444444-4444-4444-4444-444444444444}'; Type = 1; Schedules = 'x'; SavedAt = $script:at; Complete = $true }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorStatusMessage {
            param($ComputerName, $SiteServer, $SiteCode, $Hours, $Severity, $Component, [switch]$ExactMachineName)
            $global:DiRead['Message'] = '{0}|{1}|{2}|{3}|{4}' -f $ComputerName, $SiteCode, $Hours, $Severity, $Component
            $rows = @([pscustomobject]@{ Time = $script:at; Severity = 'Error'; SeverityValue = 3; MachineName = 'WS01'; Component = 'Software Distribution'; MessageId = 10006; RecordId = 7; ModuleName = 'SMS Client' })
            [pscustomobject]@{ Items = $rows; Summary = '1 message.'; Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorStatusMessageDetail {
            param($SiteServer, $SiteCode, $Message)
            [pscustomobject]@{ Items = @([pscustomobject]@{ RecordId = 7; MessageText = 'The program failed.'; Attributes = @(); InsertionStrings = @() }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorResourceRecord {
            param($ComputerName, $SiteServer, $SiteCode)
            [pscustomobject]@{ ComputerName = $ComputerName; State = 'Found'; Items = @([pscustomobject]@{ ResourceId = 16777220; Name = 'WS01'; SiteCode = 'MCM'; Active = $true }); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorWmiClass {
            param($ComputerName, $Namespace)
            [pscustomobject]@{ Items = [string[]]@('CCM_Application', 'CCM_Program'); Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorWmiInstance {
            param($ComputerName, $Namespace, $ClassName, $Maximum)
            $row = [pscustomobject]@{ ComputerName = $ComputerName; Namespace = $Namespace; ClassName = $ClassName; Label = 'one'; Path = '\\WS01\root\cimv2:' + $ClassName + '.Id="one"'; Keys = @([pscustomobject]@{ Name = 'Id'; Text = 'one'; Type = 'String' }); Properties = @([pscustomobject]@{ Name = 'Id'; Type = 'String'; Value = 'one' }, [pscustomobject]@{ Name = 'List'; Type = 'StringArray'; Value = @('a', 'b') }) }
            [pscustomobject]@{ ComputerName = $ComputerName; ClassName = $ClassName; Items = @($row); Truncated = $true; Problems = @(); ProblemDetail = @() }
        }
        function Invoke-DeviceInspectorAdhocQuery {
            param($ComputerName, $Name)
            [pscustomobject]@{ ComputerName = $ComputerName; Name = $Name; Items = @(); Text = 'Windows'; Problems = @(); ProblemDetail = @() }
        }
        function Get-DeviceInspectorGpResult {
            param($ComputerName, $UserName)
            [pscustomobject]@{ ComputerName = $ComputerName; Succeeded = $true; Html = '<html>' + $UserName + '</html>'; Problems = @(); ProblemDetail = @() }
        }

        foreach ($view in 'Services', 'Health', 'Actions', 'Processes', 'Baselines', 'Facts', 'Deployments', 'Remote', 'UserApps', 'History', 'ClientUpdates', 'Windows', 'Messages', 'Wmi') { Set-Variable -Name ('btnView{0}' -f $view) -Value $window.FindName('btnView{0}' -f $view) }
        Set-Variable -Name gridLogFiles -Value $window.FindName('gridLogFiles')
        # The admin pages have their own tests (AdminPages.Window.Tests.ps1).
        function Clear-AdminPageView { }
        function Update-AdminControlState { }
        . (Join-Path $Root 'DeviceInspector.Pages.ps1')
        . (Join-Path $Root 'DeviceInspector.ToolPages.ps1')

        $out = @{}
        function Press($name) { $window.FindName($name).RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) }
        function OpenMenu($gridName) { $window.FindName($gridName).ContextMenu.RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.ContextMenu]::OpenedEvent))) }
        function MenuEntry($gridName, $name) { Get-PageMenuItem -Items $window.FindName($gridName).ContextMenu.Items -Name $name }
        function Choose($gridName, $name) { (MenuEntry $gridName $name).RaiseEvent((New-Object System.Windows.RoutedEventArgs([System.Windows.Controls.MenuItem]::ClickEvent))) }
        function RowCount($name) { @($window.FindName($name).ItemsSource).Count }
        function BoxText($name) { [string]$window.FindName($name).Text }
        function Index($name, $i) { $window.FindName($name).SelectedIndex = $i }
        function Enabled($name) { [bool]$window.FindName($name).IsEnabled }
        function LastCall { $global:DiCall[$global:DiCall.Count - 1] }

        # Remote access
        Press 'btnRemoteRead'
        $out.RemoteRows = RowCount 'gridRemote'
        $out.RemoteOff = @((Enabled 'btnWinRmOn'), (Enabled 'btnRemoteControl'))
        $script:ActionsEnabled = $true
        Update-ControlState
        $out.RemoteOn = @((Enabled 'btnWinRmOn'), (Enabled 'btnWinRmRestore'), (Enabled 'btnRemoteControl'))
        Press 'btnWinRmOn'
        $out.WinRmCall = LastCall
        Press 'btnRemoteControl'
        $out.ControlCall = LastCall
        Press 'btnRemoteConsole'
        $out.ConsoleCall = LastCall

        # Applications of a user
        Press 'btnUserAppsRefresh'
        $out.UserCount = RowCount 'gridUserApps'
        $grid = $window.FindName('gridUserApps')
        Index 'gridUserApps' 0
        $out.UserDetail = BoxText 'txtUserAppsDetail'
        OpenMenu 'gridUserApps'
        $out.UserMenu = @((MenuEntry 'gridUserApps' 'menuUserInstall').IsEnabled, (MenuEntry 'gridUserApps' 'menuUserUninstall').IsEnabled, (MenuEntry 'gridUserApps' 'menuUserDeny').IsEnabled)
        $out.ApproveOn = Enabled 'btnUserAppsApprove'
        Choose 'gridUserApps' 'menuUserInstall'
        $out.UserCall = LastCall
        Press 'btnUserAppsApprove'
        $out.ApproveCall = LastCall
        $out.ApproveDialog = $global:DiRead['Dialog']
        $out.ApproveExclude = $global:DiRead['Exclude']
        $before = $global:DiCall.Count
        $grid.SelectAll()
        Choose 'gridUserApps' 'menuUserInstall'
        $out.MixedRefused = $global:DiCall.Count - $before

        # Execution history
        Press 'btnHistoryList'
        $out.HistoryCount = RowCount 'gridHistory'
        Press 'btnHistoryUsers'
        $out.HistoryUser = [string]@($window.FindName('gridHistory').ItemsSource)[1].UserText
        Index 'gridHistory' 0
        Press 'btnHistoryDelete'
        $out.DeleteCall = LastCall
        $before = $global:DiCall.Count
        $window.FindName('gridHistory').SelectAll()
        Press 'btnHistoryDelete'
        $out.BlockedRefused = $global:DiCall.Count - $before
        $window.FindName('txtHistoryFilter').Text = 'MCM00013'
        $out.HistoryFiltered = RowCount 'gridHistory'
        $window.FindName('txtHistoryFilter').Text = 'user1'
        $out.HistoryByName = RowCount 'gridHistory'
        $window.FindName('txtHistoryFilter').Text = ''
        Index 'cboHistoryShow' 1
        Press 'btnHistoryList'
        Index 'gridHistoryBackups' 0
        Press 'btnHistoryRestore'
        $out.RestoreCall = LastCall

        # Software updates
        Press 'btnClientUpdatesList'
        $out.UpdateCount = RowCount 'gridClientUpdates'
        Index 'gridClientUpdates' 1
        Press 'btnUpdateSelected'
        $out.SelectedCall = LastCall
        Press 'btnUpdateRequired'
        $out.RequiredCall = LastCall
        Press 'btnUpdateMandatory'
        $out.MandatoryCall = LastCall
        $before = $global:DiCall.Count
        Index 'gridClientUpdates' 2
        Press 'btnUpdateSelected'
        $out.InstalledRefused = $global:DiCall.Count - $before
        Index 'cboClientUpdatesShow' 1
        Press 'btnClientUpdatesList'
        $out.StatusCount = RowCount 'gridUpdateStatus'

        # Service windows
        Press 'btnWindowsList'
        $out.WindowCount = RowCount 'gridWindows'
        Index 'gridWindows' 0
        Press 'btnWindowsDelete'
        $out.WindowDeleteCall = LastCall
        $before = $global:DiCall.Count
        Index 'gridWindows' 1
        Press 'btnWindowsDelete'
        $out.SiteWindowRefused = $global:DiCall.Count - $before
        OpenMenu 'gridWindows'
        Choose 'gridWindows' 'menuWindowDeleteAll'
        $out.DeleteAllCall = LastCall
        $window.FindName('txtWindowStart').Text = '2026-12-20 01:30'
        Press 'btnWindowCreate'
        $out.CreateCall = LastCall
        $before = $global:DiCall.Count
        $window.FindName('txtWindowMinutes').Text = '2000'
        Press 'btnWindowCreate'
        $out.LongRefused = $global:DiCall.Count - $before
        Index 'cboWindowsShow' 1
        Index 'cboCalendarDays' 1
        $out.Calendar = @((RowCount 'gridWindowCalendar'), $global:DiRead['Days'], [string]@($window.FindName('gridWindowCalendar').ItemsSource)[0].StartText)
        Index 'cboWindowsShow' 2
        Press 'btnWindowsList'
        Index 'gridWindowBackups' 0
        Press 'btnWindowsRestore'
        $out.WindowRestoreCall = LastCall

        # Status messages
        $window.FindName('txtMessageComponent').Text = 'Software Distribution'
        Press 'btnMessagesList'
        $out.MessageRead = $global:DiRead['Message']
        Index 'gridMessages' 0
        Press 'btnMessageText'
        $out.MessageDetail = BoxText 'txtMessageDetail'

        # Site resource record
        Index 'cboFactsShow' 5
        Press 'btnFactsRefresh'
        $out.ResourceCount = RowCount 'gridResource'

        # WMI
        Press 'btnWmiClasses'
        $out.ClassCount = RowCount 'gridWmiClasses'
        $window.FindName('txtWmiClassFilter').Text = 'program'
        $out.ClassFiltered = RowCount 'gridWmiClasses'
        $window.FindName('txtWmiClassFilter').Text = ''
        Index 'gridWmiClasses' 0
        Update-ControlState
        Press 'btnWmiInstances'
        Index 'gridWmiInstances' 0
        $out.Properties = @($window.FindName('gridWmiProperties').ItemsSource | ForEach-Object { $_.ValueText })
        $out.WmiSummary = BoxText 'txtWmiSummary'
        Press 'btnWmiQuery'
        $out.QueryText = BoxText 'txtWmiText'
        $out.QuerySelected = $window.FindName('gridWmiInstances').SelectedItems.Count
        Index 'cboWmiNamespace' 1
        $out.AfterNamespace = @((RowCount 'gridWmiClasses'), (RowCount 'gridWmiInstances'))

        # Group Policy result
        Press 'btnGpResult'
        $out.Html = $global:DiHtml
        $out.GpDialog = $global:DiRead['Dialog']
        $out.Counts = @((Format-PageCount -Count 1 -One 'entry' -Many 'entries'), (Format-PageCount -Count 2 -One 'entry' -Many 'entries'), (Format-PageCount -Count 1 -One 'entry' -Many 'entries' -These), (Format-PageCount -Count 0 -One 'entry' -Many 'entries'))

        # A read that fails shows a fixed text.
        $global:DiFail = $true
        Press 'btnRemoteRead'
        $out.FailSummary = BoxText 'txtRemoteSummary'
        $out.FailWinRmOn = Enabled 'btnWinRmOn'
        $out.FailLog = $global:DiLog -join "`n"
        $global:DiFail = $false

        # The result of a read is dropped when another device is on screen at its end.
        Index 'cboHistoryShow' 0
        Press 'btnHistoryList'
        $global:DiSwitchDevice = $true
        Press 'btnMessagesList'
        $global:DiSwitchDevice = $false
        $out.LateRows = @($script:PageData['Messages'].Computer)
        Clear-PageView -ComputerName (Get-ActionTargetName)
        $out.AfterOtherDevice = @((RowCount 'gridRemote'), (RowCount 'gridUserApps'), (RowCount 'gridHistory'), (RowCount 'gridClientUpdates'), (RowCount 'gridWindows'), (RowCount 'gridMessages'), (RowCount 'gridWmiClasses'), (RowCount 'gridResource'))
        # A list of one device gives no action on another.
        $before = $global:DiCall.Count
        Press 'btnWinRmOn'
        Press 'btnUpdateRequired'
        $out.OtherDeviceRefused = $global:DiCall.Count - $before
        [pscustomobject]$out
        }
        finally { $window.Close() }
    }

    $wrapped = [scriptblock]::Create(("try {{`n{0}`n}} catch {{ throw ('{{0}} | {{1}}' -f `$_, `$_.ScriptStackTrace) }}" -f $script:Scenario.ToString()))
    $script:Result = @(Invoke-WpfSta -Arguments @{} -Script $wrapped)[-1]

    # Sample rows of each grid, long enough to show a clipped column.
    $script:Sample = @{
        gridRemote         = @([pscustomobject]@{ Area = 'Remote Control'; Name = 'Turned On in Client Settings'; Value = 'The signed-in user must approve the session.' })
        gridUserApps       = @([pscustomobject]@{ Name = 'Contoso Line of Business Application'; Publisher = 'Contoso'; SoftwareVersion = '10.0.26100.1'; InstallState = 'NotInstalled'; PendingText = 'Install'; ProgressText = '100 %'; ErrorText = 'The system cannot find the file specified.' })
        gridHistory        = @([pscustomobject]@{ UserText = 'CONTOSO\user1'; PackageId = 'MCM00012'; ProgramId = 'Install silently for all users'; State = 'Success'; Started = '2026-12-13 15:02:11'; Finished = '2026-12-13 15:03:11'; ResultCode = 0 })
        gridHistoryBackups = @([pscustomobject]@{ SavedAt = '2026-12-13T15:02:11Z'; Context = 'S-1-5-21-1111111111-2222222222-3333333333-1105'; PackageId = 'MCM00012'; ProgramId = 'Install'; CompleteText = 'Yes' })
        gridClientUpdates  = @([pscustomobject]@{ ArticleId = '5000000'; Title = '2026-12 Cumulative Update for Windows 11 for x64-based Systems'; Compliance = 'Required'; EvaluationText = 'Waiting for a maintenance window'; ProgressText = '50 %'; Deadline = '2026-12-13T15:02:11Z'; ErrorText = '' })
        gridUpdateStatus   = @([pscustomobject]@{ ArticleId = '5000000'; BulletinId = 'MS26-001'; Title = '2026-12 Cumulative Update for Windows 11'; Status = 'Missing'; ScanTime = '2026-12-13T15:02:11Z'; Language = '' })
        gridWindows        = @([pscustomobject]@{ TypeName = 'Software Update'; RecurrenceText = 'Every second Tuesday of the month at 02:00 for 4 hours'; SourceText = 'Local'; EffectiveText = 'Yes'; ServiceWindowId = '{44444444-4444-4444-4444-444444444444}' })
        gridWindowCalendar = @([pscustomobject]@{ StartText = '2026-12-13 02:00'; EndText = '2026-12-13 06:00'; TypeName = 'Software Update'; SourceText = 'Site'; RecurrenceText = 'Every day at 02:00' })
        gridWindowBackups  = @([pscustomobject]@{ SavedAt = '2026-12-13T15:02:11Z'; ServiceWindowId = '{44444444-4444-4444-4444-444444444444}'; TypeName = 'All Programs'; Schedules = '02C9200000080000'; CompleteText = 'Yes' })
        gridMessages       = @([pscustomobject]@{ Time = '2026-12-13T15:02:11Z'; Severity = 'Information'; Component = 'Software Distribution'; MessageId = 10006; MachineName = 'CLIENT01.contoso.com'; ModuleName = 'SMS Client' })
        gridWmiClasses     = @([pscustomobject]@{ Name = 'CCM_SoftwareUpdate_Extended_Properties' })
        gridWmiInstances   = @([pscustomobject]@{ Label = 'ScopeId_1/Application_1, 3'; Path = '\\CLIENT01\root\ccm\ClientSDK:CCM_Application.Id="ScopeId_1/Application_1",Revision="3"' })
        gridWmiProperties  = @([pscustomobject]@{ Name = 'RebootOutsideServiceWindows'; Type = 'Boolean'; ValueText = 'False' })
        gridResource       = @([pscustomobject]@{ ResourceId = 16777220; Name = 'Last Policy Request'; Value = '2026-12-13T15:02:11Z' })
    }

    $script:Layout = @{}
    $design = Get-DesignSize
    foreach ($dark in $true, $false) {
        foreach ($size in @(@{ W = 1024; H = 720 }, @{ W = $design.W; H = $design.H })) {
            $key = '{0}|{1}' -f $(if ($dark) { 'dark' } else { 'light' }), $size.W
            # Grid, view, the combo box that shows the grid, and its index.
            $grids = @(
                'gridRemote|viewRemote||0', 'gridUserApps|viewUserApps||0', 'gridHistory|viewHistory|cboHistoryShow|0', 'gridHistoryBackups|viewHistory|cboHistoryShow|1',
                'gridClientUpdates|viewClientUpdates|cboClientUpdatesShow|0', 'gridUpdateStatus|viewClientUpdates|cboClientUpdatesShow|1',
                'gridWindows|viewWindows|cboWindowsShow|0', 'gridWindowCalendar|viewWindows|cboWindowsShow|1', 'gridWindowBackups|viewWindows|cboWindowsShow|2',
                'gridMessages|viewMessages||0', 'gridWmiClasses|viewWmi||0', 'gridWmiInstances|viewWmi||0', 'gridWmiProperties|viewWmi||0', 'gridResource|viewFacts|cboFactsShow|5')
            $script:Layout[$key] = @(Invoke-WpfSta -Arguments @{ Dark = $dark; Config = $script:AppConfig; Rows = $script:Sample; Grids = $grids; W = $size.W; H = $size.H } -Script {
                    $cfg = $Arguments.Config
                    $w = Open-TestWindow -XamlPath (Join-Path $Root $cfg.Xaml) -Dark $Arguments.Dark -Width $Arguments.W -Height $Arguments.H
                    try {
                        foreach ($spec in $Arguments.Grids) {
                            $name, $view, $comboName, $index = $spec -split '\|'
                            foreach ($v in $cfg.Views) { $w.FindName($v.Container).Visibility = if ($v.Container -eq $view) { 'Visible' } else { 'Collapsed' } }
                            $container = $w.FindName($view)
                            if ($comboName) {
                                foreach ($other in $Arguments.Rows.Keys) { $g = $w.FindName($other); if ($g.Parent -eq $container) { $g.Visibility = if ($other -eq $name) { 'Visible' } else { 'Collapsed' } } }
                                if ($view -eq 'viewFacts') { foreach ($other in 'gridHardware', 'gridEvents', 'gridAgentSettings', 'gridPower', 'gridVariables') { $w.FindName($other).Visibility = 'Collapsed' } }
                                $w.FindName($comboName).SelectedIndex = [int]$index
                            }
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

Describe 'Remote access page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'shows the state and keeps the changes off while Enable Actions is off' {
        $script:Result.RemoteRows | Should -BeGreaterThan 8
        $script:Result.RemoteOff | Should -Be @($false, $false)
        $script:Result.RemoteOn | Should -Be @($true, $false, $true)
    }

    It 'turns on WinRM with the device ID of the state, through the guard that needs no WinRM' {
        $script:Result.WinRmCall.Function | Should -Be 'Enable-DeviceInspectorWinRm'
        $script:Result.WinRmCall.Parameters.ExpectedDeviceId | Should -Be 'device-1'
        $script:Result.WinRmCall.NoWinRm | Should -BeTrue
    }

    It 'starts Remote Control with the site server and opens the console through the guard' {
        $script:Result.ControlCall.Function | Should -Be 'Start-DeviceInspectorRemoteControl'
        $script:Result.ControlCall.Parameters.SiteServer | Should -Be 'cm01.contoso.com'
        $script:Result.ConsoleCall.Function | Should -Be 'Open-DeviceInspectorRemoteConsole'
    }

    It 'shows a fixed text when the read fails' {
        $script:Result.FailSummary | Should -Be 'The remote access state was not read. The log file has the reason.'
        $script:Result.FailWinRmOn | Should -BeFalse
        $script:Result.FailLog | Should -Not -Match 'secret text'
    }
}

Describe 'Applications of a user page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'lists the applications and offers only the actions that the client allows' {
        $script:Result.UserCount | Should -Be 2
        $script:Result.UserDetail | Should -Match 'Application ID: ScopeId_1/Application_1'
        $script:Result.UserMenu | Should -Be @($true, $false, $true)
        $script:Result.ApproveOn | Should -BeTrue
    }

    It 'sends the selected application for the user of the list' {
        $script:Result.UserCall.Parameters.ApplicationId | Should -Be @('ScopeId_1/Application_1')
        $script:Result.UserCall.Parameters.UserName | Should -Be 'CONTOSO\user1'
        $script:Result.ApproveCall.Site | Should -BeTrue
    }

    It 'approves an application of the site that the client does not list, picked from a list' {
        $script:Result.ApproveDialog.Choices | Should -Be @('App nine 9')
        $script:Result.ApproveDialog.NoValue | Should -BeTrue
        $script:Result.ApproveExclude | Should -Be @('ScopeId_1/Application_1', 'ScopeId_1/Application_2')
        $script:Result.ApproveCall.Parameters.ModelName | Should -Be 'ScopeId_1/Application_9'
        $script:Result.ApproveCall.Parameters.UserName | Should -Be 'CONTOSO\user1'
    }

    It 'sends nothing when one selected application does not allow the action' {
        $script:Result.MixedRefused | Should -Be 0
    }
}

Describe 'Execution history page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'lists, filters and resolves the user names' {
        $script:Result.HistoryCount | Should -Be 2
        $script:Result.HistoryFiltered | Should -Be 1
        $script:Result.HistoryByName | Should -Be 1
        $script:Result.HistoryUser | Should -Be 'CONTOSO\user1'
    }

    It 'deletes exactly the selected entry, with its four values' {
        $entry = @($script:Result.DeleteCall.Parameters.Entry)
        $entry.Count | Should -Be 1
        $entry[0].Context | Should -Be 'System'
        $entry[0].PackageId | Should -Be 'MCM00012'
        $entry[0].EntryName | Should -Be '11111111-1111-1111-1111-111111111111'
        $entry[0].StartedRaw | Should -Be '2026/12/13 15:02:11'
        $script:Result.DeleteCall.Message | Should -Match 'a copy of this entry and deletes it\.'
    }

    It 'sends nothing when a selected entry cannot be deleted' {
        $script:Result.BlockedRefused | Should -Be 0
    }

    It 'restores the selected saved copy' {
        $script:Result.RestoreCall.Parameters.BackupId | Should -Be @('33333333-3333-3333-3333-333333333333')
    }
}

Describe 'Client updates page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'installs exactly the update IDs that the confirmation shows' {
        $script:Result.UpdateCount | Should -Be 3
        $script:Result.SelectedCall.Parameters.Scope | Should -Be 'Selected'
        $script:Result.SelectedCall.Parameters.UpdateId | Should -Be @('b')
        $script:Result.RequiredCall.Parameters.UpdateId | Should -Be @('a', 'b')
        $script:Result.MandatoryCall.Parameters.UpdateId | Should -Be @('a')
        # The result line carries the name of the button, as the STARTED line does.
        foreach ($call in $script:Result.SelectedCall, $script:Result.RequiredCall, $script:Result.MandatoryCall) { $call.Context.ActionName | Should -Be $call.Name }
    }

    It 'does not install an update that the device does not require' {
        $script:Result.InstalledRefused | Should -Be 0
        $script:Result.StatusCount | Should -Be 1
    }
}

Describe 'Maintenance windows page' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'deletes only local windows, by ID, and Delete All leaves Business Hours' {
        $script:Result.WindowCount | Should -Be 3
        $script:Result.WindowDeleteCall.Parameters.ServiceWindowId | Should -Be @('{44444444-4444-4444-4444-444444444444}')
        $script:Result.SiteWindowRefused | Should -Be 0
        $script:Result.DeleteAllCall.Parameters.ServiceWindowId | Should -Be @('{44444444-4444-4444-4444-444444444444}')
    }

    It 'creates a window from the fields and refuses a length out of range' {
        $script:Result.CreateCall.Parameters.Start | Should -Be ([datetime]'2026-12-20 01:30')
        $script:Result.CreateCall.Parameters.DurationMinutes | Should -Be 60
        $script:Result.CreateCall.Parameters.Type | Should -Be 'AllPrograms'
        $script:Result.LongRefused | Should -Be 0
    }

    It 'shows the calendar and restores a saved window' {
        $script:Result.Calendar | Should -Be @(1, 14, '2026-12-17 02:00')
        $script:Result.WindowRestoreCall.Parameters.BackupId | Should -Be @('66666666-6666-6666-6666-666666666666')
    }
}

Describe 'Status messages, site record, WMI and Group Policy result' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'reads the messages with the choices and then the text of a message' {
        $script:Result.MessageRead | Should -Be 'WS01|MCM|24|All|Software Distribution'
        $script:Result.MessageDetail | Should -Match 'Text: The program failed\.'
    }

    It 'shows the site resource record' {
        $script:Result.ResourceCount | Should -Be 3
    }

    It 'lists classes, instances and properties, runs a query and clears on another namespace' {
        $script:Result.ClassCount | Should -Be 2
        $script:Result.ClassFiltered | Should -Be 1
        $script:Result.Properties | Should -Be @('one', 'a, b')
        $script:Result.WmiSummary | Should -Match 'There are more instances\.'
        $script:Result.QueryText | Should -Match 'Windows'
        $script:Result.AfterNamespace | Should -Be @(0, 0)
    }

    It 'saves the Group Policy report of the user' {
        $script:Result.Html | Should -Be '<html>CONTOSO\user1</html>'
        $script:Result.GpDialog.ValueTip | Should -Match 'user of the report'
        $script:Result.GpDialog.OkTip | Should -Be 'Get the Group Policy result of the device.'
    }

    It 'keeps no instance selected behind a query result, so a click shows the properties again' {
        $script:Result.QuerySelected | Should -Be 0
    }

    It 'writes a count with the singular or the plural noun' {
        $script:Result.Counts | Should -Be @('1 entry', '2 entries', 'this entry', '0 entries')
    }
}

Describe 'Tool page state' -Skip:(-not $script:WindowGuard.Allowed) {
    It 'drops the result of a read that ends after the device changed' {
        $script:Result.LateRows | Should -Be @('WS01')
    }

    It 'clears every page of the other device and sends no change for it' {
        $script:Result.AfterOtherDevice | Should -Be @(0, 0, 0, 0, 0, 0, 0, 0)
        $script:Result.OtherDeviceRefused | Should -Be 0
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
