#Requires -Version 5.1
# The window parts that are not a device page: the connection row, the home page, page search and history, the options
# dialog and the first setup. start-deviceinspector.ps1 dot-sources this file, so the file uses the controls, the state
# and the functions of that script. No control of the window takes a password. The tool uses the signed-in user, or the alternate
# credential that the standard Windows credential dialog gives. The credential stays in memory only.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification='$global:Prefs belongs to start-deviceinspector.ps1.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification='WPF event handler scriptblocks bind positional sender and args.')]
param()

$colSidebar     = $window.FindName('colSidebar')
$viewHome       = $window.FindName('viewHome')
$txtHomeEmpty   = $window.FindName('txtHomeEmpty')
$panelHomeTiles = $window.FindName('panelHomeTiles')
$btnNavMenu     = $window.FindName('btnNavMenu')
$btnNavBack     = $window.FindName('btnNavBack')
$btnPinPage     = $window.FindName('btnPinPage')
$txtPageSearch  = $window.FindName('txtPageSearch')
$popPageSearch  = $window.FindName('popPageSearch')
$lstPageSearch  = $window.FindName('lstPageSearch')

$btnConnect        = $window.FindName('btnConnect')
$btnDisconnect     = $window.FindName('btnDisconnect')
$btnPing           = $window.FindName('btnPing')
$btnCredential     = $window.FindName('btnCredential')
$cboRecentDevices  = $window.FindName('cboRecentDevices')
$txtPort           = $window.FindName('txtPort')
$chkUseSsl         = $window.FindName('chkUseSsl')
$txtSession        = $window.FindName('txtSession')
$txtSessionWarning = $window.FindName('txtSessionWarning')

# The device that the window holds data of. Empty when there is none.
$script:SessionName = ''
$script:PageHistory = New-Object -TypeName 'System.Collections.Generic.Stack[string]'
$script:PageShown   = $script:ActiveView
$script:PageGoingBack = $false
$script:EmptySummaryText = [string]$txtSummary.Text

# === Connection options ===
# A runspace imports the module again, so each one gets the port and SSL of the settings before it runs a read or an action.
function Set-ShellRunspaceConnection {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Sets session defaults in a background runspace only.')]
    param([Parameter(Mandatory)]$Runspace)
    $ps = [powershell]::Create()
    try {
        $ps.Runspace = $Runspace
        [void]$ps.AddCommand('Set-DeviceInspectorConnectionOption').AddParameter('Port', [int]$global:Prefs['WinRmPort']).AddParameter('UseSsl', [bool]$global:Prefs['WinRmUseSsl'])
        [void]$ps.Invoke()
        if ($ps.HadErrors) { throw [string]$ps.Streams.Error[0] }
    }
    finally { $ps.Dispose() }
}

# Takes the port and SSL boxes into the settings and into every runspace that starts from now on. False for a wrong port.
function Save-ShellConnectionSetting {
    $text = ([string]$txtPort.Text).Trim()
    if (-not $text) { $text = '0' }
    $set = Set-DeviceInspectorSetting -Settings $global:Prefs -Name 'WinRmPort' -Value $text
    if (-not $set.Succeeded) {
        Add-LogLine 'WinRM Port: enter a number from 1 to 65535, or leave it empty.'
        Set-StatusText 'The WinRM port is not valid.'
        return $false
    }
    $null = Set-DeviceInspectorSetting -Settings $global:Prefs -Name 'WinRmUseSsl' -Value ([bool]$chkUseSsl.IsChecked)
    Save-DiPreferences -Prefs $global:Prefs
    $null = Set-DeviceInspectorConnectionOption -Port ([int]$global:Prefs['WinRmPort']) -UseSsl:([bool]$global:Prefs['WinRmUseSsl'])
    # The read runspace holds the old options. It is dropped only when it runs nothing.
    if (-not $script:IsBusy -and $script:BgRunspace) {
        Close-SuiteBgRunspace -Runspace $script:BgRunspace
        $script:BgRunspace = $null
    }
    return $true
}

# === Alternate credentials ===
# One credential for the SMS Provider and for every device. The module holds it in memory, for every runspace of the window.
# The window asks for it with the standard Windows credential dialog (Get-Credential). It has no password box of its own. It
# shows the account in the footer, and it never shows, saves or logs the password.
$script:CredentialFooter = $null
$script:CredentialShownVersion = -1
$script:CredentialRefusedShown = ''

function Request-ShellCredential {
    param([string]$UserName = '')
    $ask = @{
        Title       = 'Alternate Credentials'
        Message     = 'Enter the account for the SMS Provider and for every device. The password stays in memory. It is not saved, shown or logged.'
        ErrorAction = 'Stop'
    }
    if ($UserName) { $ask['UserName'] = $UserName }
    Get-Credential @ask
}

# True, with a message, while a read or an action runs: a change of the account must not reach a run that has started.
function Test-ShellCredentialBusy {
    if ($script:IsBusy -or @($script:RunList | Where-Object { $_ }).Count -gt 0) {
        Add-LogLine 'Alternate credentials: wait until the running work and the running actions end, then change the credentials.'
        Set-StatusText 'Wait until the running work ends.'
        return $true
    }
    return $false
}

function Set-ShellCredential {
    if (Test-ShellCredentialBusy) { return }
    $current = Get-DeviceInspectorSessionAccount
    $credential = $null
    try { $credential = Request-ShellCredential -UserName $(if ($current.Mode -eq 'Alternate') { [string]$current.Account } else { '' }) }
    catch {
        Write-ErrorLog ('The credential dialog failed: {0}' -f $_.Exception.Message)
        Add-LogLine 'Alternate credentials: the dialog did not open. The log file has the reason.'
        return
    }
    if ($null -eq $credential) { Add-LogLine 'Alternate credentials: no change.'; return }
    try { $account = Set-DeviceInspectorSessionCredential -Credential $credential }
    catch {
        Write-ErrorLog ('The credential was not set: {0}' -f $_.Exception.Message)
        Add-LogLine 'Alternate credentials: the credential was not set. The log file has the reason.'
        return
    }
    $script:CredentialRefusedShown = ''
    Add-LogLine ('Alternate credentials: {0} is the account for the SMS Provider and every device. The password stays in memory only.' -f $account.Account)
    Set-StatusText 'Alternate credentials set.'
    Update-ShellCredentialFooter -Force
}

function Clear-ShellCredential {
    if (Test-ShellCredentialBusy) { return }
    $null = Clear-DeviceInspectorSessionCredential
    $script:CredentialRefusedShown = ''
    Add-LogLine 'Alternate credentials: cleared. The signed-in account applies again.'
    Set-StatusText 'Alternate credentials cleared.'
    Update-ShellCredentialFooter -Force
}

# Shows the account in use at the right end of the footer, with one action to change it and one to clear it.
function Initialize-ShellCredentialFooter {
    param([Parameter(Mandatory)]$Site)
    $grid = $Site.Parent
    if ($grid -isnot [System.Windows.Controls.Grid]) { return }
    $footerStyle = Get-SuiteFooterStyle
    $makeElement = {
        param([string]$Name, [string]$Tip, [string]$AutomationName, [int]$Column, [scriptblock]$OnOpen)
        $element = New-Object System.Windows.Controls.TextBlock
        $element.Name = $Name
        $element.Margin = [System.Windows.Thickness]::new(12, 0, 0, 0)
        $element.VerticalAlignment = 'Center'
        $element.HorizontalAlignment = 'Right'
        $element.ToolTip = $Tip
        [System.Windows.Automation.AutomationProperties]::SetName($element, $AutomationName)
        $element.FontFamily = New-Object System.Windows.Media.FontFamily($footerStyle.FontFamily)
        $element.FontSize = [double]$footerStyle.FontSize
        $element.FontWeight = [System.Windows.FontWeights]::($footerStyle.FontWeight)
        $element.FontStyle = [System.Windows.FontStyles]::($footerStyle.FontStyle)
        $element.TextDecorations = $null
        $element.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $footerStyle.Foreground)
        $element.Cursor = [System.Windows.Input.Cursors]::Hand
        $element.Focusable = $true
        $element.Add_MouseLeftButtonUp($OnOpen)
        $element.Add_KeyUp({ param($objSource, $objKey) if ($objKey.Key -eq 'Enter' -or $objKey.Key -eq 'Space') { & $objSource.Tag } })
        $element.Tag = $OnOpen
        [System.Windows.Controls.Grid]::SetColumn($element, $Column)
        [void]$grid.Children.Add($element)
        try { $window.RegisterName($Name, $element) } catch { $null = $_ }
        $element
    }
    foreach ($index in 1..2) {
        $column = New-Object System.Windows.Controls.ColumnDefinition
        $column.Width = [System.Windows.GridLength]::Auto
        [void]$grid.ColumnDefinitions.Add($column)
    }
    $columnBase = $grid.ColumnDefinitions.Count - 2
    $script:CredentialFooter = @{
        Account = (& $makeElement 'txtFooterAccount' 'The account that Device Inspector uses for the SMS Provider and for every device. Select it to enter alternate credentials.' 'Account In Use' $columnBase { Set-ShellCredential })
        Clear   = (& $makeElement 'txtFooterAccountClear' 'Remove the alternate credentials from memory. The signed-in account applies again.' 'Clear Alternate Credentials' ($columnBase + 1) { Clear-ShellCredential })
    }
    $script:CredentialFooter.Clear.Text = 'Clear Alternate Credentials'
    $script:CredentialShownVersion = -1
    Update-ShellCredentialFooter -Force
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(1000)
    $timer.Add_Tick({ try { Update-ShellCredentialFooter } catch { $null = $_ } })
    $timer.Start()
    $script:CredentialTimer = $timer
}

