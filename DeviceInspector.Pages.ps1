#Requires -Version 5.1
# The window pages of services, health, client actions, processes, compliance baselines, device facts and deployments.
# start-deviceinspector.ps1 dot-sources this file, so the file uses the controls, the state and the functions of that script.
# Each page reads over WinRM in the background and changes nothing by itself. Every change goes through Invoke-DeviceAction:
# Enable Actions, the confirmation, the dry run, the action log and one running action for each device.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification='$global:Prefs belongs to start-deviceinspector.ps1.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification='WPF event handler scriptblocks bind positional sender and args.')]
param()

$btnServicesRefresh   = $window.FindName('btnServicesRefresh')
$txtServiceFilter     = $window.FindName('txtServiceFilter')
$chkServiceClientOnly = $window.FindName('chkServiceClientOnly')
$txtServiceSummary    = $window.FindName('txtServiceSummary')
$gridServices         = $window.FindName('gridServices')
$txtServiceDetail     = $window.FindName('txtServiceDetail')

$btnHealthRefresh = $window.FindName('btnHealthRefresh')
$cboHealthShow    = $window.FindName('cboHealthShow')
$txtHealthSummary = $window.FindName('txtHealthSummary')
$gridHealthChecks = $window.FindName('gridHealthChecks')
$gridClientChecks = $window.FindName('gridClientChecks')
$gridComponents   = $window.FindName('gridComponents')

$btnRunClientAction = $window.FindName('btnRunClientAction')
$btnActionLog       = $window.FindName('btnActionLog')
$btnHistoryRefresh  = $window.FindName('btnHistoryRefresh')
$txtActionsSummary  = $window.FindName('txtActionsSummary')
$gridClientActions  = $window.FindName('gridClientActions')
$gridActionHistory  = $window.FindName('gridActionHistory')

$btnProcessRefresh = $window.FindName('btnProcessRefresh')
$txtProcessFilter  = $window.FindName('txtProcessFilter')
$txtProcessSummary = $window.FindName('txtProcessSummary')
$gridProcesses     = $window.FindName('gridProcesses')
$txtProcessDetail  = $window.FindName('txtProcessDetail')
$txtRunCommand     = $window.FindName('txtRunCommand')
$btnStartProcess   = $window.FindName('btnStartProcess')

$btnBaselineRefresh  = $window.FindName('btnBaselineRefresh')
$txtBaselineFilter   = $window.FindName('txtBaselineFilter')
$btnBaselineEvaluate = $window.FindName('btnBaselineEvaluate')
$txtBaselineSummary  = $window.FindName('txtBaselineSummary')
$gridBaselines       = $window.FindName('gridBaselines')
$gridBaselineItems   = $window.FindName('gridBaselineItems')

$cboFactsShow      = $window.FindName('cboFactsShow')
$btnFactsRefresh   = $window.FindName('btnFactsRefresh')
$txtFactsSummary   = $window.FindName('txtFactsSummary')
$gridHardware      = $window.FindName('gridHardware')
$gridEvents        = $window.FindName('gridEvents')
$gridAgentSettings = $window.FindName('gridAgentSettings')
$gridPower         = $window.FindName('gridPower')
$gridVariables     = $window.FindName('gridVariables')
$gridResource      = $window.FindName('gridResource')

$btnDeploymentsRefresh = $window.FindName('btnDeploymentsRefresh')
$cboDeploymentShow     = $window.FindName('cboDeploymentShow')
$txtDeploymentFilter   = $window.FindName('txtDeploymentFilter')
$chkUserExperience     = $window.FindName('chkUserExperience')
$chkNotInstalled       = $window.FindName('chkNotInstalled')
$chkHideTaskSequence   = $window.FindName('chkHideTaskSequence')
$btnEvalMachine        = $window.FindName('btnEvalMachine')
$btnEvalUser           = $window.FindName('btnEvalUser')
$btnEvalGlobal         = $window.FindName('btnEvalGlobal')
$txtDeploymentSummary  = $window.FindName('txtDeploymentSummary')
$gridDeployedApps      = $window.FindName('gridDeployedApps')
$gridDeployedPrograms  = $window.FindName('gridDeployedPrograms')
$gridProductDetail     = $window.FindName('gridProductDetail')
$txtDeploymentDetail   = $window.FindName('txtDeploymentDetail')

# Context menu items are outside the name scope of the window. A submenu holds its own items.
function Get-PageMenuItem {
    param([Parameter(Mandatory)]$Items, [Parameter(Mandatory)][string]$Name)
    foreach ($item in $Items) {
        if ($item -isnot [System.Windows.Controls.MenuItem]) { continue }
        if ($item.Name -eq $Name) { return $item }
        $found = if ($item.Items.Count -gt 0) { Get-PageMenuItem -Items $item.Items -Name $Name }
        if ($found) { return $found }
    }
}

# What each page has read, and for which device. A page of another device is cleared at the next inspection.
$script:PageData = @{}
$script:PageComputer = ''
$script:PendingLogName = ''

function Get-PageData {
    param([Parameter(Mandatory)][string]$Key)
    $entry = $script:PageData[$Key]
    if ($entry -and $entry.Computer -eq (Get-ActionTargetName)) { return $entry.Data }
    return $null
}

function Set-PageData {
    param([Parameter(Mandatory)][string]$Key, [Parameter(Mandatory)][AllowNull()]$Data)
    $script:PageData[$Key] = @{ Computer = (Get-ActionTargetName); Data = $Data }
}

function Test-PageShown {
    param([Parameter(Mandatory)][string]$View)
    return ($script:ActiveView -eq $View -and -not $script:IsBusy)
}

# Runs one or more module reads in the background. Calls maps a key to a function and its parameters; OnResult gets the
# results with the same keys. A failed read shows a fixed text. The exception text goes to the log file only.
$script:PageReadDone = $null
$script:PageReadFail = $null
$script:PageReadLabel = ''
$script:PageReadComputer = ''
function Start-PageRead {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][hashtable]$Calls,
        [Parameter(Mandatory)][scriptblock]$OnResult,
        [Parameter(Mandatory)][scriptblock]$OnFail
    )
    if ($script:IsBusy) { return }
    $computer = Get-ActionTargetName
    if (-not $computer) {
        Add-LogLine ('{0}: inspect a device first.' -f $Label)
        Set-StatusText 'Inspect a device first. The page reads the inspected device.'
        return
    }
    # A call with NoComputer takes no device name, such as a read of the site only.
    foreach ($key in @($Calls.Keys)) { if (-not $Calls[$key]['NoComputer']) { $Calls[$key].Parameters['ComputerName'] = $computer } }
    $script:PageReadComputer = $computer
    $script:PageReadDone = $OnResult
    $script:PageReadFail = $OnFail
    $script:PageReadLabel = $Label
    Add-LogLine ('{0}: reading from {1}.' -f $Label, $computer)
    Start-BackgroundWork -Title $Title -Step ('Reading from {0}...' -f $computer) -Arguments @{ Calls = $Calls } -Work {
        param($A, $State)
        try {
            $result = @{}
            foreach ($key in @($A.Calls.Keys)) {
                $p = $A.Calls[$key].Parameters
                $result[$key] = & $A.Calls[$key].Function @p
            }
            $State.Result = $result
        }
        catch { $State.ErrorMsg = [string]$_.Exception.Message; if ($_.Exception.Data -and $_.Exception.Data.Contains('RawText')) { $State.ToolMessage = $State.ErrorMsg; $State.ErrorMsg = [string]$_.Exception.Data['RawText'] } }
        finally { $State.Done = $true }
    } -OnDone {
        param($State)
        Update-StatusBarSummary
        # A result of another device than the one on screen is dropped.
        if ((Get-ActionTargetName) -ne $script:PageReadComputer) {
            Add-LogLine ('{0}: the result of {1} is dropped, because another device is on screen.' -f $script:PageReadLabel, $script:PageReadComputer)
            return
        }
        if ($State.ErrorMsg) {
            Write-ErrorLog ('{0}: the read failed: {1}' -f $script:PageReadLabel, $State.ErrorMsg)
            Add-LogLine ('{0}: the read failed. The log file has the reason.' -f $script:PageReadLabel)
            & $script:PageReadFail
            Update-ControlState
            return
        }
        try { & $script:PageReadDone $State.Result }
        catch {
            Write-ErrorLog ('{0}: the result could not be shown: {1}' -f $script:PageReadLabel, $_.Exception.Message)
            Add-LogLine ('{0}: the result could not be shown. The log file has the reason.' -f $script:PageReadLabel)
            & $script:PageReadFail
        }
        Update-ControlState
    }
}

# The problems that a read reports beside its rows go to the log file. The summary says that they are there.
function Write-PageProblem {
    param([Parameter(Mandatory)][string]$Label, $Result)
    if (-not $Result) { return '' }
    $detail = @()
    foreach ($name in 'ProblemDetail', 'Detail') {
        if ($Result.PSObject.Properties[$name]) { $detail += @($Result.$name | Where-Object { $_ }) }
    }
    foreach ($line in $detail) { Write-ErrorLog ('{0}: {1}' -f $Label, $line) }
    $problems = @(if ($Result.PSObject.Properties['Problems']) { $Result.Problems | Where-Object { $_ } })
    foreach ($line in $problems) { Add-LogLine ('{0}: {1}' -f $Label, $line) }
    if ($problems.Count -gt 0) { return ' Some parts were not read. See the activity log.' }
    return ''
}

