#Requires -Version 5.1
# The window pages of client maintenance, device lookup and collections, scripts, the action catalog, remote and admin
# tools, the workstation report and event monitoring (steps P20 to P26). start-deviceinspector.ps1 dot-sources this file
# after DeviceInspector.Pages.ps1, so the file uses the controls, the state and the functions of both. Reads run in the
# background. A result of another device than the one on screen is dropped. Every change goes through
# Invoke-DeviceAction: Enable Actions, the confirmation with the device count, the dry run and the action log. An action
# of selected rows takes exactly the selected rows. No page has a field for a credential.

[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidGlobalVars', '', Justification='$global:Prefs belongs to start-deviceinspector.ps1.')]
[Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', '', Justification='WPF event handler scriptblocks bind positional sender and args.')]
param()

foreach ($name in @(
        'viewMaintenance', 'viewLookup', 'viewScripts', 'viewCatalog', 'viewTools', 'viewReport', 'viewMonitor',
        'btnViewMaintenance', 'btnViewLookup', 'btnViewScripts', 'btnViewCatalog', 'btnViewTools', 'btnViewReport', 'btnViewMonitor',
        'cboMaintShow', 'btnMaintRun', 'btnWmiCheck', 'btnDcomRead', 'btnDcomReset', 'btnSetupRead', 'btnSetupInstall', 'btnSetupRemove', 'btnSetupScript', 'btnSetupRunScript',
        'txtMaintSummary', 'gridMaintActions', 'gridRepairs', 'gridDcom', 'panelSetup', 'txtSetupMp', 'txtSetupCode', 'chkSetupClearCache', 'txtSetupValues', 'txtMaintDetail', 'txtSetupScript',
        'cboLookupShow', 'txtLookupSummary', 'panelLookup', 'panelCatalog', 'panelBatch', 'txtLookupText', 'btnLookupFind', 'txtReimageId', 'btnReimage', 'btnSiteDelete', 'gridCandidates', 'gridCard',
        'btnCatalogRead', 'txtCatalogFilter', 'btnUseCollection', 'gridCatalog', 'txtBatchCollection', 'btnMembersRead', 'btnMembersRemove', 'gridMembers', 'txtBatchNames', 'btnBatchAdd', 'btnBatchRemove', 'gridBatchResult',
        'cboScriptShow', 'btnScriptRun', 'btnScriptRunList', 'chkScriptUnsigned', 'chkScriptAnySigner', 'txtScriptTargets', 'btnScriptAddSelected', 'txtScriptSummary', 'panelScriptLibrary', 'panelScriptEditor', 'panelScriptResults',
        'btnScriptScan', 'txtScriptFilter', 'btnScriptFolder', 'gridScripts', 'txtScriptPreview', 'gridSaved', 'txtSavedName', 'btnSavedSave', 'btnSavedCopy', 'btnSavedDelete', 'btnSavedExport', 'txtScriptEditor', 'gridScriptResults', 'txtScriptOutput',
        'btnCatalogList', 'txtActionFilter', 'btnCatalogRun', 'btnPackCheck', 'btnPackInstall', 'txtCatalogSummary', 'gridCatalogActions', 'panelParameters', 'txtCatalogOutput',
        'btnToolsList', 'btnToolStart', 'btnFolderOpen', 'txtToolsSummary', 'gridTools', 'gridFolders',
        'btnReportRead', 'btnReportExport', 'btnReportCopy', 'panelSections', 'txtReportSummary', 'gridReport',
        'viewEndpoint', 'viewAppV', 'viewRuckZuck', 'viewProgramUpdate', 'btnViewEndpoint', 'btnViewAppV', 'btnViewRuckZuck', 'btnViewProgramUpdate',
        'btnDefenderRead', 'btnDefenderQuick', 'btnDefenderFull', 'btnDefenderOn', 'btnDefenderOff', 'txtDefenderSummary', 'gridDefender',
        'btnAppVRead', 'btnAppVLoad', 'btnAppVUnload', 'btnAppVRepair', 'btnAppVDelete', 'txtAppVSummary', 'gridAppV',
        'btnRzCatalog', 'btnRzInstall', 'btnRzPage', 'txtRzFilter', 'txtRzSummary', 'gridRz', 'btnUpdateCheck', 'btnUpdateInstall', 'txtUpdateSummary', 'gridUpdate',
        'btnWatchStart', 'btnWatchStop', 'btnWatchClear', 'btnPolicyBody', 'txtWatchSummary', 'gridWatch', 'txtWatchDetail')) {
    Set-Variable -Name $name -Value $window.FindName($name)
}

# The catalog of RuckZuck and the result of the update check belong to no device.
$script:RzCatalog = @()
$script:UpdateState = $null

# === Shared ===
function ConvertTo-AdminTitle {
    param([AllowEmptyString()][AllowNull()][string]$Text)
    return (ConvertTo-TitleCaseText ([string]$Text))
}

function Add-AdminProperty {
    param([Parameter(Mandatory)]$Row, [Parameter(Mandatory)][string]$Name, [AllowNull()]$Value)
    $Row | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force
}

function ConvertTo-AdminYesNo {
    param($Value)
    if ($Value) { return 'Yes' }
    return 'No'
}

# The SMS Provider and the site code of the settings. The inspected device gives the provider that it was read with.
function Get-AdminSite {
    $server = $(if ($script:Inspection -and $script:Inspection.SiteServer) { [string]$script:Inspection.SiteServer } else { [string]$global:Prefs['SMSProvider'] })
    return [pscustomobject]@{ SiteServer = $server; SiteCode = [string]$global:Prefs['SiteCode']; Ready = [bool]($server -and $global:Prefs['SiteCode']) }
}

# The reason why an action on named targets cannot start, or an empty string. These actions need no WinRM answer of the
# inspected device. A target with a running action is not changed.
function Get-TargetBlockText {
    param([AllowEmptyCollection()][string[]]$TargetName)
    if (-not $script:ActionsEnabled) { return 'Turn on Enable Actions first.' }
    if ($script:IsBusy) { return 'Wait until the current work ends.' }
    if (@($TargetName | Where-Object { $_ }).Count -eq 0) { return 'There is no target device.' }
    foreach ($target in $TargetName) {
        $reason = Get-DeviceInspectorRunBlock -Run @($script:RunList) -ComputerName $target
        if ($reason) { return $reason }
    }
    return ''
}

# One read in the background. With NoComputerName the function takes no device name. With NoDevice the result does not
# belong to the inspected device. A result of another device than the one on screen is dropped.
$script:AdminRead = $null
function Start-AdminRead {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][string]$Title,
        [Parameter(Mandatory)][string]$Function,
        [hashtable]$Parameters = @{},
        [switch]$NoDevice,
        [switch]$NoComputerName,
        [Parameter(Mandatory)][scriptblock]$OnResult,
        [Parameter(Mandatory)][scriptblock]$OnFail
    )
    if ($script:IsBusy) { return }
    $computer = Get-ActionTargetName
    if (-not $NoDevice) {
        if (-not $computer) {
            Add-LogLine ('{0}: inspect a device first.' -f $Label)
            Set-StatusText 'Inspect a device first. The page reads the inspected device.'
            return
        }
        if (-not $NoComputerName) { $Parameters['ComputerName'] = $computer }
    }
    $script:AdminRead = @{ Label = $Label; Computer = $(if ($NoDevice) { $null } else { $computer }); OnResult = $OnResult; OnFail = $OnFail }
    Add-LogLine ('{0}: reading.' -f $Label)
    Start-BackgroundWork -Title $Title -Step 'Reading...' -Arguments @{ Function = $Function; Parameters = $Parameters } -Work {
        param($A, $State)
        try { $p = $A.Parameters; $State.Result = @(& $A.Function @p) }
        catch { $State.ErrorMsg = [string]$_.Exception.Message }
        finally { $State.Done = $true }
    } -OnDone {
        param($State)
        Update-StatusBarSummary
        Complete-AdminRead -Result $State.Result -ErrorMessage ([string]$State.ErrorMsg)
    }
}

function Complete-AdminRead {
    param($Result, [AllowEmptyString()][string]$ErrorMessage)
    $read = $script:AdminRead
    if (-not $read) { return }
    $script:AdminRead = $null
    if ($null -ne $read.Computer -and $read.Computer -ne (Get-ActionTargetName)) {
        Add-LogLine ('{0}: the result of {1} is dropped, because another device is on screen.' -f $read.Label, $read.Computer)
        return
    }
    if ($ErrorMessage) {
        Write-ErrorLog ('{0}: the read failed: {1}' -f $read.Label, $ErrorMessage)
        Add-LogLine ('{0}: the read failed. The log file has the reason.' -f $read.Label)
        & $read.OnFail
        return
    }
    try { & $read.OnResult @($Result) }
    catch {
        Write-ErrorLog ('{0}: the result could not be shown: {1}' -f $read.Label, $_.Exception.Message)
        Add-LogLine ('{0}: the result could not be shown. The log file has the reason.' -f $read.Label)
        & $read.OnFail
    }
    Update-ControlState
}

function Show-AdminPanel {
    param([Parameter(Mandatory)]$Element, [Parameter(Mandatory)][bool]$Shown)
    $Element.Visibility = $(if ($Shown) { 'Visible' } else { 'Collapsed' })
}

function Register-AdminRowSelect {
    param([Parameter(Mandatory)]$Grid)
    $Grid.Add_PreviewMouseRightButtonDown({ param($s, $e) try { Select-RowUnderPointer -Grid $s -MouseArgs $e } catch { $null = $_ } })
}

function Get-AdminMenu {
    param([Parameter(Mandatory)]$Grid, [Parameter(Mandatory)][string]$Name)
    return (Get-PageMenuItem -Items $Grid.ContextMenu.Items -Name $Name)
}

# A menu entry that copies the selected rows as JSON, gated on a selection.
function Register-AdminCopy {
    param([Parameter(Mandatory)]$Grid, [Parameter(Mandatory)][string]$ItemName, [Parameter(Mandatory)][string]$Label)
    $item = Get-AdminMenu -Grid $Grid -Name $ItemName
    $item.Tag = @{ Grid = $Grid; Label = $Label }
    $item.Add_Click({ param($s, $e) Copy-PageText -Label $s.Tag.Label -Text (ConvertTo-PageJson -Rows @($s.Tag.Grid.SelectedItems)) })
    Register-AdminRowSelect -Grid $Grid
    $Grid.ContextMenu.Add_Opened({
        param($s, $e)
        foreach ($entry in @($s.Items | Where-Object { $_ -is [System.Windows.Controls.MenuItem] -and $_.Header -eq 'Copy Row as JSON' })) {
            $has = $entry.Tag.Grid.SelectedItems.Count -gt 0
            Set-MenuItemState -Item $entry -Enabled $has -Reason $(if ($has) { 'Copy the selected rows as JSON text.' } else { 'Select a row.' })
        }
    })
}

# === Client maintenance (P20) ===
$script:RepairRows = @(
    @{ Name = 'SalvageWmiRepository'; Title = 'Salvage the WMI Repository'; Effect = 'Runs only on an inconsistent repository.' }
    @{ Name = 'ResetWmiRepository'; Title = 'Reset the WMI Repository'; Effect = 'Resets an inconsistent repository when the salvage did not help. Data that providers added is lost.' }
    @{ Name = 'DeleteClientNamespace'; Title = 'Delete the CCM Namespace'; Effect = 'Acts only when the client does not answer in root\ccm.' }
    @{ Name = 'RegisterLibrary'; Title = 'Register Common Libraries'; Effect = 'Registers Windows libraries that the client and Windows Update use.' }
    @{ Name = 'CleanMessageQueue'; Title = 'Clean Up the Client Message Queue'; Effect = 'Restarts the client service.' }
    @{ Name = 'DeleteClientCertificate'; Title = 'Delete the Client Certificates'; Effect = 'Restarts the client service. The client gets a new identity.' }
)

# The boxes of the Setup part hold values that the person typed, values saved in Options, or values read from the inspected
# device. Only a typed value belongs to the person. The two flags say whether the person typed in a box since it was filled.
$script:SetupFilling = $false
$script:SetupTyped = @{ Mp = $false; Code = $false }

function Set-SetupBox {
    param([AllowEmptyString()][string]$ManagementPoint, [AllowEmptyString()][string]$SiteCode)
    $script:SetupFilling = $true
    try { $txtSetupMp.Text = $ManagementPoint; $txtSetupCode.Text = $SiteCode }
    finally { $script:SetupFilling = $false }
    $script:SetupTyped = @{ Mp = $false; Code = $false }
}

function Get-MaintPart { return [string]$cboMaintShow.SelectedItem.Tag }

function Show-MaintPart {
    $part = Get-MaintPart
    Show-AdminPanel -Element $gridMaintActions -Shown ($part -eq 'Actions')
    Show-AdminPanel -Element $gridRepairs -Shown ($part -eq 'Repairs')
    Show-AdminPanel -Element $gridDcom -Shown ($part -eq 'Dcom')
    Show-AdminPanel -Element $panelSetup -Shown ($part -eq 'Setup')
    Show-AdminPanel -Element $btnMaintRun -Shown ($part -in 'Actions', 'Repairs')
    Show-AdminPanel -Element $btnWmiCheck -Shown ($part -eq 'Repairs')
    foreach ($button in $btnDcomRead, $btnDcomReset) { Show-AdminPanel -Element $button -Shown ($part -eq 'Dcom') }
    foreach ($button in $btnSetupRead, $btnSetupInstall, $btnSetupRemove, $btnSetupScript, $btnSetupRunScript) { Show-AdminPanel -Element $button -Shown ($part -eq 'Setup') }
    Show-AdminPanel -Element $txtSetupScript -Shown ($part -eq 'Setup')
    Show-AdminPanel -Element $txtMaintDetail -Shown ($part -ne 'Setup')
    $txtMaintSummary.Text = @{
        Actions = 'Select an action, then select Run.'
        Repairs = 'A repair refuses to run during a task sequence, client setup or an installation.'
        Setup   = 'Client setup keeps the site code, the cache size and the certificate settings of the device.'
        Dcom    = 'Select Read Permissions. A reset sets one permission to the Windows default.'
    }[$part]
    $txtMaintDetail.Text = ''
    Update-ControlState
}