# Brings the footer and the log up to date with the account state of the module. A refused credential shows once for each state.
function Update-ShellCredentialFooter {
    param([switch]$Force)
    if ($null -eq $script:CredentialFooter) { return }
    $state = Get-DeviceInspectorSessionAccount
    if (-not $Force -and $state.Version -eq $script:CredentialShownVersion) { return }
    $script:CredentialShownVersion = $state.Version
    $alternate = $state.Mode -eq 'Alternate'
    $refused = @($state.Refused)
    $suffix = if (-not $alternate) { 'Signed In' } elseif ($refused.Count -gt 0) { 'Refused' } else { 'Alternate' }
    $script:CredentialFooter.Account.Text = ('Account: {0} ({1})' -f $state.Account, $suffix)
    $script:CredentialFooter.Clear.Visibility = if ($alternate) { 'Visible' } else { 'Collapsed' }
    if ($refused.Count -gt 0) {
        $line = ('Alternate credentials: Windows refused {0} on {1}. One attempt was made. No other attempt is made there until you set the credentials again.' -f $state.Account, ($refused -join ', '))
        if ($line -ne $script:CredentialRefusedShown) {
            $script:CredentialRefusedShown = $line
            Add-LogLine $line
            Set-StatusText ('Windows refused {0}. Set the credentials again.' -f $state.Account)
        }
    }
}
# === Session ===
function Set-ShellWarning {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Sets one text of the window.')]
    param([string[]]$Text = @())
    $lines = @($Text | Where-Object { $_ })
    $txtSessionWarning.Text = (@($lines | ForEach-Object { 'Warning: ' + $_ }) -join [Environment]::NewLine)
    $txtSessionWarning.Visibility = if ($lines.Count -gt 0) { 'Visible' } else { 'Collapsed' }
}

function Update-ShellRecentList {
    $cboRecentDevices.ItemsSource = @($global:Prefs['RecentDevices'] | Where-Object { $_ })
}

# Names the device in the title and in the recent list. A session card of another device is removed.
function Sync-ShellSession {
    param([Parameter(Mandatory)][string]$ComputerName)
    if ($script:SessionName -ne $ComputerName) {
        $txtSession.Text = 'Not connected. The data on screen is from the inspection.'
        Set-ShellWarning
        $script:SessionName = $ComputerName
    }
    $window.Title = Get-DeviceInspectorWindowTitle -ComputerName $ComputerName
    $btnDisconnect.IsEnabled = $true
    if ($ComputerName -match '^[A-Za-z0-9_.-]{1,255}\z') {
        $null = Add-DeviceInspectorRecentDevice -Settings $global:Prefs -ComputerName $ComputerName
        Save-DiPreferences -Prefs $global:Prefs
        Update-ShellRecentList
    }
}

# Removes the data of the device from every view. A running device action is not stopped: its result goes to the log, and
# no view shows it for another device.
function Reset-ShellSession {
    $script:SessionName = ''
    $script:Inspection = $null
    $script:AppRows = @()
    Update-AppFilter
    foreach ($grid in $gridFacts, $gridUpdates, $gridCollections, $gridDeployments) { $grid.ItemsSource = @() }
    $txtSummary.Text = $script:EmptySummaryText
    $txtVerdict.Text = ''
    $txtFindings.Text = ''
    $txtFindings.Visibility = 'Collapsed'
    $txtProblems.Text = ''
    $btnViewProblems.Content = 'Problems'
    Clear-LogView
    Clear-CacheView
    $script:PageData = @{}
    $script:PageComputer = ''
    # The name matches no device, so every page clears itself.
    $noDevice = '(none)'
    Clear-PageView -ComputerName $noDevice
    $script:PageComputer = ''
    $txtSession.Text = 'Not connected.'
    Set-ShellWarning
    $window.Title = Get-DeviceInspectorWindowTitle
    $btnDisconnect.IsEnabled = $false
    Update-ControlState
    Update-StatusBarSummary
}

function Get-ShellSessionText {
    param([Parameter(Mandatory)]$Probe)
    $first = @(('Connected to {0} ({1}).' -f $Probe.ComputerName, $Probe.AuthenticationMode))
    if ($Probe.OperatingSystem) { $first += ('{0}, build {1}.' -f $Probe.OperatingSystem.Caption, $Probe.OperatingSystem.BuildNumber) }
    if ($Probe.Domain) { $first += ('{0} {1}.' -f $(if ($Probe.PartOfDomain) { 'Domain' } else { 'Workgroup' }), $Probe.Domain) }
    if ($Probe.PowerShellVersion) { $first += ('PowerShell {0}.' -f $Probe.PowerShellVersion) }
    $second = @()
    if ($Probe.ClientInstalled) {
        $second += ('Client {0}, CcmExec {1}.' -f $Probe.ClientVersion, $Probe.ServiceState)
        if ($Probe.SiteCode) { $second += ('Site {0}.' -f $Probe.SiteCode) }
        if ($Probe.ManagementPoint) { $second += ('Management point {0}.' -f $Probe.ManagementPoint) }
    }
    else { $second += 'No Configuration Manager client was found.' }
    if ($Probe.UptimeText) { $second += ('Up {0}.' -f $Probe.UptimeText) }
    $pending = $Probe.PendingRestart
    if ($pending) {
        $any = @('Client', 'ComponentServicing', 'WindowsUpdate', 'FileRename' | Where-Object { $pending.$_ })
        $second += ('Restart pending: {0}.' -f $(if ($any.Count -gt 0) { 'Yes' } else { 'No' }))
    }
    return (($first -join ' '), ($second -join ' ')) -join [Environment]::NewLine
}

function Get-ShellTargetName {
    $name = ([string]$txtDevice.Text).Trim()
    if ($name -notmatch '^[A-Za-z0-9_.-]{1,255}\z') {
        Add-LogLine 'Enter a device name. It can hold letters, digits, dots, hyphens and underscores.'
        Set-StatusText 'Enter a device name.'
        return ''
    }
    return $name
}

function Connect-ShellDevice {
    if ($script:IsBusy) { return }
    $name = Get-ShellTargetName
    if (-not $name) { return }
    if (-not (Save-ShellConnectionSetting)) { return }
    Reset-ShellSession
    $txtSession.Text = ('Connecting to {0}...' -f $name)
    $warnings = @(Get-DeviceInspectorConnectionWarning -ComputerName $name)
    Set-ShellWarning -Text $warnings
    foreach ($warning in $warnings) { Add-LogLine ('Connect: {0}' -f $warning) }
    Add-LogLine ('Connect: {0}' -f $name)
    Start-BackgroundWork -Title ('Connecting to {0}' -f $name) -Step 'Testing WinRM...' -Arguments @{ Device = $name } -Work {
        param($A, $State)
        try { $State.Result = Get-DeviceInspectorConnectionProbe -ComputerName $A.Device }
        catch { $State.ErrorMsg = [string]$_.Exception.Message }
        finally { $State.Done = $true }
    } -OnDone {
        param($State)
        Complete-ShellConnect -State $State
    }
}

function Complete-ShellConnect {
    param([Parameter(Mandatory)]$State)
    $probe = $State.Result
    if ($State.ErrorMsg -or -not $probe -or -not $probe.Connected) {
        $reason = if ($State.ErrorMsg) { [string]$State.ErrorMsg } else { [string]$probe.Detail }
        Write-ErrorLog ('Connect failed: {0}' -f $reason)
        $message = if ($probe -and $probe.Message) { [string]$probe.Message } else { 'The connection failed. The log file has the reason.' }
        $txtSession.Text = 'Not connected. The last connection failed.'
        Add-LogLine ('Connect failed: {0}' -f $message)
        Set-StatusText 'Connect failed.'
        [void](Show-ThemedMessage -Owner $window -Title 'Connect' -Message $message -Icon Error)
        return
    }
    $script:SessionName = [string]$probe.ComputerName
    $txtSession.Text = Get-ShellSessionText -Probe $probe
    foreach ($line in @($probe.ProblemDetail | Where-Object { $_ })) { Write-ErrorLog ('Connect: {0}' -f $line) }
    foreach ($line in @($probe.Problems | Where-Object { $_ })) { Add-LogLine ('Connect: {0}' -f $line) }
    Sync-ShellSession -ComputerName ([string]$probe.ComputerName)
    Invoke-Inspect
}

function Disconnect-ShellDevice {
    if ($script:IsBusy) {
        # Cancel drops the runspace, so a late result of the old device cannot arrive. A site change is never cut off.
        Invoke-CancelWork
        if ($script:IsBusy) { return }
    }
    Reset-ShellSession
    Add-LogLine 'Disconnected.'
}