function Copy-PageText {
    param([Parameter(Mandatory)][string]$Label, [Parameter(Mandatory)][AllowEmptyString()][string]$Text)
    if (-not $Text) { Add-LogLine ('{0}: there is nothing to copy.' -f $Label); return }
    try { [System.Windows.Clipboard]::SetText($Text); Add-LogLine ('{0}: copied to the clipboard.' -f $Label) }
    catch {
        Write-ErrorLog ('{0}: the clipboard is not available: {1}' -f $Label, $_.Exception.Message)
        Add-LogLine ('{0}: the clipboard is in use. Try again.' -f $Label)
    }
}

function ConvertTo-PageJson {
    param([object[]]$Rows)
    if (@($Rows).Count -eq 0) { return '' }
    return (ConvertTo-Json -InputObject @($Rows) -Depth 4)
}

# The module JSON of one row. More rows become a JSON array.
function Join-PageJson {
    param([string[]]$Text)
    $items = @($Text | Where-Object { $_ })
    if ($items.Count -eq 0) { return '' }
    if ($items.Count -eq 1) { return $items[0] }
    return ('[{0}{1}{0}]' -f [Environment]::NewLine, ($items -join (',' + [Environment]::NewLine)))
}

# A menu with a Copy Row as JSON entry only, or with that entry last.
function Register-PageCopyMenu {
    param([Parameter(Mandatory)]$Grid, [Parameter(Mandatory)][string]$ItemName, [Parameter(Mandatory)][string]$Label)
    $item = Get-PageMenuItem -Items $Grid.ContextMenu.Items -Name $ItemName
    $item.Tag = @{ Grid = $Grid; Label = $Label }
    $item.Add_Click({ param($s, $e) Copy-PageText -Label $s.Tag.Label -Text (ConvertTo-PageJson -Rows @($s.Tag.Grid.SelectedItems)) })
    $Grid.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $s -MouseArgs $e } catch { $null = $_ } })
    $Grid.ContextMenu.Tag = @{ Grid = $Grid; Item = $item }
    $Grid.ContextMenu.Add_Opened({
        param($s, $e)
        $has = $s.Tag.Grid.SelectedItems.Count -gt 0
        Set-MenuItemState -Item $s.Tag.Item -Enabled $has -Reason $(if ($has) { 'Copy the selected rows as JSON text.' } else { 'Select a row.' })
    })
}

# The reason why a change cannot start for this selection, or an empty string.
function Get-PageGate {
    param([object[]]$Rows)
    $gate = Get-ActionGateText
    if ($gate) { return $gate }
    if (@($Rows | Where-Object { $_ }).Count -eq 0) { return 'Select a row.' }
    return ''
}

function Set-PageMenuGate {
    param([Parameter(Mandatory)]$Item, [AllowEmptyString()][string]$Why, [Parameter(Mandatory)][string]$Tip)
    if ($Why) { Set-MenuItemState -Item $Item -Enabled $false -Reason $Why }
    else { Set-MenuItemState -Item $Item -Enabled $true -Reason $Tip }
}

# Shows one client log on the Logs page.
function Select-PendingLog {
    $name = $script:PendingLogName
    $script:PendingLogName = ''
    if (-not $name) { return }
    $row = @($gridLogFiles.ItemsSource | Where-Object { $_.Name -eq $name }) | Select-Object -First 1
    if (-not $row) { Add-LogLine ('Logs: {0} is not in the log folder of {1}.' -f $name, $script:LogComputer); return }
    $gridLogFiles.SelectedItem = $row
    $gridLogFiles.ScrollIntoView($row)
}

function Open-ClientLog {
    param([Parameter(Mandatory)][AllowEmptyString()][string]$Name)
    if (-not $Name) { Add-LogLine 'Open log: this row has no client log.'; return }
    if ($script:IsBusy -or -not (Get-ActionTargetName)) { Add-LogLine 'Open log: inspect a device first.'; return }
    Set-ActiveView -View 'Logs'
    $script:PendingLogName = $Name
    if ($script:LogComputer -eq (Get-ActionTargetName) -and @($gridLogFiles.ItemsSource).Count -gt 0) {
        $gridLogFiles.SelectedItem = $null
        Select-PendingLog
    } else {
        Invoke-LogList
    }
}

# === Services ===
function Show-ServiceList {
    $list = Get-PageData -Key 'Services'
    if (-not $list) { return }
    $rows = @(Select-DeviceInspectorService -Service @($list.Services) -Filter ([string]$txtServiceFilter.Text) -ClientRelatedOnly:([bool]$chkServiceClientOnly.IsChecked))
    $gridServices.ItemsSource = $rows
    $txtServiceSummary.Text = ('{0} of {1} services of {2}, read {3}.' -f $rows.Count, @($list.Services).Count, $list.ComputerName, $list.ReadAt)
}

function Clear-ServiceView {
    param([string]$Message = 'Inspect a device, then select List Services.')
    $script:PageData.Remove('Services')
    $gridServices.ItemsSource = @()
    $txtServiceDetail.Text = ''
    $txtServiceSummary.Text = $Message
}

function Invoke-ServiceList {
    Start-PageRead -Label 'Services' -Title 'Listing services' -Calls @{ List = @{ Function = 'Get-DeviceInspectorService'; Parameters = @{} } } -OnResult {
        param($r)
        $list = $r.List
        if (-not $list.Succeeded) {
            $null = Write-PageProblem -Label 'Services' -Result $list
            Clear-ServiceView -Message ([string]$list.Summary)
            return
        }
        Set-PageData -Key 'Services' -Data $list
        Show-ServiceList
        Add-LogLine ('Services: {0} services on {1}.' -f @($list.Services).Count, $list.ComputerName)
    } -OnFail { Clear-ServiceView -Message 'The services were not listed. Check that the device is on and that WinRM is on. The log file has the reason.' }
}

function Invoke-ServiceChange {
    param(
        [Parameter(Mandatory)][ValidateSet('Start', 'Stop', 'Restart', 'Automatic', 'AutomaticDelayedStart', 'Manual', 'Disabled')][string]$Operation,
        [switch]$IncludeDependent
    )
    $rows = @($gridServices.SelectedItems)
    if ($rows.Count -eq 0 -or -not (Get-PageData -Key 'Services')) { Add-LogLine 'Services: select a row of the inspected device.'; return }
    $names = [string[]]@($rows | ForEach-Object { [string]$_.Name })
    $nl = [Environment]::NewLine
    $lines = ($rows | ForEach-Object { '{0} ({1}), now {2}' -f $_.DisplayName, $_.Name, $_.State }) -join $nl
    $after = { param($r, $ctx) if (Test-PageShown -View 'Services') { Invoke-ServiceList } }
    if ($Operation -in 'Start', 'Stop', 'Restart') {
        $title = '{0} services' -f $Operation
        $text = 'The tool sends {0} to these services of the device:' -f $Operation
        if ($IncludeDependent) {
            $title = '{0} services with dependents' -f $Operation
            $text = 'The tool sends {0} to these services and to the running services that need them:' -f $Operation
        }
        $function = 'Invoke-DeviceInspectorServiceAction'
        $parameters = @{ Name = $names; Operation = $Operation; IncludeDependent = [bool]$IncludeDependent }
    } else {
        $label = @{ Automatic = 'Automatic'; AutomaticDelayedStart = 'Automatic (Delayed Start)'; Manual = 'Manual'; Disabled = 'Disabled' }[$Operation]
        $title = 'Change startup type'
        $text = 'The tool sets the startup type {0} on these services of the device:' -f $label
        $function = 'Invoke-DeviceInspectorServiceStartTypeChange'
        $parameters = @{ Name = $names; StartType = $Operation }
    }
    $warnings = @(Get-DeviceInspectorServiceWarning -Name $names -Operation $Operation | Where-Object { $_ })
    $message = $text + $nl + $nl + $lines
    if ($warnings.Count -gt 0) { $message += $nl + $nl + ($warnings -join $nl) }
    Invoke-DeviceAction -Name $title -Function $function -Parameters $parameters -Message $message -Detail @('Services: {0}.' -f ($names -join ', ')) -Context @{ AlwaysRefresh = $true } -AfterRun $after
}