function Initialize-MaintList {
    $gridMaintActions.ItemsSource = @(Get-DeviceInspectorMaintenanceAction | ForEach-Object {
            Add-AdminProperty -Row $_ -Name 'ActionText' -Value (ConvertTo-AdminTitle $_.Title)
            $_
        })
    $gridRepairs.ItemsSource = @($script:RepairRows | ForEach-Object { [pscustomobject]$_ })
}

$script:MaintAfterRun = {
    param($r, $ctx)
    if ($ctx -and $ctx['Part'] -eq 'Dcom' -and (Test-PageShown -View 'Maintenance')) { Invoke-DcomRead }
}

function Invoke-MaintRun {
    if ((Get-MaintPart) -eq 'Repairs') {
        $row = $gridRepairs.SelectedItem
        if (-not $row) { Add-LogLine 'Maintenance: select a repair.'; return }
        Invoke-DeviceAction -Name $row.Title -Function 'Invoke-DeviceInspectorRepair' -Parameters @{ Name = [string]$row.Name } `
            -Message ('The tool runs this repair on the device: {0}. {1}' -f $row.Title, $row.Effect) -Context @{ AlwaysRefresh = $true; Part = 'Repairs' }
        return
    }
    $row = $gridMaintActions.SelectedItem
    if (-not $row) { Add-LogLine 'Maintenance: select an action.'; return }
    $message = 'The tool runs this action on the device: {0}.' -f $row.ActionText
    if ($row.Warning) { $message += [Environment]::NewLine + [Environment]::NewLine + $row.Warning }
    Invoke-DeviceAction -Name $row.ActionText -Function 'Invoke-DeviceInspectorMaintenanceAction' -Parameters @{ Name = [string]$row.Name } `
        -Message $message -Context @{ AlwaysRefresh = $true; Part = 'Actions' }
}

function Invoke-WmiCheck {
    Start-AdminRead -Label 'Maintenance' -Title 'Checking the WMI repository' -Function 'Get-DeviceInspectorWmiRepositoryState' -OnResult {
        param($r)
        $state = $r[0]
        $txtMaintSummary.Text = ('{0}: the WMI repository is {1}.' -f $state.ComputerName, ([string]$state.State).ToLowerInvariant())
        $txtMaintDetail.Text = [string]$state.Text
    } -OnFail { $txtMaintSummary.Text = 'The WMI repository was not checked. The log file has the reason.' }
}

function Invoke-DcomRead {
    Start-AdminRead -Label 'Maintenance' -Title 'Reading the DCOM permissions' -Function 'Get-DeviceInspectorDcomPermission' -OnResult {
        param($r)
        Set-PageData -Key 'Dcom' -Data @($r)
        $gridDcom.ItemsSource = @($r)
        $txtMaintSummary.Text = ('{0} permissions of {1}. An empty SDDL means the Windows default.' -f @($r).Count, (Get-ActionTargetName))
    } -OnFail { $gridDcom.ItemsSource = @(); $txtMaintSummary.Text = 'The permissions were not read. The log file has the reason.' }
}

function Invoke-DcomReset {
    $row = $gridDcom.SelectedItem
    if (-not $row -or -not (Get-PageData -Key 'Dcom')) { Add-LogLine 'Maintenance: select a permission of the inspected device.'; return }
    Invoke-DeviceAction -Name 'Reset DCOM Permission' -Function 'Invoke-DeviceInspectorDcomPermissionReset' -Parameters @{ Name = [string]$row.Name } `
        -Message ('The tool sets this DCOM permission of the device to the Windows default: {0}.' -f $row.Name) -Detail @('Permission: {0}.' -f $row.Name) `
        -Context @{ AlwaysRefresh = $true; Part = 'Dcom' } -AfterRun $script:MaintAfterRun
}

# The device values of the last Read Setup Values. The confirmation shows the command line with them.
$script:SetupDevice = $null

# The Client Reinstall values of Options. A management point or site code of the boxes replaces the saved one.
function Get-SetupChoice {
    param([string]$ManagementPoint, [string]$SiteCode)
    $choice = Get-DeviceInspectorClientReinstallParameter -Settings $global:Prefs
    if ($ManagementPoint) { $choice['ManagementPoint'] = $ManagementPoint }
    if ($SiteCode) { $choice['SiteCode'] = $SiteCode }
    return $choice
}

function Invoke-SetupRead {
    Start-AdminRead -Label 'Client setup' -Title 'Reading the setup values' -Function 'Get-DeviceInspectorClientSetupDefault' -OnResult {
        param($r)
        $d = $r[0]
        $script:SetupDevice = $d
        # The boxes start with the saved Client Reinstall values, so that a read does not replace them.
        $saved = Get-DeviceInspectorClientReinstallParameter -Settings $global:Prefs
        Set-SetupBox -ManagementPoint ([string]$(if ($saved['ManagementPoint']) { $saved['ManagementPoint'] } else { $d.ManagementPoint })) `
            -SiteCode ([string]$(if ($saved['SiteCode']) { $saved['SiteCode'] } else { $d.SiteCode }))
        $lines = @(
            'Management point: {0}' -f $d.ManagementPoint
            'Site code: {0}' -f $d.SiteCode
            'Client version: {0}' -f $d.ClientVersion
            'Client service present: {0}' -f (ConvertTo-AdminYesNo $d.ClientService)
            'Cache size in MB: {0}' -f $d.CacheSizeMB
            'PKI certificate: {0}' -f (ConvertTo-AdminYesNo $d.UsePkiCert)
            'Client setup runs: {0}' -f (ConvertTo-AdminYesNo $d.SetupRunning)
            'Setup file present: {0}' -f (ConvertTo-AdminYesNo $d.SetupFile)
        )
        $txtSetupValues.Text = $lines -join [Environment]::NewLine
        $txtMaintSummary.Text = ('Setup values of {0}.' -f (Get-ActionTargetName))
    } -OnFail { $txtSetupValues.Text = ''; $txtMaintSummary.Text = 'The setup values were not read. The log file has the reason.' }
}

function Invoke-SetupInstall {
    $mp = ([string]$txtSetupMp.Text).Trim()
    $site = ([string]$txtSetupCode.Text).Trim()
    if ($mp -notmatch '^[A-Za-z0-9.-]{0,255}$') { Add-LogLine 'Client setup: the management point is not a host name.'; return }
    if ($site -notmatch '^([A-Za-z0-9]{3})?$') { Add-LogLine 'Client setup: a site code has three letters or digits.'; return }
    $clear = [bool]$chkSetupClearCache.IsChecked
    try {
        $choice = Get-SetupChoice -ManagementPoint $mp -SiteCode $site
        $command = Get-DeviceInspectorClientInstallCommand -Device $script:SetupDevice @choice
    }
    catch {
        Write-ErrorLog ('Client setup: the command line was not built: {0}' -f $_.Exception.Message)
        Add-LogLine 'Client setup: a Client Reinstall value in Options is not valid. Nothing changed.'
        return
    }
    $message = 'The tool installs or reinstalls the Configuration Manager client on the device. The client stops during setup.'
    $message += [Environment]::NewLine + [Environment]::NewLine + 'Command line: ' + $command
    if (-not $script:SetupDevice) { $message += [Environment]::NewLine + 'The line does not show the values of the device. Select Read Setup Values first to see them.' }
    if ($clear) { $message += [Environment]::NewLine + 'The cache items that are not in use are deleted first.' }
    $parameters = $choice.Clone()
    $parameters['ClearCache'] = $clear
    Invoke-DeviceAction -Name 'Install the Client' -Function 'Invoke-DeviceInspectorClientInstall' -Parameters $parameters `
        -Message $message -Detail @('Command line: {0}' -f $command) -Context @{ AlwaysRefresh = $true; Part = 'Setup' }
}

function Invoke-SetupRemove {
    Invoke-DeviceAction -Name 'Remove the Client' -Function 'Invoke-DeviceInspectorClientUninstall' `
        -Message 'The tool removes the Configuration Manager client from the device. The device is not managed until a client is installed again.' -Context @{ AlwaysRefresh = $true; Part = 'Setup' }
}

function Invoke-SetupScriptLoad {
    $mp = ([string]$txtSetupMp.Text).Trim()
    $site = ([string]$txtSetupCode.Text).Trim()
    try {
        $choice = Get-SetupChoice -ManagementPoint $mp -SiteCode $site
        if ([string]$choice['ManagementPoint'] -notmatch '^[A-Za-z0-9.-]{1,255}$' -or [string]$choice['SiteCode'] -notmatch '^[A-Za-z0-9]{3}$') { Add-LogLine 'Client setup: enter the management point and the site code, or select Read Setup Values.'; return }
        $txtSetupScript.Text = [string](Get-DeviceInspectorClientInstallScript @choice)
    }
    catch {
        Write-ErrorLog ('Client setup: the install script was not built: {0}' -f $_.Exception.Message)
        Add-LogLine 'Client setup: a Client Reinstall value in Options is not valid. No script was built.'
    }
    Update-ControlState
}

function Invoke-SetupScriptRun {
    $text = [string]$txtSetupScript.Text
    if (-not $text.Trim()) { Add-LogLine 'Client setup: load the install script first.'; return }
    Invoke-DeviceAction -Name 'Run the Client Install Script' -Function 'Invoke-DeviceInspectorClientInstallScript' -Parameters @{ ScriptText = $text } `
        -Message ('The tool runs the script of the box on the device with your account. The script has {0} lines.' -f @($text -split "`n").Count) -Context @{ AlwaysRefresh = $true; Part = 'Setup' }
}

$cboMaintShow.Add_SelectionChanged({ Show-MaintPart })
$btnMaintRun.Add_Click({ Invoke-MaintRun })
$btnWmiCheck.Add_Click({ Invoke-WmiCheck })
$btnDcomRead.Add_Click({ Invoke-DcomRead })
$btnDcomReset.Add_Click({ Invoke-DcomReset })
$btnSetupRead.Add_Click({ Invoke-SetupRead })
$btnSetupInstall.Add_Click({ Invoke-SetupInstall })
$btnSetupRemove.Add_Click({ Invoke-SetupRemove })
$btnSetupScript.Add_Click({ Invoke-SetupScriptLoad })
$btnSetupRunScript.Add_Click({ Invoke-SetupScriptRun })
$txtSetupScript.Add_TextChanged({ Update-ControlState })
$txtSetupMp.Add_TextChanged({ if (-not $script:SetupFilling) { $script:SetupTyped.Mp = $true } })
$txtSetupCode.Add_TextChanged({ if (-not $script:SetupFilling) { $script:SetupTyped.Code = $true } })
$gridMaintActions.Add_SelectionChanged({ $row = $gridMaintActions.SelectedItem; $txtMaintDetail.Text = $(if ($row) { '{0}{1}{2}' -f $row.ActionText, [Environment]::NewLine, $row.Warning } else { '' }); Update-ControlState })
$gridRepairs.Add_SelectionChanged({ $row = $gridRepairs.SelectedItem; $txtMaintDetail.Text = $(if ($row) { '{0}{1}{2}' -f $row.Title, [Environment]::NewLine, $row.Effect } else { '' }); Update-ControlState })
$gridDcom.Add_SelectionChanged({ $row = $gridDcom.SelectedItem; $txtMaintDetail.Text = $(if ($row) { '{0}{1}{2}{1}{3}' -f $row.Name, [Environment]::NewLine, $row.Sddl, $row.Note } else { '' }); Update-ControlState })
Register-AdminCopy -Grid $gridDcom -ItemName 'menuDcomCopy' -Label 'DCOM permissions'
foreach ($g in $gridMaintActions, $gridRepairs) { Register-AdminRowSelect -Grid $g }
$gridMaintActions.ContextMenu.Add_Opened({
    $row = $gridMaintActions.SelectedItem
    Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridMaintActions -Name 'menuMaintRun') -Why (Get-PageGate -Rows @($row)) -Tip 'Run the selected action on the device.'
    Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridMaintActions -Name 'menuMaintLog') -Why $(if (-not $row -or -not $row.LogName) { 'This action has no client log.' } elseif (-not (Get-ActionTargetName)) { 'Inspect a device first.' } else { '' }) -Tip 'Show the client log of the selected action.'
})
$gridRepairs.ContextMenu.Add_Opened({ Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridRepairs -Name 'menuRepairRun') -Why (Get-PageGate -Rows @($gridRepairs.SelectedItem)) -Tip 'Run the selected repair on the device.' })
$gridDcom.ContextMenu.Add_Opened({ Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridDcom -Name 'menuDcomReset') -Why (Get-PageGate -Rows @($gridDcom.SelectedItem)) -Tip 'Reset the selected DCOM permission.' })
(Get-AdminMenu -Grid $gridMaintActions -Name 'menuMaintRun').Add_Click({ Invoke-MaintRun })
(Get-AdminMenu -Grid $gridMaintActions -Name 'menuMaintLog').Add_Click({ $row = $gridMaintActions.SelectedItem; if ($row) { Open-ClientLog -Name ([string]$row.LogName) } })
(Get-AdminMenu -Grid $gridRepairs -Name 'menuRepairRun').Add_Click({ Invoke-MaintRun })
(Get-AdminMenu -Grid $gridDcom -Name 'menuDcomReset').Add_Click({ Invoke-DcomReset })