function Test-ShellPing {
    if ($script:IsBusy) { return }
    $name = Get-ShellTargetName
    if (-not $name) { return }
    Start-BackgroundWork -Title ('Pinging {0}' -f $name) -Step 'Waiting for a reply...' -Arguments @{ Device = $name } -Work {
        param($A, $State)
        try { $State.Result = Test-DeviceInspectorPing -ComputerName $A.Device }
        catch { $State.ErrorMsg = [string]$_.Exception.Message }
        finally { $State.Done = $true }
    } -OnDone {
        param($State)
        if ($State.ErrorMsg) { Write-ErrorLog ('Ping failed: {0}' -f $State.ErrorMsg); Add-LogLine 'Ping failed. The log file has the reason.'; return }
        Add-LogLine ([string]$State.Result.Text)
        Set-StatusText ([string]$State.Result.Text)
    }
}

# === Pages, home and search ===
function Get-ShellPageList {
    foreach ($entry in $script:ViewButtons) {
        if ($entry.Name -eq 'Home' -or $entry.IsGroup) { continue }
        $meta = $script:ViewMeta[$entry.Name]
        [pscustomobject]@{ Name = $entry.Name; Title = [string]$meta.Title; Description = [string]$meta.Subtitle; Button = $entry.Button }
    }
}

