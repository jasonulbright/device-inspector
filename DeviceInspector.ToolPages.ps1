#Requires -Version 5.1
# The window pages of remote access, applications of a user, execution history, software updates, service windows,
# status messages and WMI, and the Group Policy result. start-deviceinspector.ps1 dot-sources this file after
# DeviceInspector.Pages.ps1 and uses its page functions. Each read runs in the background. Every change goes through
# Invoke-DeviceAction: Enable Actions, the confirmation, the dry run, the action log and one running action for each
# device. An action takes the items from the selected rows of the list that was read for the device on screen.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification='WPF event handler scriptblocks bind positional sender and args.')]
param()

$btnRemoteRead    = $window.FindName('btnRemoteRead')
$btnWinRmOn       = $window.FindName('btnWinRmOn')
$btnWinRmRestore  = $window.FindName('btnWinRmRestore')
$btnRemoteControl = $window.FindName('btnRemoteControl')
$btnRemoteConsole = $window.FindName('btnRemoteConsole')
$txtRemoteSummary = $window.FindName('txtRemoteSummary')
$gridRemote       = $window.FindName('gridRemote')

$btnUserAppsRefresh  = $window.FindName('btnUserAppsRefresh')
$btnUserAppsApprove  = $window.FindName('btnUserAppsApprove')
$cboUserAppUser      = $window.FindName('cboUserAppUser')
$txtUserAppsSummary  = $window.FindName('txtUserAppsSummary')
$gridUserApps        = $window.FindName('gridUserApps')
$txtUserAppsDetail   = $window.FindName('txtUserAppsDetail')

$btnHistoryList     = $window.FindName('btnHistoryList')
$cboHistoryShow     = $window.FindName('cboHistoryShow')
$txtHistoryFilter   = $window.FindName('txtHistoryFilter')
$btnHistoryUsers    = $window.FindName('btnHistoryUsers')
$btnHistoryDelete   = $window.FindName('btnHistoryDelete')
$btnHistoryRestore  = $window.FindName('btnHistoryRestore')
$txtHistorySummary  = $window.FindName('txtHistorySummary')
$gridHistory        = $window.FindName('gridHistory')
$gridHistoryBackups = $window.FindName('gridHistoryBackups')
$txtHistoryDetail   = $window.FindName('txtHistoryDetail')

$btnClientUpdatesList     = $window.FindName('btnClientUpdatesList')
$cboClientUpdatesShow     = $window.FindName('cboClientUpdatesShow')
$txtClientUpdatesFilter   = $window.FindName('txtClientUpdatesFilter')
$chkRequiredOnly          = $window.FindName('chkRequiredOnly')
$chkMissingOnly           = $window.FindName('chkMissingOnly')
$chkHideDuplicates        = $window.FindName('chkHideDuplicates')
$btnUpdateSelected        = $window.FindName('btnUpdateSelected')
$btnUpdateRequired        = $window.FindName('btnUpdateRequired')
$btnUpdateMandatory       = $window.FindName('btnUpdateMandatory')
$txtClientUpdatesSummary  = $window.FindName('txtClientUpdatesSummary')
$gridClientUpdates        = $window.FindName('gridClientUpdates')
$gridUpdateStatus         = $window.FindName('gridUpdateStatus')
$txtClientUpdatesDetail   = $window.FindName('txtClientUpdatesDetail')

$btnWindowsList       = $window.FindName('btnWindowsList')
$cboWindowsShow       = $window.FindName('cboWindowsShow')
$cboCalendarDays      = $window.FindName('cboCalendarDays')
$chkHideBusinessHours = $window.FindName('chkHideBusinessHours')
$btnWindowsDelete     = $window.FindName('btnWindowsDelete')
$btnWindowsRestore    = $window.FindName('btnWindowsRestore')
$txtWindowStart       = $window.FindName('txtWindowStart')
$txtWindowMinutes     = $window.FindName('txtWindowMinutes')
$cboWindowType        = $window.FindName('cboWindowType')
$btnWindowCreate      = $window.FindName('btnWindowCreate')
$txtWindowsSummary    = $window.FindName('txtWindowsSummary')
$gridWindows          = $window.FindName('gridWindows')
$gridWindowCalendar   = $window.FindName('gridWindowCalendar')
$gridWindowBackups    = $window.FindName('gridWindowBackups')

$btnMessagesList     = $window.FindName('btnMessagesList')
$cboMessageHours     = $window.FindName('cboMessageHours')
$cboMessageSeverity  = $window.FindName('cboMessageSeverity')
$txtMessageComponent = $window.FindName('txtMessageComponent')
$chkExactMachine     = $window.FindName('chkExactMachine')
$btnMessageText      = $window.FindName('btnMessageText')
$txtMessagesSummary  = $window.FindName('txtMessagesSummary')
$gridMessages        = $window.FindName('gridMessages')
$txtMessageDetail    = $window.FindName('txtMessageDetail')

$cboWmiNamespace    = $window.FindName('cboWmiNamespace')
$btnWmiClasses      = $window.FindName('btnWmiClasses')
$txtWmiClassFilter  = $window.FindName('txtWmiClassFilter')
$cboWmiMaximum      = $window.FindName('cboWmiMaximum')
$btnWmiInstances    = $window.FindName('btnWmiInstances')
$cboWmiQuery        = $window.FindName('cboWmiQuery')
$btnWmiQuery        = $window.FindName('btnWmiQuery')
$txtWmiSummary      = $window.FindName('txtWmiSummary')
$gridWmiClasses     = $window.FindName('gridWmiClasses')
$gridWmiInstances   = $window.FindName('gridWmiInstances')
$gridWmiProperties  = $window.FindName('gridWmiProperties')
$txtWmiText         = $window.FindName('txtWmiText')

$btnGpResult = $window.FindName('btnGpResult')

# === Shared ===
function Add-PageRowText {
    param([Parameter(Mandatory)]$Row, [Parameter(Mandatory)][string]$Name, [AllowNull()][AllowEmptyString()][string]$Value)
    $Row | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

# A count with its noun. With These, the words that name the rows of a confirmation.
function Format-PageCount {
    param([Parameter(Mandatory)][int]$Count, [Parameter(Mandatory)][string]$One, [Parameter(Mandatory)][string]$Many, [switch]$These)
    if ($These) {
        if ($Count -eq 1) { return ('this {0}' -f $One) }
        return ('these {0} {1}' -f $Count, $Many)
    }
    return ('{0} {1}' -f $Count, $(if ($Count -eq 1) { $One } else { $Many }))
}

function Get-PageChoice {
    param([Parameter(Mandatory)]$Combo)
    return [string]$Combo.SelectedItem.Tag
}

function Set-PageVisible {
    param([Parameter(Mandatory)]$Control, [bool]$Visible)
    $Control.Visibility = $(if ($Visible) { 'Visible' } else { 'Collapsed' })
}

function Get-PageSummaryHint {
    param([Parameter(Mandatory)][string]$Button)
    if (Get-ActionTargetName) { return ('Select {0} to read from {1}.' -f $Button, (Get-ActionTargetName)) }
    return ('Inspect a device, then select {0}.' -f $Button)
}

function Register-PageRowSelect {
    param([Parameter(Mandatory)]$Grid)
    $Grid.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $s -MouseArgs $e } catch { $null = $_ } })
}

# Returns the context menu items of a grid by name.
function Get-PageMenuTable {
    param([Parameter(Mandatory)]$Grid, [Parameter(Mandatory)][string[]]$Name)
    $table = @{}
    foreach ($n in $Name) { $table[$n] = Get-PageMenuItem -Items $Grid.ContextMenu.Items -Name $n }
    return $table
}

function Set-PageCopyGate {
    param([Parameter(Mandatory)]$Item, [object[]]$Rows)
    Set-PageMenuGate -Item $Item -Why $(if (@($Rows | Where-Object { $_ }).Count -eq 0) { 'Select a row.' } else { '' }) -Tip 'Copy the selected rows as JSON text.'
}

# === Remote access ===
function Show-RemoteList {
    $data = Get-PageData -Key 'Remote'
    if (-not $data) { $gridRemote.ItemsSource = @(); $txtRemoteSummary.Text = Get-PageSummaryHint -Button 'Read State'; return }
    $gridRemote.ItemsSource = @(ConvertTo-DeviceInspectorRemoteRow -WinRm $data.WinRm -Control $data.Control -LastLaunch $data.Launch)
    $answers = $(if ($data.WinRm.Answers) { 'WinRM answers this computer.' } else { 'WinRM does not answer this computer.' })
    $control = $(if ($data.Control.CanLaunch) { 'Remote Control can start.' } else { 'Remote Control cannot start: {0}' -f $data.Control.BlockReason })
    $txtRemoteSummary.Text = ('{0}: {1} {2}' -f $data.WinRm.ComputerName, $answers, $control)
}

function Clear-RemoteView {
    param([string]$Message = '')
    $script:PageData.Remove('Remote')
    Show-RemoteList
    if ($Message) { $txtRemoteSummary.Text = $Message }
}

function Invoke-RemoteRead {
    $calls = @{
        WinRm   = @{ Function = 'Get-DeviceInspectorWinRmState'; Parameters = @{} }
        Control = @{ Function = 'Get-DeviceInspectorRemoteControlStatus'; Parameters = @{} }
        Launch  = @{ Function = 'Get-DeviceInspectorRemoteControlLastLaunch'; Parameters = @{ Path = [string]$script:ActionLogPath } }
    }
    Start-PageRead -Label 'Remote access' -Title 'Reading the remote access state' -Calls $calls -OnResult {
        param($r)
        foreach ($line in @(@($r.WinRm.Detail) + @($r.Control.Detail) | Where-Object { $_ })) { Write-ErrorLog ('Remote access: {0}' -f $line) }
        Set-PageData -Key 'Remote' -Data @{ WinRm = $r.WinRm; Control = $r.Control; Launch = $r.Launch }
        Show-RemoteList
        Add-LogLine ('Remote access: {0}' -f $txtRemoteSummary.Text)
    } -OnFail { Clear-RemoteView -Message 'The remote access state was not read. The log file has the reason.' }
}

$script:RemoteAfterRun = { param($r, $ctx) if (Test-PageShown -View 'Remote Access') { Invoke-RemoteRead } }

