# App-specific names for Window.Tests.ps1 and Show-ContrastViolations.ps1.
# The main window has thirty-four view containers. The shell shows one container at a time
# (Set-ActiveView). Each view lists the container, its sidebar button and the active
# view name the theme uses.
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification = 'The STA runspace hands state to WPF event handlers and theme getters through global variables.')]
param()
$script:AppConfig = @{
    Title         = 'Device Inspector'
    Shell         = 'start-deviceinspector.ps1'
    Xaml          = 'MainWindow.xaml'
    OptionsButton = 'btnOptions'
    LogLabel      = 'lblLogOutput'
    Views         = @(
        @{ Name = 'Device';       Container = 'viewDevice';      Button = 'btnViewDevice' }
        @{ Name = 'Device list';  Container = 'viewDeviceList';  Button = 'btnViewDeviceList' }
        @{ Name = 'Home';         Container = 'viewHome';        Button = 'btnViewHome' }
        @{ Name = 'Applications'; Container = 'viewApps';        Button = 'btnViewApps' }
        @{ Name = 'Updates';      Container = 'viewUpdates';     Button = 'btnViewUpdates' }
        @{ Name = 'Collections';  Container = 'viewCollections'; Button = 'btnViewCollections' }
        @{ Name = 'Logs';         Container = 'viewLogs';        Button = 'btnViewLogs' }
        @{ Name = 'Cache';        Container = 'viewCache';       Button = 'btnViewCache' }
        @{ Name = 'Problems';     Container = 'viewProblems';    Button = 'btnViewProblems' }
        @{ Name = 'Services'; Container = 'viewServices'; Button = 'btnViewServices' }
        @{ Name = 'Health'; Container = 'viewHealth'; Button = 'btnViewHealth' }
        @{ Name = 'Client Actions'; Container = 'viewActions'; Button = 'btnViewActions' }
        @{ Name = 'Processes'; Container = 'viewProcesses'; Button = 'btnViewProcesses' }
        @{ Name = 'Baselines'; Container = 'viewBaselines'; Button = 'btnViewBaselines' }
        @{ Name = 'Device Details'; Container = 'viewFacts'; Button = 'btnViewFacts' }
        @{ Name = 'Deployments'; Container = 'viewDeployments'; Button = 'btnViewDeployments' }
        @{ Name = 'Remote Access'; Container = 'viewRemote'; Button = 'btnViewRemote' }
        @{ Name = 'User Applications'; Container = 'viewUserApps'; Button = 'btnViewUserApps' }
        @{ Name = 'Execution History'; Container = 'viewHistory'; Button = 'btnViewHistory' }
        @{ Name = 'Client Updates'; Container = 'viewClientUpdates'; Button = 'btnViewClientUpdates' }
        @{ Name = 'Maintenance Windows'; Container = 'viewWindows'; Button = 'btnViewWindows' }
        @{ Name = 'Status Messages'; Container = 'viewMessages'; Button = 'btnViewMessages' }
        @{ Name = 'WMI Browser'; Container = 'viewWmi'; Button = 'btnViewWmi' }
        @{ Name = 'Maintenance'; Container = 'viewMaintenance'; Button = 'btnViewMaintenance' }
        @{ Name = 'Device Lookup'; Container = 'viewLookup'; Button = 'btnViewLookup' }
        @{ Name = 'Scripts'; Container = 'viewScripts'; Button = 'btnViewScripts' }
        @{ Name = 'Action Catalog'; Container = 'viewCatalog'; Button = 'btnViewCatalog' }
        @{ Name = 'Tools'; Container = 'viewTools'; Button = 'btnViewTools' }
        @{ Name = 'Report'; Container = 'viewReport'; Button = 'btnViewReport' }
        @{ Name = 'Event Monitoring'; Container = 'viewMonitor'; Button = 'btnViewMonitor' }
        @{ Name = 'Endpoint Protection'; Container = 'viewEndpoint'; Button = 'btnViewEndpoint' }
        @{ Name = 'App-V 4.6'; Container = 'viewAppV'; Button = 'btnViewAppV' }
        @{ Name = 'RuckZuck'; Container = 'viewRuckZuck'; Button = 'btnViewRuckZuck' }
        @{ Name = 'Program Update'; Container = 'viewProgramUpdate'; Button = 'btnViewProgramUpdate' }
    )
    # The panes of the Options dialog, in the order of its category buttons.
    DialogPanes   = @('paneConnection', 'paneAppearance', 'paneScripts', 'paneReinstall', 'paneUpdates', 'paneAbout')
}