# Opens a page the way its sidebar button does, so the page runs its own start steps.
function Open-ShellPage {
    param([Parameter(Mandatory)][string]$Name)
    $entry = @($script:ViewButtons | Where-Object { $_.Name -eq $Name })
    if ($entry.Count -eq 0) { return }
    $entry[0].Button.RaiseEvent((New-Object -TypeName 'System.Windows.RoutedEventArgs' -ArgumentList ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
}

function Update-ShellPinButton {
    $isHome = $script:ActiveView -eq 'Home'
    $btnPinPage.Visibility = if ($isHome) { 'Collapsed' } else { 'Visible' }
    $btnPinPage.Content = if (@($global:Prefs['PinnedPages']) -contains $script:ActiveView) { 'Unpin from Home' } else { 'Pin to Home' }
}

function Set-ShellPin {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Saves one list of the settings.')]
    param([Parameter(Mandatory)][string]$Name, [switch]$Unpin)
    $null = Set-DeviceInspectorPinnedPage -Settings $global:Prefs -Name $Name -Unpin:$Unpin
    Save-DiPreferences -Prefs $global:Prefs
    Update-ShellHome
    Update-ShellPinButton
}

function Update-ShellHome {
    $panelHomeTiles.Children.Clear()
    $pinned = @($global:Prefs['PinnedPages'] | Where-Object { $_ })
    $pages = @(if ($pinned.Count -gt 0) { Select-DeviceInspectorPage -Page @(Get-ShellPageList) -Pinned $pinned })
    $txtHomeEmpty.Visibility = if ($pages.Count -eq 0) { 'Visible' } else { 'Collapsed' }
    foreach ($page in $pages) {
        $title = New-Object -TypeName 'System.Windows.Controls.TextBlock'
        $title.Text = $page.Title
        $title.FontSize = 14
        $title.FontWeight = 'SemiBold'
        $text = New-Object -TypeName 'System.Windows.Controls.TextBlock'
        $text.Text = $page.Description
        $text.FontSize = 11
        $text.FontWeight = 'SemiBold'
        $text.TextWrapping = 'Wrap'
        $text.Margin = '0,4,0,0'
        $body = New-Object -TypeName 'System.Windows.Controls.StackPanel'
        [void]$body.Children.Add($title)
        [void]$body.Children.Add($text)

        $open = New-Object -TypeName 'System.Windows.Controls.Button'
        $open.Style = $window.FindResource('SquareInlineButtonStyle')
        $open.Content = $body
        $open.Width = 300
        $open.Height = 96
        $open.Margin = '0'
        $open.Padding = '12,8,12,8'
        $open.HorizontalContentAlignment = 'Left'
        $open.VerticalContentAlignment = 'Top'
        $open.Tag = $page.Name
        [System.Windows.Automation.AutomationProperties]::SetName($open, ('Open {0}' -f $page.Title))
        $open.Add_Click({ param($s, $e) Open-ShellPage -Name ([string]$s.Tag) })

        $unpin = New-Object -TypeName 'System.Windows.Controls.Button'
        $unpin.Style = $window.FindResource('SquareInlineButtonStyle')
        $unpin.Content = 'Unpin'
        $unpin.Margin = '0,4,0,0'
        $unpin.HorizontalAlignment = 'Right'
        $unpin.Tag = $page.Name
        [System.Windows.Automation.AutomationProperties]::SetName($unpin, ('Unpin {0}' -f $page.Title))
        $unpin.Add_Click({ param($s, $e) Set-ShellPin -Name ([string]$s.Tag) -Unpin })

        $tile = New-Object -TypeName 'System.Windows.Controls.StackPanel'
        $tile.Margin = '0,0,12,12'
        [void]$tile.Children.Add($open)
        [void]$tile.Children.Add($unpin)
        [void]$panelHomeTiles.Children.Add($tile)
    }
}

# Runs after each page change (the page title changes with the page).
function Update-ShellPageState {
    $view = [string]$script:ActiveView
    $viewHome.Visibility = if ($view -eq 'Home') { 'Visible' } else { 'Collapsed' }
    if ($view -ne $script:PageShown) {
        if (-not $script:PageGoingBack) { $script:PageHistory.Push($script:PageShown) }
        $script:PageShown = $view
    }
    $btnNavBack.IsEnabled = $script:PageHistory.Count -gt 0
    if ($view -eq 'Home') { Update-ShellHome }
    Update-ShellPinButton
}

function Show-ShellPreviousPage {
    if ($script:PageHistory.Count -eq 0) { return }
    $name = $script:PageHistory.Pop()
    $script:PageGoingBack = $true
    try { Open-ShellPage -Name $name } finally { $script:PageGoingBack = $false }
    $btnNavBack.IsEnabled = $script:PageHistory.Count -gt 0
}

function Switch-ShellSidebar {
    $colSidebar.Width = if ($colSidebar.Width.Value -gt 0) { [System.Windows.GridLength]::new(0) } else { [System.Windows.GridLength]::new(230) }
}

# === Navigation pane groups (O-004) ===
# The collapsed groups are saved as NavCollapsedGroups. A missing or wrong value gives the default (Get-DeviceInspectorNavigationCollapsed).
# A collapsed group still shows the button of the view on screen, so the selected view is always visible.
$script:NavGroups = @(foreach ($group in (Get-DeviceInspectorNavigationGroup)) {
        [pscustomobject]@{ Name = $group.Name; Key = $group.Key; Header = $window.FindName('btnGroup' + $group.Key); Glyph = $window.FindName('pathGroup' + $group.Key) }
    })
$script:NavCollapsed = @(Get-DeviceInspectorNavigationCollapsed -Settings $global:Prefs)
$script:NavGlyphExpanded = [System.Windows.Media.Geometry]::Parse('M 0,0 L 4,4 L 8,0')
$script:NavGlyphCollapsed = [System.Windows.Media.Geometry]::Parse('M 0,0 L 4,4 L 0,8')

function Update-ShellNavigation {
    foreach ($layout in @(Get-DeviceInspectorNavigationLayout -Collapsed ([string[]]@($script:NavCollapsed)) -ActiveView ([string]$script:ActiveView))) {
        foreach ($view in $layout.View) {
            $entry = @($script:ViewButtons | Where-Object { $_.Name -eq $view.Name -and -not $_.IsGroup }) | Select-Object -First 1
            if ($entry) { $entry.Button.Visibility = $(if ($view.Shown) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }) }
        }
        $nav = @($script:NavGroups | Where-Object { $_.Key -eq $layout.Key }) | Select-Object -First 1
        if (-not $nav) { continue }
        $nav.Glyph.Data = $(if ($layout.Expanded) { $script:NavGlyphExpanded } else { $script:NavGlyphCollapsed })
        [System.Windows.Automation.AutomationProperties]::SetItemStatus($nav.Header, $(if ($layout.Expanded) { 'Expanded' } else { 'Collapsed' }))
    }
}

# Collapses or expands one group and saves the list. With no Collapse value the group changes its state.
function Switch-ShellNavigationGroup {
    param([Parameter(Mandatory)][string]$Name, [Nullable[bool]]$Collapse = $null)
    $now = [string[]]@($script:NavCollapsed) -contains $Name
    $target = $(if ($null -ne $Collapse) { [bool]$Collapse } else { -not $now })
    $script:NavCollapsed = @(Set-DeviceInspectorNavigationCollapsed -Settings $global:Prefs -Name $Name -Collapsed $target)
    Save-DiPreferences -Prefs $global:Prefs
    Update-ShellNavigation
}

function Update-ShellSearch {
    $found = @(Select-DeviceInspectorPage -Page @(Get-ShellPageList) -Text ([string]$txtPageSearch.Text))
    $lstPageSearch.ItemsSource = $found
    if ($found.Count -gt 0) { $lstPageSearch.SelectedIndex = 0 }
    $popPageSearch.IsOpen = $found.Count -gt 0
}

function Open-ShellSearchResult {
    $page = $lstPageSearch.SelectedItem
    if (-not $page) { return }
    $popPageSearch.IsOpen = $false
    $txtPageSearch.Text = ''
    Open-ShellPage -Name ([string]$page.Name)
}

# === Theme ===
function Set-ShellTheme {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Changes the colors of the window and saves the choice.')]
    param([Parameter(Mandatory)][ValidateSet('System', 'Dark', 'Light')][string]$Theme)
    $dark = (Resolve-DeviceInspectorTheme -Theme $Theme -DarkMode ([bool]$global:Prefs['DarkMode'])) -ne 'Light'
    $global:Prefs['Theme'] = ''
    # The switch applies the colors and saves the dark flag.
    $toggleTheme.IsOn = $dark
    $global:Prefs['Theme'] = $Theme
    Save-DiPreferences -Prefs $global:Prefs
}

# === Options and first setup ===
function Show-OptionsDialog {
    param([switch]$Setup)
    $dlgXaml = @'
<Controls:MetroWindow
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    xmlns:Controls="clr-namespace:MahApps.Metro.Controls;assembly=MahApps.Metro"
    Title="Options" Width="760" Height="560"
    MinWidth="640" MinHeight="440"
    WindowStartupLocation="CenterOwner" TitleCharacterCasing="Normal"
    GlowBrush="{DynamicResource MahApps.Brushes.Accent}"
    NonActiveGlowBrush="{DynamicResource MahApps.Brushes.Accent}"
    BorderThickness="1" ShowIconOnTitleBar="False">
    <Window.Resources>
        <ResourceDictionary>
            <ResourceDictionary.MergedDictionaries>
                <ResourceDictionary Source="pack://application:,,,/MahApps.Metro;component/Styles/Controls.xaml" />
                <ResourceDictionary Source="pack://application:,,,/MahApps.Metro;component/Styles/Fonts.xaml" />
                <ResourceDictionary Source="pack://application:,,,/MahApps.Metro;component/Styles/Themes/Dark.Steel.xaml" />
            </ResourceDictionary.MergedDictionaries>
            <!-- Contrast overrides, the same as in MainWindow.xaml: control borders need 3:1 and white title text 4.5:1. -->
            <SolidColorBrush x:Key="MahApps.Brushes.TextBox.Border" Color="#7F7F7F"/>
            <SolidColorBrush x:Key="MahApps.Brushes.WindowTitle.NonActive" Color="#595959"/>
            <!-- The one button template and the one button style, the same as in MainWindow.xaml. No color literal and
                 no Opacity: the colors come from the MahApps theme resources. -->
            <ControlTemplate x:Key="ThemedButtonTemplate" TargetType="Button">
                <Border Name="Bd"
                        Background="{TemplateBinding Background}"
                        BorderBrush="{TemplateBinding BorderBrush}"
                        BorderThickness="{TemplateBinding BorderThickness}"
                        SnapsToDevicePixels="True">
                    <ContentPresenter Name="Cp"
                                      HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"
                                      VerticalAlignment="{TemplateBinding VerticalContentAlignment}"
                                      Margin="{TemplateBinding Padding}"
                                      RecognizesAccessKey="True"
                                      SnapsToDevicePixels="True"/>
                </Border>
                <ControlTemplate.Triggers>
                    <MultiTrigger>
                        <MultiTrigger.Conditions>
                            <Condition Property="IsMouseOver" Value="True"/>
                            <Condition Property="IsEnabled" Value="True"/>
                        </MultiTrigger.Conditions>
                        <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource MahApps.Brushes.ThemeForeground}"/>
                    </MultiTrigger>
                    <Trigger Property="IsKeyboardFocused" Value="True">
                        <Setter TargetName="Bd" Property="BorderBrush" Value="{DynamicResource MahApps.Brushes.ThemeForeground}"/>
                    </Trigger>
                    <Trigger Property="IsPressed" Value="True">
                        <Setter TargetName="Bd" Property="Background" Value="{DynamicResource MahApps.Brushes.AccentBase}"/>
                        <Setter TargetName="Cp" Property="TextElement.Foreground" Value="{DynamicResource MahApps.Brushes.IdealForeground}"/>
                    </Trigger>
                    <Trigger Property="IsEnabled" Value="False">
                        <Setter TargetName="Cp" Property="TextElement.Foreground" Value="{DynamicResource MahApps.Brushes.Gray.MouseOver}"/>
                    </Trigger>
                </ControlTemplate.Triggers>
            </ControlTemplate>

            <Style x:Key="ThemedButtonStyle" TargetType="Button" BasedOn="{StaticResource MahApps.Styles.Button.Square}">

                <Setter Property="BorderBrush" Value="{DynamicResource MahApps.Brushes.Gray2}"/>
                <Setter Property="Template" Value="{StaticResource ThemedButtonTemplate}"/>
                <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.ThemeForeground}"/>
                <Setter Property="BorderThickness" Value="1"/>
                <Setter Property="HorizontalContentAlignment" Value="Center"/>
                <Setter Property="VerticalContentAlignment" Value="Center"/>
                <Setter Property="Controls:ControlsHelper.ContentCharacterCasing" Value="Normal"/>
                <Style.Triggers>
                    <Trigger Property="IsEnabled" Value="False">
                        <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.Gray.MouseOver}"/>
                        <Setter Property="BorderBrush" Value="{DynamicResource MahApps.Brushes.Gray2}"/>
                    </Trigger>
                </Style.Triggers>
            </Style>

            <!-- A disabled text box shows dimmed text. WCAG 1.4.3 exempts a disabled control from the 4.5:1 rule, and the window tests require it to look dimmed. -->
            <Style TargetType="TextBox" BasedOn="{StaticResource MahApps.Styles.TextBox}">
                <Style.Triggers>
                    <Trigger Property="IsEnabled" Value="False">
                        <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.Gray.MouseOver}"/>
                    </Trigger>
                </Style.Triggers>
            </Style>

            <!-- The one secondary dialog style: a gray fill, the theme text color and a visible border. Cancel and every
                 other dialog button that is not the main answer use it. The primary dialog style is DialogAccentButton.
                 No other dialog button style sets a Background. -->
            <Style x:Key="DialogButton" TargetType="Button" BasedOn="{StaticResource ThemedButtonStyle}">
                <Setter Property="Template" Value="{DynamicResource SuiteNeutralButtonTemplate}"/>
                <Setter Property="Background" Value="{DynamicResource MahApps.Brushes.Gray10}"/>
                <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.ThemeForeground}"/>
                <Setter Property="BorderBrush" Value="{DynamicResource MahApps.Brushes.Gray2}"/>
                <Setter Property="MinWidth" Value="90"/>
                <Setter Property="Height" Value="32"/>
                <Setter Property="Padding" Value="14,0,14,0"/>
                <Setter Property="Margin" Value="0,0,8,0"/>
            </Style>
            <!-- The accent fill is the accent base with white text. SuiteAccentButtonTemplate keeps it blue in hover and
                 pressed: each state is one darker step. -->
            <Style x:Key="DialogAccentButton" TargetType="Button" BasedOn="{StaticResource ThemedButtonStyle}">
                <Setter Property="Template" Value="{DynamicResource SuiteAccentButtonTemplate}"/>
                <Setter Property="Background" Value="{DynamicResource MahApps.Brushes.AccentBase}"/>
                <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.IdealForeground}"/>
                <Setter Property="BorderBrush" Value="{DynamicResource MahApps.Brushes.AccentBase}"/>
                <Setter Property="MinWidth" Value="90"/>
                <Setter Property="Height" Value="32"/>
                <Setter Property="Padding" Value="14,0,14,0"/>
                <Setter Property="Margin" Value="0,0,8,0"/>
                <Style.Triggers>
                    <Trigger Property="IsEnabled" Value="False">
                        <Setter Property="Background" Value="{DynamicResource MahApps.Brushes.ThemeBackground}"/>
                        <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.Gray.MouseOver}"/>
                        <Setter Property="BorderBrush" Value="{DynamicResource MahApps.Brushes.Gray2}"/>
                    </Trigger>
                </Style.Triggers>
            </Style>
            <Style x:Key="CategoryRowStyle" TargetType="Button" BasedOn="{StaticResource ThemedButtonStyle}">
                <Setter Property="Template" Value="{DynamicResource SuiteNeutralButtonTemplate}"/>
                <Setter Property="Height" Value="36"/>
                <Setter Property="HorizontalContentAlignment" Value="Left"/>
                <Setter Property="Padding" Value="14,0,14,0"/>
                <Setter Property="FontSize" Value="13"/>
                <Setter Property="Margin" Value="0"/>
            </Style>
            <!-- Field titles are bold, the same in both themes. -->
            <Style x:Key="OptLabel" TargetType="TextBlock">
                <Setter Property="FontWeight" Value="Bold"/>
            </Style>
            <Style x:Key="ThemedComboBoxItemStyle" TargetType="ComboBoxItem" BasedOn="{StaticResource MahApps.Styles.ComboBoxItem}">
                <Style.Triggers>
                    <Trigger Property="IsSelected" Value="True">
                        <Setter Property="Background" Value="{DynamicResource MahApps.Brushes.Highlight}"/>
                        <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.IdealForeground}"/>
                    </Trigger>
                    <Trigger Property="IsHighlighted" Value="True">
                        <Setter Property="Background" Value="{DynamicResource MahApps.Brushes.Highlight}"/>
                        <Setter Property="Foreground" Value="{DynamicResource MahApps.Brushes.IdealForeground}"/>
                    </Trigger>
                </Style.Triggers>
            </Style>
        </ResourceDictionary>
    </Window.Resources>
    <Grid>
        <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="1"/>
            <ColumnDefinition Width="*"/>
        </Grid.ColumnDefinitions>
        <Grid.RowDefinitions>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <Border x:Name="panelCategories" Grid.Column="0" Grid.Row="0" Padding="6,12,0,12" Width="180">
            <StackPanel>
                <Button x:Name="btnCatConnection" Content="Connection" Style="{StaticResource CategoryRowStyle}" ToolTip="Show the SMS Provider and the site code settings."/>
                <Button x:Name="btnCatAppearance" Content="Appearance" Style="{StaticResource CategoryRowStyle}" ToolTip="Show the theme settings."/>
                <Button x:Name="btnCatScripts"    Content="Scripts"    Style="{StaticResource CategoryRowStyle}" ToolTip="Show which scripts can run."/>
                <Button x:Name="btnCatReinstall"  Content="Client Reinstall" Style="{StaticResource CategoryRowStyle}" ToolTip="Show the switches and properties of a client reinstall."/>
                <Button x:Name="btnCatUpdates"    Content="Updates"    Style="{StaticResource CategoryRowStyle}" ToolTip="Show the settings of the automatic update check."/>
                <Button x:Name="btnCatAbout"      Content="About"      Style="{StaticResource CategoryRowStyle}" ToolTip="Show the version, the license and the requirements of Device Inspector."/>
            </StackPanel>
        </Border>
        <Border Grid.Column="1" Grid.Row="0" Background="{DynamicResource MahApps.Brushes.Gray8}"/>
        <ScrollViewer Grid.Column="2" Grid.Row="0" VerticalScrollBarVisibility="Auto">
            <Grid Margin="20,16,20,16">
                <StackPanel x:Name="paneWelcome" Visibility="Collapsed">
                    <TextBlock Text="Welcome to Device Inspector" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <TextBlock FontSize="12" TextWrapping="Wrap" Text="This setup saves the site of this tool for your Windows account. The tool saves no password. You can skip the setup and set the site later in Options."/>
                </StackPanel>
                <StackPanel x:Name="paneConnection" Visibility="Visible">
                    <TextBlock Text="Configuration Manager Connection" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <TextBlock Text="SMS Provider (FQDN)" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,4,0,2"/>
                    <TextBox x:Name="txtSmsProvider" FontSize="12" Padding="6,4,6,4"
                             Controls:TextBoxHelper.Watermark="For example sms01.example.com" ToolTip="Enter the fully qualified domain name of the SMS Provider computer."/>
                    <TextBlock Text="Site Code" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtSiteCode" FontSize="12" Padding="6,4,6,4"
                             Controls:TextBoxHelper.Watermark="For example XYZ. Required." Width="240" HorizontalAlignment="Left" ToolTip="Enter the three-character site code of the site."/>
                    <TextBlock x:Name="txtSiteSource" FontSize="12" TextWrapping="Wrap" Margin="0,8,0,0"/>
                    <StackPanel x:Name="panelConnectionMore">
                        <Button x:Name="btnClearSite" Content="Clear Site" Style="{StaticResource DialogButton}" HorizontalAlignment="Left" Margin="0,8,0,0" ToolTip="Empty both boxes. OK saves the change."/>
                        <CheckBox x:Name="chkShowPing" Content="Show Ping Button" FontSize="12" Margin="0,12,0,0" ToolTip="Show a Ping button beside Connect."/>
                        <Button x:Name="btnRunSetup" Content="Run Setup" Style="{StaticResource DialogButton}" HorizontalAlignment="Left" Margin="0,12,0,0" ToolTip="Close this dialog and start the setup steps."/>
                    </StackPanel>
                    <TextBlock Text="The tool connects with the Windows account that runs it. You can enter alternate credentials with Alternate Credentials in the window. The tool holds them in memory only and stores no password. The tool needs the Configuration Manager console on this computer. The account needs local administrator rights on the device (WinRM). For the site, a domain admin account that is a local administrator of the SMS Provider computer needs no Configuration Manager role. An account with fewer rights on the site is not tested. Only actions make changes."
                               FontSize="11" TextWrapping="Wrap" Margin="0,16,0,0"
                               Foreground="{DynamicResource MahApps.Brushes.Gray1}"/>
                </StackPanel>
                <StackPanel x:Name="paneReview" Visibility="Collapsed">
                    <TextBlock Text="Review" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <TextBlock x:Name="txtReview" FontSize="12" TextWrapping="Wrap"/>
                </StackPanel>
                <StackPanel x:Name="paneAppearance" Visibility="Collapsed">
                    <TextBlock Text="Appearance" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <TextBlock Text="Theme" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,4,0,2"/>
                    <ComboBox x:Name="cboTheme" Width="240" HorizontalAlignment="Left" ItemContainerStyle="{StaticResource ThemedComboBoxItemStyle}"
                              AutomationProperties.Name="Theme" ToolTip="System follows the app theme of Windows.">
                        <ComboBoxItem Content="System"/>
                        <ComboBoxItem Content="Dark"/>
                        <ComboBoxItem Content="Light"/>
                    </ComboBox>
                </StackPanel>
                <StackPanel x:Name="paneScripts" Visibility="Collapsed">
                    <TextBlock Text="Scripts" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <CheckBox x:Name="chkAllowUnsigned" Content="Allow Unsigned Scripts" FontSize="12" ToolTip="Run a script that has no signature."/>
                    <CheckBox x:Name="chkTrustAny" Content="Trust Any Signer" FontSize="12" Margin="0,4,0,0" ToolTip="Run a signed script when this computer trusts its signer."/>
                    <TextBlock Text="Signer Thumbprint" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtThumbprint" FontSize="12" Padding="6,4,6,4" AutomationProperties.Name="Signer Thumbprint"
                             Controls:TextBoxHelper.Watermark="40 hexadecimal characters" ToolTip="The thumbprint of the certificate that signs your scripts."/>
                    <ComboBox x:Name="cboCertificate" Margin="0,8,0,0" DisplayMemberPath="Subject" ItemContainerStyle="{StaticResource ThemedComboBoxItemStyle}"
                              AutomationProperties.Name="Signing Certificates" ToolTip="Code signing certificates of this computer. Select one to use its thumbprint."/>
                    <Button x:Name="btnClearThumbprint" Content="Clear Thumbprint" Style="{StaticResource DialogButton}" HorizontalAlignment="Left" Margin="0,8,0,0" ToolTip="Empty the thumbprint box. OK saves the change."/>
                    <TextBlock x:Name="txtTrust" FontSize="12" TextWrapping="Wrap" Margin="0,12,0,0"/>
                </StackPanel>
                <StackPanel x:Name="paneReinstall" Visibility="Collapsed">
                    <TextBlock Text="Client Reinstall" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <TextBlock FontSize="12" TextWrapping="Wrap" Margin="0,0,0,8" Text="These values apply when the tool installs or reinstalls the client. An empty box or a clear check box keeps what the device already uses. Do not enter a token, a password or another secret."/>
                    <CheckBox x:Name="chkReinstallPki" Content="Use PKI Certificate" FontSize="12" ToolTip="Add the /UsePKICert switch of ccmsetup."/>
                    <CheckBox x:Name="chkReinstallNoCrl" Content="Skip the CRL Check" FontSize="12" Margin="0,4,0,0" ToolTip="Add the /NoCRLCheck switch of ccmsetup."/>
                    <TextBlock Text="Management Point" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtReinstallMp" FontSize="12" Padding="6,4,6,4" AutomationProperties.Name="Management Point"
                             Controls:TextBoxHelper.Watermark="As on the device" ToolTip="The management point that ccmsetup downloads from (/mp)."/>
                    <TextBlock Text="Source Folder" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtReinstallSource" FontSize="12" Padding="6,4,6,4" AutomationProperties.Name="Source Folder"
                             Controls:TextBoxHelper.Watermark="As on the device" ToolTip="A folder with the client installation files, as the device sees it (/source)."/>
                    <TextBlock Text="Site Code (SMSSITECODE)" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtReinstallSiteCode" FontSize="12" Padding="6,4,6,4" Width="240" HorizontalAlignment="Left" AutomationProperties.Name="Reinstall Site Code"
                             Controls:TextBoxHelper.Watermark="As on the device" ToolTip="The site code that the installed client is assigned to."/>
                    <TextBlock Text="Further Switches and Properties" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtReinstallArgument" FontSize="12" Padding="6,4,6,4" AutomationProperties.Name="Further Switches and Properties"
                             Controls:TextBoxHelper.Watermark="For example FSP=fsp01.example.com" ToolTip="ccmsetup switches start with /. client.msi properties are NAME=value. The tool puts the switches first."/>
                </StackPanel>
                <StackPanel x:Name="paneUpdates" Visibility="Collapsed">
                    <TextBlock Text="Updates" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <TextBlock FontSize="12" TextWrapping="Wrap" Margin="0,0,0,8" Text="These settings apply to a copy that is not part of a suite install. A suite install checks for updates through the suite. The check sends no device data."/>
                    <CheckBox x:Name="chkUpdateAuto" Content="Check for Updates at Start" FontSize="12" ToolTip="Look for a newer version of Device Inspector each time the tool starts and the interval passed."/>
                    <TextBlock Text="Check Interval in Hours" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtUpdateInterval" FontSize="12" Padding="6,4,6,4" Width="120" HorizontalAlignment="Left" AutomationProperties.Name="Check Interval in Hours"
                             ToolTip="The hours between two automatic checks. Enter a whole number from 1 to 720."/>
                    <TextBlock Text="Last Check" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBlock x:Name="txtUpdateLast" FontSize="12" TextWrapping="Wrap"/>
                </StackPanel>
                <StackPanel x:Name="paneAbout" Visibility="Collapsed">
                    <TextBlock Text="About" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                    <TextBlock x:Name="txtAboutVersion" Text="Device Inspector v0.0.0" Style="{StaticResource OptLabel}" FontSize="13" FontWeight="SemiBold"/>
                    <TextBlock Text="View the operating system, client health, discovery data, hardware inventory, installed applications, updates, collections and deployments of one device, from a Configuration Manager site and from the device itself. Export the result as JSON or as an HTML report."
                               FontSize="12" TextWrapping="Wrap" Margin="0,8,0,0"/>
                    <TextBlock x:Name="txtAboutFacts" FontSize="12" TextWrapping="Wrap" Margin="0,12,0,0"/>
                    <WrapPanel Margin="0,12,0,0">
                        <Button x:Name="btnReadme" Content="Read Me" Style="{StaticResource DialogButton}" ToolTip="Open the read me page of the project in the browser."/>
                        <Button x:Name="btnReleases" Content="Releases" Style="{StaticResource DialogButton}" ToolTip="Open the releases of the project in the browser."/>
                        <Button x:Name="btnRepository" Content="Source Code" Style="{StaticResource DialogButton}" ToolTip="Open the project repository in the browser."/>
                        <Button x:Name="btnLibrary" Content="UI Library" Style="{StaticResource DialogButton}" ToolTip="Open the documents of the MahApps.Metro library in the browser."/>
                    </WrapPanel>
                    <TextBlock Text="License" Style="{StaticResource OptLabel}" FontSize="14" FontWeight="Bold" Margin="0,12,0,2"/>
                    <TextBox x:Name="txtLicense" Height="140" FontSize="11" IsReadOnly="True" TextWrapping="Wrap" VerticalScrollBarVisibility="Auto"
                             AutomationProperties.Name="License" ToolTip="The license text of Device Inspector."/>
                </StackPanel>
            </Grid>
        </ScrollViewer>
        <Border Grid.Row="1" Grid.ColumnSpan="3" Padding="16,12,16,12">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                <Button x:Name="btnSkip"   ToolTip="Close the setup and save no site." Content="Skip" Style="{StaticResource DialogButton}" Visibility="Collapsed"/>
                <Button x:Name="btnBack"   ToolTip="Go to the step before this one." Content="Back" Style="{StaticResource DialogButton}" Visibility="Collapsed"/>
                <Button x:Name="btnNext"   ToolTip="Go to the next step." Content="Next" Style="{StaticResource DialogAccentButton}" Visibility="Collapsed"/>
                <Button x:Name="btnFinish" ToolTip="Save the site and close the setup." Content="Finish" Style="{StaticResource DialogAccentButton}" Visibility="Collapsed"/>
                <Button x:Name="btnOk"     ToolTip="Save the settings and close the dialog." Content="OK"     Style="{StaticResource DialogAccentButton}" IsDefault="True"/>
                <Button x:Name="btnCancel" ToolTip="Close the dialog and discard the changes." Content="Cancel" Style="{StaticResource DialogButton}"        IsCancel="True"/>
            </StackPanel>
        </Border>
    </Grid>