function Invoke-WinRmAction {
    param([Parameter(Mandatory)][ValidateSet('Enable', 'Restore')][string]$Operation)
    $data = Get-PageData -Key 'Remote'
    if (-not $data -or -not $data.WinRm.Succeeded -or -not $data.WinRm.DeviceId) { Add-LogLine 'WinRM: read the state of the inspected device first.'; return }
    $nl = [Environment]::NewLine
    if ($Operation -eq 'Enable') {
        $name = 'Turn on WinRM'
        $function = 'Enable-DeviceInspectorWinRm'
        $message = 'The tool connects over DCOM, records the present WinRM state on the device and turns on WinRM with Enable-PSRemoting. This opens a remote management connection and firewall rules on the device. If WinRM does not turn on, the device puts the recorded state back.'
    } else {
        $name = 'Restore earlier WinRM state'
        $function = 'Restore-DeviceInspectorWinRm'
        $message = 'The tool connects over DCOM and puts the recorded WinRM state back.' + $nl + $nl + 'This ends all remote PowerShell sessions on the device.'
    }
    # The device ID of the state that was read ties the run to that device.
    Invoke-DeviceAction -NoWinRm -Name $name -Function $function -Parameters @{ ExpectedDeviceId = [string]$data.WinRm.DeviceId } `
        -Message $message -Detail @('Device ID: {0}' -f $data.WinRm.DeviceId) -Context @{ AlwaysRefresh = $true } -AfterRun $script:RemoteAfterRun
}

function Invoke-RemoteControlStart {
    $parameters = @{}
    if ($script:Inspection -and [string]$script:Inspection.SiteServer -match '^[A-Za-z0-9][A-Za-z0-9_.-]{0,254}$') { $parameters['SiteServer'] = [string]$script:Inspection.SiteServer }
    Invoke-DeviceAction -NoWinRm -Name 'Start Remote Control' -Function 'Start-DeviceInspectorRemoteControl' -Parameters $parameters `
        -Message 'The tool starts the Remote Control viewer on this computer for the device. The client settings of the device decide whether the signed-in user must approve the session.' `
        -Context @{ AlwaysRefresh = $true } -AfterRun $script:RemoteAfterRun
}

function Invoke-RemoteConsoleOpen {
    $target = if ($script:Inspection) { [string]$script:Inspection.ComputerName } else { '' }
    $account = Get-DeviceInspectorActionAccount -Function 'Open-DeviceInspectorRemoteConsole' -ComputerName $target
    Invoke-DeviceAction -NoWinRm -Name 'Open PowerShell console' -Function 'Open-DeviceInspectorRemoteConsole' `
        -Message ('The tool opens a PowerShell window on this computer with a remote session to the device, with the account {0}. Commands in that window can change the device.' -f $account)
}

$btnRemoteRead.Add_Click({ Invoke-RemoteRead })
$btnWinRmOn.Add_Click({ Invoke-WinRmAction -Operation Enable })
$btnWinRmRestore.Add_Click({ Invoke-WinRmAction -Operation Restore })
$btnRemoteControl.Add_Click({ Invoke-RemoteControlStart })
$btnRemoteConsole.Add_Click({ Invoke-RemoteConsoleOpen })
Register-PageCopyMenu -Grid $gridRemote -ItemName 'menuRemoteCopy' -Label 'Remote access'

# === Applications of a user ===
function Show-UserAppList {
    $data = Get-PageData -Key 'UserApps'
    $txtUserAppsDetail.Text = ''
    if (-not $data) { $gridUserApps.ItemsSource = @(); $txtUserAppsSummary.Text = Get-PageSummaryHint -Button 'List Applications'; return }
    $gridUserApps.ItemsSource = @($data.Items)
    $txtUserAppsSummary.Text = ('{0} of {1} on {2}, read {3}.{4}' -f (Format-PageCount -Count @($data.Items).Count -One 'application' -Many 'applications'), $data.UserName, $data.ComputerName, $data.ReadAt, $data.Note)
}

function Clear-UserAppView {
    param([string]$Message = '', [switch]$KeepUser)
    $script:PageData.Remove('UserApps')
    if (-not $KeepUser) { $cboUserAppUser.Items.Clear() }
    Show-UserAppList
    if ($Message) { $txtUserAppsSummary.Text = $Message }
}

function Invoke-UserAppList {
    $parameters = @{}
    if ($cboUserAppUser.SelectedItem) { $parameters['UserName'] = [string]$cboUserAppUser.SelectedItem }
    $calls = @{
        Users = @{ Function = 'Get-DeviceInspectorSignedInUser'; Parameters = @{} }
        List  = @{ Function = 'Get-DeviceInspectorUserApplication'; Parameters = $parameters }
    }
    Start-PageRead -Label 'User applications' -Title 'Listing the applications of the user' -Calls $calls -OnResult {
        param($r)
        $list = $r.List
        $users = @($r.Users | ForEach-Object { [string]$_.UserName } | Where-Object { $_ } | Sort-Object -Unique)
        $cboUserAppUser.Items.Clear()
        foreach ($user in $users) { [void]$cboUserAppUser.Items.Add($user) }
        if ($list.UserName) { $cboUserAppUser.SelectedItem = [string]$list.UserName }
        $note = Write-PageProblem -Label 'User applications' -Result $list
        if (@($list.Problems | Where-Object { $_ }).Count -gt 0 -and @($list.Items).Count -eq 0) {
            Clear-UserAppView -KeepUser -Message ((@($list.Problems) -join ' ') + $(if ($users.Count -gt 1) { ' Select a user, then select List Applications.' } else { '' }))
            return
        }
        foreach ($row in @($list.Items)) {
            Add-PageRowText -Row $row -Name 'PendingText' -Value (@($row.InProgressActions) -join ', ')
            Add-PageRowText -Row $row -Name 'ProgressText' -Value $(if ($row.PercentComplete) { '{0} %' -f $row.PercentComplete } else { '' })
        }
        Set-PageData -Key 'UserApps' -Data @{ ComputerName = $list.ComputerName; UserName = [string]$list.UserName; ReadAt = $list.ReadAt; Items = @($list.Items); Note = $note }
        Show-UserAppList
        Add-LogLine ('User applications: {0} of {1}.' -f (Format-PageCount -Count @($list.Items).Count -One 'application' -Many 'applications'), $list.UserName)
    } -OnFail { Clear-UserAppView -Message 'The applications were not listed. Check that the device is on, that WinRM is on and that a user is signed in. The log file has the reason.' }
}

# The reason why the client does not take this operation for this application now, or an empty string.
function Get-UserAppBlock {
    param($Row, [Parameter(Mandatory)][string]$Operation)
    if ($Operation -eq 'Cancel') {
        if (@($Row.InProgressActions | Where-Object { $_ }).Count -eq 0) { return ('{0} has no pending job.' -f $Row.Name) }
        return ''
    }
    if (@($Row.AllowedActions) -notcontains $Operation) { return ('The client does not allow {0} for {1} now.' -f $Operation, $Row.Name) }
    return ''
}

function Invoke-UserAppAction {
    param([Parameter(Mandatory)][ValidateSet('Install', 'Uninstall', 'Repair', 'Cancel')][string]$Operation)
    $data = Get-PageData -Key 'UserApps'
    $rows = @($gridUserApps.SelectedItems)
    if ($rows.Count -eq 0 -or -not $data) { Add-LogLine 'User applications: select a row of the inspected device.'; return }
    if ($rows.Count -gt 10) { Add-LogLine 'User applications: select 10 rows or fewer.'; return }
    foreach ($row in $rows) {
        $why = Get-UserAppBlock -Row $row -Operation $Operation
        if ($why) { Add-LogLine ('User applications: {0}' -f $why); return }
    }
    $verb = @{ Install = 'installs'; Uninstall = 'uninstalls'; Repair = 'repairs'; Cancel = 'cancels the pending job of' }[$Operation]
    $nl = [Environment]::NewLine
    $list = @($rows | ForEach-Object { '{0} {1}' -f $_.Name, $_.SoftwareVersion }) -join $nl
    Invoke-DeviceAction -Name ('{0} user applications' -f $Operation) -Function 'Invoke-DeviceInspectorUserApplicationAction' `
        -Parameters @{ Operation = $Operation; ApplicationId = [string[]]@($rows | ForEach-Object { [string]$_.Id }); UserName = [string]$data.UserName } `
        -Message ('The client {0} {1} for the user {2}.{3}{3}{4}' -f $verb, (Format-PageCount -These -Count $rows.Count -One 'application' -Many 'applications'), $data.UserName, $nl, $list) `
        -Detail @('User: {0}. Applications: {1}.' -f $data.UserName, (@($rows | ForEach-Object { [string]$_.Name }) -join ', ')) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'User Applications') { Invoke-UserAppList } }
}

# The client does not list an application before its approval, so the user picks it from the site.
$script:ApproveUser = ''
function Invoke-UserAppApprove {
    $gate = Get-ActionBlockText -Kind Site
    if ($gate) { Add-LogLine ('Approve application request: {0}' -f $gate); return }
    $data = Get-PageData -Key 'UserApps'
    if (-not $data -or -not $data.UserName) { Add-LogLine 'Approve application request: list the applications of the user first.'; return }
    $script:ApproveUser = [string]$data.UserName
    $parameters = @{
        SiteServer = [string]$script:Inspection.SiteServer; SiteCode = [string]$script:Inspection.SiteCode; UserName = $script:ApproveUser
        ExcludeModelName = [string[]]@($data.Items | ForEach-Object { [string]$_.Id })
    }
    Start-PageRead -Label 'User applications' -Title 'Reading the applications of the site' -Calls @{ Site = @{ Function = 'Get-DeviceInspectorUserApplicationCandidate'; Parameters = $parameters; NoComputer = $true } } -OnResult {
        param($r)
        $null = Write-PageProblem -Label 'User applications' -Result $r.Site
        $current = Get-PageData -Key 'UserApps'
        if (-not $current -or $current.UserName -ne $script:ApproveUser) { return }
        $byLabel = [ordered]@{}
        foreach ($item in @($r.Site.Items | Where-Object { $_ })) {
            $label = ('{0} {1}' -f $item.Name, $item.SoftwareVersion).Trim()
            if ($byLabel.Contains($label)) { $label = '{0} ({1})' -f $label, $item.ModelName }
            $byLabel[$label] = $item
        }
        if ($byLabel.Count -eq 0) {
            $unread = [bool]@($r.Site.Problems | Where-Object { $_ }).Count
            Add-LogLine $(if ($unread) { 'Approve application request: the applications of the site were not read. The log file has the reason.' } else { 'Approve application request: the site offers the user no application that the client does not list.' })
            return
        }
        $answer = Show-ValueDialog -Title 'Approve Request' -Prompt ('Application to approve for {0}. The site offers each one to this user, and the client does not list it.' -f $script:ApproveUser) -Value '' `
            -Choices @($byLabel.Keys) -ChoiceTip 'The application to approve.' -OkTip 'Show the confirmation of the approval.' -NoValue
        if (-not $answer) { return }
        $pick = $byLabel[[string]$answer.Choice]
        if (-not $pick) { return }
        Invoke-UserAppRequest -Operation Approve -ModelName ([string]$pick.ModelName) -Application ([string]$answer.Choice) -UserName $script:ApproveUser
    } -OnFail { Add-LogLine 'Approve application request: the applications of the site were not read.' }
}