# Rows of the shape that the panel functions of the module return, so the grids show real cell text.
$script:SampleRows = @{
    gridDeviceList  = @(
        [PSCustomObject]@{ Name = 'device-a'; ResourceId = '16777221'; Client = $true; Active = $true; ClientVersion = '5.00.9146.1009'; OperatingSystem = 'Microsoft Windows NT Workstation 10.0'; LastLogonUser = 'user'; LastActive = '2026-11-11T02:08:02Z' }
    )
    gridFacts       = @(
        [PSCustomObject]@{ Group = 'Operating System (Device)'; Name = 'Caption'; Value = 'Windows 11 Enterprise' }
        [PSCustomObject]@{ Group = 'Client Health (Device)'; Name = 'Service CcmExec'; Value = 'Running (start mode Auto)' }
        [PSCustomObject]@{ Group = 'Discovery Data and Hardware Inventory'; Name = 'Resource ID'; Value = '16777221' }
    )
    gridApps        = @(
        [PSCustomObject]@{ Name = 'Sample application'; Version = '2.0'; Publisher = 'Sample publisher'; InstallDate = '20261101'; Type = 'MSI'; View = '64-bit' }
        [PSCustomObject]@{ Name = 'Second application'; Version = '3.1'; Publisher = 'Sample publisher'; InstallDate = ''; Type = 'EXE'; View = '32-bit' }
    )
    gridUpdates     = @(
        [PSCustomObject]@{ Source = 'Site'; Article = 'KB5001'; Severity = 'Critical'; State = 'Required'; Deadline = ''; Title = 'Cumulative update' }
        [PSCustomObject]@{ Source = 'Device'; Article = 'KB5001'; Severity = ''; State = 'Available'; Deadline = '2026-11-09T00:00:00Z'; Title = 'Cumulative update' }
    )
    gridCollections = @([PSCustomObject]@{ CollectionId = 'SMS00001'; Name = 'All Systems' })
    gridDeployments = @([PSCustomObject]@{ Name = 'Sample deployment'; Type = 'Application'; Intent = 'Available'; Collection = 'All Systems'; Deadline = '' })
    gridCache       = @(
        [PSCustomObject]@{ CacheId = '11111111-1111-1111-1111-111111111111'; ContentId = 'Content_22222222-2222-2222-2222-222222222222'; ContentVersion = '1'; SizeKB = 205; Size = '205.0 KB'; ReferenceCount = 0; Persist = $false; PersistText = 'No'; LastReferenced = '2026-12-15 15:02:11'; Location = 'C:\Windows\ccmcache\1' }
        [PSCustomObject]@{ CacheId = '33333333-3333-3333-3333-333333333333'; ContentId = 'MCM00012'; ContentVersion = '2'; SizeKB = 4096; Size = '4.0 MB'; ReferenceCount = 0; Persist = $true; PersistText = 'Yes'; LastReferenced = '2026-12-15 14:58:40'; Location = 'C:\Windows\ccmcache\2' }
    )
    gridServices    = @(
        [PSCustomObject]@{ Name = 'CcmExec'; DisplayName = 'SMS Agent Host'; State = 'Running'; StartType = 'Automatic (Delayed Start)'; Role = 'Client'; StartName = 'LocalSystem'; ProcessId = 4120; Outcome = ''; PathName = 'C:\Windows\CCM\CcmExec.exe' }
        [PSCustomObject]@{ Name = 'BITS'; DisplayName = 'Background Intelligent Transfer Service'; State = 'Stopped'; StartType = 'Manual'; Role = 'Prerequisite'; StartName = 'LocalSystem'; ProcessId = 0; Outcome = '' }
    )
    gridHealthChecks = @(
        [PSCustomObject]@{ Id = '1'; Status = 'Passed'; Description = 'Verify SMS Agent Host service status'; ResultType = '200'; ResultCode = '0'; ResultDetail = '' }
        [PSCustomObject]@{ Id = '2'; Status = 'Failed'; Description = 'Verify BITS service startup type'; ResultType = '202'; ResultCode = '1'; ResultDetail = 'Startup type is Disabled' }
    )
    gridClientChecks = @(
        [PSCustomObject]@{ Id = 'WMI'; Status = 'Passed'; Description = 'WMI repository answers'; Detail = 'The query returned.' }
        [PSCustomObject]@{ Id = 'SVC'; Status = 'Unknown'; Description = 'SMS Agent Host service'; Detail = 'Not read.' }
    )
    gridComponents  = @(
        [PSCustomObject]@{ Name = 'CcmFramework'; DisplayName = 'CCM Framework'; Version = '5.00.9146.1000'; EnabledText = 'Yes' }
    )
    gridClientActions = @(
        [PSCustomObject]@{ Name = 'RequestMachinePolicy'; Title = 'Machine Policy Request'; LogText = 'PolicyAgent.log'; Warning = '' }
        [PSCustomObject]@{ Name = 'RestartDevice'; Title = 'Device Restart'; LogText = ''; Warning = 'Forced restart. Signed-in users lose unsaved work.' }
    )
    gridActionHistory = @(
        [PSCustomObject]@{ StartedAt = '2026-12-13T15:02:11Z'; Action = 'Machine Policy Request'; Mode = 'Run'; Outcome = 'Succeeded'; Account = 'contoso\admin'; Summary = 'The client accepted the request.'; ActionId = 'a1b2c3d4' }
    )
    gridProcesses   = @(
        [PSCustomObject]@{ Name = 'CcmExec.exe'; ProcessId = 4120; ParentProcessId = 812; Owner = 'NT AUTHORITY\SYSTEM'; SessionId = 0; ThreadCount = 48; WorkingSetBytes = 73400320; MemoryText = '70.0 MB'; StartedAt = '2026-12-13T15:02:11.000000Z'; StartedText = '2026-12-13T15:02:11Z'; RecentText = 'No'; ExecutablePath = 'C:\Windows\CCM\CcmExec.exe'; CommandLine = 'C:\Windows\CCM\CcmExec.exe'; ProtectedReason = '' }
        [PSCustomObject]@{ Name = 'notepad.exe'; ProcessId = 9001; ParentProcessId = 812; Owner = 'contoso\user'; SessionId = 2; ThreadCount = 4; WorkingSetBytes = 10485760; MemoryText = '10.0 MB'; StartedAt = '2026-12-13T15:02:11.000000Z'; StartedText = '2026-12-13T15:02:11Z'; RecentText = 'Yes'; ExecutablePath = 'C:\Windows\notepad.exe'; CommandLine = 'notepad.exe'; ProtectedReason = '' }
    )
    gridBaselines   = @(
        [PSCustomObject]@{ Name = 'ScopeId_1/Baseline_1'; DisplayName = 'Workstation baseline'; Version = '3'; Compliance = 'Non-Compliant'; MachineText = 'Yes'; LastEvaluation = '2026-12-13T15:02:11Z'; Status = 'Evaluated'; Report = '' }
    )
    gridBaselineItems = @(
        [PSCustomObject]@{ Name = 'Firewall settings'; Type = 'Configuration item'; Version = '1'; Compliance = 'Non-Compliant'; Severity = 'Warning'; Detected = 'Yes'; Violations = 'Firewall state: expected 1, found 0' }
    )
    gridHardware    = @(
        [PSCustomObject]@{ Group = 'Computer'; Name = 'Host Name'; Value = 'CLIENT01' }
        [PSCustomObject]@{ Group = 'BIOS'; Name = 'Secure Boot'; Value = 'Yes' }
    )
    gridEvents      = @(
        [PSCustomObject]@{ Time = '2026-12-13T15:02:11Z'; Level = 'Error'; Log = 'Application'; Provider = 'CcmEval'; EventId = 1001; Message = 'Client health evaluation reported a failure.' }
    )
    gridAgentSettings = @(
        [PSCustomObject]@{ Name = 'Assigned Site Code'; Value = 'MCM'; ChangeName = 'SiteCode'; Folder = '' }
        [PSCustomObject]@{ Name = 'Client Log Folder'; Value = 'C:\Windows\CCM\Logs'; ChangeName = ''; Folder = '\\device-a\admin$\CCM\Logs' }
    )
    gridPower       = @(
        [PSCustomObject]@{ Name = 'Turn off display after'; OnPowerText = '10 minutes'; OnBatteryText = '5 minutes' }
    )
    gridVariables   = @(
        [PSCustomObject]@{ Name = 'OSDLanguage'; CollectionId = 'MCM00012'; OnDeviceText = 'Yes'; Value = 'en-us'; ValueState = 'Read' }
    )
    gridDeployedApps = @(
        [PSCustomObject]@{ Id = 'ScopeId_1/Application_1'; Name = 'Sample application'; Publisher = 'Sample publisher'; SoftwareVersion = '2.0'; Revision = '3'; ApplicabilityState = 'Applicable'; ResolvedState = 'Installed'; InstallState = 'Installed'; EvaluationState = 1; ErrorText = ''; MachineText = 'Yes'; Deadline = ''; LastEvaluation = '2026-12-13T15:02:11Z'; Description = 'A sample.' }
    )
    gridDeployedPrograms = @(
        [PSCustomObject]@{ Type = 'Package'; Source = 'Policy'; Name = 'Sample package'; PackageID = 'MCM00012'; ProgramID = 'Install'; Version = '1.0'; LastRunStatus = 'Succeeded'; LastRunTime = '2026-12-13T15:02:11Z'; RequiredText = 'Yes'; RepeatRunBehavior = 'RerunIfFail'; RestartText = 'No'; Expires = ''; CommandLine = 'setup.exe /quiet' }
    )
    gridProductDetail = @(
        [PSCustomObject]@{ Name = 'Sample application'; View = '64-bit'; KeyName = '{11111111-1111-1111-1111-111111111111}'; SizeText = '12.5 MB'; EstimatedSizeKB = 12800; InstallLocation = 'C:\Program Files\Sample'; InstallSource = 'C:\Windows\ccmcache\1' }
    )
    gridMaintActions = @(
        [PSCustomObject]@{ ActionText = 'Machine Policy Request'; Kind = 'Schedule'; LogName = 'PolicyAgent.log'; Warning = 'The client asks the management point for its policy.' }
    )
    gridRepairs = @(
        [PSCustomObject]@{ Title = 'Salvage the WMI Repository'; Effect = 'Runs only on an inconsistent repository.' }
    )
    gridDcom = @(
        [PSCustomObject]@{ Name = 'MachineLaunchRestriction'; Sddl = 'O:BAG:BAD:(A;;CCDCLCSWRP;;;BA)'; Note = 'Read from the registry.' }
    )
    gridCandidates = @(
        [PSCustomObject]@{ Name = 'CLIENT01'; ResourceId = 16777221; Domain = 'CONTOSO' }
    )
    gridCard = @(
        [PSCustomObject]@{ Name = 'Operating System'; Value = 'Microsoft Windows NT Workstation 10.0' }
    )
    gridCatalog = @(
        [PSCustomObject]@{ CollectionID = 'MCM00012'; Name = 'Pilot Workstations'; MemberCount = 12; BuiltInText = 'No'; Comment = 'The pilot group.' }
    )
    gridMembers = @(
        [PSCustomObject]@{ Name = 'CLIENT01'; ResourceId = 16777221; Domain = 'CONTOSO'; RuleSource = 'Direct rule'; LastSeen = '2026-12-13 15:02:11' }
    )
    gridBatchResult = @(
        [PSCustomObject]@{ Hostname = 'CLIENT01'; Status = 'Added'; Detail = 'A direct rule was added.' }
    )
    gridScripts = @(
        [PSCustomObject]@{ Folder = 'Disk'; Name = 'Get-FreeSpace'; Tier = 'Shipped'; Status = 'Valid'; ChangesText = 'No'; DisruptiveText = 'No'; Description = 'Reads the free space of each volume.' }
    )
    gridSaved = @(
        [PSCustomObject]@{ Name = 'Read the uptime'; LastRun = '2026-12-13 15:02:11' }
    )
    gridScriptResults = @(
        [PSCustomObject]@{ ComputerName = 'CLIENT01'; Status = 'Succeeded'; Duration = 2; Detail = 'The script returned.' }
    )
    gridCatalogActions = @(
        [PSCustomObject]@{ Category = 'Network'; ActionText = 'Flush the DNS Cache'; Source = 'Built-in'; RunsOnText = 'The device'; TierText = 'Normal'; DisabledReason = '' }
    )
    gridTools = @(
        [PSCustomObject]@{ Title = 'Computer Management'; AvailableText = 'Yes'; Path = 'C:\Windows\System32\compmgmt.msc' }
    )
    gridFolders = @(
        [PSCustomObject]@{ Name = 'Client Logs'; Path = '\\CLIENT01\c$\Windows\CCM\Logs' }
    )
    gridReport = @(
        [PSCustomObject]@{ Section = 'Operating System'; Name = 'Caption'; Value = 'Windows 11 Enterprise' }
    )
    gridWatch = @(
        [PSCustomObject]@{ TimeText = '2026-12-13 15:02:11'; ClassName = 'CCM_PolicyAgent_PolicyDownloadStarted'; DownloadSource = 'http://cm01.contoso.com/SMS_MP/.sms_pol' }
    )
    gridDefender = @(
        [PSCustomObject]@{ Name = 'Real-Time Protection'; Value = 'On' }
    )
    gridAppV = @(
        [PSCustomObject]@{ Kind = 'Application'; Name = 'Sample Viewer'; Version = '1.0'; DetailText = 'Cached, not running.' }
    )
    gridRz = @(
        [PSCustomObject]@{ ProductName = '7-Zip'; Manufacturer = 'Igor Pavlov'; ProductVersion = '24.09'; Downloads = 1200; CategoryText = 'Compression' }
    )
    gridUpdate = @(
        [PSCustomObject]@{ Name = 'Current Version'; Value = '2026.12.21.0032' }
    )
    gridLogFiles    = @(
        [PSCustomObject]@{ Name = 'AppEnforce.log'; Length = 1536; Size = '1.5 KB'; LastWritten = '2026-12-13 15:02:11' }
        [PSCustomObject]@{ Name = 'PolicyAgent.log'; Length = 524288; Size = '512.0 KB'; LastWritten = '2026-12-13 14:58:40' }
    )
    gridLogEntries  = @(
        [PSCustomObject]@{ Number = 1; Time = '2026-12-13 15:02:10.120'; Type = 'Information'; Component = 'AppEnforce'; Thread = '4'; Message = 'Prepared command line'; FullMessage = 'Prepared command line'; ErrorCode = ''; ErrorText = '' }
        [PSCustomObject]@{ Number = 2; Time = '2026-12-13 15:02:11.004'; Type = 'Error'; Component = 'AppEnforce'; Thread = '4'; Message = 'Unmatched exit code (0x87D00324) is considered an execution failure.'; FullMessage = 'Unmatched exit code (0x87D00324) is considered an execution failure.'; ErrorCode = '0x87D00324'; ErrorText = 'The application was not detected after installation completed.' }
    )
}