</Controls:MetroWindow>
'@
    [xml]$dx = $dlgXaml
    $dlg = [System.Windows.Markup.XamlReader]::Load((New-Object -TypeName 'System.Xml.XmlNodeReader' -ArgumentList $dx))
    $dlg.Owner = $window
    Install-TitleBarDragFallback -Window $dlg
    Set-DialogTheme -Dialog $dlg
    $ui = @{}
    foreach ($node in @($dx.SelectNodes("//*[@*[local-name()='Name']]"))) {
        $name = $node.GetAttribute('Name', 'http://schemas.microsoft.com/winfx/2006/xaml')
        if ($name) { $ui[$name] = $dlg.FindName($name) }
    }
    Initialize-ShellDialog -Dialog $dlg -Ui $ui -Setup:$Setup
    [void]$dlg.ShowDialog()
    Update-StatusBarSummary
}

# Fills the dialog and connects its buttons. The setup uses the same dialog with one step at a time.
function Initialize-ShellDialog {
    param([Parameter(Mandatory)]$Dialog, [Parameter(Mandatory)][hashtable]$Ui, [switch]$Setup)
    $script:Dialog = @{ Window = $Dialog; Ui = $Ui; Step = 0; Next = '' }
    $pack = Get-DeviceInspectorPackSetting
    $site = Resolve-DeviceInspectorSiteSetting -Settings $global:Prefs -Site $script:Site -PackSetting $pack
    $Ui.txtSmsProvider.Text = [string]$site.SiteServer
    $Ui.txtSiteCode.Text = [string]$site.SiteCode
    $Ui.txtSiteSource.Text = [string]$site.Message
    $script:Dialog.ReadOnlySite = [bool]$site.IsReadOnly
    if ($site.IsReadOnly) {
        $Ui.txtSmsProvider.IsReadOnly = $true
        $Ui.txtSiteCode.IsReadOnly = $true
        $Ui.btnClearSite.IsEnabled = $false
    }
    if ($script:Site.Active) {
        # The launcher chooses the site. A tool that is open keeps its site until it restarts.
        $Ui.txtSiteCode.IsReadOnly = $true
        $Ui.txtSiteCode.ToolTip = 'Change the site in the AppPackager Suite launcher, then restart this tool.'
    }
    $Ui.btnCancel.Add_Click({ $script:Dialog.Window.DialogResult = $false; $script:Dialog.Window.Close() })

    if ($Setup) {
        $Dialog.Title = 'Setup'
        $Ui.panelCategories.Visibility = 'Collapsed'
        $Ui.panelConnectionMore.Visibility = 'Collapsed'
        $Ui.btnOk.Visibility = 'Collapsed'
        $Ui.btnOk.IsDefault = $false
        $Ui.btnCancel.Visibility = 'Collapsed'
        $Ui.btnSkip.Visibility = 'Visible'
        $Ui.btnBack.Add_Click({ Set-ShellSetupStep -Step ($script:Dialog.Step - 1) })
        $Ui.btnNext.Add_Click({ Set-ShellSetupStep -Step ($script:Dialog.Step + 1) })
        $Ui.btnSkip.Add_Click({ Complete-ShellSetup -Skip })
        $Ui.btnFinish.Add_Click({ Complete-ShellSetup })
        Set-ShellSetupStep -Step 0
        return
    }

    $Ui.btnCatConnection.Add_Click({ Show-ShellPane -Name 'paneConnection' })
    $Ui.btnCatAppearance.Add_Click({ Show-ShellPane -Name 'paneAppearance' })
    $Ui.btnCatScripts.Add_Click({ Show-ShellPane -Name 'paneScripts' })
    $Ui.btnCatReinstall.Add_Click({ Show-ShellPane -Name 'paneReinstall' })
    $Ui.btnCatUpdates.Add_Click({ Show-ShellPane -Name 'paneUpdates' })
    $Ui.btnCatAbout.Add_Click({ Show-ShellPane -Name 'paneAbout' })
    $Ui.chkUpdateAuto.IsChecked = [bool]$global:Prefs['UpdateCheckEnabled']
    $Ui.txtUpdateInterval.Text = [string]$global:Prefs['UpdateCheckIntervalHours']
    $Ui.txtUpdateLast.Text = Get-ShellUpdateLastText -Prefs $global:Prefs
    $Ui.chkReinstallPki.IsChecked = [bool]$global:Prefs['ReinstallUsePkiCert']
    $Ui.chkReinstallNoCrl.IsChecked = [bool]$global:Prefs['ReinstallNoCrlCheck']
    $Ui.txtReinstallMp.Text = [string]$global:Prefs['ReinstallManagementPoint']
    $Ui.txtReinstallSource.Text = [string]$global:Prefs['ReinstallSource']
    $Ui.txtReinstallSiteCode.Text = [string]$global:Prefs['ReinstallSiteCode']
    $Ui.txtReinstallArgument.Text = [string]$global:Prefs['ReinstallArgument']
    $Ui.btnClearSite.Add_Click({
        $script:Dialog.Ui.txtSmsProvider.Text = ''
        if (-not $script:Site.Active) { $script:Dialog.Ui.txtSiteCode.Text = '' }
    })
    $Ui.chkShowPing.IsChecked = [bool]$global:Prefs['ShowPingButton']
    $Ui.btnRunSetup.Add_Click({ $script:Dialog.Next = 'Setup'; $script:Dialog.Window.DialogResult = $false; $script:Dialog.Window.Close() })
    $Dialog.Add_Closed({ if ($script:Dialog.Next -eq 'Setup') { [void]$window.Dispatcher.BeginInvoke([action] { Show-OptionsDialog -Setup; Update-FooterSite }) } })

    $theme = [string]$global:Prefs['Theme']
    if ($theme -notin 'System', 'Dark', 'Light') { $theme = if ([bool]$global:Prefs['DarkMode']) { 'Dark' } else { 'Light' } }
    $script:Dialog.Theme = $theme
    foreach ($item in $Ui.cboTheme.Items) { if ([string]$item.Content -eq $theme) { $Ui.cboTheme.SelectedItem = $item } }

    $Ui.chkAllowUnsigned.IsChecked = [bool]$global:Prefs['AllowUnsignedScripts']
    $Ui.chkTrustAny.IsChecked = [bool]$global:Prefs['TrustAnyScriptSigner']
    $Ui.txtThumbprint.Text = [string]$global:Prefs['ScriptSignerThumbprint']
    $Ui.cboCertificate.ItemsSource = @(Get-DeviceInspectorSignerCertificate)
    $trust = Get-DeviceInspectorScriptTrust -Settings $global:Prefs
    $Ui.txtTrust.Text = (@($trust.Message, $trust.Problem) | Where-Object { $_ }) -join ' '
    $Ui.cboCertificate.Add_SelectionChanged({ if ($script:Dialog.Ui.cboCertificate.SelectedItem) { $script:Dialog.Ui.txtThumbprint.Text = [string]$script:Dialog.Ui.cboCertificate.SelectedItem.Thumbprint } })
    $Ui.btnClearThumbprint.Add_Click({ $script:Dialog.Ui.cboCertificate.SelectedItem = $null; $script:Dialog.Ui.txtThumbprint.Text = '' })

    $about = Get-DeviceInspectorAbout -ApplicationPath $PSScriptRoot
    $Ui.txtAboutVersion.Text = 'Device Inspector v{0}' -f $script:AppVersion
    $facts = @(
        ('Build date: {0}' -f $about.BuildDate)
        ('License: {0}. {1}' -f $about.LicenseName, $about.Copyright)
        ('Components: {0}' -f ($about.Components -join ', '))
        ('Architecture: {0}' -f $about.Architecture)
        ('PowerShell {0}, {1}, {2}, {3} process' -f $about.Runtime.PowerShell, $about.Runtime.Framework, $about.Runtime.OperatingSystem, $about.Runtime.Process)
        ''
        'Requirements:'
        foreach ($need in @(Get-DeviceInspectorPrerequisite -ApplicationPath $PSScriptRoot)) { '{0}: {1}' -f $need.Name, $(if ($need.Met) { 'Met' } else { 'Not met' }) }
    )
    $Ui.txtAboutFacts.Text = $facts -join [Environment]::NewLine
    $Ui.txtLicense.Text = [string]$about.LicenseText
    $Ui.btnReadme.Add_Click({ Open-ShellProjectPage -Page 'Readme' })
    $Ui.btnReleases.Add_Click({ Open-ShellProjectPage -Page 'Releases' })
    $Ui.btnRepository.Add_Click({ Open-ShellProjectPage -Page 'Repository' })
    $Ui.btnLibrary.Add_Click({ Open-ShellProjectPage -Page 'MahApps' })
    $Ui.btnOk.Add_Click({ Save-ShellOption })
}

