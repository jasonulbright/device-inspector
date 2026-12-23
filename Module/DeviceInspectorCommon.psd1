@{
    RootModule        = 'DeviceInspectorCommon.psm1'
    ModuleVersion     = '2026.12.23.0033'
    GUID              = '5b0d6f0e-6f6c-4c52-9a53-3a0d2f4c9b11'
    Author            = 'Jason Ulbright'
    Description       = 'Inspection of one device: the discovery data and hardware inventory of the site, plus the operating system and the Configuration Manager client of the device itself. Optional actions with a dry run and an action log.'
    PowerShellVersion = '5.1'

    FunctionsToExport = @(
        # Logging and settings come from the vendored SuiteCommon module
        # (Lib\SuiteCommon), imported globally by the root module.

        # Inspection
        'Get-DeviceInspection'
        'ConvertTo-DeviceInspectionReport'
        'Get-DeviceInspectionPatchVerdict'
        'ConvertTo-DeviceInspectionVerdictLine'

        # Read-only panels
        'Get-DeviceInspectorClientLogList'
        'Read-DeviceInspectorClientLog'
        'ConvertFrom-DeviceInspectorLogText'
        'Select-DeviceInspectorLogEntry'
        'Test-DeviceInspectorLogName'
        'Get-DeviceInspectorClientCache'

        # Rows and texts of the window pages
        'ConvertTo-DeviceInspectorHardwareRow'
        'ConvertTo-DeviceInspectorAgentSettingRow'
        'ConvertTo-DeviceInspectorConfigItemRow'
        'ConvertTo-DeviceInspectorServiceDetailText'
        'ConvertTo-DeviceInspectorProgramDetailText'
        'ConvertTo-DeviceInspectorProcessDetailText'
        'ConvertTo-DeviceInspectorApplicationDetailText'
        'ConvertTo-DeviceInspectorProductDetailText'
        'Get-DeviceInspectorApplicationActionBlock'
        'ConvertTo-DeviceInspectorRemoteRow'
        'ConvertTo-DeviceInspectorResourceRow'
        'ConvertTo-DeviceInspectorFieldText'

        # Window support
        'Test-DeviceInspectorInput'
        'Test-DeviceInspectorConsole'
        'ConvertTo-DeviceInspectionFactRow'
        'ConvertTo-DeviceInspectionApplicationRow'
        'ConvertTo-DeviceInspectionUpdateRow'
        'ConvertTo-DeviceInspectionCollectionRow'
        'ConvertTo-DeviceInspectionDeploymentRow'
        'ConvertTo-DeviceInspectionJson'
        'ConvertTo-DeviceInspectionHtml'
        'Write-DeviceInspectionFile'
        'Resolve-DeviceInspectorReportsPath'
        'Resolve-DeviceInspectorActionLogPath'
        'Write-DeviceInspectionFullLog'
        'Test-DeviceInspectionInventory'
        'Get-DeviceInspectorActionBlock'
        'Get-DeviceInspectorCollectionList'
        'Select-DeviceInspectorAddableCollection'
        'Get-DeviceInspectorDeviceList'
        'Invoke-DeviceInspectorPolicyUpdate'
        'Invoke-DeviceInspectorFullInventory'
        'Invoke-DeviceInspectorInventoryRepair'
        'Invoke-DeviceInspectorUpdateInstall'
        'Invoke-DeviceInspectorApplicationAction'
        'Invoke-DeviceInspectorCacheDelete'
        'Invoke-DeviceInspectorCollectionChange'
        'ConvertTo-DeviceInspectorActionText'
        'Write-DeviceInspectorActionLog'
        'New-DeviceInspectorActionRecord'
        'New-DeviceInspectorActionId'
        'New-DeviceInspectorActionRun'
        'Get-DeviceInspectorRunningAction'
        'Get-DeviceInspectorRunBlock'
        'Get-DeviceInspectorDeviceKey'
        'Test-DeviceInspectorRunFinished'
        'Resolve-DeviceInspectorRunResult'
        'Register-DeviceInspectorActionRun'
        'Unregister-DeviceInspectorActionRun'
        'Add-DeviceInspectorActionId'
        'Write-DeviceInspectorCloseLog'
        'Get-DeviceInspectorCloseWarningText'
        'Get-DeviceInspectorApplicationLabel'
        'Test-DeviceInspectorProcessOwner'
        'Test-DeviceInspectorExitNeeded'

        # Services
        'Get-DeviceInspectorService'
        'Select-DeviceInspectorService'
        'ConvertTo-DeviceInspectorServiceJson'
        'Get-DeviceInspectorServiceWarning'
        'Invoke-DeviceInspectorServiceAction'
        'Invoke-DeviceInspectorServiceStartTypeChange'

        # Client actions
        'Get-DeviceInspectorClientAction'
        'Invoke-DeviceInspectorClientAction'
        'Get-DeviceInspectorClientActionHistory'

        # Processes
        'Get-DeviceInspectorProcessList'
        'Select-DeviceInspectorProcess'
        'ConvertTo-DeviceInspectorProcessJson'
        'Invoke-DeviceInspectorProcessStop'
        'Invoke-DeviceInspectorProcessStart'

        # Compliance baselines
        'Get-DeviceInspectorBaselineList'
        'Select-DeviceInspectorBaseline'
        'ConvertFrom-DeviceInspectorComplianceReport'
        'ConvertTo-DeviceInspectorBaselineJson'
        'Invoke-DeviceInspectorBaselineEvaluation'

        # Device facts and client agent settings
        'Get-DeviceInspectorHardwareFact'
        'Get-DeviceInspectorClientEvent'
        'Get-DeviceInspectorAgentSetting'
        'Set-DeviceInspectorAgentSetting'
        'Get-DeviceInspectorPowerSetting'
        'Get-DeviceInspectorCollectionVariable'

        # Packages, programs and application deployments
        'Get-DeviceInspectorDeployedApplication'
        'Get-DeviceInspectorDeployedProgram'
        'Get-DeviceInspectorInstalledProductDetail'
        'Select-DeviceInspectorDeployment'
        'Get-DeviceInspectorDeploymentLogName'
        'Invoke-DeviceInspectorDeploymentAction'
        'Invoke-DeviceInspectorProgramRerun'
        'Set-DeviceInspectorDeploymentPolicyValue'
        'Invoke-DeviceInspectorApplicationEvaluation'

        # Client health
        'ConvertTo-DeviceInspectorClientCheckRow'
        'Get-DeviceInspectorClientCheck'
        'ConvertTo-DeviceInspectorHealthStatus'
        'ConvertFrom-DeviceInspectorCcmEvalReport'
        'ConvertTo-DeviceInspectorComponentRow'
        'Get-DeviceInspectorHealth'
        'ConvertTo-DeviceInspectorHealthJson'

        # WinRM
        'Test-DeviceInspectorWinRm'
        'Get-DeviceInspectorWinRmState'
        'Enable-DeviceInspectorWinRm'
        'Restore-DeviceInspectorWinRm'

        # Applications of a user
        'Get-DeviceInspectorSignedInUser'
        'Get-DeviceInspectorUserApplication'
        'Get-DeviceInspectorUserApplicationCandidate'
        'Invoke-DeviceInspectorUserApplicationAction'
        'Invoke-DeviceInspectorUserApplicationRequest'

        # Remote control
        'Get-DeviceInspectorRemoteViewer'
        'Get-DeviceInspectorRemoteControlStatus'
        'Start-DeviceInspectorRemoteControl'
        'Get-DeviceInspectorRemoteControlLastLaunch'

        # Execution history
        'Get-DeviceInspectorExecutionHistory'
        'Select-DeviceInspectorExecutionHistory'
        'ConvertTo-DeviceInspectorExecutionHistoryJson'
        'Resolve-DeviceInspectorExecutionHistoryUser'
        'Get-DeviceInspectorExecutionHistoryBackup'
        'Remove-DeviceInspectorExecutionHistory'
        'Restore-DeviceInspectorExecutionHistory'

        # GP result
        'Get-DeviceInspectorGpResult'

        # Resource record
        'Get-DeviceInspectorResourceRecord'

        # Status messages
        'Get-DeviceInspectorStatusMessage'
        'Get-DeviceInspectorStatusMessageDetail'

        # WMI browser and named queries
        'Get-DeviceInspectorAdhocQuery'
        'Invoke-DeviceInspectorAdhocQuery'
        'Get-DeviceInspectorWmiNamespace'
        'Get-DeviceInspectorWmiClass'
        'Get-DeviceInspectorWmiInstance'
        'Get-DeviceInspectorWmiInstanceDetail'
        'Get-DeviceInspectorWmiSnippet'
        'ConvertTo-DeviceInspectorWmiJson'

        # Software updates
        'Get-DeviceInspectorSoftwareUpdate'
        'Select-DeviceInspectorSoftwareUpdate'
        'ConvertTo-DeviceInspectorSoftwareUpdateJson'
        'Install-DeviceInspectorSoftwareUpdate'
        'Wait-DeviceInspectorSoftwareUpdate'
        'Get-DeviceInspectorUpdateStatus'
        'Select-DeviceInspectorUpdateStatus'
        'Get-DeviceInspectorSoftwareUpdateLogName'
        'Open-DeviceInspectorRemoteConsole'

        # Maintenance windows
        'ConvertFrom-DeviceInspectorSchedule'
        'ConvertTo-DeviceInspectorScheduleToken'
        'Get-DeviceInspectorScheduleOccurrence'
        'Get-DeviceInspectorServiceWindow'
        'Get-DeviceInspectorServiceWindowCalendar'
        'New-DeviceInspectorServiceWindow'
        'Remove-DeviceInspectorServiceWindow'
        'Get-DeviceInspectorServiceWindowBackup'
        'Restore-DeviceInspectorServiceWindow'

        # Client maintenance and repair
        'Get-DeviceInspectorMaintenanceAction'
        'Invoke-DeviceInspectorMaintenanceAction'
        'Get-DeviceInspectorWmiRepositoryState'
        'Invoke-DeviceInspectorRepair'
        'Get-DeviceInspectorDcomPermission'
        'Invoke-DeviceInspectorDcomPermissionReset'
        'Get-DeviceInspectorClientSetupDefault'
        'Invoke-DeviceInspectorClientInstall'
        'Invoke-DeviceInspectorClientUninstall'
        'Get-DeviceInspectorClientInstallScript'
        'Invoke-DeviceInspectorClientInstallScript'

        # Collections and device lookup
        'ConvertTo-DeviceInspectorHostList'
        'Select-DeviceInspectorCollectionBySuffix'
        'Get-DeviceInspectorCollectionCatalog'
        'Get-DeviceInspectorCollectionMemberList'
        'Invoke-DeviceInspectorCollectionBatch'
        'ConvertTo-DeviceInspectorSearchTerm'
        'Find-DeviceInspectorDevice'
        'Set-DeviceInspectorReimageMark'
        'Remove-DeviceInspectorSiteDevice'

        # Scripts
        'Get-DeviceInspectorScriptStorePath'
        'Get-DeviceInspectorScriptStoreWarning'
        'Get-DeviceInspectorSavedScript'
        'Save-DeviceInspectorSavedScript'
        'Set-DeviceInspectorSavedScriptRun'
        'Remove-DeviceInspectorSavedScript'
        'Copy-DeviceInspectorSavedScript'
        'Export-DeviceInspectorSavedScript'
        'ConvertTo-DeviceInspectorSavedScriptJson'
        'Get-DeviceInspectorScriptFolder'
        'Get-DeviceInspectorOrgScriptWarning'
        'Get-DeviceInspectorScriptLibrary'
        'New-DeviceInspectorEditorScript'
        'Get-DeviceInspectorScriptPreview'
        'New-DeviceInspectorScriptPolicy'
        'Test-DeviceInspectorScriptRun'
        'Open-DeviceInspectorScriptFolder'
        'Get-DeviceInspectorScriptConfirmText'
        'Invoke-DeviceInspectorScript'
        'Get-DeviceInspectorScriptMandatoryParameter'
        'Get-DeviceInspectorScriptParameter'

        # Action catalog and packs
        'Get-DeviceInspectorActionCatalog'
        'Get-DeviceInspectorPackSetting'
        'Get-DeviceInspectorActionConfirmText'
        'Get-DeviceInspectorActionHistory'
        'Invoke-DeviceInspectorCatalogAction'
        'Test-DeviceInspectorParameterValue'
        'Get-DeviceInspectorParameterForm'
        'New-DeviceInspectorPackInventory'
        'Initialize-DeviceInspectorPackRoot'
        'Install-DeviceInspectorPack'
        'Test-DeviceInspectorPack'
        'Set-DeviceInspectorPackSecret'
        'Get-DeviceInspectorPackSecretName'
        'Get-DeviceInspectorPackSecret'
        'Remove-DeviceInspectorPackSecret'

        # Admin tools and folders
        'Test-DeviceInspectorToolTarget'
        'Get-DeviceInspectorTool'
        'Start-DeviceInspectorTool'
        'Get-DeviceInspectorFolder'
        'Open-DeviceInspectorFolder'
        'Get-DeviceInspectorToolLastLaunch'

        # Workstation report
        'Get-DeviceInspectorReportSection'
        'Get-DeviceInspectorWorkstationReport'
        'ConvertTo-DeviceInspectorWorkstationReportText'
        'ConvertTo-DeviceInspectorWorkstationReportHtml'
        'Export-DeviceInspectorWorkstationReport'
        'Copy-DeviceInspectorWorkstationReport'

        # Client event watch
        'Start-DeviceInspectorClientEventWatch'
        'Receive-DeviceInspectorClientEvent'
        'Stop-DeviceInspectorClientEventWatch'
        'ConvertTo-DeviceInspectorClientEventText'
        'Get-DeviceInspectorPolicyBody'

        # Defender, RuckZuck and updates
        'Get-DeviceInspectorDefenderStatus'
        'Start-DeviceInspectorDefenderScan'
        'Set-DeviceInspectorDefenderRealTimeProtection'
        'Get-DeviceInspectorRuckZuckCatalog'
        'Select-DeviceInspectorRuckZuckPackage'
        'Get-DeviceInspectorRuckZuckCategory'
        'Open-DeviceInspectorRuckZuckProductPage'
        'Get-DeviceInspectorUpdateState'
        'Install-DeviceInspectorUpdate'
        'Invoke-DeviceInspectorAutomaticUpdateCheck'
        'Install-DeviceInspectorRuckZuckPackage'
        'Get-DeviceInspectorAppV'
        'Invoke-DeviceInspectorAppVAction'

        # Application shell, connection, settings and first run
        'ConvertTo-DeviceInspectorStartOption'
        'Get-DeviceInspectorUsageText'
        'Resolve-DeviceInspectorUserName'
        'Get-DeviceInspectorConnectionWarning'
        'Get-DeviceInspectorWindowTitle'
        'Test-DeviceInspectorPing'
        'Get-DeviceInspectorSettingDefault'
        'Set-DeviceInspectorSetting'
        'Test-DeviceInspectorClientSetupText'
        'Get-DeviceInspectorClientInstallCommand'
        'Get-DeviceInspectorClientReinstallParameter'
        'Get-DeviceInspectorNavigationGroup'
        'Get-DeviceInspectorNavigationCollapsed'
        'Set-DeviceInspectorNavigationCollapsed'
        'Get-DeviceInspectorNavigationLayout'
        'Add-DeviceInspectorRecentDevice'
        'Set-DeviceInspectorPinnedPage'
        'Select-DeviceInspectorPage'
        'Resolve-DeviceInspectorTheme'
        'Get-DeviceInspectorScriptTrust'
        'Get-DeviceInspectorSignerCertificate'
        'Resolve-DeviceInspectorSiteSetting'
        'Set-DeviceInspectorSiteSetting'
        'Get-DeviceInspectorFirstRunState'
        'Complete-DeviceInspectorFirstRun'
        'Remove-DeviceInspectorOldLog'
        'Get-DeviceInspectorSettingFileProblem'
        'Set-DeviceInspectorConnectionOption'
        'Get-DeviceInspectorConnectionProbe'
        'Get-DeviceInspectorDossier'
        'Connect-DeviceInspectorShare'
        'Disconnect-DeviceInspectorShare'
        'Open-DeviceInspectorProjectPage'
        'Get-DeviceInspectorAbout'
        'Get-DeviceInspectorPrerequisite'
        'Get-DeviceInspectorConsoleFolder'
        'Register-DeviceInspectorConsoleExtension'
        'Unregister-DeviceInspectorConsoleExtension'
        'Set-DeviceInspectorSessionCredential'
        'Clear-DeviceInspectorSessionCredential'
        'Get-DeviceInspectorSessionAccount'

        # Adapters of the window pages of steps P20 to P26.
        'Invoke-DeviceInspectorPageCollectionBatch'
        'Invoke-DeviceInspectorPageReimageMark'
        'Invoke-DeviceInspectorPageScript'
        'Invoke-DeviceInspectorPageCatalogAction'
        'Invoke-DeviceInspectorPagePackInstall'
    )
    CmdletsToExport   = @()
    VariablesToExport = @()
    AliasesToExport   = @()
    PrivateData       = @{
        PSData = @{
            Tags       = @('ConfigMgr', 'Inventory', 'Device', 'ReadOnly', 'Report', 'Pester')
            LicenseUri = 'https://github.com/jasonulbright/device-inspector/blob/main/LICENSE'
            ProjectUri = 'https://github.com/jasonulbright/device-inspector'
        }
    }
}