$btnServicesRefresh.Add_Click({ Invoke-ServiceList })
$chkServiceClientOnly.Add_Click({ Show-ServiceList })
$txtServiceFilter.Add_TextChanged({ Show-ServiceList })
$txtServiceFilter.Add_LostKeyboardFocus({
    if ([string]$global:Prefs['ServiceFilter'] -ne [string]$txtServiceFilter.Text) {
        $global:Prefs['ServiceFilter'] = [string]$txtServiceFilter.Text
        Save-DiPreferences -Prefs $global:Prefs
    }
})
$gridServices.Add_SelectionChanged({
    $row = $gridServices.SelectedItem
    $txtServiceDetail.Text = $(if ($row) { ConvertTo-DeviceInspectorServiceDetailText -Service $row } else { '' })
})
$gridServices.Add_MouseDoubleClick({
    param($s, $e)
    if ($gridServices.SelectedItem -and $e.OriginalSource -is [System.Windows.Controls.TextBlock]) { Invoke-ServiceList }
})
$gridServices.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridServices -MouseArgs $e } catch { $null = $_ } })

$menuServiceItems = @{}
foreach ($name in 'menuServiceStart', 'menuServiceStop', 'menuServiceStopDependent', 'menuServiceRestart', 'menuServiceRestartDependent', 'menuServiceStartType', 'menuStartAutomatic', 'menuStartDelayed', 'menuStartManual', 'menuStartDisabled', 'menuServiceCopyPath', 'menuServiceCopyJson') {
    $menuServiceItems[$name] = Get-PageMenuItem -Items $gridServices.ContextMenu.Items -Name $name
}
$gridServices.ContextMenu.Add_Opened({
    $rows = @($gridServices.SelectedItems)
    $why = Get-PageGate -Rows $rows
    Set-PageMenuGate -Item $menuServiceItems.menuServiceStart -Why $why -Tip 'Start the selected services on the device.'
    Set-PageMenuGate -Item $menuServiceItems.menuServiceStop -Why $why -Tip 'Stop the selected services on the device.'
    Set-PageMenuGate -Item $menuServiceItems.menuServiceStopDependent -Why $why -Tip 'Stop the selected services and the running services that need them.'
    Set-PageMenuGate -Item $menuServiceItems.menuServiceRestart -Why $why -Tip 'Stop and start the selected services on the device.'
    Set-PageMenuGate -Item $menuServiceItems.menuServiceRestartDependent -Why $why -Tip 'Restart the selected services and the running services that need them.'
    Set-PageMenuGate -Item $menuServiceItems.menuServiceStartType -Why $why -Tip 'Change the startup type of the selected services.'
    Set-PageMenuGate -Item $menuServiceItems.menuStartAutomatic -Why $why -Tip 'Set the startup type Automatic.'
    Set-PageMenuGate -Item $menuServiceItems.menuStartDelayed -Why $why -Tip 'Set the startup type Automatic (Delayed Start).'
    Set-PageMenuGate -Item $menuServiceItems.menuStartManual -Why $why -Tip 'Set the startup type Manual.'
    Set-PageMenuGate -Item $menuServiceItems.menuStartDisabled -Why $why -Tip 'Set the startup type Disabled.'
    $copy = $(if ($rows.Count -eq 0) { 'Select a row.' } else { '' })
    Set-PageMenuGate -Item $menuServiceItems.menuServiceCopyPath -Why $copy -Tip 'Copy the binary path of the selected service.'
    Set-PageMenuGate -Item $menuServiceItems.menuServiceCopyJson -Why $copy -Tip 'Copy the selected rows as JSON text.'
})
$menuServiceItems.menuServiceStart.Add_Click({ Invoke-ServiceChange -Operation Start })
$menuServiceItems.menuServiceStop.Add_Click({ Invoke-ServiceChange -Operation Stop })
$menuServiceItems.menuServiceStopDependent.Add_Click({ Invoke-ServiceChange -Operation Stop -IncludeDependent })
$menuServiceItems.menuServiceRestart.Add_Click({ Invoke-ServiceChange -Operation Restart })
$menuServiceItems.menuServiceRestartDependent.Add_Click({ Invoke-ServiceChange -Operation Restart -IncludeDependent })
$menuServiceItems.menuStartAutomatic.Add_Click({ Invoke-ServiceChange -Operation Automatic })
$menuServiceItems.menuStartDelayed.Add_Click({ Invoke-ServiceChange -Operation AutomaticDelayedStart })
$menuServiceItems.menuStartManual.Add_Click({ Invoke-ServiceChange -Operation Manual })
$menuServiceItems.menuStartDisabled.Add_Click({ Invoke-ServiceChange -Operation Disabled })
$menuServiceItems.menuServiceCopyPath.Add_Click({ Copy-PageText -Label 'Services' -Text ([string]$gridServices.SelectedItem.PathName) })
$menuServiceItems.menuServiceCopyJson.Add_Click({ Copy-PageText -Label 'Services' -Text (ConvertTo-DeviceInspectorServiceJson -Service @($gridServices.SelectedItems)) })

# === Health ===
function Clear-HealthView {
    param([string]$Message = 'Inspect a device, then select Read Health. The tool repairs nothing.')
    $script:PageData.Remove('Health')
    $gridHealthChecks.ItemsSource = @()
    $gridClientChecks.ItemsSource = @()
    $gridComponents.ItemsSource = @()
    $txtHealthSummary.Text = $Message
}

function Show-HealthList {
    $data = Get-PageData -Key 'Health'
    if (-not $data) { return }
    $health = $data.Health
    $checks = $data.Checks
    $gridHealthChecks.ItemsSource = @($health.Checks)
    $gridClientChecks.ItemsSource = @($checks.Checks)
    $gridComponents.ItemsSource = @($health.Components)
    $parts = @(('{0}: {1}' -f $health.ComputerName, $health.Summary))
    if ($health.EvaluationTime) { $parts += 'Last evaluation: {0}.' -f $health.EvaluationTime }
    if ($health.NotifyOnly) { $parts += 'The client reports problems and does not repair them.' }
    $parts += [string]$checks.Summary
    $txtHealthSummary.Text = @($parts -ne '') -join ' '
}

function Invoke-HealthRead {
    $calls = @{
        Health = @{ Function = 'Get-DeviceInspectorHealth'; Parameters = @{} }
        Checks = @{ Function = 'Get-DeviceInspectorClientCheck'; Parameters = @{} }
    }
    Start-PageRead -Label 'Health' -Title 'Reading client health' -Calls $calls -OnResult {
        param($r)
        $null = Write-PageProblem -Label 'Health' -Result $r.Health
        $null = Write-PageProblem -Label 'Health' -Result $r.Checks
        Set-PageData -Key 'Health' -Data @{ Health = $r.Health; Checks = $r.Checks }
        Show-HealthList
        Add-LogLine ('Health: {0}' -f $r.Health.Summary)
    } -OnFail { Clear-HealthView -Message 'The client health was not read. Check that the device is on and that WinRM is on. The log file has the reason.' }
}

function Update-HealthShow {
    $show = [string]$cboHealthShow.SelectedItem.Tag
    $gridHealthChecks.Visibility = $(if ($show -eq 'Report') { 'Visible' } else { 'Collapsed' })
    $gridClientChecks.Visibility = $(if ($show -eq 'Checks') { 'Visible' } else { 'Collapsed' })
    $gridComponents.Visibility = $(if ($show -eq 'Components') { 'Visible' } else { 'Collapsed' })
}

$btnHealthRefresh.Add_Click({ Invoke-HealthRead })
$cboHealthShow.Add_SelectionChanged({ Update-HealthShow })
Register-PageCopyMenu -Grid $gridClientChecks -ItemName 'menuCheckCopy' -Label 'Client checks'
Register-PageCopyMenu -Grid $gridComponents -ItemName 'menuComponentCopy' -Label 'Components'
$menuHealthCopy = Get-PageMenuItem -Items $gridHealthChecks.ContextMenu.Items -Name 'menuHealthCopy'
$menuHealthLog = Get-PageMenuItem -Items $gridHealthChecks.ContextMenu.Items -Name 'menuHealthLog'
$gridHealthChecks.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridHealthChecks -MouseArgs $e } catch { $null = $_ } })
$gridHealthChecks.ContextMenu.Add_Opened({
    $why = $(if ($gridHealthChecks.SelectedItems.Count -eq 0) { 'Select a row.' } else { '' })
    Set-PageMenuGate -Item $menuHealthCopy -Why $why -Tip 'Copy the selected rows as JSON text.'
    Set-PageMenuGate -Item $menuHealthLog -Why '' -Tip 'Show the client health evaluation log.'
})
$menuHealthCopy.Add_Click({ Copy-PageText -Label 'Health' -Text (ConvertTo-DeviceInspectorHealthJson -Row @($gridHealthChecks.SelectedItems)) })
$menuHealthLog.Add_Click({
    $data = Get-PageData -Key 'Health'
    if ($data) { Open-ClientLog -Name ([string]$data.Health.LogName) }
})

# === Client actions ===
function Initialize-ClientActionList {
    $gridClientActions.ItemsSource = @(Get-DeviceInspectorClientAction | ForEach-Object {
            $_ | Add-Member -NotePropertyName LogText -NotePropertyValue (@($_.LogName) -join ', ') -Force -PassThru
        })
}