# === Device lookup and collections (P21) ===
$script:LookupData = $null
$script:CatalogData = $null
$script:MemberData = $null

function Show-LookupPart {
    $part = [string]$cboLookupShow.SelectedItem.Tag
    Show-AdminPanel -Element $panelLookup -Shown ($part -eq 'Lookup')
    Show-AdminPanel -Element $panelCatalog -Shown ($part -eq 'Collections')
    Show-AdminPanel -Element $panelBatch -Shown ($part -eq 'Batch')
}

# Returns the site, or $null after it says what is missing.
function Get-LookupSite {
    $site = Get-AdminSite
    if ($site.Ready) { return $site }
    $txtLookupSummary.Text = 'Set the SMS Provider and the site code in Options.'
    Add-LogLine 'Site lookup: set the SMS Provider and the site code in Options.'
    return $null
}

function Invoke-DeviceLookup {
    param([string]$Text = '')
    if (-not $Text) { $Text = ([string]$txtLookupText.Text).Trim() }
    if (-not $Text) { Add-LogLine 'Find device: enter a name, a serial number, a MAC or IP address or a user.'; return }
    $site = Get-LookupSite
    if (-not $site) { return }
    $script:LookupSite = $site
    Start-AdminRead -Label 'Find device' -Title 'Finding the device' -Function 'Find-DeviceInspectorDevice' -NoDevice `
        -Parameters @{ SearchText = $Text; SiteServer = $site.SiteServer; SiteCode = $site.SiteCode } -OnResult {
        param($r)
        $found = $r[0]
        $script:LookupData = [pscustomobject]@{ Device = $found.Device; Site = $script:LookupSite }
        $gridCandidates.ItemsSource = @($found.Candidate)
        $rows = @()
        if ($found.Device) {
            $d = $found.Device
            $map = [ordered]@{ Name = 'Name'; 'Resource ID' = 'ResourceId'; Domain = 'Domain'; 'Operating System' = 'OperatingSystem'; 'Serial Number' = 'SerialNumber'; 'MAC Address' = 'MacAddress'; 'Last Hardware Scan' = 'LastHardwareScan'; 'Last Logon User' = 'LastLogonUser'; 'Distinguished Name' = 'DistinguishedName'; 'AD Last Logon' = 'AdLastLogon' }
            $rows = @(foreach ($key in $map.Keys) { [pscustomobject]@{ Name = $key; Value = [string](@($d.($map[$key])) -join ', ') } })
        }
        $gridCard.ItemsSource = $rows
        $txtLookupSummary.Text = $(if ($found.Message) { [string]$found.Message } else { '{0} device found by {1}.' -f $found.Device.Name, $found.MatchedBy })
    } -OnFail { Clear-LookupView -Message 'The device was not searched. The log file has the reason.' }
}

function Clear-LookupView {
    param([string]$Message = 'Enter what you know about the device, then select Find Device.')
    $script:LookupData = $null
    $gridCandidates.ItemsSource = @()
    $gridCard.ItemsSource = @()
    $txtLookupSummary.Text = $Message
}

function Invoke-ReimageMark {
    $data = $script:LookupData
    if (-not $data -or -not $data.Device) { Add-LogLine 'Mark for reimage: find a device first.'; return }
    $id = ([string]$txtReimageId.Text).Trim()
    if ($id -notmatch '^[A-Za-z0-9]{8}$') { Add-LogLine 'Mark for reimage: enter the ID of the reimage collection.'; return }
    Invoke-DeviceAction -Name 'Mark for Reimage' -Function 'Invoke-DeviceInspectorPageReimageMark' -TargetName @([string]$data.Device.Name) `
        -Parameters @{ SiteServer = $data.Site.SiteServer; SiteCode = $data.Site.SiteCode; ReimageCollectionId = $id; ExpectedResourceId = [int]$data.Device.ResourceId } `
        -Message ('The tool adds the device to the reimage collection {0}. A deployment of that collection can erase the disk.' -f $id) `
        -Detail @('Reimage collection: {0}.' -f $id) -Context @{ AlwaysRefresh = $true }
}

function Invoke-SiteDeviceDelete {
    $data = $script:LookupData
    if (-not $data -or -not $data.Device) { Add-LogLine 'Remove from site: find a device first.'; return }
    Invoke-DeviceAction -Name 'Remove Device from Site' -Function 'Remove-DeviceInspectorSiteDevice' -TargetName @([string]$data.Device.Name) `
        -Parameters @{ SiteServer = $data.Site.SiteServer; SiteCode = $data.Site.SiteCode; ExpectedResourceId = [int]$data.Device.ResourceId } `
        -Message ('The tool deletes the record of this device from the site: resource ID {0}. The site loses its inventory and history.' -f $data.Device.ResourceId) `
        -Detail @('Resource ID: {0}.' -f $data.Device.ResourceId) -Context @{ AlwaysRefresh = $true } `
        -AfterRun { param($r, $ctx) if ($r.Succeeded -and -not $r.DryRun) { Clear-LookupView -Message 'The record is deleted. Search again to see the site.' } }
}