function Show-ShellPane {
    param([Parameter(Mandatory)][string]$Name)
    foreach ($pane in 'paneWelcome', 'paneConnection', 'paneReview', 'paneAppearance', 'paneScripts', 'paneReinstall', 'paneUpdates', 'paneAbout') {
        $script:Dialog.Ui[$pane].Visibility = if ($pane -eq $Name) { 'Visible' } else { 'Collapsed' }
    }
}

function Open-ShellProjectPage {
    param([Parameter(Mandatory)][string]$Page)
    try { $null = Open-DeviceInspectorProjectPage -Page $Page }
    catch {
        Write-ErrorLog ('The page could not be opened: {0}' -f $_.Exception.Message)
        Add-LogLine 'The page could not be opened in the browser.'
    }
}

# The message box title differs from the owner title, so the two windows are not confused.
function Show-ShellDialogProblem {
    param([Parameter(Mandatory)][string]$Message)
    [void](Show-ThemedMessage -Owner $script:Dialog.Window -Title 'Device Inspector' -Message $Message -Icon Warn)
}

# Checks every client reinstall box before one setting changes. An empty string means that they are saved.
function Save-ShellReinstallOption {
    $ui = $script:Dialog.Ui
    $text = Test-DeviceInspectorClientSetupText -Text ([string]$ui.txtReinstallArgument.Text).Trim()
    if (-not $text.Valid) { return $text.Message }
    # The commas keep each entry one array of its own.
    $entries = @(
        @('ReinstallUsePkiCert', [bool]$ui.chkReinstallPki.IsChecked, 'Use PKI Certificate'),
        @('ReinstallNoCrlCheck', [bool]$ui.chkReinstallNoCrl.IsChecked, 'Skip the CRL Check'),
        @('ReinstallManagementPoint', ([string]$ui.txtReinstallMp.Text).Trim(), 'Management Point: enter a host name.'),
        @('ReinstallSource', ([string]$ui.txtReinstallSource.Text).Trim(), 'Source Folder: enter a folder path without quotation marks.'),
        @('ReinstallSiteCode', ([string]$ui.txtReinstallSiteCode.Text).Trim(), 'Site Code: enter three letters or digits.'),
        @('ReinstallArgument', ([string]$ui.txtReinstallArgument.Text).Trim(), 'Further switches and properties: the text is not valid.')
    )
    $copy = $global:Prefs.Clone()
    foreach ($entry in $entries) {
        if (-not (Set-DeviceInspectorSetting -Settings $copy -Name $entry[0] -Value $entry[1]).Succeeded) { return $entry[2] }
    }
    foreach ($entry in $entries) { $global:Prefs[$entry[0]] = $copy[$entry[0]] }
    return ''
}