function Update-ActionHistory {
    $computer = Get-ActionTargetName
    if (-not $computer) {
        $gridActionHistory.ItemsSource = @()
        $txtActionsSummary.Text = 'Inspect a device, then select an action and select Run Action.'
        return
    }
    try {
        $rows = @(Get-DeviceInspectorClientActionHistory -Path $script:ActionLogPath -ComputerName $computer -Count 20)
        $gridActionHistory.ItemsSource = $rows
        $txtActionsSummary.Text = ('Device: {0}. The history shows {1} runs from the action log of this computer.' -f $computer, $rows.Count)
    } catch {
        Write-ErrorLog ('Client actions: the history could not be read: {0}' -f $_.Exception.Message)
        $gridActionHistory.ItemsSource = @()
        $txtActionsSummary.Text = 'The action log could not be read. The log file has the reason.'
    }
}

function Invoke-ClientActionRun {
    $action = $gridClientActions.SelectedItem
    if (-not $action) { Add-LogLine 'Client actions: select an action.'; return }
    $message = 'The tool runs this action on the device: {0}.' -f $action.Title
    if ($action.Warning) { $message += [Environment]::NewLine + [Environment]::NewLine + $action.Warning }
    Invoke-DeviceAction -Name ([string]$action.Title) -Function 'Invoke-DeviceInspectorClientAction' -Parameters @{ Name = [string]$action.Name } `
        -Message $message -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) Update-ActionHistory }
}

function Open-ClientActionLog {
    $action = $gridClientActions.SelectedItem
    if (-not $action) { Add-LogLine 'Client actions: select an action.'; return }
    Open-ClientLog -Name ([string](@($action.LogName) | Select-Object -First 1))
}

$btnRunClientAction.Add_Click({ Invoke-ClientActionRun })
$btnActionLog.Add_Click({ Open-ClientActionLog })
$btnHistoryRefresh.Add_Click({ Update-ActionHistory })
$gridClientActions.Add_SelectionChanged({ Update-ControlState })
$gridClientActions.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridClientActions -MouseArgs $e } catch { $null = $_ } })
$menuRunClientAction = Get-PageMenuItem -Items $gridClientActions.ContextMenu.Items -Name 'menuRunClientAction'
$menuActionLog = Get-PageMenuItem -Items $gridClientActions.ContextMenu.Items -Name 'menuActionLog'
$gridClientActions.ContextMenu.Add_Opened({
    $action = $gridClientActions.SelectedItem
    Set-PageMenuGate -Item $menuRunClientAction -Why (Get-PageGate -Rows @($action)) -Tip 'Run the selected action on the device.'
    $why = $(if (-not $action -or @($action.LogName).Count -eq 0) { 'This action has no client log.' } elseif (-not (Get-ActionTargetName)) { 'Inspect a device first.' } else { '' })
    Set-PageMenuGate -Item $menuActionLog -Why $why -Tip 'Show the client log of the selected action.'
})
$menuRunClientAction.Add_Click({ Invoke-ClientActionRun })
$menuActionLog.Add_Click({ Open-ClientActionLog })

# === Processes ===
function Show-ProcessList {
    $list = Get-PageData -Key 'Processes'
    if (-not $list) { return }
    $rows = @(Select-DeviceInspectorProcess -Process @($list.Processes) -Text ([string]$txtProcessFilter.Text))
    # The grid shows the start time to the second. StartedAt keeps the exact time that a stop compares.
    foreach ($row in $rows) { $row | Add-Member -NotePropertyName StartedText -NotePropertyValue ([string]$row.StartedAt -replace '\.\d+Z$', 'Z') -Force }
    $gridProcesses.ItemsSource = $rows
    $txtProcessSummary.Text = ('{0} of {1} processes of {2}, read {3}.' -f $rows.Count, $list.Count, $list.ComputerName, $list.ReadAt)
}

function Clear-ProcessView {
    param([string]$Message = 'Inspect a device, then select List Processes.')
    $script:PageData.Remove('Processes')
    $gridProcesses.ItemsSource = @()
    $txtProcessDetail.Text = ''
    $txtProcessSummary.Text = $Message
}

function Invoke-ProcessList {
    Start-PageRead -Label 'Processes' -Title 'Listing processes' -Calls @{ List = @{ Function = 'Get-DeviceInspectorProcessList'; Parameters = @{} } } -OnResult {
        param($r)
        $list = $r.List
        foreach ($p in @($list.Processes)) {
            $memory = $(if ($null -ne $p.WorkingSetBytes) { [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.0} MB', ([double]$p.WorkingSetBytes / 1MB)) } else { '' })
            $p | Add-Member -NotePropertyName MemoryText -NotePropertyValue $memory -Force
            $p | Add-Member -NotePropertyName RecentText -NotePropertyValue $(if ($p.IsRecent) { 'Yes' } else { 'No' }) -Force
        }
        $null = Write-PageProblem -Label 'Processes' -Result $list
        Set-PageData -Key 'Processes' -Data $list
        Show-ProcessList
        Add-LogLine ('Processes: {0} processes on {1}.' -f $list.Count, $list.ComputerName)
    } -OnFail { Clear-ProcessView -Message 'The processes were not listed. Check that the device is on and that WinRM is on. The log file has the reason.' }
}

function Invoke-ProcessStop {
    $row = $gridProcesses.SelectedItem
    if (-not $row -or -not (Get-PageData -Key 'Processes')) { Add-LogLine 'Stop process: select a row of the inspected device.'; return }
    if ($row.ProtectedReason) { Add-LogLine ('Stop process: {0}' -f $row.ProtectedReason); return }
    $nl = [Environment]::NewLine
    $message = 'The tool stops this process on the device. Unsaved work of the process is lost.{0}{0}{1}, process ID {2}, owner {3}{0}{4}' -f $nl, $row.Name, $row.ProcessId, $row.Owner, $row.CommandLine
    Invoke-DeviceAction -Name 'Stop process' -Function 'Invoke-DeviceInspectorProcessStop' `
        -Parameters @{ ProcessId = [long]$row.ProcessId; Name = [string]$row.Name; StartedAt = [string]$row.StartedAt } `
        -Message $message -Detail @('Process: {0}, ID {1}.' -f $row.Name, $row.ProcessId) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Processes') { Invoke-ProcessList } }
}

function Invoke-ProcessStart {
    $command = ([string]$txtRunCommand.Text).Trim()
    if (-not $command) { Add-LogLine 'Start process: enter a command line.'; return }
    # A parameter validation error repeats the value, and that error goes to the action log.
    if ($command -notmatch '^[^\x00-\x1F]{1,8191}\z') { Add-LogLine 'Start process: the command line is too long or holds a tab or another control character.'; return }
    # The action log gets the program only: arguments can hold a password.
    $program = if ($command -match '^"([^"]+)"') { $Matches[1] } else { ($command -split '\s+')[0] }
    $message = ('The tool starts this command line on the device with the account {0}. The program has no window on the desktop of the device.' -f (Get-DeviceInspectorActionAccount)) + [Environment]::NewLine + [Environment]::NewLine + $command
    Invoke-DeviceAction -Name 'Start process' -Function 'Invoke-DeviceInspectorProcessStart' -Parameters @{ CommandLine = $command } `
        -Message $message -Detail @('Program: {0}' -f $program) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Processes') { Invoke-ProcessList } }
}

$btnProcessRefresh.Add_Click({ Invoke-ProcessList })
$txtProcessFilter.Add_TextChanged({ Show-ProcessList })
$gridProcesses.Add_SelectionChanged({
    $row = $gridProcesses.SelectedItem
    $txtProcessDetail.Text = $(if ($row) { ConvertTo-DeviceInspectorProcessDetailText -Process $row } else { '' })
})
$btnStartProcess.Add_Click({ Invoke-ProcessStart })
$gridProcesses.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridProcesses -MouseArgs $e } catch { $null = $_ } })
$menuProcessItems = @{}
foreach ($name in 'menuProcessStop', 'menuProcessCopyCommand', 'menuProcessCopyPath', 'menuProcessCopyJson') {
    $menuProcessItems[$name] = Get-PageMenuItem -Items $gridProcesses.ContextMenu.Items -Name $name
}
$gridProcesses.ContextMenu.Add_Opened({
    $rows = @($gridProcesses.SelectedItems)
    $why = Get-PageGate -Rows $rows
    if (-not $why -and $rows.Count -gt 1) { $why = 'Select one row.' }
    if (-not $why -and $rows[0].ProtectedReason) { $why = [string]$rows[0].ProtectedReason }
    Set-PageMenuGate -Item $menuProcessItems.menuProcessStop -Why $why -Tip 'Stop the selected process on the device.'
    $copy = $(if ($rows.Count -eq 0) { 'Select a row.' } else { '' })
    Set-PageMenuGate -Item $menuProcessItems.menuProcessCopyCommand -Why $copy -Tip 'Copy the command line of the selected process.'
    Set-PageMenuGate -Item $menuProcessItems.menuProcessCopyPath -Why $copy -Tip 'Copy the path of the selected process.'
    Set-PageMenuGate -Item $menuProcessItems.menuProcessCopyJson -Why $copy -Tip 'Copy the selected rows as JSON text.'
})
$menuProcessItems.menuProcessStop.Add_Click({ Invoke-ProcessStop })
$menuProcessItems.menuProcessCopyCommand.Add_Click({ Copy-PageText -Label 'Processes' -Text ([string]$gridProcesses.SelectedItem.CommandLine) })
$menuProcessItems.menuProcessCopyPath.Add_Click({ Copy-PageText -Label 'Processes' -Text ([string]$gridProcesses.SelectedItem.ExecutablePath) })
$menuProcessItems.menuProcessCopyJson.Add_Click({ Copy-PageText -Label 'Processes' -Text (Join-PageJson -Text @($gridProcesses.SelectedItems | ForEach-Object { ConvertTo-DeviceInspectorProcessJson -Process $_ })) })

