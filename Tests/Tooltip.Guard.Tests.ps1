#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '5.1.0' }
# Tooltip guard. It parses MainWindow.xaml and the XAML here-strings of the start script, and checks that each control
# of the audit list has a tooltip. It creates no WPF control, opens no window and needs no ConfigMgr.
#
# Rules:
#   1. Each x:Name of the audit list exists once in the XAML of the app, and the control has a ToolTip attribute.
#   2. The tooltip is not empty, holds ASCII only, ends with a period and has at most 160 characters.
#
# A button that gets its tooltip from code (it shows the reason it is off) is not in the list. A context menu item has a
# tooltip in the XAML; the code replaces it when the menu opens.

BeforeAll {
    $script:TtRepoRoot = Split-Path -Parent $PSScriptRoot
    $script:TtNamespace = 'http://schemas.microsoft.com/winfx/2006/xaml/presentation'
    $script:TtKeyNamespace = 'http://schemas.microsoft.com/winfx/2006/xaml'
    $script:TtMaxLength = 160

    # The controls of the audit (Q-103): x:Name values of controls that had no tooltip.
    $script:TtAudited = @(
        'txtDevice', 'txtListName', 'txtListCollection', 'txtAppFilter', 'btnCancelWork',
        'btnCatConnection', 'btnCatAbout', 'btnCatUpdates', 'chkUpdateAuto', 'txtUpdateInterval', 'txtSmsProvider', 'txtSiteCode',
        'btnActionRun', 'btnActionDryRun', 'btnWait', 'btnCloseAnyway',
        'menuUninstallApp', 'menuRepairApp', 'menuInstallSelected', 'menuInstallAll', 'menuRemoveCollection', 'menuAddCollection',
        'btnViewLogs', 'btnLogsRefresh', 'cboLogLines', 'txtLogFilter', 'cboLogType', 'gridLogFiles', 'gridLogEntries', 'splitLogs', 'txtLogMessage',
        'btnViewCache', 'btnCacheRefresh', 'gridCache', 'menuDeleteCache',
        'btnViewFacts', 'btnViewDeployments', 'btnViewBaselines', 'btnViewServices', 'btnViewProcesses', 'btnViewHealth',
        'btnViewActions', 'btnServicesRefresh', 'txtServiceFilter', 'chkServiceClientOnly', 'gridServices', 'txtServiceDetail',
        'splitServices', 'btnHealthRefresh', 'cboHealthShow', 'gridHealthChecks', 'gridClientChecks', 'gridComponents',
        'btnRunClientAction', 'btnActionLog', 'btnHistoryRefresh', 'gridClientActions', 'gridActionHistory', 'splitActions',
        'btnProcessRefresh', 'txtProcessFilter', 'gridProcesses', 'txtRunCommand', 'btnStartProcess', 'btnBaselineRefresh',
        'txtBaselineFilter', 'btnBaselineEvaluate', 'gridBaselines', 'gridBaselineItems', 'splitBaselines', 'cboFactsShow',
        'btnFactsRefresh', 'gridHardware', 'gridEvents', 'gridAgentSettings', 'gridPower', 'gridVariables',
        'btnDeploymentsRefresh', 'cboDeploymentShow', 'txtDeploymentFilter', 'chkUserExperience', 'chkNotInstalled', 'chkHideTaskSequence',
        'btnEvalMachine', 'btnEvalUser', 'btnEvalGlobal', 'gridDeployedApps', 'gridDeployedPrograms', 'gridProductDetail',
        'txtDeploymentDetail', 'splitDeployments', 'menuServiceStart', 'menuServiceStop', 'menuServiceStopDependent', 'menuServiceRestart',
        'menuServiceRestartDependent', 'menuServiceStartType', 'menuStartAutomatic', 'menuStartDelayed', 'menuStartManual', 'menuStartDisabled',
        'menuServiceCopyPath', 'menuServiceCopyJson', 'menuHealthCopy', 'menuHealthLog', 'menuCheckCopy', 'menuComponentCopy',
        'menuRunClientAction', 'menuActionLog', 'menuProcessStop', 'menuProcessCopyCommand', 'menuProcessCopyPath', 'menuProcessCopyJson',
        'menuBaselineEvaluate', 'menuBaselineCopy', 'menuHardwareCopy', 'menuEventCopy', 'menuSettingChange', 'menuSettingOpen',
        'menuSettingCopy', 'menuPowerCopy', 'menuVariableCopy', 'menuAppInstall', 'menuAppUninstall', 'menuAppRepair',
        'menuAppCancel', 'menuAppCopy', 'menuAppLogs', 'menuProgramRerun', 'menuProgramPolicy', 'menuProgramCopy',
        'menuProgramLogs', 'menuProductCopy', 'cboChoice', 'txtValue', 'chkOption', 'btnValueOk',
        'btnValueCancel',
        'btnViewUserApps', 'btnViewHistory', 'btnViewClientUpdates', 'btnViewWindows', 'btnViewRemote', 'btnViewMessages', 'btnViewWmi',
        'btnGpResult', 'gridResource', 'menuResourceCopy', 'btnRemoteRead', 'btnWinRmOn', 'btnWinRmRestore', 'btnRemoteControl',
        'btnRemoteConsole', 'gridRemote', 'menuRemoteCopy', 'btnUserAppsRefresh', 'btnUserAppsApprove', 'cboUserAppUser', 'gridUserApps', 'menuUserInstall',
        'menuUserUninstall', 'menuUserRepair', 'menuUserCancel', 'menuUserDeny', 'menuUserCopy', 'splitUserApps',
        'txtUserAppsDetail', 'btnHistoryList', 'cboHistoryShow', 'txtHistoryFilter', 'btnHistoryUsers', 'btnHistoryDelete', 'btnHistoryRestore',
        'gridHistory', 'menuHistoryDelete', 'menuHistoryCopy', 'gridHistoryBackups', 'menuBackupRestore', 'menuBackupCopy', 'splitHistory',
        'txtHistoryDetail', 'btnClientUpdatesList', 'cboClientUpdatesShow', 'txtClientUpdatesFilter', 'chkRequiredOnly', 'chkMissingOnly', 'chkHideDuplicates',
        'btnUpdateSelected', 'btnUpdateRequired', 'btnUpdateMandatory', 'gridClientUpdates', 'menuUpdInstall', 'menuUpdCopy', 'menuUpdLogs',
        'menuUpdLogUpdatesDeployment', 'menuUpdLogUpdatesHandler', 'menuUpdLogWUAHandler', 'menuUpdLogScanAgent', 'gridUpdateStatus', 'menuStatusCopy', 'splitClientUpdates',
        'txtClientUpdatesDetail', 'btnWindowsList', 'cboWindowsShow', 'cboCalendarDays', 'chkHideBusinessHours', 'btnWindowsDelete', 'btnWindowsRestore',
        'txtWindowStart', 'txtWindowMinutes', 'cboWindowType', 'btnWindowCreate', 'gridWindows', 'menuWindowDelete', 'menuWindowDeleteAll',
        'menuWindowCopy', 'gridWindowCalendar', 'menuCalendarCopy', 'gridWindowBackups', 'menuWindowRestore', 'menuWindowBackupCopy', 'btnMessagesList',
        'cboMessageHours', 'cboMessageSeverity', 'txtMessageComponent', 'chkExactMachine', 'btnMessageText', 'gridMessages', 'menuMessageCopy',
        'splitMessages', 'txtMessageDetail', 'cboWmiNamespace', 'btnWmiClasses', 'txtWmiClassFilter', 'cboWmiMaximum', 'btnWmiInstances',
        'cboWmiQuery', 'btnWmiQuery', 'gridWmiClasses', 'gridWmiInstances', 'menuWmiPath', 'menuWmiSnippet', 'menuWmiCopy',
        'menuWmiReread', 'splitWmi', 'gridWmiProperties', 'menuWmiPropertyCopy', 'txtWmiText',
        # The pages of steps P20 to P26.
        'btnViewMaintenance', 'btnViewLookup', 'btnViewScripts', 'btnViewCatalog', 'btnViewTools', 'btnViewReport', 'btnViewMonitor',
        'cboMaintShow', 'btnMaintRun', 'btnWmiCheck', 'btnDcomRead', 'btnDcomReset', 'btnSetupRead', 'btnSetupInstall',
        'btnSetupRemove', 'btnSetupScript', 'btnSetupRunScript', 'gridMaintActions', 'menuMaintRun', 'menuMaintLog', 'gridRepairs',
        'menuRepairRun', 'gridDcom', 'menuDcomReset', 'menuDcomCopy', 'txtSetupMp', 'txtSetupCode', 'chkSetupClearCache',
        'txtSetupValues', 'splitMaint', 'txtMaintDetail', 'txtSetupScript', 'cboLookupShow', 'txtLookupText', 'btnLookupFind',
        'txtReimageId', 'btnReimage', 'btnSiteDelete', 'gridCandidates', 'menuCandidateCopy', 'splitLookup', 'gridCard',
        'menuCardCopy', 'btnCatalogRead', 'txtCatalogFilter', 'btnUseCollection', 'gridCatalog', 'menuCatalogUse', 'menuCatalogCopy',
        'txtBatchCollection', 'btnMembersRead', 'btnMembersRemove', 'gridMembers', 'menuMembersRemove', 'menuMembersCopy', 'splitBatch',
        'txtBatchNames', 'btnBatchAdd', 'btnBatchRemove', 'gridBatchResult', 'menuBatchCopy', 'cboScriptShow', 'btnScriptRun',
        'btnScriptRunList', 'chkScriptUnsigned', 'chkScriptAnySigner', 'txtScriptTargets', 'btnScriptAddSelected', 'btnScriptScan', 'txtScriptFilter',
        'btnScriptFolder', 'gridScripts', 'menuScriptCopy', 'splitScripts', 'txtScriptPreview', 'gridSaved', 'menuSavedDelete',
        'splitEditor', 'txtSavedName', 'btnSavedSave', 'btnSavedCopy', 'btnSavedDelete', 'btnSavedExport', 'txtScriptEditor',
        'gridScriptResults', 'menuScriptResultCopy', 'splitResults', 'txtScriptOutput', 'btnCatalogList', 'txtActionFilter', 'btnCatalogRun',
        'btnPackCheck', 'btnPackInstall', 'gridCatalogActions', 'menuCatalogRun', 'menuActionCatalogCopy', 'splitCatalog', 'splitParameters',
        'txtCatalogOutput', 'btnToolsList', 'btnToolStart', 'btnFolderOpen', 'gridTools', 'menuToolStart', 'splitTools',
        'gridFolders', 'menuFolderOpen', 'menuFolderCopy', 'btnReportRead', 'btnReportExport', 'btnReportCopy', 'gridReport',
        'menuReportCopy', 'btnWatchStart', 'btnWatchStop', 'btnWatchClear', 'btnPolicyBody', 'gridWatch', 'menuWatchCopy',
        'splitWatch', 'txtWatchDetail',
        # The pages of Defender, App-V 4.6, RuckZuck and the program update (Q-264).
        'btnViewEndpoint', 'btnViewAppV', 'btnViewRuckZuck', 'btnViewProgramUpdate',
        'btnDefenderRead', 'btnDefenderQuick', 'btnDefenderFull', 'btnDefenderOn', 'btnDefenderOff', 'gridDefender', 'menuDefenderCopy',
        'btnAppVRead', 'btnAppVLoad', 'btnAppVUnload', 'btnAppVRepair', 'btnAppVDelete', 'gridAppV', 'menuAppVCopy',
        'btnRzCatalog', 'btnRzInstall', 'btnRzPage', 'txtRzFilter', 'gridRz', 'menuRzCopy',
        'btnUpdateCheck', 'btnUpdateInstall', 'gridUpdate', 'menuUpdateCopy'
    )

    # Every XAML document of the app: MainWindow.xaml and the XAML here-strings of the start script.
    function Get-TtDocument {
        $docs = @()
        $xamlPath = Join-Path $script:TtRepoRoot 'MainWindow.xaml'
        $docs += @{ Source = 'MainWindow.xaml'; Text = (Get-Content -LiteralPath $xamlPath -Raw) }
        foreach ($strScript in 'start-deviceinspector.ps1', 'DeviceInspector.Shell.ps1') {
        $scriptPath = Join-Path $script:TtRepoRoot $strScript
        $tokens = $null; $errors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseInput((Get-Content -LiteralPath $scriptPath -Raw), [ref]$tokens, [ref]$errors)
        $nodes = $ast.FindAll({ param($n) $n -is [System.Management.Automation.Language.StringConstantExpressionAst] -and $n.StringConstantType -in 'SingleQuotedHereString', 'DoubleQuotedHereString' }, $true)
        $i = 0
        foreach ($n in @($nodes)) {
            if ($n.Value -notmatch ('^\s*<[^>]*xmlns="' + [regex]::Escape($script:TtNamespace) + '"')) { continue }
            $i++
            $docs += @{ Source = ('{0} here-string {1}' -f $strScript, $i); Text = $n.Value }
        }
        }
        return $docs
    }

    # The elements with a given x:Name in a XAML text.
    function Get-TtElement {
        param([string]$Text, [string]$Name)
        [xml]$x = $Text
        $found = @()
        foreach ($el in @($x.SelectNodes('//*'))) {
            $n = $el.GetAttribute('Name', $script:TtKeyNamespace)
            if (-not $n) { $n = $el.GetAttribute('Name') }
            if ($n -eq $Name) { $found += $el }
        }
        return $found
    }

    # The problems of the tooltip text of one control.
    function Get-TtTextProblem {
        param([string]$Name, [AllowNull()][string]$Tip)
        $found = New-Object System.Collections.Generic.List[string]
        if ([string]::IsNullOrWhiteSpace($Tip)) { [void]$found.Add(('{0}: the tooltip is missing or empty' -f $Name)); return @($found) }
        if ($Tip -match '[^\x20-\x7E]') { [void]$found.Add(('{0}: the tooltip holds a character that is not ASCII' -f $Name)) }
        if (-not $Tip.TrimEnd().EndsWith('.')) { [void]$found.Add(('{0}: the tooltip does not end with a period' -f $Name)) }
        if ($Tip.Length -gt $script:TtMaxLength) { [void]$found.Add(('{0}: the tooltip has {1} characters, the limit is {2}' -f $Name, $Tip.Length, $script:TtMaxLength)) }
        return @($found)
    }
}