# The text of the last automatic update check, in local time.
function Get-ShellUpdateLastText {
    param([Parameter(Mandatory)][hashtable]$Prefs)
    $text = [string]$Prefs['UpdateLastCheckUtc']
    $when = [datetime]::MinValue
    if (-not $text -or -not [datetime]::TryParse($text, [cultureinfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::RoundtripKind, [ref]$when)) { return 'No check yet.' }
    return $when.ToLocalTime().ToString('yyyy-MM-dd HH:mm', [cultureinfo]::InvariantCulture)
}

# Checks the two update boxes before one setting changes. An empty string means that they are saved.
function Save-ShellUpdateOption {
    $ui = $script:Dialog.Ui
    $copy = $global:Prefs.Clone()
    $interval = Set-DeviceInspectorSetting -Settings $copy -Name 'UpdateCheckIntervalHours' -Value ([string]$ui.txtUpdateInterval.Text).Trim()
    if (-not $interval.Succeeded) { return 'Check Interval in Hours: enter a whole number from 1 to 720.' }
    $null = Set-DeviceInspectorSetting -Settings $copy -Name 'UpdateCheckEnabled' -Value ([bool]$ui.chkUpdateAuto.IsChecked)
    $global:Prefs['UpdateCheckIntervalHours'] = $copy['UpdateCheckIntervalHours']
    $global:Prefs['UpdateCheckEnabled'] = $copy['UpdateCheckEnabled']
    return ''
}

function Save-ShellOption {
    $ui = $script:Dialog.Ui
    $neutralName = 'name'
    $newCode = if ($script:Site.Active) { [string]$global:Prefs.SiteCode } else { [string]$ui.txtSiteCode.Text }
    $check = Test-DeviceInspectorInput -ComputerName $neutralName -SiteServer ([string]$ui.txtSmsProvider.Text) -SiteCode $newCode
    if (-not $check.IsValid) { Show-ShellDialogProblem -Message ($check.Errors -join [Environment]::NewLine); return }
    $reinstall = Save-ShellReinstallOption
    if ($reinstall) { Show-ShellDialogProblem -Message $reinstall; return }
    $update = Save-ShellUpdateOption
    if ($update) { Show-ShellDialogProblem -Message $update; return }
    $thumbprint = Set-DeviceInspectorSetting -Settings $global:Prefs -Name 'ScriptSignerThumbprint' -Value ([string]$ui.txtThumbprint.Text)
    if (-not $thumbprint.Succeeded) { Show-ShellDialogProblem -Message 'The signer thumbprint must be 40 hexadecimal characters.'; return }
    if (-not $script:Dialog.ReadOnlySite) {
        $global:Prefs.SiteCode = $check.SiteCode
        $global:Prefs.SMSProvider = $check.SiteServer
    }
    foreach ($pair in @{ AllowUnsignedScripts = $ui.chkAllowUnsigned; TrustAnyScriptSigner = $ui.chkTrustAny; ShowPingButton = $ui.chkShowPing }.GetEnumerator()) {
        $null = Set-DeviceInspectorSetting -Settings $global:Prefs -Name $pair.Key -Value ([bool]$pair.Value.IsChecked)
    }
    Save-DiPreferences -Prefs $global:Prefs
    $txtSiteServer.Text = [string]$global:Prefs.SMSProvider
    $btnPing.Visibility = if ($global:Prefs['ShowPingButton']) { 'Visible' } else { 'Collapsed' }
    $chosen = [string]$ui.cboTheme.SelectedItem.Content
    if ($chosen -and $chosen -ne $script:Dialog.Theme) { Set-ShellTheme -Theme $chosen }
    $script:Dialog.Window.DialogResult = $true
    $script:Dialog.Window.Close()
}

function Set-ShellSetupStep {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Shows one step of the setup.')]
    param([Parameter(Mandatory)][int]$Step)
    $ui = $script:Dialog.Ui
    $index = [Math]::Max(0, [Math]::Min(2, $Step))
    $script:Dialog.Step = $index
    Show-ShellPane -Name @('paneWelcome', 'paneConnection', 'paneReview')[$index]
    $ui.btnBack.Visibility = if ($index -gt 0) { 'Visible' } else { 'Collapsed' }
    $ui.btnNext.Visibility = if ($index -lt 2) { 'Visible' } else { 'Collapsed' }
    $ui.btnFinish.Visibility = if ($index -eq 2) { 'Visible' } else { 'Collapsed' }
    $ui.btnNext.IsDefault = $index -lt 2
    $ui.btnFinish.IsDefault = $index -eq 2
    if ($index -eq 2) {
        $server = ([string]$ui.txtSmsProvider.Text).Trim()
        $code = ([string]$ui.txtSiteCode.Text).Trim()
        $ui.txtReview.Text = if ($server -or $code) {
            'SMS Provider: {0}{2}Site code: {1}{2}{2}Finish saves the site. The setup does not test a connection to the site.' -f $server, $code, [Environment]::NewLine
        }
        else { 'No site is set. The tool reads the device only until you set a site in Options.' }
    }
}

function Complete-ShellSetup {
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '', Justification='Saves the settings of the setup.')]
    param([switch]$Skip)
    $ui = $script:Dialog.Ui
    # A read-only site is not saved: the pack gives it.
    $keep = [bool]$Skip -or $script:Dialog.ReadOnlySite
    $done = Complete-DeviceInspectorFirstRun -Settings $global:Prefs -SiteServer ([string]$ui.txtSmsProvider.Text) -SiteCode ([string]$ui.txtSiteCode.Text) -Skip:$keep
    if (-not $done.Succeeded) { Set-ShellSetupStep -Step 1; Show-ShellDialogProblem -Message $done.Message; return }
    Save-DiPreferences -Prefs $global:Prefs
    $txtSiteServer.Text = [string]$global:Prefs.SMSProvider
    $script:Dialog.Window.DialogResult = $true
    $script:Dialog.Window.Close()
}
$btnOptions.Add_Click({ Show-OptionsDialog; Update-FooterSite })