# === Compliance baselines ===
function Show-BaselineList {
    $list = Get-PageData -Key 'Baselines'
    if (-not $list) { return }
    $rows = @(Select-DeviceInspectorBaseline -Baseline @($list.Baselines) -Filter ([string]$txtBaselineFilter.Text))
    $gridBaselines.ItemsSource = $rows
    # A kept selection raises no event, so the items are set here.
    Show-BaselineItem
    $txtBaselineSummary.Text = ('{0}: {1} baselines, {2} compliant, {3} non-compliant, {4} other.' -f $list.ComputerName, $list.Total, $list.Compliant, $list.NonCompliant, $list.Other)
}

function Clear-BaselineView {
    param([string]$Message = 'Inspect a device, then select List Baselines.')
    $script:PageData.Remove('Baselines')
    $gridBaselines.ItemsSource = @()
    $gridBaselineItems.ItemsSource = @()
    $txtBaselineSummary.Text = $Message
}

function Invoke-BaselineList {
    Start-PageRead -Label 'Baselines' -Title 'Listing compliance baselines' -Calls @{ List = @{ Function = 'Get-DeviceInspectorBaselineList'; Parameters = @{} } } -OnResult {
        param($r)
        $list = $r.List
        $null = Write-PageProblem -Label 'Baselines' -Result $list
        if (-not $list.Read) { Clear-BaselineView -Message ([string]$list.Summary); return }
        foreach ($b in @($list.Baselines)) { $b | Add-Member -NotePropertyName MachineText -NotePropertyValue $(if ($b.IsMachineTarget) { 'Yes' } else { 'No' }) -Force }
        Set-PageData -Key 'Baselines' -Data $list
        Show-BaselineList
        Add-LogLine ('Baselines: {0}' -f $list.Summary)
    } -OnFail { Clear-BaselineView -Message 'The baselines were not listed. Check that the device is on and that WinRM is on. The log file has the reason.' }
}

function Show-BaselineItem {
    $row = $gridBaselines.SelectedItem
    if (-not $row) { $gridBaselineItems.ItemsSource = @(); return }
    $report = ConvertFrom-DeviceInspectorComplianceReport -Report ([string]$row.Report)
    if (-not $report.Read) {
        $gridBaselineItems.ItemsSource = @()
        Add-LogLine ('Baselines: {0}: {1}' -f $row.DisplayName, $report.Summary)
        return
    }
    $gridBaselineItems.ItemsSource = @(ConvertTo-DeviceInspectorConfigItemRow -Report $report)
}

function Invoke-BaselineEvaluation {
    $rows = @($gridBaselines.SelectedItems)
    if ($rows.Count -eq 0 -or -not (Get-PageData -Key 'Baselines')) { Add-LogLine 'Evaluate baselines: select a row of the inspected device.'; return }
    $nl = [Environment]::NewLine
    $message = 'The client on the device evaluates these baselines now. A baseline with remediation can change the device.' + $nl + $nl + (($rows | ForEach-Object { '{0}, version {1}, device target {2}' -f $_.DisplayName, $_.Version, $_.MachineText }) -join $nl)
    Invoke-DeviceAction -Name 'Evaluate compliance baselines' -Function 'Invoke-DeviceInspectorBaselineEvaluation' `
        -Parameters @{ Baseline = [object[]]@($rows | ForEach-Object { [pscustomobject]@{ Name = [string]$_.Name; Version = [string]$_.Version; IsMachineTarget = [bool]$_.IsMachineTarget } }) } -Message $message `
        -Detail @('Baselines: {0}.' -f (@($rows | ForEach-Object { [string]$_.DisplayName }) -join ', ')) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Baselines') { Invoke-BaselineList } }
}

$btnBaselineRefresh.Add_Click({ Invoke-BaselineList })
$btnBaselineEvaluate.Add_Click({ Invoke-BaselineEvaluation })
$txtBaselineFilter.Add_TextChanged({ Show-BaselineList })
$gridBaselines.Add_SelectionChanged({ Show-BaselineItem; Update-ControlState })
$gridBaselines.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridBaselines -MouseArgs $e } catch { $null = $_ } })
$menuBaselineEvaluate = Get-PageMenuItem -Items $gridBaselines.ContextMenu.Items -Name 'menuBaselineEvaluate'
$menuBaselineCopy = Get-PageMenuItem -Items $gridBaselines.ContextMenu.Items -Name 'menuBaselineCopy'
$gridBaselines.ContextMenu.Add_Opened({
    $rows = @($gridBaselines.SelectedItems)
    Set-PageMenuGate -Item $menuBaselineEvaluate -Why (Get-PageGate -Rows $rows) -Tip 'Evaluate the selected baselines on the device.'
    Set-PageMenuGate -Item $menuBaselineCopy -Why $(if ($rows.Count -eq 0) { 'Select a row.' } else { '' }) -Tip 'Copy the selected rows as JSON text.'
})
$menuBaselineEvaluate.Add_Click({ Invoke-BaselineEvaluation })
$menuBaselineCopy.Add_Click({ Copy-PageText -Label 'Baselines' -Text (Join-PageJson -Text @($gridBaselines.SelectedItems | ForEach-Object { ConvertTo-DeviceInspectorBaselineJson -Baseline $_ })) })

# === Device facts ===
function Get-FactKind {
    return [string]$cboFactsShow.SelectedItem.Tag
}

function Get-FactGrid {
    param([Parameter(Mandatory)][string]$Kind)
    return @{ Hardware = $gridHardware; Events = $gridEvents; Agent = $gridAgentSettings; Power = $gridPower; Variables = $gridVariables; Resource = $gridResource }[$Kind]
}

function Show-FactList {
    $kind = Get-FactKind
    foreach ($k in 'Hardware', 'Events', 'Agent', 'Power', 'Variables', 'Resource') { (Get-FactGrid -Kind $k).Visibility = $(if ($k -eq $kind) { 'Visible' } else { 'Collapsed' }) }
    $data = Get-PageData -Key ('Facts' + $kind)
    if (-not $data) {
        (Get-FactGrid -Kind $kind).ItemsSource = @()
        $txtFactsSummary.Text = $(if (Get-ActionTargetName) { 'Select Read Details to read this part from {0}.' -f (Get-ActionTargetName) } else { 'Inspect a device, then select Read Details.' })
        return
    }
    (Get-FactGrid -Kind $kind).ItemsSource = @($data.Rows)
    $txtFactsSummary.Text = $data.Summary
}

function Clear-FactView {
    param([string]$Message = '')
    foreach ($k in 'Hardware', 'Events', 'Agent', 'Power', 'Variables', 'Resource') {
        $script:PageData.Remove('Facts' + $k)
        (Get-FactGrid -Kind $k).ItemsSource = @()
    }
    Show-FactList
    if ($Message) { $txtFactsSummary.Text = $Message }
}

function Set-FactData {
    param([Parameter(Mandatory)][string]$Kind, [AllowEmptyCollection()][object[]]$Rows, [Parameter(Mandatory)][string]$Summary, $Result)
    $Summary += Write-PageProblem -Label 'Device details' -Result $Result
    Set-PageData -Key ('Facts' + $Kind) -Data @{ Rows = @($Rows); Summary = $Summary }
    Show-FactList
    Add-LogLine ('Device details: {0}' -f $Summary)
}