function Show-CatalogList {
    if (-not $script:CatalogData) { return }
    $filter = ([string]$txtCatalogFilter.Text).Trim()
    $rows = @($script:CatalogData.Collection | Where-Object { -not $filter -or ('{0} {1}' -f $_.CollectionID, $_.Name).IndexOf($filter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
    foreach ($row in $rows) { Add-AdminProperty -Row $row -Name 'BuiltInText' -Value (ConvertTo-AdminYesNo $row.IsBuiltIn) }
    $gridCatalog.ItemsSource = $rows
    $txtLookupSummary.Text = ('{0} of {1} collections. {2}' -f $rows.Count, $script:CatalogData.Count, $script:CatalogData.Warning)
}

function Invoke-CatalogRead {
    $site = Get-LookupSite
    if (-not $site) { return }
    Start-AdminRead -Label 'Collections' -Title 'Listing the collections' -Function 'Get-DeviceInspectorCollectionCatalog' -NoDevice `
        -Parameters @{ SiteServer = $site.SiteServer; SiteCode = $site.SiteCode } -OnResult {
        param($r)
        $script:CatalogData = $r[0]
        Show-CatalogList
    } -OnFail { $gridCatalog.ItemsSource = @(); $txtLookupSummary.Text = 'The collections were not listed. The log file has the reason.' }
}

function Invoke-MemberRead {
    $site = Get-LookupSite
    if (-not $site) { return }
    $id = ([string]$txtBatchCollection.Text).Trim()
    if ($id -notmatch '^[A-Za-z0-9]{8}$') { Add-LogLine 'Members: enter a collection ID.'; return }
    $script:MemberRead = @{ Id = $id; Site = $site }
    Start-AdminRead -Label 'Members' -Title 'Listing the members' -Function 'Get-DeviceInspectorCollectionMemberList' -NoDevice `
        -Parameters @{ SiteServer = $site.SiteServer; SiteCode = $site.SiteCode; CollectionId = $id } -OnResult {
        param($r)
        $script:MemberData = $script:MemberRead
        $gridMembers.ItemsSource = @($r)
        $txtLookupSummary.Text = ('{0} members of {1}.' -f @($r).Count, $script:MemberData.Id)
    } -OnFail { $gridMembers.ItemsSource = @(); $script:MemberData = $null; $txtLookupSummary.Text = 'The members were not listed. The log file has the reason.' }
}

# The device names of the list box, checked and without doubles.
function Get-BatchNameList {
    return (ConvertTo-DeviceInspectorHostList -Text ([string]$txtBatchNames.Text))
}

function Invoke-CollectionChange {
    param([Parameter(Mandatory)][ValidateSet('Add', 'Remove')][string]$Operation, [Parameter(Mandatory)][string[]]$Device,
        [Parameter(Mandatory)][string]$CollectionId, [Parameter(Mandatory)]$Site, [int]$ExpectedResourceId = 0)
    $verb = @{ Add = 'adds these devices to'; Remove = 'removes these devices from' }[$Operation]
    $parameters = @{ SiteServer = $Site.SiteServer; SiteCode = $Site.SiteCode; CollectionId = $CollectionId; Operation = $Operation }
    if ($ExpectedResourceId -gt 0) { $parameters['ExpectedResourceId'] = $ExpectedResourceId }
    $name = @{ Add = 'Add to Collection'; Remove = 'Remove from Collection' }[$Operation]
    Invoke-DeviceAction -Name $name -Function 'Invoke-DeviceInspectorPageCollectionBatch' -TargetName $Device -Parameters $parameters `
        -Message ('The tool {0} the collection {1}.' -f $verb, $CollectionId) `
        -Detail @('Collection {0}, {1} devices.' -f $CollectionId, $Device.Count) -Context @{ AlwaysRefresh = $true } `
        -AfterRun { param($r, $ctx) if ($r.PSObject.Properties['ResultRows']) { $gridBatchResult.ItemsSource = @($r.ResultRows) } }
}

function Invoke-BatchChange {
    param([Parameter(Mandatory)][ValidateSet('Add', 'Remove')][string]$Operation)
    $site = Get-LookupSite
    if (-not $site) { return }
    $id = ([string]$txtBatchCollection.Text).Trim()
    if ($id -notmatch '^[A-Za-z0-9]{8}$') { Add-LogLine 'Members and batch: enter a collection ID.'; return }
    $list = Get-BatchNameList
    if ($list.OverLimit -or @($list.Invalid).Count -gt 0) { Add-LogLine ('Members and batch: {0}' -f $(if ($list.Warning) { $list.Warning } else { 'not a valid device name: ' + (@($list.Invalid) -join ', ') })); return }
    if (@($list.Name).Count -eq 0) { Add-LogLine 'Members and batch: enter one device name in each line.'; return }
    Invoke-CollectionChange -Operation $Operation -Device ([string[]]@($list.Name)) -CollectionId $id -Site $site
}

function Invoke-MemberRemove {
    $rows = @($gridMembers.SelectedItems)
    if ($rows.Count -eq 0 -or -not $script:MemberData) { Add-LogLine 'Members: select a member.'; return }
    $expected = $(if ($rows.Count -eq 1) { [int]$rows[0].ResourceId } else { 0 })
    Invoke-CollectionChange -Operation Remove -Device ([string[]]@($rows | ForEach-Object { [string]$_.Name })) -CollectionId $script:MemberData.Id -Site $script:MemberData.Site -ExpectedResourceId $expected
}

# The buttons show the number of devices that they change.
function Update-BatchCount {
    $count = @((Get-BatchNameList).Name).Count
    $btnBatchAdd.Content = 'Add Devices ({0})...' -f $count
    $btnBatchRemove.Content = 'Remove Devices ({0})...' -f $count
    $btnMembersRemove.Content = 'Remove Selected ({0})...' -f $gridMembers.SelectedItems.Count
    Update-ControlState
}

$cboLookupShow.Add_SelectionChanged({ Show-LookupPart })
$btnLookupFind.Add_Click({ Invoke-DeviceLookup })
$txtLookupText.Add_KeyDown({ param($s, $e) if ($e.Key -eq [System.Windows.Input.Key]::Return) { Invoke-DeviceLookup } })
$btnReimage.Add_Click({ Invoke-ReimageMark })
$btnSiteDelete.Add_Click({ Invoke-SiteDeviceDelete })
$gridCandidates.Add_MouseDoubleClick({ $row = $gridCandidates.SelectedItem; if ($row) { Invoke-DeviceLookup -Text ([string]$row.Name) } })
$btnCatalogRead.Add_Click({ Invoke-CatalogRead })
$txtCatalogFilter.Add_TextChanged({ Show-CatalogList })
$script:UseCollection = {
    $row = $gridCatalog.SelectedItem
    if (-not $row) { Add-LogLine 'Collections: select a collection.'; return }
    $txtBatchCollection.Text = [string]$row.CollectionID
    $cboLookupShow.SelectedIndex = 2
}
$btnUseCollection.Add_Click($script:UseCollection)
(Get-AdminMenu -Grid $gridCatalog -Name 'menuCatalogUse').Add_Click($script:UseCollection)
$gridCatalog.Add_SelectionChanged({ Update-ControlState })
$gridCatalog.ContextMenu.Add_Opened({ Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridCatalog -Name 'menuCatalogUse') -Why $(if (-not $gridCatalog.SelectedItem) { 'Select a row.' } else { '' }) -Tip 'Take the selected collection to the Members and Batch part.' })
$btnMembersRead.Add_Click({ Invoke-MemberRead })
$btnMembersRemove.Add_Click({ Invoke-MemberRemove })
$btnBatchAdd.Add_Click({ Invoke-BatchChange -Operation Add })
$btnBatchRemove.Add_Click({ Invoke-BatchChange -Operation Remove })
$txtBatchNames.Add_TextChanged({ Update-BatchCount })
$gridMembers.Add_SelectionChanged({ Update-BatchCount })
# A change of the collection ID empties the member list, so that a selected member is never removed from another collection.
$txtBatchCollection.Add_TextChanged({
    if ($script:MemberData -and $script:MemberData.Id -ne ([string]$txtBatchCollection.Text).Trim()) {
        $script:MemberData = $null
        $gridMembers.ItemsSource = @()
    }
    Update-ControlState
})
$gridMembers.ContextMenu.Add_Opened({
    Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridMembers -Name 'menuMembersRemove') -Why (Get-TargetBlockText -TargetName ([string[]]@($gridMembers.SelectedItems | ForEach-Object { [string]$_.Name }))) -Tip 'Remove the selected members from the collection.'
})
(Get-AdminMenu -Grid $gridMembers -Name 'menuMembersRemove').Add_Click({ Invoke-MemberRemove })
Register-AdminCopy -Grid $gridCandidates -ItemName 'menuCandidateCopy' -Label 'Devices'
Register-AdminCopy -Grid $gridCard -ItemName 'menuCardCopy' -Label 'Device data'
Register-AdminCopy -Grid $gridCatalog -ItemName 'menuCatalogCopy' -Label 'Collections'
Register-AdminCopy -Grid $gridMembers -ItemName 'menuMembersCopy' -Label 'Members'
Register-AdminCopy -Grid $gridBatchResult -ItemName 'menuBatchCopy' -Label 'Batch result'

# === Scripts (P22) ===
$script:ScriptRows = @()
$script:ScriptSource = 'Library'

function Show-ScriptPart {
    $part = [string]$cboScriptShow.SelectedItem.Tag
    if ($part -ne 'Results') { $script:ScriptSource = $part }
    Show-AdminPanel -Element $panelScriptLibrary -Shown ($part -eq 'Library')
    Show-AdminPanel -Element $panelScriptEditor -Shown ($part -eq 'Editor')
    Show-AdminPanel -Element $panelScriptResults -Shown ($part -eq 'Results')
    if ($part -eq 'Editor') { Update-SavedList }
    Update-ControlState
}

function Show-ScriptList {
    $filter = ([string]$txtScriptFilter.Text).Trim()
    $rows = @($script:ScriptRows | Where-Object { -not $filter -or ('{0} {1} {2}' -f $_.Folder, $_.Name, $_.Description).IndexOf($filter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
    $gridScripts.ItemsSource = $rows
    $txtScriptSummary.Text = ('{0} of {1} scripts.' -f $rows.Count, @($script:ScriptRows).Count)
}

function Invoke-ScriptScan {
    Start-AdminRead -Label 'Scripts' -Title 'Listing the scripts' -Function 'Get-DeviceInspectorScriptLibrary' -NoDevice -OnResult {
        param($r)
        $script:ScriptRows = @($r | ForEach-Object {
                Add-AdminProperty -Row $_ -Name 'ChangesText' -Value (ConvertTo-AdminYesNo $_.Changes)
                Add-AdminProperty -Row $_ -Name 'DisruptiveText' -Value (ConvertTo-AdminYesNo $_.Disruptive)
                # A script that ships with the tool shows its name in Title Case. A script of the person or of the organization keeps its file name.
                Add-AdminProperty -Row $_ -Name 'NameText' -Value $(if ($_.Tier -eq 'Shipped') { ConvertTo-AdminTitle $_.Name } else { [string]$_.Name })
                $_
            })
        Show-ScriptList
    } -OnFail { $script:ScriptRows = @(); Show-ScriptList; $txtScriptSummary.Text = 'The scripts were not listed. The log file has the reason.' }
}

function Show-ScriptPreview {
    $row = $gridScripts.SelectedItem
    if (-not $row) { $txtScriptPreview.Text = ''; return }
    $plan = Get-ScriptParameterPlan -Script $row
    if ($plan.Kind -eq 'Unsupported') { $txtScriptSummary.Text = [string]$plan.Reason }
    try { $txtScriptPreview.Text = [string](Get-DeviceInspectorScriptPreview -Script $row) }
    catch {
        Write-ErrorLog ('Scripts: the text of {0} was not read: {1}' -f $row.Name, $_.Exception.Message)
        $txtScriptPreview.Text = 'The script file was not read. The log file has the reason.'
    }
}

# The script that a run takes: the selected library script, or the text of the editor. $null after a log line when there is none.
function Get-ChosenScript {
    if ($script:ScriptSource -eq 'Editor') {
        $text = [string]$txtScriptEditor.Text
        if (-not $text.Trim()) { Add-LogLine 'Scripts: the editor is empty.'; return $null }
        $name = ([string]$txtSavedName.Text).Trim()
        return (New-DeviceInspectorEditorScript -Name $(if ($name) { $name } else { 'Editor script' }) -Text $text)
    }
    $row = $gridScripts.SelectedItem
    if (-not $row) { Add-LogLine 'Scripts: select a script.'; return $null }
    return $row
}

function Get-ScriptPolicy {
    $trust = Get-DeviceInspectorScriptTrust -Settings $global:Prefs
    return (New-DeviceInspectorScriptPolicy -AllowUnsigned:([bool]$chkScriptUnsigned.IsChecked -or $trust.Policy.AllowUnsigned) `
            -TrustAnySigner:([bool]$chkScriptAnySigner.IsChecked -or $trust.Policy.TrustAnySigner) -SignerThumbprint @($trust.Policy.SignerThumbprint))
}

# The values that a run passes to the script: none for most scripts, the Client Reinstall values for the reinstall script.
# The boxes of the Setup part of the Maintenance page replace the saved management point and site code.
# A run on a list of devices takes the management point and the site code only from what the person typed in the Setup boxes,
# or else from the Client Reinstall values saved in Options. A value that was read from the inspected device never goes to
# other devices.
function Get-ScriptParameterPlan {
    param([Parameter(Mandatory)]$Script, [switch]$Listed)
    $mp = [string]$txtSetupMp.Text
    $site = [string]$txtSetupCode.Text
    if ($Listed) {
        if (-not $script:SetupTyped.Mp) { $mp = '' }
        if (-not $script:SetupTyped.Code) { $site = '' }
    }
    return (Get-DeviceInspectorScriptParameter -Script $Script -Settings $global:Prefs -ManagementPoint $mp -SiteCode $site)
}

# The line of the confirmation that names the management point and the site code that the run uses, and the number of devices.
function Get-ScriptSetupConfirmLine {
    param([Parameter(Mandatory)][hashtable]$Parameter, [Parameter(Mandatory)][int]$DeviceCount)
    if (-not $Parameter.ContainsKey('ManagementPoint') -and -not $Parameter.ContainsKey('SiteCode')) { return '' }
    $mp = $(if ($Parameter.ContainsKey('ManagementPoint')) { [string]$Parameter['ManagementPoint'] } else { '(none)' })
    $site = $(if ($Parameter.ContainsKey('SiteCode')) { [string]$Parameter['SiteCode'] } else { '(none)' })
    return ('Management point: {0}. Site code: {1}. The run uses these two values on {2}.' -f $mp, $site, $(if ($DeviceCount -eq 1) { 'the device' } else { 'all {0} devices' -f $DeviceCount }))
}

function Get-ScriptTargetList {
    return (ConvertTo-DeviceInspectorHostList -Text ([string]$txtScriptTargets.Text))
}

function Update-ScriptTargetCount {
    $btnScriptRunList.Content = 'Run on Listed Devices ({0})...' -f @((Get-ScriptTargetList).Name).Count
    Update-ControlState
}

function Invoke-ScriptRun {
    param([switch]$Listed)
    $item = Get-ChosenScript
    if (-not $item) { return }
    $policy = Get-ScriptPolicy
    if ($Listed) {
        $list = Get-ScriptTargetList
        if ($list.OverLimit -or @($list.Invalid).Count -gt 0) { Add-LogLine ('Scripts: {0}' -f $(if ($list.Warning) { $list.Warning } else { 'not a valid device name: ' + (@($list.Invalid) -join ', ') })); return }
        $targets = [string[]]@($list.Name)
        if ($targets.Count -eq 0) { Add-LogLine 'Scripts: enter the device names.'; return }
    } else {
        $targets = [string[]]@(Get-ActionTargetName | Where-Object { $_ })
        if ($targets.Count -eq 0) { Add-LogLine 'Scripts: inspect a device first.'; return }
    }
    $check = Test-DeviceInspectorScriptRun -Script $item -Policy $policy -MultiDevice:($targets.Count -gt 1)
    if (-not $check.Allowed) {
        Add-LogLine ('Scripts: {0}' -f $check.Reason)
        $txtScriptSummary.Text = [string]$check.Reason
        return
    }
    $plan = Get-ScriptParameterPlan -Script $item -Listed:$Listed
    if (-not $plan.Runnable) {
        Add-LogLine ('Scripts: {0}' -f $plan.Reason)
        $txtScriptSummary.Text = [string]$plan.Reason
        return
    }
    $parameters = @{ Script = $item; Policy = $policy; Parameter = $plan.Parameter }
    $message = [string](Get-DeviceInspectorScriptConfirmText -Script $item -ComputerName $targets)
    if (@($plan.Parameter.Keys).Count -gt 0) {
        $message += [Environment]::NewLine + [Environment]::NewLine + 'The page passes these values: ' + ((@($plan.Parameter.Keys | Sort-Object) | ForEach-Object { '{0} {1}' -f $_, $(if ($plan.Parameter[$_] -is [bool]) { 'on' } else { $plan.Parameter[$_] }) }) -join ', ') + '.'
    }
    $setupLine = Get-ScriptSetupConfirmLine -Parameter $plan.Parameter -DeviceCount $targets.Count
    if ($setupLine) { $message += [Environment]::NewLine + $setupLine }
    $after = { param($r, $ctx) Show-ScriptResult -Result $r }
    if ($Listed) {
        Invoke-DeviceAction -Name 'Run Script on Devices' -Function 'Invoke-DeviceInspectorPageScript' -TargetName $targets -Parameters $parameters `
            -Message $message -Detail @('Script {0}, SHA-256 {1}.' -f $item.Name, $item.Sha256) -Context @{ AlwaysRefresh = $true } -AfterRun $after
    } else {
        Invoke-DeviceAction -Name 'Run Script' -Function 'Invoke-DeviceInspectorPageScript' -Parameters $parameters `
            -Message $message -Detail @('Script {0}, SHA-256 {1}.' -f $item.Name, $item.Sha256) -Context @{ AlwaysRefresh = $true } -AfterRun $after
    }
}

function Show-ScriptResult {
    param($Result)
    if (-not $Result.PSObject.Properties['ResultRows']) { return }
    $gridScriptResults.ItemsSource = @($Result.ResultRows)
    $txtScriptOutput.Text = ''
    $cboScriptShow.SelectedIndex = 2
    $txtScriptSummary.Text = [string]$Result.Summary
}

function Add-ScriptTargetSelection {
    $names = @($gridDeviceList.SelectedItems | ForEach-Object { [string]$_.Name } | Where-Object { $_ })
    if ($names.Count -eq 0) { Add-LogLine 'Scripts: select devices on the Device List page first.'; return }
    $txtScriptTargets.Text = (@((Get-ScriptTargetList).Name) + $names | Select-Object -Unique) -join ', '
}

function Update-SavedList {
    param([string]$Select = '')
    try {
        $rows = @(Get-DeviceInspectorSavedScript)
        $gridSaved.ItemsSource = $rows
        if ($Select) { $gridSaved.SelectedItem = @($rows | Where-Object { $_.Name -eq $Select }) | Select-Object -First 1 }
        $warning = [string](Get-DeviceInspectorScriptStoreWarning)
        if ($warning) { $txtScriptSummary.Text = $warning }
    } catch {
        Write-ErrorLog ('Scripts: the saved scripts were not read: {0}' -f $_.Exception.Message)
        $gridSaved.ItemsSource = @()
        $txtScriptSummary.Text = 'The saved scripts were not read. The log file has the reason.'
    }
}

# A change of the saved scripts of this person. These are files of this computer, not of a device.
function Invoke-SavedChange {
    param([Parameter(Mandatory)][string]$Done, [Parameter(Mandatory)][scriptblock]$Change, [string]$Select = '')
    try {
        & $Change
        Add-LogLine ('Scripts: {0}.' -f $Done)
    } catch {
        Write-ErrorLog ('Scripts: {0} failed: {1}' -f $Done, $_.Exception.Message)
        Add-LogLine 'Scripts: the change failed. The log file has the reason.'
    }
    Update-SavedList -Select $Select
}

function Save-EditorScript {
    $name = ([string]$txtSavedName.Text).Trim()
    if (-not $name -or -not ([string]$txtScriptEditor.Text).Trim()) { Add-LogLine 'Scripts: enter a name and a script.'; return }
    Invoke-SavedChange -Done ('saved {0}' -f $name) -Select $name -Change { $null = Save-DeviceInspectorSavedScript -Name $name -Text ([string]$txtScriptEditor.Text) }
}

function Copy-EditorScript {
    $row = $gridSaved.SelectedItem
    if (-not $row) { Add-LogLine 'Scripts: select a saved script.'; return }
    Invoke-SavedChange -Done ('duplicated {0}' -f $row.Name) -Change { $null = Copy-DeviceInspectorSavedScript -Name $row.Name }
}

function Remove-EditorScript {
    $row = $gridSaved.SelectedItem
    if (-not $row) { Add-LogLine 'Scripts: select a saved script.'; return }
    $answer = Show-ThemedMessage -Owner $window -Title 'Delete Saved Script' -Message ('Delete the saved script {0}? This cannot be undone.' -f $row.Name) -Buttons YesNo -Icon Question
    if ($answer -ne 'Yes') { return }
    Invoke-SavedChange -Done ('deleted {0}' -f $row.Name) -Change { $null = Remove-DeviceInspectorSavedScript -Name $row.Name }
}

function Get-AdminSavePath {
    param([Parameter(Mandatory)][string]$Filter, [Parameter(Mandatory)][string]$FileName)
    $dialog = New-Object Microsoft.Win32.SaveFileDialog
    $dialog.Filter = $Filter
    $dialog.FileName = $FileName
    if ($dialog.ShowDialog($window)) { return [string]$dialog.FileName }
    return ''
}

function Export-EditorScript {
    $row = $gridSaved.SelectedItem
    if (-not $row) { Add-LogLine 'Scripts: select a saved script.'; return }
    $path = Get-AdminSavePath -Filter 'PowerShell script (*.ps1)|*.ps1' -FileName ('{0}.ps1' -f ($row.Name -replace '[\\/:*?"<>|]', '_'))
    if (-not $path) { return }
    Invoke-SavedChange -Done ('exported {0}' -f $row.Name) -Select $row.Name -Change { $null = Export-DeviceInspectorSavedScript -Name $row.Name -Destination $path -Force }
}

$cboScriptShow.Add_SelectionChanged({ Show-ScriptPart })
$btnScriptScan.Add_Click({ Invoke-ScriptScan })
$txtScriptFilter.Add_TextChanged({ Show-ScriptList })
$btnScriptFolder.Add_Click({
    try { $opened = Open-DeviceInspectorScriptFolder -Tier User; if ($opened.Message) { Add-LogLine ('Scripts: {0}' -f $opened.Message) } }
    catch { Write-ErrorLog ('Scripts: the folder did not open: {0}' -f $_.Exception.Message); Add-LogLine 'Scripts: the folder did not open. The log file has the reason.' }
})
$gridScripts.Add_SelectionChanged({ Show-ScriptPreview; Update-ControlState })
$btnScriptRun.Add_Click({ Invoke-ScriptRun })
$btnScriptRunList.Add_Click({ Invoke-ScriptRun -Listed })
$btnScriptAddSelected.Add_Click({ Add-ScriptTargetSelection })
$txtScriptTargets.Add_TextChanged({ Update-ScriptTargetCount })
$txtScriptEditor.Add_TextChanged({ Update-ControlState })
$gridSaved.Add_SelectionChanged({
    $row = $gridSaved.SelectedItem
    if ($row) { $txtSavedName.Text = [string]$row.Name; $txtScriptEditor.Text = [string]$row.Text }
    Update-ControlState
})
$btnSavedSave.Add_Click({ Save-EditorScript })
$btnSavedCopy.Add_Click({ Copy-EditorScript })
$btnSavedDelete.Add_Click({ Remove-EditorScript })
$btnSavedExport.Add_Click({ Export-EditorScript })
(Get-AdminMenu -Grid $gridSaved -Name 'menuSavedDelete').Add_Click({ Remove-EditorScript })
Register-AdminRowSelect -Grid $gridSaved
$gridSaved.ContextMenu.Add_Opened({ Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridSaved -Name 'menuSavedDelete') -Why $(if (-not $gridSaved.SelectedItem) { 'Select a row.' } else { '' }) -Tip 'Delete the selected saved script.' })
$gridScriptResults.Add_SelectionChanged({
    $row = $gridScriptResults.SelectedItem
    $txtScriptOutput.Text = $(if ($row) { [string]$row.OutputText } else { '' })
})
Register-AdminCopy -Grid $gridScripts -ItemName 'menuScriptCopy' -Label 'Scripts'
Register-AdminCopy -Grid $gridScriptResults -ItemName 'menuScriptResultCopy' -Label 'Script results'

# === Action catalog (P23) ===
$script:ActionRows = @()
$script:ParameterControls = @{}

function Show-ActionList {
    $filter = ([string]$txtActionFilter.Text).Trim()
    $rows = @($script:ActionRows | Where-Object { -not $filter -or ('{0} {1} {2}' -f $_.Category, $_.Name, $_.Tooltip).IndexOf($filter, [System.StringComparison]::OrdinalIgnoreCase) -ge 0 })
    $gridCatalogActions.ItemsSource = $rows
}

function Invoke-ActionCatalogRead {
    $computer = Get-ActionTargetName
    Start-AdminRead -Label 'Action catalog' -Title 'Listing the actions' -Function 'Get-DeviceInspectorActionCatalog' -NoDevice `
        -Parameters $(if ($computer) { @{ ComputerName = $computer } } else { @{} }) -OnResult {
        param($r)
        $catalog = $r[0]
        $script:ActionRows = @($catalog.Actions | ForEach-Object {
                Add-AdminProperty -Row $_ -Name 'ActionText' -Value $(if ($_.Source -eq 'Built-in') { ConvertTo-AdminTitle $_.Name } else { [string]$_.Name })
                Add-AdminProperty -Row $_ -Name 'RunsOnText' -Value $(if ($_.RunsOn -eq 'Local') { 'This computer' } else { 'The device' })
                Add-AdminProperty -Row $_ -Name 'TierText' -Value (ConvertTo-AdminTitle $_.ConfirmationTier)
                $_
            })
        Show-ActionList
        foreach ($problem in @($catalog.Problems | Where-Object { $_ })) { Add-LogLine ('Action catalog: {0}' -f $problem) }
        $txtCatalogSummary.Text = ('{0} actions. {1}' -f @($script:ActionRows).Count, $catalog.Message)
    } -OnFail { $script:ActionRows = @(); Show-ActionList; $txtCatalogSummary.Text = 'The actions were not listed. The log file has the reason.' }
}

# The entry controls of the parameters of the selected action.
function Show-ParameterForm {
    $panelParameters.Children.Clear()
    $script:ParameterControls = @{}
    $action = $gridCatalogActions.SelectedItem
    if (-not $action) { return }
    $form = Get-DeviceInspectorParameterForm -Action $action -ComputerName (Get-ActionTargetName)
    $header = New-Object System.Windows.Controls.TextBlock
    $header.Text = [string]$form.Header
    $header.TextWrapping = 'Wrap'
    $header.Margin = '0,0,0,4'
    [void]$panelParameters.Children.Add($header)
    $help = New-Object System.Windows.Controls.TextBlock
    $help.Text = [string]$action.Tooltip
    $help.TextWrapping = 'Wrap'
    $help.FontSize = 12
    $help.Margin = '0,0,0,8'
    [void]$panelParameters.Children.Add($help)
    foreach ($field in @($form.Fields)) {
        $label = New-Object System.Windows.Controls.TextBlock
        $label.Text = [string]$field.Label
        $label.Style = $window.FindResource('FieldLabelStyle')
        $label.Margin = '0,0,0,4'
        switch ($field.Type) {
            'Boolean' {
                $control = New-Object System.Windows.Controls.CheckBox
                $control.Content = [string]$field.Label
                $control.IsChecked = ([string]$field.Value -eq 'true')
                $label = $null
            }
            'Choice' {
                $control = New-Object System.Windows.Controls.ComboBox
                $control.ItemContainerStyle = $window.FindResource('ThemedComboBoxItemStyle')
                foreach ($choice in @($field.Choices)) { [void]$control.Items.Add($choice) }
                $control.SelectedItem = [string]$field.Value
            }
            default {
                $control = New-Object System.Windows.Controls.TextBox
                $control.Text = [string](@($field.Value) -join [Environment]::NewLine)
                if ($field.Type -in 'Multiline', 'HostList') { $control.AcceptsReturn = $true; $control.MinHeight = 60; $control.VerticalScrollBarVisibility = 'Auto' }
            }
        }
        $control.Margin = '0,0,0,8'
        $control.FontSize = 12
        $control.ToolTip = $(if ($field.Help) { [string]$field.Help } else { [string]$field.Label })
        if ($label) { [void]$panelParameters.Children.Add($label) }
        [void]$panelParameters.Children.Add($control)
        $script:ParameterControls[[string]$field.Name] = @{ Control = $control; Type = [string]$field.Type }
    }
}

function Get-ParameterValue {
    $value = @{}
    foreach ($name in $script:ParameterControls.Keys) {
        $entry = $script:ParameterControls[$name]
        $control = $entry.Control
        switch ($entry.Type) {
            'Boolean' { $value[$name] = [bool]$control.IsChecked }
            'Choice' { if ($null -ne $control.SelectedItem) { $value[$name] = [string]$control.SelectedItem } }
            default { if (([string]$control.Text).Length -gt 0) { $value[$name] = [string]$control.Text } }
        }
    }
    return $value
}

function Invoke-CatalogRun {
    $action = $gridCatalogActions.SelectedItem
    if (-not $action) { Add-LogLine 'Action catalog: select an action.'; return }
    if ($action.DisabledReason) { Add-LogLine ('Action catalog: {0}' -f $action.DisabledReason); return }
    $computer = Get-ActionTargetName
    if (-not $computer) { Add-LogLine 'Action catalog: inspect a device first.'; return }
    $value = Get-ParameterValue
    $check = Test-DeviceInspectorParameterValue -Definition @($action.Parameters) -Value $value -LocalPath:($action.RunsOn -eq 'Local')
    if (-not $check.Valid) { Add-LogLine ('Action catalog: {0}' -f ($check.Errors -join ' ')); $txtCatalogSummary.Text = ($check.Errors -join ' '); return }
    $message = [string](Get-DeviceInspectorActionConfirmText -Action $action -ComputerName $computer)
    if (-not $message) { $message = 'Run "{0}".' -f $action.ActionText }
    $parameters = @{ ActionId = [string]$action.Id; Parameter = $value; PackSha256 = [string]$action.PackSha256 }
    $after = { param($r, $ctx) if ($r.PSObject.Properties['OutputText']) { $txtCatalogOutput.Text = [string]$r.OutputText } }
    $txtCatalogOutput.Text = ''
    Invoke-DeviceAction -Name $action.ActionText -Function 'Invoke-DeviceInspectorPageCatalogAction' -Parameters $parameters -Message $message `
        -Detail @('Action {0} of {1}.' -f $action.Id, $action.Source) -Context @{ AlwaysRefresh = $true } -AfterRun $after
}

function Get-AdminFolder {
    param([Parameter(Mandatory)][string]$Description)
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    $dialog.Description = $Description
    $dialog.ShowNewFolderButton = $false
    try {
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return [string]$dialog.SelectedPath }
        return ''
    }
    finally { $dialog.Dispose() }
}