# === Events ===
$btnViewHome.Add_Click({ Set-ActiveView -View 'Home' })
[System.ComponentModel.DependencyPropertyDescriptor]::FromProperty([System.Windows.Controls.TextBlock]::TextProperty, [System.Windows.Controls.TextBlock]).AddValueChanged($txtModuleTitle, { Update-ShellPageState })
$btnNavBack.Add_Click({ Show-ShellPreviousPage })
$btnNavMenu.Add_Click({ Switch-ShellSidebar })
foreach ($nav in $script:NavGroups) {
    $nav.Header.Tag = $nav.Name
    $nav.Header.Add_Click({ param($s, $e) Switch-ShellNavigationGroup -Name ([string]$s.Tag) })
    # Right expands and Left collapses the group of the focused header.
    $nav.Header.Add_PreviewKeyDown({
            param($s, $e)
            if ([System.Windows.Input.Keyboard]::Modifiers -ne [System.Windows.Input.ModifierKeys]::None) { return }
            if ($e.Key -eq [System.Windows.Input.Key]::Right) { Switch-ShellNavigationGroup -Name ([string]$s.Tag) -Collapse $false; $e.Handled = $true }
            elseif ($e.Key -eq [System.Windows.Input.Key]::Left) { Switch-ShellNavigationGroup -Name ([string]$s.Tag) -Collapse $true; $e.Handled = $true }
        })
}
Update-ShellNavigation
$btnPinPage.Add_Click({ Set-ShellPin -Name $script:ActiveView -Unpin:(@($global:Prefs['PinnedPages']) -contains $script:ActiveView) })

$txtPageSearch.Add_TextChanged({ Update-ShellSearch })
$txtPageSearch.Add_PreviewKeyDown({
    param($s, $e)
    $count = $lstPageSearch.Items.Count
    if ($e.Key -eq [System.Windows.Input.Key]::Down -and $count -gt 0) { $lstPageSearch.SelectedIndex = [Math]::Min($count - 1, $lstPageSearch.SelectedIndex + 1); $e.Handled = $true }
    elseif ($e.Key -eq [System.Windows.Input.Key]::Up -and $count -gt 0) { $lstPageSearch.SelectedIndex = [Math]::Max(0, $lstPageSearch.SelectedIndex - 1); $e.Handled = $true }
    elseif ($e.Key -eq [System.Windows.Input.Key]::Return) { Open-ShellSearchResult; $e.Handled = $true }
    elseif ($e.Key -eq [System.Windows.Input.Key]::Escape) { $txtPageSearch.Text = ''; $popPageSearch.IsOpen = $false; $e.Handled = $true }
})
$lstPageSearch.Add_PreviewMouseLeftButtonUp({ Open-ShellSearchResult })

$window.Add_PreviewKeyDown({
    param($s, $e)
    $modifiers = [System.Windows.Input.Keyboard]::Modifiers
    $key = if ($e.Key -eq [System.Windows.Input.Key]::System) { $e.SystemKey } else { $e.Key }
    if ($modifiers -eq [System.Windows.Input.ModifierKeys]::Control -and $key -eq [System.Windows.Input.Key]::F) { [void]$txtPageSearch.Focus(); $txtPageSearch.SelectAll(); $e.Handled = $true }
    elseif ($modifiers -eq [System.Windows.Input.ModifierKeys]::Control -and $key -eq [System.Windows.Input.Key]::B) { Switch-ShellSidebar; $e.Handled = $true }
    elseif ($modifiers -eq [System.Windows.Input.ModifierKeys]::Alt -and $key -eq [System.Windows.Input.Key]::Left) { Show-ShellPreviousPage; $e.Handled = $true }
})

$btnConnect.Add_Click({ Connect-ShellDevice })
$btnDisconnect.Add_Click({ Disconnect-ShellDevice })
$btnPing.Add_Click({ Test-ShellPing })
$btnCredential.Add_Click({ Set-ShellCredential })
# The connection controls follow the Inspect button: busy work disables them.
$btnInspect.Add_IsEnabledChanged({
    foreach ($control in $btnConnect, $btnPing, $btnCredential, $cboRecentDevices, $txtPort, $chkUseSsl) { $control.IsEnabled = $btnInspect.IsEnabled }
})
$cboRecentDevices.Add_SelectionChanged({ if ($cboRecentDevices.SelectedItem) { $txtDevice.Text = [string]$cboRecentDevices.SelectedItem } })
$chkUseSsl.Add_Click({ $null = Save-ShellConnectionSetting })
$txtPort.Add_LostKeyboardFocus({ $null = Save-ShellConnectionSetting })
# The switch of the sidebar picks a fixed theme, so System no longer applies.
$toggleTheme.Add_Toggled({
    if (-not $global:Prefs['Theme']) { return }
    $global:Prefs['Theme'] = if ([bool]$toggleTheme.IsOn) { 'Dark' } else { 'Light' }
    Save-DiPreferences -Prefs $global:Prefs
})

$btnNavBack.IsEnabled = $false
$btnDisconnect.IsEnabled = $false
$txtPort.Text = if ([int]$global:Prefs['WinRmPort'] -gt 0) { [string]$global:Prefs['WinRmPort'] } else { '' }
$chkUseSsl.IsChecked = [bool]$global:Prefs['WinRmUseSsl']
$null = Set-DeviceInspectorConnectionOption -Port ([int]$global:Prefs['WinRmPort']) -UseSsl:([bool]$global:Prefs['WinRmUseSsl'])
$btnPing.Visibility = if ($global:Prefs['ShowPingButton']) { 'Visible' } else { 'Collapsed' }
Update-ShellRecentList

# The start steps run when every Loaded handler has run, so the restore of the window state cannot undo them.
function Invoke-ShellStart {
    try {
        Set-ActiveView -View 'Home'
        Update-ShellPageState
        $script:PageHistory.Clear()
        $btnNavBack.IsEnabled = $false
        if ($script:SettingProblem) {
            Add-LogLine $script:SettingProblem
            [void](Show-ThemedMessage -Owner $window -Title 'Settings' -Message $script:SettingProblem -Icon Warn)
        }
        foreach ($problem in @($__start.Problems)) { Add-LogLine $problem }
        if (@($__start.Problems).Count -gt 0) { [void](Show-ThemedMessage -Owner $window -Title 'Start' -Message (@($__start.Problems) -join [Environment]::NewLine) -Icon Warn) }
        $pack = Get-DeviceInspectorPackSetting
        $site = Resolve-DeviceInspectorSiteSetting -Settings $global:Prefs -Site $script:Site -PackSetting $pack
        if ($site.Source -eq 'Pack') {
            $global:Prefs.SMSProvider = $site.SiteServer
            $global:Prefs.SiteCode = $site.SiteCode
            $txtSiteServer.Text = $site.SiteServer
        }
        if ((Get-DeviceInspectorFirstRunState -Settings $global:Prefs -Site $script:Site -PackSetting $pack).Required) {
            Show-OptionsDialog -Setup
            Update-FooterSite
        }
        if ($__start.ComputerName) {
            $txtDevice.Text = $__start.ComputerName
            Connect-ShellDevice
        }
    }
    catch { Write-ErrorLog ('The start steps of the window failed: {0}' -f $_.Exception.Message) }
}
$window.Add_Loaded({ [void]$window.Dispatcher.BeginInvoke([action] { Invoke-ShellStart }, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle) })