$script:FactReadKind = ''
function Invoke-FactRead {
    $kind = Get-FactKind
    $script:FactReadKind = $kind
    $function = @{ Hardware = 'Get-DeviceInspectorHardwareFact'; Events = 'Get-DeviceInspectorClientEvent'; Agent = 'Get-DeviceInspectorAgentSetting'; Power = 'Get-DeviceInspectorPowerSetting'; Variables = 'Get-DeviceInspectorCollectionVariable'; Resource = 'Get-DeviceInspectorResourceRecord' }[$kind]
    $parameters = @{}
    if ($kind -eq 'Variables' -and $script:Inspection -and $script:Inspection.SiteServer) {
        $parameters['SiteServer'] = [string]$script:Inspection.SiteServer
        $parameters['SiteCode'] = [string]$script:Inspection.SiteCode
    }
    if ($kind -eq 'Resource') {
        if (-not $script:Inspection -or -not $script:Inspection.SiteServer) { Add-LogLine 'Device details: the discovery data needs an inspection with an SMS Provider.'; return }
        $parameters['SiteServer'] = [string]$script:Inspection.SiteServer
        $parameters['SiteCode'] = [string]$script:Inspection.SiteCode
    }
    Start-PageRead -Label 'Device details' -Title 'Reading device details' -Calls @{ Fact = @{ Function = $function; Parameters = $parameters } } -OnResult {
        param($r)
        $fact = $r.Fact
        $computer = Get-ActionTargetName
        switch ($script:FactReadKind) {
            'Hardware' { $rows = @(ConvertTo-DeviceInspectorHardwareRow -Fact $fact); Set-FactData -Kind 'Hardware' -Rows $rows -Summary ('Hardware of {0}.' -f $computer) -Result $fact }
            'Events' { $rows = @($fact.Events); Set-FactData -Kind 'Events' -Rows $rows -Summary ('{0} of {1} matching client events of {2}.' -f $rows.Count, $fact.MatchCount, $computer) -Result $fact }
            'Agent' { $rows = @(ConvertTo-DeviceInspectorAgentSettingRow -Setting $fact); Set-FactData -Kind 'Agent' -Rows $rows -Summary ('Client agent settings of {0}.' -f $computer) -Result $fact }
            'Power' { $rows = @($fact.Settings); Set-FactData -Kind 'Power' -Rows $rows -Summary ('{0} settings in the power plan {1} of {2}.' -f $rows.Count, $fact.PlanName, $computer) -Result $fact }
            'Resource' {
                $rows = @(ConvertTo-DeviceInspectorResourceRow -Record $fact)
                $text = @{ Found = '{0} values of the discovery data of {1}.'; NotFound = 'The site has no discovery data of {1}.' }[[string]$fact.State]
                if (-not $text) { $text = 'The discovery data of {1} was not read.' }
                Set-FactData -Kind 'Resource' -Rows $rows -Summary ($text -f $rows.Count, $computer) -Result $fact
            }
            'Variables' {
                $rows = @($fact.Variables)
                foreach ($v in $rows) { $v | Add-Member -NotePropertyName OnDeviceText -NotePropertyValue $(if ($v.OnDevice) { 'Yes' } else { 'No' }) -Force }
                Set-FactData -Kind 'Variables' -Rows $rows -Summary ('{0} collection variables of {1}.' -f $rows.Count, $computer) -Result $fact
            }
        }
    } -OnFail { Clear-FactView -Message 'The details were not read. Check that the device is on and that WinRM is on. The log file has the reason.' }
}

function Invoke-AgentSettingChange {
    $row = $gridAgentSettings.SelectedItem
    if (-not $row -or -not $row.ChangeName -or -not (Get-PageData -Key 'FactsAgent')) { Add-LogLine 'Change agent setting: select a setting that can be changed.'; return }
    $current = $(if ($row.Value -eq 'Not read') { '' } elseif ($row.ChangeName -eq 'AutoAssignment') { $(if ($row.Value -eq 'Yes') { 'True' } else { 'False' }) } else { [string]$row.Value })
    $hint = $(if ($row.ChangeName -eq 'AutoAssignment') { 'Enter True or False.' } else { '' })
    $answer = Show-ValueDialog -Title 'Change agent setting' -Prompt ('New value of {0}. {1}' -f $row.Name, $hint) -Value $current -CheckText 'Restart SMS Agent Host'
    if (-not $answer) { return }
    Invoke-DeviceAction -Name 'Change agent setting' -Function 'Set-DeviceInspectorAgentSetting' `
        -Parameters @{ Name = [string]$row.ChangeName; Value = [string]$answer.Value; RestartAgent = [bool]$answer.Checked } `
        -Message ('The tool writes this value on the device.{0}{0}{1}: {2}{3}' -f [Environment]::NewLine, $row.Name, $answer.Value, $(if ($answer.Checked) { [Environment]::NewLine + 'Then it restarts the SMS Agent Host service.' } else { '' })) `
        -Detail @('Agent setting {0}: {1}' -f $row.ChangeName, $answer.Value) `
        -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Device Details') { $cboFactsShow.SelectedIndex = 2; Invoke-FactRead } }
}

$btnFactsRefresh.Add_Click({ Invoke-FactRead })
$cboFactsShow.Add_SelectionChanged({ Show-FactList })
Register-PageCopyMenu -Grid $gridHardware -ItemName 'menuHardwareCopy' -Label 'Hardware'
Register-PageCopyMenu -Grid $gridEvents -ItemName 'menuEventCopy' -Label 'Client events'
Register-PageCopyMenu -Grid $gridPower -ItemName 'menuPowerCopy' -Label 'Power settings'
Register-PageCopyMenu -Grid $gridVariables -ItemName 'menuVariableCopy' -Label 'Collection variables'
Register-PageCopyMenu -Grid $gridResource -ItemName 'menuResourceCopy' -Label 'Discovery data'
$menuSettingChange = Get-PageMenuItem -Items $gridAgentSettings.ContextMenu.Items -Name 'menuSettingChange'
$menuSettingOpen = Get-PageMenuItem -Items $gridAgentSettings.ContextMenu.Items -Name 'menuSettingOpen'
$menuSettingCopy = Get-PageMenuItem -Items $gridAgentSettings.ContextMenu.Items -Name 'menuSettingCopy'
$gridAgentSettings.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridAgentSettings -MouseArgs $e } catch { $null = $_ } })
$gridAgentSettings.ContextMenu.Add_Opened({
    $row = $gridAgentSettings.SelectedItem
    $why = Get-PageGate -Rows @($row)
    if (-not $why -and -not $row.ChangeName) { $why = 'The tool does not change this setting.' }
    Set-PageMenuGate -Item $menuSettingChange -Why $why -Tip 'Write a new value of the selected setting on the device.'
    Set-PageMenuGate -Item $menuSettingOpen -Why $(if (-not $row -or -not $row.Folder) { 'This setting is not a folder.' } else { '' }) -Tip 'Open the folder of the device in File Explorer.'
    Set-PageMenuGate -Item $menuSettingCopy -Why $(if (-not $row) { 'Select a row.' } else { '' }) -Tip 'Copy the value of the selected setting.'
})
$menuSettingChange.Add_Click({ Invoke-AgentSettingChange })
$menuSettingCopy.Add_Click({ Copy-PageText -Label 'Client agent settings' -Text ([string]$gridAgentSettings.SelectedItem.Value) })
$menuSettingOpen.Add_Click({
    $folder = [string]$gridAgentSettings.SelectedItem.Folder
    if (-not $folder) { return }
    try { Invoke-Item -LiteralPath $folder -ErrorAction Stop; Add-LogLine ('Opened the folder {0}.' -f $folder) }
    catch {
        Write-ErrorLog ('The folder {0} cannot be opened: {1}' -f $folder, $_.Exception.Message)
        Add-LogLine ('The folder {0} cannot be opened. Check your rights on the device.' -f $folder)
    }
})

# === Deployments ===
function Get-DeploymentKind {
    return [string]$cboDeploymentShow.SelectedItem.Tag
}

function Get-DeploymentGrid {
    param([Parameter(Mandatory)][string]$Kind)
    return @{ Applications = $gridDeployedApps; Programs = $gridDeployedPrograms; Products = $gridProductDetail }[$Kind]
}

function Show-DeploymentDetail {
    $kind = Get-DeploymentKind
    $row = (Get-DeploymentGrid -Kind $kind).SelectedItem
    $text = ''
    if ($row) {
        $text = switch ($kind) {
            'Applications' { ConvertTo-DeviceInspectorApplicationDetailText -Application $row }
            'Programs'     { ConvertTo-DeviceInspectorProgramDetailText -Program $row }
            'Products'     { ConvertTo-DeviceInspectorProductDetailText -Product $row }
        }
    }
    $txtDeploymentDetail.Text = [string]$text
}