function Invoke-PackCheck {
    $folder = Get-AdminFolder -Description 'Select the folder of the action pack.'
    if (-not $folder) { return }
    Start-AdminRead -Label 'Action packs' -Title 'Checking the pack folder' -Function 'Test-DeviceInspectorPack' -NoDevice -Parameters @{ Path = $folder } -OnResult {
        param($r)
        $report = $r[0]
        $lines = @(
            'Pack: {0}' -f $report.Name
            'Folder: {0}' -f $report.Path
            'Passed: {0}' -f (ConvertTo-AdminYesNo $report.Passed)
            'Trusted by: {0}' -f $report.TrustedBy
            'Actions: {0}' -f $report.ActionCount
        ) + @($report.Problems)
        $txtCatalogOutput.Text = $lines -join [Environment]::NewLine
        $txtCatalogSummary.Text = 'The pack folder was checked. Nothing of the pack ran.'
    } -OnFail { $txtCatalogSummary.Text = 'The pack folder was not checked. The log file has the reason.' }
}

function Invoke-PackInstall {
    $folder = Get-AdminFolder -Description 'Select the folder of the action pack to install.'
    if (-not $folder) { return }
    Invoke-DeviceAction -Name 'Install Action Pack' -Function 'Invoke-DeviceInspectorPagePackInstall' -TargetName @([Environment]::MachineName) `
        -Parameters @{ Source = $folder } -Message ('The tool installs the pack of this folder on this computer. Its actions then run from the catalog.{0}{0}{1}' -f [Environment]::NewLine, $folder) `
        -Detail @('Source folder: {0}' -f $folder)
}

$btnCatalogList.Add_Click({ Invoke-ActionCatalogRead })
$txtActionFilter.Add_TextChanged({ Show-ActionList })
$gridCatalogActions.Add_SelectionChanged({ Show-ParameterForm; Update-ControlState })
$btnCatalogRun.Add_Click({ Invoke-CatalogRun })
$btnPackCheck.Add_Click({ Invoke-PackCheck })
$btnPackInstall.Add_Click({ Invoke-PackInstall })
(Get-AdminMenu -Grid $gridCatalogActions -Name 'menuCatalogRun').Add_Click({ Invoke-CatalogRun })
Register-AdminCopy -Grid $gridCatalogActions -ItemName 'menuActionCatalogCopy' -Label 'Actions'
$gridCatalogActions.ContextMenu.Add_Opened({
    $row = $gridCatalogActions.SelectedItem
    $why = Get-PageGate -Rows @($row)
    if (-not $why -and $row.DisabledReason) { $why = [string]$row.DisabledReason }
    Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridCatalogActions -Name 'menuCatalogRun') -Why $why -Tip 'Run the selected action.'
})

# === Remote and admin tools (P24) ===
function Clear-ToolsView {
    param([string]$Message = 'Inspect a device, then select List Tools and Folders.')
    $script:PageData.Remove('Tools')
    $gridTools.ItemsSource = @()
    $gridFolders.ItemsSource = @()
    $txtToolsSummary.Text = $Message
}