function Invoke-UserAppRequest {
    param(
        [Parameter(Mandatory)][ValidateSet('Approve', 'Deny')][string]$Operation,
        [Parameter(Mandatory)][string]$ModelName,
        [Parameter(Mandatory)][string]$Application,
        [Parameter(Mandatory)][string]$UserName
    )
    $message = $(if ($Operation -eq 'Approve') { 'The site gets an approved application request for the user. The client installs the application after its next user policy.' } else { 'The site removes the approval of the application request of the user.' })
    Invoke-DeviceAction -SiteAction -Name ('{0} application request' -f $Operation) -Function 'Invoke-DeviceInspectorUserApplicationRequest' `
        -Parameters @{ ModelName = $ModelName; UserName = $UserName; Operation = $Operation } `
        -Message ('{0}{1}{1}{2}{1}User: {3}' -f $message, [Environment]::NewLine, $Application, $UserName) `
        -Detail @('User: {0}. Application: {1}.' -f $UserName, $Application) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'User Applications') { Invoke-UserAppList } }
}

function Invoke-UserAppDeny {
    $data = Get-PageData -Key 'UserApps'
    $rows = @($gridUserApps.SelectedItems)
    if ($rows.Count -ne 1 -or -not $data) { Add-LogLine 'User applications: select one row of the inspected device.'; return }
    Invoke-UserAppRequest -Operation Deny -ModelName ([string]$rows[0].Id) -Application (('{0} {1}' -f $rows[0].Name, $rows[0].SoftwareVersion).Trim()) -UserName ([string]$data.UserName)
}

$btnUserAppsRefresh.Add_Click({ Invoke-UserAppList })
$btnUserAppsApprove.Add_Click({ Invoke-UserAppApprove })
# The list belongs to one user. The choice of another user clears it.
$cboUserAppUser.Add_SelectionChanged({
    $data = Get-PageData -Key 'UserApps'
    if ($data -and $cboUserAppUser.SelectedItem -and [string]$cboUserAppUser.SelectedItem -ne $data.UserName) { Clear-UserAppView -KeepUser -Message 'Select List Applications to read the applications of this user.' }
})
$gridUserApps.Add_SelectionChanged({
    $row = $gridUserApps.SelectedItem
    $txtUserAppsDetail.Text = $(if ($row) { ConvertTo-DeviceInspectorFieldText -Row $row -Field ([ordered]@{ Application = 'Name'; Publisher = 'Publisher'; Version = 'SoftwareVersion'; 'Install State' = 'InstallState'; 'Allowed Actions' = 'AllowedActions'; 'Pending Job' = 'InProgressActions'; Error = 'ErrorText'; 'Application ID' = 'Id'; Revision = 'Revision' }) } else { '' })
})
Register-PageRowSelect -Grid $gridUserApps
$menuUserItems = Get-PageMenuTable -Grid $gridUserApps -Name 'menuUserInstall', 'menuUserUninstall', 'menuUserRepair', 'menuUserCancel', 'menuUserDeny', 'menuUserCopy'
$gridUserApps.ContextMenu.Add_Opened({
    $rows = @($gridUserApps.SelectedItems)
    $gate = Get-PageGate -Rows $rows
    if (-not $gate -and $rows.Count -gt 10) { $gate = 'Select 10 rows or fewer.' }
    foreach ($operation in 'Install', 'Uninstall', 'Repair', 'Cancel') {
        $why = $gate
        if (-not $why) { $why = [string](@($rows | ForEach-Object { Get-UserAppBlock -Row $_ -Operation $operation } | Where-Object { $_ }) | Select-Object -First 1) }
        $tip = @{ Install = 'Install the selected applications as the user.'; Uninstall = 'Uninstall the selected applications as the user.'; Repair = 'Repair the selected applications as the user.'; Cancel = 'Cancel the pending job of the selected applications.' }[$operation]
        Set-PageMenuGate -Item $menuUserItems['menuUser' + $operation] -Why $why -Tip $tip
    }
    $site = Get-ActionBlockText -Kind Site
    if (-not $site -and $rows.Count -ne 1) { $site = 'Select one row.' }
    Set-PageMenuGate -Item $menuUserItems.menuUserDeny -Why $site -Tip 'Remove the approval of the selected application on the site.'
    Set-PageCopyGate -Item $menuUserItems.menuUserCopy -Rows $rows
})
$menuUserItems.menuUserInstall.Add_Click({ Invoke-UserAppAction -Operation Install })
$menuUserItems.menuUserUninstall.Add_Click({ Invoke-UserAppAction -Operation Uninstall })
$menuUserItems.menuUserRepair.Add_Click({ Invoke-UserAppAction -Operation Repair })
$menuUserItems.menuUserCancel.Add_Click({ Invoke-UserAppAction -Operation Cancel })
$menuUserItems.menuUserDeny.Add_Click({ Invoke-UserAppDeny })
$menuUserItems.menuUserCopy.Add_Click({ Copy-PageText -Label 'User applications' -Text (ConvertTo-PageJson -Rows @($gridUserApps.SelectedItems)) })

# === Execution history ===
function Show-HistoryList {
    $kind = Get-PageChoice -Combo $cboHistoryShow
    $history = $kind -eq 'History'
    Set-PageVisible -Control $gridHistory -Visible $history
    Set-PageVisible -Control $gridHistoryBackups -Visible (-not $history)
    foreach ($control in $txtHistoryFilter, $btnHistoryUsers, $btnHistoryDelete) { Set-PageVisible -Control $control -Visible $history }
    Set-PageVisible -Control $btnHistoryRestore -Visible (-not $history)
    $txtHistoryDetail.Text = ''
    $data = Get-PageData -Key $kind
    if (-not $data) {
        $(if ($history) { $gridHistory } else { $gridHistoryBackups }).ItemsSource = @()
        $txtHistorySummary.Text = Get-PageSummaryHint -Button 'List History'
        return
    }
    if (-not $history) {
        $gridHistoryBackups.ItemsSource = @($data.Items)
        $txtHistorySummary.Text = ('{0} on {1}.{2}' -f (Format-PageCount -Count @($data.Items).Count -One 'saved copy' -Many 'saved copies'), (Get-ActionTargetName), $data.Note)
        return
    }
    $users = Get-PageData -Key 'HistoryUsers'
    foreach ($row in @($data.Items)) {
        $name = $(if ($users -and $users.ContainsKey([string]$row.User)) { $users[[string]$row.User] } else { [string]$row.User })
        Add-PageRowText -Row $row -Name 'UserText' -Value $name
    }
    $rows = @()
    if (@($data.Items).Count -gt 0) { $rows = @(Select-DeviceInspectorExecutionHistory -Item @($data.Items) -Filter ([string]$txtHistoryFilter.Text)) }
    $gridHistory.ItemsSource = $rows
    $txtHistorySummary.Text = ('{0} of {1} of {2}.{3}' -f $rows.Count, (Format-PageCount -Count @($data.Items).Count -One 'history entry' -Many 'history entries'), (Get-ActionTargetName), $data.Note)
}

function Clear-HistoryView {
    param([string]$Message = '')
    foreach ($key in 'History', 'Backups', 'HistoryUsers') { $script:PageData.Remove($key) }
    $gridHistory.ItemsSource = @()
    $gridHistoryBackups.ItemsSource = @()
    Show-HistoryList
    if ($Message) { $txtHistorySummary.Text = $Message }
}

$script:HistoryReadKind = 'History'
function Invoke-HistoryList {
    $script:HistoryReadKind = Get-PageChoice -Combo $cboHistoryShow
    $function = $(if ($script:HistoryReadKind -eq 'History') { 'Get-DeviceInspectorExecutionHistory' } else { 'Get-DeviceInspectorExecutionHistoryBackup' })
    Start-PageRead -Label 'Execution history' -Title 'Reading the execution history' -Calls @{ List = @{ Function = $function; Parameters = @{} } } -OnResult {
        param($r)
        $list = $r.List
        $note = Write-PageProblem -Label 'Execution history' -Result $list
        $rows = @($list.Items | Where-Object { $_ })
        if ($script:HistoryReadKind -eq 'Backups') { foreach ($row in $rows) { Add-PageRowText -Row $row -Name 'CompleteText' -Value $(if ($row.Complete) { 'Yes' } else { 'No' }) } }
        Set-PageData -Key $script:HistoryReadKind -Data @{ Items = $rows; Note = $note }
        Show-HistoryList
        Add-LogLine ('Execution history: {0}.' -f (Format-PageCount -Count $rows.Count -One 'row' -Many 'rows'))
    } -OnFail { Clear-HistoryView -Message 'The execution history was not read. Check that the device is on, that WinRM is on and that the client is installed. The log file has the reason.' }
}

function Invoke-HistoryUserResolve {
    $data = Get-PageData -Key 'History'
    if (-not $data) { Add-LogLine 'Execution history: list the history of the inspected device first.'; return }
    $sids = [string[]]@($data.Items | ForEach-Object { [string]$_.User } | Where-Object { $_ -match '^S-1-' } | Sort-Object -Unique)
    if ($sids.Count -eq 0) { Add-LogLine 'Execution history: no entry has a user.'; return }
    Start-PageRead -Label 'Execution history' -Title 'Reading user names' -Calls @{ Names = @{ Function = 'Resolve-DeviceInspectorExecutionHistoryUser'; Parameters = @{ Sid = $sids } } } -OnResult {
        param($r)
        $null = Write-PageProblem -Label 'Execution history' -Result $r.Names
        $table = @{}
        foreach ($item in @($r.Names.Items | Where-Object { $_ -and $_.Name })) { $table[[string]$item.Sid] = [string]$item.Name }
        Set-PageData -Key 'HistoryUsers' -Data $table
        Show-HistoryList
    } -OnFail { Add-LogLine 'Execution history: the user names were not read.' }
}

function Invoke-HistoryDelete {
    $rows = @($gridHistory.SelectedItems)
    if ($rows.Count -eq 0 -or -not (Get-PageData -Key 'History')) { Add-LogLine 'Execution history: select a row of the inspected device.'; return }
    if ($rows.Count -gt 200) { Add-LogLine 'Execution history: select 200 rows or fewer.'; return }
    $blocked = @($rows | Where-Object { $_.DeleteBlockedReason }) | Select-Object -First 1
    if ($blocked) { Add-LogLine ('Execution history: {0} {1}: {2}' -f $blocked.PackageId, $blocked.ProgramId, $blocked.DeleteBlockedReason); return }
    $nl = [Environment]::NewLine
    $lines = @($rows | ForEach-Object { '{0}, {1}, {2}, started {3}' -f $_.UserText, $_.PackageId, $_.ProgramId, $_.Started }) -join $nl
    # The four values name one entry. The device compares them again before it deletes.
    $entry = [object[]]@($rows | ForEach-Object { [pscustomobject]@{ Context = [string]$_.Context; PackageId = [string]$_.PackageId; EntryName = [string]$_.EntryName; StartedRaw = [string]$_.StartedRaw } })
    Invoke-DeviceAction -Name 'Delete execution history' -Function 'Remove-DeviceInspectorExecutionHistory' -Parameters @{ Entry = $entry } `
        -Message ('The device saves a copy of {0} and deletes {1}. Without an entry the client can run the program again.{2}{2}{3}' -f (Format-PageCount -These -Count $rows.Count -One 'entry' -Many 'entries'), $(if ($rows.Count -eq 1) { 'it' } else { 'them' }), $nl, $lines) `
        -Detail @('Entries: {0}.' -f (@($rows | ForEach-Object { '{0} {1}' -f $_.PackageId, $_.ProgramId }) -join ', ')) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Execution History') { Invoke-HistoryList } }
}

function Invoke-HistoryRestore {
    $rows = @($gridHistoryBackups.SelectedItems)
    if ($rows.Count -eq 0 -or -not (Get-PageData -Key 'Backups')) { Add-LogLine 'Execution history: select a saved copy of the inspected device.'; return }
    if ($rows.Count -gt 200) { Add-LogLine 'Execution history: select 200 rows or fewer.'; return }
    if (@($rows | Where-Object { -not $_.Complete }).Count -gt 0) { Add-LogLine 'Execution history: a selected copy is not complete.'; return }
    $nl = [Environment]::NewLine
    $lines = @($rows | ForEach-Object { '{0}, {1}, saved {2}' -f $_.PackageId, $_.ProgramId, $_.SavedAt }) -join $nl
    Invoke-DeviceAction -Name 'Restore execution history' -Function 'Restore-DeviceInspectorExecutionHistory' `
        -Parameters @{ BackupId = [string[]]@($rows | ForEach-Object { [string]$_.BackupId }) } `
        -Message ('The device puts {0} back. An entry that exists with other data stays as it is.{1}{1}{2}' -f (Format-PageCount -These -Count $rows.Count -One 'saved entry' -Many 'saved entries'), $nl, $lines) `
        -Detail @('Saved copies: {0}.' -f (@($rows | ForEach-Object { [string]$_.BackupId }) -join ', ')) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Execution History') { Invoke-HistoryList } }
}