function Show-DeploymentList {
    $kind = Get-DeploymentKind
    foreach ($k in 'Applications', 'Programs', 'Products') { (Get-DeploymentGrid -Kind $k).Visibility = $(if ($k -eq $kind) { 'Visible' } else { 'Collapsed' }) }
    $chkUserExperience.Visibility = $(if ($kind -eq 'Applications') { 'Visible' } else { 'Collapsed' })
    $chkNotInstalled.Visibility = $(if ($kind -eq 'Products') { 'Collapsed' } else { 'Visible' })
    $chkHideTaskSequence.Visibility = $(if ($kind -eq 'Programs') { 'Visible' } else { 'Collapsed' })
    $txtDeploymentDetail.Text = ''
    $data = Get-PageData -Key ('Deployments' + $kind)
    if (-not $data) {
        (Get-DeploymentGrid -Kind $kind).ItemsSource = @()
        $txtDeploymentSummary.Text = $(if (Get-ActionTargetName) { 'Select List Deployments to read this kind from {0}.' -f (Get-ActionTargetName) } else { 'Inspect a device, then select List Deployments.' })
        return
    }
    $all = @($data.Rows)
    $rows = @()
    if ($all.Count -gt 0) {
        $rows = @(Select-DeviceInspectorDeployment -InputObject $all -Filter ([string]$txtDeploymentFilter.Text) `
                -UserExperienceOnly:($kind -eq 'Applications' -and [bool]$chkUserExperience.IsChecked) `
                -NotInstalledOnly:($kind -ne 'Products' -and [bool]$chkNotInstalled.IsChecked) `
                -HideTaskSequence:($kind -eq 'Programs' -and [bool]$chkHideTaskSequence.IsChecked))
    }
    (Get-DeploymentGrid -Kind $kind).ItemsSource = $rows
    # A grid keeps its selected row when the new list holds it, and then it reports no selection change.
    Show-DeploymentDetail
    $txtDeploymentSummary.Text = ('{0} of {1} rows of {2}.{3}' -f $rows.Count, $all.Count, (Get-ActionTargetName), $data.Note)
}

function Clear-DeploymentView {
    param([string]$Message = '')
    foreach ($k in 'Applications', 'Programs', 'Products') {
        $script:PageData.Remove('Deployments' + $k)
        (Get-DeploymentGrid -Kind $k).ItemsSource = @()
    }
    Show-DeploymentList
    if ($Message) { $txtDeploymentSummary.Text = $Message }
}

$script:DeploymentReadKind = ''
$script:DeploymentFailText = 'The deployments were not listed. Check that the device is on, that WinRM is on and that the client is installed. The log file has the reason.'
function Invoke-DeploymentList {
    $kind = Get-DeploymentKind
    $script:DeploymentReadKind = $kind
    $function = @{ Applications = 'Get-DeviceInspectorDeployedApplication'; Programs = 'Get-DeviceInspectorDeployedProgram'; Products = 'Get-DeviceInspectorInstalledProductDetail' }[$kind]
    Start-PageRead -Label 'Deployments' -Title 'Listing deployments' -Calls @{ List = @{ Function = $function; Parameters = @{} } } -OnResult {
        param($r)
        $list = $r.List
        $rows = @($list.Items | Where-Object { $_ })
        foreach ($row in $rows) {
            switch ($script:DeploymentReadKind) {
                'Applications' { $row | Add-Member -NotePropertyName MachineText -NotePropertyValue $(if ($row.IsMachineTarget) { 'Yes' } else { 'No' }) -Force }
                'Programs' {
                    $row | Add-Member -NotePropertyName RequiredText -NotePropertyValue $(if ($row.IsRequired) { 'Yes' } else { 'No' }) -Force
                    $row | Add-Member -NotePropertyName RestartText -NotePropertyValue $(if ($row.RestartRequired) { 'Yes' } else { 'No' }) -Force
                }
                'Products' {
                    $size = $(if ($row.EstimatedSizeKB) { [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0:0.0} MB', ([double]$row.EstimatedSizeKB / 1024.0)) } else { '' })
                    $row | Add-Member -NotePropertyName SizeText -NotePropertyValue $size -Force
                }
            }
        }
        $note = Write-PageProblem -Label 'Deployments' -Result $list
        if ($rows.Count -eq 0 -and $note) { Clear-DeploymentView -Message $script:DeploymentFailText; return }
        Set-PageData -Key ('Deployments' + $script:DeploymentReadKind) -Data @{ Rows = $rows; Note = $note }
        Show-DeploymentList
        Add-LogLine ('Deployments: {0} rows of the kind {1} on {2}.' -f $rows.Count, $script:DeploymentReadKind, (Get-ActionTargetName))
    } -OnFail { Clear-DeploymentView -Message $script:DeploymentFailText }
}

$script:DeploymentAfterRun = { param($r, $ctx) if (Test-PageShown -View 'Deployments') { Invoke-DeploymentList } }

function Invoke-ApplicationDeploymentAction {
    param([Parameter(Mandatory)][ValidateSet('Install', 'Uninstall', 'Repair', 'Cancel')][string]$Operation)
    $rows = @($gridDeployedApps.SelectedItems)
    if ($rows.Count -eq 0 -or -not (Get-PageData -Key 'DeploymentsApplications')) { Add-LogLine 'Deployments: select a row of the inspected device.'; return }
    foreach ($row in $rows) {
        $why = Get-DeviceInspectorApplicationActionBlock -Application $row -Operation $Operation
        if ($why) { Add-LogLine ('Deployments: {0}' -f $why); return }
    }
    $nl = [Environment]::NewLine
    $list = ($rows | ForEach-Object { '{0} {1}' -f $_.Name, $_.SoftwareVersion }) -join $nl
    $verb = @{ Install = 'installs'; Uninstall = 'uninstalls'; Repair = 'repairs'; Cancel = 'cancels the pending job of' }[$Operation]
    Invoke-DeviceAction -Name ('{0} deployed applications' -f $Operation) -Function 'Invoke-DeviceInspectorDeploymentAction' `
        -Parameters @{ Operation = $Operation; ApplicationId = [string[]]@($rows | ForEach-Object { [string]$_.Id }) } `
        -Message ('The client on the device {0} these applications. The device can restart, as the deployment sets.{1}{1}{2}' -f $verb, $nl, $list) `
        -Detail @('Applications: {0}.' -f (@($rows | ForEach-Object { [string]$_.Name }) -join ', ')) -Context @{ AlwaysRefresh = $true } -AfterRun $script:DeploymentAfterRun
}

# The reason why a program action cannot start for this row, or an empty string.
function Get-ProgramBlock {
    param($Row, [switch]$Policy)
    $why = Get-PageGate -Rows @($Row)
    if ($why) { return $why }
    if ([string]$Row.PackageID -notmatch '^[A-Za-z0-9]{8}$' -or -not $Row.ProgramID) { return 'This row has no package ID and program ID.' }
    if ($Policy -and [string]$Row.AdvertisementID -notmatch '^[A-Za-z0-9]{8}$') { return 'This row has no deployment ID.' }
    return ''
}

function Invoke-ProgramRerun {
    $row = $gridDeployedPrograms.SelectedItem
    if (-not $row -or -not (Get-PageData -Key 'DeploymentsPrograms')) { Add-LogLine 'Deployments: select a row of the inspected device.'; return }
    $why = Get-ProgramBlock -Row $row
    if ($why) { Add-LogLine ('Deployments: {0}' -f $why); return }
    Invoke-DeviceAction -Name 'Run deployment again' -Function 'Invoke-DeviceInspectorProgramRerun' `
        -Parameters @{ PackageId = [string]$row.PackageID; ProgramId = [string]$row.ProgramID } `
        -Message ('The client on the device runs this deployment again. The program can change the device and restart it.{0}{0}{1} ({2}, {3})' -f [Environment]::NewLine, $row.Name, $row.PackageID, $row.ProgramID) `
        -Detail @('Deployment: {0}, package {1}, program {2}.' -f $row.Name, $row.PackageID, $row.ProgramID) -Context @{ AlwaysRefresh = $true } -AfterRun $script:DeploymentAfterRun
}

function Invoke-ProgramPolicyChange {
    $row = $gridDeployedPrograms.SelectedItem
    if (-not $row -or -not (Get-PageData -Key 'DeploymentsPrograms')) { Add-LogLine 'Deployments: select a row of the inspected device.'; return }
    $why = Get-ProgramBlock -Row $row -Policy
    if ($why) { Add-LogLine ('Deployments: {0}' -f $why); return }
    $answer = Show-ValueDialog -Title 'Edit policy value' -Prompt ('New value of the property of {0}. The next machine policy from the site replaces it.' -f $row.Name) `
        -Value '' -Choices @('ADV_MandatoryAssignments', 'ADV_RepeatRunBehavior', 'ADV_RetryCount', 'ADV_RetryInterval')
    if (-not $answer) { return }
    Invoke-DeviceAction -Name 'Change deployment policy value' -Function 'Set-DeviceInspectorDeploymentPolicyValue' `
        -Parameters @{ AdvertisementId = [string]$row.AdvertisementID; PackageId = [string]$row.PackageID; ProgramId = [string]$row.ProgramID; PropertyName = [string]$answer.Choice; Value = [string]$answer.Value } `
        -Message ('The tool writes this value in the local policy of the deployment on the device. The next machine policy from the site replaces it.{0}{0}{1}{0}{2}: {3}' -f [Environment]::NewLine, $row.Name, $answer.Choice, $answer.Value) `
        -Detail @('Deployment {0}: {1} = {2}' -f $row.AdvertisementID, $answer.Choice, $answer.Value) -Context @{ AlwaysRefresh = $true } -AfterRun $script:DeploymentAfterRun
}

function Invoke-ApplicationCycle {
    param([Parameter(Mandatory)][ValidateSet('MachinePolicy', 'UserPolicy', 'GlobalEvaluation')][string]$Cycle)
    $label = @{ MachinePolicy = 'Machine policy evaluation'; UserPolicy = 'User policy evaluation'; GlobalEvaluation = 'Global evaluation' }[$Cycle]
    Invoke-DeviceAction -Name $label -Function 'Invoke-DeviceInspectorApplicationEvaluation' -Parameters @{ Cycle = $Cycle } `
        -Message ('The client on the device runs the application manager action for {0}. A required deployment can start.' -f $label.ToLowerInvariant())
}

$btnDeploymentsRefresh.Add_Click({ Invoke-DeploymentList })
$cboDeploymentShow.Add_SelectionChanged({ Show-DeploymentList })
$txtDeploymentFilter.Add_TextChanged({ Show-DeploymentList })
$chkUserExperience.Add_Click({ Show-DeploymentList })
$chkNotInstalled.Add_Click({ Show-DeploymentList })
$chkHideTaskSequence.Add_Click({
    $global:Prefs['HideTaskSequence'] = [bool]$chkHideTaskSequence.IsChecked
    Save-DiPreferences -Prefs $global:Prefs
    Show-DeploymentList
})
$btnEvalMachine.Add_Click({ Invoke-ApplicationCycle -Cycle MachinePolicy })
$btnEvalUser.Add_Click({ Invoke-ApplicationCycle -Cycle UserPolicy })
$btnEvalGlobal.Add_Click({ Invoke-ApplicationCycle -Cycle GlobalEvaluation })
foreach ($grid in $gridDeployedApps, $gridDeployedPrograms, $gridProductDetail) {
    $grid.Add_SelectionChanged({ Show-DeploymentDetail })
}

$menuAppItems = @{}
foreach ($name in 'menuAppInstall', 'menuAppUninstall', 'menuAppRepair', 'menuAppCancel', 'menuAppCopy', 'menuAppLogs') {
    $menuAppItems[$name] = Get-PageMenuItem -Items $gridDeployedApps.ContextMenu.Items -Name $name
}
$gridDeployedApps.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridDeployedApps -MouseArgs $e } catch { $null = $_ } })
$gridDeployedApps.ContextMenu.Add_Opened({
    $rows = @($gridDeployedApps.SelectedItems)
    $gate = Get-PageGate -Rows $rows
    foreach ($operation in 'Install', 'Uninstall', 'Repair', 'Cancel') {
        $why = $gate
        if (-not $why) { $why = [string](@($rows | ForEach-Object { Get-DeviceInspectorApplicationActionBlock -Application $_ -Operation $operation } | Where-Object { $_ }) | Select-Object -First 1) }
        $tip = @{ Install = 'Install the selected applications on the device.'; Uninstall = 'Uninstall the selected applications from the device.'; Repair = 'Repair the selected applications on the device.'; Cancel = 'Cancel the pending job of the selected applications.' }[$operation]
        Set-PageMenuGate -Item $menuAppItems['menuApp' + $operation] -Why $why -Tip $tip
    }
    Set-PageMenuGate -Item $menuAppItems.menuAppCopy -Why $(if ($rows.Count -eq 0) { 'Select a row.' } else { '' }) -Tip 'Copy the selected rows as JSON text.'
    Set-PageMenuGate -Item $menuAppItems.menuAppLogs -Why '' -Tip 'Show a client log of this kind of deployment.'
})
$menuAppItems.menuAppInstall.Add_Click({ Invoke-ApplicationDeploymentAction -Operation Install })
$menuAppItems.menuAppUninstall.Add_Click({ Invoke-ApplicationDeploymentAction -Operation Uninstall })
$menuAppItems.menuAppRepair.Add_Click({ Invoke-ApplicationDeploymentAction -Operation Repair })
$menuAppItems.menuAppCancel.Add_Click({ Invoke-ApplicationDeploymentAction -Operation Cancel })
$menuAppItems.menuAppCopy.Add_Click({ Copy-PageText -Label 'Deployments' -Text (ConvertTo-PageJson -Rows @($gridDeployedApps.SelectedItems | Select-Object -Property * -ExcludeProperty Icon)) })