Describe 'Tooltip guard' {
    It 'finds the main window and the dialog here-strings (the scan is not empty)' {
        $docs = @(Get-TtDocument)
        $docs.Count | Should -BeGreaterThan 1
        $docs[0].Source | Should -Be 'MainWindow.xaml'
    }

    It 'finds each audited control once' {
        $docs = @(Get-TtDocument)
        $v = @()
        foreach ($name in $script:TtAudited) {
            $count = 0
            foreach ($d in $docs) { $count += @(Get-TtElement -Text $d.Text -Name $name).Count }
            if ($count -ne 1) { $v += ('{0}: found {1} times, expected 1' -f $name, $count) }
        }
        ($v -join [Environment]::NewLine) | Should -BeNullOrEmpty
    }

    It 'gives each audited control a tooltip of ASCII text that ends with a period' {
        $docs = @(Get-TtDocument)
        $v = @()
        foreach ($name in $script:TtAudited) {
            foreach ($d in $docs) {
                foreach ($el in @(Get-TtElement -Text $d.Text -Name $name)) {
                    $v += @(Get-TtTextProblem -Name ('{0} ({1})' -f $name, $d.Source) -Tip $el.GetAttribute('ToolTip'))
                }
            }
        }
        ($v -join [Environment]::NewLine) | Should -BeNullOrEmpty
    }

    It 'reports a missing, a non-ASCII, an unfinished and a long tooltip (the check itself works)' {
        @(Get-TtTextProblem -Name 'a' -Tip '').Count | Should -Be 1
        @(Get-TtTextProblem -Name 'a' -Tip ('Caf' + [char]0xE9 + '.')).Count | Should -Be 1
        @(Get-TtTextProblem -Name 'a' -Tip 'No period').Count | Should -Be 1
        @(Get-TtTextProblem -Name 'a' -Tip (('x' * 161) + '.')).Count | Should -Be 1
        @(Get-TtTextProblem -Name 'a' -Tip 'Good tip.').Count | Should -Be 0
    }
}

Describe 'Every context menu item has a tooltip before the menu opens' {
    It 'gives each MenuItem of MainWindow.xaml a ToolTip' {
        [xml]$x = Get-Content -LiteralPath (Join-Path $script:TtRepoRoot 'MainWindow.xaml') -Raw
        $items = @($x.SelectNodes('//*') | Where-Object { $_.LocalName -eq 'MenuItem' })
        $items.Count | Should -BeGreaterThan 0
        @($items | Where-Object { -not $_.GetAttribute('ToolTip') } | ForEach-Object { $_.GetAttribute('Header') }) | Should -BeNullOrEmpty
    }
}