$btnHistoryList.Add_Click({ Invoke-HistoryList })
$cboHistoryShow.Add_SelectionChanged({ Show-HistoryList; Update-ControlState })
$txtHistoryFilter.Add_TextChanged({ Show-HistoryList })
$btnHistoryUsers.Add_Click({ Invoke-HistoryUserResolve })
$btnHistoryDelete.Add_Click({ Invoke-HistoryDelete })
$btnHistoryRestore.Add_Click({ Invoke-HistoryRestore })
$gridHistory.Add_SelectionChanged({
    $row = $gridHistory.SelectedItem
    $txtHistoryDetail.Text = $(if ($row) { ConvertTo-DeviceInspectorFieldText -Row $row -Field ([ordered]@{ User = 'UserText'; Context = 'Context'; 'Package ID' = 'PackageId'; Program = 'ProgramId'; State = 'State'; Started = 'Started'; Finished = 'Finished'; 'Result Code' = 'ResultCode'; 'Result Reason' = 'ResultReason'; Error = 'ErrorText'; 'Delete Not Possible' = 'DeleteBlockedReason'; 'Entry Name' = 'EntryName' }) } else { '' })
    Update-ControlState
})
$gridHistoryBackups.Add_SelectionChanged({ Update-ControlState })
Register-PageRowSelect -Grid $gridHistory
Register-PageRowSelect -Grid $gridHistoryBackups
$menuHistoryItems = Get-PageMenuTable -Grid $gridHistory -Name 'menuHistoryDelete', 'menuHistoryCopy'
$gridHistory.ContextMenu.Add_Opened({
    $rows = @($gridHistory.SelectedItems)
    $why = Get-PageGate -Rows $rows
    if (-not $why) { $why = [string](@($rows | Where-Object { $_.DeleteBlockedReason } | ForEach-Object { $_.DeleteBlockedReason }) | Select-Object -First 1) }
    Set-PageMenuGate -Item $menuHistoryItems.menuHistoryDelete -Why $why -Tip 'Delete the selected entries after the device saves a copy.'
    Set-PageCopyGate -Item $menuHistoryItems.menuHistoryCopy -Rows $rows
})
$menuHistoryItems.menuHistoryDelete.Add_Click({ Invoke-HistoryDelete })
$menuHistoryItems.menuHistoryCopy.Add_Click({ Copy-PageText -Label 'Execution history' -Text (ConvertTo-DeviceInspectorExecutionHistoryJson -Item @($gridHistory.SelectedItems)) })
$menuBackupItems = Get-PageMenuTable -Grid $gridHistoryBackups -Name 'menuBackupRestore', 'menuBackupCopy'
$gridHistoryBackups.ContextMenu.Add_Opened({
    $rows = @($gridHistoryBackups.SelectedItems)
    Set-PageMenuGate -Item $menuBackupItems.menuBackupRestore -Why (Get-PageGate -Rows $rows) -Tip 'Put the selected saved copies back.'
    Set-PageCopyGate -Item $menuBackupItems.menuBackupCopy -Rows $rows
})
$menuBackupItems.menuBackupRestore.Add_Click({ Invoke-HistoryRestore })
$menuBackupItems.menuBackupCopy.Add_Click({ Copy-PageText -Label 'Execution history' -Text (ConvertTo-PageJson -Rows @($gridHistoryBackups.SelectedItems)) })

# === Client updates ===
function Show-ClientUpdateList {
    $kind = Get-PageChoice -Combo $cboClientUpdatesShow
    $updates = $kind -eq 'Updates'
    Set-PageVisible -Control $gridClientUpdates -Visible $updates
    Set-PageVisible -Control $gridUpdateStatus -Visible (-not $updates)
    foreach ($control in $chkRequiredOnly, $btnUpdateSelected, $btnUpdateRequired, $btnUpdateMandatory) { Set-PageVisible -Control $control -Visible $updates }
    foreach ($control in $chkMissingOnly, $chkHideDuplicates) { Set-PageVisible -Control $control -Visible (-not $updates) }
    $txtClientUpdatesDetail.Text = ''
    $data = Get-PageData -Key ('Client' + $kind)
    if (-not $data) {
        $(if ($updates) { $gridClientUpdates } else { $gridUpdateStatus }).ItemsSource = @()
        $txtClientUpdatesSummary.Text = Get-PageSummaryHint -Button 'List Updates'
        return
    }
    $all = @($data.Items)
    $rows = @()
    if ($all.Count -gt 0) {
        if ($updates) { $rows = @(Select-DeviceInspectorSoftwareUpdate -Item $all -Filter ([string]$txtClientUpdatesFilter.Text) -RequiredOnly:([bool]$chkRequiredOnly.IsChecked)) }
        else { $rows = @(Select-DeviceInspectorUpdateStatus -Item $all -Filter ([string]$txtClientUpdatesFilter.Text) -MissingOnly:([bool]$chkMissingOnly.IsChecked) -HideDuplicates:([bool]$chkHideDuplicates.IsChecked)) }
    }
    $(if ($updates) { $gridClientUpdates } else { $gridUpdateStatus }).ItemsSource = $rows
    $txtClientUpdatesSummary.Text = ('{0} of {1} of {2}.{3}{4}' -f $rows.Count, (Format-PageCount -Count $all.Count -One 'row' -Many 'rows'), (Get-ActionTargetName), $data.Status, $data.Note)
}

function Clear-ClientUpdateView {
    param([string]$Message = '')
    foreach ($key in 'ClientUpdates', 'ClientStatus') { $script:PageData.Remove($key) }
    $gridClientUpdates.ItemsSource = @()
    $gridUpdateStatus.ItemsSource = @()
    Show-ClientUpdateList
    if ($Message) { $txtClientUpdatesSummary.Text = $Message }
}