$menuProgramItems = @{}
foreach ($name in 'menuProgramRerun', 'menuProgramPolicy', 'menuProgramCopy', 'menuProgramLogs') {
    $menuProgramItems[$name] = Get-PageMenuItem -Items $gridDeployedPrograms.ContextMenu.Items -Name $name
}
$gridDeployedPrograms.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $gridDeployedPrograms -MouseArgs $e } catch { $null = $_ } })
$gridDeployedPrograms.ContextMenu.Add_Opened({
    $row = $gridDeployedPrograms.SelectedItem
    Set-PageMenuGate -Item $menuProgramItems.menuProgramRerun -Why (Get-ProgramBlock -Row $row) -Tip 'Run the selected program or task sequence on the device again.'
    Set-PageMenuGate -Item $menuProgramItems.menuProgramPolicy -Why (Get-ProgramBlock -Row $row -Policy) -Tip 'Change one value of the deployment in the local policy of the device.'
    Set-PageMenuGate -Item $menuProgramItems.menuProgramCopy -Why $(if (-not $row) { 'Select a row.' } else { '' }) -Tip 'Copy the selected rows as JSON text.'
    Set-PageMenuGate -Item $menuProgramItems.menuProgramLogs -Why '' -Tip 'Show a client log of this kind of deployment.'
})
$menuProgramItems.menuProgramRerun.Add_Click({ Invoke-ProgramRerun })
$menuProgramItems.menuProgramPolicy.Add_Click({ Invoke-ProgramPolicyChange })
$menuProgramItems.menuProgramCopy.Add_Click({ Copy-PageText -Label 'Deployments' -Text (ConvertTo-PageJson -Rows @($gridDeployedPrograms.SelectedItems)) })
Register-PageCopyMenu -Grid $gridProductDetail -ItemName 'menuProductCopy' -Label 'Installed software'

# The log entries of both Open Log submenus. The header of each entry is the log name.
foreach ($pair in @(@{ Parent = $menuAppItems.menuAppLogs }, @{ Parent = $menuProgramItems.menuProgramLogs })) {
    foreach ($item in @($pair.Parent.Items)) {
        $item.IsEnabled = $true
        $item.Add_Click({ param($s, $e) Open-ClientLog -Name ([string]$s.Header) })
    }
}

# === All pages ===
# A page shows one device. The inspection of another device clears it.
function Clear-PageView {
    param([Parameter(Mandatory)][string]$ComputerName)
    # The device name decides, not the page data: a failed read leaves a text and no data.
    if ($script:PageComputer -ne $ComputerName) {
        $script:PageComputer = $ComputerName
        $script:PendingLogName = ''
        Clear-ServiceView
        Clear-HealthView
        Clear-ProcessView
        Clear-BaselineView
        Clear-FactView
        Clear-DeploymentView
        Clear-ToolPageView
        Clear-AdminPageView
    }
    Show-FactList
    Show-DeploymentList
    Update-ActionHistory
}

function Update-PageControlState {
    $idle = -not $script:IsBusy
    $has = [bool]$script:Inspection
    foreach ($button in $btnServicesRefresh, $btnHealthRefresh, $btnProcessRefresh, $btnBaselineRefresh, $btnFactsRefresh, $btnDeploymentsRefresh, $btnHistoryRefresh) { $button.IsEnabled = $idle -and $has }
    foreach ($control in $cboHealthShow, $cboFactsShow, $cboDeploymentShow) { $control.IsEnabled = $idle }
    Update-AdminControlState
    $ready = Test-DeviceActionReady
    $reason = Get-DeviceInspectorRunBlock -Run @($script:RunList) -ComputerName (Get-ActionTargetName) -ResourceId (Get-ActionTargetResourceId)
    $action = $gridClientActions.SelectedItem
    $btnActionLog.IsEnabled = $idle -and $has -and [bool]($action -and @($action.LogName).Count -gt 0)
    $btnRunClientAction.IsEnabled = $ready -and [bool]$action
    $btnBaselineEvaluate.IsEnabled = $ready -and $gridBaselines.SelectedItems.Count -gt 0
    foreach ($button in $btnStartProcess, $btnEvalMachine, $btnEvalUser, $btnEvalGlobal) { $button.IsEnabled = $ready }
    foreach ($button in $btnRunClientAction, $btnStartProcess, $btnBaselineEvaluate, $btnEvalMachine, $btnEvalUser, $btnEvalGlobal) { Set-RunTooltip -Button $button -Reason $reason }
    Update-ToolPageControlState
}

$btnViewServices.Add_Click({ Set-ActiveView -View 'Services' })
$btnViewHealth.Add_Click({ Set-ActiveView -View 'Health' })
$btnViewActions.Add_Click({ Set-ActiveView -View 'Client Actions'; Update-ActionHistory })
$btnViewProcesses.Add_Click({ Set-ActiveView -View 'Processes' })
$btnViewBaselines.Add_Click({ Set-ActiveView -View 'Baselines' })
$btnViewFacts.Add_Click({ Set-ActiveView -View 'Device Details' })
$btnViewDeployments.Add_Click({ Set-ActiveView -View 'Deployments' })

$txtServiceFilter.Text = [string]$global:Prefs['ServiceFilter']
$chkHideTaskSequence.IsChecked = [bool]$global:Prefs['HideTaskSequence']
Initialize-ClientActionList
Show-DeploymentList