function Invoke-ToolsList {
    $computer = Get-ActionTargetName
    if (-not $computer) { Add-LogLine 'Tools: inspect a device first.'; return }
    Start-AdminRead -Label 'Tools' -Title 'Listing tools and folders' -Function 'Get-DeviceInspectorFolder' -OnResult {
        param($r)
        $tools = @(Get-DeviceInspectorTool | ForEach-Object { Add-AdminProperty -Row $_ -Name 'AvailableText' -Value (ConvertTo-AdminYesNo $_.Available); $_ })
        Set-PageData -Key 'Tools' -Data @{ Tools = $tools; Folders = @($r) }
        $gridTools.ItemsSource = $tools
        $gridFolders.ItemsSource = @($r)
        $text = 'Tools and folders for {0}.' -f (Get-ActionTargetName)
        $last = Get-DeviceInspectorToolLastLaunch -Path $script:ActionLogPath -ComputerName (Get-ActionTargetName)
        if ($last) { $text += ' Last launch: {0}, {1}, {2}.' -f $last.Action, $last.StartedAt, $last.Outcome }
        $txtToolsSummary.Text = $text
    } -OnFail { Clear-ToolsView -Message 'The tools and folders were not listed. The log file has the reason.' }
}

function Invoke-ToolStart {
    $row = $gridTools.SelectedItem
    if (-not $row -or -not (Get-PageData -Key 'Tools')) { Add-LogLine 'Tools: select a tool.'; return }
    if (-not $row.Available) { Add-LogLine ('Tools: {0}' -f $row.Message); return }
    $computer = Get-ActionTargetName
    $parameters = @{ Name = [string]$row.Name }
    $site = Get-AdminSite
    if ($site.SiteServer) { $parameters['SiteServer'] = $site.SiteServer }
    if ($site.SiteCode) { $parameters['SiteCode'] = $site.SiteCode }
    $resource = Get-ActionTargetResourceId
    if ($resource -gt 0) { $parameters['ResourceId'] = [uint32]$resource }
    Invoke-DeviceAction -Name ('Start {0}' -f $row.Title) -Function 'Start-DeviceInspectorTool' -TargetName @($computer) -Parameters $parameters `
        -Message ('The tool starts {0} on this computer for the device. You can change the device with that program.' -f $row.Title)
}

function Invoke-FolderOpen {
    $row = $gridFolders.SelectedItem
    if (-not $row -or -not (Get-PageData -Key 'Tools')) { Add-LogLine 'Tools: select a folder.'; return }
    Invoke-DeviceAction -Name 'Open Folder' -Function 'Open-DeviceInspectorFolder' -TargetName @(Get-ActionTargetName) -Parameters @{ Folder = [string]$row.Name } `
        -Message ('The tool opens this folder of the device in File Explorer: {0}' -f $row.Path) -Detail @('Folder: {0}.' -f $row.Path)
}

$btnToolsList.Add_Click({ Invoke-ToolsList })
$btnToolStart.Add_Click({ Invoke-ToolStart })
$btnFolderOpen.Add_Click({ Invoke-FolderOpen })
$gridTools.Add_SelectionChanged({ Update-ControlState })
$gridFolders.Add_SelectionChanged({ Update-ControlState })
(Get-AdminMenu -Grid $gridTools -Name 'menuToolStart').Add_Click({ Invoke-ToolStart })
(Get-AdminMenu -Grid $gridFolders -Name 'menuFolderOpen').Add_Click({ Invoke-FolderOpen })
Register-AdminRowSelect -Grid $gridTools
Register-AdminCopy -Grid $gridFolders -ItemName 'menuFolderCopy' -Label 'Folders'
$gridTools.ContextMenu.Add_Opened({
    $row = $gridTools.SelectedItem
    $why = Get-TargetBlockText -TargetName @(Get-ActionTargetName | Where-Object { $_ })
    if (-not $row) { $why = 'Select a row.' }
    Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridTools -Name 'menuToolStart') -Why $why -Tip 'Start the selected tool for the device.'
})
$gridFolders.ContextMenu.Add_Opened({
    $why = Get-TargetBlockText -TargetName @(Get-ActionTargetName | Where-Object { $_ })
    if (-not $gridFolders.SelectedItem) { $why = 'Select a row.' }
    Set-PageMenuGate -Item (Get-AdminMenu -Grid $gridFolders -Name 'menuFolderOpen') -Why $why -Tip 'Open the selected folder in File Explorer.'
})

# === Workstation report (P25) ===
function Initialize-ReportSection {
    $panelSections.Children.Clear()
    foreach ($section in @(Get-DeviceInspectorReportSection)) {
        $box = New-Object System.Windows.Controls.CheckBox
        $box.Content = ConvertTo-AdminTitle $section.Title
        $box.Tag = [string]$section.Key
        $box.IsChecked = [bool]$section.Shown
        $box.FontSize = 12
        $box.MinWidth = 0
        $box.Margin = '0,0,16,4'
        $box.ToolTip = 'Read this section.'
        [void]$panelSections.Children.Add($box)
    }
}

function Clear-ReportView {
    param([string]$Message = 'Inspect a device, then select Read Report.')
    $script:PageData.Remove('Report')
    $gridReport.ItemsSource = @()
    $txtReportSummary.Text = $Message
}

function Invoke-ReportRead {
    $hidden = [string[]]@($panelSections.Children | Where-Object { -not $_.IsChecked } | ForEach-Object { [string]$_.Tag })
    Start-AdminRead -Label 'Report' -Title 'Reading the report' -Function 'Get-DeviceInspectorWorkstationReport' -Parameters @{ HiddenSection = $hidden } -OnResult {
        param($r)
        $report = $r[0]
        Set-PageData -Key 'Report' -Data $report
        $rows = @(foreach ($section in @($report.Sections)) {
                $title = ConvertTo-AdminTitle $section.Title
                if ($section.Status -ne 'OK' -and @($section.Rows).Count -eq 0) { [pscustomobject]@{ Section = $title; Name = 'Status'; Value = [string]$section.Status } }
                foreach ($row in @($section.Rows)) { [pscustomobject]@{ Section = $title; Name = [string]$row.Name; Value = [string]$row.Value } }
            })
        $gridReport.ItemsSource = $rows
        $txtReportSummary.Text = ('Report of {0}, collected {1}.' -f $report.ComputerName, $report.CollectedAt)
    } -OnFail { Clear-ReportView -Message 'The report was not read. The log file has the reason.' }
}

function Export-Report {
    $report = Get-PageData -Key 'Report'
    if (-not $report) { Add-LogLine 'Report: read the report first.'; return }
    $path = Get-AdminSavePath -Filter 'HTML report (*.html)|*.html|Text file (*.txt)|*.txt' -FileName ('{0}-report.html' -f $report.ComputerName)
    if (-not $path) { return }
    $record = Export-DeviceInspectorWorkstationReport -Report $report -Path $path
    Add-LogLine ('Report: {0}' -f $record.Summary)
}

function Copy-Report {
    $report = Get-PageData -Key 'Report'
    if (-not $report) { Add-LogLine 'Report: read the report first.'; return }
    $record = Copy-DeviceInspectorWorkstationReport -Report $report
    Add-LogLine ('Report: {0}' -f $record.Summary)
}

$btnReportRead.Add_Click({ Invoke-ReportRead })
$btnReportExport.Add_Click({ Export-Report })
$btnReportCopy.Add_Click({ Copy-Report })
Register-AdminCopy -Grid $gridReport -ItemName 'menuReportCopy' -Label 'Report'

# === Event monitoring (P26) ===
# The watch holds its subscription in its own runspace. A timer of the window reads the new events.
$script:Watch = $null
$script:WatchStart = $null
$script:WatchRows = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$script:WatchTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:WatchTimer.Interval = [TimeSpan]::FromSeconds(1)
$gridWatch.ItemsSource = $script:WatchRows

# The runspace of the watch gets the WinRM port and SSL of Options, as every other runspace of the tool does.
function New-WatchRunspace {
    $runspace = New-SuiteBgRunspace -ModulePath $__modulePath -LogPath $script:ToolLogPath
    Set-ShellRunspaceConnection -Runspace $runspace
    return $runspace
}

# Runs one watch function in the runspace of the watch and returns its output.
function Invoke-WatchCommand {
    param([Parameter(Mandatory)]$Runspace, [Parameter(Mandatory)][string]$Command, [hashtable]$Parameters = @{})
    $ps = [powershell]::Create()
    try {
        $ps.Runspace = $Runspace
        [void]$ps.AddCommand($Command)
        foreach ($key in $Parameters.Keys) { [void]$ps.AddParameter($key, $Parameters[$key]) }
        return @($ps.Invoke())
    }
    finally { $ps.Dispose() }
}

function Start-EventWatch {
    $computer = Get-ActionTargetName
    if (-not $computer) { Add-LogLine 'Event monitoring: inspect a device first.'; return }
    if ($script:Watch -or $script:WatchStart) { return }
    $runspace = New-WatchRunspace
    $ps = [powershell]::Create()
    $ps.Runspace = $runspace
    [void]$ps.AddCommand('Start-DeviceInspectorClientEventWatch').AddParameter('ComputerName', $computer)
    $script:WatchStart = @{ Computer = $computer; Runspace = $runspace; PowerShell = $ps; Handle = $ps.BeginInvoke() }
    $txtWatchSummary.Text = 'Connecting to {0}...' -f $computer
    $script:WatchTimer.Start()
    Update-ControlState
}

function Complete-EventWatchStart {
    $start = $script:WatchStart
    $script:WatchStart = $null
    $watch = $null
    try { $watch = @($start.PowerShell.EndInvoke($start.Handle)) | Select-Object -First 1 }
    catch { Write-ErrorLog ('Event monitoring: the watch did not start: {0}' -f $_.Exception.Message) }
    $start.PowerShell.Dispose()
    if (-not $watch) {
        Close-SuiteBgRunspace -Runspace $start.Runspace
        $txtWatchSummary.Text = 'The watch did not start. Check that the device is on and that WinRM is on. The log file has the reason.'
        Update-ControlState
        return
    }
    $script:Watch = @{ Computer = $start.Computer; Runspace = $start.Runspace; Watch = $watch }
    if ($start.Computer -ne (Get-ActionTargetName)) { Stop-EventWatch; return }
    $txtWatchSummary.Text = 'Watching {0}.' -f $start.Computer
    Add-LogLine ('Event monitoring: watching {0}.' -f $start.Computer)
    Update-ControlState
}

function Receive-EventWatch {
    if ($script:WatchStart) {
        if ($script:WatchStart.Handle.IsCompleted) { Complete-EventWatchStart }
        return
    }
    $current = $script:Watch
    if (-not $current) { $script:WatchTimer.Stop(); return }
    if ($current.Computer -ne (Get-ActionTargetName)) { Stop-EventWatch; return }
    try { $items = @(Invoke-WatchCommand -Runspace $current.Runspace -Command 'Receive-DeviceInspectorClientEvent' -Parameters @{ Watch = $current.Watch }) }
    catch {
        Write-ErrorLog ('Event monitoring: the events were not read: {0}' -f $_.Exception.Message)
        Stop-EventWatch
        $txtWatchSummary.Text = 'The watch stopped. The log file has the reason.'
        return
    }
    foreach ($item in $items) {
        Add-AdminProperty -Row $item -Name 'TimeText' -Value ('{0:yyyy-MM-dd HH:mm:ss}' -f $item.Time)
        $script:WatchRows.Add($item)
    }
    while ($script:WatchRows.Count -gt 500) { $script:WatchRows.RemoveAt(0) }
    if ($items.Count -gt 0) { $txtWatchSummary.Text = 'Watching {0}: {1} events.' -f $current.Computer, $script:WatchRows.Count }
}

function Stop-EventWatch {
    if ($script:WatchStart) {
        # The start still runs. It is stopped, its runspace closes without a wait, and the result is not used.
        try {
            [void]$script:WatchStart.PowerShell.BeginStop($null, $null)
            $script:WatchStart.Runspace.CloseAsync()
        }
        catch { Write-ErrorLog ('Event monitoring: the start did not stop cleanly: {0}' -f $_.Exception.Message) }
        $script:WatchStart = $null
    }
    $current = $script:Watch
    $script:Watch = $null
    $script:WatchTimer.Stop()
    if (-not $current) { Update-ControlState; return }
    try { $null = Invoke-WatchCommand -Runspace $current.Runspace -Command 'Stop-DeviceInspectorClientEventWatch' -Parameters @{ Watch = $current.Watch } }
    catch { Write-ErrorLog ('Event monitoring: the watch did not stop cleanly: {0}' -f $_.Exception.Message) }
    Close-SuiteBgRunspace -Runspace $current.Runspace
    $txtWatchSummary.Text = 'The watch of {0} is stopped.' -f $current.Computer
    Update-ControlState
}