$script:ClientUpdateReadKind = 'Updates'
function Invoke-ClientUpdateList {
    $script:ClientUpdateReadKind = Get-PageChoice -Combo $cboClientUpdatesShow
    $function = $(if ($script:ClientUpdateReadKind -eq 'Updates') { 'Get-DeviceInspectorSoftwareUpdate' } else { 'Get-DeviceInspectorUpdateStatus' })
    Start-PageRead -Label 'Client updates' -Title 'Reading software updates' -Calls @{ List = @{ Function = $function; Parameters = @{} } } -OnResult {
        param($r)
        $list = $r.List
        $note = Write-PageProblem -Label 'Client updates' -Result $list
        $rows = @($list.Items | Where-Object { $_ })
        $status = ''
        if ($script:ClientUpdateReadKind -eq 'Updates') {
            foreach ($row in $rows) { Add-PageRowText -Row $row -Name 'ProgressText' -Value $(if ($row.PercentComplete) { '{0} %' -f $row.PercentComplete } else { '' }) }
            if ($list.StatusText) { $status = ' ' + [string]$list.StatusText }
        }
        Set-PageData -Key ('Client' + $script:ClientUpdateReadKind) -Data @{ Items = $rows; Note = $note; Status = $status }
        Show-ClientUpdateList
        Add-LogLine ('Client updates: {0}.' -f (Format-PageCount -Count $rows.Count -One 'row' -Many 'rows'))
    } -OnFail { Clear-ClientUpdateView -Message 'The software updates were not read. Check that the device is on, that WinRM is on and that the client is installed. The log file has the reason.' }
}

# Each install names the update IDs that the confirmation shows, so the device installs no other update.
function Invoke-ClientUpdateInstall {
    param([Parameter(Mandatory)][ValidateSet('Selected', 'Required', 'Mandatory')][string]$Set)
    $data = Get-PageData -Key 'ClientUpdates'
    if (-not $data) { Add-LogLine 'Install updates: list the updates of the inspected device first.'; return }
    $rows = switch ($Set) {
        'Selected' { @($gridClientUpdates.SelectedItems) }
        'Required' { @($data.Items | Where-Object { $_.IsRequired }) }
        'Mandatory' { @($data.Items | Where-Object { $_.IsMandatory }) }
    }
    $rows = @($rows)
    if ($rows.Count -eq 0) { Add-LogLine $(if ($Set -eq 'Selected') { 'Install updates: select a row.' } else { 'Install updates: the list has no update of this kind.' }); return }
    if (@($rows | Where-Object { -not $_.IsRequired }).Count -gt 0) { Add-LogLine 'Install updates: a selected update is not required by the device.'; return }
    $nl = [Environment]::NewLine
    $lines = @($rows | ForEach-Object { '{0} {1}' -f $_.ArticleId, $_.Title }) -join $nl
    $name = @{ Selected = 'Install selected updates'; Required = 'Install all required updates'; Mandatory = 'Install all mandatory updates' }[$Set]
    Invoke-DeviceAction -Name $name -Function 'Install-DeviceInspectorSoftwareUpdate' `
        -Parameters @{ Scope = 'Selected'; UpdateId = [string[]]@($rows | ForEach-Object { [string]$_.UpdateId }) } `
        -Message ('The client on the device installs {0}. The device can restart, as the deployments set.{1}{1}{2}' -f (Format-PageCount -These -Count $rows.Count -One 'update' -Many 'updates'), $nl, $lines) `
        -Detail @('Updates: {0}.' -f (@($rows | ForEach-Object { [string]$_.UpdateId }) -join ', ')) `
        -Context @{ AlwaysRefresh = $true; ActionName = $name } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Client Updates') { Invoke-ClientUpdateList } }
}

$btnClientUpdatesList.Add_Click({ Invoke-ClientUpdateList })
$cboClientUpdatesShow.Add_SelectionChanged({ Show-ClientUpdateList; Update-ControlState })
$txtClientUpdatesFilter.Add_TextChanged({ Show-ClientUpdateList })
foreach ($box in $chkRequiredOnly, $chkMissingOnly, $chkHideDuplicates) { $box.Add_Click({ Show-ClientUpdateList }) }
$btnUpdateSelected.Add_Click({ Invoke-ClientUpdateInstall -Set Selected })
$btnUpdateRequired.Add_Click({ Invoke-ClientUpdateInstall -Set Required })
$btnUpdateMandatory.Add_Click({ Invoke-ClientUpdateInstall -Set Mandatory })
$gridClientUpdates.Add_SelectionChanged({
    $row = $gridClientUpdates.SelectedItem
    $txtClientUpdatesDetail.Text = $(if ($row) { ConvertTo-DeviceInspectorFieldText -Row $row -Field ([ordered]@{ Title = 'Title'; Publisher = 'Publisher'; 'Article ID' = 'ArticleId'; 'Bulletin ID' = 'BulletinId'; Description = 'Description'; Link = 'Url'; 'Available From (UTC)' = 'AvailableFrom'; 'Deadline (UTC)' = 'Deadline'; Outcome = 'Outcome'; Error = 'ErrorText'; 'Update ID' = 'UpdateId' }) } else { '' })
    Update-ControlState
})
Register-PageRowSelect -Grid $gridClientUpdates
$menuUpdItems = Get-PageMenuTable -Grid $gridClientUpdates -Name 'menuUpdInstall', 'menuUpdCopy', 'menuUpdLogs'
$gridClientUpdates.ContextMenu.Add_Opened({
    $rows = @($gridClientUpdates.SelectedItems)
    $why = Get-PageGate -Rows $rows
    if (-not $why -and @($rows | Where-Object { -not $_.IsRequired }).Count -gt 0) { $why = 'A selected update is not required by the device.' }
    Set-PageMenuGate -Item $menuUpdItems.menuUpdInstall -Why $why -Tip 'Install the selected required updates.'
    Set-PageCopyGate -Item $menuUpdItems.menuUpdCopy -Rows $rows
    Set-PageMenuGate -Item $menuUpdItems.menuUpdLogs -Why '' -Tip 'Show a client log of software updates.'
})
$menuUpdItems.menuUpdInstall.Add_Click({ Invoke-ClientUpdateInstall -Set Selected })
$menuUpdItems.menuUpdCopy.Add_Click({ Copy-PageText -Label 'Client updates' -Text (Join-PageJson -Text @($gridClientUpdates.SelectedItems | ForEach-Object { ConvertTo-DeviceInspectorSoftwareUpdateJson -Item $_ })) })
foreach ($item in @($menuUpdItems.menuUpdLogs.Items)) {
    $item.IsEnabled = $true
    $item.Add_Click({ param($s, $e) Open-ClientLog -Name ([string]$s.Header) })
}
Register-PageCopyMenu -Grid $gridUpdateStatus -ItemName 'menuStatusCopy' -Label 'Scan status'

# === Maintenance windows ===
function Show-WindowList {
    $kind = Get-PageChoice -Combo $cboWindowsShow
    Set-PageVisible -Control $gridWindows -Visible ($kind -eq 'Windows')
    Set-PageVisible -Control $gridWindowCalendar -Visible ($kind -eq 'Calendar')
    Set-PageVisible -Control $gridWindowBackups -Visible ($kind -eq 'Backups')
    foreach ($control in $cboCalendarDays, $chkHideBusinessHours) { Set-PageVisible -Control $control -Visible ($kind -eq 'Calendar') }
    Set-PageVisible -Control $btnWindowsDelete -Visible ($kind -eq 'Windows')
    Set-PageVisible -Control $btnWindowsRestore -Visible ($kind -eq 'Backups')
    $data = Get-PageData -Key $(if ($kind -eq 'Backups') { 'WindowBackups' } else { 'Windows' })
    $grid = @{ Windows = $gridWindows; Calendar = $gridWindowCalendar; Backups = $gridWindowBackups }[$kind]
    if (-not $data) {
        $grid.ItemsSource = @()
        $txtWindowsSummary.Text = Get-PageSummaryHint -Button 'List Maintenance Windows'
        return
    }
    if ($kind -eq 'Calendar') {
        $days = [int](Get-PageChoice -Combo $cboCalendarDays)
        $rows = @()
        if (@($data.Items).Count -gt 0) { $rows = @(Get-DeviceInspectorServiceWindowCalendar -Window @($data.Items) -Days $days -HideBusinessHours:([bool]$chkHideBusinessHours.IsChecked)) }
        foreach ($row in $rows) {
            Add-PageRowText -Row $row -Name 'StartText' -Value $row.Start.ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
            Add-PageRowText -Row $row -Name 'EndText' -Value $row.End.ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
            Add-PageRowText -Row $row -Name 'SourceText' -Value $(if ($row.IsLocal) { 'Local' } else { 'Site' })
        }
        $grid.ItemsSource = $rows
        $txtWindowsSummary.Text = ('{0} in {1} from today on {2}.{3}' -f (Format-PageCount -Count $rows.Count -One 'open time' -Many 'open times'), (Format-PageCount -Count $days -One 'day' -Many 'days'), (Get-ActionTargetName), $data.Note)
        return
    }
    $grid.ItemsSource = @($data.Items)
    $noun = $(if ($kind -eq 'Backups') { 'saved window' } else { 'maintenance window' })
    $txtWindowsSummary.Text = ('{0} on {1}.{2}' -f (Format-PageCount -Count @($data.Items).Count -One $noun -Many ($noun + 's')), (Get-ActionTargetName), $data.Note)
}

function Clear-WindowView {
    param([string]$Message = '')
    foreach ($key in 'Windows', 'WindowBackups') { $script:PageData.Remove($key) }
    foreach ($grid in $gridWindows, $gridWindowCalendar, $gridWindowBackups) { $grid.ItemsSource = @() }
    Show-WindowList
    if ($Message) { $txtWindowsSummary.Text = $Message }
}