# Runs in the STA runspace. Opens the main window and measures every view in one theme and size.
# Arguments: Config, Dark, W, H, Rows.
$script:MainMeasureScript = {
    $cfg = $Arguments.Config
    $w = Open-TestWindow -XamlPath (Join-Path $Root $cfg.Xaml) -Dark $Arguments.Dark -Width $Arguments.W -Height $Arguments.H
    try {
    foreach ($grid in $Arguments.Rows.Keys) {
        $g = $w.FindName($grid)
        $g.ItemsSource = @($Arguments.Rows[$grid])
        # The first row is selected, so that the selected state (white text on the highlight) is measured too.
        if (@($Arguments.Rows[$grid]).Count -gt 0) { $g.SelectedIndex = 0 }
    }
    # Entered text, so the contrast of the input text is measured too.
    $w.FindName('txtDevice').Text = 'device-a'
    $w.FindName('txtSiteServer').Text = 'site.example.test'
    $w.FindName('txtSummary').Text = 'Device device-a; client service Running; discovery data found; 2 applications; 2 update rows; 1 collections; 0 problems.'
    $w.FindName('txtProblems').Text = 'No problems. Every part of the inspection ran.'
    $w.FindName('txtLog').Text = '09:00:00  Device Inspector ready.'
    $w.FindName('txtVersion').Text = 'v2026.11.07.0004'
    # Contrast is read only at the design size (the work area). Clipped text and off-screen controls are read at both sizes.
    $full = -not ($Arguments.W -eq 1024 -and $Arguments.H -eq 720)
    $out = @()
    foreach ($view in $cfg.Views) {
        Set-Progress ('main window view ' + $view.Name)
        foreach ($v in $cfg.Views) { $w.FindName($v.Container).Visibility = if ($v.Name -eq $view.Name) { 'Visible' } else { 'Collapsed' } }
        Initialize-ShellTheme -Window $w -Dark $Arguments.Dark -Views $cfg.Views `
            -OptionsButtonName $cfg.OptionsButton -LogLabelName $cfg.LogLabel -ActiveView $view.Name
        # An assignment keeps a single result an array. An if expression in the object below would unroll it.
        $selected = @(); $comboItems = @(); $buttonStates = @()
        if ($full) { $selected = @(Get-SelectedItemContrast $w); $comboItems = @(Get-ComboItemContrast $w); $buttonStates = @(Get-ButtonStateContrast $w) }
        $out += [PSCustomObject]@{
            View        = $view.Name
            Text        = if ($full) { @(Get-TextContrast $w) } else { @() }
            Clipped     = @(Get-ClippedText $w)
            Offscreen   = @(Get-OffscreenControls $w)
            Interactive = if ($full) { @(Get-InteractiveContrast $w) } else { @() }
            TitleBar    = if ($full) { Get-TitleBarContrast $w } else { $null }
            Selected    = $selected
            ComboItems  = $comboItems
            ButtonStates = $buttonStates
        }
    }
    , $out
    }
    finally { $w.Close() }
}

# Runs in the STA runspace. Opens the Options dialog from its XAML text at its declared and minimum
# size and measures every pane. The main window is opened first, because the dialog takes the theme
# context of the shell (Set-DialogTheme). Arguments: Config, Xaml, Dark.
$script:DialogMeasureScript = {
    $cfg = $Arguments.Config
    $main = Open-TestWindow -XamlPath (Join-Path $Root $cfg.Xaml) -Dark $Arguments.Dark -Width 1024 -Height 720
    try {
    Initialize-ShellTheme -Window $main -Dark $Arguments.Dark -Views $cfg.Views -OptionsButtonName $cfg.OptionsButton -LogLabelName $cfg.LogLabel -ActiveView $cfg.Views[0].Name
    [xml]$x = $Arguments.Xaml
    $probe = [System.Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
    $sizes = @(, @($probe.Width, $probe.Height))
    if ($probe.MinWidth -gt 0 -and $probe.MinHeight -gt 0) { $sizes += , @($probe.MinWidth, $probe.MinHeight) }
    $probe = $null
    $panes = $cfg.DialogPanes
    $rows = foreach ($s in $sizes) {
        $w = Open-TestWindow -XamlText $Arguments.Xaml -Dark $Arguments.Dark -Width $s[0] -Height $s[1]
        try {
        # Entered text, so the contrast of the input text is measured too.
        $w.FindName('txtSiteCode').Text = 'ABC'
        $w.FindName('txtSmsProvider').Text = 'site.example.test'
        $w.FindName('txtAboutVersion').Text = 'Device Inspector v2026.11.07.0004'
        Set-DialogTheme -Dialog $w -IsDark $Arguments.Dark
        foreach ($pane in $panes) {
            Set-Progress ('dialog pane ' + $pane)
            foreach ($p in $panes) { $w.FindName($p).Visibility = if ($p -eq $pane) { 'Visible' } else { 'Collapsed' } }
            Wait-Layout $w
            [PSCustomObject]@{
                Pane = $pane; Size = ('{0}x{1}' -f $s[0], $s[1])
                Text = @(Get-TextContrast $w); Interactive = @(Get-InteractiveContrast $w)
                Clipped = @(Get-ClippedText $w); Offscreen = @(Get-OffscreenControls $w)
                Overflow = @(Get-VerticalOverflow $w $panes)
                ButtonStates = @(Get-ButtonStateContrast $w)
                TitleBar = Get-TitleBarContrast $w
            }
        }
        }
        finally { $w.Close() }
    }
    , @($rows)
    }
    finally { $main.Close() }
}

# Runs in the STA runspace. Opens the action confirmation from its XAML text, owned by the
# themed main window, fills the texts as the shell does, and measures it. Arguments: Config, Xaml, Dark.
$script:ActionDialogMeasureScript = {
    $cfg = $Arguments.Config
    $main = Open-TestWindow -XamlPath (Join-Path $Root $cfg.Xaml) -Dark $Arguments.Dark -Width 1024 -Height 720
    Initialize-ShellTheme -Window $main -Dark $Arguments.Dark -Views $cfg.Views -OptionsButtonName $cfg.OptionsButton -LogLabelName $cfg.LogLabel -ActiveView $cfg.Views[0].Name
    $w = Open-TestWindow -XamlText $Arguments.Xaml -Dark $Arguments.Dark -Width 560 -Height 300
    try {
    $w.FindName('txtDeviceCount').Text = 'This action changes 1 device: device-a'
    $w.FindName('txtActionMessage').Text = 'The Configuration Manager client on the device requests machine policy from its management point, then evaluates it (Machine Policy Retrieval & Evaluation Cycle).'
    Set-DialogTheme -Dialog $w -IsDark $Arguments.Dark
    Wait-Layout $w
    $out = [PSCustomObject]@{
        View = 'Action confirmation'
        Text = @(Get-TextContrast $w); Interactive = @(Get-InteractiveContrast $w)
        Clipped = @(Get-ClippedText $w); Offscreen = @(Get-OffscreenControls $w)
        ButtonStates = @(Get-ButtonStateContrast $w)
        TitleBar = Get-TitleBarContrast $w
    }
    $out
    }
    finally { $w.Close(); $main.Close() }
}

# Runs in the STA runspace. Opens the main window (and, for the Options case, the Options dialog
# owned by it), opens a SuiteCommon message box owned by that window, and reads the place and the
# title of both windows while the box is open. A timer on the dispatcher reads the box and closes it,
# because Show-ThemedMessage waits in ShowDialog. Arguments: Config, Xaml (dialog XAML or empty), Dark.
$script:MessageBoxMeasureScript = {
    $cfg = $Arguments.Config
    $main = Open-TestWindow -XamlPath (Join-Path $Root $cfg.Xaml) -Dark $Arguments.Dark -Width 1024 -Height 720
    Initialize-ShellTheme -Window $main -Dark $Arguments.Dark -Views $cfg.Views -OptionsButtonName $cfg.OptionsButton -LogLabelName $cfg.LogLabel -ActiveView $cfg.Views[0].Name
    # Put the owner on screen, where a person sees it, at its minimum size.
    $main.Left = 0; $main.Top = 0; $main.Width = $main.MinWidth; $main.Height = $main.MinHeight
    Wait-Layout $main
    $owner = $main
    $dialog = $null
    try {
    if ($Arguments.Xaml) {
        [xml]$x = $Arguments.Xaml
        $dialog = [System.Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $x))
        $dialog.Owner = $main
        $dialog.ShowInTaskbar = $false
        Set-DialogTheme -Dialog $dialog -IsDark $Arguments.Dark
        $dialog.Show()
        Wait-Layout $dialog
        $owner = $dialog
    }
    $global:HarnessOwner = $owner
    $global:HarnessBox = $null
    $global:HarnessTicks = 0
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(100)
    $timer.Add_Tick({
            $global:HarnessTicks++
            # The owner also owns the glow windows of MahApps (one on each edge), so the box is found by its button.
            $box = @($global:HarnessOwner.OwnedWindows) | Where-Object { $_.IsLoaded -and $_ -is [MahApps.Metro.Controls.MetroWindow] -and $_.FindName('btnPrimary') } | Select-Object -First 1
            # Read the box some ticks after it loaded, so SizeToContent and the start location are applied.
            if ($box -and -not $global:HarnessBox -and $global:HarnessTicks -ge 10) {
                $o = $global:HarnessOwner
                $global:HarnessBox = [PSCustomObject]@{
                    OwnerTitle = $o.Title; BoxTitle = $box.Title
                    OwnerLeft = $o.Left; OwnerTop = $o.Top; OwnerWidth = $o.ActualWidth; OwnerHeight = $o.ActualHeight
                    BoxLeft = $box.Left; BoxTop = $box.Top; BoxWidth = $box.ActualWidth; BoxHeight = $box.ActualHeight
                }
                $box.Close()
            }
            elseif ($global:HarnessTicks -ge 100) { foreach ($b in @($global:HarnessOwner.OwnedWindows | Where-Object { $_ -is [MahApps.Metro.Controls.MetroWindow] })) { $b.Close() } }
        })
    $timer.Start()
    try { [void](Show-ThemedMessage -Owner $owner -Title 'Device Inspector' -Message 'An SMS Provider needs a site code. Enter it in Options.' -Icon Warn) }
    finally { $timer.Stop() }
    $global:HarnessBox
    }
    finally { if ($dialog) { $dialog.Close() }; $main.Close() }
}