function Invoke-PolicyBodyRead {
    $row = $gridWatch.SelectedItem
    if (-not $row -or -not $row.IsPolicyDownloadStart -or -not $script:Watch) { Add-LogLine 'Event monitoring: select a policy download event of the running watch.'; return }
    Start-AdminRead -Label 'Policy body' -Title 'Reading the policy' -Function 'Get-DeviceInspectorPolicyBody' -NoComputerName `
        -Parameters @{ DownloadSource = [string]$row.DownloadSource; ManagementPoint = [string]$script:Watch.Watch.ManagementPoint } -OnResult {
        param($r)
        $body = $r[0]
        $txtWatchDetail.Text = $(if ($body.Succeeded) { [string]$body.Xml } else { [string]$body.Summary })
        Add-LogLine ('Event monitoring: {0}' -f $body.Summary)
    } -OnFail { $txtWatchDetail.Text = 'The policy was not read. The log file has the reason.' }
}

function Clear-WatchList {
    $script:WatchRows.Clear()
    $txtWatchDetail.Text = ''
}

$script:WatchTimer.Add_Tick({ Receive-EventWatch })
$window.Add_Closed({ Stop-EventWatch })
$btnWatchStart.Add_Click({ Start-EventWatch })
$btnWatchStop.Add_Click({ Stop-EventWatch })
$btnWatchClear.Add_Click({ Clear-WatchList })
$btnPolicyBody.Add_Click({ Invoke-PolicyBodyRead })
$gridWatch.Add_SelectionChanged({
    $row = $gridWatch.SelectedItem
    $txtWatchDetail.Text = $(if ($row) { [string](ConvertTo-DeviceInspectorClientEventText -ClientEvent $row) } else { '' })
    Update-ControlState
})
Register-AdminCopy -Grid $gridWatch -ItemName 'menuWatchCopy' -Label 'Client events'

# === All pages ===
# The pages of one device are cleared at the inspection of another device. The site pages stay.
function Clear-AdminPageView {
    Stop-EventWatch
    Clear-WatchList
    $txtWatchSummary.Text = 'Select Start Watching. The watch only reads.'
    $gridDcom.ItemsSource = @()
    $script:PageData.Remove('Dcom')
    $script:SetupDevice = $null
    Set-SetupBox -ManagementPoint '' -SiteCode ''
    $txtSetupValues.Text = ''
    $txtSetupScript.Text = ''
    $txtMaintDetail.Text = ''
    $gridScriptResults.ItemsSource = @()
    $txtScriptOutput.Text = ''
    $txtCatalogOutput.Text = ''
    # The actions that are available depend on the device, so the list is read again.
    $script:ActionRows = @()
    Show-ActionList
    $txtCatalogSummary.Text = 'Select List Actions.'
    Clear-ToolsView
    Clear-ReportView
    Clear-PackPageView
}

function Update-AdminControlState {
    $idle = -not $script:IsBusy
    $has = [bool]$script:Inspection
    $ready = Test-DeviceActionReady
    $reason = Get-DeviceInspectorRunBlock -Run @($script:RunList) -ComputerName (Get-ActionTargetName) -ResourceId (Get-ActionTargetResourceId)
    $on = $script:ActionsEnabled -and $idle

    foreach ($control in $cboMaintShow, $cboLookupShow, $cboScriptShow) { $control.IsEnabled = $idle }
    foreach ($button in $btnWmiCheck, $btnDcomRead, $btnSetupRead, $btnToolsList, $btnReportRead) { $button.IsEnabled = $idle -and $has }
    $btnMaintRun.IsEnabled = $ready -and [bool]$(if ((Get-MaintPart) -eq 'Repairs') { $gridRepairs.SelectedItem } else { $gridMaintActions.SelectedItem })
    $btnDcomReset.IsEnabled = $ready -and [bool]$gridDcom.SelectedItem
    $btnSetupInstall.IsEnabled = $ready
    $btnSetupRemove.IsEnabled = $ready
    $btnSetupScript.IsEnabled = $idle
    $btnSetupRunScript.IsEnabled = $ready -and [bool]([string]$txtSetupScript.Text).Trim()

    foreach ($button in $btnLookupFind, $btnCatalogRead, $btnMembersRead) { $button.IsEnabled = $idle }
    $found = [bool]($script:LookupData -and $script:LookupData.Device)
    $btnReimage.IsEnabled = $on -and $found
    $btnSiteDelete.IsEnabled = $on -and $found
    $btnUseCollection.IsEnabled = $idle -and [bool]$gridCatalog.SelectedItem
    $btnMembersRemove.IsEnabled = $on -and $gridMembers.SelectedItems.Count -gt 0
    $listed = @((Get-BatchNameList).Name).Count -gt 0
    $btnBatchAdd.IsEnabled = $on -and $listed
    $btnBatchRemove.IsEnabled = $on -and $listed

    $btnScriptScan.IsEnabled = $idle
    $chosen = $(if ($script:ScriptSource -eq 'Editor') { [bool]([string]$txtScriptEditor.Text).Trim() } else { [bool]$gridScripts.SelectedItem })
    # A library script that the page cannot give its mandatory parameters stays off, with the reason in the tooltip.
    $scriptReason = ''
    if ($chosen -and $script:ScriptSource -ne 'Editor') {
        $plan = Get-ScriptParameterPlan -Script $gridScripts.SelectedItem
        if ($plan.Kind -eq 'Unsupported') { $scriptReason = [string]$plan.Reason }
    }
    $btnScriptRun.IsEnabled = $ready -and $chosen -and -not $scriptReason
    $btnScriptRunList.IsEnabled = $on -and $chosen -and -not $scriptReason -and @((Get-ScriptTargetList).Name).Count -gt 0
    foreach ($button in $btnSavedCopy, $btnSavedDelete, $btnSavedExport) { $button.IsEnabled = $idle -and [bool]$gridSaved.SelectedItem }
    $btnSavedSave.IsEnabled = $idle

    $btnCatalogList.IsEnabled = $idle
    $btnPackCheck.IsEnabled = $idle
    $btnPackInstall.IsEnabled = $on
    $action = $gridCatalogActions.SelectedItem
    $btnCatalogRun.IsEnabled = $ready -and [bool]($action -and -not $action.DisabledReason)

    $btnToolStart.IsEnabled = $on -and $has -and [bool]$gridTools.SelectedItem
    $btnFolderOpen.IsEnabled = $on -and $has -and [bool]$gridFolders.SelectedItem

    $report = [bool](Get-PageData -Key 'Report')
    $btnReportExport.IsEnabled = $idle -and $report
    $btnReportCopy.IsEnabled = $idle -and $report

    $watching = [bool]($script:Watch -or $script:WatchStart)
    $btnWatchStart.IsEnabled = $idle -and $has -and -not $watching
    $btnWatchStop.IsEnabled = $watching
    $btnPolicyBody.IsEnabled = $idle -and [bool]($script:Watch -and $gridWatch.SelectedItem -and $gridWatch.SelectedItem.IsPolicyDownloadStart)

    foreach ($button in $btnMaintRun, $btnDcomReset, $btnSetupInstall, $btnSetupRemove, $btnSetupRunScript, $btnScriptRun, $btnCatalogRun) { Set-RunTooltip -Button $button -Reason $reason }
    if ($scriptReason) { foreach ($button in $btnScriptRun, $btnScriptRunList) { Set-RunTooltip -Button $button -Reason $scriptReason } }
    else { Set-RunTooltip -Button $btnScriptRunList -Reason '' }
    Update-PackPageControlState
}

$btnViewMaintenance.Add_Click({ Set-ActiveView -View 'Maintenance' })
$btnViewLookup.Add_Click({ Set-ActiveView -View 'Device Lookup' })
$btnViewScripts.Add_Click({ Set-ActiveView -View 'Scripts' })
$btnViewCatalog.Add_Click({ Set-ActiveView -View 'Action Catalog' })
$btnViewTools.Add_Click({ Set-ActiveView -View 'Tools' })
$btnViewReport.Add_Click({ Set-ActiveView -View 'Report' })
$btnViewMonitor.Add_Click({ Set-ActiveView -View 'Event Monitoring' })


# === Endpoint protection, App-V 4.6, RuckZuck and the program update (Q-264) ===
# Every change goes through Invoke-DeviceAction. The RuckZuck catalog and the update check belong to no device.
function ConvertTo-PackText {
    param($Value)
    if ($null -eq $Value) { return '' }
    if ($Value -is [bool]) { return (ConvertTo-AdminYesNo $Value) }
    if ($Value -is [datetime]) { return $Value.ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture) }
    return [string]$Value
}

function Clear-PackPageView {
    Clear-EndpointView
    Clear-AppVView
}

function Update-PackPageControlState {
    $idle = -not $script:IsBusy
    $has = [bool]$script:Inspection
    $ready = Test-DeviceActionReady
    $reason = Get-DeviceInspectorRunBlock -Run @($script:RunList) -ComputerName (Get-ActionTargetName) -ResourceId (Get-ActionTargetResourceId)

    $btnDefenderRead.IsEnabled = $idle -and $has
    foreach ($button in $btnDefenderQuick, $btnDefenderFull, $btnDefenderOn, $btnDefenderOff) { $button.IsEnabled = $ready }

    $btnAppVRead.IsEnabled = $idle -and $has
    $appV = $gridAppV.SelectedItem
    $appVItem = [bool]($appV -and $appV.Kind -in 'Application', 'Package')
    foreach ($button in $btnAppVLoad, $btnAppVUnload, $btnAppVDelete) { $button.IsEnabled = $ready -and $appVItem }
    $btnAppVRepair.IsEnabled = $ready -and [bool]($appV -and $appV.Kind -eq 'Application')

    $btnRzCatalog.IsEnabled = $idle
    $txtRzFilter.IsEnabled = $idle
    $rz = $gridRz.SelectedItem
    $btnRzInstall.IsEnabled = $ready -and [bool]$rz
    $btnRzPage.IsEnabled = $idle -and [bool]($rz -and $rz.ProductUrl)

    $btnUpdateCheck.IsEnabled = $idle
    $btnUpdateInstall.IsEnabled = [string]::IsNullOrEmpty((Get-TargetBlockText -TargetName @([Environment]::MachineName))) -and [bool]($script:UpdateState -and $script:UpdateState.CanInstall)

    foreach ($button in $btnDefenderQuick, $btnDefenderFull, $btnDefenderOn, $btnDefenderOff, $btnAppVLoad, $btnAppVUnload, $btnAppVRepair, $btnAppVDelete, $btnRzInstall) { Set-RunTooltip -Button $button -Reason $reason }
}

# --- Endpoint protection ---
function Clear-EndpointView {
    param([string]$Message = 'Inspect a device, then select Read Status. Scans and protection changes ask for a confirmation and offer a dry run.')
    $script:PageData.Remove('Defender')
    $gridDefender.ItemsSource = @()
    $txtDefenderSummary.Text = $Message
}

function Show-EndpointState {
    $state = Get-PageData -Key 'Defender'
    if (-not $state) { return }
    $rows = @(
        foreach ($pair in @(
                @('Running Mode', 'AMRunningMode'), @('Antivirus Enabled', 'AntivirusEnabled'), @('Real-Time Protection', 'RealTimeProtectionEnabled'),
                @('Tamper Protection', 'IsTamperProtected'), @('Signature Version', 'SignatureVersion'), @('Signatures Updated', 'SignatureLastUpdated'),
                @('Quick Scan Started', 'QuickScanStartTime'), @('Quick Scan Ended', 'QuickScanEndTime'),
                @('Full Scan Started', 'FullScanStartTime'), @('Full Scan Ended', 'FullScanEndTime'))) {
            [pscustomobject]@{ Name = $pair[0]; Value = ConvertTo-PackText $state.($pair[1]) }
        })
    $gridDefender.ItemsSource = $rows
    $txtDefenderSummary.Text = 'Defender state of {0}.' -f (Get-ActionTargetName)
}

function Invoke-EndpointRead {
    Start-AdminRead -Label 'Endpoint Protection' -Title 'Reading Defender' -Function 'Get-DeviceInspectorDefenderStatus' -OnResult {
        param($r)
        Set-PageData -Key 'Defender' -Data @($r)[0]
        Show-EndpointState
        Add-LogLine ('Endpoint Protection: read the Defender state of {0}.' -f (Get-ActionTargetName))
    } -OnFail { Clear-EndpointView -Message 'The Defender state was not read. Check that the device is on, that WinRM is on and that Defender is installed. The log file has the reason.' }
}

function Invoke-EndpointScan {
    param([Parameter(Mandatory)][ValidateSet('Quick', 'Full')][string]$ScanType)
    $message = 'The tool starts a {0} Defender scan on the device. The scan continues on the device after this tool stops waiting. A full scan can use much CPU and disk time.' -f $ScanType.ToLowerInvariant()
    Invoke-DeviceAction -Name ('Defender {0} Scan' -f $ScanType) -Function 'Start-DeviceInspectorDefenderScan' -Parameters @{ ScanType = $ScanType } -Message $message `
        -Detail @('Scan type: {0}.' -f $ScanType) -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Endpoint Protection') { Invoke-EndpointRead } }
}