$script:WindowReadKind = 'Windows'
function Invoke-WindowList {
    $script:WindowReadKind = Get-PageChoice -Combo $cboWindowsShow
    $function = $(if ($script:WindowReadKind -eq 'Backups') { 'Get-DeviceInspectorServiceWindowBackup' } else { 'Get-DeviceInspectorServiceWindow' })
    Start-PageRead -Label 'Maintenance windows' -Title 'Reading maintenance windows' -Calls @{ List = @{ Function = $function; Parameters = @{} } } -OnResult {
        param($r)
        $list = $r.List
        $note = Write-PageProblem -Label 'Maintenance windows' -Result $list
        $rows = @($list.Items | Where-Object { $_ })
        if ($script:WindowReadKind -eq 'Backups') {
            $names = @{ '1' = 'All Programs'; '2' = 'Program'; '3' = 'Restart Required'; '4' = 'Software Update'; '5' = 'Task Sequence'; '6' = 'Business Hours' }
            foreach ($row in $rows) {
                Add-PageRowText -Row $row -Name 'TypeName' -Value $(if ($names.ContainsKey([string]$row.Type)) { $names[[string]$row.Type] } else { [string]$row.Type })
                Add-PageRowText -Row $row -Name 'CompleteText' -Value $(if ($row.Complete) { 'Yes' } else { 'No' })
            }
            Set-PageData -Key 'WindowBackups' -Data @{ Items = $rows; Note = $note }
        } else {
            foreach ($row in $rows) {
                Add-PageRowText -Row $row -Name 'SourceText' -Value $(if ($row.IsLocal) { 'Local' } else { 'Site' })
                Add-PageRowText -Row $row -Name 'EffectiveText' -Value $(if ($row.IsEffective) { 'Yes' } else { 'No' })
            }
            Set-PageData -Key 'Windows' -Data @{ Items = $rows; Note = $note }
        }
        Show-WindowList
        Add-LogLine ('Maintenance windows: {0}.' -f (Format-PageCount -Count $rows.Count -One 'row' -Many 'rows'))
    } -OnFail { Clear-WindowView -Message 'The maintenance windows were not read. Check that the device is on, that WinRM is on and that the client is installed. The log file has the reason.' }
}

$script:WindowAfterRun = { param($r, $ctx) if (Test-PageShown -View 'Maintenance Windows') { Invoke-WindowList } }

# The rows of Delete All Local Maintenance Windows. Business Hours (type 6) is a setting of the user and stays.
function Get-LocalWindowRow {
    param([AllowNull()][object[]]$Item)
    return @($Item | Where-Object { $_ -and $_.IsLocal -and $_.Type -ne 6 })
}

function Invoke-WindowDelete {
    param([switch]$AllLocal)
    $data = Get-PageData -Key 'Windows'
    if (-not $data) { Add-LogLine 'Delete maintenance windows: list the maintenance windows of the inspected device first.'; return }
    $rows = @(if ($AllLocal) { Get-LocalWindowRow -Item $data.Items } else { $gridWindows.SelectedItems })
    if ($rows.Count -eq 0) { Add-LogLine $(if ($AllLocal) { 'Delete maintenance windows: the list has no local maintenance window.' } else { 'Delete maintenance windows: select a row.' }); return }
    if (@($rows | Where-Object { -not $_.IsLocal }).Count -gt 0) { Add-LogLine 'Delete maintenance windows: only a local window can be deleted. The policy creates a site window again.'; return }
    $nl = [Environment]::NewLine
    $lines = @($rows | ForEach-Object { '{0}, {1}, ID {2}' -f $_.TypeName, $_.RecurrenceText, $_.ServiceWindowId }) -join $nl
    Invoke-DeviceAction -Name 'Delete maintenance windows' -Function 'Remove-DeviceInspectorServiceWindow' `
        -Parameters @{ ServiceWindowId = [string[]]@($rows | ForEach-Object { [string]$_.ServiceWindowId }) } `
        -Message ('The device saves a copy of {0} and deletes {1}.{2}{2}{3}' -f (Format-PageCount -These -Count $rows.Count -One 'local maintenance window' -Many 'local maintenance windows'), $(if ($rows.Count -eq 1) { 'it' } else { 'them' }), $nl, $lines) `
        -Detail @('Windows: {0}.' -f (@($rows | ForEach-Object { [string]$_.ServiceWindowId }) -join ', ')) `
        -Context @{ AlwaysRefresh = $true } -AfterRun $script:WindowAfterRun
}

function Invoke-WindowRestore {
    $rows = @($gridWindowBackups.SelectedItems)
    if ($rows.Count -eq 0 -or -not (Get-PageData -Key 'WindowBackups')) { Add-LogLine 'Restore maintenance windows: select a saved window of the inspected device.'; return }
    if (@($rows | Where-Object { -not $_.Complete }).Count -gt 0) { Add-LogLine 'Restore maintenance windows: a selected copy is not complete.'; return }
    $nl = [Environment]::NewLine
    $lines = @($rows | ForEach-Object { '{0}, ID {1}, saved {2}' -f $_.TypeName, $_.ServiceWindowId, $_.SavedAt }) -join $nl
    Invoke-DeviceAction -Name 'Restore maintenance windows' -Function 'Restore-DeviceInspectorServiceWindow' `
        -Parameters @{ BackupId = [string[]]@($rows | ForEach-Object { [string]$_.BackupId }) } `
        -Message ('The device creates {0} again.{1}{1}{2}' -f (Format-PageCount -These -Count $rows.Count -One 'saved window' -Many 'saved windows'), $nl, $lines) `
        -Detail @('Saved copies: {0}.' -f (@($rows | ForEach-Object { [string]$_.BackupId }) -join ', ')) `
        -Context @{ AlwaysRefresh = $true } -AfterRun $script:WindowAfterRun
}