function Invoke-EndpointRealTime {
    param([Parameter(Mandatory)][ValidateSet('On', 'Off')][string]$State)
    $computer = Get-ActionTargetName
    $parameters = @{ State = $State }
    if ($State -eq 'On') {
        $message = 'The tool turns Defender real-time protection on for {0}.' -f $computer
    } else {
        # The confirmation names the device. It is the confirmation that the module function needs for Off.
        $message = 'The tool turns Defender real-time protection OFF for {0}. The device has no real-time protection until you turn it on again or a policy restores it. Tamper protection refuses this change.' -f $computer
        $parameters['AcknowledgeProtectionOff'] = $true
    }
    Invoke-DeviceAction -Name ('Turn {0} Real-Time Protection' -f $State) -Function 'Set-DeviceInspectorDefenderRealTimeProtection' -Parameters $parameters -Message $message `
        -Detail @('Real-time protection: {0}.' -f $State) -Context @{ AlwaysRefresh = $true } -AfterRun { param($r, $ctx) if (Test-PageShown -View 'Endpoint Protection') { Invoke-EndpointRead } }
}

# --- App-V 4.6 ---
function Clear-AppVView {
    param([string]$Message = 'Inspect a device, then select Read App-V. The page reads the App-V 4.6 client of the device.')
    $script:PageData.Remove('AppV')
    $gridAppV.ItemsSource = @()
    $txtAppVSummary.Text = $Message
}

function Get-AppVDetailText {
    param([Parameter(Mandatory)]$Item)
    switch ($Item.Kind) {
        'Application' { return ('Running: {0}. Last launch: {1}. Cached OSD: {2}' -f $Item.RunningCount, (ConvertTo-PackText $Item.LastLaunch), $Item.CachedOsdPath) }
        'Package' { return ('Cached: {0} percent. In use: {1}. Locked: {2}. Source: {3}' -f (ConvertTo-PackText $Item.CachedPercentage), (ConvertTo-PackText $Item.InUse), (ConvertTo-PackText $Item.Locked), $Item.SftPath) }
        default { return [string]$Item.Value }
    }
}

function Show-AppVList {
    $data = Get-PageData -Key 'AppV'
    if (-not $data) { return }
    $rows = @($data.Items)
    foreach ($row in $rows) { Add-AdminProperty -Row $row -Name 'DetailText' -Value (Get-AppVDetailText -Item $row) }
    $gridAppV.ItemsSource = $rows
    $summary = '{0} applications and {1} packages on {2}, read {3}.' -f @($rows | Where-Object Kind -EQ 'Application').Count, @($rows | Where-Object Kind -EQ 'Package').Count, $data.ComputerName, $data.ReadAt
    $txtAppVSummary.Text = $summary + (Write-PageProblem -Label 'App-V 4.6' -Result $data)
}

function Invoke-AppVRead {
    Start-AdminRead -Label 'App-V 4.6' -Title 'Reading App-V' -Function 'Get-DeviceInspectorAppV' -OnResult {
        param($r)
        Set-PageData -Key 'AppV' -Data @($r)[0]
        Show-AppVList
    } -OnFail { Clear-AppVView -Message 'The App-V client was not read. Check that the device is on and that WinRM is on. The log file has the reason.' }
}

function Invoke-AppVAction {
    param([Parameter(Mandatory)][ValidateSet('Load', 'Unload', 'Repair', 'Delete')][string]$Operation)
    $row = $gridAppV.SelectedItem
    if (-not $row -or -not (Get-PageData -Key 'AppV') -or $row.Kind -notin 'Application', 'Package') { Add-LogLine 'App-V 4.6: select an application or a package.'; return }
    if ($Operation -eq 'Repair' -and $row.Kind -ne 'Application') { Add-LogLine 'App-V 4.6: a package has no repair.'; return }
    $nl = [Environment]::NewLine
    $what = $(if ($row.Kind -eq 'Application') { '{0} {1}' -f $row.Name, $row.Version } else { [string]$row.Name })
    $message = 'The tool runs sftmime.exe of the App-V client on the device: {0} the App-V {1}.{2}{2}{3}' -f $Operation.ToLowerInvariant(), $row.Kind.ToLowerInvariant(), $nl, $what
    if ($Operation -eq 'Delete') { $message += $nl + $nl + 'Delete removes the item from the client cache. A user cannot start it until it is added again.' }
    Invoke-DeviceAction -Name ('App-V {0}' -f $Operation) -Function 'Invoke-DeviceInspectorAppVAction' `
        -Parameters @{ Target = [string]$row.Kind; Operation = $Operation; Name = [string]$row.Name; Version = [string]$row.Version } `
        -Message $message -Detail @('{0}: {1}.' -f $row.Kind, $what) -Context @{ AlwaysRefresh = $true } `
        -AfterRun { param($r, $ctx) if (Test-PageShown -View 'App-V 4.6') { Invoke-AppVRead } }
}

# --- RuckZuck ---
function Show-RzList {
    $rows = @(Select-DeviceInspectorRuckZuckPackage -Catalog @($script:RzCatalog) -Text ([string]$txtRzFilter.Text))
    foreach ($row in $rows) { Add-AdminProperty -Row $row -Name 'CategoryText' -Value (@($row.Categories) -join ', ') }
    $gridRz.ItemsSource = $rows
    if (@($script:RzCatalog).Count -gt 0) { $txtRzSummary.Text = '{0} of {1} packages. An install sends the name, vendor and version of the product to the RuckZuck client of the device.' -f $rows.Count, @($script:RzCatalog).Count }
}

function Invoke-RzCatalog {
    Start-AdminRead -Label 'RuckZuck' -Title 'Reading the RuckZuck catalog' -NoDevice -Function 'Get-DeviceInspectorRuckZuckCatalog' -OnResult {
        param($r)
        $script:RzCatalog = @($r | Where-Object { $_ })
        Show-RzList
        Add-LogLine ('RuckZuck: read {0} packages from the catalog.' -f @($script:RzCatalog).Count)
    } -OnFail { $txtRzSummary.Text = 'The catalog was not read. Check the connection to ruckzuck.tools. The log file has the reason.' }
}

function Invoke-RzInstall {
    $row = $gridRz.SelectedItem
    if (-not $row) { Add-LogLine 'RuckZuck: select a package.'; return }
    $nl = [Environment]::NewLine
    $message = 'The tool starts the RuckZuck client (RZGet.exe) on the device. The client installs this package from the RuckZuck catalog.{0}{0}{1} {2}, {3}{0}{0}The tool sends the name, the vendor and the version to the client and nothing else. The client must be on the device with a valid signature. The catalog is a third-party service: the tool cannot verify the package.' -f $nl, $row.ProductName, $row.ProductVersion, $row.Manufacturer
    Invoke-DeviceAction -Name 'Install RuckZuck Package' -Function 'Install-DeviceInspectorRuckZuckPackage' `
        -Parameters @{ ProductName = [string]$row.ProductName; Manufacturer = [string]$row.Manufacturer; ProductVersion = [string]$row.ProductVersion } `
        -Message $message -Detail @('Package: {0} {1}.' -f $row.ProductName, $row.ProductVersion) -Context @{ AlwaysRefresh = $true }
}

function Invoke-RzProductPage {
    $row = $gridRz.SelectedItem
    if (-not $row) { Add-LogLine 'RuckZuck: select a package.'; return }
    try {
        $url = Open-DeviceInspectorRuckZuckProductPage -Package $row
        if ($url) { Add-LogLine ('RuckZuck: opened the product page of {0}.' -f $row.ProductName) } else { Add-LogLine ('RuckZuck: {0} has no product page.' -f $row.ProductName) }
    } catch {
        Write-ErrorLog ('RuckZuck: the browser did not start: {0}' -f $_.Exception.Message)
        Add-LogLine 'RuckZuck: the browser did not start. The log file has the reason.'
    }
}

# --- Program update ---
function Clear-UpdateView {
    $script:UpdateState = $null
    $gridUpdate.ItemsSource = @()
    $txtUpdateSummary.Text = 'Select Check for Update. An update installs only from a suite install, with the signed installer.'
}

function Invoke-UpdateCheck {
    Start-AdminRead -Label 'Program Update' -Title 'Checking for an update' -NoDevice -Function 'Get-DeviceInspectorUpdateState' -Parameters @{ Path = $PSScriptRoot } -OnResult {
        param($r)
        $state = @($r)[0]
        $script:UpdateState = $state
        $gridUpdate.ItemsSource = @(
            [pscustomobject]@{ Name = 'Source'; Value = [string]$state.Source }
            [pscustomobject]@{ Name = 'Current Version'; Value = [string]$state.Current }
            [pscustomobject]@{ Name = 'Latest Version'; Value = [string]$state.Latest }
            [pscustomobject]@{ Name = 'Update Available'; Value = ConvertTo-AdminYesNo $state.Available }
            [pscustomobject]@{ Name = 'Release Page'; Value = [string]$state.ReleaseUrl }
        )
        if ($state.Error) { Write-ErrorLog ('Program Update: {0}' -f $state.Error) }
        $txtUpdateSummary.Text = [string]$state.Summary
        Add-LogLine ('Program Update: {0}' -f $state.Summary)
    } -OnFail { Clear-UpdateView; $txtUpdateSummary.Text = 'The update check failed. Check the connection. The log file has the reason.' }
}

function Invoke-UpdateInstall {
    $why = Get-TargetBlockText -TargetName @([Environment]::MachineName)
    if ($why) { Add-LogLine ('Install Update: {0}' -f $why); return }
    if (-not ($script:UpdateState -and $script:UpdateState.CanInstall)) { Add-LogLine 'Install Update: select Check for Update first. No suite update is ready.'; return }
    $nl = [Environment]::NewLine
    $message = 'The tool downloads the suite installer of version {0}, checks its SHA-256 and its signature, and starts it after this window closes. The installer replaces every suite tool.{1}{1}Save your work in the other suite tools first.' -f $script:UpdateState.Latest, $nl
    $choice = Show-ActionConfirmDialog -Title 'Install Update' -Message $message -Devices @([Environment]::MachineName)
    if ($choice -eq 'Cancel') { Add-LogLine 'Install Update: cancelled.'; return }
    $dry = ($choice -eq 'DryRun')
    Add-LogLine ('Install Update: STARTED{0}.' -f $(if ($dry) { ' (dry run)' } else { '' }))
    Start-BackgroundWork -Title 'Installing the update' -Step 'Checking the release...' -Arguments @{ Path = $PSScriptRoot; DryRun = $dry } -Work {
        param($A, $State)
        try {
            $p = @{ Path = $A.Path }
            if ($A.DryRun) { $p['DryRun'] = $true }
            $State.Result = Install-DeviceInspectorUpdate @p
        }
        catch { $State.ErrorMsg = [string]$_.Exception.Message }
        finally { $State.Done = $true }
    } -OnDone {
        param($State)
        Update-StatusBarSummary
        $result = $State.Result
        if ($State.ErrorMsg -or -not $result) {
            Write-ErrorLog ('Install Update: {0}' -f $State.ErrorMsg)
            Add-LogLine 'Install Update: the update did not start. The log file has the reason.'
            return
        }
        foreach ($line in @($result.Detail)) { if ($line) { Write-ErrorLog ('Install Update: {0}' -f $line) } }
        $record = New-DeviceInspectorActionRecord -Action 'Install update' -ComputerName ([Environment]::MachineName) -DryRun ([bool]$result.DryRun) -Succeeded ([bool]$result.Succeeded) -Summary ([string]$result.Summary) -Steps @() -Detail @($result.Detail | ForEach-Object { [string]$_ })
        Write-ActionResult -Result $record
        if ($result.Succeeded -and $result.MustClose -and -not $result.DryRun) { $window.Close() }
    }
}

$btnViewEndpoint.Add_Click({ Set-ActiveView -View 'Endpoint Protection' })
$btnViewAppV.Add_Click({ Set-ActiveView -View 'App-V 4.6' })
$btnViewRuckZuck.Add_Click({ Set-ActiveView -View 'RuckZuck' })
$btnViewProgramUpdate.Add_Click({ Set-ActiveView -View 'Program Update' })

$btnDefenderRead.Add_Click({ Invoke-EndpointRead })
$btnDefenderQuick.Add_Click({ Invoke-EndpointScan -ScanType 'Quick' })
$btnDefenderFull.Add_Click({ Invoke-EndpointScan -ScanType 'Full' })
$btnDefenderOn.Add_Click({ Invoke-EndpointRealTime -State 'On' })
$btnDefenderOff.Add_Click({ Invoke-EndpointRealTime -State 'Off' })
Register-AdminCopy -Grid $gridDefender -ItemName 'menuDefenderCopy' -Label 'Endpoint Protection'

$btnAppVRead.Add_Click({ Invoke-AppVRead })
$btnAppVLoad.Add_Click({ Invoke-AppVAction -Operation 'Load' })
$btnAppVUnload.Add_Click({ Invoke-AppVAction -Operation 'Unload' })
$btnAppVRepair.Add_Click({ Invoke-AppVAction -Operation 'Repair' })
$btnAppVDelete.Add_Click({ Invoke-AppVAction -Operation 'Delete' })
$gridAppV.Add_SelectionChanged({ Update-ControlState })
Register-AdminCopy -Grid $gridAppV -ItemName 'menuAppVCopy' -Label 'App-V 4.6'

$btnRzCatalog.Add_Click({ Invoke-RzCatalog })
$btnRzInstall.Add_Click({ Invoke-RzInstall })
$btnRzPage.Add_Click({ Invoke-RzProductPage })
$txtRzFilter.Add_TextChanged({ Show-RzList })
$gridRz.Add_SelectionChanged({ Update-ControlState })
Register-AdminCopy -Grid $gridRz -ItemName 'menuRzCopy' -Label 'RuckZuck'

$btnUpdateCheck.Add_Click({ Invoke-UpdateCheck })
$btnUpdateInstall.Add_Click({ Invoke-UpdateInstall })
Register-AdminCopy -Grid $gridUpdate -ItemName 'menuUpdateCopy' -Label 'Program Update'

# The first fill of the pages runs last, after every function above exists.
Initialize-MaintList
Initialize-ReportSection
Show-MaintPart