function Invoke-WindowCreate {
    $start = [datetime]::MinValue
    if (-not [datetime]::TryParseExact(([string]$txtWindowStart.Text).Trim(), 'yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$start)) {
        Add-LogLine 'Create window: enter the start as yyyy-MM-dd HH:mm.'; return
    }
    $minutes = 0
    if (-not [int]::TryParse(([string]$txtWindowMinutes.Text).Trim(), [ref]$minutes) -or $minutes -lt 5 -or $minutes -gt 1439) { Add-LogLine 'Create window: enter 5 to 1439 minutes.'; return }
    $type = Get-PageChoice -Combo $cboWindowType
    $label = [string]$cboWindowType.SelectedItem.Content
    Invoke-DeviceAction -Name 'Create maintenance window' -Function 'New-DeviceInspectorServiceWindow' `
        -Parameters @{ Start = $start; DurationMinutes = $minutes; Type = $type } `
        -Message ('The tool creates a local maintenance window on the device.{0}{0}Type: {1}{0}Start (device time): {2}{0}Minutes: {3}' -f [Environment]::NewLine, $label, ([string]$txtWindowStart.Text).Trim(), $minutes) `
        -Detail @('Window: {0}, {1}, {2} minutes.' -f $type, ([string]$txtWindowStart.Text).Trim(), $minutes) `
        -Context @{ AlwaysRefresh = $true } -AfterRun $script:WindowAfterRun
}

$btnWindowsList.Add_Click({ Invoke-WindowList })
$cboWindowsShow.Add_SelectionChanged({ Show-WindowList; Update-ControlState })
$cboCalendarDays.Add_SelectionChanged({ Show-WindowList })
$chkHideBusinessHours.Add_Click({ Show-WindowList })
$btnWindowsDelete.Add_Click({ Invoke-WindowDelete })
$btnWindowsRestore.Add_Click({ Invoke-WindowRestore })
$btnWindowCreate.Add_Click({ Invoke-WindowCreate })
$gridWindows.Add_SelectionChanged({ Update-ControlState })
$gridWindowBackups.Add_SelectionChanged({ Update-ControlState })
Register-PageRowSelect -Grid $gridWindows
Register-PageRowSelect -Grid $gridWindowBackups
$menuWindowItems = Get-PageMenuTable -Grid $gridWindows -Name 'menuWindowDelete', 'menuWindowDeleteAll', 'menuWindowCopy'
$gridWindows.ContextMenu.Add_Opened({
    $rows = @($gridWindows.SelectedItems)
    $why = Get-PageGate -Rows $rows
    if (-not $why -and @($rows | Where-Object { -not $_.IsLocal }).Count -gt 0) { $why = 'Only a local window can be deleted.' }
    Set-PageMenuGate -Item $menuWindowItems.menuWindowDelete -Why $why -Tip 'Delete the selected local windows.'
    $all = Get-ActionGateText
    $data = Get-PageData -Key 'Windows'
    if (-not $all -and (-not $data -or @(Get-LocalWindowRow -Item $data.Items).Count -eq 0)) { $all = 'The list has no local maintenance window.' }
    Set-PageMenuGate -Item $menuWindowItems.menuWindowDeleteAll -Why $all -Tip 'Delete every local maintenance window of the list. Business Hours stays.'
    Set-PageCopyGate -Item $menuWindowItems.menuWindowCopy -Rows $rows
})
$menuWindowItems.menuWindowDelete.Add_Click({ Invoke-WindowDelete })
$menuWindowItems.menuWindowDeleteAll.Add_Click({ Invoke-WindowDelete -AllLocal })
$menuWindowItems.menuWindowCopy.Add_Click({ Copy-PageText -Label 'Maintenance windows' -Text (ConvertTo-PageJson -Rows @($gridWindows.SelectedItems)) })
$menuWindowBackupItems = Get-PageMenuTable -Grid $gridWindowBackups -Name 'menuWindowRestore', 'menuWindowBackupCopy'
$gridWindowBackups.ContextMenu.Add_Opened({
    $rows = @($gridWindowBackups.SelectedItems)
    Set-PageMenuGate -Item $menuWindowBackupItems.menuWindowRestore -Why (Get-PageGate -Rows $rows) -Tip 'Put the selected saved windows back.'
    Set-PageCopyGate -Item $menuWindowBackupItems.menuWindowBackupCopy -Rows $rows
})
$menuWindowBackupItems.menuWindowRestore.Add_Click({ Invoke-WindowRestore })
$menuWindowBackupItems.menuWindowBackupCopy.Add_Click({ Copy-PageText -Label 'Maintenance windows' -Text (ConvertTo-PageJson -Rows @($gridWindowBackups.SelectedItems)) })
Register-PageCopyMenu -Grid $gridWindowCalendar -ItemName 'menuCalendarCopy' -Label 'Calendar'

# === Status messages ===
function Show-MessageList {
    $data = Get-PageData -Key 'Messages'
    $txtMessageDetail.Text = ''
    if (-not $data) { $gridMessages.ItemsSource = @(); $txtMessagesSummary.Text = Get-PageSummaryHint -Button 'List Messages'; return }
    $gridMessages.ItemsSource = @($data.Items)
    $txtMessagesSummary.Text = $data.Summary
}

function Clear-MessageView {
    param([string]$Message = '')
    $script:PageData.Remove('Messages')
    Show-MessageList
    if ($Message) { $txtMessagesSummary.Text = $Message }
}

function Invoke-MessageList {
    if (-not $script:Inspection -or -not $script:Inspection.SiteServer) { Add-LogLine 'Status messages: inspect a device with an SMS Provider first.'; return }
    $parameters = @{
        SiteServer = [string]$script:Inspection.SiteServer; SiteCode = [string]$script:Inspection.SiteCode
        Hours = [int](Get-PageChoice -Combo $cboMessageHours); Severity = Get-PageChoice -Combo $cboMessageSeverity
        ExactMachineName = [bool]$chkExactMachine.IsChecked
    }
    $component = ([string]$txtMessageComponent.Text).Trim()
    if ($component) { $parameters['Component'] = $component }
    Start-PageRead -Label 'Status messages' -Title 'Reading status messages' -Calls @{ List = @{ Function = 'Get-DeviceInspectorStatusMessage'; Parameters = $parameters } } -OnResult {
        param($r)
        $list = $r.List
        $note = Write-PageProblem -Label 'Status messages' -Result $list
        $rows = @($list.Items | Where-Object { $_ })
        foreach ($row in $rows) { Add-PageRowText -Row $row -Name 'MessageText' -Value '' }
        $summary = [string]$list.Summary
        if (-not $summary) { $summary = '{0} of {1}.' -f (Format-PageCount -Count $rows.Count -One 'status message' -Many 'status messages'), (Get-ActionTargetName) }
        Set-PageData -Key 'Messages' -Data @{ Items = $rows; Summary = $summary + $note }
        Show-MessageList
        Add-LogLine ('Status messages: {0}' -f $summary)
    } -OnFail { Clear-MessageView -Message 'The status messages were not read. Check the SMS Provider and the rights of the account in use on the site. The log file has the reason.' }
}

function Get-MessageDetailText {
    param($Row)
    if (-not $Row) { return '' }
    return (ConvertTo-DeviceInspectorFieldText -Row $Row -Field ([ordered]@{ Time = 'Time'; Severity = 'Severity'; Component = 'Component'; 'Message ID' = 'MessageId'; Computer = 'MachineName'; Text = 'MessageText'; Attributes = 'Attributes' }))
}

function Invoke-MessageTextRead {
    $data = Get-PageData -Key 'Messages'
    $rows = @($gridMessages.SelectedItems)
    if ($rows.Count -eq 0 -or -not $data) { Add-LogLine 'Status messages: select a message of the inspected device.'; return }
    if ($rows.Count -gt 500) { Add-LogLine 'Status messages: select 500 messages or fewer.'; return }
    $parameters = @{ SiteServer = [string]$script:Inspection.SiteServer; SiteCode = [string]$script:Inspection.SiteCode; Message = [object[]]$rows }
    Start-PageRead -Label 'Status messages' -Title 'Reading message text' -Calls @{ Detail = @{ Function = 'Get-DeviceInspectorStatusMessageDetail'; Parameters = $parameters; NoComputer = $true } } -OnResult {
        param($r)
        $null = Write-PageProblem -Label 'Status messages' -Result $r.Detail
        $list = Get-PageData -Key 'Messages'
        if (-not $list) { return }
        $byId = @{}
        foreach ($item in @($r.Detail.Items | Where-Object { $_ })) { $byId[[string]$item.RecordId] = $item }
        foreach ($row in @($list.Items)) {
            $item = $byId[[string]$row.RecordId]
            if (-not $item) { continue }
            Add-PageRowText -Row $row -Name 'MessageText' -Value ([string]$item.MessageText)
            Add-PageRowText -Row $row -Name 'Attributes' -Value (@($item.Attributes | ForEach-Object { [string]$_ }) -join ', ')
        }
        $txtMessageDetail.Text = Get-MessageDetailText -Row $gridMessages.SelectedItem
        Add-LogLine ('Status messages: the text of {0} was read.' -f (Format-PageCount -Count $byId.Count -One 'message' -Many 'messages'))
    } -OnFail { Add-LogLine 'Status messages: the message text was not read.' }
}

$btnMessagesList.Add_Click({ Invoke-MessageList })
$btnMessageText.Add_Click({ Invoke-MessageTextRead })
$gridMessages.Add_SelectionChanged({ $txtMessageDetail.Text = Get-MessageDetailText -Row $gridMessages.SelectedItem; Update-ControlState })
Register-PageCopyMenu -Grid $gridMessages -ItemName 'menuMessageCopy' -Label 'Status messages'

# === WMI browser ===
function Show-WmiText {
    param([AllowEmptyString()][string]$Text)
    $txtWmiText.Text = $Text
    Set-PageVisible -Control $txtWmiText -Visible ([bool]$Text)
    Set-PageVisible -Control $gridWmiProperties -Visible (-not $Text)
}

function Show-WmiProperty {
    $instance = $gridWmiInstances.SelectedItem
    if (-not $instance) { $gridWmiProperties.ItemsSource = @(); return }
    $gridWmiProperties.ItemsSource = @($instance.Properties | ForEach-Object { [pscustomobject]@{ Name = $_.Name; Type = $_.Type; ValueText = (@($_.Value | Where-Object { $null -ne $_ }) -join ', ') } })
    Show-WmiText -Text ''
}

function Show-WmiClassList {
    $data = Get-PageData -Key 'WmiClasses'
    if (-not $data) { $gridWmiClasses.ItemsSource = @(); return }
    $filter = [string]$txtWmiClassFilter.Text
    $gridWmiClasses.ItemsSource = @($data.Items | Where-Object { -not $filter -or $_.Name.IndexOf($filter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
}

function Clear-WmiInstanceView {
    $script:PageData.Remove('WmiInstances')
    $gridWmiInstances.ItemsSource = @()
    $gridWmiProperties.ItemsSource = @()
    Show-WmiText -Text ''
}

function Clear-WmiView {
    param([string]$Message = '')
    $script:PageData.Remove('WmiClasses')
    $gridWmiClasses.ItemsSource = @()
    Clear-WmiInstanceView
    $txtWmiSummary.Text = $(if ($Message) { $Message } else { Get-PageSummaryHint -Button 'List Classes' })
}

$script:WmiReadNamespace = ''
function Invoke-WmiClassList {
    $script:WmiReadNamespace = [string]$cboWmiNamespace.SelectedItem
    Start-PageRead -Label 'WMI' -Title 'Listing classes' -Calls @{ List = @{ Function = 'Get-DeviceInspectorWmiClass'; Parameters = @{ Namespace = $script:WmiReadNamespace } } } -OnResult {
        param($r)
        $note = Write-PageProblem -Label 'WMI' -Result $r.List
        $rows = @($r.List.Items | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ Name = [string]$_ } })
        Clear-WmiInstanceView
        Set-PageData -Key 'WmiClasses' -Data @{ Namespace = $script:WmiReadNamespace; Items = $rows }
        Show-WmiClassList
        $txtWmiSummary.Text = ('{0} of {1} on {2}.{3}' -f (Format-PageCount -Count $rows.Count -One 'class' -Many 'classes'), $script:WmiReadNamespace, (Get-ActionTargetName), $note)
    } -OnFail { Clear-WmiView -Message 'The classes were not listed. Check that the device is on and that WinRM is on. The log file has the reason.' }
}

function Invoke-WmiInstanceList {
    $classes = Get-PageData -Key 'WmiClasses'
    $class = $gridWmiClasses.SelectedItem
    if (-not $classes -or -not $class) { Add-LogLine 'WMI: list the classes, then select one.'; return }
    $parameters = @{ Namespace = [string]$classes.Namespace; ClassName = [string]$class.Name; Maximum = [int](Get-PageChoice -Combo $cboWmiMaximum) }
    Start-PageRead -Label 'WMI' -Title 'Listing instances' -Calls @{ List = @{ Function = 'Get-DeviceInspectorWmiInstance'; Parameters = $parameters } } -OnResult {
        param($r)
        $list = $r.List
        $note = Write-PageProblem -Label 'WMI' -Result $list
        Clear-WmiInstanceView
        $rows = @($list.Items | Where-Object { $_ })
        Set-PageData -Key 'WmiInstances' -Data @{ Items = $rows }
        $gridWmiInstances.ItemsSource = $rows
        $more = $(if ($list.Truncated) { ' There are more instances. Select a larger number.' } else { '' })
        $txtWmiSummary.Text = ('{0} of {1}.{2}{3}' -f (Format-PageCount -Count $rows.Count -One 'instance' -Many 'instances'), $list.ClassName, $more, $note)
    } -OnFail { Clear-WmiInstanceView; $txtWmiSummary.Text = 'The instances were not listed. The log file has the reason.' }
}

function Invoke-WmiInstanceReread {
    $instance = $gridWmiInstances.SelectedItem
    if (-not $instance -or -not (Get-PageData -Key 'WmiInstances')) { Add-LogLine 'WMI: select an instance of the inspected device.'; return }
    Start-PageRead -Label 'WMI' -Title 'Reading the instance' -Calls @{ Fresh = @{ Function = 'Get-DeviceInspectorWmiInstanceDetail'; Parameters = @{ Instance = $instance }; NoComputer = $true } } -OnResult {
        param($r)
        $null = Write-PageProblem -Label 'WMI' -Result $r.Fresh
        if (-not $r.Fresh.Item) { return }
        $data = Get-PageData -Key 'WmiInstances'
        if (-not $data) { return }
        $rows = @($data.Items | ForEach-Object { if ($_.Path -eq $r.Fresh.Item.Path) { $r.Fresh.Item } else { $_ } })
        Set-PageData -Key 'WmiInstances' -Data @{ Items = $rows }
        $gridWmiInstances.ItemsSource = $rows
        $gridWmiInstances.SelectedItem = $r.Fresh.Item
        Add-LogLine ('WMI: read {0} again.' -f $r.Fresh.Item.Label)
    } -OnFail { Add-LogLine 'WMI: the instance was not read.' }
}

function Invoke-WmiQueryRun {
    $name = [string]$cboWmiQuery.SelectedItem
    if (-not $name) { Add-LogLine 'WMI: select a query.'; return }
    Start-PageRead -Label 'WMI' -Title 'Running the query' -Calls @{ Query = @{ Function = 'Invoke-DeviceInspectorAdhocQuery'; Parameters = @{ Name = $name } } } -OnResult {
        param($r)
        $note = Write-PageProblem -Label 'WMI' -Result $r.Query
        # So a click on any instance shows its properties again.
        $gridWmiInstances.UnselectAll()
        Show-WmiText -Text ('{0} of {1}:{2}{3}' -f $r.Query.Name, $r.Query.ComputerName, [Environment]::NewLine, $r.Query.Text)
        $txtWmiSummary.Text = ('Query {0} ran on {1}.{2}' -f $r.Query.Name, $r.Query.ComputerName, $note)
    } -OnFail { Show-WmiText -Text ''; $txtWmiSummary.Text = 'The query did not run. The log file has the reason.' }
}

$btnWmiClasses.Add_Click({ Invoke-WmiClassList })
$btnWmiInstances.Add_Click({ Invoke-WmiInstanceList })
$btnWmiQuery.Add_Click({ Invoke-WmiQueryRun })
$txtWmiClassFilter.Add_TextChanged({ Show-WmiClassList })
# The classes belong to one namespace. The choice of another namespace clears them.
$cboWmiNamespace.Add_SelectionChanged({
    $data = Get-PageData -Key 'WmiClasses'
    if ($data -and [string]$cboWmiNamespace.SelectedItem -ne $data.Namespace) { Clear-WmiView }
})
$gridWmiClasses.Add_SelectionChanged({ Update-ControlState })
$gridWmiInstances.Add_SelectionChanged({ Show-WmiProperty })
Register-PageRowSelect -Grid $gridWmiInstances
$menuWmiItems = Get-PageMenuTable -Grid $gridWmiInstances -Name 'menuWmiPath', 'menuWmiSnippet', 'menuWmiCopy', 'menuWmiReread'
$gridWmiInstances.ContextMenu.Add_Opened({
    $rows = @($gridWmiInstances.SelectedItems)
    $one = $(if ($rows.Count -ne 1) { 'Select one row.' } else { '' })
    Set-PageMenuGate -Item $menuWmiItems.menuWmiPath -Why $one -Tip 'Copy the WMI path of the selected instance.'
    Set-PageMenuGate -Item $menuWmiItems.menuWmiSnippet -Why $one -Tip 'Copy a PowerShell command that reads the selected instance.'
    Set-PageMenuGate -Item $menuWmiItems.menuWmiReread -Why $one -Tip 'Get the selected instance from the device again.'
    Set-PageCopyGate -Item $menuWmiItems.menuWmiCopy -Rows $rows
})
$menuWmiItems.menuWmiPath.Add_Click({ Copy-PageText -Label 'WMI' -Text ([string]$gridWmiInstances.SelectedItem.Path) })
$menuWmiItems.menuWmiSnippet.Add_Click({
    try { Copy-PageText -Label 'WMI' -Text (Get-DeviceInspectorWmiSnippet -Instance $gridWmiInstances.SelectedItem) }
    catch {
        Write-ErrorLog ('WMI: no command for the instance: {0}' -f $_.Exception.Message)
        Add-LogLine 'WMI: the keys of this instance give no safe command.'
    }
})
$menuWmiItems.menuWmiCopy.Add_Click({ Copy-PageText -Label 'WMI' -Text (ConvertTo-DeviceInspectorWmiJson -Instance @($gridWmiInstances.SelectedItems)) })
$menuWmiItems.menuWmiReread.Add_Click({ Invoke-WmiInstanceReread })
Register-PageCopyMenu -Grid $gridWmiProperties -ItemName 'menuWmiPropertyCopy' -Label 'WMI properties'

# === Group Policy result ===
$script:GpResultHtml = ''
function Invoke-GpResultRead {
    if (-not (Get-ActionTargetName)) { Add-LogLine 'Group Policy result: inspect a device first.'; return }
    $answer = Show-ValueDialog -Title 'Group Policy Result' -Prompt 'User as DOMAIN\name, or empty for the computer part only. The device keeps its policy.' -Value '' `
        -ValueTip 'The user of the report, as DOMAIN\name. Empty gives the computer part only.' -OkTip 'Get the Group Policy result of the device.'
    if (-not $answer) { return }
    $user = [string]$answer.Value
    if ($user -notmatch '^(|([A-Za-z0-9_.-]{1,64}\\)?[A-Za-z0-9_.$][A-Za-z0-9_.$ -]{0,103})$') { Add-LogLine 'Group Policy result: enter the user as DOMAIN\name.'; return }
    Start-PageRead -Label 'Group Policy result' -Title 'Reading the Group Policy result' -Calls @{ Report = @{ Function = 'Get-DeviceInspectorGpResult'; Parameters = @{ UserName = $user } } } -OnResult {
        param($r)
        $null = Write-PageProblem -Label 'Group Policy result' -Result $r.Report
        if (-not $r.Report.Succeeded) { Add-LogLine 'Group Policy result: no report.'; return }
        $script:GpResultHtml = [string]$r.Report.Html
        Save-TextExport -Kind 'Group Policy result' -Extension 'html' -Filter 'HTML files (*.html)|*.html' -GetText { $script:GpResultHtml }
    } -OnFail { Add-LogLine 'Group Policy result: check that the device is on and that WinRM is on.' }
}
$btnGpResult.Add_Click({ Invoke-GpResultRead })

# === All pages ===
function Clear-ToolPageView {
    $gridWmiClasses.SelectedItem = $null
    Clear-RemoteView
    Clear-UserAppView
    Clear-HistoryView
    Clear-ClientUpdateView
    Clear-WindowView
    Clear-MessageView
    Clear-WmiView
    $script:GpResultHtml = ''
}

function Update-ToolPageControlState {
    $idle = -not $script:IsBusy
    $has = [bool]$script:Inspection
    foreach ($button in $btnRemoteRead, $btnUserAppsRefresh, $btnHistoryList, $btnClientUpdatesList, $btnWindowsList, $btnGpResult, $btnWmiClasses, $btnWmiQuery) { $button.IsEnabled = $idle -and $has }
    $btnUserAppsApprove.IsEnabled = $idle -and [bool](Get-PageData -Key 'UserApps') -and -not (Get-ActionBlockText -Kind Site)
    $btnMessagesList.IsEnabled = $idle -and $has -and [bool]$script:Inspection.SiteServer
    $btnMessageText.IsEnabled = $idle -and $has -and $gridMessages.SelectedItems.Count -gt 0
    $btnWmiInstances.IsEnabled = $idle -and $has -and [bool]$gridWmiClasses.SelectedItem
    $btnHistoryUsers.IsEnabled = $idle -and [bool](Get-PageData -Key 'History')
    foreach ($control in $cboHistoryShow, $cboClientUpdatesShow, $cboWindowsShow, $cboCalendarDays, $cboUserAppUser, $cboWmiNamespace, $cboWmiQuery, $cboWmiMaximum) { $control.IsEnabled = $idle }

    $ready = Test-DeviceActionReady
    $connect = Test-ConnectActionReady
    $remote = Get-PageData -Key 'Remote'
    $state = $(if ($remote -and $remote.WinRm.Succeeded) { $remote.WinRm } else { $null })
    $btnWinRmOn.IsEnabled = $connect -and [bool]$state -and -not $state.Answers
    $btnWinRmRestore.IsEnabled = $connect -and [bool]$state -and [bool]$state.HasRecord
    $btnRemoteControl.IsEnabled = $connect
    $btnRemoteConsole.IsEnabled = $connect
    $btnHistoryDelete.IsEnabled = $ready -and $gridHistory.SelectedItems.Count -gt 0
    $btnHistoryRestore.IsEnabled = $ready -and $gridHistoryBackups.SelectedItems.Count -gt 0
    $updates = [bool](Get-PageData -Key 'ClientUpdates')
    $btnUpdateSelected.IsEnabled = $ready -and $gridClientUpdates.SelectedItems.Count -gt 0
    $btnUpdateRequired.IsEnabled = $ready -and $updates
    $btnUpdateMandatory.IsEnabled = $ready -and $updates
    $btnWindowsDelete.IsEnabled = $ready -and $gridWindows.SelectedItems.Count -gt 0
    $btnWindowsRestore.IsEnabled = $ready -and $gridWindowBackups.SelectedItems.Count -gt 0
    $btnWindowCreate.IsEnabled = $ready
    $reason = Get-DeviceInspectorRunBlock -Run @($script:RunList) -ComputerName (Get-ActionTargetName) -ResourceId (Get-ActionTargetResourceId)
    foreach ($button in $btnWinRmOn, $btnWinRmRestore, $btnRemoteControl, $btnRemoteConsole, $btnHistoryDelete, $btnHistoryRestore, $btnUpdateSelected, $btnUpdateRequired, $btnUpdateMandatory, $btnWindowsDelete, $btnWindowsRestore, $btnWindowCreate) { Set-RunTooltip -Button $button -Reason $reason }
}

$btnViewRemote.Add_Click({ Set-ActiveView -View 'Remote Access' })
$btnViewUserApps.Add_Click({ Set-ActiveView -View 'User Applications' })
$btnViewHistory.Add_Click({ Set-ActiveView -View 'Execution History' })
$btnViewClientUpdates.Add_Click({ Set-ActiveView -View 'Client Updates' })
$btnViewWindows.Add_Click({ Set-ActiveView -View 'Maintenance Windows' })
$btnViewMessages.Add_Click({ Set-ActiveView -View 'Status Messages' })
$btnViewWmi.Add_Click({ Set-ActiveView -View 'WMI Browser' })

foreach ($name in @(Get-DeviceInspectorWmiNamespace)) { [void]$cboWmiNamespace.Items.Add($name) }
$cboWmiNamespace.SelectedIndex = 0
foreach ($query in @(Get-DeviceInspectorAdhocQuery)) { [void]$cboWmiQuery.Items.Add([string]$query.Name) }
$cboWmiQuery.SelectedIndex = 0
$txtWindowStart.Text = [datetime]::Today.AddDays(1).AddHours(2).ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
Show-RemoteList
Show-UserAppList
Show-HistoryList
Show-ClientUpdateList
Show-WindowList
Show-MessageList
